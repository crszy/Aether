pragma ComponentBehavior: Bound
// Settings > Helper (and `>aether <words>` in any launcher): type what you want and Aether does it, shows it live
// first, and lets you keep it or put it back. What it can't do from here it hands to claude.ai, only if you say yes:
// a zip of your build (build.md + SKILL.md, no secrets) and a ready prompt, and you import the pack you get back.
// The rules are in helper.js, the files side in aether-helper.ps1 (and helper-SKILL.md goes in the zip). No AI runs inside Aether.
import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Windows as WinFs
import Caelestia.State
import Caelestia.Config as CaeCfg
import qs.services as Cae
import "catalog.js" as Cat
import "schema.js" as Schema
import "helper.js" as H
import qs.modules.aetherbar as AB
import "../aetherbar/AetherWidgets.js" as AW
import "../rice/pieceCatalog.js" as Pieces

PageScroll {
    id: page

    property var win: null
    property var cards: []          // newest first: { n, plan, state, note, data }
    property int nextId: 1
    property var undoStack: AetherSettings.helperUndo   // { kind: "keys", changes: [{key, from}], wall } | { kind: "pack", name }
    onUndoStackChanged: AetherSettings.helperUndo = undoStack   // kept in the singleton: survives closing the window
    property int previewing: -1     // card n whose change is live and counting down
    property int countdown: 0
    // something covering Settings (the panel you are trying, a dash, another app): the countdown waits, and you get
    // at least 10 s once you are back - a change is never put back while you cannot see its Keep button
    readonly property bool away: !page.Window.active
    onAwayChanged: if (!away && page.previewing >= 0 && page.countdown < 10)
        page.countdown = 10
    property var job: null          // the script call running now: { n, action }
    readonly property string script: Quickshell.shellPath("modules/aethersettings/aether-helper.ps1")
    readonly property var examples: ["bar noctalia", "command add notes = run notepad.exe", "bind Super+D = caelestia dashboard", "mine", "get launcher.*", "ipc", "find blur", "export", "help"]

    function ctx() {
        keysFile.reload();
        let keys = {};
        try { keys = JSON.parse(keysFile.text()) || {}; } catch (e) { keys = {}; }
        // the file can lag a just-made change (Keep saves it a moment later): what is in memory now wins
        Object.keys(keys).forEach(k => {
            if (k === "pinHash" || k === "pinSalt")
                return;
            const v = Cae.WinSettings.keyValue(k);
            if (v !== undefined && typeof v !== "function")
                keys[k] = v !== null && typeof v === "object" ? JSON.parse(JSON.stringify(v)) : v;
        });
        const bindText = Cae.HyprConf.readFile(Cae.HyprConf.keybindsPath);
        let binds = { extends: "defaults", binds: [] }, bindsOk = true;
        if (bindText !== null && String(bindText).trim()) {
            try { binds = JSON.parse(bindText); } catch (e) { bindsOk = false; }
        }
        const pkg = Cae.WinSettings.packageDir;
        // other rices that can lend parts (services/GuestHost.qml) and their .aether/parts.json, "" when there is none
        const rices = Cae.GuestHost.rices();
        const riceParts = {};
        rices.forEach(n => { riceParts[n] = readText(Cae.GuestHost.base + "/" + n + "/.aether/parts.json") || ""; });
        return { keys: keys, shells: Cat.shells, pieces: Cat.pieces, tabs: Cat.flatTabs(), schema: Schema.groups,
                 rices: rices, riceBase: Cae.GuestHost.base, riceParts: riceParts, riceIpc: Cae.GuestHost.found,
                 wallDir: CaeCfg.GlobalConfig.paths.wallpaperDir, games: keys.gmGames, gmShell: keys.gmShell,
                 cmds: Cae.UserExt.fileCommands, cmdPath: Cae.UserExt.dir + "/commands.json", cmdError: Cae.UserExt.commandsError,
                 binds: binds, bindsOk: bindsOk, bindPath: Cae.HyprConf.keybindsPath,
                 qsCall: "\"" + (pkg ? pkg + "/qs/qs.exe" : "qs") + "\" ipc -p \"" + Quickshell.shellPath("shell.qml") + "\" call",
                 user: userFiles(), userDir: Cae.UserExt.dir, templates: templates(), templateList: templateList(), skins: listDir(Cae.UserExt.dir + "/skins", true).map(e => e.name),
                 starter: readText(Quickshell.shellPath("modules/userpanel/starters/panel.qml")) ?? "",
                 clip: String(Quickshell.clipboardText ?? ""),
                 cfg: flatCfg(), wmGet: k => String(Cae.HyprConf.opt(k, "") ?? ""), wmAll: Object.assign({}, Cae.HyprConf.options),
                 // the Aether bar's three rows (aether-bar.json), for "bar add user:Name"
                 abar: { start: AB.AetherBarConfig.start.slice(), center: AB.AetherBarConfig.center.slice(), end: AB.AetherBarConfig.end.slice(),
                         inUse: Cae.WinSettings.mixBar === "aether", ids: AW.list.map(x => x.id),
                         pieces: [].concat(...Object.keys(Pieces.barWidgets).map(k => Pieces.barWidgets[k])) },
                 // which shells are loaded right now (their dashboards only exist then)
                 loaded: { dmsAny: Cae.WinSettings.dmsAny, noctaliaAny: Cae.WinSettings.noctaliaAny, zenithAny: Cae.WinSettings.zenithAny,
                           serpAny: Cae.WinSettings.serpAny, end4Any: Cae.WinSettings.end4Any, end4Bar: Cae.WinSettings.mixBar === "end4", dssAny: Cae.WinSettings.dssAny } };
    }

    // ~/.config/caelestia/user/<kind>/*.qml, switched-off ones (_Name.qml) too
    readonly property var userKinds: ["widgets", "panels", "lock", "osd", "bars", "dashboard", "desktop", "mods"]
    function listDir(dir, dirs) {
        return (WinFs.FsUtils.listDetailed(dir, false) ?? []).filter(e => dirs ? e.isDir : !e.isDir);
    }
    function userFiles() {
        const out = {};
        userKinds.forEach(k => {
            const d = Cae.UserExt.dir + "/" + k;
            out[k] = listDir(d, false).filter(e => /\.qml$/i.test(e.name)).map(e => {
                const base = e.name.replace(/\.qml$/i, "");
                return { name: base.replace(/^_/, ""), on: base.charAt(0) !== "_", path: d + "/" + e.name };
            });
        });
        return out;
    }
    // every example per kind ("new panel Foo like coverflow" picks one by name)
    function templateList() {
        const out = {};
        userKinds.forEach(k => {
            const d = Quickshell.shellPath("modules/userpanel/template/" + k);
            out[k] = listDir(d, false).filter(e => /\.qml$/i.test(e.name)).map(e => d + "/" + e.name);
        });
        return out;
    }
    function templates() {
        const out = {};
        userKinds.forEach(k => {
            const d = Quickshell.shellPath("modules/userpanel/template/" + k);
            const f = listDir(d, false).filter(e => /\.qml$/i.test(e.name))[0];
            out[k] = f ? d + "/" + f.name : "";
        });
        return out;
    }
    // Caelestia's options as "file.option" -> value (groups as {} so "set bar.workspaces 3" can say it's a group)
    function flatCfg() {
        const out = {};
        const walk = (o, pre, depth) => {
            for (const k in o) {
                if (k === "objectName" || k.charAt(0) === "_" || /Changed$/.test(k))
                    continue;
                let v;
                try { v = o[k]; } catch (e) { continue; }
                if (typeof v === "function" || v === undefined)
                    continue;
                const key = pre ? pre + "." + k : k;
                if (v !== null && typeof v === "object" && v.length === undefined && typeof v.r !== "number") {
                    if (depth < 4) {
                        if (pre)
                            out[key] = {};
                        walk(v, key, depth + 1);
                    }
                } else if (pre)
                    out[key] = v;
            }
        };
        try { walk(CaeCfg.GlobalConfig, "", 0); } catch (e) { console.warn("[helper] config:", e); }
        return out;
    }
    function cfgSet(path, v) {
        const parts = path.split(".");
        let o = CaeCfg.GlobalConfig;
        for (let i = 0; i < parts.length - 1; i++)
            o = o[parts[i]];
        o[parts[parts.length - 1]] = v;
    }
    function cfgGet(path) {
        let o = CaeCfg.GlobalConfig;
        path.split(".").forEach(p => o = o === undefined || o === null ? undefined : o[p]);
        return o;
    }

    // files: read (null = missing) and write any path
    function readText(p) {
        const t = Cae.HyprConf.readFile(p);
        return t === null || t === undefined ? null : String(t);
    }
    property var writers: []
    function writeText(p, text) {
        // the watched files go through the view that watches them (a second view on the same path misbehaves)
        if (p === Cae.UserExt.dir + "/commands.json") {
            Cae.UserExt.writeCommands(text);
            return;
        }
        if (Cae.HyprConf.writeOwn(p, text))
            return;
        WinFs.FsUtils.makePath(String(p).replace(/[\\\/][^\\\/]*$/, ""));
        let w = null;
        for (let i = 0; i < writers.length; i++)
            if (writers[i].path === p)
                w = writers[i];
        if (!w) {
            w = writerC.createObject(page, { path: p });
            writers = writers.concat([w]);
        }
        w.setText(text);
    }
    // your editor for that file type; Notepad when Windows has none for it (a fresh PC has nothing for .qml and
    // showed the "How do you want to open this file?" box instead)
    function editFile(p) {
        const f = "'" + String(p).replace(/\//g, "\\").replace(/'/g, "''") + "'";
        Quickshell.execDetached(["powershell.exe", "-NoProfile", "-WindowStyle", "Hidden", "-Command",
            "$f = " + f + "; $x = [IO.Path]::GetExtension($f); " +
            "if ((cmd /c assoc $x 2>$null) -or (Test-Path ('HKCU:/Software/Microsoft/Windows/CurrentVersion/Explorer/FileExts/' + $x + '/UserChoice'))) { Start-Process $f } " +
            "else { Start-Process notepad.exe -ArgumentList $f }"]);   // Notepad reads its whole command line as one path
    }
    function runAction(a0) {
        // a card's plan comes back through the delegate as a QML copy: its lists are no longer JS arrays, and
        // UserExt.runCommand checks Array.isArray - so the Run button did nothing. Make plain arrays again.
        const list = v => typeof v === "string" ? v : Array.prototype.slice.call(v).map(String);
        const a = a0 ? Object.assign({}, a0) : null;
        if (a && a.ipc)
            a.ipc = list(a.ipc);
        if (a && a.exec)
            a.exec = list(a.exec);
        console.info("[helper] run " + JSON.stringify(a));
        if (a && a.ipc && a.ipc[0] === "drawers")
            Cae.WinSettings.ipc("drawers", a.ipc[1], a.ipc.slice(2));   // through qs so the right screen opens it
        else
            Cae.UserExt.runCommand(a);
    }

    function ask(text: string): void {
        const t = String(text || "").trim();
        if (!t)
            return;
        const p = H.plan(t, ctx());
        const c = { n: nextId++, said: t, plan: p, state: "ready", note: "", data: null };
        cards = [c].concat(cards).slice(0, 30);
        Sfx.play("click");
        if (p.kind === "undo")
            undoLast(c.n);
        else if (p.kind === "open" && win)
            win.goTab(p.tab);
        else if (p.kind === "gamemode") {
            RuntimeState.gameMode = p.value === "toggle" ? !RuntimeState.gameMode : p.value === "on";
            setCard(c.n, { state: "done", note: "Game mode is " + (RuntimeState.gameMode ? "on." : "off.") });
        } else if (p.kind === "import")
            run(c.n, "inspect", ["-Pack", p.path]);
        else if (p.kind === "ipclist") {
            if (ipcProc.running)
                setCard(c.n, { state: "error", note: "Still reading the last list." });
            else {
                ipcProc.n = c.n;
                ipcProc.command = [(Cae.WinSettings.packageDir ? Cae.WinSettings.packageDir + "/qs/qs.exe" : "qs"), "ipc", "-p", Quickshell.shellPath("shell.qml"), "show"];
                ipcProc.running = true;
            }
        }
    }

    function card(n) {
        for (let i = 0; i < cards.length; i++)
            if (cards[i].n === n)
                return cards[i];
        return null;
    }
    function setCard(n, patch) {
        cards = cards.map(c => {
            if (c.n !== n)
                return c;
            const o = Object.assign({}, c);
            for (const k in patch)
                o[k] = patch[k];
            return o;
        });
    }

    // a change: apply it now, revert by itself unless you press Keep
    // applies everything a plan changes and returns what puts it back
    function applyPlan(p) {
        const e = { kind: "keys", changes: [], wall: null, cfg: [], files: [], renames: [], wm: [], abar: [], labels: [] };
        (p.abar || []).forEach(z => {
            e.abar.push({ zone: z.zone, from: AB.AetherBarConfig.zone(z.zone).slice() });
            e.labels.push(z.label);
            AB.AetherBarConfig.setZone(z.zone, z.to);
        });
        (p.changes || []).forEach(ch => {
            e.changes.push({ key: ch.key, from: Cae.WinSettings.keyValue(ch.key) });
            e.labels.push(Cat.human(ch.key));
            Cae.WinSettings.setKey(ch.key, ch.to);
        });
        if (p.wallDir) {
            e.wall = CaeCfg.GlobalConfig.paths.wallpaperDir;
            e.labels.push("wallpaper folder");
            CaeCfg.GlobalConfig.paths.wallpaperDir = p.wallDir.to;
        }
        (p.cfg || []).forEach(c => {
            e.cfg.push({ path: c.path, from: cfgGet(c.path) });
            e.labels.push(c.path);
            cfgSet(c.path, c.to);
        });
        // put back = the whole hyprland.conf as it was (an option that wasn't set must not come back as "key =")
        if ((p.wm || []).length && !Cae.HyprConf.usingNiri && !Cae.HyprConf.usingLua)
            e.wmText = readText(Cae.HyprConf.path);
        (p.wm || []).forEach(w => {
            e.wm.push({ key: w.key, from: String(w.from ?? "") });
            e.labels.push(w.key);
            Cae.HyprConf.setOption(w.key, String(w.to));
        });
        (p.files || []).forEach(f => {
            let text = f.text;
            if (text === undefined || text === null)
                text = f.copyFrom ? readText(f.copyFrom) : null;
            if (text === null)
                text = "import QtQuick\n\nItem {\n}\n";
            e.files.push({ path: f.path, old: readText(f.path) });
            e.labels.push(f.label || String(f.path).replace(/^.*[\\\/]/, ""));
            writeText(f.path, text);
            if (f.edit)
                openLater.paths = openLater.paths.concat([f.path]);
        });
        (p.renames || []).forEach(r => {
            const name = String(r.to).replace(/^.*[\\\/]/, "");
            if (WinFs.FsUtils.renamePath(r.from, name)) {
                e.renames.push({ path: r.to, name: String(r.from).replace(/^.*[\\\/]/, "") });
                e.labels.push(r.label + " " + r.now);
            } else
                e.failed = (e.failed ? e.failed + ", " : "") + r.label;
        });
        if (openLater.paths.length)
            openLater.restart();
        if (p.run)
            runAction(p.run);
        return e;
    }
    function preview(n) {
        const c = card(n);
        if (!c)
            return;
        // another card still counting down: put that one back first (this used to ignore the click silently)
        if (page.previewing >= 0 && page.previewing !== n)
            drop(page.previewing);
        if (page.previewing === n)
            return;
        let e;
        try {
            e = applyPlan(c.plan);
        } catch (err) {
            setCard(n, { state: "error", note: "Could not try it: " + err });
            return;
        }
        if ((c.plan.files || []).some(f => f.edit)) {
            // a new file you're about to edit: no countdown, it's just there (undo removes it)
            page.undoStack = page.undoStack.concat([e]);
            setCard(n, { state: "kept", data: e, note: "Made it and opened it. Type undo to remove it again." });
            return;
        }
        setCard(n, { state: "preview", data: e, note: e.failed ? "Could not rename: " + e.failed : "" });
        page.previewing = n;
        page.countdown = 20;
        tick.restart();
    }
    function keep(n) {
        const c = card(n);
        if (!c)
            return;
        tick.stop();
        page.previewing = -1;
        page.undoStack = page.undoStack.concat([c.data]);
        setCard(n, { state: "kept", note: "Kept. Type undo to put it back." });
    }
    function revert(entry) {
        (entry.changes || []).slice().reverse().forEach(ch => Cae.WinSettings.setKey(ch.key, ch.from));
        if (entry.wall !== null && entry.wall !== undefined)
            CaeCfg.GlobalConfig.paths.wallpaperDir = entry.wall;
        (entry.cfg || []).slice().reverse().forEach(c => cfgSet(c.path, c.from));
        if (entry.wmText !== undefined && entry.wmText !== null)
            Cae.HyprConf.writeOwn(Cae.HyprConf.path, entry.wmText);
        else
            (entry.wm || []).slice().reverse().filter(w => w.from !== "").forEach(w => Cae.HyprConf.setOption(w.key, w.from));
        (entry.abar || []).slice().reverse().forEach(z => AB.AetherBarConfig.setZone(z.zone, z.from));
        (entry.renames || []).slice().reverse().forEach(r => WinFs.FsUtils.renamePath(r.path, r.name));
        (entry.files || []).slice().reverse().forEach(f => {
            if (f.old === null)
                WinFs.FsUtils.removeFile(f.path);
            else
                writeText(f.path, f.old);
        });
    }
    function drop(n) {
        const c = card(n);
        tick.stop();
        if (page.previewing === n)
            page.previewing = -1;
        if (!c)
            return;
        revert(c.data);
        setCard(n, { state: "undone", note: "Put back." });
    }
    function undoLast(n) {
        if (page.previewing >= 0) {
            const p = page.previewing;
            drop(p);
            setCard(n, { state: "done", note: "Put back the change you were trying." });
            return;
        }
        if (!page.undoStack.length) {
            setCard(n, { state: "done", note: "Nothing to undo here." });
            return;
        }
        const e = page.undoStack[page.undoStack.length - 1];
        page.undoStack = page.undoStack.slice(0, -1);
        if (e.kind === "pack") {
            if (e.cmdOld !== null && e.cmdOld !== undefined)
                writeText(Cae.UserExt.dir + "/commands.json", e.cmdOld);
            run(n, "undo", []);
        }
        else {
            revert(e);
            setCard(n, { state: "done", note: "Put back: " + ((e.labels || []).join(", ") || "the last change") + "." });
        }
    }

    // the script side: export, inspect, apply, undo. One at a time.
    function run(n, action, args) {
        if (page.job) {
            setCard(n, { state: "error", note: "Still busy with the last one. Try again in a moment." });
            return;
        }
        page.job = { n: n, action: action };
        setCard(n, { state: "busy", note: action === "export" || action === "share" ? "Making your zip..." : action === "inspect" ? "Reading the pack..." : action === "apply" ? "Importing..." : "Undoing..." });
        proc.command = ["powershell.exe", "-NoProfile", "-ExecutionPolicy", "Bypass", "-File", page.script, "-Action", action,
                        "-Pkg", Cae.WinSettings.packageDir].concat(args);
        proc.running = true;
    }
    function done(text) {
        const j = page.job;
        page.job = null;
        if (!j)
            return;
        let r = null;
        const line = String(text || "").trim().split(/\r?\n/).filter(l => l.trim().indexOf("{") === 0).pop();
        try { r = JSON.parse(line); } catch (e) { r = null; }
        if (!r || !r.ok) {
            setCard(j.n, { state: "error", note: r && r.error ? r.error : "The helper script failed: " + String(text || "no output").slice(0, 300) });
            return;
        }
        const c = card(j.n);
        if (j.action === "export") {
            if (c && c.handoff) {
                Quickshell.clipboardText = H.prompt(c.plan.ask || c.said, r.zip);
                Qt.openUrlExternally("https://claude.ai/new");
                Qt.openUrlExternally("file:///" + String(r.folder).replace(/\\/g, "/"));
                setCard(j.n, { state: "done", data: r, note: "claude.ai is open and the prompt is on your clipboard. Drag " + String(r.zip).replace(/^.*[\\\/]/, "") + " from the folder that opened into the chat, paste, send. When it gives you a pack, type: import <path to the zip>" });
            } else
                setCard(j.n, { state: "done", data: r, note: "Saved " + r.zip + " (" + Math.max(1, Math.round(r.size / 1024)) + " KB, " + r.edits + " changed files). Give it to Claude or any AI with your question; SKILL.md inside tells it how Aether works." });
        } else if (j.action === "share") {
            const loc = (r.local || []).filter(x => x);
            setCard(j.n, { state: "done", data: r, note: "Saved " + r.zip + (r.commands ? " (with " + r.commands + " launcher command" + (r.commands === 1 ? "" : "s") + ")" : "") + ". They import it with: import <the zip>." +
                           (loc.length ? " It points at files on your PC that are not in the zip - send those too: " + loc.join(", ") : "") });
        } else if (j.action === "inspect") {
            setCard(j.n, { state: "inspected", data: r, note: "" });
        } else if (j.action === "apply") {
            const m = (c && c.data && c.data.manifest) || {};
            const entry = c.pending;
            applySettings(m);
            const cmdOld = addPackCommands(m);
            Cae.UserExt.rescan();   // a pack's user/ files may be in folders made just now
            page.undoStack = page.undoStack.concat([{ kind: "pack", name: r.name, cmdOld: cmdOld }]);
            setCard(j.n, { state: "kept", note: "Imported \"" + r.name + "\": " + r.files + (r.files === 1 ? " file" : " files") + (entry.keys ? ", " + entry.keys + " settings" : "") +
                           (cmdOld !== null ? ", launcher " + m.commands.map(c => ">" + c.name).join(" ") : "") + ". Type undo to put it all back." });
        } else if (j.action === "undo") {
            let s = null;
            try { s = r.settings ? JSON.parse(r.settings) : null; } catch (e) { s = null; }
            if (s) {
                for (const k in (s.keys || {}))
                    Cae.WinSettings.setKey(k, s.keys[k]);
                if (s.wallpaperDir !== undefined && s.wallpaperDir !== null)
                    CaeCfg.GlobalConfig.paths.wallpaperDir = s.wallpaperDir;
            }
            setCard(j.n, { state: "done", note: "Put back \"" + (r.name || "the pack") + "\": " + r.files + (r.files === 1 ? " file" : " files") + (s ? " and its settings." : ".") });
        }
    }

    // a pack's "commands": added to (or replacing same-named) launcher commands; returns the old commands.json
    // text for undo, or null when the pack adds none (or commands.json has an error, so it's left alone)
    function addPackCommands(m) {
        const add = (m.commands || []).filter(c => c && typeof c.name === "string" && /^[A-Za-z0-9][\w -]*$/.test(c.name));
        if (!add.length || Cae.UserExt.commandsError)
            return null;
        const p = Cae.UserExt.dir + "/commands.json";
        const old = readText(p);
        const names = add.map(c => c.name.toLowerCase());
        const list = Cae.UserExt.fileCommands.filter(c => names.indexOf(String(c.name).toLowerCase()) < 0).concat(add);
        writeText(p, JSON.stringify({ commands: list }, null, 4) + "\n");
        return old === null ? "{\n    \"commands\": []\n}\n" : old;
    }
    function reloadNow(n, full) {
        if (full) {
            setCard(n, { state: "done", note: "Reloading..." });
            Qt.callLater(() => Quickshell.reload(false));
        } else {
            Cae.UserExt.rescan();
            setCard(n, { state: "done", note: "Looked at your files again." });
        }
    }

    // what a pack's aether-pack.json asks for, as settings
    function packKeys(m) {
        const keys = [];
        for (const k in (m.set || {}))
            if (Cae.WinSettings.keyValue(k) !== undefined && k !== "pinHash" && k !== "pinSalt")
                keys.push(k);
        if ((m.games || []).length && keys.indexOf("gmGames") < 0)
            keys.push("gmGames");
        return keys;
    }
    function importPack(n) {
        const c = card(n);
        if (!c || !c.data)
            return;
        const m = c.data.manifest || {};
        const old = { keys: {}, wallpaperDir: m.wallpaperDir ? CaeCfg.GlobalConfig.paths.wallpaperDir : null };
        const keys = packKeys(m);
        keys.forEach(k => old.keys[k] = Cae.WinSettings.keyValue(k));
        setCard(n, { pending: { keys: keys.length } });
        run(n, "apply", ["-Pack", c.data.dir, "-Old", "uri:" + encodeURIComponent(JSON.stringify(old))]);
    }
    function applySettings(m) {
        for (const k in (m.set || {}))
            Cae.WinSettings.setKey(k, m.set[k]);
        if ((m.games || []).length) {
            const list = String(Cae.WinSettings.keyValue("gmGames") || "").split(",").map(s => s.trim()).filter(s => s.length);
            m.games.forEach(g => {
                const exe = String(g).split("=")[0].trim().toLowerCase();
                for (let i = list.length - 1; i >= 0; i--)
                    if (list[i].split("=")[0].trim().toLowerCase() === exe)
                        list.splice(i, 1);
                list.push(String(g).trim());
            });
            Cae.WinSettings.setKey("gmGames", list.join(", "));
        }
        if (m.wallpaperDir)
            CaeCfg.GlobalConfig.paths.wallpaperDir = String(m.wallpaperDir).replace(/\\/g, "/");
    }

    // window closed while a change was being tried: put it back (as the countdown would have)
    Component.onDestruction: if (page.previewing >= 0) {
        try { page.revert(page.card(page.previewing).data); } catch (e) {}
    }
    Component.onCompleted: if (AetherSettings.pending) {
        const t = AetherSettings.pending;
        AetherSettings.pending = "";
        ask(t);
    } else if (!Prefs.vsMenu)            // the VS menu keeps the keys (Q E A D); click the box to type
        Qt.callLater(input.focusInput)
    Connections {
        target: AetherSettings
        function onPendingChanged(): void {
            if (!AetherSettings.pending)
                return;
            const t = AetherSettings.pending;
            AetherSettings.pending = "";
            page.ask(t);
        }
    }

    FileView {
        id: keysFile
        path: Cae.WinSettings.path
        blockLoading: true
        printErrors: false
    }
    Process {
        id: proc
        stdout: StdioCollector {
            onStreamFinished: page.done(this.text)
        }
    }
    Component {
        id: writerC
        FileView {
            blockLoading: true
            printErrors: false
        }
    }
    Timer {
        id: openLater
        property var paths: []
        interval: 500   // after the file is on disk
        onTriggered: {
            paths.forEach(p => page.editFile(p));
            paths = [];
        }
    }
    Process {
        id: ipcProc
        property int n: -1
        stdout: StdioCollector {
            onStreamFinished: {
                const lines = String(this.text || "").split(/\r?\n/).map(l => l.replace(/\s+$/, "")).filter(l => l.length);
                const out = lines.map(l => /^\s*target\s+/.test(l) ? l.replace(/^\s*target\s+/, "") : "   " + l.replace(/^\s*function\s+/, "").replace(/\s*:\s*\w+$/, ""));
                page.setCard(ipcProc.n, { state: "done", note: "", text: out.join("\n") + "\n\nRun one: ipc <target> <function> [args]. Keep it: command add <name> = ipc ..." });
            }
        }
    }
    Timer {
        id: tick
        interval: 1000
        repeat: true
        onTriggered: {
            if (page.away)
                return;
            page.countdown--;
            if (page.countdown <= 0 && page.previewing >= 0)
                page.drop(page.previewing);
        }
    }

    SectionTitle {
        width: parent.width
        text: "Helper"
        sub: "Say what you want changed. Type it here or after >aether in any launcher. You see it live before you keep it."
    }

    Rectangle {
        width: parent.width
        height: askCol.implicitHeight + 32
        radius: M3.rXL
        color: M3.surfaceC

        Column {
            id: askCol
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.top: parent.top
            anchors.margins: 16
            spacing: 12

            Row {
                width: parent.width
                spacing: 10
                Field {
                    id: input
                    width: parent.width - askBtn.width - 10
                    placeholder: "e.g. bar noctalia, walls D:/Wallpapers, find lock blur, export"
                    onAccepted: {
                        page.ask(text);
                        text = "";
                    }
                }
                Btn {
                    id: askBtn
                    text: "Go"
                    sym: "send"
                    primary: true
                    anchors.verticalCenter: input.verticalCenter
                    onClicked: {
                        page.ask(input.text);
                        input.text = "";
                    }
                }
            }
            Flow {
                width: parent.width
                spacing: 8
                Repeater {
                    model: page.examples
                    Btn {
                        required property string modelData
                        text: modelData
                        variant: "outlined"
                        onClicked: page.ask(modelData)
                    }
                }
            }
        }
    }

    Repeater {
        model: page.cards

        Rectangle {
            id: cardBox
            required property var modelData
            readonly property var p: modelData.plan
            readonly property string st: modelData.state
            width: page.column.width
            height: body.implicitHeight + 32
            radius: M3.rXL
            color: st === "preview" ? M3.primaryContainer : M3.surfaceC
            border.width: st === "error" ? 1 : 0
            border.color: "#ffb4ab"
            Behavior on color { ColorAnimation { duration: 160 } }

            Column {
                id: body
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.top: parent.top
                anchors.margins: 16
                spacing: 8

                T {
                    width: parent.width
                    text: "> " + cardBox.modelData.said
                    color: M3.inkDim
                    font.pixelSize: 12
                    elide: Text.ElideRight
                }
                T {
                    width: parent.width
                    kind: "title"
                    text: cardBox.p.title
                    font.pixelSize: 17
                    font.weight: Font.DemiBold
                    wrapMode: Text.Wrap
                }
                T {
                    width: parent.width
                    visible: text.length > 0
                    text: cardBox.modelData.text || cardBox.p.text || ""
                    color: M3.inkDim
                    font.family: cardBox.p.kind === "help" || cardBox.p.kind === "ipclist" || /\n/.test(text) ? Fonts.family("mono") : Fonts.family("body")
                    font.pixelSize: 13
                    wrapMode: Text.Wrap
                }

                // what a change will do: from -> to
                Repeater {
                    model: cardBox.p.kind === "change" ? (cardBox.p.changes || [])
                        .concat(cardBox.p.wallDir ? [{ label: "Wallpaper folder", from: cardBox.p.wallDir.from, to: cardBox.p.wallDir.to }] : [])
                        .concat((cardBox.p.cfg || []).map(c => ({ label: c.label, from: c.from, to: c.to })))
                        .concat((cardBox.p.wm || []).map(w => ({ label: w.label, from: w.from === "" ? "(not set)" : w.from, to: w.to })))
                        .concat((cardBox.p.files || []).map(f => ({ label: f.label, from: f.from, to: f.to })))
                        .concat((cardBox.p.renames || []).map(r => ({ label: r.label, from: r.was, to: r.now })))
                        .concat((cardBox.p.abar || []).map(z => ({ label: z.label, from: z.from.join(", ") || "(empty)", to: z.to.join(", ") || "(empty)" }))) : []
                    T {
                        required property var modelData
                        width: body.width
                        text: modelData.label + ":  " + H.show(modelData.from) + "  →  " + H.show(modelData.to)
                        font.pixelSize: 13
                        wrapMode: Text.Wrap
                    }
                }

                // answers: places to go
                Repeater {
                    model: cardBox.p.hits || []
                    Rectangle {
                        id: hit
                        required property var modelData
                        width: body.width
                        height: hitCol.implicitHeight + 16
                        radius: M3.rM
                        color: hitM.containsMouse ? M3.surfaceHigh : "transparent"
                        Column {
                            id: hitCol
                            anchors.left: parent.left
                            anchors.right: parent.right
                            anchors.verticalCenter: parent.verticalCenter
                            anchors.leftMargin: 10
                            anchors.rightMargin: 10
                            T { width: parent.width; text: hit.modelData.title; font.pixelSize: 13; font.weight: Font.Medium; elide: Text.ElideRight }
                            T { width: parent.width; text: hit.modelData.sub || ""; visible: text.length > 0; color: M3.inkDim; font.pixelSize: 12; wrapMode: Text.Wrap; maximumLineCount: 2; elide: Text.ElideRight }
                        }
                        MouseArea {
                            id: hitM
                            anchors.fill: parent
                            hoverEnabled: true
                            enabled: !!hit.modelData.tab
                            cursorShape: enabled ? Qt.PointingHandCursor : Qt.ArrowCursor
                            onClicked: if (page.win) page.win.goTab(hit.modelData.tab)
                        }
                    }
                }

                // a pack, read but not imported yet
                T {
                    width: parent.width
                    visible: cardBox.st === "inspected"
                    readonly property var m: cardBox.modelData.data ? cardBox.modelData.data.manifest || {} : {}
                    readonly property var fl: cardBox.modelData.data ? cardBox.modelData.data.files || [] : []
                    text: visible ? ("\"" + (m.name || "Unnamed pack") + "\"" + (m.about ? "\n" + m.about : "") +
                        (Object.keys(m.set || {}).length ? "\nSettings: " + Object.keys(m.set).map(k => k + " = " + H.show(m.set[k])).join(", ") : "") +
                        ((m.games || []).length ? "\nGame mode games: " + m.games.join(", ") : "") +
                        (m.wallpaperDir ? "\nWallpaper folder: " + m.wallpaperDir : "") +
                        ((m.commands || []).length ? "\nLauncher commands: " + m.commands.map(c => ">" + c.name + " (" + H.describe(c) + ")").join(", ") : "") +
                        (fl.length ? "\nFiles: " + fl.map(f => f.rel + (f.replaces ? " (replaces yours)" : " (new)")).join(", ") : "")) : ""
                    font.pixelSize: 13
                    wrapMode: Text.Wrap
                }
                T {
                    width: parent.width
                    readonly property var fl: (cardBox.modelData.data && cardBox.modelData.data.files ? cardBox.modelData.data.files.filter(f => f.runs).map(f => f.rel) : [])
                        .concat(cardBox.modelData.data && cardBox.modelData.data.manifest && Array.isArray(cardBox.modelData.data.manifest.commands)
                            ? cardBox.modelData.data.manifest.commands.filter(c => c && c.exec).map(c => "launcher >" + c.name) : [])
                    visible: cardBox.st === "inspected" && fl.length > 0
                    text: "⚠ These can run programs on your PC: " + fl.join(", ") + ". Only import packs from someone you trust, or read them first."
                    color: "#ffb4ab"
                    font.pixelSize: 13
                    wrapMode: Text.Wrap
                }

                // asking before anything leaves the PC
                T {
                    width: parent.width
                    visible: cardBox.st === "asking"
                    text: "This makes a zip of your build (settings with passwords and the PIN removed, your own parts in user/, and the shell files you changed), copies a prompt to your clipboard and opens claude.ai in your browser. Nothing is sent until you attach the zip and press send yourself. OK?"
                    font.pixelSize: 13
                    wrapMode: Text.Wrap
                }

                T {
                    width: parent.width
                    visible: text.length > 0
                    text: cardBox.st === "preview" ? (page.away ? "Live now. Paused while this window is covered - " : "Live now. Putting it back in ") + page.countdown + " s unless you keep it." : cardBox.modelData.note
                    font.pixelSize: 13
                    font.weight: Font.Medium
                    color: cardBox.st === "error" ? "#ffb4ab" : M3.primary
                    wrapMode: Text.Wrap
                }

                Flow {
                    width: parent.width
                    spacing: 8
                    Btn { visible: cardBox.p.kind === "change" && cardBox.st === "ready"; text: (cardBox.p.files || []).some(f => f.edit) ? "Make it" : "Try it"; sym: "visibility"; primary: true; onClicked: page.preview(cardBox.modelData.n) }
                    Btn { visible: cardBox.p.kind === "run"; text: "Run"; sym: "play_arrow"; primary: cardBox.st === "ready"; onClicked: { page.runAction(cardBox.p.run); page.setCard(cardBox.modelData.n, { state: "done", note: "Done." }); } }
                    Btn { visible: cardBox.p.kind === "file"; text: "Open in editor"; sym: "edit"; primary: true; onClicked: page.editFile(cardBox.p.path) }
                    Btn { visible: cardBox.st === "preview"; text: "Keep"; sym: "check"; primary: true; onClicked: page.keep(cardBox.modelData.n) }
                    Btn { visible: cardBox.st === "preview"; text: "Put it back"; sym: "undo"; onClicked: page.drop(cardBox.modelData.n) }
                    Btn { visible: cardBox.p.kind === "export" && cardBox.st === "ready"; text: "Make the zip"; sym: "folder_zip"; primary: true; onClicked: page.run(cardBox.modelData.n, "export", []) }
                    Btn { visible: cardBox.p.kind === "share" && cardBox.st === "ready"; text: "Make the zip"; sym: "folder_zip"; primary: true
                          onClicked: page.run(cardBox.modelData.n, "share", ["-Kind", cardBox.p.partKind, "-Name", cardBox.p.name, "-Cmds", "uri:" + encodeURIComponent(JSON.stringify(cardBox.p.cmds || []))]) }
                    Btn { visible: cardBox.p.kind === "reload" && cardBox.st === "ready"; text: "Reload"; sym: "refresh"; primary: true; onClicked: page.reloadNow(cardBox.modelData.n, !!cardBox.p.full) }
                    Btn { visible: (cardBox.p.kind === "export" || cardBox.p.kind === "share" || !!cardBox.modelData.handoff) && cardBox.st === "done" && !!cardBox.modelData.data; text: "Open folder"; sym: "folder_open"; onClicked: Qt.openUrlExternally("file:///" + String(cardBox.modelData.data.folder).replace(/\\/g, "/")) }
                    Btn { visible: cardBox.st === "inspected"; text: "Import"; sym: "download"; primary: true; onClicked: page.importPack(cardBox.modelData.n) }
                    Btn { visible: cardBox.st === "inspected"; text: "Cancel"; variant: "text"; onClicked: page.setCard(cardBox.modelData.n, { state: "undone", note: "Not imported." }) }
                    Btn { visible: (cardBox.p.kind === "unknown" || !!cardBox.p.canAsk) && cardBox.st === "ready"; text: "Ask claude.ai"; sym: "open_in_new"; variant: cardBox.p.kind === "unknown" ? "filled" : "outlined"; onClicked: page.setCard(cardBox.modelData.n, { state: "asking" }) }
                    Btn { visible: cardBox.st === "asking"; text: "Yes, open claude.ai"; sym: "check"; primary: true; onClicked: { page.setCard(cardBox.modelData.n, { handoff: true }); page.run(cardBox.modelData.n, "export", []); } }
                    Btn { visible: cardBox.st === "asking"; text: "No"; variant: "text"; onClicked: page.setCard(cardBox.modelData.n, { state: "ready" }) }
                }
            }
        }
    }
}
