pragma Singleton
pragma ComponentBehavior: Bound

// One file for a whole look: ~/.config/caelestia/rice.conf
//
// Written to be edited by hand - or by an AI - and shared like a Hyprland conf or a YASB config: one line per
// option, `key = value`, and a line starting with # is a comment. Save the file and the desktop changes at once;
// the Settings > Rice page (and `Caelestia.exe --settings`) edits the same file.
//
// The prefixes say where a key belongs, so nobody has to know which of the ~15 config files holds what:
//   bar.*  dock.*  dash.*       the Aether bar / dock / dashboard   (aether-bar.json)
//   windows.*                   which shell draws what, window options (windows.json)
//   caelestia.<part>.<option>   Caelestia's own parts               (~/.config/caelestia/<part>.json)
//   colours.scheme / flavour    the colour scheme                  (caelestia scheme set)
//
// The vocabulary (every key, in plain English, with the allowed answers) is services/riceKeys.js, and it is the
// same list the Settings page shows and docs/RICING.md is written from. An unknown key is reported with its line
// number and nothing else is touched - a typo never half-applies a rice.
import QtQuick
import Quickshell
import Quickshell.Io
import Caelestia.Config
import qs.services
import qs.utils
import qs.modules.aetherbar as AB
import "riceKeys.js" as Keys
import "riceAll.js" as All

