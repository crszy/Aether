pragma Singleton

// Aether user folder (~/.config/caelestia/user): your own Quickshell parts, no dev build needed.
//   widgets/<Name>.qml   a bar widget - put "user:<Name>" in any bar (Caelestia's bar.json, or barPieces)
//   panels/<name>.qml    a panel that opens over the desktop - from a launcher command, a widget or IPC
//   commands.json        your own launcher commands (">profile" ...): open a panel, run a program, change a
//                        setting, call IPC, open a link
// Files are plain QML and can `import qs.services`, `qs.components`, `qs.utils` like Aether's own parts do.
// Saving a file reloads it live. A broken file shows its error instead of taking anything down.
//   lock/<Name>.qml      a whole lock screen (windows.json "mixLock": "user:<Name>"), or a piece of Caelestia's
//                        lock ("lockClock" / "lockMedia": "user:<Name>")
//   osd/<Name>.qml       the volume / brightness pop-up ("mixOsd": "user:<Name>")
//   bars/<Name>.qml      a whole bar of your own ("mixBar": "user:<Name>")
//   dashboard/<Name>.qml an extra tab in the dashboard
//   desktop/<Name>.qml   a widget on the desktop; where it sits: desktop.json
// A file whose name starts with "_" is ignored (switched off).
// IPC: qs ipc call user panel <name> | toggle <name> | close | run <command name> | list
// Building blocks for your files (video, a terminal box, lyrics, uptime, tabs): import qs.modules.userpanel.kit
import QtQuick
import Qt.labs.folderlistmodel
import Quickshell
import Quickshell.Io
import Quickshell.Windows as WinFs
import Caelestia
import qs.utils

