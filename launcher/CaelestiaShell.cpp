// Aether.exe: the one program you run. Sits in the package root next to qs\, caelestia\, config\, cli\.
//   Aether.exe              start the shell (or, if it is already running, open Settings)
//   Aether.exe --settings [page]   open Settings, optionally on a page ("windows", "all settings", "panels"...)
//   Aether.exe --stop       stop the shell (its bars give the screen space back)
//   Aether.exe --restart    stop, then start
//   Aether.exe --update     look for a newer Aether on GitHub now (installed copies: runs AetherUpdate.exe --now)
//   Aether.exe --transparency   tell DWM again that transparency is allowed (only without Explorer; see below)
//   Aether.exe --sync-config    merge the package's config into ~/.config/quickshell/aether (your edits kept)
//   Aether.exe --reset-config [aether|ryoku]   move your copy aside and start from a fresh one
//   Aether.exe --cover-test [lock] [seen]   show the sign-in cover for 3 s; "lock" also locks under it like a real
//                                  sign-in does, "seen" lets screen captures see the cover
//   Aether.exe --config <name>  run another Quickshell config, ~/.config/quickshell/<name>/shell.qml (like qs -c);
//                                  remembered as windows.json "shellConfig"; --config aether goes back
// Caelestia.exe (its name until 2.5) is still shipped: the same program, it only hands over to Aether.exe next to it, so
// shortcuts, the Run entry, the sign-in shell and other programs that know the old name keep working.
// It sets up the environment Quickshell needs (DLL path, QML import paths, Qt plugins) itself, so nothing
// else has to be on PATH, and it never opens a console window.
#include <windows.h>
#include <tlhelp32.h>
#include <shellapi.h>
#include <shlobj.h>
#include <objidl.h>
#include <gdiplus.h>
#include <atomic>
#include <string>
#include <vector>
#include <map>
#include "aetherconfig.hpp"

static std::wstring g_pkg;   // package root (folder of this exe)

static std::wstring qsDir() { return g_pkg + L"\\qs"; }
// the Quickshell config that runs: ~/.config/quickshell/<windows.json shellConfig>/shell.qml, else the package's
static std::wstring cfgPath() { return aeShellQml(g_pkg); }

// ---- your own copy of Aether's config ------------------------------------------------------------------------
// Like Caelestia on Linux (a git clone in ~/.config/quickshell/caelestia that you edit), Aether's Quickshell config
// lives in ~/.config/quickshell/aether and is yours: edit any file, Quickshell reloads it live.
// First start: <package>\config is copied there. After an update (the package's config changed) the new files are
// merged in without losing your edits - <dir>\.aether\base.tsv remembers what Aether delivered last time:
//   file you never touched          -> replaced by the new version
//   file you edited, Aether didn't  -> kept
//   both changed it                 -> kept; the new version is put next to it as <file>.aether-new
//   file you deleted                -> stays deleted;   files you added -> never touched
// The result of the last update: <dir>\.aether\last-update.txt. A folder that has no .aether\ is not touched.
// Aether.exe --reset-config moves your copy aside (aether.backup-<time>) and makes a fresh one.

struct AeFile { unsigned long long size = 0, hash = 0; bool ok = false; };

static AeFile aeHashFile(const std::wstring& path) {
    AeFile r;
    HANDLE f = CreateFileW(aeLong(path).c_str(), GENERIC_READ, FILE_SHARE_READ | FILE_SHARE_WRITE | FILE_SHARE_DELETE, nullptr, OPEN_EXISTING,
                           FILE_FLAG_SEQUENTIAL_SCAN, nullptr);
    if (f == INVALID_HANDLE_VALUE) return r;
    unsigned long long h = 1469598103934665603ULL;   // FNV-1a 64
    static char buf[1 << 16]; DWORD got = 0;
    while (ReadFile(f, buf, sizeof buf, &got, nullptr) && got) {
        for (DWORD i = 0; i < got; i++) { h ^= (unsigned char)buf[i]; h *= 1099511628211ULL; }
        r.size += got;
    }
    CloseHandle(f);
    r.hash = h; r.ok = true;
    return r;
}

// every file under root (relative paths), plus a stamp of all names/sizes/times (cheap "did anything change")
static void aeWalk(const std::wstring& root, const std::wstring& rel, std::vector<std::wstring>& out, unsigned long long& stamp) {
    WIN32_FIND_DATAW fd;
    HANDLE h = FindFirstFileW(aeLong(root + (rel.empty() ? L"" : L"\\" + rel) + L"\\*").c_str(), &fd);
    if (h == INVALID_HANDLE_VALUE) return;
    do {
        std::wstring n = fd.cFileName;
        if (n == L"." || n == L"..") continue;
        std::wstring r = rel.empty() ? n : rel + L"\\" + n;
        if (fd.dwFileAttributes & FILE_ATTRIBUTE_DIRECTORY) { aeWalk(root, r, out, stamp); continue; }
        out.push_back(r);
        for (wchar_t c : r) { stamp ^= (unsigned)c; stamp *= 1099511628211ULL; }
        stamp ^= ((unsigned long long)fd.nFileSizeHigh << 32) | fd.nFileSizeLow; stamp *= 1099511628211ULL;
        stamp ^= ((unsigned long long)fd.ftLastWriteTime.dwHighDateTime << 32) | fd.ftLastWriteTime.dwLowDateTime; stamp *= 1099511628211ULL;
    } while (FindNextFileW(h, &fd));
    FindClose(h);
}

static std::string aeUtf8(const std::wstring& w) {
    int n = WideCharToMultiByte(CP_UTF8, 0, w.data(), (int)w.size(), nullptr, 0, nullptr, nullptr);
    std::string s(n, '\0'); WideCharToMultiByte(CP_UTF8, 0, w.data(), (int)w.size(), s.data(), n, nullptr, nullptr);
    return s;
}
static std::wstring aeWide(const std::string& s) {
    int n = MultiByteToWideChar(CP_UTF8, 0, s.data(), (int)s.size(), nullptr, 0);
    std::wstring w(n, L'\0'); MultiByteToWideChar(CP_UTF8, 0, s.data(), (int)s.size(), w.data(), n);
    return w;
}
static std::string aeReadAll(const std::wstring& path) {
    HANDLE f = CreateFileW(path.c_str(), GENERIC_READ, FILE_SHARE_READ, nullptr, OPEN_EXISTING, 0, nullptr);
    if (f == INVALID_HANDLE_VALUE) return {};
    LARGE_INTEGER sz{}; GetFileSizeEx(f, &sz);
    std::string s((size_t)sz.QuadPart, '\0'); DWORD got = 0;
    if (!s.empty()) ReadFile(f, s.data(), (DWORD)s.size(), &got, nullptr);
    CloseHandle(f); s.resize(got);
    return s;
}
static bool aeWriteAll(const std::wstring& path, const std::string& s) {
    std::wstring tmp = path + L".tmp";
    HANDLE f = CreateFileW(tmp.c_str(), GENERIC_WRITE, 0, nullptr, CREATE_ALWAYS, 0, nullptr);
    if (f == INVALID_HANDLE_VALUE) return false;
    DWORD put = 0; bool ok = WriteFile(f, s.data(), (DWORD)s.size(), &put, nullptr) && put == s.size();
    CloseHandle(f);
    return ok && MoveFileExW(tmp.c_str(), path.c_str(), MOVEFILE_REPLACE_EXISTING);
}
// make a folder and its parents (works past 260 characters, unlike SHCreateDirectoryExW)
static void aeMkdirs(const std::wstring& dir) {
    const std::wstring l = aeLong(dir);
    if (GetFileAttributesW(l.c_str()) != INVALID_FILE_ATTRIBUTES) return;
    size_t slash = dir.find_last_of(L"\\/");
    if (slash != std::wstring::npos && slash > 2) aeMkdirs(dir.substr(0, slash));
    CreateDirectoryW(l.c_str(), nullptr);
}
static bool aeCopy(const std::wstring& from, const std::wstring& to) {
    size_t slash = to.find_last_of(L"\\/");
    if (slash != std::wstring::npos) aeMkdirs(to.substr(0, slash));
    SetFileAttributesW(aeLong(to).c_str(), FILE_ATTRIBUTE_NORMAL);
    return CopyFileW(aeLong(from).c_str(), aeLong(to).c_str(), FALSE) != 0;
}

