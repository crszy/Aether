#include "menu_capture.hpp"
#include <atomic>
#include <functional>
#include <future>
#include <optional>
#include <string>
#include <thread>

#include <qlist.h>
#include <qstring.h>
#include <qt_windows.h>
#include <qtypes.h>

namespace qs::windows::services::systray {

namespace {

constexpr wchar_t MENU_CLASS[] = L"#32768";
constexpr UINT MN_GET_HMENU = 0x01E1;   // MN_GETHMENU: asks a menu window for its menu
constexpr UINT MN_SELECT_ITEM = 0x01E5; // MN_SELECTITEM: highlights the item at a position
constexpr UINT REPLY_TIMEOUT_MS = 500;
constexpr int CLOSE_TIMEOUT_MS = 500;
constexpr int MAX_DEPTH = 4;
constexpr int OFFSCREEN = -32000;

// One menu operation at a time: two would take each other's menus.
std::atomic_flag operationRunning = ATOMIC_FLAG_INIT; // NOLINT

class Operation {
public:
	Operation(): owned(!operationRunning.test_and_set()) {}
	~Operation() {
		if (this->owned) operationRunning.clear();
	}
	Q_DISABLE_COPY_MOVE(Operation);

	[[nodiscard]] explicit operator bool() const { return this->owned; }

private:
	bool owned;
};

LRESULT CALLBACK holdKeys(int code, WPARAM wParam, LPARAM lParam) {
	// releases pass, so a key already down doesn't stay stuck
	if (code == HC_ACTION && (wParam == WM_KEYDOWN || wParam == WM_SYSKEYDOWN)) return 1;
	return CallNextHookEx(nullptr, code, wParam, lParam);
}

// While a menu is hidden nothing typed may reach it: a letter can pick an entry, and an app can hold the
// foreground whether or not it was allowed to. Posted keys, which drive the menu, don't pass through here.
class KeyboardShield {
public:
	KeyboardShield() {
		std::promise<DWORD> ready;
		auto id = ready.get_future();

		// a low level hook is called on the thread that installed it, which has to be reading messages
		this->thread = std::thread([&ready] {
			MSG message;
			PeekMessageW(&message, nullptr, 0, 0, PM_NOREMOVE); // creates the queue WM_QUIT goes to
			auto* hook = SetWindowsHookExW(WH_KEYBOARD_LL, &holdKeys, GetModuleHandleW(nullptr), 0);
			ready.set_value(GetCurrentThreadId());
			while (GetMessageW(&message, nullptr, 0, 0) > 0) {}
			if (hook != nullptr) UnhookWindowsHookEx(hook);
		});

		this->threadId = id.get();
	}

	~KeyboardShield() {
		PostThreadMessageW(this->threadId, WM_QUIT, 0, 0);
		this->thread.join();
	}

	Q_DISABLE_COPY_MOVE(KeyboardShield);

private:
	std::thread thread;
	DWORD threadId = 0;
};

QList<HWND> menuWindows(DWORD pid) {
	QList<HWND> windows;
	HWND window = nullptr;

	while ((window = FindWindowExW(nullptr, window, MENU_CLASS, nullptr)) != nullptr) {
		DWORD owner = 0;
		GetWindowThreadProcessId(window, &owner);
		if (owner == pid && IsWindowVisible(window)) windows.append(window);
	}

	return windows;
}

HWND waitForNewMenu(DWORD pid, const QList<HWND>& known, int timeoutMs) {
	auto deadline = GetTickCount64() + timeoutMs;

	do {
		for (auto* window: menuWindows(pid)) {
			if (!known.contains(window)) return window;
		}
		Sleep(1);
	} while (GetTickCount64() < deadline);

	return nullptr;
}

// A menu window made invisible. Undone afterwards: a menu that stays open has to be seen, and Windows may
// keep the window for a later menu.
class HiddenWindow {
public:
	explicit HiddenWindow(HWND window)
	    : window(window)
	    , exStyle(GetWindowLongPtrW(window, GWL_EXSTYLE)) {
		GetWindowRect(window, &this->rect);
		SetWindowLongPtrW(window, GWL_EXSTYLE, this->exStyle | WS_EX_LAYERED);
		this->hidden = SetLayeredWindowAttributes(window, 0, 0, LWA_ALPHA) != 0;
		// off screen too: Windows' menu fade can override the alpha
		if (this->hidden) this->move(OFFSCREEN, OFFSCREEN);
	}