Singleton {
    id: root

    readonly property string templateVersion: "12"   // bump when modules/userpanel/template gains new examples
    readonly property string dir: `${Paths.config}/user`

    // the files in each folder (names without .qml), live
    readonly property var widgetNames: widgetsDir.names
    readonly property var panelNames: panelsDir.names
    readonly property var lockNames: lockDir.names
    readonly property var osdNames: osdDir.names
    readonly property var barNames: barsDir.names
    readonly property var dashboardNames: dashboardDir.names
    readonly property var desktopNames: desktopDir.names
    readonly property var modNames: modsDir.names        // mods/<Name>.qml: code that runs with Aether (like Windhawk mods)
    readonly property var skinNames: skinsDir.names      // skins/<Name>/: a theme folder (style.json + parts)
    property var desktopConfig: ({})       // desktop.json: { "<Name>": { screen, corner, x, y } }

    // "user:<Name>" -> "<Name>", anything else -> ""
    function userName(value: string): string {
        const v = String(value ?? "");
        return v.startsWith("user:") && validName(v.slice(5)) ? v.slice(5) : "";
    }
    readonly property real startedAt: Date.now()   // when Aether (re)loaded - the kit's Uptime counts from here
    property string panel: ""            // the open panel's name ("" = none)
    property int panelRev: 0             // bumped on every open: the file is read fresh each time
    // [{ name, description, icon, panel | exec | set | ipc | url }]: commands.json, then one "config <name>" per
    // Quickshell config in ~/.config/quickshell (runs it, like `qs -c <name>`)
    readonly property var commands: fileCommands.concat(riceBase).concat(configCommands)
    property var fileCommands: []
    property var configCommands: []
    function scanConfigs(): void {
        const base = `${Paths.home}/.config/quickshell`;
        const launcher = WinSettings.packageDir ? `${WinSettings.packageDir}/Aether.exe` : "";
        const running = String(Quickshell.shellDir).replace(/\\/g, "/").replace(/\/$/, "").split("/").pop();
        root.configCommands = !launcher ? [] : (WinFs.FsUtils.listDetailed(base, false) ?? []).filter(e => e.isDir).map(e => e.name)
            .filter(n => n !== "ryoku" && n !== running && !/\.backup-\d/.test(n) && WinFs.FsUtils.classify(`${base}/${n}/shell.qml`) === "file")
            .map(n => ({ name: `config ${n}`, description: n === "aether" ? "Back to Aether" : `Run the Quickshell config "${n}" instead of Aether`, icon: "code", exec: [launcher, "--config", n] }));
    }
    Component.onCompleted: scanConfigs()

    // ---- saved rices (Aether Settings > Rice > Saved rices): ">rices" in every launcher opens the page, lists them
    // and puts one back; ">rices save <name>" keeps the look you have now. saves.ps1 does the work and writes the names.
    property var rices: []       // [{ id, name, auto }], newest first
    readonly property var riceBase: [
        { name: "rices", description: "Saved rices - open the list, or type a name to put one back", icon: "bookmarks", rices: ["open"] },
        { name: "rices save", description: "Keep the look you have now. Type a name after it, or leave it to today's date", icon: "bookmark_add", rices: ["save", ""] }
    ]
    // not in `commands`: a plain ">" would fill up with them
    readonly property var riceLoads: {
        const seen = {};
        return root.rices.filter(s => !s.auto).map(s => {
            const k = String(s.name).toLowerCase();
            seen[k] = (seen[k] ?? 0) + 1;
            const label = seen[k] > 1 ? `${s.name} (${seen[k]})` : String(s.name);
            return { name: `rices load ${label}`, description: "Put it back - Aether restarts", icon: "settings_backup_restore", rices: ["load", s.id], label };
        });
    }

    function riceSave(name: string): var {
        return { name: `rices save ${name}`, description: "Keep the look you have now under this name", icon: "bookmark_add", rices: ["save", name] };
    }

    // what ">rices ..." finds; null when the text is something else
    function riceMatching(text: string): var {
        const m = /^>\s*rices?(?:\s+(.*))?$/i.exec(String(text ?? "").trim());
        if (!m)
            return null;
        const rest = (m[1] ?? "").trim();
        const save = /^save(?:\s+(.*))?$/i.exec(rest);
        if (save)
            return [save[1] ? root.riceSave(save[1].trim().slice(0, 60)) : root.riceBase[1]];
        const low = rest.toLowerCase();
        const word = low.replace(/^load(\s+|$)/, "");
        const own = root.fileCommands.filter(c => String(c.name).toLowerCase().startsWith(`rices ${low}`.trim()));
        const base = root.riceBase.filter(c => low === "" || c.name.startsWith(`rices ${low}`));
        const loads = root.riceLoads.filter(c => word === "" || "load".startsWith(word) || c.label.toLowerCase().includes(word));
        const all = own.concat(base).concat(loads);
        return (all.length ? all : root.riceBase).slice(0, 30);
    }

    function riceFind(name: string): var {
        const n = String(name ?? "").trim();
        if (/^rices?$/i.test(n))
            return root.riceBase[0];
        const byId = /^rices? #([\d-]+)$/i.exec(n);
        if (byId)
            return root.rices.some(s => s.id === byId[1]) ? { name: n, rices: ["load", byId[1]] } : null;
        const save = /^rices? save\s+(.+)$/i.exec(n);
        if (save) {
            let label = save[1];
            if (label.startsWith("n:")) {   // from another process: accents do not survive a Windows command line
                try {
                    label = decodeURIComponent(label.slice(2));
                } catch (e) {}
            }
            return root.riceSave(label);
        }
        return root.riceLoads.find(c => c.name.toLowerCase() === n.toLowerCase()) ?? null;
    }

    function riceRun(what: string, arg: string): void {
        if (what === "open") {
            WinSettings.ipc("aether", "settingsPage", ["saves"]);
        } else if (what === "save") {
            const name = String(arg ?? "").trim() || Qt.formatDateTime(new Date(), "d MMM yyyy, hh:mm");
            riceProc.add(["-Action", "save", "-Label", "n:" + encodeURIComponent(name)], name);
        } else if (what === "load") {
            riceProc.add(["-Action", "restore", "-Id", String(arg), "-Launcher", `${WinSettings.packageDir}/Aether.exe`.replace(/\//g, "\\")], "");
        }
    }

    // the toasts belong to Caelestia's own layer, which a distro look does not have: show the page there instead
    function riceTold(ok: bool, title: string, text: string): void {
        if (WinSettings.distroMode)
            root.riceRun("open", "");
        else
            Toaster.toast(title, text, ok ? "bookmark_added" : "error", ok ? Toast.Success : Toast.Error);
    }

    Process {
        id: riceProc

        property var queue: []
        property string saving: ""

        function add(args: var, name: string): void {
            queue.push({ args, name });
            if (!running)
                next();
        }
        function next(): void {
            const job = queue.shift();
            if (!job)
                return;
            saving = job.name;
            command = ["powershell.exe", "-NoProfile", "-NonInteractive", "-WindowStyle", "Hidden", "-ExecutionPolicy", "Bypass",
                "-File", Quickshell.shellPath("modules/aethersettings/saves.ps1")].concat(job.args);
            running = true;
        }

        stdout: StdioCollector {
            onStreamFinished: {
                let j;
                try {
                    j = JSON.parse(String(this.text || "").trim().split(/\r?\n/).pop());
                } catch (e) {
                    j = { ok: false, error: "The helper that saves rices did not answer" };
                }
                if (!j.ok)
                    root.riceTold(false, "Saved rices", j.error || "That did not work");
                else if (j.saved)
                    root.riceTold(true, "Rice saved", riceProc.saving);
                ricesFile.reload();
            }
        }
        onExited: next()
    }

    FileView {
        id: ricesFile

        property bool asked: false

        path: `${Paths.home}/.local/state/caelestia/rices.json`
        watchChanges: true
        printErrors: false
        onFileChanged: reload()
        onLoaded: {
            try {
                root.rices = (JSON.parse(text()).saves ?? []).filter(s => s && s.id && s.name);
            } catch (e) {}   // half written: the change that finishes it comes next
        }
        // saves from before this file existed: have it written, once
        onLoadFailed: {
            if (asked || !(WinFs.FsUtils.listDetailed(`${Paths.home}/.config/aether-saves`, false) ?? []).length)
                return;
            asked = true;
            riceProc.add(["-Action", "list"], "");
        }
    }

    function reloadRices(): void {
        ricesFile.reload();
    }
    property string commandsError: ""
    property bool seeded: false

    function fileUrl(kind: string, name: string, rev: int): string {
        return `file:///${root.dir}/${kind}/${name}.qml?v=${rev}`;
    }

    function filePath(kind: string, name: string): string {
        return `${root.dir}/${kind}/${name}.qml`;
    }

    // is `path` inside folder `dir`? (either slash, any case - Windows)
    function under(path: var, dir: string): bool {
        const norm = s => String(s ?? "").split(String.fromCharCode(92)).join("/").toLowerCase();
        return norm(path).startsWith(norm(dir) + "/");
    }

    function validName(name: string): bool {
        return /^[A-Za-z0-9][\w-]*$/.test(name ?? "");
    }

    function openPanel(name: string): void {
        if (!validName(name))
            return;
        root.panel = name;   // name first: the window rebuilds on panelRev
        root.panelRev++;
    }

    function closePanel(): void {
        root.panel = "";
    }

    function togglePanel(name: string): void {
        if (root.panel === name)
            closePanel();
        else
            openPanel(name);
    }

    function find(name: string): var {
        const n = String(name ?? "").toLowerCase();
        return root.commands.find(c => String(c.name).toLowerCase() === n) ?? root.riceFind(name);
    }

    // for every launcher: your commands that fit what was typed. ">" alone lists them all, ">pro" or "pro"
    // (3+ letters) matches names starting with it, then names/descriptions containing it
    function matching(text: string): var {
        const saved = root.riceMatching(text);
        if (saved)
            return saved;
        const t = String(text ?? "").trim().toLowerCase();
        const cmd = t.startsWith(">");
        const q = (cmd ? t.slice(1) : t).trim();
        if (!cmd && q.length < 3)
            return [];
        if (q === "")
            return root.commands.slice(0, 30);
        const starts = root.commands.filter(c => String(c.name).toLowerCase().startsWith(q));
        const inside = root.commands.filter(c => !String(c.name).toLowerCase().startsWith(q)
            && (String(c.name).toLowerCase().includes(q) || (cmd && String(c.description ?? "").toLowerCase().includes(q))));
        return starts.concat(inside).slice(0, 30);
    }

    // runs one command object from commands.json; returns "" or what went wrong
    function runCommand(c: var): string {
        if (!c)
            return "no such command";
        if (c.panel)
            openPanel(String(c.panel));
        if (c.toggle)
            togglePanel(String(c.toggle));   // "toggle": "Bottom" - the same command opens and closes it
        if (c.exec) {
            const argv = Array.isArray(c.exec) ? c.exec.map(String) : ["cmd.exe", "/c", String(c.exec)];
            Quickshell.execDetached(argv);
        }
        if (c.set && typeof c.set === "object")
            for (const k of Object.keys(c.set))
                if (k in WinSettings)
                    WinSettings.setKey(k, c.set[k]);   // setKey coerces a JSON value to the setting's real type
        if (Array.isArray(c.ipc) && c.ipc.length >= 2)
            WinSettings.ipc(String(c.ipc[0]), String(c.ipc[1]), c.ipc.slice(2).map(String));
        if (c.url)
            Qt.openUrlExternally(String(c.url));
        if (Array.isArray(c.rices))
            root.riceRun(String(c.rices[0]), String(c.rices[1] ?? ""));
        return "";
    }

    // the Helper writes commands.json through the view that watches it
    function writeCommands(text: string): void {
        commandsFile.setText(text);
    }

    function run(name: string): string {
        return runCommand(find(name));
    }

    // copy the examples in (assets/seed-examples.ps1): missing ones are added, ones you never changed are updated,
    // files you changed are left alone; README.txt is always the current one
    function seed(): void {
        const tpl = Quickshell.shellPath("modules/userpanel/template").replace(/\//g, "\\");
        const dst = root.dir.replace(/\//g, "\\");
        Quickshell.execDetached(["powershell.exe", "-NoProfile", "-ExecutionPolicy", "Bypass", "-WindowStyle", "Hidden", "-File", Quickshell.shellPath("assets/seed-examples.ps1").replace(/\//g, "\\"), "-From", tpl, "-To", dst]);
        seedReload.restart();
    }

    Timer {
        id: seedReload

        interval: 4000
        onTriggered: {
            commandsFile.reload();
            root.rescan();   // new example folders (skins/, mods/) appear without a restart
        }
    }

    FileView {
        id: commandsFile

        path: `${root.dir}/commands.json`
        watchChanges: true
        onFileChanged: reload()
        onLoaded: {
            try {
                const j = JSON.parse(text());
                const list = Array.isArray(j) ? j : (j.commands ?? []);
                root.fileCommands = list.filter(c => c && typeof c.name === "string" && c.name.length > 0);
                root.scanConfigs();
                root.commandsError = "";
            } catch (e) {
                root.commandsError = `commands.json: ${e}`;
                console.warn("[user]", root.commandsError);
            }
        }
        onLoadFailed: root.fileCommands = []
    }

    // examples: copied in on first start, and again when a newer Aether brings new ones (.version). robocopy
    // only adds missing files - nothing you changed or wrote is touched; an example you deleted comes back
    // only after an update that brings new examples.
    FileView {
        id: versionFile

        path: `${root.dir}/.version`
        printErrors: false
        onLoaded: {
            if (text().trim() !== root.templateVersion)
                root.seedOnce();
        }
        onLoadFailed: root.seedOnce()
    }

    function seedOnce(): void {
        if (root.seeded)
            return;
        root.seeded = true;
        root.seed();
        versionWrite.restart();
    }

    Timer {
        id: versionWrite

        interval: 2500
        onTriggered: {
            versionFile.setText(root.templateVersion + "\n");
            root.rescan();
        }
    }

    FileView {
        id: desktopFile

        path: `${root.dir}/desktop.json`
        watchChanges: true
        printErrors: false
        onFileChanged: reload()
        onLoaded: {
            try {
                root.desktopConfig = JSON.parse(text()) ?? {};
            } catch (e) {
                console.warn("[user] desktop.json:", e);
            }
        }
        onLoadFailed: root.desktopConfig = {}
    }

    // folders made after start are not watched yet: look again (after copying examples; `qs ipc call user rescan`)
    function rescan(): void {
        for (const d of [widgetsDir, panelsDir, lockDir, osdDir, barsDir, dashboardDir, desktopDir, modsDir, skinsDir]) {
            const f = d.folder;
            d.folder = "";
            d.folder = f;
        }
        desktopFile.reload();
        scanConfigs();
    }

    component KindDir: FolderListModel {
        required property string kind
        required property string base
        property var names: []

        function refresh(): void {
            const a = [];
            for (let i = 0; i < count; i++) {
                // a folder that did not exist yet makes Qt list its working folder instead: only keep real entries
                if (!root.under(get(i, "filePath"), `${base}/${kind}`))
                    continue;
                const n = String(get(i, "fileBaseName") ?? "");
                if (n && !n.startsWith("_") && /^[A-Za-z0-9][\w-]*$/.test(n))
                    a.push(n);
            }
            names = a;
        }

        folder: `file:///${base}/${kind}`
        nameFilters: ["*.qml"]
        showDirs: false
        showDotAndDotDot: false
        sortField: FolderListModel.Name
        onCountChanged: refresh()
        onStatusChanged: refresh()
    }

    KindDir {
        id: widgetsDir

        kind: "widgets"
        base: root.dir
    }

    KindDir {
        id: panelsDir

        kind: "panels"
        base: root.dir
    }

    KindDir {
        id: lockDir

        kind: "lock"
        base: root.dir
    }

    KindDir {
        id: osdDir

        kind: "osd"
        base: root.dir
    }

    KindDir {
        id: dashboardDir

        kind: "dashboard"
        base: root.dir
    }

    KindDir {
        id: desktopDir

        kind: "desktop"
        base: root.dir
    }

    KindDir {
        id: barsDir

        kind: "bars"
        base: root.dir
    }

    KindDir {
        id: modsDir

        kind: "mods"
        base: root.dir
    }

    // skins are folders: skins/<Name>/style.json, settings-back.qml, settings-front.qml ...
    FolderListModel {
        id: skinsDir

        property var names: []

        function refresh(): void {
            const a = [];
            for (let i = 0; i < count; i++) {
                if (!root.under(get(i, "filePath"), `${root.dir}/skins`))
                    continue;
                const n = String(get(i, "fileName") ?? "");
                if (n && !n.startsWith("_") && /^[A-Za-z0-9][\w-]*$/.test(n))
                    a.push(n);
            }
            names = a;
        }

        folder: `file:///${root.dir}/skins`
        showFiles: false
        showDirs: true
        showDotAndDotDot: false
        sortField: FolderListModel.Name
        onCountChanged: refresh()
        onStatusChanged: refresh()
    }

    IpcHandler {
        function panel(name: string): void {
            root.openPanel(name);
        }

        function toggle(name: string): void {
            root.togglePanel(name);
        }

        function close(): void {
            root.closePanel();
        }

        function run(name: string): string {
            return root.run(name) || "ok";
        }

        function list(): string {
            return root.commands.concat(root.riceLoads).map(c => c.name).join("\n");
        }

        // every file Aether sees in your folder, by kind
        function rescan(): void {
            root.rescan();
        }

        function files(): string {
            return [`widgets: ${root.widgetNames.join(", ")}`, `panels: ${root.panelNames.join(", ")}`,
                `lock: ${root.lockNames.join(", ")}`, `osd: ${root.osdNames.join(", ")}`, `bars: ${root.barNames.join(", ")}`,
                `dashboard: ${root.dashboardNames.join(", ")}`, `desktop: ${root.desktopNames.join(", ")}`,
                `mods: ${root.modNames.join(", ")}`, `skins: ${root.skinNames.join(", ")}`].join("\n");
        }

        // turn a mod on / off without renaming files: qs ipc call user mod <Name> on|off
        function mod(name: string, state: string): string {
            if (!root.validName(name))
                return "bad name";
            const off = (WinSettings.modsOff ?? []).filter(n => n !== name);
            if (state === "off")
                off.push(name);
            WinSettings.modsOff = off;
            return `${name}: ${state === "off" ? "off" : "on"}`;
        }

        function mods(): string {
            return root.modNames.map(n => `${n}${(WinSettings.modsOff ?? []).includes(n) ? " (off)" : ""}`).join("\n");
        }

        target: "user"
    }
}
// helper write support 2026-11-29