// merge a package folder (src) into ~/.config/quickshell/<name> (force: even when the package looks unchanged)
static void syncOne(const std::wstring& src, const std::wstring& name, bool force) {
    const std::wstring dst = aeUserConfigDir(name), meta = dst + L"\\.aether";
    if (!aeExists(src + L"\\shell.qml")) return;
    if (aeExists(dst) && !aeExists(meta)) return;    // a folder you made yourself: not ours to change
    aeMkdirs(meta);   // not SHCreateDirectoryExW: that fails past 260 characters, and the merge then never happens

    std::vector<std::wstring> files; unsigned long long stamp = 1469598103934665603ULL;
    aeWalk(src, L"", files, stamp);
    wchar_t hex[32]; swprintf(hex, 32, L"%016llx", stamp);
    const std::string stampText = aeUtf8(hex);
    if (!force && aeReadAll(meta + L"\\stamp") == stampText && aeExists(dst + L"\\shell.qml")) return;

    std::map<std::wstring, AeFile> base;             // what Aether delivered last time
    {
        std::string t = aeReadAll(meta + L"\\base.tsv");
        size_t p = 0;
        while (p < t.size()) {
            size_t e = t.find('\n', p); if (e == std::string::npos) e = t.size();
            std::string line = t.substr(p, e - p); p = e + 1;
            size_t a = line.find('\t'), b = a == std::string::npos ? a : line.find('\t', a + 1);
            if (b == std::string::npos) continue;
            AeFile f; f.ok = true;
            f.hash = strtoull(line.substr(0, a).c_str(), nullptr, 16);
            f.size = strtoull(line.substr(a + 1, b - a - 1).c_str(), nullptr, 10);
            base[aeWide(line.substr(b + 1))] = f;
        }
    }

    // shell.qml last: a half-finished first copy must not look like a working config
    for (size_t i = 0; i < files.size(); i++)
        if (_wcsicmp(files[i].c_str(), L"shell.qml") == 0) { std::swap(files[i], files.back()); break; }

    std::map<std::wstring, AeFile> next;
    std::vector<std::wstring> conflicts, kept, failed;
    int added = 0, updated = 0, removed = 0;
    auto same = [](const AeFile& a, const AeFile& b) { return a.ok && b.ok && a.size == b.size && a.hash == b.hash; };
    for (const auto& rel : files) {
        AeFile nw = aeHashFile(src + L"\\" + rel);
        if (!nw.ok) continue;
        next[rel] = nw;
        const std::wstring mine = dst + L"\\" + rel;
        auto it = base.find(rel);
        const bool known = it != base.end();
        if (!aeExists(mine)) {
            if (known) continue;                     // you deleted it: it stays deleted
            if (aeCopy(src + L"\\" + rel, mine)) added++; else failed.push_back(rel);
            continue;
        }
        AeFile cur = aeHashFile(mine);
        if (same(cur, nw)) continue;
        if (known && same(cur, it->second)) {        // untouched by you: take the new one
            if (aeCopy(src + L"\\" + rel, mine)) updated++; else failed.push_back(rel);
        } else if (known && same(nw, it->second)) {  // only you changed it
            kept.push_back(rel);
        } else {                                     // both changed (or yours was there before we started)
            if (aeCopy(src + L"\\" + rel, mine + L".aether-new")) conflicts.push_back(rel); else failed.push_back(rel);
        }
    }
    for (const auto& [rel, was] : base) {            // gone from Aether: removed if you never touched it
        if (next.count(rel)) continue;
        const std::wstring mine = dst + L"\\" + rel;
        if (aeExists(mine) && same(aeHashFile(mine), was) && DeleteFileW(aeLong(mine).c_str())) removed++;
    }

    std::string tsv;
    for (const auto& [rel, f] : next) {
        char line[64]; snprintf(line, sizeof line, "%016llx\t%llu\t", f.hash, f.size);
        tsv += line + aeUtf8(rel) + "\n";
    }
    aeWriteAll(meta + L"\\base.tsv", tsv);
    if (failed.empty()) aeWriteAll(meta + L"\\stamp", stampText);   // else try again next start

    SYSTEMTIME st; GetLocalTime(&st);
    char head[256];
    snprintf(head, sizeof head, "Config update %04d-%02d-%02d %02d:%02d\nadded %d, updated %d, removed %d, your edits kept %d, both changed %d, failed %d\n",
             st.wYear, st.wMonth, st.wDay, st.wHour, st.wMinute, added, updated, removed, (int)kept.size(), (int)conflicts.size(), (int)failed.size());
    std::string rep = head;
    if (!conflicts.empty()) {
        rep += "\nBoth you and the update changed these. Yours is unchanged; the new version is <file>.aether-new next to it.\n"
               "Merge what you want from it into yours, then delete the .aether-new file:\n";
        for (const auto& r : conflicts) rep += "  " + aeUtf8(r) + "\n";
    }
    if (!kept.empty()) { rep += "\nYour edits (the update did not change these):\n"; for (const auto& r : kept) rep += "  " + aeUtf8(r) + "\n"; }
    if (!failed.empty()) { rep += "\nCould not copy (tried again next start):\n"; for (const auto& r : failed) rep += "  " + aeUtf8(r) + "\n"; }
    aeWriteAll(meta + L"\\last-update.txt", rep);
}

// the configs Aether ships: Aether itself (Caelestia + the ported DMS / Noctalia / end-4 / Zenith inside it) and
// Ryoku (its own Quickshell instance, started by Aether's RyokuHost)
static void syncConfig(bool force) {
    syncOne(g_pkg + L"\\config", L"aether", force);
    syncOne(g_pkg + L"\\ryoku\\shell", L"ryoku", force);
}

// windows.json "shellConfig" = name (the shell must not be running: it rewrites that file)
static bool setConfigName(const std::wstring& name) {
    const std::wstring dir = aeEnv(L"USERPROFILE") + L"\\.config\\caelestia", file = dir + L"\\windows.json";
    std::string s = aeReadAll(file), v = "\"" + aeUtf8(name) + "\"";
    size_t k = s.find("\"shellConfig\"");
    if (k != std::string::npos) {
        size_t q1 = s.find('"', s.find(':', k + 13));
        size_t q2 = q1 == std::string::npos ? q1 : s.find('"', q1 + 1);
        if (q2 == std::string::npos) return false;
        s.replace(q1, q2 - q1 + 1, v);
    } else {
        size_t b = s.find('{');
        if (b == std::string::npos) s = "{\n    \"shellConfig\": " + v + "\n}\n";
        else {
            size_t nx = s.find_first_not_of(" \t\r\n", b + 1);
            s.insert(b + 1, "\n    \"shellConfig\": " + v + (nx != std::string::npos && s[nx] == '}' ? "" : ","));
        }
    }
    aeMkdirs(dir);
    return aeWriteAll(file, s);
}

// move ~/.config/quickshell/<name> aside and make a fresh copy
static bool resetConfig(const std::wstring& name) {
    const std::wstring dst = aeUserConfigDir(name);
    if (aeExists(dst)) {
        SYSTEMTIME st; GetLocalTime(&st);
        wchar_t suffix[64]; swprintf(suffix, 64, L".backup-%04d%02d%02d-%02d%02d%02d", st.wYear, st.wMonth, st.wDay, st.wHour, st.wMinute, st.wSecond);
        if (!MoveFileExW(dst.c_str(), (dst + suffix).c_str(), 0)) return false;
    }
    syncConfig(true);
    return true;
}

static void setupEnv() {
    const std::wstring q = qsDir();
    // ask for the size first: over 32k the one-shot call leaves the buffer untouched and returns the needed size, so
    // the old code built PATH out of uninitialised stack
    std::wstring old;
    DWORD need = GetEnvironmentVariableW(L"PATH", nullptr, 0);
    if (need > 0) {
        old.resize(need);
        DWORD n = GetEnvironmentVariableW(L"PATH", old.data(), need);
        old.resize(n);
    }
    std::wstring path = q + L";" + g_pkg + L"\\caelestia\\lib;" + old;
    SetEnvironmentVariableW(L"PATH", path.c_str());
    SetEnvironmentVariableW(L"QML_IMPORT_PATH", (q + L"\\qml_modules;" + q + L"\\shims;" + g_pkg + L"\\caelestia\\qml;" + q + L"\\qml").c_str());
    SetEnvironmentVariableW(L"QT_PLUGIN_PATH", (q + L"\\plugins").c_str());
    SetEnvironmentVariableW(L"CAELESTIA_PACKAGE_DIR", g_pkg.c_str());
    // Hyprland IPC: where the Hyprland window manager (komorebi --hyprland, started by the shell, so it inherits
    // these) serves Hyprland's sockets, and where the shells' Hyprland code (Caelestia, Quickshell) looks for them:
    // $XDG_RUNTIME_DIR/hypr/$HYPRLAND_INSTANCE_SIGNATURE. Forward slashes: they become a named pipe's name.
    if (!GetEnvironmentVariableW(L"HYPRLAND_INSTANCE_SIGNATURE", nullptr, 0))
        SetEnvironmentVariableW(L"HYPRLAND_INSTANCE_SIGNATURE", L"aether");
    if (!GetEnvironmentVariableW(L"XDG_RUNTIME_DIR", nullptr, 0)) {
        wchar_t tmp[MAX_PATH]; DWORD n = GetTempPathW(MAX_PATH, tmp);
        std::wstring runtime(tmp, n);
        while (!runtime.empty() && (runtime.back() == L'\\' || runtime.back() == L'/')) runtime.pop_back();
        for (auto& c : runtime) if (c == L'\\') c = L'/';
        SetEnvironmentVariableW(L"XDG_RUNTIME_DIR", runtime.c_str());
    }
    // the folder must exist: clients check it before connecting to the pipes
    {
        wchar_t rt[MAX_PATH], sig[256];
        GetEnvironmentVariableW(L"XDG_RUNTIME_DIR", rt, MAX_PATH);
        GetEnvironmentVariableW(L"HYPRLAND_INSTANCE_SIGNATURE", sig, 256);
        std::wstring dir = std::wstring(rt) + L"/hypr";
        CreateDirectoryW(dir.c_str(), nullptr);
        CreateDirectoryW((dir + L"/" + sig).c_str(), nullptr);
    }
}

// is a qs.exe / qsw.exe from THIS package running?
static bool running() {
    bool found = false;
    HANDLE snap = CreateToolhelp32Snapshot(TH32CS_SNAPPROCESS, 0);
    if (snap == INVALID_HANDLE_VALUE) return false;
    PROCESSENTRY32W pe{}; pe.dwSize = sizeof pe;
    const std::wstring prefix = qsDir() + L"\\";
    for (BOOL ok = Process32FirstW(snap, &pe); ok && !found; ok = Process32NextW(snap, &pe)) {
        if (_wcsicmp(pe.szExeFile, L"qsw.exe") && _wcsicmp(pe.szExeFile, L"qs.exe")) continue;
        HANDLE h = OpenProcess(PROCESS_QUERY_LIMITED_INFORMATION, FALSE, pe.th32ProcessID);
        if (!h) continue;
        wchar_t img[MAX_PATH]; DWORD len = MAX_PATH;
        if (QueryFullProcessImageNameW(h, 0, img, &len) && _wcsnicmp(img, prefix.c_str(), prefix.size()) == 0) found = true;
        CloseHandle(h);
    }
    CloseHandle(snap);
    return found;
}

