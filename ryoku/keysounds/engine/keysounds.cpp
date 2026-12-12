// Aether (AGPL-3.0-or-later). ryoku-keysounds for Windows: a sound on every key press, in every app.
//
// The Windows twin of Ryoku's niri engine (ref: ryoku/keysounds/main.rs) and Hyprland plugin
// (ryoku/hyprland/plugins/keysounds/main.cpp). Same profiles (directories of WAVs named by role: down-N, up-N,
// space-N, enter-N, backspace-N and their -up), same settings file keys (enabled, profile, volume, release).
//
// - Keys come from a low-level keyboard hook. The hook only posts a message and always passes the key on
//   (CallNextHookEx), so a slow sound can never hold up typing; injected keys and auto-repeat are ignored.
// - Sound goes through XAudio2 (built into Windows): every sample is decoded once into memory and played on a
//   small pool of voices, so fast typing overlaps instead of cutting off.
// - Settings: %LOCALAPPDATA%\Aether\ryoku\keysounds.conf, re-read within a second of a change.
//   Profiles: %LOCALAPPDATA%\Aether\ryoku\keysounds\<name> (yours) then <exe>\..\..\share\keysounds\<name>.
// - One copy runs (named mutex). It ends with the process that started it (Aether's shell), so a crashed shell
//   never leaves keys clicking.
//
// Build: g++ -O2 -municode -mwindows -static -o ryoku-keysounds.exe keysounds.cpp -lole32
#define WIN32_LEAN_AND_MEAN
#define _WIN32_WINNT 0x0A00
#include <windows.h>
#include <tlhelp32.h>
#include <xaudio2.h>
#include <cstdint>
#include <cstdio>
#include <map>
#include <random>
#include <string>
#include <vector>

