pragma Singleton

// Windows (Aether): borrowed parts. Mix & match (or the Helper: "launcher from SekaiPop") can pick "config:<name>"
// for a part: any Quickshell rice in ~/.config/quickshell/<name>. That rice then runs as a second, hidden instance
// ("guest"): the engine (AETHER_GUEST=1) never shows its own desktop (bar, dock, wallpaper...): only windows Aether
// opens over IPC (its launcher, lock) and the notification / OSD pop-ups when those parts are borrowed (see allowFor).
// aether-guest.ps1 still hides whatever else shows while it starts. Nothing in the guest rice is changed.
//
// <rice>/.aether/parts.json (optional, user-editable - the Helper writes a starter with "port <name>"):
//   { "parts": { "launcher": { "ipc": ["applauncher", "toggle"] }, "lock": { "ipc": ["lock", "lock"] } },
//     "settle": 8,                  seconds the guest gets to show its always-on windows before they are hidden
//     "keep": ["Notifications"] }   window titles (hider) / layer namespaces (engine) always allowed
// A part without "ipc" is looked up in `qs ipc show` of the running guest (a target named like the part, with
// toggle / open / show).

import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Windows as WinFs
import qs.utils as CaeU

Singleton {
    id: root

    readonly property string base: `${CaeU.Paths.home}/.config/quickshell`
    // only pop-up parts can be borrowed: the guest's always-on windows (bar, dock, wallpaper) are the ones hidden
    readonly property var mixKeys: ["mixLauncher", "mixNotifs", "mixOsd", "mixLock"]
    readonly property var borrowable: ["launcher", "notifs", "osd", "lock"]
    // the rices picked for any part: ["SekaiPop"]
    readonly property var guests: {
        const out = [];
        for (const k of mixKeys) {
            const v = String(WinSettings[k] ?? "");
            if (v.indexOf("config:") === 0 && out.indexOf(v.slice(7)) < 0 && WinFs.FsUtils.classify(`${root.base}/${v.slice(7)}/shell.qml`) === "file")
                out.push(v.slice(7));
        }
        return out;
    }
    // name -> { parts: {...}, settle, keep } from parts.json, and name -> { part: [target, fn] } from `qs ipc show`
    property var manifests: ({})
    Component.onCompleted: console.info(`[guest] host up, rices ${JSON.stringify(rices())}, guests ${JSON.stringify(guests)}`)
    onGuestsChanged: console.info(`[guest] guests: ${JSON.stringify(guests)}`)
    property var found: ({})

    function shellOf(name: string): string {
        return `${root.base}/${name}/shell.qml`;
    }

    // Every rice that can lend parts: each ~/.config/quickshell/<name>/shell.qml but Aether and Ryoku (their own hosts)
    function rices(): var {
        return (WinFs.FsUtils.listDetailed(root.base, false) ?? []).filter(e => e.isDir).map(e => e.name)
            .filter(n => n !== "aether" && n !== "ryoku" && !/\.backup-\d/.test(n) && WinFs.FsUtils.classify(`${root.base}/${n}/shell.qml`) === "file");
    }

    // [target, fn, args] for a part of a guest, or null
    function ipcFor(name: string, part: string): var {
        const m = root.manifests[name]?.parts?.[part]?.ipc;
        if (m && m.length >= 2)
            return [String(m[0]), String(m[1]), (m.slice(2) || []).map(String)];
        const f = root.found[name]?.[part];
        return f ? [f[0], f[1], []] : null;
    }

    function call(part: string, name: string): bool {
        const c = root.ipcFor(name, part);
        if (!c) {
            console.warn(`[guest] ${name} has no ipc for ${part}: add it to ${root.base}/${name}/.aether/parts.json`);
            return false;
        }
        const qs = WinSettings.packageDir ? `${WinSettings.packageDir}/qs/qs.exe` : "qs";
        const cmd = [qs, "ipc", "-p", root.shellOf(name), "call", c[0], c[1], ...c[2]];
        // while the guest is settling, every window it shows is taken for an always-on one and hidden for good:
        // a launcher opened then would never be seen again. Run the call once the settle time is over.
        const wait = (root.readyAt[name] ?? 0) - Date.now();
        if (wait > 0) {
            // cmd is [qs, ipc, -p, shell, call, target, function, ...]: dedupe on the target and function
            root.pending = root.pending.filter(p => p.name !== name || p.cmd[5] !== c[0] || p.cmd[6] !== c[1]).concat([{ name, at: Date.now() + wait, cmd }]);
            pendingTimer.restart();
            return true;
        }
        Quickshell.execDetached(cmd);
        return true;
    }

    // the rice's own settings window (its `settings` IPC target, else parts.json "settings": [target, fn])
    function openSettings(name: string): bool {
        const m = root.manifests[name]?.settings;
        const c = m && m.length >= 2 ? [String(m[0]), String(m[1])] : ["settings", "show"];
        const qs = WinSettings.packageDir ? `${WinSettings.packageDir}/qs/qs.exe` : "qs";
        const cmd = [qs, "ipc", "-p", root.shellOf(name), "call", c[0], c[1]];
        const wait = (root.readyAt[name] ?? 0) - Date.now();
        if (wait > 0) {
            root.pending = root.pending.concat([{ name, at: Date.now() + wait, cmd }]);
            pendingTimer.restart();
        } else {
            Quickshell.execDetached(cmd);
        }
        return true;
    }

    // name -> ms time the guest's settle ends; calls held until then
    property var readyAt: ({})
    property var pending: []
    Timer {
        id: pendingTimer
        interval: 250
        repeat: true
        onTriggered: {
            const now = Date.now();
            for (const p of root.pending.filter(p => p.at <= now))
                Quickshell.execDetached(p.cmd);
            root.pending = root.pending.filter(p => p.at > now);
            if (!root.pending.length)
                stop();
        }
    }

    // The engine shows a guest's window only right after Aether calls it (the launcher, the lock) or when its layer
    // namespace matches this: the parts that pop up on their own (notifications, OSD), only if Aether takes them from
    // this rice, plus the rice's own "keep" list (namespaces). Everything else (bar, dock, wallpaper) never shows.
    function allowFor(name: string): string {
        const pats = [];
        if (String(WinSettings.mixNotifs ?? "") === `config:${name}`)
            pats.push("notif", "toast");
        if (String(WinSettings.mixOsd ?? "") === `config:${name}`)
            pats.push("osd", "volume", "brightness");
        for (const k of (root.manifests[name]?.keep || []))
            pats.push(String(k));
        return pats.join("|");
    }

    // part -> target names to look for, best first
    readonly property var partTargets: ({
        launcher: ["launcher", "applauncher", "spotlight", "search", "appmenu", "menu", "drawer"],
        lock: ["lock", "lockscreen", "lockScreen"],
        osd: ["osd"],
        notifs: ["notifications", "notifs", "notification"],
        dashboard: ["dashboard", "quickpanel", "controlcenter"]
    })
    readonly property var verbs: ["toggle", "open", "show", "lock", "activate"]

    // parses `qs ipc show` ("target X" then "  function f(...)" lines) into the parts' calls
    function learn(name: string, text: string): void {
        const targets = {};
        let cur = "";
        for (const line of String(text).split(/\r?\n/)) {
            let m = line.match(/^\s*target\s+(\S+)/);
            if (m) {
                cur = m[1];
                targets[cur] = [];
                continue;
            }
            m = line.match(/^\s*function\s+(\w+)\s*\(\s*\)/);
            if (m && cur)
                targets[cur].push(m[1]);
        }
        const out = {};
        for (const part in root.partTargets)
            for (const t of root.partTargets[part]) {
                const fns = targets[t] || targets[Object.keys(targets).find(k => k.toLowerCase() === t.toLowerCase()) ?? ""];
                const fn = fns ? root.verbs.find(v => fns.indexOf(v) >= 0) : undefined;
                if (fn && !out[part]) {
                    out[part] = [Object.keys(targets).find(k => k.toLowerCase() === t.toLowerCase()), fn];
                    break;
                }
            }
        const all = Object.assign({}, root.found);
        all[name] = out;
        root.found = all;
        console.info(`[guest] ${name} ipc: ${JSON.stringify(out)}`);
    }

    Instantiator {
        model: root.guests

        delegate: QtObject {
            id: guest

            required property string modelData
            readonly property string dir: `${root.base}/${modelData}`

            property FileView manifest: FileView {
                path: `${guest.dir}/.aether/parts.json`
                watchChanges: true
                printErrors: false
                onFileChanged: reload()
                onLoaded: {
                    try {
                        const all = Object.assign({}, root.manifests);
                        all[guest.modelData] = JSON.parse(text());
                        root.manifests = all;
                    } catch (e) {
                        console.warn(`[guest] ${guest.dir}/.aether/parts.json: ${e}`);
                    }
                }
            }

            property Process proc: Process {
                running: true
                command: [WinSettings.packageDir ? `${WinSettings.packageDir}/qs/qsw.exe` : "qsw", "-p", root.shellOf(guest.modelData)]
                environment: ({ "QML_XHR_ALLOW_FILE_READ": "1", "AETHER_GUEST": "1", "AETHER_GUEST_ALLOW": root.allowFor(guest.modelData) })
                stdout: SplitParser {}
                stderr: SplitParser {}
                onExited: (code, status) => console.warn(`[guest] ${guest.modelData} exited ${code}`)
                onStarted: {
                    console.info(`[guest] ${guest.modelData} started, pid ${processId}`);
                    const m = root.manifests[guest.modelData] || {};
                    const keep = (m.keep || []).map(String).join("|");
                    const settle = Number(m.settle) > 0 ? Number(m.settle) : 8;
                    const ready = Object.assign({}, root.readyAt);
                    ready[guest.modelData] = Date.now() + settle * 1000 + 1500;
                    root.readyAt = ready;
                    Quickshell.execDetached(["powershell.exe", "-NoProfile", "-WindowStyle", "Hidden", "-ExecutionPolicy", "Bypass",
                        "-File", Quickshell.shellPath("services/aether-guest.ps1"), "-GuestPid", String(processId),
                        "-Settle", String(settle), "-Keep", keep || "none"]);
                    showTimer.restart();
                }
            }

            property Process show: Process {
                command: [WinSettings.packageDir ? `${WinSettings.packageDir}/qs/qs.exe` : "qs", "ipc", "-p", root.shellOf(guest.modelData), "show"]
                stdout: StdioCollector {
                    onStreamFinished: if (text.indexOf("target") >= 0) root.learn(guest.modelData, text); else showTimer.restart()
                }
                stderr: SplitParser {}
            }

            property Timer showTimer: Timer {
                property int tries: 0
                interval: 4000
                onTriggered: if (tries++ < 10) guest.show.running = true
            }
        }
    }
}