// run qs.exe <args> hidden and wait (ipc / kill)
// %LOCALAPPDATA% from Windows itself: a process started through WMI (start-aether.ps1, so it outlives a tool's job)
// gets no LOCALAPPDATA variable, and the log / stop mark went nowhere
static std::wstring aeLocalAppData() {
    PWSTR p = nullptr;
    std::wstring r;
    if (SUCCEEDED(SHGetKnownFolderPath(FOLDERID_LocalAppData, 0, nullptr, &p)) && p) r = p;
    if (p) CoTaskMemFree(p);
    if (r.empty()) r = aeEnv(L"USERPROFILE") + L"\\AppData\\Local";
    return r;
}
// a line in %LOCALAPPDATA%\AetherShell\launcher.log (switching configs runs with no window to show errors in)
static void aeLog(const std::wstring& m) {
    const std::wstring dir = aeLocalAppData() + L"\\AetherShell";
    CreateDirectoryW(dir.c_str(), nullptr);
    HANDLE f = CreateFileW((dir + L"\\launcher.log").c_str(), FILE_APPEND_DATA, FILE_SHARE_READ | FILE_SHARE_WRITE, nullptr, OPEN_ALWAYS, 0, nullptr);
    if (f == INVALID_HANDLE_VALUE) return;
    SYSTEMTIME t; GetLocalTime(&t);
    wchar_t ts[32]; swprintf(ts, 32, L"%04d-%02d-%02d %02d:%02d:%02d ", t.wYear, t.wMonth, t.wDay, t.wHour, t.wMinute, t.wSecond);
    std::wstring line = ts + m + L"\r\n";
    int n = WideCharToMultiByte(CP_UTF8, 0, line.c_str(), (int)line.size(), nullptr, 0, nullptr, nullptr);
    std::string u(n, '\0'); WideCharToMultiByte(CP_UTF8, 0, line.c_str(), (int)line.size(), u.data(), n, nullptr, nullptr);
    DWORD w = 0; WriteFile(f, u.data(), (DWORD)u.size(), &w, nullptr); CloseHandle(f);
}
static DWORD runQs(const std::wstring& args, DWORD waitMs) {
    std::wstring exe = qsDir() + L"\\qs.exe";
    std::wstring cmd = L"\"" + exe + L"\" " + args;
    STARTUPINFOW si{}; si.cb = sizeof si;
    PROCESS_INFORMATION pi{};
    if (!CreateProcessW(exe.c_str(), cmd.data(), nullptr, nullptr, FALSE, CREATE_NO_WINDOW, nullptr, g_pkg.c_str(), &si, &pi)) return 127;
    WaitForSingleObject(pi.hProcess, waitMs);
    DWORD code = 1; GetExitCodeProcess(pi.hProcess, &code);
    CloseHandle(pi.hThread); CloseHandle(pi.hProcess);
    return code;
}

// `qs ipc ... call <target> <fn>`: 0 only when the call really reached a handler. qs prints "Target not found." /
// "No running instances" and still exits 0, so the exit code alone said Settings had opened under a shell without
// Aether's (SekaiPop, 2026-12-07) and the "Switch back to Aether?" offer never came. A call that hangs is killed.
static DWORD runQsIpc(const std::wstring& args, DWORD waitMs) {
    std::wstring exe = qsDir() + L"\\qs.exe";
    std::wstring cmd = L"\"" + exe + L"\" ipc " + args;
    SECURITY_ATTRIBUTES sa{sizeof sa, nullptr, TRUE};
    HANDLE rd = nullptr, wr = nullptr;
    if (!CreatePipe(&rd, &wr, &sa, 1 << 16)) return 127;
    SetHandleInformation(rd, HANDLE_FLAG_INHERIT, 0);
    STARTUPINFOW si{}; si.cb = sizeof si; si.dwFlags = STARTF_USESTDHANDLES;
    si.hStdOutput = wr; si.hStdError = wr; si.hStdInput = GetStdHandle(STD_INPUT_HANDLE);
    PROCESS_INFORMATION pi{};
    if (!CreateProcessW(exe.c_str(), cmd.data(), nullptr, nullptr, TRUE, CREATE_NO_WINDOW, nullptr, g_pkg.c_str(), &si, &pi)) {
        CloseHandle(rd); CloseHandle(wr); return 127;
    }
    CloseHandle(wr);
    DWORD code = 1;
    if (WaitForSingleObject(pi.hProcess, waitMs) == WAIT_TIMEOUT) TerminateProcess(pi.hProcess, 1);
    else GetExitCodeProcess(pi.hProcess, &code);
    std::string out; char buf[4096]; DWORD n = 0, avail = 0;
    while (PeekNamedPipe(rd, nullptr, 0, nullptr, &avail, nullptr) && avail && ReadFile(rd, buf, sizeof buf, &n, nullptr) && n)
        out.append(buf, n);
    CloseHandle(rd); CloseHandle(pi.hThread); CloseHandle(pi.hProcess);
    if (code == 0 && (out.find("not found") != std::string::npos || out.find("No running") != std::string::npos ||
                      out.find("No such") != std::string::npos))
        code = 2;
    return code;
}

// ---- running as administrator or not ------------------------------------------------------------------------
// windows.json "runAsAdmin": true  -> the shell runs as administrator (asks UAC once), so it can tile and move
//                                     administrator windows too; apps it starts still run as normal apps.
// false (default)                  -> the shell always runs as a normal app, even when Aether.exe was started
//                                     from an administrator terminal.
static bool selfElevated() {
    HANDLE t = nullptr; TOKEN_ELEVATION e{}; DWORD n = 0;
    if (!OpenProcessToken(GetCurrentProcess(), TOKEN_QUERY, &t)) return false;
    bool ok = GetTokenInformation(t, TokenElevation, &e, sizeof e, &n) && e.TokenIsElevated;
    CloseHandle(t);
    return ok;
}

static bool wantAdmin() {
    wchar_t home[MAX_PATH]; if (!GetEnvironmentVariableW(L"USERPROFILE", home, MAX_PATH)) return false;
    HANDLE f = CreateFileW((std::wstring(home) + L"\\.config\\caelestia\\windows.json").c_str(), GENERIC_READ, FILE_SHARE_READ | FILE_SHARE_WRITE,
                           nullptr, OPEN_EXISTING, 0, nullptr);
    if (f == INVALID_HANDLE_VALUE) return false;
    char buf[65536]; DWORD got = 0; ReadFile(f, buf, sizeof buf - 1, &got, nullptr); CloseHandle(f);
    buf[got] = 0;
    std::string s(buf);
    size_t k = s.find("\"runAsAdmin\"");
    if (k == std::string::npos) return false;
    size_t v = s.find_first_not_of(" \t\r\n:", k + 12);
    return v != std::string::npos && s.compare(v, 4, "true") == 0;
}

// start a process with explorer's (normal) token - used when we are elevated but the shell should not be
static bool startUnelevated(const std::wstring& cmdIn) {
    // explorer's token, or (no explorer - Caelestia is the shell) sihost.exe's: both run as the normal user
    HWND shell = GetShellWindow(); DWORD pid = 0;
    if (shell) GetWindowThreadProcessId(shell, &pid);
    if (!pid) {
        DWORD session = 0; ProcessIdToSessionId(GetCurrentProcessId(), &session);
        HANDLE snap = CreateToolhelp32Snapshot(TH32CS_SNAPPROCESS, 0);
        PROCESSENTRY32W pe{}; pe.dwSize = sizeof pe;
        for (BOOL ok = Process32FirstW(snap, &pe); ok && !pid; ok = Process32NextW(snap, &pe)) {
            DWORD s = 0;
            if (_wcsicmp(pe.szExeFile, L"sihost.exe") == 0 && ProcessIdToSessionId(pe.th32ProcessID, &s) && s == session) pid = pe.th32ProcessID;
        }
        CloseHandle(snap);
    }
    if (!pid) return false;
    HANDLE p = OpenProcess(PROCESS_QUERY_LIMITED_INFORMATION, FALSE, pid); if (!p) return false;
    HANDLE t = nullptr, dup = nullptr;
    bool ok = OpenProcessToken(p, TOKEN_DUPLICATE, &t)
           && DuplicateTokenEx(t, TOKEN_QUERY | TOKEN_ASSIGN_PRIMARY | TOKEN_DUPLICATE | TOKEN_ADJUST_DEFAULT | TOKEN_ADJUST_SESSIONID,
                               nullptr, SecurityImpersonation, TokenPrimary, &dup);
    if (t) CloseHandle(t); CloseHandle(p);
    if (!ok) return false;
    // our environment (PATH, QML_IMPORT_PATH ... from setupEnv) goes along
    LPWCH env = GetEnvironmentStringsW();
    std::wstring cmd = cmdIn;
    STARTUPINFOW si{}; si.cb = sizeof si; PROCESS_INFORMATION pi{};
    ok = CreateProcessWithTokenW(dup, 0, nullptr, cmd.data(), CREATE_UNICODE_ENVIRONMENT, env, g_pkg.c_str(), &si, &pi);
    FreeEnvironmentStringsW(env); CloseHandle(dup);
    if (ok) { CloseHandle(pi.hThread); CloseHandle(pi.hProcess); }
    return ok;
}

