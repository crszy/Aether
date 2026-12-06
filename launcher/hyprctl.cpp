// hyprctl.exe: Hyprland's hyprctl for Caelestia on Windows. Talks to the running shell (services/HyprConf.qml) over qs ipc.
//   hyprctl dispatch workspace 2        hyprctl reload          hyprctl keyword general:gaps_in 10
//   hyprctl clients | workspaces | activewindow | activeworkspace | monitors | binds | notes | version
//   hyprctl getoption general:layout    hyprctl batch "dispatch workspace 1 ; keyword general:gaps_out 0"
// flags: -j -r -q --batch -i/--instance <sig|index>; rollinglog -f follows. Lives in <package>\qs\, next to qs.exe; console program.
#include <windows.h>
#include <string>
#include <vector>
#include <cstdio>
#include <io.h>
#include <fcntl.h>
#include "aetherconfig.hpp"

static std::wstring quote(const std::wstring& a) {
    if (!a.empty() && a.find_first_of(L" \t\"") == std::wstring::npos) return a;
    std::wstring r = L"\"";
    size_t bs = 0;
    for (wchar_t c : a) {
        if (c == L'\\') { bs++; continue; }
        if (c == L'"') r.append(bs * 2 + 1, L'\\'); else r.append(bs, L'\\');
        bs = 0; r += c;
    }
    r.append(bs * 2, L'\\'); r += L'"';
    return r;
}

static std::wstring trim(const std::wstring& s) {
    size_t a = s.find_first_not_of(L" \t"), b = s.find_last_not_of(L" \t");
    return a == std::wstring::npos ? L"" : s.substr(a, b - a + 1);
}

static std::wstring g_qs, g_shell;

static int call(const std::vector<std::wstring>& args) {
    std::wstring cmd = quote(g_qs) + L" ipc -p " + quote(g_shell) + L" call hyprctl";
    for (auto& a : args) cmd += L" " + quote(a);
    STARTUPINFOW si{}; si.cb = sizeof si;
    si.dwFlags = STARTF_USESTDHANDLES;
    si.hStdInput = GetStdHandle(STD_INPUT_HANDLE);
    si.hStdOutput = GetStdHandle(STD_OUTPUT_HANDLE);
    si.hStdError = GetStdHandle(STD_ERROR_HANDLE);
    PROCESS_INFORMATION pi{};
    if (!CreateProcessW(g_qs.c_str(), cmd.data(), nullptr, nullptr, TRUE, CREATE_NO_WINDOW, nullptr, nullptr, &si, &pi)) {
        fwprintf(stderr, L"hyprctl: could not start %ls\n", g_qs.c_str());
        return 127;
    }
    WaitForSingleObject(pi.hProcess, INFINITE);
    DWORD code = 1; GetExitCodeProcess(pi.hProcess, &code);
    CloseHandle(pi.hThread); CloseHandle(pi.hProcess);
    return static_cast<int>(code);
}

// one request: "dispatch workspace 2", "keyword general:gaps_in 5", "clients" ...
static int request(std::vector<std::wstring> w) {
    if (w.empty()) return 0;
    const std::wstring c = w[0];
    if (c == L"dispatch") {
        std::wstring rest;
        for (size_t i = 1; i < w.size(); i++) rest += (i > 1 ? L" " : L"") + w[i];
        return call({L"dispatch", rest});
    }
    if (c == L"keyword") {
        if (w.size() < 3) { fwprintf(stderr, L"hyprctl keyword <option> <value>\n"); return 2; }
        std::wstring v;
        for (size_t i = 2; i < w.size(); i++) v += (i > 2 ? L" " : L"") + w[i];
        return call({L"keyword", w[1], v});
    }
    if (c == L"getoption") {
        if (w.size() < 2) { fwprintf(stderr, L"hyprctl getoption <option>\n"); return 2; }
        return call({L"getoption", w[1]});
    }
    static const wchar_t* plain[] = {L"reload", L"clients", L"workspaces", L"activewindow", L"activeworkspace",
                                     L"monitors", L"binds", L"notes", L"version"};
    for (auto p : plain) if (c == p) return call({c});
    fwprintf(stderr, L"hyprctl: unknown request '%ls'\n", c.c_str());
    return 2;
}

// The Hyprland window manager (komorebi --hyprland, the Rust one) serves Hyprland's own request socket as a named
// pipe called "$XDG_RUNTIME_DIR/hypr/$HYPRLAND_INSTANCE_SIGNATURE/.socket.sock" (defaults: %TEMP%, "aether").
// When it runs, hyprctl talks to it directly - exactly like Hyprland's hyprctl. Returns false when it is not there.
static std::wstring envOr(const wchar_t* name, const std::wstring& fallback) {
    wchar_t buf[4096]; DWORD n = GetEnvironmentVariableW(name, buf, 4096);
    return (n > 0 && n < 4096) ? std::wstring(buf, n) : fallback;
}


