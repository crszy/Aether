pragma Singleton
// Adapted from DarkShadowShell (https://github.com/shadowww-dev/DarkShadowShell), quickshell/rice-settings.
// MIT License, Copyright (c) 2026 shadowww-dev - see LICENSE-DarkShadowShell in this folder.
// Windows: everything the panel remembers (its own look, sounds) is one JSON file, ~/.config/caelestia/aether-settings.json,
// read and written with a FileView (DSS used bash + python3).
import QtQuick
import Quickshell
import Quickshell.Io
import qs.utils as CU

Singleton {
    id: prefs
    property real scroll: 1.8
    property bool shown: false
    property bool previews: false
    property string motion: "expressive"
    property real motionSpeed: 1.0
    property real textScale: 1.0
    property bool emphHeadings: false
    property bool roundText: false
    property bool switchIcons: true
    property real sliderThick: 1.0
    property bool wavy: true
    property int progressThick: 4
    property real cornerScale: 1.0
    property string accentShape: "verysunny"
    property real bounce: 1.0
    property real size: 1.0
    property bool stars: true
    property bool sfx: true
    property bool expert: false   // false: Simple (the in-use shell first, no file paths); true: every option
    property int sfxVolume: 45
    property bool devicePhotos: true      // Windows > Sound: photos of your headset/mic from Wikimedia Commons (devpics.ps1)
    // panel look: your own video behind the pages and a glass surface over it, icons in the tabs
    property bool glass: false
    property real glassTint: 0.72        // 0.15 = nearly see-through, 0.95 = nearly solid
    property string bgVideo: ""          // absolute path to a video file; "" = no video
    property string lastVideo: ""       // the last video picked, so the Performance switch can bring it back
    property real bgVideoDim: 0.45       // dark scrim over the video so the text stays readable
    property bool tabIcons: true
    property bool reduceMotion: false    // the panel's own effects off (stars, video, transitions)
    property string perfMode: "off"      // off | balanced | aggressive (see services/Perf.qml)
    // the menu (modules/launcher)
    property bool menuGlass: false
    property real menuTint: 0.5
    property bool menuCompact: false
    property bool menuIcons: true
    // Atlas look (after AtlasSplash): its dark greys and blue, and the opening splash card
    property string theme: "atlas"        // atlas | wallpaper (the Aether / wallpaper colours)
    property string accent: "#58A0FF"     // the key colour when theme = atlas
    property string splashMode: "always"  // always | first (once per session) | off
    property real splashLen: 2.0          // seconds the splash card stays before the window springs out
    property bool blob: true              // the shape morphing behind the mark
    property bool splashStatus: true      // the loading lines and bar
    property bool closeAnim: true         // fold back into a circle on close
    property int winRadius: 22            // the window's corners
    property bool splashSeen: false       // runtime only: the splash already ran this session
    readonly property real wheel: 1.0 * scroll
    property bool loaded: false
    // Menu FX (MenuFx.qml): effects from a local art folder, the slanted slab, and the user's own character PNG
    property bool menuFx: true
    property real menuFxAmount: 0.8
    property string menuFxDir: ""        // "" = %LOCALAPPDATA%ether\menu-artfx
    property bool menuSlab: true
    property string menuChar: ""         // a PNG the user picked; "" = none
    property real menuCharOpacity: 0.9
    property real menuCharSize: 0.85     // share of the window height
    property bool menuCharFlip: false
    // the fighting-game select-screen look (VsBack / VsFront): mono grain half, red cut, roster tiles, depth
    property bool vsMenu: false          // opt-in: the classic rail is the default, the select screen is a switch away
    // liquid glass over the whole VS window (vs_glass.frag), tunable live
    property real liqRefraction: 46      // px the rim bends the picture
    property real liqRim: 34             // px, rim width
    property real liqTint: 0.08          // 0.05 .. 0.12 reads as glass
    property real liqLight: 225          // degrees the light comes from: 225 = top-left
    property real liqReflect: 0.5
    property string vsAccent: "auto"         // "auto" = your wallpaper's colours, or a fixed #RRGGBB
    property bool vsOutFx: true          // the hits fly out past the settings window
    property bool vsRandomChar: true     // a random character from menuCharDir on every section / tab
    property string menuCharDir: ""      // "" = %LOCALAPPDATA%\aether\menu-art\chars
    property real liqBlur: 0.5           // the VS menu window's glass: how much what is behind is softened (0 = clear)
    property bool liqLive: true          // the VS menu's glass refracts the live screen behind the window
    property bool vsDepth: true          // tilt and parallax with the mouse

    function clamp(v, a, b) { return Math.max(a, Math.min(b, Number(v))) }
    function setMotion(v) { motion = v; save("motion", v) }
    function setMotionSpeed(v) { motionSpeed = clamp(Math.round(v * 20) / 20, 0.5, 2); save("motionSpeed", motionSpeed) }
    function setPreviews(v) { previews = v; save("previews", v) }
    function setTextScale(v) { textScale = clamp(Math.round(v * 20) / 20, 0.85, 1.3); save("textScale", textScale) }
    function setEmphHeadings(v) { emphHeadings = v; save("emphHeadings", v) }
    function setRoundText(v) { roundText = v; save("roundText", v) }
    function setSwitchIcons(v) { switchIcons = v; save("switchIcons", v) }
    function setSliderThick(v) { sliderThick = clamp(Math.round(v * 10) / 10, 0.6, 1.6); save("sliderThick", sliderThick) }
    function setWavy(v) { wavy = v; save("wavy", v) }
    function setProgressThick(v) { progressThick = clamp(Math.round(v), 2, 8); save("progressThick", progressThick) }
    function setCornerScale(v) { cornerScale = clamp(Math.round(v * 20) / 20, 0.3, 1.5); save("cornerScale", cornerScale) }
    function setAccentShape(v) { accentShape = v; save("accentShape", v) }
    function setBounce(v) { bounce = clamp(Math.round(v * 10) / 10, 0, 2); save("bounce", bounce) }
    function setSize(v) { size = clamp(Math.round(v * 20) / 20, 0.75, 1.5); save("size", size) }
    function setScroll(v) { scroll = clamp(Math.round(v * 20) / 20, 0.3, 3); save("scroll", scroll) }
    function setStars(v) { stars = v; save("stars", v) }
    function setExpert(v) { expert = v; save("expert", v) }
    function setSfx(v) { sfx = v; save("sfx", v) }
    function setSfxVolume(v) { sfxVolume = clamp(Math.round(v), 0, 100); save("sfxVolume", sfxVolume) }
    function setDevicePhotos(v) { devicePhotos = v; save("devicePhotos", v) }
    function setGlass(v) { glass = v; save("glass", v) }
    function setGlassTint(v) { glassTint = clamp(Math.round(v * 20) / 20, 0.15, 0.95); save("glassTint", glassTint) }
    function setBgVideo(v) {
        bgVideo = String(v || "");
        save("bgVideo", bgVideo);
        if (bgVideo.length > 0) { lastVideo = bgVideo; save("lastVideo", lastVideo); }
    }
    function setBgVideoDim(v) { bgVideoDim = clamp(Math.round(v * 20) / 20, 0, 0.9); save("bgVideoDim", bgVideoDim) }
    function setTabIcons(v) { tabIcons = v; save("tabIcons", v) }
    function setReduceMotion(v) { reduceMotion = v; save("reduceMotion", v) }
    function setPerfMode(v) { perfMode = (v === "balanced" || v === "aggressive") ? v : "off"; save("perfMode", perfMode) }
    function setMenuGlass(v) { menuGlass = v; save("menuGlass", v) }
    function setMenuTint(v) { menuTint = clamp(Math.round(v * 20) / 20, 0.2, 0.95); save("menuTint", menuTint) }
    function setMenuCompact(v) { menuCompact = v; save("menuCompact", v) }
    function setMenuIcons(v) { menuIcons = v; save("menuIcons", v) }
    function setTheme(v) { theme = v === "wallpaper" ? "wallpaper" : "atlas"; save("theme", theme) }
    function setAccent(v) { accent = String(v); save("accent", accent) }
    function setSplashMode(v) { splashMode = (v === "first" || v === "off") ? v : "always"; save("splashMode", splashMode) }
    function setSplashLen(v) { splashLen = clamp(Math.round(v * 10) / 10, 1.2, 4); save("splashLen", splashLen) }
    function setBlob(v) { blob = v; save("blob", v) }
    function setSplashStatus(v) { splashStatus = v; save("splashStatus", v) }
    function setCloseAnim(v) { closeAnim = v; save("closeAnim", v) }
    function setMenuFx(v) { menuFx = v; save("menuFx", v) }
    function setMenuFxAmount(v) { menuFxAmount = clamp(Math.round(v * 20) / 20, 0, 1); save("menuFxAmount", menuFxAmount) }
    function setMenuFxDir(v) { menuFxDir = String(v || ""); save("menuFxDir", menuFxDir) }
    function setMenuSlab(v) { menuSlab = v; save("menuSlab", v) }
    function setMenuChar(v) { menuChar = String(v || "").replace(/^"|"$/g, ""); save("menuChar", menuChar) }
    function setMenuCharOpacity(v) { menuCharOpacity = clamp(Math.round(v * 20) / 20, 0.1, 1); save("menuCharOpacity", menuCharOpacity) }
    function setMenuCharSize(v) { menuCharSize = clamp(Math.round(v * 20) / 20, 0.4, 1); save("menuCharSize", menuCharSize) }
    function setMenuCharFlip(v) { menuCharFlip = v; save("menuCharFlip", v) }
    function setVsMenu(v) { vsMenu = v; save("vsMenu", v) }
    function setLiqRefraction(v) { liqRefraction = clamp(Math.round(v), 0, 120); save("liqRefraction", liqRefraction) }
    function setLiqRim(v) { liqRim = clamp(Math.round(v), 6, 90); save("liqRim", liqRim) }
    function setLiqTint(v) { liqTint = clamp(Math.round(v * 100) / 100, 0, 0.6); save("liqTint", liqTint) }
    function setLiqLight(v) { liqLight = clamp(Math.round(v), 0, 359); save("liqLight", liqLight) }
    function setLiqReflect(v) { liqReflect = clamp(Math.round(v * 20) / 20, 0, 1); save("liqReflect", liqReflect) }
    function setVsAccent(v) { vsAccent = String(v || "auto"); save("vsAccent", vsAccent) }
    function setVsOutFx(v) { vsOutFx = v; save("vsOutFx", v) }
    function setVsRandomChar(v) { vsRandomChar = v; save("vsRandomChar", v) }
    function setLiqBlur(v) { liqBlur = clamp(Math.round(v * 20) / 20, 0, 1); save("liqBlur", liqBlur) }
    function setLiqLive(v) { liqLive = v; save("liqLive", v) }
    function setVsDepth(v) { vsDepth = v; save("vsDepth", v) }
    function setWinRadius(v) { winRadius = clamp(Math.round(v), 0, 32); save("winRadius", winRadius) }

    function winW(sw, k) { return Math.min(sw - 20, Math.round(Math.max(Math.min(1000, sw - 40), Math.min(1180, Math.round(sw * 0.6))) * k)) }
    function winH(sh, k) { return Math.min(sh - 40, Math.round(Math.max(Math.min(680, sh - 60), Math.min(820, Math.round(sh * 0.74))) * k)) }

    property var doc: ({})
    function save(key, value) {
        const d = JSON.parse(JSON.stringify(doc || {}));
        d[key] = value;
        doc = d;
        saveTimer.restart();
    }
    Timer {
        id: saveTimer
        interval: 300
        onTriggered: file.setText(JSON.stringify(prefs.doc, null, 2) + "\n")
    }

    function num(j, k, a, b, def) {
        return j[k] === undefined || !isFinite(Number(j[k])) ? def : clamp(j[k], a, b);
    }
    function apply(t) {
        let j = {};
        try {
            j = JSON.parse(t) || {};
        } catch (e) {
            j = {};
        }
        doc = j;
        scroll = num(j, "scroll", 0.3, 3, 1.8);
        previews = j.previews === true;
        motion = j.motion === "standard" ? "standard" : "expressive";
        motionSpeed = num(j, "motionSpeed", 0.5, 2, 1);
        textScale = num(j, "textScale", 0.85, 1.3, 1);
        emphHeadings = j.emphHeadings === true;
        roundText = j.roundText === true;
        switchIcons = j.switchIcons !== false;
        sliderThick = num(j, "sliderThick", 0.6, 1.6, 1);
        wavy = j.wavy !== false;
        progressThick = num(j, "progressThick", 2, 8, 4);
        cornerScale = num(j, "cornerScale", 0.3, 1.5, 1);
        if (typeof j.accentShape === "string" && j.accentShape !== "")
            accentShape = j.accentShape;
        bounce = num(j, "bounce", 0, 2, 1);
        size = num(j, "size", 0.75, 1.5, 1);
        stars = j.stars !== false;
        sfx = j.sfx !== false;
        expert = j.expert === true;
        sfxVolume = num(j, "sfxVolume", 0, 100, 45);
        devicePhotos = j.devicePhotos !== false;
        glass = j.glass === true;
        glassTint = num(j, "glassTint", 0.15, 0.95, 0.72);
        bgVideo = typeof j.bgVideo === "string" ? j.bgVideo : "";
        lastVideo = typeof j.lastVideo === "string" ? j.lastVideo : bgVideo;
        bgVideoDim = num(j, "bgVideoDim", 0, 0.9, 0.45);
        tabIcons = j.tabIcons !== false;
        reduceMotion = j.reduceMotion === true;
        perfMode = (j.perfMode === "balanced" || j.perfMode === "aggressive") ? j.perfMode : "off";
        menuGlass = j.menuGlass === true;
        menuTint = num(j, "menuTint", 0.2, 0.95, 0.5);
        menuCompact = j.menuCompact === true;
        menuIcons = j.menuIcons !== false;
        theme = j.theme === "wallpaper" ? "wallpaper" : "atlas";
        accent = (typeof j.accent === "string" && /^#[0-9a-fA-F]{6}$/.test(j.accent)) ? j.accent : "#58A0FF";
        splashMode = (j.splashMode === "first" || j.splashMode === "off") ? j.splashMode : "always";
        splashLen = num(j, "splashLen", 1.2, 4, 2);
        blob = j.blob !== false;
        splashStatus = j.splashStatus !== false;
        closeAnim = j.closeAnim !== false;
        winRadius = num(j, "winRadius", 0, 32, 22);
        menuFx = j.menuFx !== false;
        menuFxAmount = num(j, "menuFxAmount", 0, 1, 0.8);
        menuFxDir = typeof j.menuFxDir === "string" ? j.menuFxDir : "";
        menuSlab = j.menuSlab !== false;
        menuChar = typeof j.menuChar === "string" ? j.menuChar : "";
        menuCharOpacity = num(j, "menuCharOpacity", 0.1, 1, 0.9);
        menuCharSize = num(j, "menuCharSize", 0.4, 1, 0.85);
        menuCharFlip = j.menuCharFlip === true;
        vsMenu = j.vsMenu === true;
        liqRefraction = num(j, "liqRefraction", 0, 120, 46);
        liqRim = num(j, "liqRim", 6, 90, 34);
        liqTint = num(j, "liqTint", 0, 0.6, 0.08);
        liqLight = num(j, "liqLight", 0, 359, 225);
        liqReflect = num(j, "liqReflect", 0, 1, 0.5);
        vsAccent = typeof j.vsAccent === "string" && j.vsAccent.length ? j.vsAccent : "auto";
        vsRandomChar = j.vsRandomChar !== false;
        vsOutFx = j.vsOutFx !== false;
        menuCharDir = typeof j.menuCharDir === "string" ? j.menuCharDir : "";
        vsDepth = j.vsDepth !== false;
        liqLive = j.liqLive !== false;
        if (typeof j.liqBlur === "number") liqBlur = clamp(j.liqBlur, 0, 1);
        loaded = true;
    }

    FileView {
        id: file
        path: CU.Paths.config + "/aether-settings.json"
        watchChanges: true
        printErrors: false
        onFileChanged: reload()
        onLoaded: prefs.apply(text())
        onLoadFailed: prefs.apply("{}")
    }
}