// ---- transparency without Explorer --------------------------------------------------------------------------------
// DWM draws acrylic, blur-behind and host-backdrop windows only when the session's WNF state
// WNF_IMSN_TRANSPARENCYPOLICY (0x0F950324A3BC4035, one DWORD, 1 = allowed) says so. Explorer publishes it at sign-in
// and when the Personalization "Transparency effects" switch changes; with Aether as the sign-in shell nobody did, so
// every acrylic window (Terminal, Alacritty, Aether's own) was drawn flat gray (found 2026-11-22). Aether publishes it
// instead - only when Explorer's shell (Progman) is not there, from HKCU ...\Themes\Personalize EnableTransparency.
// The state's security descriptor lets the interactive user write it; no privilege, no injection.
// (Mica/tabbed also need the blurred wallpaper surface Explorer hands to DWM - not done here, they stay flat.)
static const wchar_t* kPersonalizeKey = L"Software\\Microsoft\\Windows\\CurrentVersion\\Themes\\Personalize";
static DWORD transparencySetting() {
    DWORD v = 0, size = sizeof v;
    if (RegGetValueW(HKEY_CURRENT_USER, kPersonalizeKey, L"EnableTransparency", RRF_RT_REG_DWORD, nullptr, &v, &size) != ERROR_SUCCESS) return 1;
    return v ? 1 : 0;
}
static void publishTransparency(const wchar_t* why) {
    if (FindWindowW(L"Progman", nullptr) != nullptr) return;   // Explorer's shell runs: it publishes it itself
    typedef LONG (NTAPI *UpdateWnf)(const ULONGLONG*, const void*, ULONG, const void*, const void*, ULONG, ULONG);
    UpdateWnf update = reinterpret_cast<UpdateWnf>(GetProcAddress(GetModuleHandleW(L"ntdll.dll"), "NtUpdateWnfStateData"));
    if (!update) return;
    static const ULONGLONG kTransparencyPolicy = 0x0F950324A3BC4035ULL;
    const DWORD on = transparencySetting();
    const LONG st = update(&kTransparencyPolicy, &on, sizeof on, nullptr, nullptr, 0, 0);
    wchar_t hex[16]; swprintf(hex, 16, L"0x%08X", static_cast<unsigned>(st));
    aeLog(std::wstring(L"transparency policy = ") + (on ? L"1" : L"0") + L" (" + why + L"), status " + hex);
}
static DWORD WINAPI followTransparency(LPVOID) {   // in the watcher: the Settings switch takes effect without Explorer
    HKEY key; if (RegOpenKeyExW(HKEY_CURRENT_USER, kPersonalizeKey, 0, KEY_NOTIFY | KEY_QUERY_VALUE, &key) != ERROR_SUCCESS) return 0;
    HANDLE ev = CreateEventW(nullptr, FALSE, FALSE, nullptr);
    DWORD last = transparencySetting();
    while (ev && RegNotifyChangeKeyValue(key, FALSE, REG_NOTIFY_CHANGE_LAST_SET, ev, TRUE) == ERROR_SUCCESS
           && WaitForSingleObject(ev, INFINITE) == WAIT_OBJECT_0) {
        const DWORD now = transparencySetting();
        if (now != last) publishTransparency(L"setting changed");
        last = now;
    }
    if (ev) CloseHandle(ev);
    RegCloseKey(key);
    return 0;
}

// ---- the watcher: Aether.exe --watch stays with the running shell. Windows Error Reporting is off on this PC, so a
// shell that dies hard (heap corruption, fail-fast) left no trace and the desktop just went empty (2026-11-21). The
// watcher writes how it ended to launcher.log and starts it again - unless Aether stopped it on purpose (stop() leaves
// a "stopping" mark), or it keeps dying (3 restarts in 10 minutes, then it gives up and says so).
// A shell that hangs never ends by itself (2026-12-15: 88 minutes without a bar after Windows ran out of memory), so the
// watcher also asks it for a sign of life and ends one that stays silent.
#ifndef AE_WATCH_MUTEX   // a test build watches its own shell next to the real one, and does not wait minutes
#define AE_WATCH_MUTEX L"Local\\AetherShellWatch"
#define AE_HANG_GRACE 120000   // loading takes ~20 s, longer on a bad day: no questions before this
#define AE_HANG_EVERY 30000
#define AE_HANG_RETRY 15000
#define AE_HANG_REPLY 10000
#endif
static const int HANG_STRIKES = 4;   // silent this many times in a row (~85 s) = hung, not busy
static std::wstring stoppingMark() { return aeLocalAppData() + L"\\AetherShell\\stopping"; }
static void markStopping() {
    CreateDirectoryW((aeLocalAppData() + L"\\AetherShell").c_str(), nullptr);
    HANDLE f = CreateFileW(stoppingMark().c_str(), GENERIC_WRITE, 0, nullptr, CREATE_ALWAYS, 0, nullptr);
    if (f != INVALID_HANDLE_VALUE) CloseHandle(f);
}
static bool stoppedOnPurpose() {   // a mark from the last 60 s
    WIN32_FILE_ATTRIBUTE_DATA d{};
    if (!GetFileAttributesExW(stoppingMark().c_str(), GetFileExInfoStandard, &d)) return false;
    FILETIME now; GetSystemTimeAsFileTime(&now);
    ULARGE_INTEGER a{}, b{}; a.LowPart = d.ftLastWriteTime.dwLowDateTime; a.HighPart = d.ftLastWriteTime.dwHighDateTime;
    b.LowPart = now.dwLowDateTime; b.HighPart = now.dwHighDateTime;
    return b.QuadPart - a.QuadPart < 60ULL * 10000000ULL;
}
static HANDLE openShell(DWORD* pidOut) {   // this package's running qsw.exe / qs.exe (the shell)
    HANDLE found = nullptr;
    HANDLE snap = CreateToolhelp32Snapshot(TH32CS_SNAPPROCESS, 0);
    if (snap == INVALID_HANDLE_VALUE) return nullptr;
    PROCESSENTRY32W pe{}; pe.dwSize = sizeof pe;
    const std::wstring prefix = qsDir() + L"\\";
    for (BOOL ok = Process32FirstW(snap, &pe); ok && !found; ok = Process32NextW(snap, &pe)) {
        if (_wcsicmp(pe.szExeFile, L"qsw.exe")) continue;
        HANDLE h = OpenProcess(PROCESS_QUERY_LIMITED_INFORMATION | SYNCHRONIZE, FALSE, pe.th32ProcessID);
        if (!h) continue;
        wchar_t img[MAX_PATH]; DWORD len = MAX_PATH;
        if (QueryFullProcessImageNameW(h, 0, img, &len) && _wcsnicmp(img, prefix.c_str(), prefix.size()) == 0) { found = h; if (pidOut) *pidOut = pe.th32ProcessID; }
        else CloseHandle(h);
    }
    CloseHandle(snap);
    return found;
}
static void spawnWatcher() {
    wchar_t self[MAX_PATH]; GetModuleFileNameW(nullptr, self, MAX_PATH);
    std::wstring cmd = L"\"" + std::wstring(self) + L"\" --watch";
    STARTUPINFOW si{}; si.cb = sizeof si; PROCESS_INFORMATION pi{};
    // out of the caller's job (the shell binds what it starts to its own lifetime): the watcher must outlive it
    if (!CreateProcessW(self, cmd.data(), nullptr, nullptr, FALSE, DETACHED_PROCESS | CREATE_BREAKAWAY_FROM_JOB, nullptr, g_pkg.c_str(), &si, &pi)
        && !CreateProcessW(self, cmd.data(), nullptr, nullptr, FALSE, DETACHED_PROCESS, nullptr, g_pkg.c_str(), &si, &pi)) return;
    CloseHandle(pi.hThread); CloseHandle(pi.hProcess);
}
// AetherUpdate.exe (installed copies only; built by the installer's make-installer.ps1) checks GitHub for a newer
// release. "--check" is the quiet kind: at most once a day, a minute after start, a window only when there is one.
// Out of the shell's job like the watcher, so stopping the shell for the update does not take the updater with it.
static void runUpdater(const wchar_t* arg) {
    const std::wstring exe = g_pkg + L"\\AetherUpdate.exe";
    if (!aeExists(exe)) return;
    std::wstring cmd = L"\"" + exe + L"\" " + arg;
    STARTUPINFOW si{}; si.cb = sizeof si; PROCESS_INFORMATION pi{};
    if (!CreateProcessW(exe.c_str(), cmd.data(), nullptr, nullptr, FALSE, DETACHED_PROCESS | CREATE_BREAKAWAY_FROM_JOB, nullptr, g_pkg.c_str(), &si, &pi)
        && !CreateProcessW(exe.c_str(), cmd.data(), nullptr, nullptr, FALSE, DETACHED_PROCESS, nullptr, g_pkg.c_str(), &si, &pi)) return;
    CloseHandle(pi.hThread); CloseHandle(pi.hProcess);
}

// Settings > Lock "Win+L opens this lock" sets Windows' DisableLockWorkstation policy (shell/modules/lock/Lock.qml)
// and marks it as Aether's. With no shell to answer Win+L it is lifted, so Win+L locks Windows again; a policy the
// user set (no mark) is left alone. The shell sets it again when it starts.
static void releaseWinLPolicy() {
    DWORD v = 0, size = sizeof v;
    if (RegGetValueW(HKEY_CURRENT_USER, L"Software\\Aether", L"OwnsLockPolicy", RRF_RT_REG_DWORD, nullptr, &v, &size) != ERROR_SUCCESS) return;
    RegDeleteKeyValueW(HKEY_CURRENT_USER, L"Software\\Microsoft\\Windows\\CurrentVersion\\Policies\\System", L"DisableLockWorkstation");
    RegDeleteKeyValueW(HKEY_CURRENT_USER, L"Software\\Aether", L"OwnsLockPolicy");
    aeLog(L"Win+L: Windows' lock is back while the shell is not running");
}