static bool g_quiet = false;

// every running instance: the request pipes named "<runtime>/hypr/<signature>/.socket.sock"
static std::vector<std::wstring> instances() {
    std::vector<std::wstring> out;
    WIN32_FIND_DATAW fd;
    HANDLE f = FindFirstFileW(L"\\\\.\\pipe\\*", &fd);
    if (f == INVALID_HANDLE_VALUE) return out;
    do {
        std::wstring n = fd.cFileName;
        for (auto& c : n) if (c == L'\\') c = L'/';   // listed with backslashes
        const std::wstring tail = L"/.socket.sock";
        size_t h = n.rfind(L"/hypr/");
        if (h == std::wstring::npos || n.size() < tail.size() || n.compare(n.size() - tail.size(), tail.size(), tail) != 0) continue;
        std::wstring sig = n.substr(h + 6, n.size() - tail.size() - h - 6);
        if (!sig.empty() && sig.find(L'/') == std::wstring::npos) out.push_back(sig);
    } while (FindNextFileW(f, &fd));
    FindClose(f);
    return out;
}

static std::wstring pipePath() {
    wchar_t tmp[MAX_PATH]; DWORD n = GetTempPathW(MAX_PATH, tmp);
    std::wstring temp(tmp, n);
    while (!temp.empty() && (temp.back() == L'\\' || temp.back() == L'/')) temp.pop_back();
    std::wstring runtime = envOr(L"XDG_RUNTIME_DIR", temp), sig = envOr(L"HYPRLAND_INSTANCE_SIGNATURE", L"aether");
    for (auto& c : runtime) if (c == L'\\') c = L'/';
    while (!runtime.empty() && runtime.back() == L'/') runtime.pop_back();
    std::wstring want = L"\\\\.\\pipe\\" + runtime + L"/hypr/" + sig + L"/.socket.sock";
    if (WaitNamedPipeW(want.c_str(), 1) || GetLastError() == ERROR_SEM_TIMEOUT) return want;
    // not there: the window manager may have been started with another spelling of the same folder (the short
    // C:\Users\ABCDEF~1 form of %TEMP%, or no XDG_RUNTIME_DIR at all). The signature is what names the instance, so
    // take the pipe of that signature under whatever runtime folder it was made
    const std::wstring tail = L"/hypr/" + sig + L"/.socket.sock";
    WIN32_FIND_DATAW fd;
    HANDLE f = FindFirstFileW(L"\\\\.\\pipe\\*", &fd);
    if (f != INVALID_HANDLE_VALUE) {
        do {
            std::wstring n = fd.cFileName;
            for (auto& c : n) if (c == L'\\') c = L'/';
            if (n.size() > tail.size() && _wcsicmp(n.c_str() + n.size() - tail.size(), tail.c_str()) == 0) { want = L"\\\\.\\pipe\\" + n; break; }
        } while (FindNextFileW(f, &fd));
        FindClose(f);
    }
    return want;
}

// one round trip on the request socket; false when the window manager is not running
static bool ask(const std::string& request, std::string& reply) {
    std::wstring pipe = pipePath();
    if (!WaitNamedPipeW(pipe.c_str(), 300)) return false;
    HANDLE h = CreateFileW(pipe.c_str(), GENERIC_READ | GENERIC_WRITE, 0, nullptr, OPEN_EXISTING, 0, nullptr);
    if (h == INVALID_HANDLE_VALUE) return false;
    DWORD written = 0;
    WriteFile(h, request.data(), (DWORD)request.size(), &written, nullptr);
    reply.clear();
    char buf[65536]; DWORD got = 0;
    while (ReadFile(h, buf, sizeof buf, &got, nullptr) && got > 0) reply.append(buf, got);
    CloseHandle(h);
    return true;
}

static bool realRequest(const std::string& request) {
    std::string reply;
    if (!ask(request, reply)) return false;
    if (!g_quiet) {
        fwrite(reply.data(), 1, reply.size(), stdout);
        if (reply.empty() || reply.back() != '\n') fputc('\n', stdout);
    }
    return true;
}

