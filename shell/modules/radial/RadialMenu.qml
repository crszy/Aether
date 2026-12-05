// Aether radial menu (AGPL-3.0-or-later, part of the Aether shell). A pie menu that opens around the mouse, in the
// spirit of Kando (https://github.com/kando-menu/kando, MIT, Simon Schneegans and contributors) and able to read
// Kando's own menus.json. Off until it is turned on in Aether settings > Menu > Radial menu.
//   Ctrl+Alt+Space (rebindable: keybinds "caelestia:radial")  open / close
//   aether radial open [menu] | close | toggle               the same over IPC (`qs ipc call radial ...`)
// Menus come from ~/.config/caelestia/radial.json (written with Aether's starter menu the first time), or from
// %APPDATA%/kando/menus.json when the source is "kando". The opening effect is WinSettings.radialEffect:
// "shatter" (the screen breaks into depth around a rift), "calm" (dim + zoom) or "off".
pragma ComponentBehavior: Bound
import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Windows as QW
import qs.components.misc
import qs.services
import qs.utils
import "RadialData.js" as RD
import "RadialThemes.js" as RT

Scope {
    id: rm

    readonly property bool enabled: WinSettings.radialMenu
    readonly property string aetherFile: `${Paths.config}/radial.json`
    readonly property string kandoFile: (Quickshell.env("APPDATA") || "").replace(/\\/g, "/") + "/kando/menus.json"
    readonly property bool useKando: WinSettings.radialSource === "kando"

    property var aetherMenus: []
    property var kandoMenus: []
    // Kando's file when chosen and readable, else Aether's own, else the built-in starter
    readonly property var menus: {
        if (useKando && kandoMenus.length)
            return kandoMenus;
        if (aetherMenus.length)
            return aetherMenus;
        return RD.parseMenus(JSON.stringify(RD.defaultMenus()));
    }

    // ---- the look: WinSettings.radialTheme, or with "kando" what Kando's config.json picks ----
    readonly property string kandoDir: (Quickshell.env("APPDATA") || "").replace(/\\/g, "/") + "/kando"
    readonly property bool followKando: WinSettings.radialTheme === "kando"
    property var kandoSettings: ({})
    readonly property bool kandoDark: !!kandoSettings.enableDarkModeForMenuThemes
    // the theme Kando is set to (its dark one when Kando switches to dark themes: Aether is always dark)
    readonly property string kandoTheme: String((kandoDark ? kandoSettings.darkMenuTheme : kandoSettings.menuTheme) || "default")
    readonly property string themeId: followKando ? kandoTheme : (WinSettings.radialTheme || "aether")
    property var customTheme: null   // the theme.json5 of a Kando theme Aether does not have, when Kando picks one
    readonly property var theme: {
        const known = RT.THEMES[themeId] !== undefined;
        let over = null;
        if (followKando) {
            const all = (kandoDark ? kandoSettings.darkMenuThemeColors : kandoSettings.menuThemeColors) || {};
            over = all[themeId] || null;
        }
        return RT.resolve(themeId, followKando ? "" : (WinSettings.radialThemePreset || ""), over, known ? null : customTheme);
    }
    // Kando's behaviour settings, used when following Kando
    function kset(key: string, def: var): var {
        const v = followKando ? kandoSettings[key] : undefined;
        return v === undefined || v === null ? def : v;
    }
    readonly property real zoom: Math.max(0.5, Math.min(2.5, Number(kset("zoomFactor", 1)) || 1))
    readonly property real deadZone: Number(kset("centerDeadZone", theme.style === "orb" ? 44 : 50))
    readonly property int fadeIn: Number(kset("fadeInDuration", 150))
    readonly property int fadeOut: Number(kset("fadeOutDuration", 130))
    readonly property bool animations: kset("enableMenuAnimations", true) !== false
    readonly property bool pointerFx: kset("enablePointerReactiveEffects", true) !== false

    FileView {
        path: rm.followKando && rm.kandoDir !== "/kando" ? rm.kandoDir + "/config.json" : ""
        watchChanges: true
        printErrors: false
        onFileChanged: reload()
        onLoaded: {
            try { rm.kandoSettings = JSON.parse(text()) || {}; } catch (e) { rm.kandoSettings = {}; }
        }
        onLoadFailed: rm.kandoSettings = ({})
    }
    FileView {
        path: rm.followKando && RT.THEMES[rm.themeId] === undefined ? `${rm.kandoDir}/menu-themes/${rm.themeId}/theme.json5` : ""
        watchChanges: true
        printErrors: false
        onFileChanged: reload()
        onLoaded: rm.customTheme = RT.parseJson5(text())
        onLoadFailed: rm.customTheme = null
    }

    // what is open: the window stays loaded while it plays its closing animation
    property bool shown: false
    property var menu: null
    property var screen: null
    property real cx: 0
    property real cy: 0
    property string startPanel: ""   // open straight into one of the menu's own panels (tasks, walls, media, power)

    function openPanel(panel: string): void {
        if (loader.active)
            return;
        rm.startPanel = panel;
        open("__try");
    }

    function open(name: string): void {
        if ((!enabled && name !== "__try") || loader.active)
            return;   // off, or the last one is still closing
        if (name !== "__try")
            rm.startPanel = "";
        const m = RD.findMenu(menus, name === "__try" ? "" : name) || RD.findMenu(menus, "");
        if (!m)
            return;
        const c = QW.Input.cursorPosition();
        let scr = null;
        if (c && c.screen)
            scr = Quickshell.screens.find(s => s.name === c.screen) || null;
        rm.screen = scr || Quickshell.screens[0];
        rm.cx = c && c.x !== undefined ? c.x : rm.screen.width / 2;
        rm.cy = c && c.y !== undefined ? c.y : rm.screen.height / 2;
        rm.menu = m;
        rm.shown = true;
        rm.shotUrl = "";
        // the shatter and calm effects need a still of the screen: take it before the window covers it, then load
        if (WinSettings.radialEffect !== "off" && shotFile) {
            rm.shotRequest = QW.Screenshot.captureScreenAsync(rm.screen.name, shotFile);
            if (rm.shotRequest >= 0) {
                shotWait.restart();
                return;
            }
        }
        loader.active = true;
    }
    // the still for the opening effect, in TEMP (rewritten each time; kept out of the engine's memory once loaded)
    readonly property string shotFile: {
        const t = (Quickshell.env("TEMP") || "").replace(/\\/g, "/");
        return t ? t + "/aether-radial-still.png" : "";
    }
    property string shotUrl: ""
    property int shotRequest: -1
    property int shotCount: 0
    function shotDone(ok: bool): void {
        shotWait.stop();
        rm.shotRequest = -1;
        if (ok) {
            rm.shotCount++;
            rm.shotUrl = "file:///" + shotFile + "?" + rm.shotCount;   // a new URL, so the Image reads it again
        }
        if (rm.shown && !loader.active)
            loader.active = true;
    }
    Connections {
        target: QW.Screenshot
        function onCaptureFinished(requestId: int, ok: bool): void {
            if (requestId === rm.shotRequest)
                rm.shotDone(ok);
        }
    }
    // a capture that hangs must not hold the menu back
    Timer {
        id: shotWait
        interval: 700
        onTriggered: {
            if (rm.shotRequest >= 0)
                QW.Screenshot.cancelCapture(rm.shotRequest);
            rm.shotDone(false);
        }
    }
    function close(): void {
        rm.shown = false;   // the window animates out, then unloads itself
    }
    function toggle(): void {
        if (rm.shown)
            close();
        else
            open("");
    }

    // ---- running what was picked: after the window is gone, so keys and text reach the app you were in ----
    property var queue: []
    function run(actions: var): void {
        queue = (actions || []).slice();
        stepTimer.interval = 150;
        stepTimer.start();
    }
    // a value from an action, Kando-style: on the action itself or under its "data"
    function field(a: var, key: string): var {
        if (a[key] !== undefined) return a[key];
        return a.data && a.data[key] !== undefined ? a.data[key] : undefined;
    }
    function expandEnv(text: string): string {
        return String(text).replace(/%([^%]+)%/g, (m, n) => Quickshell.env(n) || m);
    }
    function words(text: string): var {
        const out = [];
        const re = /"([^"]*)"|(\S+)/g;
        let m;
        while ((m = re.exec(text)) !== null) out.push(m[1] !== undefined ? m[1] : m[2]);
        return out;
    }
    // a plain program + arguments starts by itself (no console window); anything that needs cmd (start, pipes,
    // &&, redirects, a built-in) goes through cmd /c
    function launch(command: string): void {
        const c = expandEnv(command).trim();
        if (!c) return;
        const w = words(c);
        const builtins = ["start", "echo", "set", "cd", "dir", "copy", "move", "del", "type", "call", "if", "for", "mkdir", "rmdir"];
        if (/[|&<>^]/.test(c) || builtins.indexOf(w[0].toLowerCase()) >= 0)
            Quickshell.execDetached(["cmd.exe", "/c", c]);
        else
            Quickshell.execDetached(w);
    }
    // "ControlLeft+KeyC" -> evdev codes, unknown keys dropped
    function hotkeyCodes(text: string): var {
        return String(text || "").split("+").map(k => RD.keyCode(k)).filter(k => k > 0);
    }
    function step(): void {
        while (queue.length) {
            const a = queue.shift();
            const t = String(a.type || "");
            if (t === "delay") {
                const ms = Number(field(a, "delay") ?? field(a, "ms") ?? 0);
                if (ms > 0) {
                    stepTimer.interval = Math.min(10000, ms);
                    stepTimer.start();
                    return;
                }
                continue;
            }
            if (t === "_key") {
                QW.Input.sendKey(a.code, a.down);
                continue;
            }
            if (t === "simulate-hotkey") {
                const codes = hotkeyCodes(field(a, "hotkey"));
                const keys = codes.map(k => ({ type: "_key", code: k, down: true }))
                    .concat(codes.slice().reverse().map(k => ({ type: "_key", code: k, down: false })));
                queue = keys.concat(queue);
                continue;
            }
            if (t === "execute-macro") {
                // Kando's macro: [{ type: keyDown | keyUp, key, delay }]
                const ev = [];
                for (const m of (field(a, "macro") || [])) {
                    const code = RD.keyCode(m.key);
                    if (code > 0 && (m.type === "keyDown" || m.type === "keyUp"))
                        ev.push({ type: "_key", code: code, down: m.type === "keyDown" });
                    if (Number(m.delay) > 0)
                        ev.push({ type: "delay", delay: Number(m.delay) });
                }
                queue = ev.concat(queue);
                continue;
            }
            runOne(t, a);
        }
    }
    function runOne(t: string, a: var): void {
        switch (t) {
        case "execute-command": launch(field(a, "command") || ""); break;
        case "open-uri": Qt.openUrlExternally(String(field(a, "uri") || "")); break;
        case "open-file": {
            const p = expandEnv(field(a, "path") || "").replace(/\\/g, "/");
            if (p) Qt.openUrlExternally(p.indexOf("file:") === 0 ? p : "file:///" + p.replace(/^\/+/, ""));
            break;
        }
        // one of the menu's own panels (picked in the menu it opens in place; from a macro, the menu opens into it)
        case "aether-panel": Qt.callLater(() => rm.openPanel(String(field(a, "panel") || ""))); break;
        case "set-clipboard": Quickshell.clipboardText = String(field(a, "text") ?? ""); break;
        case "type-text": QW.Input.sendText(String(field(a, "text") ?? "")); break;
        case "open-menu": {
            const n = String(field(a, "menu") || "");
            Qt.callLater(() => rm.open(n));
            break;
        }
        case "open-settings": WinSettings.ipc("aether", "open", ["menu"]); break;
        case "aether-ipc": {
            const args = field(a, "args");
            WinSettings.ipc(String(field(a, "target") || ""), String(field(a, "function") || ""), (Array.isArray(args) ? args : []).map(String));
            break;
        }
        case "media": {
            const p = Players.active;
            switch (String(field(a, "command") || "")) {
            case "play-pause": if (p && p.canTogglePlaying) p.togglePlaying(); break;
            case "next": if (p && p.canGoNext) p.next(); break;
            case "previous": if (p && p.canGoPrevious) p.previous(); break;
            case "volume-up": Audio.incrementVolume(0.05); break;
            case "volume-down": Audio.decrementVolume(0.05); break;
            case "mute": if (Audio.sink && Audio.sink.audio) Audio.sink.audio.muted = !Audio.sink.audio.muted; break;
            }
            break;
        }
        default: console.log("radial: action not known here:", t);   // close-menu, focus-window, ...
        }
    }
    Timer {
        id: stepTimer
        onTriggered: rm.step()
    }

    // qmllint disable unresolved-type
    CustomShortcut {
        // qmllint enable unresolved-type
        name: "radial"
        description: "Open the radial menu"
        onPressed: if (rm.enabled || rm.shown) rm.toggle()
    }

    IpcHandler {
        target: "radial"
        function open(menu: string): void { rm.open(menu); }
        // opens even while the setting is off: the "Try it" button in settings
        function test(): void { rm.startPanel = ""; rm.open("__try"); }
        // the menu's own panels on their own, for a key: radial panel tasks | walls | media | power
        function panel(name: string): void { rm.openPanel(name); }
        function close(): void { rm.close(); }
        function toggle(): void { rm.toggle(); }
        function list(): string { return rm.menus.map(m => m.id).join("\n"); }
    }

    FileView {
        id: aetherView
        path: rm.aetherFile
        watchChanges: true
        printErrors: false
        onFileChanged: reload()
        onLoaded: rm.aetherMenus = RD.parseMenus(text())
        // no file yet: write the starter menu so there is something to edit
        onLoadFailed: setText(JSON.stringify(RD.defaultMenus(), null, 2))
    }

    FileView {
        path: rm.useKando ? rm.kandoFile : ""
        watchChanges: true
        printErrors: false
        onFileChanged: reload()
        onLoaded: rm.kandoMenus = RD.parseMenus(text())
        onLoadFailed: rm.kandoMenus = []
    }

    LazyLoader {
        id: loader
        active: false

        RadialWindow {
            host: rm
            onFinished: Qt.callLater(() => {   // not from inside its own handler
                loader.active = false;
                if (rm.shotFile)
                    QW.Screenshot.discardCapture(rm.shotFile);   // and delete the still: it shows whatever was on screen
            })
        }
    }
}