// Do the shell's windows answer? Costs nothing (no process is started), so it is asked first, also during a game.
struct AeWindows { DWORD pid; int count; bool silent; };
static BOOL CALLBACK askWindow(HWND w, LPARAM p) {
    AeWindows& a = *reinterpret_cast<AeWindows*>(p);
    DWORD pid = 0; GetWindowThreadProcessId(w, &pid);
    if (pid != a.pid || !IsWindowVisible(w)) return TRUE;
    DWORD_PTR r = 0;
    a.count++;
    if (!SendMessageTimeoutW(w, WM_NULL, 0, 0, SMTO_ABORTIFHUNG, AE_HANG_REPLY, &r) && IsWindow(w)) a.silent = true;
    return !a.silent;
}
enum class Life { Answers, Silent, Unknown };
static Life shellLife(DWORD pid) {
    AeWindows a{pid, 0, false};
    EnumWindows(askWindow, reinterpret_cast<LPARAM>(&a));
    if (a.count && !a.silent) return Life::Answers;
    // no window, or one that does not answer: `qs ipc show` is answered by the shell's main loop, whatever config runs
    std::wstring exe = qsDir() + L"\\qs.exe", cmd = L"\"" + exe + L"\" ipc --pid " + std::to_wstring(pid) + L" show";
    STARTUPINFOW si{}; si.cb = sizeof si; PROCESS_INFORMATION pi{};
    if (!CreateProcessW(exe.c_str(), cmd.data(), nullptr, nullptr, FALSE, CREATE_NO_WINDOW, nullptr, g_pkg.c_str(), &si, &pi)) return Life::Unknown;
    DWORD code = 1;
    if (WaitForSingleObject(pi.hProcess, AE_HANG_REPLY) == WAIT_TIMEOUT) TerminateProcess(pi.hProcess, 1);
    else GetExitCodeProcess(pi.hProcess, &code);
    CloseHandle(pi.hThread); CloseHandle(pi.hProcess);
    if (code >= 0x40000000) return Life::Unknown;   // qs.exe itself could not run (out of memory): says nothing about the shell
    return code == 0 ? Life::Answers : Life::Silent;
}
// wait until the shell is gone; one that hangs is ended here. deaf counts shells in a row that were ended without ever
// having answered: after two, asking is what is broken, and this only waits (a hang is better than ending it forever).
static void waitForShellEnd(HANDLE h, DWORD pid, int& deaf) {
    DWORD wait = AE_HANG_GRACE; int silent = 0; bool answered = false;
    for (;;) {
        if (WaitForSingleObject(h, deaf >= 2 ? INFINITE : wait) != WAIT_TIMEOUT) return;
        const Life life = shellLife(pid);
        if (life == Life::Answers) { answered = true; deaf = 0; silent = 0; }
        else if (life == Life::Silent) silent++;
        wait = silent ? AE_HANG_RETRY : AE_HANG_EVERY;
        if (silent < HANG_STRIKES) continue;
        silent = 0;
        if (WaitForSingleObject(h, 0) != WAIT_TIMEOUT || stoppedOnPurpose()) continue;   // --stop ends it itself
        aeLog(L"shell (pid " + std::to_wstring(pid) + L") does not answer any more - ending it");
        HANDLE k = OpenProcess(PROCESS_TERMINATE, FALSE, pid);   // still the same process: h keeps its id taken
        const bool ended = k && TerminateProcess(k, WAIT_TIMEOUT);
        if (k) CloseHandle(k);
        if (!ended) aeLog(L"  it could not be ended, error " + std::to_wstring(GetLastError()));
        if (!answered && ++deaf == 2) aeLog(L"  two shells in a row never answered: not checking any more, only watching for an exit");
    }
}

// Another copy of Aether (an install next to a portable folder, say) can be running the same config: its shell is not
// in our qs\ folder, so running() does not see it, and two shells would draw two bars. It is told apart from any other
// Quickshell by its command line, which names the config we run.
static std::wstring commandLineOf(HANDLE h) {
    typedef LONG (NTAPI *Query)(HANDLE, int, PVOID, ULONG, PULONG);
    static const Query query = (Query)(void*)GetProcAddress(GetModuleHandleW(L"ntdll.dll"), "NtQueryInformationProcess");
    struct Str { USHORT length, maximum; PWSTR buffer; };   // UNICODE_STRING, its text behind it
    std::vector<ULONGLONG> buf(8300);                       // a command line is at most 64 KB
    ULONG got = 0;
    if (!query || query(h, 60 /* ProcessCommandLineInformation */, buf.data(), (ULONG)(buf.size() * sizeof buf[0]), &got) < 0) return {};
    const Str* s = (const Str*)buf.data();
    return s->buffer ? std::wstring(s->buffer, s->length / sizeof(wchar_t)) : std::wstring();
}
static std::wstring plainPath(std::wstring s) {
    for (wchar_t& c : s) if (c == L'/') c = L'\\';
    if (!s.empty()) CharLowerBuffW(s.data(), (DWORD)s.size());
    return s;
}
static void stopOtherCopies() {
    struct Other { HANDLE h; DWORD pid; std::wstring img; };
    std::vector<Other> others;
    HANDLE snap = CreateToolhelp32Snapshot(TH32CS_SNAPPROCESS, 0);
    if (snap == INVALID_HANDLE_VALUE) return;
    PROCESSENTRY32W pe{}; pe.dwSize = sizeof pe;
    const std::wstring prefix = qsDir() + L"\\", config = plainPath(cfgPath());
    for (BOOL ok = Process32FirstW(snap, &pe); ok; ok = Process32NextW(snap, &pe)) {
        if (_wcsicmp(pe.szExeFile, L"qsw.exe")) continue;
        HANDLE h = OpenProcess(PROCESS_QUERY_LIMITED_INFORMATION | SYNCHRONIZE, FALSE, pe.th32ProcessID);
        if (!h) continue;
        wchar_t img[MAX_PATH]; DWORD len = MAX_PATH;
        if (QueryFullProcessImageNameW(h, 0, img, &len) && _wcsnicmp(img, prefix.c_str(), prefix.size())
            && plainPath(commandLineOf(h)).find(config) != std::wstring::npos)
            others.push_back({h, pe.th32ProcessID, img});
        else CloseHandle(h);
    }
    CloseHandle(snap);
    if (others.empty()) return;
    markStopping();   // its watcher leaves it stopped
    for (Other& o : others) {
        aeLog(L"another copy of Aether is running (" + o.img + L", pid " + std::to_wstring(o.pid) + L") - stopping it");
        runQs(L"kill --pid " + std::to_wstring(o.pid), 5000);   // by pid: kill -p ends just one of several, maybe ours
        if (WaitForSingleObject(o.h, 12000) == WAIT_TIMEOUT) {
            HANDLE k = OpenProcess(PROCESS_TERMINATE, FALSE, o.pid);   // still the same process: o.h keeps its id taken
            const bool ended = k && TerminateProcess(k, 0);
            aeLog(ended ? L"  it did not quit when asked - ended it" : L"  it could not be ended, error " + std::to_wstring(GetLastError()));
            if (k) CloseHandle(k);
        }
        CloseHandle(o.h);
    }
}

static bool start();
static int watchShell() {
    // one watcher: a newer one (after a switch) waits for the old one, which leaves when its shell is gone
    HANDLE mutex = CreateMutexW(nullptr, FALSE, AE_WATCH_MUTEX);
    if (!mutex || WaitForSingleObject(mutex, 20000) == WAIT_TIMEOUT) return 0;
    runUpdater(L"--check");   // once per watcher, i.e. once per Aether start (the updater itself keeps it to once a day)
    publishTransparency(L"watcher start");
    if (HANDLE t = CreateThread(nullptr, 0, followTransparency, nullptr, 0, nullptr)) CloseHandle(t);
    ULONGLONG restarts[3] = {0, 0, 0}; int next = 0, deaf = 0;
    for (;;) {
        DWORD pid = 0; HANDLE h = nullptr;
        for (int i = 0; i < 100 && !(h = openShell(&pid)); i++) Sleep(200);   // up to 20 s for it to show up
        if (!h) break;
        waitForShellEnd(h, pid, deaf);
        DWORD code = 0; GetExitCodeProcess(h, &code); CloseHandle(h);
        if (stoppedOnPurpose()) break;
        Sleep(3000);
        if (stoppedOnPurpose()) break;
        if (running()) continue;   // its crash handler (or a switch) started a new one: watch that
        wchar_t hex[16]; swprintf(hex, 16, L"0x%08X", code);
        const ULONGLONG now = GetTickCount64();
        if (restarts[next] && now - restarts[next] < 600000) {
            aeLog(L"shell (pid " + std::to_wstring(pid) + L") ended, exit " + hex + L" - it keeps dying: not starting it again (run Aether.exe)");
            break;
        }
        aeLog(L"shell (pid " + std::to_wstring(pid) + L") ended by itself, exit " + hex + L" - starting it again");
        restarts[next] = now; next = (next + 1) % 3;
        if (!start()) break;
    }
    if (!running()) releaseWinLPolicy();
    ReleaseMutex(mutex); CloseHandle(mutex);
    return 0;
}
static bool start() {
    stopOtherCopies();
    syncConfig(false);
    std::wstring exe = qsDir() + L"\\qsw.exe";
    std::wstring cmd = L"\"" + exe + L"\" -p \"" + cfgPath() + L"\"";
    const bool admin = wantAdmin(), elevated = selfElevated();
    if (admin && !elevated) {
        // ask UAC once; the elevated Aether.exe then starts the shell
        wchar_t self[MAX_PATH]; GetModuleFileNameW(nullptr, self, MAX_PATH);
        SHELLEXECUTEINFOW sei{}; sei.cbSize = sizeof sei; sei.lpVerb = L"runas"; sei.lpFile = self;
        sei.lpParameters = L"--start-elevated"; sei.nShow = SW_HIDE; sei.fMask = SEE_MASK_NOASYNC;
        if (ShellExecuteExW(&sei)) return true;   // the elevated half starts the watcher
        // UAC was declined: run as a normal app instead
    }
    if (!admin && elevated && startUnelevated(cmd)) { spawnWatcher(); return true; }
    STARTUPINFOW si{}; si.cb = sizeof si;
    PROCESS_INFORMATION pi{};
    if (!CreateProcessW(exe.c_str(), cmd.data(), nullptr, nullptr, FALSE, DETACHED_PROCESS, nullptr, g_pkg.c_str(), &si, &pi)) {
        MessageBoxW(nullptr, (L"Could not start " + exe).c_str(), L"Aether", MB_ICONERROR);
        return false;
    }
    CloseHandle(pi.hThread); CloseHandle(pi.hProcess);
    spawnWatcher();
    return true;
}