namespace {

const UINT WM_KS_KEY = WM_APP + 1;      // wParam: vk, lParam: 1 = released
const UINT_PTR TIMER_POLL = 1;
const int VOICES = 16;

struct Sample {
    WAVEFORMATEX fmt{};
    std::vector<uint8_t> data;
};

struct Settings {
    std::wstring profile = L"cherry-mx-brown";
    float volume = 0.6f;
    bool release = true;
};

std::wstring g_conf, g_userDir, g_shippedDir;
FILETIME g_confTime{};
Settings g_set;
std::map<std::wstring, std::vector<Sample>> g_bank;   // role -> variants
WAVEFORMATEX g_fmt{};
bool g_haveFmt = false;
IXAudio2* g_xa = nullptr;
IXAudio2MasteringVoice* g_master = nullptr;
IXAudio2SourceVoice* g_voice[VOICES] = {};
int g_next = 0;
bool g_down[256] = {};
volatile LONG g_audioLost = 0;
HANDLE g_parent = nullptr;
DWORD g_thread = 0;
std::mt19937 g_rng{std::random_device{}()};

std::wstring envDir(const wchar_t* name) {
    wchar_t buf[MAX_PATH];
    DWORD n = GetEnvironmentVariableW(name, buf, MAX_PATH);
    return (n > 0 && n < MAX_PATH) ? std::wstring(buf, n) : std::wstring();
}

std::wstring exeDir() {
    wchar_t buf[MAX_PATH];
    DWORD n = GetModuleFileNameW(nullptr, buf, MAX_PATH);
    std::wstring p(buf, n);
    size_t s = p.find_last_of(L"\\/");
    return s == std::wstring::npos ? L"." : p.substr(0, s);
}

std::wstring trim(const std::wstring& s) {
    size_t a = s.find_first_not_of(L" \t\r\n"), b = s.find_last_not_of(L" \t\r\n");
    return a == std::wstring::npos ? L"" : s.substr(a, b - a + 1);
}

bool readFile(const std::wstring& path, std::string& out) {
    HANDLE h = CreateFileW(path.c_str(), GENERIC_READ, FILE_SHARE_READ | FILE_SHARE_WRITE | FILE_SHARE_DELETE, nullptr,
                           OPEN_EXISTING, 0, nullptr);
    if (h == INVALID_HANDLE_VALUE) return false;
    LARGE_INTEGER sz;
    bool ok = GetFileSizeEx(h, &sz) && sz.QuadPart < (16 << 20);
    if (ok) {
        out.resize(static_cast<size_t>(sz.QuadPart));
        DWORD got = 0;
        ok = out.empty() || (ReadFile(h, &out[0], static_cast<DWORD>(out.size()), &got, nullptr) && got == out.size());
    }
    CloseHandle(h);
    return ok;
}

// key=value lines; unknown keys and bad values keep the default
Settings readSettings() {
    Settings s;
    std::string raw;
    if (!readFile(g_conf, raw)) return s;
    int wn = MultiByteToWideChar(CP_UTF8, 0, raw.data(), static_cast<int>(raw.size()), nullptr, 0);
    std::wstring text(wn, L'\0');
    if (wn) MultiByteToWideChar(CP_UTF8, 0, raw.data(), static_cast<int>(raw.size()), &text[0], wn);
    size_t pos = 0;
    while (pos <= text.size()) {
        size_t nl = text.find(L'\n', pos);
        std::wstring line = text.substr(pos, nl == std::wstring::npos ? std::wstring::npos : nl - pos);
        pos = nl == std::wstring::npos ? text.size() + 1 : nl + 1;
        size_t eq = line.find(L'=');
        if (eq == std::wstring::npos) continue;
        std::wstring k = trim(line.substr(0, eq)), v = trim(line.substr(eq + 1));
        if (k == L"profile" && !v.empty() && v.find_first_of(L"\\/:") == std::wstring::npos && v != L".." && v != L".")
            s.profile = v;
        else if (k == L"volume") {
            float f = static_cast<float>(_wtof(v.c_str()));
            s.volume = f < 0 ? 0 : (f > 1 ? 1 : f);
        } else if (k == L"release")
            s.release = (v == L"true" || v == L"1");
    }
    return s;
}

// a RIFF/WAVE file with 16-bit PCM (what ryoku-keysounds-import writes: 48 kHz mono s16)
bool loadWav(const std::wstring& path, Sample& out) {
    std::string b;
    if (!readFile(path, b) || b.size() < 12 || b.compare(0, 4, "RIFF") || b.compare(8, 4, "WAVE")) return false;
    bool haveFmt = false;
    size_t p = 12;
    while (p + 8 <= b.size()) {
        uint32_t len;
        memcpy(&len, b.data() + p + 4, 4);
        size_t body = p + 8;
        if (body + len > b.size()) len = static_cast<uint32_t>(b.size() - body);
        if (!b.compare(p, 4, "fmt ") && len >= 16) {
            uint16_t tag, ch, bits, align;
            uint32_t rate;
            memcpy(&tag, b.data() + body, 2);
            memcpy(&ch, b.data() + body + 2, 2);
            memcpy(&rate, b.data() + body + 4, 4);
            memcpy(&align, b.data() + body + 12, 2);
            memcpy(&bits, b.data() + body + 14, 2);
            if ((tag != WAVE_FORMAT_PCM && tag != 0xFFFE) || bits != 16 || ch < 1 || ch > 2) return false;
            out.fmt.wFormatTag = WAVE_FORMAT_PCM;
            out.fmt.nChannels = ch;
            out.fmt.nSamplesPerSec = rate;
            out.fmt.wBitsPerSample = 16;
            out.fmt.nBlockAlign = static_cast<WORD>(ch * 2);
            out.fmt.nAvgBytesPerSec = rate * ch * 2;
            haveFmt = true;
            (void)align;
        } else if (!b.compare(p, 4, "data") && haveFmt) {
            out.data.assign(b.begin() + body, b.begin() + body + (len - len % out.fmt.nBlockAlign));
            return !out.data.empty();
        }
        p = body + len + (len & 1);
    }
    return false;
}

std::wstring profileDir(const std::wstring& name) {
    for (const std::wstring& base : {g_userDir, g_shippedDir}) {
        std::wstring d = base + L"\\" + name;
        DWORD a = GetFileAttributesW(d.c_str());
        if (a != INVALID_FILE_ATTRIBUTES && (a & FILE_ATTRIBUTE_DIRECTORY)) return d;
    }
    return L"";
}

// files named <role>-<n>.wav: "down" must not take "down-up"-style names, so the rest must be digits
void loadBank(const std::wstring& name) {
    g_bank.clear();
    g_haveFmt = false;
    std::wstring dir = profileDir(name);
    if (dir.empty() && name != L"cherry-mx-brown") dir = profileDir(L"cherry-mx-brown");
    if (dir.empty()) return;
    WIN32_FIND_DATAW fd;
    HANDLE h = FindFirstFileW((dir + L"\\*.wav").c_str(), &fd);
    if (h == INVALID_HANDLE_VALUE) return;
    do {
        std::wstring f = fd.cFileName;
        std::wstring stem = f.substr(0, f.size() - 4);
        size_t dash = stem.find_last_of(L'-');
        if (dash == std::wstring::npos || dash + 1 >= stem.size() ||
            stem.find_first_not_of(L"0123456789", dash + 1) != std::wstring::npos)
            continue;
        std::wstring role = stem.substr(0, dash);
        for (auto& c : role) c = static_cast<wchar_t>(towlower(c));
        Sample s;
        if (!loadWav(dir + L"\\" + f, s)) continue;
        if (!g_haveFmt) {
            g_fmt = s.fmt;
            g_haveFmt = true;
        } else if (s.fmt.nChannels != g_fmt.nChannels || s.fmt.nSamplesPerSec != g_fmt.nSamplesPerSec)
            continue;   // one voice format per profile; the importer writes them all alike
        g_bank[role].push_back(std::move(s));
    } while (FindNextFileW(h, &fd));
    FindClose(h);
}

struct EngineCb : IXAudio2EngineCallback {
    void STDMETHODCALLTYPE OnProcessingPassStart() override {}
    void STDMETHODCALLTYPE OnProcessingPassEnd() override {}
    void STDMETHODCALLTYPE OnCriticalError(HRESULT) override { InterlockedExchange(&g_audioLost, 1); }
} g_cb;

void closeAudio() {
    for (auto& v : g_voice)
        if (v) {
            v->DestroyVoice();
            v = nullptr;
        }
    if (g_master) {
        g_master->DestroyVoice();
        g_master = nullptr;
    }
    if (g_xa) {
        g_xa->UnregisterForCallbacks(&g_cb);
        g_xa->Release();
        g_xa = nullptr;
    }
}

bool openAudio() {
    closeAudio();
    InterlockedExchange(&g_audioLost, 0);
    if (!g_haveFmt) return false;
    static HMODULE lib = LoadLibraryW(L"xaudio2_9.dll");
    using CreateFn = HRESULT(WINAPI*)(IXAudio2**, UINT32, XAUDIO2_PROCESSOR);
    static auto create = lib ? reinterpret_cast<CreateFn>(GetProcAddress(lib, "XAudio2Create")) : nullptr;
    if (!create || FAILED(create(&g_xa, 0, XAUDIO2_DEFAULT_PROCESSOR))) return false;
    g_xa->RegisterForCallbacks(&g_cb);
    // no device id: the default output, which XAudio2 2.9 follows when Windows' default changes
    if (FAILED(g_xa->CreateMasteringVoice(&g_master, XAUDIO2_DEFAULT_CHANNELS, XAUDIO2_DEFAULT_SAMPLERATE, 0, nullptr,
                                          nullptr, AudioCategory_SoundEffects))) {
        closeAudio();
        return false;
    }
    for (auto& v : g_voice)
        if (FAILED(g_xa->CreateSourceVoice(&v, &g_fmt))) v = nullptr;
    return true;
}

void play(const std::vector<Sample>& set) {
    if (set.empty() || !g_master) return;
    const Sample& s = set[std::uniform_int_distribution<size_t>(0, set.size() - 1)(g_rng)];
    // the next voice in turn; if it is still sounding, the oldest press is the one to cut
    for (int tries = 0; tries < VOICES; ++tries) {
        IXAudio2SourceVoice* v = g_voice[g_next];
        g_next = (g_next + 1) % VOICES;
        if (!v) continue;
        XAUDIO2_VOICE_STATE st;
        v->GetState(&st, XAUDIO2_VOICE_NOSAMPLESPLAYED);
        if (st.BuffersQueued > 0 && tries < VOICES - 1) continue;
        if (st.BuffersQueued > 0) {
            v->Stop(0);
            v->FlushSourceBuffers();
        }
        XAUDIO2_BUFFER buf{};
        buf.AudioBytes = static_cast<UINT32>(s.data.size());
        buf.pAudioData = s.data.data();
        buf.Flags = XAUDIO2_END_OF_STREAM;
        v->SetVolume(g_set.volume);
        if (SUCCEEDED(v->SubmitSourceBuffer(&buf))) v->Start(0);
        return;
    }
}

// the key's own role when the profile records it, else the generic press or release
void onKey(DWORD vk, bool released) {
    if (InterlockedCompareExchange(&g_audioLost, 0, 0)) openAudio();
    if (released && !g_set.release) return;
    const wchar_t* role = nullptr;
    if (vk == VK_SPACE) role = L"space";
    else if (vk == VK_RETURN) role = L"enter";
    else if (vk == VK_BACK) role = L"backspace";
    if (role) {
        std::wstring r = released ? std::wstring(role) + L"-up" : role;
        auto it = g_bank.find(r);
        if (it != g_bank.end() && !it->second.empty()) return play(it->second);
    }
    auto it = g_bank.find(released ? L"up" : L"down");
    if (it != g_bank.end()) play(it->second);
}

LRESULT CALLBACK hookProc(int code, WPARAM wp, LPARAM lp) {
    if (code == HC_ACTION) {
        auto* k = reinterpret_cast<KBDLLHOOKSTRUCT*>(lp);
        if (!(k->flags & LLKHF_INJECTED) && k->vkCode < 256) {
            bool up = (wp == WM_KEYUP || wp == WM_SYSKEYUP);
            bool down = (wp == WM_KEYDOWN || wp == WM_SYSKEYDOWN);
            if (down && !g_down[k->vkCode]) {
                g_down[k->vkCode] = true;
                PostThreadMessageW(g_thread, WM_KS_KEY, k->vkCode, 0);
            } else if (up && g_down[k->vkCode]) {
                g_down[k->vkCode] = false;
                PostThreadMessageW(g_thread, WM_KS_KEY, k->vkCode, 1);
            }
        }
    }
    return CallNextHookEx(nullptr, code, wp, lp);
}

void reloadIfChanged(bool force) {
    WIN32_FILE_ATTRIBUTE_DATA a{};
    FILETIME t{};
    if (GetFileAttributesExW(g_conf.c_str(), GetFileExInfoStandard, &a)) t = a.ftLastWriteTime;
    if (!force && CompareFileTime(&t, &g_confTime) == 0) return;
    g_confTime = t;
    Settings next = readSettings();
    bool newProfile = force || next.profile != g_set.profile;
    g_set = next;
    if (newProfile) {
        closeAudio();
        loadBank(g_set.profile);
        openAudio();
    }
}

// the process that started this one (Aether's shell), held by handle so a reused PID can never stand in for it
HANDLE openParent() {
    DWORD me = GetCurrentProcessId(), parent = 0;
    HANDLE snap = CreateToolhelp32Snapshot(TH32CS_SNAPPROCESS, 0);
    if (snap == INVALID_HANDLE_VALUE) return nullptr;
    PROCESSENTRY32W pe{sizeof(pe)};
    for (BOOL ok = Process32FirstW(snap, &pe); ok; ok = Process32NextW(snap, &pe))
        if (pe.th32ProcessID == me) {
            parent = pe.th32ParentProcessID;
            break;
        }
    CloseHandle(snap);
    if (!parent) return nullptr;
    HANDLE h = OpenProcess(SYNCHRONIZE | PROCESS_QUERY_LIMITED_INFORMATION, FALSE, parent);
    if (!h) return nullptr;
    FILETIME pc, mc, x1, x2, x3, x4;
    if (!GetProcessTimes(h, &pc, &x1, &x2, &x3) || !GetProcessTimes(GetCurrentProcess(), &mc, &x2, &x3, &x4) ||
        CompareFileTime(&pc, &mc) > 0) {   // created after us: the PID was reused, not our parent
        CloseHandle(h);
        return nullptr;
    }
    return h;
}

}  // namespace

