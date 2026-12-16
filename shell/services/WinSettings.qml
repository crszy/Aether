pragma Singleton

// Windows-only options of Caelestia for Windows, saved next to Caelestia's own shell.json as windows.json.
// Edit them in Settings -> Windows, or in the file itself (it reloads on save).
import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Services.UPower
import Quickshell.Windows as Win
import Caelestia.Config
import Caelestia.State as CaeState
import qs.utils
import "../distros/catalog.js" as DistroCatalog

Singleton {
    id: root

    readonly property string path: `${Paths.config}/windows.json`
    readonly property string packageDir: (Quickshell.env("CAELESTIA_PACKAGE_DIR") || "").replace(/\\/g, "/")
    // Ryoku's shell: your own copy ~/.config/quickshell/ryoku (Aether.exe makes and updates it), else the package's
    readonly property string ryokuUserShell: `${String(Quickshell.env("USERPROFILE") || "").replace(/\\/g, "/")}/.config/quickshell/ryoku/shell.qml`
    readonly property string ryokuShell: Win.FsUtils.classify(ryokuUserShell) === "file" ? ryokuUserShell : packageDir ? `${packageDir}/ryoku/shell/shell.qml` : ""

    property alias titlebarMode: adapter.titlebarMode        // aether-titlebar: "off" | "list" (~/.config/caelestia/titlebar.json) | "all"
    property alias titlebarStyle: adapter.titlebarStyle      // "shell" (scheme colours) | "adwaita"
    property alias hideTaskbar: adapter.hideTaskbar          // hide Windows' taskbar; it peeks out on hover
    property alias taskbarPeek: adapter.taskbarPeek          // with hideTaskbar: false = it never peeks out (Aether replaces it)
    property alias lockStyle: adapter.lockStyle              // "caelestia" (this shell's lock screen) or "windows"
    property alias lockWindowsToo: adapter.lockWindowsToo    // locking also locks Windows (Ctrl+Alt+Del cannot get past)
    property alias lockReplaceWinL: adapter.lockReplaceWinL  // Win+L opens this lock, Windows' lock never shows (modules/lock/Lock.qml)
    property alias lockOnStart: adapter.lockOnStart         // lock once when the shell starts (modules/lock/Lock.qml)
    property alias lockBlur: adapter.lockBlur                // 0..1 blur of the desktop/wallpaper behind the lock
    property alias lockLiveOthers: adapter.lockLiveOthers    // lock box on one monitor; the others stay locked but show the live desktop
    property alias lockLiveDim: adapter.lockLiveDim          // 0..1 darkening over those live monitors
    property alias lockScreen: adapter.lockScreen            // monitor for the lock box ("" = the focused one)
    // Mix & match inside the lock: "auto" = any shell's lock shows the wallpaper of the shell picked under
    // Wallpaper (e.g. a DMS lock over Caelestia's wallpaper); "caelestia" = always Caelestia's wallpaper;
    // "own" = each lock keeps its own wallpaper
    property alias lockWallpaper: adapter.lockWallpaper
    // Mix & match pieces on Caelestia's lock: whose clock it shows - "caelestia" | "dms" | "end4" | "noctalia"
    property alias lockClock: adapter.lockClock
    // the clock on AetherLock (modules/lock/faces): its style, where it sits, size 0.5..1.6, seconds, the date
    property alias lockFace: adapter.lockFace                // plain flip vintage vertical mac tall pixel cyber terminal
    property alias lockFacePlace: adapter.lockFacePlace      // top | center | left | right
    property alias lockFaceSize: adapter.lockFaceSize
    property alias lockFaceSeconds: adapter.lockFaceSeconds
    property alias lockFaceDate: adapter.lockFaceDate
    property alias lockMedia: adapter.lockMedia              // whose media card: "caelestia" | "dms" | "end4" | "noctalia"
    // Mix & match bar pieces in the end-4, Noctalia and Zenith bars (at the start of their right side): ids like
    // "dms:CpuMonitor", "noctalia:Tray", "zenith:Resources" (Caelestia's own bar takes them in bar.json entries)
    property alias barPieces: adapter.barPieces
    // Settings window
    property alias nexusTopmost: adapter.nexusTopmost        // always above other windows (tilers leave it alone)
    property alias nexusOpacity: adapter.nexusOpacity        // 0.2..1 how solid its background is
    // Caelestia bar + screen frame colour: "" = the colour scheme's, else "#rrggbb" (keeps the scheme's transparency)
    property alias barColour: adapter.barColour
    property alias nexusBackdrop: adapter.nexusBackdrop      // "blur" | "acrylic" | "mica" | "tabbed" | "none"
    property alias configIntroShown: adapter.configIntroShown   // the first-start list of config files was closed
    property bool loaded: false                                  // windows.json was read (or written the first time)
    // Mix & match: which shell draws each part - "caelestia", "noctalia", "zenith", "dms", "end4", "serp", "dss" (built in), or "off"
    property alias mixBar: adapter.mixBar
    property alias mixNotifs: adapter.mixNotifs
    property alias mixOsd: adapter.mixOsd
    property alias mixLock: adapter.mixLock
    property alias mixWallpaper: adapter.mixWallpaper
    // Caelestia's screen frame goes with its own bar, the Aether bar (made to sit inside it) or no bar - not with
    // another shell's bar
    readonly property bool screenFrame: ["caelestia", "aether", "off"].includes(mixBar)
    // Wallpaper Engine draws into the same desktop layer as Aether's wallpaper (WorkerW). While it runs, Aether's
    // wallpaper steps aside so Wallpaper Engine shows ("wallpaperEngine": "auto"); "ignore" keeps Aether's on top.
    property alias wallpaperEngine: adapter.wallpaperEngine
    property bool wallpaperEngineRunning: false
    readonly property string wallpaperLayer: weShown && adapter.wallpaperEngine !== "ignore" ? "off" : distroMode ? "distro" : adapter.mixWallpaper
    // a whole Linux distro (distros/catalog.js): "distro": "debian" - no Caelestia frame, bar, launcher, notifications,
    // OSD or wallpaper, and no other ported shell; the distro draws everything. "" = Mix & match as usual.
    property alias distro: adapter.distro
    property alias distroAccent: adapter.distroAccent        // the distro's accent colour ("" = its own)
    property alias distroWallpaper: adapter.distroWallpaper  // a picture instead of the distro's wallpaper ("" = its own)
    // which wallpaper picker Super+W opens: "aether" = Aether's own picker | "caelestia" = the shell's own one
    // (Caelestia's launcher wallpaper list; in a whole-distro desktop, that desktop's wallpaper settings)
    property alias pickerStyle: adapter.pickerStyle
    property alias pickerEdge: adapter.pickerEdge                 // bottom | left | right | top
    property alias pickerDepth: adapter.pickerDepth               // flat | subtle | deep
    property alias pickerSize: adapter.pickerSize                 // small | medium | large
    property alias pickerShape: adapter.pickerShape               // square | soft | round
    property alias pickerSkin: adapter.pickerSkin                 // surface | outline | glass
    property alias pickerScrim: adapter.pickerScrim               // none | light | dark
    property alias distroClock: adapter.distroClock          // "24h" | "12h"
    property alias distroSearchSettings: adapter.distroSearchSettings  // Settings panels in overview search
    property alias distroReduceMotion: adapter.distroReduceMotion      // Accessibility > Reduce Animation
    property alias distroHotCorner: adapter.distroHotCorner            // Multitasking > Hot Corner (top-left opens Activities)
    property alias distroBatteryPercent: adapter.distroBatteryPercent  // Power > Show Battery Percentage
    property alias distroBreaks: adapter.distroBreaks                  // Digital Wellbeing > Break Reminders
    property alias distroBreakEvery: adapter.distroBreakEvery          // minutes of screen use between breaks
    property alias distroScreenLimit: adapter.distroScreenLimit        // Digital Wellbeing > daily limit in minutes (0 = off)
    property alias distroLockNotifs: adapter.distroLockNotifs          // Notifications > Lock Screen Notifications
    property alias distroNightLight: adapter.distroNightLight          // Displays > Night Light
    property alias distroNightTemp: adapter.distroNightTemp            // its colour temperature (K)
    // Key sounds (Ryoku's, every look): a switch sound on every key press, played by ryoku/bin/ryoku-keysounds.exe
    property alias keySounds: adapter.keySounds
    property alias keySoundProfile: adapter.keySoundProfile    // a folder under ryoku/share/keysounds or %LOCALAPPDATA%/Aether/ryoku/keysounds
    property alias keySoundVolume: adapter.keySoundVolume      // 0..1
    property alias keySoundRelease: adapter.keySoundRelease    // also a sound when the key comes up
    property alias paletteBridge: adapter.paletteBridge        // Ryoku palette bridge: Zen, Spotify, Vesktop follow the colours (daemons/RyokuPalette.qml)
    // "off" | "liquid": Apple-style Liquid Glass (lens edges, rim light, light blur) on Aether's own panels,
    // drawn by Aether from the wallpaper behind them (components/LiquidGlass.qml). Other apps can't get it.
    property alias glass: adapter.glass
    // radial menu (modules/radial, Ctrl+Alt+Space): a pie menu at the cursor that reads Kando menus.
    //   radialMenu    on/off (off by default)
    //   radialEffect  "shatter" (the screen breaks into shards around a rift) | "calm" (fade + zoom) | "off"
    //   radialSource  "aether" (~/.config/caelestia/radial.json) | "kando" (%APPDATA%/kando/menus.json)
    property alias radialMenu: adapter.radialMenu
    property alias radialEffect: adapter.radialEffect
    property alias radialSource: adapter.radialSource
    //   radialTheme   "aether" (glass orbs) | a Kando theme: "default" "clean-circle" "neon-lights" "purity" "rainbow-labels"
    //                 | "kando" (whatever %APPDATA%/kando/config.json picks, its colours and settings too)
    //   radialThemePreset  a preset of the theme ("" its own colours)
    property alias radialTheme: adapter.radialTheme
    property alias radialThemePreset: adapter.radialThemePreset
    readonly property bool distroMode: !!DistroCatalog.get(adapter.distro)
    signal distroCommand(string cmd)   // launcher key -> "overview", session key -> "power"
    Timer {
        // one process-list snapshot every 4 s (about a millisecond); stops while the setting is "ignore"
        interval: 4000
        repeat: true
        triggeredOnStart: true
        running: adapter.wallpaperEngine !== "ignore" && typeof Win.FsUtils.processRunning === "function"
        // AetherWM gives Wallpaper Engine a desktop window to draw on when Explorer is not running (progman.rs)
        onTriggered: {
            root.wallpaperEngineRunning = Win.FsUtils.processRunning(["wallpaper32.exe", "wallpaper64.exe"]);
            if (root.wallpaperEngineRunning && !root.weDirFound)
                root.findWeDir();
            if (root.wallpaperEngineRunning)
                root.weCheckPick();
        }
    }
    // Wallpaper Engine shows only when your last pick was made in it: its selected wallpaper changed after Aether's
    // wallpaper/path.txt. Pick a normal wallpaper in Aether and WE is stopped, so it holds no memory or GPU.
    property bool weWanted: false
    // WE can live in any Steam library (D:/SteamLibrary...): read its folder from the running process
    property string weDir: "C:/Program Files (x86)/Steam/steamapps/common/wallpaper_engine"
    property bool weDirFound: false
    function findWeDir() {
        if (typeof Win.FsUtils.processes !== "function")
            return;
        for (const p of Win.FsUtils.processes()) {
            const n = String(p.name || "").toLowerCase();
            if ((n === "wallpaper64.exe" || n === "wallpaper32.exe") && p.path) {
                const f = String(p.path).split(String.fromCharCode(92)).join("/");
                root.weDir = f.substring(0, f.lastIndexOf("/"));
                root.weDirFound = true;
                return;
            }
        }
    }
    readonly property bool weShown: wallpaperEngineRunning && weWanted
    // a still of the live wallpaper (its workshop preview), so Liquid Glass reflects WE instead of the static picture
    readonly property string wePreview: wePreviewFor(adapter.weLastFile)
    function wePreviewFor(sel) {
        const m = /(?:^|\|)Monitor0=([^|]+)/.exec(sel || "") || /=([^|]+)/.exec(sel || "");
        if (!m || typeof Win.FsUtils.statPath !== "function")
            return "";
        const f = m[1].split(String.fromCharCode(92)).join("/");
        const dir = f.substring(0, f.lastIndexOf("/"));
        for (const n of ["preview.jpg", "preview.png", "preview.gif", "preview.jpeg"]) {
            const s = Win.FsUtils.statPath(dir + "/" + n);
            if (s && s.mtimeMs)
                return dir + "/" + n;
        }
        return /\.(jpg|jpeg|png|bmp|webp)$/i.test(f) ? f : "";
    }
    FileView {
        path: root.weDir + "/config.json"
        watchChanges: true
        printErrors: false
        onFileChanged: reload()
        onLoaded: root.weSelection(text())
    }
    function weSelection(json) {
        let cur = "";
        try {
            const cfg = JSON.parse(json);
            for (const user in cfg) {
                const sel = cfg[user] && cfg[user].general && cfg[user].general.wallpaperconfig
                    && cfg[user].general.wallpaperconfig.selectedwallpapers;
                if (!sel)
                    continue;
                cur = Object.keys(sel).sort().map(k => k + "=" + (sel[k].file || "")).join("|");
                break;
            }
        } catch (e) {
            return;
        }
        if (cur === adapter.weLastFile)
            return;
        if (cur === "") {   // WE was emptied (Aether's "stop" after you picked a normal wallpaper): not a WE pick
            adapter.weLastFile = "";
            weCheckPick();
            return;
        }
        // the first time we see WE (or after windows.json was reset), date its pick by WE's config file, not 0:
        // a 0 put Aether's wallpaper over the WE one you picked last (the "wallpaper glitch")
        const wc = Win.FsUtils.statPath(root.weDir + "/config.json");
        adapter.weLastPickAt = adapter.weLastFile === "" ? (wc && wc.mtimeMs ? wc.mtimeMs : 0) : Date.now();
        adapter.weLastFile = cur;
        weCheckPick();
        weRescan();
    }
    function weCheckPick() {
        // forward slashes throughout: the env var comes with backslashes on Windows
        const home = String(Quickshell.env("USERPROFILE") || "").replace(/\\/g, "/");
        const aw = Win.FsUtils.statPath(home + "/.local/state/caelestia/wallpaper/path.txt");
        weWanted = adapter.weLastPickAt > (aw && aw.mtimeMs ? aw.mtimeMs : 0);
    }
    // Without Explorer, Wallpaper Engine starts but never loads its wallpaper (black desktop): load it for it,
    // and pause it in game mode (Settings > Game mode > wallpaper) so it uses no GPU or CPU while you play.
    onWallpaperEngineRunningChanged: if (wallpaperEngineRunning) weOpenT.restart()
    onWeWantedChanged: if (wallpaperEngineRunning) weOpenT.restart()
    // AetherWM's stand-in desktop (for WE) is black when WE isn't drawing: hide it then, or it covers every wallpaper
    onWeShownChanged: {
        deskT.restart();
        weRects = [];
        weRectsKnown = false;
        weRescan();
    }
    Timer {
        id: deskT
        interval: 600
        running: true   // once at start too
        onTriggered: root.weControl(root.weShown ? "desktop-show" : "desktop-hide")
    }
    // Explorer quitting (or coming back) mid-session swaps the desktop window under Wallpaper Engine: AetherWM makes
    // or removes its stand-in within ~2 s (progman.rs), WE loses its drawing window and won't reload by itself. So
    // once the stand-in is there: hide/show it again, reload WE's wallpaper and look again at where it draws.
    property bool explorerRunning: false
    property bool explorerKnown: false
    Timer {
        interval: 4000
        repeat: true
        triggeredOnStart: true
        running: typeof Win.FsUtils.processRunning === "function"
        onTriggered: {
            const now = Win.FsUtils.processRunning(["explorer.exe"]);
            if (root.explorerKnown && now !== root.explorerRunning)
                explorerT.restart();
            root.explorerRunning = now;
            root.explorerKnown = true;
        }
    }
    Timer {
        id: explorerT
        interval: 3500
        onTriggered: {
            deskT.restart();
            if (root.wallpaperEngineRunning)
                weOpenT.restart();
            root.weRects = [];
            root.weRectsKnown = false;
            root.weRescan();
        }
    }
    onGamePauseWallpaperChanged: if (weShown) weControl(gamePauseWallpaper ? "pause" : "play")
    function weControl(action) {
        Quickshell.execDetached(["powershell.exe", "-NoProfile", "-WindowStyle", "Hidden", "-ExecutionPolicy", "Bypass",
            "-File", Quickshell.shellPath("assets/we-control.ps1"), action]);
    }
    Timer {
        id: weOpenT
        interval: 3000    // give it time to make its tray and event windows
        onTriggered: root.weControl(!root.weWanted ? "stop" : root.gamePauseWallpaper ? "pause" : "open")
    }
    // Which screens Wallpaper Engine really draws on ("x,y,w,h" of its desktop windows). WE often has a wallpaper on
    // one monitor only: the others went black because every shell's wallpaper turns off while WE shows.
    // components/WeGapWallpaper.qml keeps Aether's wallpaper on the screens WE leaves empty.
    property var weRects: []
    property bool weRectsKnown: false
    function weCovers(screen) {
        if (!screen)
            return false;
        for (const r of weRects) {
            const cx = r[0] + r[2] / 2, cy = r[1] + r[3] / 2;
            if (cx >= screen.x && cx < screen.x + screen.width && cy >= screen.y && cy < screen.y + screen.height)
                return true;
        }
        return false;
    }
    function weRescan() {   // after "open" loads the wallpapers, or you pick another one in WE
        if (!weShown)
            return;
        weRectsT.tries = 0;
        weRectsT.restart();
    }
    Timer {
        id: weRectsT
        property int tries: 0
        interval: tries === 0 ? 5000 : 15000   // first look, then twice more in case WE was slow
        onTriggered: if (root.weShown && !weRectsProc.running) weRectsProc.running = true
    }
    Process {
        id: weRectsProc
        command: ["powershell.exe", "-NoProfile", "-WindowStyle", "Hidden", "-ExecutionPolicy", "Bypass",
            "-File", Quickshell.shellPath("assets/we-control.ps1"), "rects"]
        stdout: StdioCollector {
            onStreamFinished: {
                const rects = [];
                for (const line of text.split(/\r?\n/)) {
                    const n = line.trim().split(",").map(Number);
                    if (n.length === 4 && n.every(v => !isNaN(v)))
                        rects.push(n);
                }
                if (!root.weShown)
                    return;
                if (JSON.stringify(rects) !== JSON.stringify(root.weRects))
                    root.weRects = rects;
                root.weRectsKnown = rects.length > 0;   // nothing found yet: leave every screen to WE for now
                if (++weRectsT.tries < 3)
                    weRectsT.restart();
            }
        }
    }
    // Wallpaper Engine's own wallpapers for Aether's picker (Super+W): [{file, preview, title, type}], read on demand
    property var weLibrary: []
    function weLoadLibrary() {
        if (!weLibProc.running)
            weLibProc.running = true;
    }
    function wePick(file) {   // show one of them: WE writes its config.json, weSelection() then makes it the pick
        Quickshell.execDetached(["powershell.exe", "-NoProfile", "-WindowStyle", "Hidden", "-ExecutionPolicy", "Bypass",
            "-File", Quickshell.shellPath("assets/we-control.ps1"), "pick", file]);
    }
    Process {
        id: weLibProc
        command: ["powershell.exe", "-NoProfile", "-WindowStyle", "Hidden", "-ExecutionPolicy", "Bypass",
            "-File", Quickshell.shellPath("assets/we-control.ps1"), "library"]
        stdout: StdioCollector {
            onStreamFinished: {
                const out = [];
                for (const line of text.split(/\r?\n/)) {
                    try {
                        const o = JSON.parse(line);
                        if (o && o.file)
                            out.push(o);
                    } catch (e) {}
                }
                out.sort((a, b) => String(a.title).localeCompare(String(b.title)));
                root.weLibrary = out;
            }
        }
    }
    property alias mixLauncher: adapter.mixLauncher
    property alias mixDock: adapter.mixDock                  // "noctalia" | "dms" | "end4" | "off"
    property alias mixDesktopWidgets: adapter.mixDesktopWidgets  // "noctalia" | "dms" | "dss" | "serp" | "ryoku",
                                                     // comma separated for several at once

    // Desktop widgets can come from more than one shell at a time: "noctalia,dms" shows both layers,
    // each with its own widgets and its own editor. Every gate below asks this, not the raw string.
    readonly property var widgetSets: String(mixDesktopWidgets || "").split(",").map(x => x.trim().toLowerCase()).filter(x => x.length > 0 && x !== "off")
    function widgetsOn(shell: string): bool { return widgetSets.includes(shell); }
    function toggleWidgetSet(shell: string): void {
        const set = widgetSets.slice();
        const at = set.indexOf(shell);
        if (at >= 0)
            set.splice(at, 1);
        else
            set.push(shell);
        mixDesktopWidgets = set.length > 0 ? set.join(",") : "off";
    }
    // title bars of other apps: "system" (as Windows draws them), "themed" (kept, but flat in your Caelestia
    // colours - a Linux-style header that follows the wallpaper) or "strip" (removed, like Hyprland; apps that
    // draw their own title bar - browsers, Discord, VS Code, Terminal - are left alone). Move windows with
    // Super+drag; edges still resize. titleBarKeep: exe names that keep theirs ("notepad.exe")
    property alias titleBars: adapter.titleBars
    property alias titleBarKeep: adapter.titleBarKeep
    // app icon before the title in the shell's title bars: "auto" (as the style does it: KDE yes, DMS / Discord no) | "on" | "off"
    property alias titleBarIcon: adapter.titleBarIcon
    // header takes the app's own colour (text / buttons go light or dark to match), so it is part of the window
    property alias titleBarBlend: adapter.titleBarBlend
    // height of the shell's title bars: "style" (each style's own: DMS 34, Discord 30, KDE 30) | "compact" (as tall as
    // Windows' was) | "tall" (the style's + 8)
    property alias titleBarSize: adapter.titleBarSize
    readonly property int captionHeight: {
        const own = titleBars === "dms" ? 34 : titleBars === "discord" ? 30 : titleBars === "kde" ? 30 : 0;
        return titleBarSize === "compact" ? 0 : titleBarSize === "tall" ? own + 8 : own;
    }
    // laptops: "auto" pauses video wallpapers / video backgrounds while running on battery, "off" never does
    property alias batterySaver: adapter.batterySaver
    // set by Aether's installer on a fresh install: the first start opens the "Make it yours" setup
    property alias setupPending: adapter.setupPending
    // "themed" title bars take the colours of the shell drawing your bar (DMS sets these while its bar is on);
    // transparent = Caelestia's scheme
    property color titleBarTint: "transparent"
    property color titleBarTextTint: "transparent"
    readonly property bool saving: batterySaver === "auto" && UPower.onBattery
    property alias settingsStyle: adapter.settingsStyle      // the Settings window: "aether" (all shells) | "rice" (Aether classic) | "caelestia" | "noctalia" | "dms"
    property alias riceBackground: adapter.riceBackground    // rice settings panel background (video/picture; "" = wallpaper)
    property alias riceDim: adapter.riceDim                  // 0..0.95 dimming over that background
    // Noctalia's bar/panels window is needed for its bar, launcher and control centre
    readonly property bool noctaliaPanels: mixBar === "noctalia" || mixLauncher === "noctalia"
    // Noctalia is loaded at all only when some part uses it
    readonly property bool noctaliaAny: !distroMode && (noctaliaPanels || mixNotifs === "noctalia" || mixOsd === "noctalia" || mixLock === "noctalia"
        || mixWallpaper === "noctalia" || mixDock === "noctalia" || widgetsOn("noctalia") || settingsStyle === "noctalia")

    // the other ported shells: loaded only while a part uses them
    // (the mix fields are comma lists - "noctalia,dms" - so each one is split before the membership test)
    function uses(shell: string): bool {
        if (distroMode)
            return false;
        return [mixBar, mixNotifs, mixOsd, mixLock, mixWallpaper, mixLauncher, mixDock, mixDesktopWidgets, settingsStyle]
            .some(v => String(v ?? "").split(",").some(s => s.trim() === shell));
    }
    readonly property bool zenithAny: uses("zenith")
    readonly property bool serpAny: uses("serp")
    readonly property bool dssAny: uses("dss")
    readonly property bool distroAny: distroMode || [mixBar, mixNotifs, mixOsd, mixLock, mixWallpaper, mixLauncher, mixDock, mixDesktopWidgets].some(v => DistroCatalog.ids.includes(v))
    readonly property bool dmsAny: uses("dms") || titleBars === "dms"
    // title-bar styles drawn by the shell over apps (modules/captions/styles/<Name>Caption.qml)
    readonly property list<string> captionStyles: ["dms", "discord", "kde"]
    readonly property bool captionSkin: titleBars === "dms" || titleBars === "discord" || titleBars === "kde"
    readonly property bool end4Any: uses("end4")

    // how a Caelestia key reaches the shell that draws a part: [ipc target, function]
    readonly property var partIpc: ({
        launcher: { noctalia: ["launcher", "toggle"], zenith: ["zenith:menu", "launcher"], dms: ["dms:spotlight", "toggle"], end4: ["end4:search", "toggle"], ryoku: ["shell", "openSurface", ["", "launcher"], "ryoku"], serp: ["serp:main", "handleCommand", ["toggle", "launcher", ""]], dss: ["dss:main", "toggle", ["launcher"]] },
        lock: { noctalia: ["lockScreen", "lock"], zenith: ["zenith:menu", "lock"], dms: ["dms:lock", "lock"], end4: ["end4:lock", "activate"] }
    })
    function callPart(part: string, shell: string): bool {
        if (part === "lock" && shell === "ryoku")   // Ryoku's qylock is its own Quickshell instance
            return RyokuHost.lock();
        if (String(shell).indexOf("config:") === 0)   // a part borrowed from another rice (services/GuestHost.qml)
            return GuestHost.call(part, String(shell).slice(7));
        const c = partIpc[part]?.[shell];
        if (!c)
            return false;
        ipc(c[0], c[1], c[2] ?? [], c[3] ?? "");
        return true;
    }

    // runs "qs ipc call <target> <fn> [args]" on this shell (how a Caelestia key reaches a Noctalia part)
    // instance "ryoku": Ryoku runs as its own Quickshell instance (services/RyokuHost.qml)
    // Popups (OSD, notifications, toasts, game mode...) go on the main monitor only, unless "Popups on all monitors"
    // is on. Windows' main monitor is the one at 0,0.
    function isMainScreen(screen: var): bool {
        if (!screen)
            return false;
        const main = Quickshell.screens.filter(s => s.x === 0 && s.y === 0);
        return screen === (main.length ? main[0] : Quickshell.screens[0]) || screen.name === (main.length ? main[0] : Quickshell.screens[0])?.name;
    }
    function alertsOn(screen: var): bool {
        return osdAllMonitors || isMainScreen(screen);
    }

    // The schema rows (modules/aethersettings/SchemaRows.qml) read and write through these: same keys, same
    // coercion as `qs ipc call windows set <key> <value>`, so a row, the file and IPC can never disagree.
    function keyValue(key: string): var {
        return adapter[key];
    }
    function setKey(key: string, value: var): void {
        if (adapter[key] === undefined || key === "pinHash" || key === "pinSalt")
            return;
        const cur = adapter[key];
        adapter[key] = typeof cur === "boolean" ? value === true || value === "true" || value === "1"
            : typeof cur === "number" ? Number(value) : typeof cur === "object" ? (typeof value === "string" ? value.split(",").map(s => s.trim()).filter(s => s.length) : value) : value;
    }

    function ipc(target: string, fn: string, args: var, instance: string): void {
        const qs = packageDir ? `${packageDir}/qs/qs.exe` : "qs";
        const config = instance === "ryoku" && ryokuShell ? ryokuShell : Quickshell.shellPath("shell.qml");
        Quickshell.execDetached([qs, "ipc", "-p", config, "call", target, fn, ...(args ?? [])]);
    }

    // notifications
    property alias notifScreens: adapter.notifScreens        // "active" (the focused monitor) | "all" | "primary"
    property alias waybar: adapter.waybar                    // show the Waybar (config in ~\.config\waybar)
    // loading screen
    property alias splashEnabled: adapter.splashEnabled
    property alias splashStyle: adapter.splashStyle          // "aether" (the Aether splash) | "dots" | "logo" | "minimal"
    property alias aetherColours: adapter.aetherColours      // Aether style colours: "aether" (the splash purple) | "scheme" (your colour scheme)
    // your skin: ~/.config/caelestia/user/skins/<name>/ (style.json recolours Aether, settings-back/front.qml draw on
    // Aether Settings). "" = none
    property alias aetherSkin: adapter.aetherSkin
    // pieces Aether shows on Ryoku's bar (modules/userpanel/RyokuPieceHost.qml) and where
    property alias ryokuPieces: adapter.ryokuPieces
    property alias ryokuPiecesEdge: adapter.ryokuPiecesEdge
    property alias ryokuPiecesOffset: adapter.ryokuPiecesOffset
    property alias ryokuPiecesInset: adapter.ryokuPiecesInset
    // the session menu: "" = the shells' own; "user:<Name>" = your panels/<Name>.qml (example: AetherSession)
    property alias sessionMenu: adapter.sessionMenu
    // your mods (user/mods/<Name>.qml) that are switched off
    property alias modsOff: adapter.modsOff
    // the wallpaper picker: "" = Aether's strip; "user:<Name>" = your panels/<Name>.qml (example: AetherCoverflow)
    property alias wallpaperPicker: adapter.wallpaperPicker
    // which Quickshell config Aether.exe runs: ~/.config/quickshell/<name>/shell.qml ("aether" = Aether's own,
    // copied there on first start and yours to edit; any other folder there = another Quickshell config). Restart to apply.
    property alias shellConfig: adapter.shellConfig
    property alias splashMs: adapter.splashMs
    property alias splashText: adapter.splashText
    property alias splashTextColour: adapter.splashTextColour
    property alias splashBackground: adapter.splashBackground
    property alias splashColours: adapter.splashColours      // dot colours; empty = the scheme's
    // Settings window background
    property alias nexusFx: adapter.nexusFx                  // "aurora" | "particles" | "waves" | "none"
    property alias nexusFxStrength: adapter.nexusFxStrength  // 0..1
    property alias nexusFxSpeed: adapter.nexusFxSpeed        // 0.25..3
    // wallpaper
    property alias randomTransition: adapter.randomTransition   // a different transition every time
    // Hyprland mode: run Windows from ~/.config/hypr/hyprland.conf (tiling, borders, binds) - see HyprConf.qml
    property alias hyprland: adapter.hyprland
    // run the shell as administrator (read by Aether.exe at start) so it can control admin windows
    property alias runAsAdmin: adapter.runAsAdmin
    // the name every shell shows for you ($USER for the Linux shells); empty = the Windows account. Read by
    // quickshell-windows at start (launch.cpp), so it applies after Aether restarts
    property alias displayName: adapter.displayName
    // Aether tiling: the folder of komorebi.exe / komorebic.exe (the komorebi fork). Set = Caelestia starts komorebi
    // and whkd with itself and its bar shows komorebi's workspaces. Empty = off.
    property alias komorebi: adapter.komorebi
    property alias whkd: adapter.whkd
    // Hyprland (Rust): Aether tiling runs `komorebi --hyprland` - the komorebi fork reads ~/.config/hypr/hyprland.conf and
    // handles its keybinds itself (whkd is not started). Replaces the older Hyprland mode (HyprConf.qml), which turns off.
    property alias hyprlandWm: adapter.hyprlandWm
    // with it: every SUPER bind in hyprland.conf also works with ALT (SUPER keeps working; Windows keeps SUPER+L for locking)
    property alias hyprlandAlt: adapter.hyprlandAlt
    property alias osdAllMonitors: adapter.osdAllMonitors
    // game mode turns itself on while a game / fullscreen app has focus
    property alias autoGameMode: adapter.autoGameMode
    // Aether: what game mode turns off - each one its own switch (Settings > Windows extras)
    property alias gmWmEffects: adapter.gmWmEffects
    property alias gmBorders: adapter.gmBorders
    property alias gmVisualizer: adapter.gmVisualizer
    property alias gmWallpaper: adapter.gmWallpaper
    // Aether's own shells go plain while game mode is on: no glass, no shadows, no dimming behind the picker
    property alias gmShells: adapter.gmShells
    property alias gmDnd: adapter.gmDnd
    property alias gmGaps: adapter.gmGaps
    property alias gmRounding: adapter.gmRounding
    property alias gmToast: adapter.gmToast
    property alias gmManualSame: adapter.gmManualSame
    property alias gmCmdOn: adapter.gmCmdOn
    property alias gmCmdOff: adapter.gmCmdOff
    // games that turn game mode on while they run (focused or not), one per line: "Game.exe" or "Game.exe = shell"
    property alias gmGames: adapter.gmGames
    // the shell every part switches to while game mode is on: "" keeps them, "off" turns them off (wallpaper/lock stay)
    property alias gmShell: adapter.gmShell
    // what each part was before game mode switched it (JSON) - put back when it ends, also after a crash
    property alias gmSavedMix: adapter.gmSavedMix
    property alias gmAutoOn: adapter.gmAutoOn
    readonly property bool gameLiteShells: CaeState.RuntimeState.gameMode && adapter.gmShells
    readonly property bool gameStopVisualizer: CaeState.RuntimeState.gameMode && adapter.gmVisualizer
    readonly property bool gamePauseWallpaper: CaeState.RuntimeState.gameMode && adapter.gmWallpaper

    readonly property bool useWindowsLock: adapter.lockStyle === "windows"
    // lock PIN of this shell, stored only as PBKDF2-SHA256 (see Quickshell.Windows.PasswordCheck);
    // the lock accepts it or the Windows password; empty = only the Windows password
    readonly property bool hasPin: adapter.pinHash.length > 0

    function setPin(pin: string): void {
        const salt = Win.PasswordCheck.newSalt();
        adapter.pinSalt = salt;
        adapter.pinHash = Win.PasswordCheck.hashPin(pin, salt);
        apply();
    }

    function clearPin(): void {
        adapter.pinHash = "";
        adapter.pinSalt = "";
        apply();
    }

    // the hidden Windows taskbar peeks out at its edge, or (off) stays hidden while Aether runs
    Binding {
        target: Win.Taskbar
        property: "peek"
        value: adapter.taskbarPeek
    }

    function apply(): void {
        Win.Taskbar.hoverOnly = adapter.hideTaskbar;
        Win.PasswordCheck.pinSalt = adapter.pinSalt;
        Win.PasswordCheck.pinHash = adapter.pinHash;
        // tiling only once windows.json is fully read: while it loads, each property arrives on its own and komorebi
        // was started before hyprlandWm had arrived (plain komorebi + whkd, then a restart that lost the race)
        if (!root.loaded)
            return;
        Win.WindowManager.whkd = adapter.whkd;
        Win.WindowManager.komorebiHyprlandAlt = adapter.hyprlandAlt;
        // AetherWM always runs its own config (hyprland.conf, or config.kdl in niri mode - ~/.config/aetherwm/mode picks).
        // Without --hyprland it ran as bare komorebi: no binds, no animations, no mode ("stuck in niri", 2026-11-22).
        // Only an old plain komorebi folder still follows the switch.
        const aetherWm = /aetherwm/i.test(adapter.komorebi);
        Win.WindowManager.komorebiHyprland = adapter.hyprlandWm || aetherWm; // before komorebi: it decides how komorebi starts
        Win.WindowManager.komorebi = adapter.komorebi;
    }

    // "a different wallpaper effect every time": after each change, pick the next one at random
    Connections {
        target: Wallpapers
        function onActualCurrentChanged(): void {
            if (adapter.randomTransition)
                GlobalConfig.background.wallpaperTransition = Math.floor(Math.random() * 27);
        }
    }

    // scriptable: qs ipc call windows set waybar true  |  qs ipc call windows get hideTaskbar
    IpcHandler {
        target: "windows"

        function get(key: string): string {
            const v = adapter[key];
            return v === undefined || key === "pinHash" || key === "pinSalt" ? "" : String(v);
        }

        function set(key: string, value: string): string {
            if (adapter[key] === undefined || key === "pinHash" || key === "pinSalt")
                return `unknown option: ${key}`;
            const cur = adapter[key];
            // a shell that mangles an empty argument hands over the two characters "" (stopping AetherWM once
            // stored a literal "" as the komorebi folder): treat quotes-only as empty
            if (value === "\"\"" || value === "''") value = "";
            // PowerShell turns $true into "True": compare case-insensitively (the AetherWM build script sent that)
            adapter[key] = typeof cur === "boolean" ? value.toLowerCase() === "true" || value === "1" : typeof cur === "number" ? Number(value)
                : typeof cur === "object" ? value.split(",").map(s => s.trim()).filter(s => s.length) : value;   // lists: a,b,c
            return `${key} = ${adapter[key]}`;
        }
    }

    Timer {
        id: retryLoad

        property int tries: 0

        interval: 300
        onTriggered: file.reload()
    }

    // Last known good copy of windows.json. A crash, a kill mid-write or a reload that read an empty file used to
    // leave the defaults in memory, and the next change wrote them over your look and WM (back to niri + Caelestia).
    // Now every good read is copied here, and a bad read restores from it instead of using the defaults.
    FileView {
        id: goodFile

        path: root.path + ".good"
        blockLoading: true
        printErrors: false
    }

    function validJson(t: string): bool {
        if (!t || t.trim().length < 2) return false;
        try { const o = JSON.parse(t); return o !== null && typeof o === "object"; } catch (e) { return false; }
    }

    function restoreGood(): bool {
        goodFile.reload();
        const g = goodFile.text();
        if (!validJson(g)) return false;
        console.warn("WinSettings: windows.json was empty or broken - restored your last saved settings");
        file.setText(g);   // fileChanged -> reload -> onLoaded with the good text
        return true;
    }

    FileView {
        id: file

        path: root.path
        watchChanges: true
        onFileChanged: reload()
        onLoaded: {
            const t = text();
            if (!root.validJson(t)) {   // read mid-write or corrupt: never run (or save) on the defaults
                if (retryLoad.tries < 5) {
                    retryLoad.tries++;
                    retryLoad.restart();
                    return;
                }
                retryLoad.tries = 0;
                if (root.restoreGood()) return;
            } else {
                retryLoad.tries = 0;
                goodFile.setText(t);
            }
            root.loaded = true;   // loaded first: apply() starts tiling only with the whole file read
            root.apply();
        }
        onLoadFailed: err => {
            // a restart can catch the file mid-write: retry a few times before falling back
            if (err !== FileViewError.FileNotFound && retryLoad.tries < 5) {
                retryLoad.tries++;
                retryLoad.restart();
                return;
            }
            retryLoad.tries = 0;
            if (root.restoreGood()) return;
            if (err === FileViewError.FileNotFound) writeAdapter();   // first run: write the defaults once
            root.loaded = true;   // loaded first: apply() returns immediately while it is false
            root.apply();
        }
        // only save once the real file was read, so the defaults can never overwrite your settings
        onAdapterUpdated: if (root.loaded) writeAdapter()

        JsonAdapter {
            id: adapter

            property string titlebarMode: "list"
            property string titlebarStyle: "shell"
            property bool hideTaskbar: false
            property bool taskbarPeek: true
            property string lockStyle: "caelestia"
            property bool lockOnStart: false
            property bool lockWindowsToo: false
            property bool lockReplaceWinL: false
            property real lockBlur: 0.3
            property bool lockLiveOthers: true
            property real lockLiveDim: 0.2
            property string lockScreen: ""
            property string lockWallpaper: "auto"
            property string lockClock: "caelestia"
            property string lockFace: "plain"
            property string lockFacePlace: "top"
            property real lockFaceSize: 1
            property bool lockFaceSeconds: false
            property bool lockFaceDate: true
            property string lockMedia: "caelestia"
            property var barPieces: []
            property bool nexusTopmost: true
            property real nexusOpacity: 0.72
            property string nexusBackdrop: "blur"
            property string barColour: ""
            property string notifScreens: "active"
            property bool configIntroShown: false
            property string mixBar: "caelestia"
            property string mixNotifs: "caelestia"
            property string mixOsd: "caelestia"
            property string mixLock: "caelestia"
            property string mixWallpaper: "caelestia"
            property string pickerStyle: "aether"
            property string pickerEdge: "bottom"
            property string pickerDepth: "subtle"
            property string pickerSize: "medium"
            property string pickerShape: "soft"
            property string pickerSkin: "surface"
            property string pickerScrim: "light"
            property string distro: ""
            property string distroAccent: ""
            property string distroWallpaper: ""
            property string distroClock: "24h"
            property bool distroSearchSettings: true
            property bool distroReduceMotion: false
            property bool distroHotCorner: true
            property bool distroBatteryPercent: false
            property bool distroBreaks: false
            property int distroBreakEvery: 30
            property int distroScreenLimit: 0
            property bool distroLockNotifs: true
            property bool distroNightLight: false
            property int distroNightTemp: 4000
            property bool keySounds: false
            property string keySoundProfile: "cherry-mx-brown"
            property real keySoundVolume: 0.6
            property bool keySoundRelease: true
            property bool paletteBridge: false
            property string glass: "off"
            property bool radialMenu: false
            property string radialEffect: "shatter"
            property string radialSource: "aether"
            property string radialTheme: "aether"
            property string radialThemePreset: ""
            property string wallpaperEngine: "auto"
            property string weLastFile: ""      // the wallpaper(s) last selected in Wallpaper Engine
            property real weLastPickAt: 0       // when that selection changed (0: never seen it change)
            property string mixLauncher: "caelestia"
            property string mixDock: "off"
            property string titleBars: "system"
            property list<string> titleBarKeep: []
            property string titleBarIcon: "auto"
            property string titleBarSize: "style"
            property bool titleBarBlend: true
            property string batterySaver: "auto"
            property bool setupPending: false
            property string mixDesktopWidgets: "off"
            property string settingsStyle: "aether"     // Aether settings (DarkShadowShell style, all shells) by default
            property string riceBackground: ""
            property real riceDim: 0.45
            property bool waybar: false
            property bool splashEnabled: true
            property string splashStyle: "aether"
            property string aetherColours: "scheme"   // wallpaper-first: the splash purple only when you pick it
            property string aetherSkin: ""
            property var ryokuPieces: []
            property string ryokuPiecesEdge: "top-right"
            property int ryokuPiecesOffset: 220
            property int ryokuPiecesInset: 4
            property string sessionMenu: ""
            property var modsOff: []
            property string wallpaperPicker: ""
            property string shellConfig: "aether"
            property int splashMs: 1600
            property string splashText: "CAELESTIA"
            property string splashTextColour: ""
            property string splashBackground: ""
            property list<string> splashColours: []
            property string nexusFx: "aurora"
            property real nexusFxStrength: 0.55
            property real nexusFxSpeed: 1
            property bool randomTransition: false
            property bool hyprland: false
            onHyprlandChanged: if (hyprland) hyprlandWm = false // one Hyprland at a time
            property bool runAsAdmin: false
            property string displayName: ""
            property string komorebi: ""
            property string whkd: "C:/Program Files/whkd/bin/whkd.exe"
            onKomorebiChanged: root.apply()
            onWhkdChanged: root.apply()
            property bool hyprlandAlt: true
            // OSD / notification popups on every monitor (off: only the focused one)
            property bool osdAllMonitors: false
            property bool autoGameMode: true
            property bool gmWmEffects: true
            property bool gmBorders: false
            property bool gmVisualizer: true
            property bool gmShells: true
            property bool gmWallpaper: true
            // more game-mode choices (all off by default: same behaviour as before)
            property bool gmDnd: false          // silence notifications while it is on
            property bool gmGaps: false         // no gaps between windows
            property bool gmRounding: false     // square window corners
            property bool gmToast: true         // the "Game mode on/off" pop-up
            property bool gmManualSame: true    // the manual toggle follows these choices too
            property string gmCmdOn: ""         // runs (PowerShell, hidden) when game mode turns on
            property string gmCmdOff: ""        // runs when it turns off
            property string gmGames: ""         // one per line: "FortniteClient-Win64-Shipping.exe" or "x.exe = dms"
            property string gmShell: ""         // "" = keep the shells, "off" = no bar/popups, or a shell id
            property string gmSavedMix: ""      // filled only while game mode has switched the shells
            property bool gmAutoOn: false       // game mode is on because of a game, not by hand (kept over a reload)
            onHyprlandAltChanged: root.apply()
            property bool hyprlandWm: false
            onHyprlandWmChanged: {
                if (hyprlandWm)
                    hyprland = false; // one Hyprland at a time: the Rust WM replaces the older mode
                root.apply();
            }
            property string pinHash: ""
            property string pinSalt: ""

            onHideTaskbarChanged: root.apply()
            onPinHashChanged: root.apply()
        }
    }

    // the native side strips / restores title bars (and puts them back if the shell exits or crashes)
    Binding {
        target: Win.WindowManager
        property: "titleBars"
        restoreMode: Binding.RestoreNone // a reload must not put the old value back after the new shell set it
        // "dms" / "discord": the shell draws that header over apps' title bars (modules/captions), Windows' own
        // title bar stays underneath in the same colours
        value: root.titleBars === "system" || root.titleBars === "strip" ? root.titleBars : root.captionSkin ? "skin" : "themed"
    }
    Binding {
        target: Win.WindowManager
        property: "captionHeight"
        restoreMode: Binding.RestoreNone // a reload must not put the old value back after the new shell set it
        value: root.captionHeight
    }
    Binding {
        target: Win.WindowManager
        property: "titleBarKeep"
        restoreMode: Binding.RestoreNone // a reload must not put the old value back after the new shell set it
        value: root.titleBarKeep
    }
    Binding {
        target: Win.WindowManager
        property: "titleBarColor"
        restoreMode: Binding.RestoreNone // a reload must not put the old value back after the new shell set it
        value: root.titleBars === "discord" ? "#121214" : root.titleBars === "kde" ? "#272c31" : root.titleBarTint.a > 0 ? root.titleBarTint : Colours.palette.m3surfaceContainer
    }
    Binding {
        target: Win.WindowManager
        property: "titleBarTextColor"
        restoreMode: Binding.RestoreNone // a reload must not put the old value back after the new shell set it
        value: root.titleBars === "discord" ? "#dbdee1" : root.titleBars === "kde" ? "#fcfcfc" : root.titleBarTextTint.a > 0 ? root.titleBarTextTint : Colours.palette.m3onSurface
    }
}
