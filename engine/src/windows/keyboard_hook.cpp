#include "keyboard_hook.hpp"
#include <array>
#include <atomic>
#include <cstdint>
#include <memory>
#include <thread>
#include <utility>
#include <vector>

#include <qlogging.h>
#include <qloggingcategory.h>
#include <qstring.h>
#include <windows.h>
#include <shellapi.h>

#include <algorithm>
#include <cwctype>
#include <fstream>
#include <string>

#include "input_mask.hpp"
#include "util.hpp"

namespace qs::windows::hotkeys {

namespace {

Q_LOGGING_CATEGORY(logKeyboardHook, "quickshell.windows.hotkeys", QtInfoMsg);

std::atomic<std::shared_ptr<const HookSnapshot>> gSnapshot; // NOLINT
std::atomic<HWND> gTarget = nullptr;                         // NOLINT
std::atomic<UINT> gMessageBase = 0;                          // NOLINT
std::atomic<DWORD> gThreadId = 0;                            // NOLINT
std::atomic<bool> gStopRequested = false;                    // NOLINT
std::atomic<bool> gFailed = false;                           // NOLINT
std::atomic<bool> gForegroundBlocked = false; // NOLINT
std::atomic<bool> gSuperChord = false;        // NOLINT
// a game is in front: only chords holding the Windows key are ours, every other key goes to the game
std::atomic<bool> gGameForeground = false;    // NOLINT
std::atomic<bool> gGameBehind = false; // NOLINT the last window in front that is not Aether's own was a game
// the shell lock screen is up (HotkeyManager::setSessionLock)
std::atomic<bool> gSessionLocked = false;     // NOLINT

std::thread* gThread = nullptr; // NOLINT

struct HeldKey {
	uint32_t id = 0;
	uint32_t serial = 0;
	DWORD lastTime = 0;
	bool active = false;
};

std::array<HeldKey, 256> gHeld {}; // NOLINT
uint8_t gTapCandidate = 0;         // NOLINT
DWORD gTapStart = 0;               // NOLINT
uint8_t gHoldActive = 0;           // NOLINT

constexpr DWORD STALE_REPEAT_MS = 1500;

bool isDown(int vk) { return (GetAsyncKeyState(vk) & 0x8000) != 0; }

uint8_t heldModifiers() {
	uint8_t mods = 0;
	if (isDown(VK_CONTROL)) mods |= ModCtrl;
	if (isDown(VK_MENU)) mods |= ModAlt;
	if (isDown(VK_SHIFT)) mods |= ModShift;
	if (isDown(VK_LWIN) || isDown(VK_RWIN)) mods |= ModSuper;
	return mods;
}

int otherSide(DWORD vk) {
	switch (vk) {
	case VK_LWIN: return VK_RWIN;
	case VK_RWIN: return VK_LWIN;
	case VK_LCONTROL: return VK_RCONTROL;
	case VK_RCONTROL: return VK_LCONTROL;
	case VK_LMENU: return VK_RMENU;
	case VK_RMENU: return VK_LMENU;
	case VK_LSHIFT: return VK_RSHIFT;
	case VK_RSHIFT: return VK_LSHIFT;
	default: return 0;
	}
}

bool isExtendedKey(uint8_t vk) {
	switch (vk) {
	case VK_INSERT:
	case VK_DELETE:
	case VK_HOME:
	case VK_END:
	case VK_PRIOR:
	case VK_NEXT:
	case VK_LEFT:
	case VK_RIGHT:
	case VK_UP:
	case VK_DOWN:
	case VK_LWIN:
	case VK_RWIN:
	case VK_APPS:
	case VK_RCONTROL:
	case VK_RMENU:
	case VK_DIVIDE:
	case VK_SNAPSHOT: return true;
	default: return vk >= VK_BROWSER_BACK && vk <= VK_LAUNCH_APP2;
	}
}

INPUT keyInput(uint8_t vk, bool up, WORD scan = 0, bool extended = false) {
	INPUT input {};
	input.type = INPUT_KEYBOARD;
	input.ki.wVk = vk;
	input.ki.wScan = scan;
	input.ki.dwFlags = (up ? KEYEVENTF_KEYUP : 0) | (extended ? KEYEVENTF_EXTENDEDKEY : 0);
	input.ki.dwExtraInfo = KeyboardHook::INJECTION_MARKER;
	return input;
}

INPUT chordInput(uint8_t vk, bool up) {
	auto scan = static_cast<WORD>(MapVirtualKeyW(vk, MAPVK_VK_TO_VSC));
	return keyInput(vk, up, scan, isExtendedKey(vk));
}

void injectMask() {
	std::array<INPUT, 2> inputs {
	    keyInput(KeyboardHook::MASK_KEY, false),
	    keyInput(KeyboardHook::MASK_KEY, true),
	};
	SendInput(static_cast<UINT>(inputs.size()), inputs.data(), sizeof(INPUT));
}

void injectMaskedRelease(const KBDLLHOOKSTRUCT* original) {
	std::array<INPUT, 3> inputs {
	    keyInput(KeyboardHook::MASK_KEY, false),
	    keyInput(KeyboardHook::MASK_KEY, true),
	    keyInput(
	        static_cast<uint8_t>(original->vkCode),
	        true,
	        static_cast<WORD>(original->scanCode),
	        (original->flags & LLKHF_EXTENDED) != 0
	    ),
	};
	SendInput(static_cast<UINT>(inputs.size()), inputs.data(), sizeof(INPUT));
}

std::atomic<uint32_t> gPostFailures = 0; // NOLINT
// every hookProc call; the watchdog compares it with raw keyboard input to see that Windows dropped the hook
std::atomic<uint32_t> gHookCalls = 0;    // NOLINT

void post(HookEvent event, uint32_t id, uint32_t serial) {
	auto* target = gTarget.load();
	if (target == nullptr) return;
	if (!PostMessageW(target, gMessageBase.load() + event, id, static_cast<LPARAM>(serial))) {
		gPostFailures.fetch_add(1, std::memory_order_relaxed);
	}
}

void postAll(
    const HookSnapshot& snapshot,
    HookTrigger::Kind kind,
    uint8_t lone,
    HookEvent event
) {
	for (const auto& trigger: snapshot.triggers) {
		if (trigger.kind == kind && trigger.combo.lone == lone) post(event, trigger.id, snapshot.serial);
	}
}

bool hasTrigger(const HookSnapshot& snapshot, HookTrigger::Kind kind, uint8_t lone) {
	for (const auto& trigger: snapshot.triggers) {
		if (trigger.kind == kind && trigger.combo.lone == lone) return true;
	}
	return false;
}

DWORD integrityLevel(HANDLE token) {
	DWORD size = 0;
	GetTokenInformation(token, TokenIntegrityLevel, nullptr, 0, &size);
	if (size == 0) return 0;

	auto buffer = std::make_unique<uint8_t[]>(size);
	if (!GetTokenInformation(token, TokenIntegrityLevel, buffer.get(), size, &size)) return 0;

	auto* label = reinterpret_cast<TOKEN_MANDATORY_LABEL*>(buffer.get());
	auto count = *GetSidSubAuthorityCount(label->Label.Sid);
	return count == 0 ? 0 : *GetSidSubAuthority(label->Label.Sid, count - 1);
}

DWORD ownIntegrityLevel() {
	static const DWORD level = []() {
		HANDLE token = nullptr;
		if (!OpenProcessToken(GetCurrentProcess(), TOKEN_QUERY, &token)) return DWORD(0);
		auto level = integrityLevel(token);
		CloseHandle(token);
		return level;
	}();

	return level;
}

bool isHiddenFromUs(HWND hwnd) {
	if (hwnd == nullptr) return false;

	DWORD pid = 0;
	GetWindowThreadProcessId(hwnd, &pid);
	if (pid == 0 || pid == GetCurrentProcessId()) return false;

	auto* process = OpenProcess(PROCESS_QUERY_LIMITED_INFORMATION, FALSE, pid);
	if (process == nullptr) return true;

	auto hidden = true;
	HANDLE token = nullptr;
	if (OpenProcessToken(process, TOKEN_QUERY, &token)) {
		auto level = integrityLevel(token);
		hidden = level == 0 || level > ownIntegrityLevel();
		CloseHandle(token);
	}

	CloseHandle(process);
	return hidden;
}


// ---- game mode --------------------------------------------------------------------------------------------------
// The same test AetherWM uses (hypr::is_game), plus the user's list %USERPROFILE%\.config\aether\games.txt
// (an exe name or a piece of a folder path per line, # comments) and Windows' "exclusive fullscreen D3D" state.
// Runs on the foreground thread, never on the hook thread.

std::wstring lower(std::wstring text) {
	std::transform(text.begin(), text.end(), text.begin(), [](wchar_t c) { return static_cast<wchar_t>(std::towlower(c)); });
	std::replace(text.begin(), text.end(), L'/', L'\\');
	return text;
}

std::wstring gamesListPath() {
	wchar_t home[MAX_PATH] {};
	if (GetEnvironmentVariableW(L"USERPROFILE", home, MAX_PATH) == 0) return {};
	return std::wstring(home) + L"\\.config\\aether\\games.txt";
}

const std::vector<std::wstring>& userGames() {
	static std::vector<std::wstring> list;
	static FILETIME stamp {};
	WIN32_FILE_ATTRIBUTE_DATA data {};
	auto path = gamesListPath();
	if (path.empty() || !GetFileAttributesExW(path.c_str(), GetFileExInfoStandard, &data)) {
		list.clear();
		stamp = {};
		return list;
	}
	if (CompareFileTime(&data.ftLastWriteTime, &stamp) == 0) return list;
	stamp = data.ftLastWriteTime;
	list.clear();
	std::ifstream file(path);
	std::string line;
	while (std::getline(file, line)) {
		line = line.substr(0, line.find('#'));
		auto wide = lower(QString::fromUtf8(line).trimmed().toStdWString());
		if (!wide.empty()) list.push_back(wide);
	}
	return list;
}

bool isGameWindow(HWND hwnd) {
	if (hwnd == nullptr) return false;

	wchar_t cls[128] {};
	GetClassNameW(hwnd, cls, 128);
	static constexpr const wchar_t* classes[] = {
	    L"TankWindowClass", L"UnrealWindow", L"UnityWndClass", L"Valve001", L"SDL_app",
	    L"CryENGINE",       L"RiotWindowClass", L"LaunchUnrealUWindowsClient",
	};
	auto gameClass = false;
	for (const auto* name: classes) {
		if (wcscmp(cls, name) == 0) gameClass = true;
	}

	DWORD pid = 0;
	GetWindowThreadProcessId(hwnd, &pid);
	if (pid == 0 || pid == GetCurrentProcessId()) return gameClass;
	auto* process = OpenProcess(PROCESS_QUERY_LIMITED_INFORMATION, FALSE, pid);
	if (process == nullptr) return gameClass;
	wchar_t buf[MAX_PATH * 2] {};
	DWORD size = MAX_PATH * 2;
	auto gotPath = QueryFullProcessImageNameW(process, 0, buf, &size);
	CloseHandle(process);
	if (!gotPath) return gameClass;

	auto path = lower(std::wstring(buf, size));
	auto exe = path.substr(path.find_last_of(L'\\') + 1);

	// the user's list first: it wins over the exceptions below
	for (const auto& entry: userGames()) {
		if (entry.find(L'\\') != std::wstring::npos ? path.find(entry) != std::wstring::npos : exe == entry) return true;
	}

	// Launchers and apps that look like a game but are not one (Steam's own window is an SDL_app).
	// Same list as AetherWM's hypr::is_game.
	static constexpr const wchar_t* notGames[] = {
	    L"steam.exe",              L"steamwebhelper.exe", L"epicgameslauncher.exe",  L"epicwebhelper.exe",
	    L"riotclientservices.exe", L"riotclientux.exe",   L"riotclientuxrender.exe", L"riot client.exe",
	};
	for (const auto* name: notGames) {
		if (exe == name) return false;
	}
	if (path.find(L"\\steamapps\\common\\wallpaper_engine\\") != std::wstring::npos) return false;

	if (gameClass) return true;
	static constexpr const wchar_t* folders[] = {
	    L"\\steamapps\\common\\", L"\\epic games\\", L"\\riot games\\",       L"\\xboxgames\\",
	    L"\\_retail_\\",          L"\\gog galaxy\\games\\", L"\\ea games\\",
	};
	for (const auto* folder: folders) {
		if (path.find(folder) != std::wstring::npos) return true;
	}
	return exe == L"robloxplayerbeta.exe" || exe == L"minecraft.exe";
}

bool exclusiveFullscreen() {
	QUERY_USER_NOTIFICATION_STATE state {};
	return SUCCEEDED(SHQueryUserNotificationState(&state)) && state == QUNS_RUNNING_D3D_FULL_SCREEN;
}

// A window of Aether itself: this process, or another program in its folder (Ryoku runs in a process of its own).
bool isOwnWindow(HWND hwnd) {
	DWORD pid = 0;
	GetWindowThreadProcessId(hwnd, &pid);
	if (pid == 0) return false;
	if (pid == GetCurrentProcessId()) return true;

	static const std::wstring folder = [] {
		wchar_t buf[MAX_PATH * 2] {};
		auto size = GetModuleFileNameW(nullptr, buf, MAX_PATH * 2);
		auto path = lower(std::wstring(buf, size));
		return path.substr(0, path.find_last_of(L'\\') + 1);
	}();
	auto* process = OpenProcess(PROCESS_QUERY_LIMITED_INFORMATION, FALSE, pid);
	if (process == nullptr) return false;
	wchar_t buf[MAX_PATH * 2] {};
	DWORD size = MAX_PATH * 2;
	auto gotPath = QueryFullProcessImageNameW(process, 0, buf, &size);
	CloseHandle(process);
	if (!gotPath) return false;
	auto path = lower(std::wstring(buf, size));
	return !folder.empty() && path.substr(0, path.find_last_of(L'\\') + 1) == folder;
}

HWND gLastForeground = nullptr; // NOLINT (foreground thread only)
bool gLastWasGame = false;      // NOLINT (foreground thread only)
bool gLastWasOwn = false;       // NOLINT (foreground thread only)

// Windows does not call a process's own low-level keyboard hook while that process is in front AND listens to raw
// keyboard input, which the hook watchdog does: with our launcher focused the Windows key went unheard and could not
// close it again. So the hook thread is told when one of our windows is in front, and stops listening meanwhile.
constexpr UINT WM_OWN_FOREGROUND = WM_APP + 1; // thread message, wParam: one of our windows is in front
bool gOwnForeground = false;                   // NOLINT (foreground thread only)

void noteOwnForeground(HWND hwnd) {
	if (hwnd == nullptr) return; // nothing in front for a moment, between two windows
	DWORD pid = 0;
	GetWindowThreadProcessId(hwnd, &pid);
	auto own = pid == GetCurrentProcessId();
	if (own == gOwnForeground) return;
	if (PostThreadMessageW(gThreadId.load(), WM_OWN_FOREGROUND, own ? 1 : 0, 0)) gOwnForeground = own;
}

void updateGameMode(HWND hwnd, bool reread) {
	noteOwnForeground(hwnd);
	if (reread || hwnd != gLastForeground) {
		gLastForeground = hwnd;
		gLastWasGame = isGameWindow(hwnd);
		gLastWasOwn = isOwnWindow(hwnd);
	}
	auto game = gLastWasGame || exclusiveFullscreen();
	// our launcher over the game takes the focus, and no window has it for a moment in between: the game is still behind
	if (game) gGameBehind.store(true);
	else if (hwnd != nullptr && !gLastWasOwn) gGameBehind.store(false);
	if (gGameForeground.exchange(game) != game) {
		qCInfo(logKeyboardHook) << "Game mode" << (game ? "on: keys without the Windows key go to the game" : "off");
	}
}

void CALLBACK foregroundChanged(
    HWINEVENTHOOK /*hook*/,
    DWORD /*event*/,
    HWND hwnd,
    LONG idObject,
    LONG /*idChild*/,
    DWORD /*thread*/,
    DWORD /*time*/
) {
	if (idObject != OBJID_WINDOW) return;
	gForegroundBlocked.store(isHiddenFromUs(hwnd));
	updateGameMode(hwnd, false);
}

LRESULT onModifier(const HookSnapshot& snapshot, const KBDLLHOOKSTRUCT* info, uint8_t bit, bool up) {
	auto vk = static_cast<int>(info->vkCode);
	// in a game, a lone Alt/Ctrl/Shift tap or hold is the game's; the Windows key stays ours
	auto blocked = gForegroundBlocked.load() || (gGameForeground.load() && bit != ModSuper);

	if (!up) {
		if (isDown(vk)) return 0;
		if (bit == ModSuper && !isDown(otherSide(info->vkCode))) gSuperChord.store(false);

		// In a game Shift (sprint) or Ctrl (crouch) is often down while the Windows key is tapped: the tap still
		// counts, or there is no way out of the game - and again with the launcher open over it, to close it
		auto gameSuper = (gGameForeground.load() || gGameBehind.load()) && (bit == ModSuper || gTapCandidate == ModSuper);

		if (gTapCandidate != 0) {
			if (!gameSuper || bit == ModSuper) gTapCandidate = 0;
		} else if (!blocked && (gameSuper || heldModifiers() == 0) && hasTrigger(snapshot, HookTrigger::Tap, bit)) {
			gTapCandidate = bit;
			gTapStart = info->time;
		}

		if (!isDown(otherSide(info->vkCode)) && !(gGameForeground.load() && bit != ModSuper)) {
			gHoldActive |= bit;
			postAll(snapshot, HookTrigger::Hold, bit, HookPressed);
		}

		return 0;
	}

	if ((gHoldActive & bit) != 0 && !isDown(otherSide(info->vkCode))) {
		gHoldActive &= ~bit;
		postAll(snapshot, HookTrigger::Hold, bit, HookReleased);
	}

	if (gTapCandidate != bit) return 0;
	gTapCandidate = 0;
	if (blocked) return 0;
	if (bit == ModSuper && gSuperChord.load()) return 0;

	auto masked = bit == ModSuper || bit == ModAlt;
	if (masked) injectMaskedRelease(info);

	if (info->time - gTapStart <= snapshot.tapTimeoutMs) {
		postAll(snapshot, HookTrigger::Tap, bit, HookTapped);
	}

	return masked ? 1 : 0;
}

LRESULT onKey(const HookSnapshot& snapshot, const KBDLLHOOKSTRUCT* info, bool up) {
	auto vk = static_cast<uint8_t>(info->vkCode);
	auto& held = gHeld.at(vk);

	if (up) {
		if (!held.active) return 0;
		held.active = false;
		post(HookReleased, held.id, held.serial);
		return 1;
	}

	// a key that was already down (walking in a game) only repeats here; a fresh press is a shortcut and ends the tap
	if (!((gGameForeground.load() || gGameBehind.load()) && isDown(vk))) gTapCandidate = 0;

	if (held.active) {
		if (info->time - held.lastTime <= STALE_REPEAT_MS) {
			held.lastTime = info->time;
			post(HookRepeated, held.id, held.serial);
			return 1;
		}

		held.active = false;
	}

	if (gForegroundBlocked.load()) return 0;

	auto mods = heldModifiers();

	if (vk == VK_DELETE && (mods & ModCtrl) != 0 && (mods & ModAlt) != 0) return 0;
	if (gGameForeground.load() && (mods & ModSuper) == 0) return 0;

	for (const auto& trigger: snapshot.triggers) {
		if (trigger.kind != HookTrigger::Combo) continue;
		if (trigger.combo.vk != vk || trigger.combo.mods != mods) continue;

		held = HeldKey {.id = trigger.id, .serial = snapshot.serial, .lastTime = info->time, .active = true};
		post(HookPressed, trigger.id, snapshot.serial);

		if ((mods & (ModSuper | ModAlt)) != 0) injectMask();
		return 1;
	}

	return 0;
}

// Lock screen up: Windows' own shortcuts must not reach the desktop behind it. The Windows key is swallowed whole
// (Start, Win+D, Win+Tab, Win+R ...), plus Alt+Tab, Alt+Esc, Ctrl+Esc and Alt+F4. Ctrl+Alt+Del cannot be
// stopped (the lock watchdog covers Task Manager). Each Windows key remembers whether its press was let
// through: a press that started before the lock keeps its release, so Windows never sees the key stuck down,
// and a press swallowed while locked keeps its release swallowed after unlocking.
std::array<uint8_t, 2> gWinState {}; // NOLINT (hook thread only) 0 = up, 1 = press let through, 2 = press swallowed

bool lockSwallow(const KBDLLHOOKSTRUCT* info, bool up) {
	auto vk = info->vkCode;

	if (vk == VK_LWIN || vk == VK_RWIN) {
		auto& state = gWinState.at(vk == VK_LWIN ? 0 : 1);
		if (!up) {
			if (state == 0) state = gSessionLocked.load() ? 2 : 1;
			return state == 2;
		}
		auto swallowed = state == 2;
		state = 0;
		return swallowed;
	}

	if (up || !gSessionLocked.load()) return false;

	auto alt = isDown(VK_MENU);
	auto ctrl = isDown(VK_CONTROL);
	if (alt && (vk == VK_TAB || vk == VK_ESCAPE || vk == VK_F4)) return true;
	return ctrl && !alt && vk == VK_ESCAPE;
}

LRESULT CALLBACK hookProc(int code, WPARAM wParam, LPARAM lParam) {
	if (code != HC_ACTION) return CallNextHookEx(nullptr, code, wParam, lParam);
	gHookCalls.fetch_add(1, std::memory_order_relaxed);

	auto* info = reinterpret_cast<KBDLLHOOKSTRUCT*>(lParam); // NOLINT(performance-no-int-to-ptr)
	qs::windows::noteHookDelay(true, info->time);

	if ((info->flags & LLKHF_INJECTED) != 0 && info->dwExtraInfo == KeyboardHook::INJECTION_MARKER) {
		return CallNextHookEx(nullptr, code, wParam, lParam);
	}

	if (lockSwallow(info, (info->flags & LLKHF_UP) != 0)) return 1;

	auto snapshot = gSnapshot.load(std::memory_order_acquire);
	if (snapshot == nullptr || info->vkCode > 0xFF) {
		return CallNextHookEx(nullptr, code, wParam, lParam);
	}

	auto up = (info->flags & LLKHF_UP) != 0;
	auto bit = modifierBit(info->vkCode);

	auto swallow = bit != 0 ? onModifier(*snapshot, info, bit, up) : onKey(*snapshot, info, up);
	if (swallow != 0) return 1;

	return CallNextHookEx(nullptr, code, wParam, lParam);
}

void hookThreadMain() {
	MSG msg {};
	PeekMessageW(&msg, nullptr, WM_USER, WM_USER, PM_NOREMOVE);
	gThreadId.store(GetCurrentThreadId());
	if (gStopRequested.load()) return;

	prioritizeInputThread(THREAD_PRIORITY_TIME_CRITICAL);

	auto* hook = SetWindowsHookExW(WH_KEYBOARD_LL, &hookProc, GetModuleHandleW(nullptr), 0);

	if (hook == nullptr) {
		auto error = GetLastError();
		gFailed.store(true);
		qCWarning(logKeyboardHook) << "Failed to install the keyboard hook (error" << error
		                           << "), binds with the Windows key are unavailable.";
		return;
	}

	// The foreground check opens the other process and reads its token. That can stall (AV, a hung or protected
	// process), and an out-of-context WinEvent runs on the thread that registered it - so keep it OFF this
	// thread, or one slow window switch makes Windows drop the keyboard hook (LowLevelHooksTimeout).
	std::atomic<DWORD> foregroundThreadId = 0;
	std::thread foregroundThread([&foregroundThreadId] {
		MSG fgMsg {};
		PeekMessageW(&fgMsg, nullptr, WM_USER, WM_USER, PM_NOREMOVE);
		foregroundThreadId.store(GetCurrentThreadId());
		gOwnForeground = false; // a new hook thread starts out listening
		auto* foregroundHook = SetWinEventHook(
		    EVENT_SYSTEM_FOREGROUND,
		    EVENT_SYSTEM_FOREGROUND,
		    nullptr,
		    &foregroundChanged,
		    0,
		    0,
		    WINEVENT_OUTOFCONTEXT
		);
		gForegroundBlocked.store(isHiddenFromUs(GetForegroundWindow()));
		updateGameMode(GetForegroundWindow(), true);
		// fullscreen can start without a focus change, and the games list can be edited: look again every second
		auto timer = SetTimer(nullptr, 0, 1000, nullptr);
		int ticks = 0;
		while (GetMessageW(&fgMsg, nullptr, 0, 0) > 0) {
			if (fgMsg.message == WM_TIMER && fgMsg.hwnd == nullptr) {
				updateGameMode(GetForegroundWindow(), ++ticks % 5 == 0);
				continue;
			}
			DispatchMessageW(&fgMsg);
		}
		if (timer != 0) KillTimer(nullptr, timer);
		if (foregroundHook != nullptr) UnhookWinEvent(foregroundHook);
	});

	// Watchdog: Windows silently removes a low-level hook that once took longer than LowLevelHooksTimeout
	// (a stall, a debugger, a busy PC), and nothing tells us. Raw keyboard input still arrives at a sink
	// window, so several key presses in a row with no hookProc call mean the hook is gone: install it again.
	// Passive only - no key is ever sent for this.
	HWND sink = CreateWindowExW(0, L"STATIC", L"qs-hook-watch", 0, 0, 0, 0, 0, HWND_MESSAGE, nullptr, nullptr, nullptr);
	auto listen = [sink](bool on) {
		if (sink == nullptr) return;
		RAWINPUTDEVICE rid {
		    .usUsagePage = 0x01,
		    .usUsage = 0x06,
		    .dwFlags = static_cast<DWORD>(on ? RIDEV_INPUTSINK : RIDEV_REMOVE),
		    .hwndTarget = on ? sink : nullptr,
		};
		if (!RegisterRawInputDevices(&rid, 1, sizeof(rid))) {
			qCInfo(logKeyboardHook) << "Hook watchdog:" << (on ? "listening" : "pausing") << "failed (raw input error"
			                        << GetLastError() << ")";
		}
	};
	listen(true);
	uint32_t seenCalls = gHookCalls.load(std::memory_order_relaxed);
	int missed = 0;
	ULONGLONG lastReinstall = 0;

	while (GetMessageW(&msg, nullptr, 0, 0) > 0) {
		if (msg.message == WM_OWN_FOREGROUND && msg.hwnd == nullptr) {
			listen(msg.wParam == 0);
			seenCalls = gHookCalls.load(std::memory_order_relaxed);
			missed = 0;
			continue;
		}
		if (msg.message == WM_INPUT && msg.hwnd == sink) {
			RAWINPUT raw {};
			UINT size = sizeof(raw);
			auto got = GetRawInputData(reinterpret_cast<HRAWINPUT>(msg.lParam), RID_INPUT, &raw, &size, sizeof(RAWINPUTHEADER));
			// hDevice == NULL: injected (SendInput/keybd_event) - not proof the hook is gone, so don't count it.
			// Synthetic keys made this fire "Windows removed it" over and over in testing.
			if (got != static_cast<UINT>(-1) && raw.header.dwType == RIM_TYPEKEYBOARD
			    && raw.header.hDevice != nullptr && (raw.data.keyboard.Flags & RI_KEY_BREAK) == 0)
			{
				auto calls = gHookCalls.load(std::memory_order_relaxed);
				if (calls != seenCalls) {
					seenCalls = calls;
					missed = 0;
				} else if (++missed >= 4) {
					missed = 0;
					auto now = GetTickCount64();
					if (now - lastReinstall >= 10000) {
						lastReinstall = now;
						auto* fresh = SetWindowsHookExW(WH_KEYBOARD_LL, &hookProc, GetModuleHandleW(nullptr), 0);
						if (fresh != nullptr) {
							UnhookWindowsHookEx(hook);
							hook = fresh;
							gHeld.fill({});
							gTapCandidate = 0;
							gHoldActive = 0;
							qCWarning(logKeyboardHook) << "Keyboard hook stopped receiving keys (Windows removed it after"
							                           << "a timeout); installed it again.";
						} else {
							qCWarning(logKeyboardHook) << "Keyboard hook lost and reinstalling failed (error" << GetLastError() << ")";
						}
					}
				}
			}
		}
		TranslateMessage(&msg);
		DispatchMessageW(&msg);
	}

	listen(false);
	if (sink != nullptr) DestroyWindow(sink);
	for (int i = 0; i < 200 && foregroundThreadId.load() == 0; i++) Sleep(5);
	if (foregroundThreadId.load() != 0) PostThreadMessageW(foregroundThreadId.load(), WM_QUIT, 0, 0);
	foregroundThread.join();
	UnhookWindowsHookEx(hook);

	gHeld.fill({});
	gTapCandidate = 0;
	gHoldActive = 0;
}

} // namespace

uint8_t modifierBit(DWORD vk) {
	switch (vk) {
	case VK_LWIN:
	case VK_RWIN: return ModSuper;
	case VK_CONTROL:
	case VK_LCONTROL:
	case VK_RCONTROL: return ModCtrl;
	case VK_MENU:
	case VK_LMENU:
	case VK_RMENU: return ModAlt;
	case VK_SHIFT:
	case VK_LSHIFT:
	case VK_RSHIFT: return ModShift;
	default: return 0;
	}
}

bool KeyboardHook::start(HWND target, UINT messageBase) {
	gTarget.store(target);
	gMessageBase.store(messageBase);

	if (gThread != nullptr && !gFailed.load()) return true;

	if (gThread != nullptr) {
		gThread->join();
		delete gThread;
	}

	gThreadId.store(0);
	gStopRequested.store(false);
	gFailed.store(false);
	gThread = new std::thread(&hookThreadMain);
	return true;
}

void KeyboardHook::stop() {
	if (gThread == nullptr) return;

	gStopRequested.store(true);
	auto threadId = gThreadId.load();
	if (threadId != 0) PostThreadMessageW(threadId, WM_QUIT, 0, 0);

	gThread->join();
	delete gThread;
	gThread = nullptr;
	gTarget.store(nullptr);
}

bool KeyboardHook::isRunning() { return gThread != nullptr && !gFailed.load(); }
bool KeyboardHook::foregroundBlocked() { return gForegroundBlocked.load(); }
bool KeyboardHook::gameActive() { return gGameForeground.load(); }
void KeyboardHook::setSessionLocked(bool locked) { gSessionLocked.store(locked); }

void KeyboardHook::setSnapshot(std::shared_ptr<const HookSnapshot> snapshot) {
	gSnapshot.store(std::move(snapshot), std::memory_order_release);
}

uint32_t KeyboardHook::takePostFailures() { return gPostFailures.exchange(0, std::memory_order_relaxed); }

void KeyboardHook::noteSuperChord() { gSuperChord.store(true); }

void KeyboardHook::maskAlt() { injectMask(); }

void KeyboardHook::maskSuper() {
	if (!gSuperChord.exchange(true)) injectMask();
}

bool KeyboardHook::sendKey(uint8_t vk) {
	auto scan = static_cast<WORD>(MapVirtualKeyW(vk, MAPVK_VK_TO_VSC));
	auto extended = isExtendedKey(vk);

	std::array<INPUT, 2> inputs {
	    keyInput(vk, false, scan, extended),
	    keyInput(vk, true, scan, extended),
	};

	return SendInput(static_cast<UINT>(inputs.size()), inputs.data(), sizeof(INPUT)) == inputs.size();
}

bool KeyboardHook::sendChord(uint8_t mods, uint8_t vk, int times) {
	struct Group {
		uint8_t bit;
		uint8_t left;
		uint8_t right;
	};

	static constexpr std::array<Group, 4> groups {{
	    {.bit = ModCtrl, .left = VK_LCONTROL, .right = VK_RCONTROL},
	    {.bit = ModAlt, .left = VK_LMENU, .right = VK_RMENU},
	    {.bit = ModShift, .left = VK_LSHIFT, .right = VK_RSHIFT},
	    {.bit = ModSuper, .left = VK_LWIN, .right = VK_RWIN},
	}};

	std::vector<INPUT> lift;
	std::vector<INPUT> press;
	std::vector<INPUT> restore;
	auto masked = false;

	for (const auto& group: groups) {
		if ((mods & group.bit) != 0) {
			if (!isDown(group.left) && !isDown(group.right)) {
				press.push_back(chordInput(group.left, false));
			}

			continue;
		}

		for (auto key: {group.left, group.right}) {
			if (!isDown(key)) continue;
			lift.push_back(chordInput(key, true));
			restore.push_back(chordInput(key, false));
			masked = masked || group.bit == ModSuper || group.bit == ModAlt;
		}
	}

	std::vector<INPUT> inputs;
	auto mask = [&inputs]() {
		inputs.push_back(keyInput(KeyboardHook::MASK_KEY, false));
		inputs.push_back(keyInput(KeyboardHook::MASK_KEY, true));
	};

	if (masked) mask();
	inputs.insert(inputs.end(), lift.begin(), lift.end());
	inputs.insert(inputs.end(), press.begin(), press.end());

	for (auto i = 0; i < times; i++) {
		inputs.push_back(chordInput(vk, false));
		inputs.push_back(chordInput(vk, true));
	}

	for (auto input = press.rbegin(); input != press.rend(); ++input) {
		input->ki.dwFlags |= KEYEVENTF_KEYUP;
		inputs.push_back(*input);
	}

	inputs.insert(inputs.end(), restore.begin(), restore.end());
	if (masked) mask();

	return SendInput(static_cast<UINT>(inputs.size()), inputs.data(), sizeof(INPUT)) == inputs.size();
}

} // namespace qs::windows::hotkeys