int WINAPI wWinMain(HINSTANCE, HINSTANCE, PWSTR cmd, int) {
    HANDLE mutex = CreateMutexW(nullptr, TRUE, L"Local\\AetherRyokuKeysounds");
    if (GetLastError() == ERROR_ALREADY_EXISTS) return 0;
    bool keepAlone = cmd && wcsstr(cmd, L"--no-parent");

    std::wstring local = envDir(L"LOCALAPPDATA");
    g_conf = local + L"\\Aether\\ryoku\\keysounds.conf";
    g_userDir = local + L"\\Aether\\ryoku\\keysounds";
    g_shippedDir = exeDir() + L"\\..\\share\\keysounds";
    CreateDirectoryW((local + L"\\Aether").c_str(), nullptr);
    CreateDirectoryW((local + L"\\Aether\\ryoku").c_str(), nullptr);
    CreateDirectoryW(g_userDir.c_str(), nullptr);

    CoInitializeEx(nullptr, COINIT_MULTITHREADED);
    g_thread = GetCurrentThreadId();
    if (!keepAlone) g_parent = openParent();
    reloadIfChanged(true);

    MSG m;
    PeekMessageW(&m, nullptr, WM_USER, WM_USER, PM_NOREMOVE);   // make the thread's queue before the hook posts to it
    HHOOK hook = SetWindowsHookExW(WH_KEYBOARD_LL, hookProc, GetModuleHandleW(nullptr), 0);
    if (!hook) return 1;
    SetTimer(nullptr, TIMER_POLL, 1000, nullptr);

    while (GetMessageW(&m, nullptr, 0, 0) > 0) {
        if (m.message == WM_KS_KEY)
            onKey(static_cast<DWORD>(m.wParam), m.lParam != 0);
        else if (m.message == WM_CLOSE || m.message == WM_QUIT)
            break;   // QProcess::terminate (the switch going off) posts WM_CLOSE to this thread
        else if (m.message == WM_TIMER) {
            if (g_parent && WaitForSingleObject(g_parent, 0) == WAIT_OBJECT_0) break;
            reloadIfChanged(false);
            if (InterlockedCompareExchange(&g_audioLost, 0, 0)) openAudio();
        } else
            DispatchMessageW(&m);
    }
    UnhookWindowsHookEx(hook);
    closeAudio();
    CoUninitialize();
    if (g_parent) CloseHandle(g_parent);
    ReleaseMutex(mutex);
    return 0;
}