static void stop() {
    markStopping();   // the watcher leaves it stopped
    stopOtherCopies();   // first, so the kill below can only mean ours
    runQs(L"kill -p \"" + cfgPath() + L"\"", 5000);
    // A shell teardown takes ~4s here (it was 3s before, so every restart force-killed the shell
    // and could cut a windows.json write short). 12s is only ever paid when it really is slow.
    for (int i = 0; i < 120 && running(); i++) Sleep(100);
    releaseWinLPolicy();
    if (!running()) return;
    aeLog(L"stop: the shell did not quit when asked (qs kill) - ending it");
    // last resort: end this package's qs processes only
    HANDLE snap = CreateToolhelp32Snapshot(TH32CS_SNAPPROCESS, 0);
    PROCESSENTRY32W pe{}; pe.dwSize = sizeof pe;
    const std::wstring prefix = qsDir() + L"\\";
    for (BOOL ok = Process32FirstW(snap, &pe); ok; ok = Process32NextW(snap, &pe)) {
        if (_wcsicmp(pe.szExeFile, L"qsw.exe") && _wcsicmp(pe.szExeFile, L"qs.exe")) continue;
        HANDLE h = OpenProcess(PROCESS_QUERY_LIMITED_INFORMATION | PROCESS_TERMINATE, FALSE, pe.th32ProcessID);
        if (!h) continue;
        wchar_t img[MAX_PATH]; DWORD len = MAX_PATH;
        if (QueryFullProcessImageNameW(h, 0, img, &len) && _wcsnicmp(img, prefix.c_str(), prefix.size()) == 0) TerminateProcess(h, 0);
        CloseHandle(h);
    }
    CloseHandle(snap);
}

// switch to another Quickshell config (~/.config/quickshell/<name>) and run it, like `qs -c <name>` on Linux
static bool switchConfig(const std::wstring& name) {
    if (name != L"aether" && !aeExists(aeUserConfigDir(name) + L"\\shell.qml")) {
        MessageBoxW(nullptr, (L"There is no Quickshell config \"" + name + L"\".\nA config is a folder with a shell.qml in it:\n" +
                    aeUserConfigDir(name) + L"\\shell.qml").c_str(), L"Aether", MB_ICONWARNING);
        return false;
    }
    // AetherWM (tiling) keeps running whatever shell runs, like Hyprland on Linux: only the shell is swapped
    aeLog(L"switch to " + name + L": stopping " + cfgPath());
    stop();                                  // with the old name: kill -p needs the running config's path
    for (int i = 0; i < 30 && running(); i++) Sleep(100);
    if (running()) aeLog(L"  the old shell is still running");
    if (!setConfigName(name)) { aeLog(L"  could not write shellConfig to windows.json"); return false; }
    const bool ok = start();
    aeLog(ok ? L"  started " + cfgPath() : L"  start failed");
    return ok;
}

// The way out when Settings can't open (another shell without it, or a hung shell): a small menu at the pointer,
// in front of everything. It used to be a plain MessageBox that opened BEHIND the windows with no focus, so
// Super+Ctrl+Escape under SekaiPop looked like it did nothing (2026-12-07).
enum RescueChoice { RescueNone = 0, RescueRestart = 1, RescueAether = 2 };
static RescueChoice rescueMenu(const std::wstring& name, bool own) {
    HWND owner = CreateWindowExW(WS_EX_TOOLWINDOW | WS_EX_TOPMOST, L"STATIC", L"Aether", WS_POPUP, 0, 0, 0, 0,
                                 nullptr, nullptr, GetModuleHandleW(nullptr), nullptr);
    if (!owner) return RescueNone;
    HMENU menu = CreatePopupMenu();
    const std::wstring title = own ? L"Aether is not answering" : L"\"" + name + L"\" has no Aether Settings";
    AppendMenuW(menu, MF_STRING | MF_GRAYED, 0, title.c_str());
    AppendMenuW(menu, MF_SEPARATOR, 0, nullptr);
    AppendMenuW(menu, MF_STRING, RescueRestart, own ? L"Restart Aether and open Settings" : (L"Restart " + name).c_str());
    if (!own) AppendMenuW(menu, MF_STRING, RescueAether, L"Switch to Aether and open Settings");
    AppendMenuW(menu, MF_SEPARATOR, 0, nullptr);
    AppendMenuW(menu, MF_STRING, RescueNone, L"Cancel");
    SetMenuDefaultItem(menu, RescueRestart, FALSE);
    POINT pt{}; GetCursorPos(&pt);
    SetForegroundWindow(owner);   // a popup menu only closes on an outside click when its owner is in front
    const int pick = (int)TrackPopupMenuEx(menu, TPM_RETURNCMD | TPM_NONOTIFY | TPM_RIGHTBUTTON, pt.x, pt.y, owner, nullptr);
    PostMessageW(owner, WM_NULL, 0, 0);
    DestroyMenu(menu);
    DestroyWindow(owner);
    return (RescueChoice)pick;
}

// a fresh shell: give it the time it needs to load, then open Settings
static void settingsAfterStart(const std::wstring& call) {
    for (int i = 0; i < 100; i++) {
        if (runQsIpc(L"-p \"" + cfgPath() + L"\" " + call, 3000) == 0) return;
        Sleep(200);
    }
}

static void openSettings(const std::wstring& page = L"") {
    AllowSetForegroundWindow(ASFW_ANY);   // you just ran us, so the window the shell opens may come to the front
    const std::wstring call = page.empty() ? L"call nexus open" : L"call nexus openPage \"" + page + L"\"";
    // another Quickshell config may not have Aether's Settings: one try, then the way back to Aether
    const std::wstring name = aeConfigName();
    const bool own = name == L"aether" || !aeExists(aeUserConfigDir(name) + L"\\shell.qml");
    // Aether's own shell gets a few tries (it may still be loading); a hung one is offered a restart after ~6 s,
    // not 30 - Super+Ctrl+Escape is the key for being stuck
    const ULONGLONG until = GetTickCount64() + (own ? 6000 : 0);
    do {
        if (runQsIpc(L"-p \"" + cfgPath() + L"\" " + call, 3000) == 0) return;
        Sleep(200);
    } while (GetTickCount64() < until);
    switch (rescueMenu(name, own)) {
    case RescueRestart:
        stop();
        if (start() && own) settingsAfterStart(call);
        return;
    case RescueAether:
        if (switchConfig(L"aether")) settingsAfterStart(call);
        return;
    case RescueNone:
        return;
    }
}

// Aether as the sign-in shell (Winlogon Shell = "Aether.exe --session"): Explorer is the one that starts the apps in
// the Run keys and Startup folders, so without it Aether does that itself - the same lists Task Manager's Startup
// tab shows, minus the ones switched off there (StartupApproved) and minus Aether's own entries.
static bool startupApproved(HKEY root, const wchar_t* list, const std::wstring& name) {
    HKEY key; std::wstring path = L"Software\\Microsoft\\Windows\\CurrentVersion\\Explorer\\StartupApproved\\";
    path += list;
    if (RegOpenKeyExW(root, path.c_str(), 0, KEY_READ, &key) != ERROR_SUCCESS) return true;
    BYTE data[16]{}; DWORD size = sizeof data, type = 0;
    bool on = true;
    if (RegQueryValueExW(key, name.c_str(), nullptr, &type, data, &size) == ERROR_SUCCESS && size > 0) on = (data[0] & 1) == 0;   // 02/06 on, 03/07 off
    RegCloseKey(key);
    return on;
}

static bool isAetherEntry(const std::wstring& command) {
    std::wstring lower = command; for (auto& ch: lower) ch = towlower(ch);
    std::wstring pkg = g_pkg; for (auto& ch: pkg) ch = towlower(ch);
    if (lower.find(L"caelestia.exe") != std::wstring::npos || lower.find(pkg) != std::wstring::npos) return true;
    // another copy of Aether; other programs are called Aether.exe too, so only one with our qs folder next to it
    const size_t exe = lower.find(L"\\aether.exe");
    if (exe == std::wstring::npos) return false;
    const size_t quote = lower.rfind(L'"', exe), from = quote == std::wstring::npos ? 0 : quote + 1;
    wchar_t dir[4096]; const DWORD n = ExpandEnvironmentStringsW(command.substr(from, exe - from).c_str(), dir, 4096);
    return n && n <= 4096 && aeExists(std::wstring(dir) + L"\\qs\\qsw.exe");
}

static bool g_sessionDry = false;   // --session-dry: only log what --session would start

static void runCommandLine(const std::wstring& raw) {
    if (g_sessionDry) { aeLog(L"  session (dry): would start " + raw); return; }
    wchar_t expanded[4096]; if (!ExpandEnvironmentStringsW(raw.c_str(), expanded, 4096)) return;
    std::wstring cmd = expanded;
    STARTUPINFOW si{}; si.cb = sizeof si; PROCESS_INFORMATION pi{};
    if (CreateProcessW(nullptr, cmd.data(), nullptr, nullptr, FALSE, 0, nullptr, nullptr, &si, &pi)) {
        CloseHandle(pi.hThread); CloseHandle(pi.hProcess);
        aeLog(L"  session: started " + raw);
    } else {
        aeLog(L"  session: could not start " + raw);
    }
}

static void runRunKey(HKEY root, const wchar_t* path, REGSAM view, const wchar_t* approvedList) {
    HKEY key; if (RegOpenKeyExW(root, path, 0, KEY_READ | view, &key) != ERROR_SUCCESS) return;
    for (DWORD i = 0;; i++) {
        wchar_t name[512]; DWORD nameLen = 512; BYTE data[8192]; DWORD dataLen = sizeof data - 2, type = 0;
        auto r = RegEnumValueW(key, i, name, &nameLen, nullptr, &type, data, &dataLen);
        if (r == ERROR_NO_MORE_ITEMS) break;
        if (r != ERROR_SUCCESS || (type != REG_SZ && type != REG_EXPAND_SZ)) continue;
        data[dataLen] = 0; data[dataLen + 1] = 0;
        std::wstring command = reinterpret_cast<wchar_t*>(data);
        if (command.empty() || isAetherEntry(command) || !startupApproved(root, approvedList, name)) continue;
        runCommandLine(command);
    }
    RegCloseKey(key);
}

