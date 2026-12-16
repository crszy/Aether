pragma Singleton
pragma ComponentBehavior: Bound

// What the Store, Your pieces and Quickshell configs pages share (moved here from the classic window, RiceWindow,
// so they are pages of Aether settings and not a second window). It lives outside the window, so an install keeps
// going while you close Settings or switch pages.
//   AetherStore (assets/store.ps1): scan a rice -> pick its parts -> install with backups -> uninstall
//   configs (assets/install-config.ps1): ~/.config/quickshell/<name>/shell.qml, like Linux
//   pieces: every file in ~/.config/caelestia/user by kind, "_Name" = switched off
import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Windows as Win
import qs.modules.aetherbar
import Caelestia.Config
import qs.services as Cae
import qs.utils as CU

Singleton {
    id: hub

    readonly property string launcher: Cae.WinSettings.packageDir ? `${Cae.WinSettings.packageDir}/Aether.exe` : ""

    // ---------------- AetherStore
    property var scan: null          // { id, name, url, parts: [{ type, path, name, label }] }
    property var picked: []          // part keys to install
    property var installed: []       // [{ id, name, url, parts, installed }]
    property string status: ""
    property string confirm: ""      // id waiting for a second click on Uninstall
    property var next: null          // asked for while busy: runs right after
    property bool gotLock: false     // the last install brought a Hyprlock style -> offer "Use it"
    property string category: ""
    property var index: null
    property bool indexRemote: false
    property string getting: ""      // the card whose Get is running
    property bool installFromStore: false
    readonly property bool storeBusy: storeProc.running
    readonly property bool getBusy: getting !== "" && (storeProc.running || (installProc.running && installFromStore))
    readonly property string indexUrl: "https://raw.githubusercontent.com/crszy/aether/main/store/index.json"

    function key(p: var): string {   // several parts of one type (hyprlock styles) have keys "type:name"
        return p?.key || p?.type || "";
    }
    function run(args: var): void {
        if (storeProc.running) {
            next = args;
            return;
        }
        storeProc.last = "";
        storeProc.command = ["powershell.exe", "-NoProfile", "-ExecutionPolicy", "Bypass", "-File", Quickshell.shellPath("assets/store.ps1"), ...args];
        storeProc.running = true;
    }
    // the page opened: the browse list once, the installed list every time
    function refresh(): void {
        if (!index)
            loadIndex();
        run(["list"]);
    }
    function look(url: string): void {   // `qs ipc call aether store <link>`
        if (String(url ?? "").trim()) {
            status = "Getting it…";
            run(["scan", "-Url", String(url).trim()]);
        }
    }
    function preview(p: string): string {
        if (!p)
            return "";
        if (/^https?:/.test(p))
            return p;
        return indexRemote ? indexUrl.replace(/index\.json$/, p) : "file:///" + Quickshell.shellPath(`assets/store-${p}`);
    }
    function loadIndex(): void {
        const xhr = new XMLHttpRequest();
        xhr.onreadystatechange = () => {
            if (xhr.readyState !== XMLHttpRequest.DONE)
                return;
            try {
                if (xhr.status === 200) {
                    const j = JSON.parse(xhr.responseText);
                    if (j && Array.isArray(j.items)) {
                        // built-in shells the online list doesn't have yet (they are part of Aether, not downloads)
                        try {
                            const have = new Set(j.items.map(i => i.id));
                            for (const i of JSON.parse(bundledIndex.text()).items ?? [])
                                if (i.builtin && !have.has(i.id))
                                    j.items.push(i);
                        } catch (e) {}
                        hub.indexRemote = true;
                        hub.index = j;
                        return;
                    }
                }
            } catch (e) {}
            try {
                hub.index = JSON.parse(bundledIndex.text());
            } catch (e) {
                hub.status = `The store list could not be read: ${e}`;
            }
        };
        xhr.open("GET", indexUrl);
        xhr.send();
    }
    FileView {
        id: bundledIndex
        path: Quickshell.shellPath("assets/store-index.json")
        blockLoading: true
        printErrors: false
    }
    function idFor(url: string): string {   // the id store.ps1 gives a repo (owner-repo)
        const m = /github\.com\/([^\/]+)\/([^\/#?]+)/.exec(url ?? "");
        return m ? `${m[1]}-${m[2].replace(/\.git$/, "")}`.replace(/[^\w.-]/g, "-").toLowerCase() : "";
    }
    function isShell(item: var): bool {   // a whole shell is a Quickshell config (install-config.ps1)
        return item?.category === "shell";
    }
    function shellInstalled(item: var): bool {
        if (item?.builtin)
            return true;
        configsTick;
        return !!item?.config && Win.FsUtils.classify(`${qsConfigDir}/${item.config}`) === "dir";
    }
    function isInstalled(item: var): bool {
        return isShell(item) ? shellInstalled(item) : installed.some(r => r.id === idFor(item.url));
    }
    // a download (built-in shells have nothing to get: the page opens their settings instead)
    function get(item: var): void {
        if (getBusy || storeProc.running || installProc.running)
            return;
        getting = item.id;
        if (isShell(item)) {
            installFromStore = true;
            status = `Getting ${item.name} as a Quickshell config…`;
            installConfig(item.url, item.config ?? "");
            return;
        }
        status = `Getting ${item.name}…`;
        const args = ["scan", "-Url", item.url, "-Name", item.name];
        if (item.parts)
            args.push("-Hint", Qt.btoa(JSON.stringify(item.parts)));
        run(args);
    }
    function togglePart(p: var, on: bool): void {
        const k = key(p);
        // hyprlock styles all write ~/.config/hypr/hyprlock.conf: switching one on switches the others off
        const others = p.type === "hyprlock" ? scan.parts.filter(q => q.type === "hyprlock").map(q => key(q)) : [];
        picked = on ? picked.filter(x => !others.includes(x)).concat([k]) : picked.filter(x => x !== k);
    }
    function installPicked(): void {
        if (!scan || !picked.length)
            return;
        status = "Installing…";
        run(["install", "-Id", scan.id, "-Parts", picked.join(",")]);
    }
    function uninstall(id: string): void {
        if (confirm !== id) {
            confirm = id;
            return;
        }
        confirm = "";
        status = "Putting your files back…";
        run(["uninstall", "-Id", id]);
    }

    Process {
        id: storeProc

        property string last: ""
        stdout: SplitParser {
            onRead: raw => {
                // PowerShell's WriteLine ends lines with \r\n: without this "OK <id>\r" never matched the scan's id
                const line = raw.replace(/\r$/, "");
                if (line.startsWith("PARTS ")) {
                    try {
                        const s = JSON.parse(line.slice(6));
                        s.parts = [].concat(s.parts ?? []);
                        hub.scan = s;
                        // everything on, but of the hyprlock styles only the first (they replace each other)
                        hub.picked = s.parts.filter((p, i) => p.type !== "hyprlock" || s.parts.findIndex(q => q.type === "hyprlock") === i).map(p => hub.key(p));
                        hub.status = `Found ${s.parts.length} part(s) in ${s.name} - pick what you want, then Install`;
                    } catch (e) {
                        hub.status = `Could not read the scan: ${e}`;
                    }
                } else if (line.startsWith("INSTALLED ")) {
                    try {
                        hub.installed = [].concat(JSON.parse(line.slice(10)) ?? []);
                    } catch (e) {}
                } else if (line.startsWith("ERROR ")) {
                    hub.status = "Didn't work: " + line.slice(6);
                } else if (line.startsWith("OK ")) {
                    storeProc.last = line;
                } else if (line.trim()) {
                    hub.status = line.trim();
                }
            }
        }
        onExited: {
            if (!hub.installFromStore)
                hub.getting = "";
            if (last.startsWith("OK ")) {
                const mine = !!hub.scan && last.slice(3) === hub.scan.id;
                hub.gotLock = mine && hub.picked.some(k => k.startsWith("hyprlock"));
                hub.status = mine ? `Installed ${hub.scan.name}. Uninstall below puts everything back` : "Done - your files are back as they were";
                hub.scan = null;
                hub.configsTick++;
                Cae.UserExt.rescan();
                if (!hub.next)
                    hub.next = ["list"];
            }
            if (hub.next) {
                const n = hub.next;
                hub.next = null;
                Qt.callLater(() => hub.run(n));
            }
        }
    }

    // ---------------- Quickshell configs
    readonly property string qsConfigDir: `${CU.Paths.home}/.config/quickshell`
    property int configsTick: 0
    function configs(): var {
        configsTick;
        const order = ["aether", "ryoku"];
        return (Win.FsUtils.listDetailed(qsConfigDir, false) ?? []).filter(e => e.isDir).map(e => e.name)
            .filter(n => !/\.backup-\d/.test(n) && Win.FsUtils.classify(`${qsConfigDir}/${n}/shell.qml`) === "file")
            .sort((a, b) => ((order.indexOf(a) + 1 || 99) - (order.indexOf(b) + 1 || 99)) || a.localeCompare(b));
    }
    // the config this shell runs from (its folder's name), "" = the install's own copy
    readonly property string runningConfig: {
        const d = String(Quickshell.shellDir).replace(/\\/g, "/").replace(/\/$/, "");
        return d.toLowerCase().startsWith(qsConfigDir.toLowerCase() + "/") ? d.slice(qsConfigDir.length + 1) : "";
    }
    function blurb(name: string): string {
        if (name === "aether")
            return "Aether: Caelestia's code plus the ported DMS, Noctalia, end-4, Zenith and serpantinum (AGPL-3.0)";
        if (name === "ryoku")
            return "Ryoku: runs next to Aether while a Ryoku piece is picked - edits show the next time it starts";
        return "A Quickshell config - running it replaces Aether until you switch back";
    }
    function hasSource(name: string): bool {
        configsTick;
        return Win.FsUtils.classify(`${qsConfigDir}/${name}/.aether/source.json`) === "file";
    }
    property string installStatus: ""
    readonly property bool installing: installProc.running
    readonly property string updating: installProc.running ? installProc.updating : ""
    function installConfig(url: string, name: string): void {
        url = String(url ?? "").trim();
        if (!url || installProc.running || !launcher)
            return;
        installStatus = "Getting it…";
        const args = ["powershell.exe", "-NoProfile", "-ExecutionPolicy", "Bypass", "-File", Quickshell.shellPath("assets/install-config.ps1"), "-Launcher", launcher, "-Url", url];
        if (String(name ?? "").trim())
            args.push("-Name", String(name).trim());
        installProc.updating = "";
        installProc.command = args;
        installProc.running = true;
    }
    function updateConfig(name: string): void {
        if (installProc.running || !launcher)
            return;
        installStatus = `Updating ${name}…`;
        installProc.updating = name;
        installProc.command = ["powershell.exe", "-NoProfile", "-ExecutionPolicy", "Bypass", "-File", Quickshell.shellPath("assets/install-config.ps1"), "-Launcher", launcher, "-Update", "-Name", name];
        installProc.running = true;
    }
    Process {
        id: installProc

        property string last: ""
        property string updating: ""
        stdout: SplitParser {
            onRead: raw => {
                const line = raw.replace(/\r$/, "");
                installProc.last = line;
                if (!/^(OK|ERROR) /.test(line)) {
                    hub.installStatus = line;
                    if (hub.installFromStore)
                        hub.status = line;
                }
            }
        }
        onExited: {
            const ok = /^OK (.+)$/.exec(last);
            hub.installStatus = ok ? (updating ? `Updated "${ok[1]}" - your edits were kept (see its report if both of you changed a file)` : `Installed "${ok[1]}" - press Run on it to try it`)
                : (last.replace(/^ERROR /, "Didn't work: ") || "Didn't work");
            if (hub.installFromStore)
                hub.status = ok ? `Installed "${ok[1]}" - it is under Quickshell configs: Run it there (made for Linux: parts may not work)` : hub.installStatus;
            hub.installFromStore = false;
            hub.getting = "";
            hub.configsTick++;
            Cae.UserExt.scanConfigs();
        }
    }

    // port a Linux shell (assets/port-shell.ps1): get it like installConfig, apply the Windows fixes every shell needs,
    // compile every QML file and list what still fails. A config already here (name, no source) is fixed + checked again.
    property string portStatus: ""
    property var portFails: []       // ["file :: error", ...] from the last port's check
    property string portDone: ""     // the config the last port made ("" = none / failed)
    readonly property bool porting: portProc.running
    readonly property string portTarget: portProc.running ? portProc.target : ""
    function portShell(source: string, name: string): void {
        source = String(source ?? "").trim();
        name = String(name ?? "").trim();
        if ((!source && !name) || portProc.running)
            return;
        const args = ["powershell.exe", "-NoProfile", "-ExecutionPolicy", "Bypass", "-File", Quickshell.shellPath("assets/port-shell.ps1")];
        if (launcher)
            args.push("-Launcher", launcher);
        if (/^https?:\/\//.test(source))
            args.push("-Url", source);
        else if (source)
            args.push("-Folder", source);
        if (name)
            args.push("-Name", name);
        portStatus = "Porting…";
        portFails = [];
        portDone = "";
        portProc.last = "";
        portProc.fails = [];
        portProc.target = source ? "" : name;
        portProc.command = args;
        portProc.running = true;
    }
    Process {
        id: portProc

        property string last: ""
        property string check: ""
        property string target: ""   // the config being ported again ("" = a new one)
        property var fails: []
        stdout: SplitParser {
            onRead: raw => {
                const line = raw.replace(/\r$/, "");
                if (!line.trim())
                    return;
                if (line.startsWith("PORT FAIL "))
                    portProc.fails = portProc.fails.concat([line.slice(10)]);
                else if (line.startsWith("PORT CHECK "))
                    portProc.check = line.slice(11);
                else if (/^(OK|ERROR) /.test(line))
                    portProc.last = line;
                else
                    hub.portStatus = line;
            }
        }
        onExited: {
            const ok = /^OK (.+)$/.exec(last);
            hub.portFails = fails;
            hub.portDone = ok ? ok[1] : "";
            hub.portStatus = ok ? (fails.length ? `Ported "${ok[1]}" - ${check}: the files below need a hand (the rest is fixed). Run it from the list above`
                    : `Ported "${ok[1]}" - ${check || "not checked"}. Press Run on it above (Super+Escape comes back to Aether)`)
                : (last.replace(/^ERROR /, "Didn't work: ") || "Didn't work");
            check = "";
            hub.configsTick++;
            Cae.UserExt.scanConfigs();
        }
    }

    // ---------------- Your pieces
    property int piecesTick: 0
    readonly property var pieceKinds: [
        { kind: "widgets", title: "Bar widgets", icon: "toolbar", how: "bar" },
        { kind: "bars", title: "Whole bars", icon: "toolbar", how: "use", key: "mixBar" },
        { kind: "desktop", title: "Desktop widgets", icon: "widgets", how: "toggle" },
        { kind: "dashboard", title: "Dashboard tabs", icon: "space_dashboard", how: "toggle" },
        { kind: "mods", title: "Mods", icon: "extension", how: "toggle" },
        { kind: "panels", title: "Panels", icon: "web_asset", how: "open" },
        { kind: "lock", title: "Lock screens", icon: "lock", how: "use", key: "mixLock" },
        { kind: "osd", title: "Volume / brightness pop-ups", icon: "tune", how: "use", key: "mixOsd" },
        { kind: "skins", title: "Skins", icon: "palette", how: "skin" }
    ]
    function pieces(kind: string): var {
        piecesTick;
        const skins = kind === "skins";
        return (Win.FsUtils.listDetailed(`${Cae.UserExt.dir}/${kind}`, false) ?? [])
            .filter(e => skins ? e.isDir : (!e.isDir && /\.qml$/i.test(e.name)))
            .map(e => {
                const file = skins ? e.name : e.name.replace(/\.qml$/i, "");
                const off = file.startsWith("_");
                return { file: e.name, name: off ? file.slice(1) : file, off: off };
            })
            .filter(p => /^[A-Za-z0-9][\w-]*$/.test(p.name))
            .sort((a, b) => a.name.localeCompare(b.name));
    }
    // on / off = the "_" in front of the file name (mods also leave WinSettings.modsOff when switched on)
    function setPieceOn(kind: string, p: var, on: bool): void {
        if (p.off === !on)
            return;
        const target = kind === "skins" ? (on ? p.name : `_${p.name}`) : (on ? `${p.name}.qml` : `_${p.name}.qml`);
        if (!Win.FsUtils.renamePath(`${Cae.UserExt.dir}/${kind}/${p.file}`, target))
            console.warn("[pieces] could not rename", p.file, "to", target);
        if (kind === "mods" && on)
            Cae.WinSettings.modsOff = (Cae.WinSettings.modsOff ?? []).filter(n => n !== p.name);
        piecesTick++;
    }
    // which bar takes your widgets: Caelestia's (bar.json entries), Ryoku's (a strip over it) or the others (barPieces)
    readonly property string pieceBar: Cae.WinSettings.mixBar === "aether" ? "aether" : Cae.WinSettings.mixBar === "caelestia" ? "caelestia" : Cae.WinSettings.mixBar === "ryoku" ? "ryoku" : "other"
    function barEntryIndex(id: string): int {
        const v = GlobalConfig.bar.entries.values;
        for (let i = 0; i < v.length; i++)
            if (v[i].id === id)
                return i;
        return -1;
    }
    function onBar(name: string): bool {
        piecesTick;
        const id = `user:${name}`;
        if (pieceBar === "aether")
            return AetherBarConfig.hasAny(id);
        if (pieceBar === "caelestia") {
            const i = barEntryIndex(id);
            return i >= 0 && GlobalConfig.bar.entries.values[i].enabled;
        }
        return ((pieceBar === "ryoku" ? Cae.WinSettings.ryokuPieces : Cae.WinSettings.barPieces) ?? []).includes(id);
    }
    function setOnBar(name: string, on: bool): void {
        const id = `user:${name}`;
        if (pieceBar === "aether") {
            for (const z of ["start", "center", "end", "railStart", "railItems", "railEnd"])
                if (!on && AetherBarConfig.zone(z).indexOf(id) >= 0)
                    AetherBarConfig.setZone(z, AetherBarConfig.zone(z).filter(x => x !== id));
            if (on && !AetherBarConfig.hasAny(id))
                AetherBarConfig.addWidget(id, "end");
        } else if (pieceBar === "caelestia") {
            const i = barEntryIndex(id);
            if (i >= 0)
                GlobalConfig.bar.entries.at(i).enabled = on;
            else if (on)
                GlobalConfig.bar.entries.insert({ id: id, enabled: true }, -1);
        } else {
            const k = pieceBar === "ryoku" ? "ryokuPieces" : "barPieces";
            const list = (Cae.WinSettings[k] ?? []).filter(x => x !== id);
            Cae.WinSettings[k] = on ? list.concat([id]) : list;
        }
        piecesTick++;
    }
    readonly property var ryokuEdges: ["top-left", "top", "top-right", "right", "bottom-right", "bottom", "bottom-left", "left"]
}