// --events: stream the event socket (.socket2.sock) to stdout, one "event>>data" per line, until it closes or Ctrl+C.
// What Linux scripts get from `socat -U - UNIX-CONNECT:$XDG_RUNTIME_DIR/hypr/$SIG/.socket2.sock` (the socat shim
// calls this)
static int streamEvents() {
    std::wstring pipe = pipePath();
    pipe.replace(pipe.size() - wcslen(L".socket.sock"), std::wstring::npos, L".socket2.sock");
    if (!WaitNamedPipeW(pipe.c_str(), 2000)) { fwprintf(stderr, L"hyprctl: the window manager is not running\n"); return 1; }
    HANDLE h = CreateFileW(pipe.c_str(), GENERIC_READ, 0, nullptr, OPEN_EXISTING, 0, nullptr);
    if (h == INVALID_HANDLE_VALUE) { fwprintf(stderr, L"hyprctl: could not open the event socket\n"); return 1; }
    char buf[8192]; DWORD got = 0;
    HANDLE out = GetStdHandle(STD_OUTPUT_HANDLE);
    while (ReadFile(h, buf, sizeof buf, &got, nullptr) && got > 0) {
        DWORD w = 0;
        if (!WriteFile(out, buf, got, &w, nullptr)) break;   // the reader went away (pipe closed)
    }
    CloseHandle(h);
    return 0;
}

// rollinglog -f: print the tail, then whatever is new, until Ctrl+C
static int followLog() {
    std::string last;
    for (;;) {
        std::string reply;
        if (!ask("rollinglog -n 200", reply)) { fwprintf(stderr, L"hyprctl: the window manager is not running\n"); return 1; }
        std::vector<std::string> lines;
        size_t p = 0;
        while (p < reply.size()) {
            size_t q = reply.find('\n', p);
            lines.push_back(reply.substr(p, q == std::string::npos ? std::string::npos : q - p));
            if (q == std::string::npos) break;
            p = q + 1;
        }
        size_t from = 0;
        if (!last.empty()) {
            from = lines.size();
            for (size_t i = lines.size(); i-- > 0;) if (lines[i] == last) { from = i + 1; break; }
            if (from == lines.size() && (lines.empty() || lines.back() != last)) from = 0;   // log rotated
        } else if (lines.size() > 60) {
            from = lines.size() - 60;
        }
        for (size_t i = from; i < lines.size(); i++) if (!lines[i].empty()) printf("%s\n", lines[i].c_str());
        fflush(stdout);
        for (size_t i = lines.size(); i-- > 0;) if (!lines[i].empty()) { last = lines[i]; break; }
        Sleep(500);
    }
}

static std::string utf8(const std::wstring& w) {
    int n = WideCharToMultiByte(CP_UTF8, 0, w.c_str(), (int)w.size(), nullptr, 0, nullptr, nullptr);
    std::string s(n, '\0');
    WideCharToMultiByte(CP_UTF8, 0, w.c_str(), (int)w.size(), s.data(), n, nullptr, nullptr);
    return s;
}

static const wchar_t* HELP =
    L"usage: hyprctl [(opt)flags] [command] [(opt)args]\n"
    L"\n"
    L"commands:\n"
    L"    activewindow        -> Gets the active window name and its properties\n"
    L"    activeworkspace     -> Gets the active workspace and its properties\n"
    L"    animations          -> Gets the current config's info about animations and beziers\n"
    L"    binds               -> Lists all registered binds\n"
    L"    clients             -> Lists all windows with their properties\n"
    L"    configerrors        -> Lists all current config parsing errors\n"
    L"    cursorpos           -> Gets the current cursor position in global layout coordinates\n"
    L"    decorations <window> -> Lists all decorations and their info\n"
    L"    descriptions        -> Return a JSON with all config options and their descriptions\n"
    L"    devices             -> Lists all connected keyboards and mice\n"
    L"    dismissnotify [amount] -> Dismisses all or up to amount of notifications\n"
    L"    dispatch <dispatcher> [args] -> Issue a dispatch to call a keybind dispatcher with arguments\n"
    L"    eval <lua>          -> Runs a line of the Lua config\n"
    L"    getoption <option>  -> Gets the config option status (values)\n"
    L"    getprop <window> <prop> -> Gets a window property\n"
    L"    globalshortcuts     -> Lists all global shortcuts\n"
    L"    instances           -> Lists all running instances of Hyprland with their info\n"
    L"    keyword <name> <value> -> Issue a keyword to call a config keyword dynamically\n"
    L"    kill                -> Issue a kill to get into a kill mode, where you can kill an app by clicking on it\n"
    L"    layers              -> Lists all the surface layers\n"
    L"    layouts             -> Lists all layouts available (including plugin ones)\n"
    L"    monitors [all]      -> Lists active outputs with their properties\n"
    L"    notify <icon> <time_ms> <color> <message> -> Sends a notification using the built-in notification system\n"
    L"    output              -> Allows you to add and remove fake outputs\n"
    L"    plugin              -> Issue a plugin request\n"
    L"    reload [config-only] -> Issue a reload to force reload the config\n"
    L"    rollinglog [-f]     -> Prints tail of the log (-f follows it)\n"
    L"    setcursor <theme> <size> -> Sets the cursor theme and reloads the cursor manager\n"
    L"    seterror <color> <message...> -> Sets the hyprctl error string\n"
    L"    splash              -> Get the current splash\n"
    L"    submap              -> Gets the current submap\n"
    L"    switchxkblayout <device> <cmd> -> Sets the xkb layout index for a keyboard\n"
    L"    systeminfo          -> Get system info\n"
    L"    version             -> Prints the hyprland version, meaning flags, commit and branch of build\n"
    L"    workspacerules      -> Gets the list of defined workspace rules\n"
    L"    workspaces          -> Lists all workspaces with their properties\n"
    L"\n"
    L"flags:\n"
    L"    -j                  -> Output in JSON\n"
    L"    -r                  -> Refresh state after issuing command (e.g. for updating variables)\n"
    L"    --batch             -> Execute a batch of commands, separated by ';'\n"
    L"    --instance (-i)     -> Use a specific instance. Can be either signature or index in hyprctl instances (0, 1, etc)\n"
    L"    --quiet (-q)        -> Suppress output\n";