static void runStartupFolder(const KNOWNFOLDERID& folder, HKEY approvedRoot) {
    PWSTR dir = nullptr; if (FAILED(SHGetKnownFolderPath(folder, 0, nullptr, &dir))) return;
    std::wstring base = dir; CoTaskMemFree(dir);
    WIN32_FIND_DATAW fd; HANDLE find = FindFirstFileW((base + L"\\*").c_str(), &fd);
    if (find == INVALID_HANDLE_VALUE) return;
    do {
        if (fd.dwFileAttributes & (FILE_ATTRIBUTE_DIRECTORY | FILE_ATTRIBUTE_HIDDEN)) continue;
        std::wstring name = fd.cFileName;
        if (_wcsicmp(name.c_str(), L"desktop.ini") == 0 || !startupApproved(approvedRoot, L"StartupFolder", name)) continue;
        std::wstring full = base + L"\\" + name;
        if (isAetherEntry(full)) continue;
        if (g_sessionDry) { aeLog(L"  session (dry): would open " + full); continue; }
        ShellExecuteW(nullptr, nullptr, full.c_str(), nullptr, nullptr, SW_SHOWNORMAL);
        aeLog(L"  session: opened " + full);
    } while (FindNextFileW(find, &fd));
    FindClose(find);
}

static void runStartupItems() {
    if (!g_sessionDry && FindWindowW(L"Progman", nullptr) != nullptr) return;   // Explorer runs: it starts them itself
    aeLog(L"session: starting the startup apps (no Explorer)");
    runRunKey(HKEY_CURRENT_USER, L"Software\\Microsoft\\Windows\\CurrentVersion\\Run", 0, L"Run");
    runRunKey(HKEY_LOCAL_MACHINE, L"Software\\Microsoft\\Windows\\CurrentVersion\\Run", KEY_WOW64_64KEY, L"Run");
    runRunKey(HKEY_LOCAL_MACHINE, L"Software\\Microsoft\\Windows\\CurrentVersion\\Run", KEY_WOW64_32KEY, L"Run32");
    runStartupFolder(FOLDERID_Startup, HKEY_CURRENT_USER);
    runStartupFolder(FOLDERID_CommonStartup, HKEY_LOCAL_MACHINE);
}

// Aether as the whole desktop: Windows signs you in by itself (the installer's autologon, a choice you made there),
// and Aether's own lock screen is the sign-in page - like a Linux login going straight into Hyprland's lock. Only
// when both are on: the installer's mark, and Windows' AutoAdminLogon. The shells name their lock differently; the
// first that answers locks. When none does, Windows' own lock screen comes up, so the desktop is never left open.
static std::wstring signInLockMark() { return aeLocalAppData() + L"\\AetherShell\\lock-at-signin"; }
static bool autoLogonOn() {
    wchar_t v[8]{}; DWORD size = sizeof v;
    if (RegGetValueW(HKEY_LOCAL_MACHINE, L"SOFTWARE\\Microsoft\\Windows NT\\CurrentVersion\\Winlogon", L"AutoAdminLogon",
                     RRF_RT_REG_SZ, nullptr, v, &size) != ERROR_SUCCESS) return false;
    return wcscmp(v, L"1") == 0;
}
// The cover: between Windows signing you in and Aether's lock being drawn (1 s, 30 s on a bad day) the bare desktop
// would show, unlocked. A black window with Aether's mark lies over every monitor until then. It has a thread of its
// own, so it stays on top while start() works or waits in an error box - and gives up by itself: after COVER_MAX it
// locks Windows first and only then goes away, so it neither leaves you with a black screen nor with an open desktop.
static const DWORD COVER_MAX = 90000;
static const UINT COVER_REVEAL = WM_APP + 1;
static std::atomic<HWND> g_cover{nullptr};
static bool g_coverSeen = false;          // --cover-test seen: captures may see it
static ULONGLONG g_coverFade = 0;         // when the fade out began (cover thread only, like the rest here)
static ULONGLONG g_coverRaised = 0;
static Gdiplus::Image* g_coverMark = nullptr;

static void windowsLockInstead() {
    releaseWinLPolicy();   // it would refuse LockWorkStation
    if (!LockWorkStation()) aeLog(L"session: Windows' lock screen was refused, error " + std::to_wstring(GetLastError()));
    Sleep(1500);           // it only asks for the lock: let it come up
}
static void coverRaise(HWND w, bool fromEvent) {
    if (!w || g_coverFade) return;
    bool above = false;
    for (HWND p = GetWindow(w, GW_HWNDPREV); p && !above; p = GetWindow(p, GW_HWNDPREV)) above = IsWindowVisible(p);
    const RECT v = { GetSystemMetrics(SM_XVIRTUALSCREEN), GetSystemMetrics(SM_YVIRTUALSCREEN), GetSystemMetrics(SM_CXVIRTUALSCREEN), GetSystemMetrics(SM_CYVIRTUALSCREEN) };
    RECT r{}; GetWindowRect(w, &r);
    const bool moved = r.left != v.left || r.top != v.top || r.right - r.left != v.right || r.bottom - r.top != v.bottom;   // monitors still settling
    const ULONGLONG now = GetTickCount64();
    if ((!above && !moved) || (fromEvent && now == g_coverRaised)) return;   // raising may itself send an event
    g_coverRaised = now;
    SetWindowPos(w, HWND_TOPMOST, v.left, v.top, v.right, v.bottom, SWP_NOACTIVATE | SWP_SHOWWINDOW);
    if (moved) InvalidateRect(w, nullptr, TRUE);
}
static void CALLBACK coverEvent(HWINEVENTHOOK, DWORD, HWND w, LONG object, LONG, DWORD, DWORD) {
    if (object == OBJID_WINDOW && w != g_cover) coverRaise(g_cover, true);
}
static LRESULT CALLBACK coverProc(HWND w, UINT m, WPARAM wp, LPARAM lp) {
    static ULONGLONG born = 0;
    switch (m) {
    case WM_CREATE: born = GetTickCount64(); SetTimer(w, 1, 15, nullptr); return 0;
    case WM_MOUSEACTIVATE: return MA_NOACTIVATE;
    case WM_SETCURSOR: SetCursor(nullptr); return TRUE;
    case WM_CLOSE: return 0;   // not by Alt+F4
    case COVER_REVEAL: if (!g_coverFade) g_coverFade = GetTickCount64(); return 0;
    case WM_TIMER: {
        const ULONGLONG now = GetTickCount64();
        if (!g_coverFade) {
            coverRaise(w, false);
            if (now - born > COVER_MAX) {
                aeLog(L"session: no lock after 90 s - Windows' lock screen instead, cover off");
                windowsLockInstead();
                g_coverFade = GetTickCount64();
            }
            return 0;
        }
        const ULONGLONG t = now - g_coverFade;
        if (t >= 250) DestroyWindow(w); else SetLayeredWindowAttributes(w, 0, (BYTE)(255 - 255 * t / 250), LWA_ALPHA);
        return 0;
    }
    case WM_PAINT: {
        PAINTSTRUCT ps; HDC dc = BeginPaint(w, &ps);
        RECT r; GetClientRect(w, &r); FillRect(dc, &r, (HBRUSH)GetStockObject(BLACK_BRUSH));
        if (g_coverMark && g_coverMark->GetWidth()) {
            // centred on the main monitor, which starts at 0,0 of the virtual screen
            const int h = GetSystemMetrics(SM_CYSCREEN) / 9, wide = (int)(h * (double)g_coverMark->GetWidth() / g_coverMark->GetHeight());
            Gdiplus::Graphics g(dc);
            g.SetInterpolationMode(Gdiplus::InterpolationModeHighQualityBicubic);
            g.DrawImage(g_coverMark, (GetSystemMetrics(SM_CXSCREEN) - wide) / 2 - GetSystemMetrics(SM_XVIRTUALSCREEN),
                        (GetSystemMetrics(SM_CYSCREEN) - h) / 2 - GetSystemMetrics(SM_YVIRTUALSCREEN), wide, h);
        }
        EndPaint(w, &ps);
        return 0;
    }
    case WM_DESTROY: g_cover = nullptr; PostQuitMessage(0); return 0;
    }
    return DefWindowProcW(w, m, wp, lp);
}
static DWORD WINAPI coverThread(void* ready) {
    SetThreadDpiAwarenessContext(DPI_AWARENESS_CONTEXT_PER_MONITOR_AWARE_V2);   // real pixels on every monitor
    ULONG_PTR gdi = 0; Gdiplus::GdiplusStartupInput in;
    if (Gdiplus::GdiplusStartup(&gdi, &in, nullptr) == Gdiplus::Ok)
        g_coverMark = Gdiplus::Image::FromFile((g_pkg + L"\\config\\assets\\aether-mark.png").c_str());   // missing: plain black
    WNDCLASSW wc{}; wc.lpfnWndProc = coverProc; wc.hInstance = GetModuleHandleW(nullptr); wc.lpszClassName = L"AetherSignInCover";
    RegisterClassW(&wc);
    HWND w = CreateWindowExW(WS_EX_TOPMOST | WS_EX_TOOLWINDOW | WS_EX_NOACTIVATE | WS_EX_LAYERED, wc.lpszClassName, L"", WS_POPUP,
                             GetSystemMetrics(SM_XVIRTUALSCREEN), GetSystemMetrics(SM_YVIRTUALSCREEN),
                             GetSystemMetrics(SM_CXVIRTUALSCREEN), GetSystemMetrics(SM_CYVIRTUALSCREEN), nullptr, nullptr, wc.hInstance, nullptr);
    if (w) {
        g_cover = w;
        SetLayeredWindowAttributes(w, 0, 255, LWA_ALPHA);
        // the lock shows the live desktop, blurred: it must not pick up this black window
        if (!g_coverSeen && !SetWindowDisplayAffinity(w, WDA_EXCLUDEFROMCAPTURE)) aeLog(L"session: the cover is visible to captures");
        ShowWindow(w, SW_SHOWNOACTIVATE); UpdateWindow(w);
    } else aeLog(L"session: no cover, error " + std::to_wstring(GetLastError()));
    SetEvent((HANDLE)ready);
    if (w) {
        HWINEVENTHOOK hook = SetWinEventHook(EVENT_OBJECT_SHOW, EVENT_OBJECT_REORDER, nullptr, coverEvent, 0, 0, WINEVENT_OUTOFCONTEXT);
        MSG msg; while (GetMessageW(&msg, nullptr, 0, 0) > 0) DispatchMessageW(&msg);
        if (hook) UnhookWinEvent(hook);
    }
    delete g_coverMark; g_coverMark = nullptr;
    if (gdi) Gdiplus::GdiplusShutdown(gdi);
    return 0;
}
static HANDLE coverUp() {
    HANDLE ready = CreateEventW(nullptr, TRUE, FALSE, nullptr);
    HANDLE t = ready ? CreateThread(nullptr, 0, coverThread, ready, 0, nullptr) : nullptr;
    if (t) WaitForSingleObject(ready, 3000);   // "ready" is kept: the thread may still set it
    return t;
}
static void coverDown(HANDLE thread) {
    if (!thread) return;
    if (HWND w = g_cover) PostMessageW(w, COVER_REVEAL, 0, 0);
    WaitForSingleObject(thread, 3000);
    CloseHandle(thread);
}
static bool taskManagerOpen() {
    bool found = false;
    HANDLE snap = CreateToolhelp32Snapshot(TH32CS_SNAPPROCESS, 0);
    if (snap == INVALID_HANDLE_VALUE) return false;
    PROCESSENTRY32W pe{}; pe.dwSize = sizeof pe;
    for (BOOL ok = Process32FirstW(snap, &pe); ok && !found; ok = Process32NextW(snap, &pe)) found = _wcsicmp(pe.szExeFile, L"Taskmgr.exe") == 0;
    CloseHandle(snap);
    return found;
}
static void lockAtSignIn() {
    const wchar_t* calls[] = { L"call lock lock", L"call lockscreen lock", L"call dms:lock lock", L"call end4:lock activate" };
    for (int i = 0; i < 60; i++) {   // the shell loads its config first: up to ~30 s
        if (running())
            for (auto* call: calls)
                if (runQsIpc(L"-p \"" + cfgPath() + L"\" " + call, 3000) == 0) {
                    aeLog(std::wstring(L"session: locked (") + call + L")");
                    Sleep(1500);   // the lock loads and fades in under the cover
                    return;
                }
        Sleep(500);
    }
    aeLog(L"session: no shell lock answered - Windows' lock screen instead");
    windowsLockInstead();
}
// no Explorer behind Aether: if Aether does not come up, Explorer does, so a broken shell never leaves a black screen
static void explorerIfNoShell() {
    for (int i = 0; i < 40 && !running(); i++) Sleep(500);   // 20 s
    if (running() || FindWindowW(L"Progman", nullptr)) return;
    aeLog(L"session: Aether did not start in 20 s - starting Explorer so you are not left with a black screen");
    wchar_t win[MAX_PATH]; GetWindowsDirectoryW(win, MAX_PATH);
    std::wstring exe = std::wstring(win) + L"\\explorer.exe";
    STARTUPINFOW si{}; si.cb = sizeof si; PROCESS_INFORMATION pi{};
    if (CreateProcessW(exe.c_str(), nullptr, nullptr, nullptr, FALSE, 0, nullptr, nullptr, &si, &pi)) { CloseHandle(pi.hThread); CloseHandle(pi.hProcess); }
}
static int session() {
    publishTransparency(L"sign-in");
    const bool lock = aeExists(signInLockMark()) && autoLogonOn();
    HANDLE cover = lock ? coverUp() : nullptr;
    if (!lock) runStartupItems();
    const bool ok = running() || start();
    if (!ok) aeLog(L"session: the shell did not start");
    if (lock) {
        lockAtSignIn();
        // the lock watches for a Task Manager opened after it; one opened under the cover (Ctrl+Alt+Del) would count as
        // already there
        if (taskManagerOpen()) { aeLog(L"session: Task Manager is open - Windows' lock screen too"); windowsLockInstead(); }
        coverDown(cover);
        runStartupItems();   // after the lock, so no app window shows before it
    }
    explorerIfNoShell();
    return ok ? 0 : 1;
}