Singleton {
    id: root

    readonly property string path: `${Paths.config}/rice.conf`
    property bool loaded: false
    property string status: "Reading your rice file…"
    property var errors: []          // [{ line, msg }] - each a line the file could not apply
    property int applied: 0          // how many lines of the last read changed something
    property string lastText: ""     // so our own writes are not applied twice
    property int waits: 0            // how many times we waited for the stores to load

    // functions, not properties: handing a .pragma library's array to a QML property makes the engine warn
    // ("JSValue can't be reassigned to another engine") and copies it for nothing
    // copies, built here: handing a .pragma library's own arrays to QML makes the engine warn
    // ("JSValue can't be reassigned to another engine") and copies them anyway
    function catalog(): var {
        const out = [];
        for (const g of Keys.groups) {
            const keys = [];
            for (const k of g.keys)
                keys.push({ k: k.k, about: k.about });
            out.push({ name: g.name, sub: g.sub, keys: keys });
        }
        return out;
    }
    function templates(): var {
        const out = [];
        for (const t of Keys.templates)
            out.push({ id: t.id, name: t.name, about: t.about, body: t.body });
        return out;
    }

    // EVERY option every store holds, split into the part that owns it (services/riceAll.js, generated from the
    // config files by tools/gen-rice-all.ps1). The curated list above is the friendly tour; this is the workshop.
    function parts(): var {
        const out = [];
        for (const p of All.parts) {
            const keys = [];
            for (const k of p.keys)
                keys.push(String(k));
            out.push({ id: String(p.id), name: String(p.name), sub: String(p.sub), keys: keys });
        }
        return out;
    }

    // one flat list of every option, for the settings search: {k, part, about}
    function searchIndex(): var {
        const out = [];
        for (const p of All.parts) {
            for (const k of p.keys) {
                const known = Keys.find(String(k));
                out.push({ k: String(k), part: String(p.name),
                    about: String(All.noteFor(String(k)) || (known && known.about ? known.about : "")) });
            }
        }
        return out;
    }

    // ---------------------------------------------------------------- reading

    FileView {
        id: file

        path: root.path
        watchChanges: true
        printErrors: false
        onFileChanged: reload()

        onLoaded: {
            root.loaded = true;
            const t = text();
            if (t === root.lastText)
                return;
            root.apply(t);
        }
        onLoadFailed: err => {
            if (err !== FileViewError.FileNotFound) {
                retry.restart();       // an editor that saves by replacing the file leaves it unreadable for a moment
                return;
            }
            // first run: a starter rice file with everything commented out, so opening it changes nothing
            root.loaded = true;
            root.write(root.starter());
            root.status = "Made " + root.path.replace(/\//g, "\\") + " - a starter file. Every line in it starts with #, so nothing is changed until you edit it.";
        }
    }

    property Timer retry: Timer {
        interval: 250
        onTriggered: file.reload()
    }

    // ---------------------------------------------------------------- the file's own words

    function starter(): string {
        return [
            "# Your Aether rice",
            "#",
            "# One option per line:  key = value      A line starting with # is a comment (only whole lines).",
            "# Save the file and the change is on screen at once. Settings > Rice edits this same file, lists every",
            "# key with what it does, and can copy your current desktop into it.",
            "#",
            "# Nothing is active yet - the lines below are examples. Delete the leading # to use one.",
            "#",
            "# the bar you see (aether-bar.json)",
            "# bar.style = floating          floating | full | islands | notch | minimal",
            "# bar.barHeight = 34",
            "# bar.barOpacity = 0.8",
            "# bar.gap = 8",
            "# bar.radius = 14",
            "# bar.center = clock",
            "# bar.end = music, tray, volume, notifs, power",
            "",
            "# the dock",
            "# dock.dock = true",
            "# dock.dockPos = bottom",
            "# dock.dockIcon = 44",
            "",
            "# which shell draws what (windows.json)",
            "# windows.mixBar = aether",
            "# windows.mixLauncher = caelestia",
            "# windows.titleBars = themed",
            "# windows.glass = off",
            "",
            "# colours",
            "# colours.scheme = gruvbox",
            "# colours.flavour = hard",
            "",
            "# Caelestia's own parts, when Caelestia draws them",
            "# caelestia.appearance.font.scale = 1.1",
            "",
            "# Tip: press \"Capture my desktop\" on this page to fill the file with what you have now, then change",
            "# the lines you want. A rice is just that file - copy it to someone else and it is their desktop too.",
            ""
        ].join("\n");
    }

    // ---------------------------------------------------------------- applying

    function apply(text: string): void {
        // setting an option before its store has read its file would be overwritten by the store's own load
        if (!AB.AetherBarConfig.loaded || !WinSettings.loaded) {
            if (root.waits < 20) {
                root.waits++;
                root.lastText = "";        // read the file again once the stores are up
                root.status = "Waiting for the bar and window settings to load…";
                root.retryIt.start();
                return;
            }
        }
        root.waits = 0;
        root.lastText = text;
        const lines = String(text).split(/\r?\n/);
        const queue = [];
        const errs = [];
        for (let i = 0; i < lines.length; i++) {
            const line = lines[i].trim();
            if (line === "")
                continue;
            if (line.startsWith("#") || line.startsWith(";"))
                continue;
            if (line.startsWith("["))            // section headers are for humans only
                continue;
            const eq = line.indexOf("=");
            if (eq < 0) {
                errs.push({ line: i + 1, msg: "no \"=\" on this line - write  key = value" });
                continue;
            }
            queue.push({ line: i + 1, key: line.slice(0, eq).trim(), val: line.slice(eq + 1).trim() });
        }
        root.queue = queue;
        root.pendingErrs = errs;
        root.applied = 0;
        root.errors = errs;
        root.status = queue.length ? "Applying…" : "No active lines: every line is a comment.";
        // One option per tick: each of these stores rewrites its whole JSON file on every change, and two writes in
        // the same tick raced (the slower, older snapshot landed last and silently undid the newer option).
        if (queue.length === 0)
            root.finish();
        else
            pump.start();
    }

    property var queue: []
    property var pendingErrs: []

    property Timer pump: Timer {
        interval: 50
        repeat: true
        onTriggered: {
            if (root.queue.length === 0) {
                pump.stop();
                root.finish();
                return;
            }
            const it = root.queue.shift();
            const err = root.set(it.key, it.val);
            if (err)
                root.pendingErrs.push({ line: it.line, msg: err });
            else
                root.applied++;
            root.errors = root.pendingErrs.slice();
            if (root.queue.length === 0) {
                pump.stop();
                root.finish();
            }
        }
    }

    function finish(): void {
        const errs = root.pendingErrs;
        console.info(`rice.conf: ${root.applied} line(s) applied, ${errs.length} error(s)` + (errs.length ? ` - line ${errs[0].line}: ${errs[0].msg}` : ""));
        root.status = errs.length
            ? `Applied ${root.applied} line(s). ${errs.length} line(s) need a fix - nothing else was touched.`
            : root.applied ? `Applied ${root.applied} line(s). All of it is live.` : "No active lines: every line is a comment.";
    }

    property Timer retryIt: Timer {
        interval: 800
        onTriggered: file.reload()
    }

    // "" = applied, otherwise what is wrong with the line
    function set(key: string, raw: string): string {
        const parts = key.split(".").filter(p => p.length > 0);
        if (parts.length < 2)
            return `"${key}" is too short - write <part>.<option>, e.g. bar.barHeight = 34`;
        const head = parts[0];
        const rest = parts.slice(1).join(".");

        const known = Keys.find(key);
        if (known && known.values && head !== "colours") {
            const first = raw.toLowerCase().split(/\s+/)[0];
            if (known.values.indexOf(first) < 0)
                return `"${first}" is not one of: ${known.values.join(", ")}`;
        }

        if (head === "colours")
            return root.setScheme(parts.slice(1), raw);

        if (head === "wall")
            return root.setWall(rest, raw);

        if (head === "bar" || head === "dock" || head === "dash") {
            const cur = AB.AetherBarConfig[rest];
            if (cur === undefined)
                return `the Aether bar has no "${rest}" - the bar's own page lists every option`;
            const p = root.parse(cur, raw);
            if (p.err)
                return p.err;
            AB.AetherBarConfig[rest] = p.v;
            return "";
        }

        if (head === "windows") {
            const cur = WinSettings.keyValue(rest);
            if (cur === undefined)
                return `there is no Windows option "${rest}" - System > Windows lists them`;
            const p = root.parse(cur, raw);
            if (p.err)
                return p.err;
            WinSettings.setKey(rest, p.v);
            return "";
        }

        if (head === "dss") {
            // DarkShadowShell's own bar (borrowed into the rice so it can be tuned from one place)
            const cur = BarFiles.read("riceBar", rest);
            if (cur === undefined)
                return `DarkShadowShell's bar has no "${rest}" - plug its bar in first (windows.mixBar = dss)`;
            const p = root.parse(cur, raw);
            if (p.err)
                return p.err;
            BarFiles.write("riceBar", rest, p.v);
            return "";
        }

        if (head === "caelestia") {
            const part = parts[1];
            if (parts.length < 3)
                return "write caelestia.<part>.<option>, e.g. caelestia.appearance.font.scale = 1.1";
            const node = GlobalConfig[part];
            if (!node)
                return `Caelestia has no "${part}" part (bar, appearance, general, launcher, notifs, ...)`;
            return root.setNode(node, parts.slice(2), raw, part);
        }

        return `"${head}" is not a part - use bar, dock, dash, windows, caelestia, dss or colours`;
    }

    function setNode(node: var, parts: var, raw: string, path: string): string {
        const key = parts[0];
        let d = null;
        try {
            d = node && node.descriptorFor ? node.descriptorFor(key) : null;
        } catch (e) {
            d = null;
        }
        if (!d || d.key !== key)
            return `no "${key}" in ${path}` + (parts.length > 1 ? " / " + parts.slice(0, -1).join(".") : "");
        if (d.isNode) {
            if (parts.length < 2)
                return `"${key}" holds more options - write ${key}.<option>`;
            return root.setNode(node[key], parts.slice(1), raw, path + "." + key);
        }
        const p = root.parse(node[key], raw);
        if (p.err)
            return p.err;
        node[key] = p.v;
        return "";
    }

    // colours are not a config key: the scheme is a command (the same one the launcher's picker runs)
    function setScheme(parts: var, raw: string): string {
        const what = parts[0];
        if (what === "scheme") {
            const bits = raw.split(/\s+/);
            const known = Keys.find("colours.scheme");
            const name = String(bits[0] || "").toLowerCase();
            if (known && known.values.indexOf(name) < 0)
                return `"${bits[0]}" is not a scheme - one of: ${known.values.join(", ")}`;
            root.schemeSet(name, bits.length > 1 ? bits[1] : "");
            return "";
        }
        if (what === "flavour") {
            root.schemeSet(String(Colours.scheme || ""), raw);
            return "";
        }
        return "colours has two keys: colours.scheme and colours.flavour";
    }

    function schemeSet(name: string, flavour: string): void {
        const cmd = ["caelestia", "scheme", "set", "--notify", "-n", name];
        if (flavour && flavour.length)
            cmd.push("-f", flavour);
        Quickshell.execDetached(cmd);
    }

    // ---------------------------------------------------------------- values

    function parse(cur: var, raw: string): var {
        const t = String(raw).trim();
        if (typeof cur === "boolean") {
            const s = t.toLowerCase();
            if (s === "true" || s === "on" || s === "yes" || s === "1")
                return { v: true };
            if (s === "false" || s === "off" || s === "no" || s === "0")
                return { v: false };
            return { err: `wants true or false, not "${t}"` };
        }
        if (typeof cur === "number") {
            const n = Number(t);
            if (!isFinite(n))
                return { err: `wants a number, not "${t}"` };
            return { v: n };
        }
        // a QML list<string> is array-like but not always Array.isArray: writing a string back into one turns it
        // into a list of single characters, so both shapes are treated as a list here
        if (root.isList(cur)) {
            if (t === "" || t === "[]")
                return { v: [] };
            let s = t;
            if (s.startsWith("[") && s.endsWith("]"))
                s = s.slice(1, -1);
            const out = s.split(",").map(x => root.unquote(x.trim())).filter(x => x.length > 0);
            return { v: out };
        }
        return { v: root.unquote(t) };
    }

    function isList(v: var): bool {
        return Array.isArray(v) || (v !== null && typeof v === "object" && typeof v.length === "number");
    }

    function unquote(s: string): string {
        if (s.length >= 2 && ((s.startsWith("\"") && s.endsWith("\"")) || (s.startsWith("'") && s.endsWith("'"))))
            return s.slice(1, -1);
        return s;
    }

    // the plain-English line for a key, from the same vocabulary the docs use
    function about(key: string): string {
        const e = Keys.find(key);
        return e && e.about ? e.about : "";
    }

    // what a key is set to right now, read from the same place the shell reads it
    function value(key: string): var {        const parts = key.split(".");
        const head = parts[0];
        const rest = parts.slice(1).join(".");
        if (head === "colours")
            return parts[1] === "scheme" ? Colours.scheme : "";
        if (head === "wall")
            return root.wallValue(rest);
        if (head === "bar" || head === "dock" || head === "dash")
            return AB.AetherBarConfig[rest];
        if (head === "windows")
            return WinSettings.keyValue(rest);
        if (head === "dss")
            return BarFiles.read("riceBar", rest);
        if (head === "caelestia") {
            let node = GlobalConfig[parts[1]];
            for (let i = 2; i < parts.length && node; i++)
                node = node[parts[i]];
            return node && typeof node !== "object" ? node : undefined;
        }
        return undefined;
    }

    // the way a value is written back into the file
    function show(v: var): string {
        if (v === undefined || v === null)
            return "";
        if (root.isList(v)) {
            const out = [];
            for (let i = 0; i < v.length; i++)
                out.push(String(v[i]));
            return out.join(", ");
        }
        if (typeof v === "boolean")
            return v ? "true" : "false";
        const s = String(v);
        return s === "" ? "" : s;
    }

    // ---------------------------------------------------------------- wallpaper

    // wall.folder / wall.desktop / wall.launcher / wall.lock: a path, not a config value, so it has its own words
    function setWall(what: string, raw: string): string {
        const v = root.unquote(String(raw).trim());
        if (what === "folder") {
            if (v === "")
                return "wants a folder, e.g. wall.folder = C:\\Users\\me\\Pictures\\Wallpapers";
            GlobalConfig.paths.wallpaperDir = v;
            return "";
        }
        if (what === "desktop") {
            AB.AetherBarConfig.setAllWalls(v);
            if (v !== "")
                Wallpapers.setWallpaper(v);
            return "";
        }
        if (what === "launcher") {
            AB.AetherBarConfig.launcherWall = v;
            return "";
        }
        if (what === "lock") {
            AB.AetherBarConfig.lockWall = v;
            return "";
        }
        return "wall has four keys: folder, desktop, launcher, lock";
    }

    function wallValue(what: string): var {
        if (what === "folder")
            return Paths.wallsdir;
        if (what === "desktop")
            return Wallpapers.actualCurrent || AB.AetherBarConfig.baseWall || "";
        if (what === "launcher")
            return AB.AetherBarConfig.launcherWall;
        if (what === "lock")
            return AB.AetherBarConfig.lockWall;
        return undefined;
    }

    // ---------------------------------------------------------------- the visual editor

    // one option, applied now, and written into the file so the file stays the truth (no Save needed)
    function setNow(key: string, value: var): void {
        const v = root.show(value);
        const err = root.set(key, v);
        if (err) {
            root.status = `Could not set ${key}: ${err}`;
            return;
        }
        root.putLine(key, v);
        root.status = `${key} = ${v === "" ? "(empty)" : v}`;
    }

    // replace the key's line in the file, or add it under a comment saying what it does
    function putLine(key: string, val: string): void {
        const lines = String(root.lastText).split(/\r?\n/);
        let found = false;
        for (let i = 0; i < lines.length; i++) {
            const t = lines[i].trim();
            if (t === "" || t.startsWith("#") || t.indexOf("=") < 0)
                continue;
            if (t.slice(0, t.indexOf("=")).trim() === key) {
                lines[i] = key + " = " + val;
                found = true;
            }
        }
        if (!found) {
            while (lines.length && lines[lines.length - 1].trim() === "")
                lines.pop();
            const about = root.about(key);
            if (about)
                lines.push("# " + about);
            lines.push(key + " = " + val);
            lines.push("");
        }
        const text = lines.join("\n");
        root.lastText = text;
        file.setText(text);       // set() already applied it: the change watcher sees lastText and leaves it alone
    }

    // how the page draws a key (dropdown, switch, slider, colour, chips) and a number's range
    function kindOf(key: string): string {
        return Keys.kindOf(key, root.value(key));
    }
    function range(key: string): var {
        const r = Keys.range(key, root.value(key));
        return [r[0], r[1], r[2], r[3]];
    }
    // the answers a key allows (empty = it takes anything)
    function options(key: string): var {
        const e = Keys.find(key);
        const out = [];
        const list = e ? (e.values || e.picks) : null;   // picks: clickable suggestions, the key still takes others
        if (list)
            for (const v of list)
                out.push(String(v));
        return out;
    }
    function widgets(): var {
        const out = [];
        for (const w of Keys.widgets)
            out.push({ id: w.id, name: w.name, icon: w.icon });
        return out;
    }
    function widgetName(id: string): string {
        return Keys.widgetName(id);
    }
    function widgetIcon(id: string): string {
        return Keys.widgetIcon(id);
    }

    // ---------------------------------------------------------------- writing

    function write(text: string): void {
        root.lastText = text;
        file.setText(text);
        root.apply(text);          // our own write is applied here, not by the change watcher
    }

    // "Capture my desktop": every key the page knows, with the value it has right now. Edit from there.
    function capture(): void {
        const out = ["# My Aether rice, captured from this desktop " + Qt.formatDateTime(new Date(), "yyyy-MM-dd HH:mm"),
                     "# Delete what you do not care about. Save = live. Copy this file to share the rice."];
        for (const g of Keys.groups) {
            out.push("");
            out.push("# " + g.name + (g.sub ? " - " + g.sub : ""));
            for (const k of g.keys) {
                const v = root.value(k.k);
                if (v === undefined)
                    continue;
                out.push(k.k + " = " + root.show(v));
            }
        }
        out.push("");
        root.write(out.join("\n"));
        root.status = `Wrote this desktop into ${root.path.replace(/\//g, "\\")} - ${root.applied} line(s) live.`;
    }

    function useTemplate(id: string): void {
        for (const t of Keys.templates) {
            if (t.id !== id)
                continue;
            root.write(t.body + "\n");
            root.status = `Put the "${t.name}" rice in the file. Change any line from here.`;
            return;
        }
    }

    function readNow(): void {
        file.reload();
    }
}
