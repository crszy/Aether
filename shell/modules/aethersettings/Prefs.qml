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
    readonly property real wheel: 1.0 * scroll
    property bool loaded: false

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