// started under the old name: run Aether.exe with the same arguments and end the way it ends
static bool handOver(const wchar_t* self, int& code) {
    const std::wstring exe = g_pkg + L"\\Aether.exe";
    if (_wcsicmp(self + g_pkg.size() + 1, L"Caelestia.exe") || !aeExists(exe)) return false;
    const wchar_t* p = GetCommandLineW();   // the arguments as they are: skip the program's own name
    if (*p == L'"') { for (p++; *p && *p != L'"'; p++) {} if (*p) p++; }
    else while (*p && *p != L' ' && *p != L'\t') p++;
    std::wstring cmd = L"\"" + exe + L"\"" + p;
    STARTUPINFOW si{}; si.cb = sizeof si; PROCESS_INFORMATION pi{};
    if (!CreateProcessW(exe.c_str(), cmd.data(), nullptr, nullptr, FALSE, 0, nullptr, nullptr, &si, &pi)) return false;   // then do it here
    AllowSetForegroundWindow(pi.dwProcessId);   // Settings opens in front, as if Aether.exe had been started itself
    CloseHandle(pi.hThread);
    WaitForSingleObject(pi.hProcess, INFINITE);
    DWORD c = 1; GetExitCodeProcess(pi.hProcess, &c); CloseHandle(pi.hProcess);
    code = (int)c;
    return true;
}

int WINAPI wWinMain(HINSTANCE, HINSTANCE, PWSTR, int) {
    wchar_t self[MAX_PATH]; GetModuleFileNameW(nullptr, self, MAX_PATH);
    g_pkg = self; g_pkg = g_pkg.substr(0, g_pkg.find_last_of(L'\\'));
    int code = 0;
    if (handOver(self, code)) return code;
    setupEnv();

    int argc = 0; LPWSTR* argv = CommandLineToArgvW(GetCommandLineW(), &argc);
    std::wstring a = argc > 1 ? argv[1] : L"";
    std::wstring b = argc > 2 ? argv[2] : L"";
    std::wstring c = argc > 3 ? argv[3] : L"";
    LocalFree(argv);
    if (!a.empty() && a != L"--sync-config" && a != L"--start-elevated" && a != L"--watch") aeLog(L"Aether.exe " + a + (b.empty() ? L"" : L" " + b));

    // a config fetched from a link (assets/install-config.ps1): merge folder b into ~/.config/quickshell/<c>
    if (a == L"--sync-from") {
        if (b.empty() || c.empty() || c.find_first_of(L"\\/:*?\"<>|") != std::wstring::npos || c == L"." || c == L".."
            || c == L"aether" || c == L"ryoku" || !aeExists(b + L"\\shell.qml"))
            return 1;
        syncOne(b, c, true);
        return aeExists(aeUserConfigDir(c) + L"\\shell.qml") ? 0 : 1;
    }

    if (a == L"--start-elevated") {   // the UAC-approved half of start()
        std::wstring exe = qsDir() + L"\\qsw.exe";
        std::wstring cmd = L"\"" + exe + L"\" -p \"" + cfgPath() + L"\"";
        STARTUPINFOW si{}; si.cb = sizeof si; PROCESS_INFORMATION pi{};
        if (!CreateProcessW(exe.c_str(), cmd.data(), nullptr, nullptr, FALSE, DETACHED_PROCESS, nullptr, g_pkg.c_str(), &si, &pi)) return 1;
        CloseHandle(pi.hThread); CloseHandle(pi.hProcess);
        spawnWatcher();
        return 0;
    }
    if (a == L"--watch") return watchShell();
    if (a == L"--stop") { stop(); return 0; }
    if (a == L"--sync-config") { syncConfig(true); return 0; }   // merge the package's config into yours now
    if (a == L"--config") return b.empty() ? 1 : switchConfig(b) ? 0 : 1;   // run ~/.config/quickshell/<name>
    if (a == L"--reset-config") {                                 // your copy -> <name>.backup-<time>, fresh copy
        const std::wstring name = b.empty() ? L"aether" : b;
        if (name != L"aether" && name != L"ryoku") return 1;      // only the configs Aether ships
        const bool was = running();
        if (was) stop();
        const bool ok = resetConfig(name);
        if (was) start();
        return ok ? 0 : 1;
    }
    if (a == L"--restart") { stop(); return start() ? 0 : 1; }
    // the sign-in shell (Winlogon Shell): starts the startup apps too (Explorer is not there to)
    if (a == L"--session-dry") { g_sessionDry = true; runStartupItems(); return 0; }
    if (a == L"--transparency") { publishTransparency(L"--transparency"); return 0; }   // publish it again by hand
    if (a == L"--update") { runUpdater(L"--now"); return 0; }   // look for a new Aether now (installed copies)
    if (a == L"--session") return session();
    if (a == L"--cover-test") {
        g_coverSeen = b == L"seen" || c == L"seen";
        HANDLE cover = coverUp();
        if (b == L"lock") lockAtSignIn(); else Sleep(3000);
        coverDown(cover);
        return 0;
    }
    if (a == L"--settings") { if (!running() && !start()) return 1; openSettings(b); return 0; }   // optional page name
    // plain run: start, or bring up Settings when it is already running
    if (running()) { openSettings(); return 0; }
    return start() ? 0 : 1;
}