int wmain(int argc, wchar_t** argv) {
    // Linux line ends (LF, not CRLF): scripts compare and parse hyprctl's output ($(hyprctl ...), jq, grep)
    _setmode(_fileno(stdout), _O_BINARY);
    bool json = false, batch = false, refresh = false, follow = false;
    std::wstring req;
    std::vector<std::wstring> w;   // the request words, without the flags
    for (int i = 1; i < argc; i++) {
        std::wstring a = argv[i];
        if (req.empty()) {
            if (a == L"-j" || a == L"--json") { json = true; continue; }
            if (a == L"-r" || a == L"--refresh") { refresh = true; continue; }
            if (a == L"-q" || a == L"--quiet") { g_quiet = true; continue; }
            if (a == L"--batch" || a == L"batch") { batch = true; continue; }
            if ((a == L"-i" || a == L"--instance") && i + 1 < argc) {
                std::wstring which = argv[++i];
                bool index = !which.empty() && which.find_first_not_of(L"0123456789") == std::wstring::npos;
                if (index) {
                    auto all = instances();
                    size_t n = std::stoul(which);
                    if (n >= all.size()) { fwprintf(stderr, L"hyprctl: no instance %ls\n", which.c_str()); return 1; }
                    which = all[n];
                }
                SetEnvironmentVariableW(L"HYPRLAND_INSTANCE_SIGNATURE", which.c_str());
                continue;
            }
        } else if (a == L"-j" && !batch) { json = true; continue; }
        if (!req.empty() && w.size() == 1 && w[0] == L"rollinglog" && (a == L"-f" || a == L"--follow")) { follow = true; continue; }
        req += (req.empty() ? L"" : L" ") + a;
        w.push_back(a);
    }
    if (req.empty() || req == L"-h" || req == L"--help" || req == L"help") {
        fputs(utf8(HELP).c_str(), stdout);
        return 0;
    }
    if (follow) return followLog();
    if (req == L"--events") return streamEvents();

    // the real Hyprland socket first (the Rust window manager); otherwise the shell's HyprConf service below
    std::string flags = std::string(json ? "j" : "") + (refresh ? "r" : "");
    std::string r = (batch ? "[[BATCH]]" : "") + (flags.empty() ? "" : flags + "/") + utf8(req);
    if (realRequest(r)) return 0;

    wchar_t self[MAX_PATH]; GetModuleFileNameW(nullptr, self, MAX_PATH);
    std::wstring dir(self); dir = dir.substr(0, dir.find_last_of(L'\\'));      // <package>\qs
    std::wstring pkg = dir.substr(0, dir.find_last_of(L'\\'));
    g_qs = dir + L"\\qs.exe";
    g_shell = aeShellQml(pkg);   // ~/.config/quickshell/<config>/shell.qml, else the package's

    if (batch) {
        int rc = 0;
        size_t start = 0;
        while (start <= req.size()) {
            size_t semi = req.find(L';', start);
            std::wstring one = trim(req.substr(start, semi == std::wstring::npos ? std::wstring::npos : semi - start));
            if (!one.empty()) {
                std::vector<std::wstring> parts;
                size_t p = 0;
                while (p < one.size()) {
                    size_t q = one.find(L' ', p);
                    std::wstring t = one.substr(p, q == std::wstring::npos ? std::wstring::npos : q - p);
                    if (!t.empty()) parts.push_back(t);
                    if (q == std::wstring::npos) break;
                    p = q + 1;
                }
                rc |= request(parts);
            }
            if (semi == std::wstring::npos) break;
            start = semi + 1;
        }
        return rc;
    }
    return request(w);
}