	[[nodiscard]] bool isHidden() const { return this->hidden; }
	[[nodiscard]] HWND handle() const { return this->window; }

	void restore() const {
		if (this->hidden) SetLayeredWindowAttributes(this->window, 0, 255, LWA_ALPHA);
		SetWindowLongPtrW(this->window, GWL_EXSTYLE, this->exStyle);
		if (this->hidden) this->move(this->rect.left, this->rect.top);
		RedrawWindow(this->window, nullptr, nullptr, RDW_INVALIDATE | RDW_ERASE | RDW_FRAME);
	}

private:
	void move(int x, int y) const {
		SetWindowPos(this->window, nullptr, x, y, 0, 0, SWP_NOSIZE | SWP_NOZORDER | SWP_NOACTIVATE);
	}

	HWND window;
	LONG_PTR exStyle;
	RECT rect {};
	bool hidden = false;
};

HMENU menuOf(HWND window) {
	auto deadline = GetTickCount64() + REPLY_TIMEOUT_MS;

	// a menu window can be on screen shortly before it knows its menu
	do {
		DWORD_PTR reply = 0;
		if (!SendMessageTimeoutW(
		        window,
		        MN_GET_HMENU,
		        0,
		        0,
		        SMTO_ABORTIFHUNG,
		        REPLY_TIMEOUT_MS,
		        &reply
		    ))
		{
			return nullptr;
		}

		auto* menu = reinterpret_cast<HMENU>(reply); // NOLINT
		if (menu != nullptr && GetMenuItemCount(menu) > 0) return menu;
		Sleep(2);
	} while (IsWindow(window) && GetTickCount64() < deadline);

	return nullptr;
}

QString itemText(HMENU menu, int index) {
	MENUITEMINFOW info {};
	info.cbSize = sizeof(info);
	info.fMask = MIIM_STRING;
	if (!GetMenuItemInfoW(menu, index, TRUE, &info) || info.cch == 0) return {};

	std::wstring buffer(info.cch + 1, L'\0');
	info.dwTypeData = buffer.data();
	info.cch = static_cast<UINT>(buffer.size());
	if (!GetMenuItemInfoW(menu, index, TRUE, &info)) return {};

	return QString::fromWCharArray(buffer.data(), static_cast<qsizetype>(info.cch));
}

QList<CapturedEntry> readMenu(HMENU menu, int depth = 0) {
	QList<CapturedEntry> entries;
	auto count = GetMenuItemCount(menu);

	for (auto i = 0; i < count; i++) {
		MENUITEMINFOW info {};
		info.cbSize = sizeof(info);
		info.fMask = MIIM_FTYPE | MIIM_STATE | MIIM_SUBMENU;
		if (!GetMenuItemInfoW(menu, i, TRUE, &info)) return {}; // indexes have to stay the menu's

		CapturedEntry entry;
		entry.separator = (info.fType & MFT_SEPARATOR) != 0;
		entry.enabled = (info.fState & MFS_DISABLED) == 0;
		entry.checked = (info.fState & MFS_CHECKED) != 0;
		entry.radio = (info.fType & MFT_RADIOCHECK) != 0;
		entry.submenu = info.hSubMenu != nullptr;
		if (!entry.separator) entry.text = cleanMenuText(itemText(menu, i));
		if (info.hSubMenu != nullptr && depth < MAX_DEPTH) {
			entry.children = readMenu(info.hSubMenu, depth + 1);
		}

		entries.append(entry);
	}

	return entries;
}

// A menu is worth drawing when everything that can be clicked in it has a name, submenus included. A submenu
// the app only fills once it opens reads as empty.
bool readable(const QList<CapturedEntry>& entries) {
	auto named = false;

	for (const auto& entry: entries) {
		if (entry.separator) continue;
		if (!entry.text.isEmpty()) named = true;
		else if (entry.enabled) return false;

		if (entry.enabled && entry.submenu && !readable(entry.children)) return false;
	}

	return named;
}

void closeMenu(HWND window) {
	auto deadline = GetTickCount64() + CLOSE_TIMEOUT_MS;

	while (IsWindowVisible(window) && GetTickCount64() < deadline) {
		PostMessageW(window, WM_KEYDOWN, VK_ESCAPE, 0);

		for (auto i = 0; i < 50 && IsWindowVisible(window); i++) Sleep(2);
	}
}

int highlightedItem(HMENU menu) {
	auto count = GetMenuItemCount(menu);

	for (auto i = 0; i < count; i++) {
		MENUITEMINFOW info {};
		info.cbSize = sizeof(info);
		info.fMask = MIIM_STATE;
		if (GetMenuItemInfoW(menu, i, TRUE, &info) && (info.fState & MFS_HILITE) != 0) return i;
	}

	return -1;
}

// The highlight is set outright and not walked there with arrow keys: keys waiting at a slow app would move
// it again after it was checked, and Enter would click another item.
bool highlightItem(HWND window, HMENU menu, int index) {
	if (index < 0 || index >= GetMenuItemCount(menu)) return false;

	DWORD_PTR reply = 0;
	if (!SendMessageTimeoutW(
	        window,
	        MN_SELECT_ITEM,
	        index,
	        0,
	        SMTO_ABORTIFHUNG,
	        REPLY_TIMEOUT_MS,
	        &reply
	    ))
	{
		return false;
	}

	return highlightedItem(menu) == index;
}

bool stillReads(HMENU menu, const MenuStep& step) {
	MENUITEMINFOW info {};
	info.cbSize = sizeof(info);
	info.fMask = MIIM_STATE;

	return GetMenuItemInfoW(menu, step.index, TRUE, &info) && (info.fState & MFS_DISABLED) == 0
	    && cleanMenuText(itemText(menu, step.index)) == step.text;
}

} // namespace

QString cleanMenuText(const QString& raw) {
	auto tab = raw.indexOf(u'\t');
	auto text = tab == -1 ? raw : raw.first(tab);

	QString clean;
	clean.reserve(text.size());

	for (qsizetype i = 0; i < text.size(); i++) {
		// "&x" underlines x; "&&" is a literal ampersand
		if (text.at(i) == u'&' && ++i == text.size()) break;
		clean.append(text.at(i));
	}

	return clean;
}

std::optional<QList<CapturedEntry>>
captureMenu(DWORD pid, const std::function<void()>& open, int timeoutMs) {
	auto operation = Operation();
	if (!operation) return std::nullopt;

	auto shield = KeyboardShield();
	auto known = menuWindows(pid);
	open();

	auto* window = waitForNewMenu(pid, known, timeoutMs);
	if (window == nullptr) return std::nullopt;

	auto hidden = HiddenWindow(window);
	auto* menu = hidden.isHidden() ? menuOf(window) : nullptr;
	auto entries = menu == nullptr ? QList<CapturedEntry>() : readMenu(menu);

	if (!readable(entries)) {
		hidden.restore(); // the app's own menu is the one to use
		return std::nullopt;
	}

	closeMenu(window);
	hidden.restore();
	return entries;
}

bool replayMenuSelection(
    DWORD pid,
    const std::function<void()>& open,
    const QList<MenuStep>& path,
    const std::function<void()>& beforeClick,
    int timeoutMs
) {
	auto operation = Operation();
	if (!operation || path.isEmpty()) return false;

	auto shield = KeyboardShield();
	auto known = menuWindows(pid);
	open();

	QList<HiddenWindow> levels; // the menu and the submenus opened on the way
	auto clicked = false;

	for (const auto& step: path) {
		auto* window = waitForNewMenu(pid, known, timeoutMs);
		if (window == nullptr) break;

		known.append(window);
		levels.append(HiddenWindow(window));
		// a menu that can't be hidden is left for the user
		if (!levels.last().isHidden()) {
			levels.last().restore();
			return false;
		}

		auto* menu = menuOf(window);
		if (menu == nullptr || !highlightItem(window, menu, step.index) || !stillReads(menu, step))
			break;

		if (&step != &path.last()) {
			PostMessageW(window, WM_KEYDOWN, VK_RIGHT, 0);
		} else {
			if (beforeClick) beforeClick();
			if (highlightedItem(menu) != step.index) break;
			PostMessageW(window, WM_KEYDOWN, VK_RETURN, 0);

			auto deadline = GetTickCount64() + CLOSE_TIMEOUT_MS;
			while (IsWindowVisible(window) && GetTickCount64() < deadline) Sleep(2);
			clicked = !IsWindowVisible(window);
		}
	}

	if (!clicked) {
		for (auto i = levels.size() - 1; i >= 0; i--) closeMenu(levels.at(i).handle());
	}

	for (const auto& level: levels) level.restore();
	return clicked;
}

} // namespace qs::windows::services::systray
