pragma ComponentBehavior: Bound
// Aether settings: every shell's settings in one window, drawn the DarkShadowShell way (navigation rail, big
// page title, search, tabs, shared-axis page motion, shooting stars). The layout follows DarkShadowShell's
// quickshell/rice-settings/shell.qml (MIT, Copyright (c) 2026 shadowww-dev - see LICENSE-DarkShadowShell).
import QtQuick
import Quickshell
import Quickshell.Windows as Win
import qs.services as Cae
import qs.noctalia.Services.UI as NUi
import QtQuick.Effects
import qs.modules.aether as Ae
import QtMultimedia
import "catalog.js" as Cat
import "atlas.js" as A

FloatingWindow {
    id: win

    property string startTab: ""
    property bool closing: false

    // ── the full-screen rice studio ──
    // Walking into the Rice tab grows this window out to the whole screen and hands the page all of the room. Done (or walking out of the tab) folds it back to the exact size and place it had.
    property bool studio: false
    property string riceKey: ""          // an option the search sent us to, for the page to reveal
    readonly property var riceIndex: Cae.RiceFile.searchIndex()   // every option, for the search

    // A FloatingWindow has no x/y of its own (the WM owns where it sits), but it is a real OS window that can go
    // full screen - so the studio asks for the whole screen and gives it back, and the WM puts it exactly where
    // it was. The loading pass covers the change, so nothing is ever seen half-grown.
    function enterStudio(): void {
        if (win.studio || !win.visible)
            return;
        win.studio = true;
        win.maximized = true;
        Sfx.play("page-next");
    }
    function leaveStudio(): void {
        if (!win.studio)
            return;
        win.studio = false;
        win.maximized = false;
        Sfx.play("page-prev");
    }
    // the Rice tab is the studio, every other tab is the window
    function syncStudio(): void {
        if (win.cur && win.cur.page === "rice") {
            if (!win.studio)
                win.enterStudio();
        } else if (win.studio) {
            win.leaveStudio();
        }
    }

    // ── the Atlas opening / closing (atlas.js; the preview on Look > This panel runs the same timeline) ──
    // phase: open (splash card, then the card springs out into the window) | idle | close (fold to a circle)
    property string phase: "idle"
    property real clock: 0
    property bool splashNow: true
    readonly property var geomOpts: ({ splash: splashNow, splashLen: Prefs.splashLen, bounce: Prefs.bounce,
        W: width, H: height, R: Prefs.winRadius })
    readonly property var g: phase === "open" ? A.openGeom(clock, geomOpts) : phase === "close" ? A.closeGeom(clock, geomOpts)
        : ({ done: true, w: width, h: height, r: Prefs.winRadius, cardA: 1, splashOp: 0, splashScale: 1, bodyOp: 1,
            bodyScale: 1, railOff: 0, headOff: 0, pageOff: 0 })
    FrameAnimation {
        running: win.phase !== "idle"
        onTriggered: {
            win.clock += frameTime * Prefs.motionSpeed;
            if (win.g.done) {
                if (win.phase === "close")
                    win.visible = false;
                win.phase = "idle";
            }
        }
    }
    // the splash follows its own setting (Look > This panel > Splash), not Reduce motion: Performance mode turns
    // Reduce motion on, and this runs for a moment only when the window opens
    function startOpen(forceSplash) {
        splashNow = forceSplash === true || Prefs.splashMode === "always" || (Prefs.splashMode === "first" && !Prefs.splashSeen);
        Prefs.splashSeen = true;
        clock = 0;
        phase = "open";
        if (splashNow)
            splash.replay();
    }
    // "Play on this window" on Look > This panel
    function replay() {
        startOpen(true);
    }

    // desktop-widget editing happens on the desktop itself: get out of the way the moment edit mode starts
    Connections {
        target: NUi.DesktopWidgetRegistry
        function onEditModeChanged(): void {
            if (NUi.DesktopWidgetRegistry.editMode)
                win.close();
        }
    }

    // every tab of every group, in rail order; a PageSlot each
    readonly property var flat: {
        const out = [];
        Cat.groups.forEach((g, gi) => g.tabs.forEach((t, ti) => out.push({ group: g.id, groupIdx: gi, groupName: g.name, tab: t.id, tabIdx: ti, name: t.name, page: t.page || "", piece: t.piece || "", section: t.section || "", words: (g.name + " " + t.name + " " + (t.words || "") + " " + (t.piece && Cat.pieces[t.piece] ? Cat.pieces[t.piece].desc : "")).toLowerCase() })));
        return out;
    }
    property int curIdx: 0
    readonly property var cur: flat[curIdx] || flat[0]
    onCurIdxChanged: Qt.callLater(win.syncStudio)
    readonly property var curGroup: Cat.groups[cur.groupIdx]
    // PageSlot reads these: which way the pages slide
    property int navX: 0
    property int navY: 0
    property bool searchWanted: false
    function pageLoaded() {}

    property string query: ""
    // Search finds two things: the page that covers it, and the option itself - every option in every store, by key,
    // by part or by what it does. Picking an option walks to the Rice tab and scrolls that row into view.
    readonly property var hits: {
        const q = String(query).trim().toLowerCase();
        if (q.length < 2)
            return [];
        const toks = q.split(/\s+/).filter(t => t.length > 0);
        const ok = s => {
            for (const t of toks)
                if (s.indexOf(t) < 0)
                    return false;
            return true;
        };
        const out = [];
        for (const t of flat) {
            if (out.length >= 3)
                break;
            if (ok(t.words))
                out.push({ kind: "page", name: t.name, groupName: t.groupName, group: t.group, tab: t.tab });
        }
        let n = 0;
        for (const e of win.riceIndex) {
            if (n >= 7)
                break;
            if (ok((e.k + " " + e.part + " " + e.about).toLowerCase())) {
                out.push({ kind: "key", name: e.k, groupName: e.part, key: e.k, about: e.about });
                n++;
            }
        }
        return out;
    }

    function show(i) {
        if (i < 0 || i >= flat.length || i === curIdx)
            return;
        const a = flat[curIdx], b = flat[i];
        navY = a.groupIdx === b.groupIdx ? 0 : (b.groupIdx > a.groupIdx ? 1 : -1);
        navX = a.groupIdx === b.groupIdx ? (b.tabIdx > a.tabIdx ? 1 : -1) : 0;
        Sfx.play(navX < 0 || navY < 0 ? "page-prev" : "page-next");
        curIdx = i;
    }
    function go(groupId, tabId) {
        const i = flat.findIndex(t => t.group === groupId && (!tabId || t.tab === tabId));
        show(i);
    }
    function goTab(tabId) {
        show(flat.findIndex(t => t.tab === tabId));
    }
    property bool picked: false
    function pick(t) {
        picked = true;
        // match by group+tab id: flat/hits are rebuilt bindings, so comparing the object itself can miss
        if (!t)
            return;
        if (t.kind === "key") {
            win.riceKey = t.key;
            const ri = flat.findIndex(x => x.page === "rice");
            if (ri >= 0)
                show(ri);
            return;
        }
        const i = flat.findIndex(x => x.group === t.group && x.tab === t.tab);
        if (i >= 0)
            show(i);
    }
    // a deep link (`settingsPage <x>`) by tab id, group id, page key or the name on screen ("performance",
    // "game mode" - the ids alone are short forms like "perf" nobody can guess)
    function findTab(x) {
        const s = String(x).toLowerCase();
        let i = flat.findIndex(t => t.tab === x || t.group === x);
        if (i < 0)
            i = flat.findIndex(t => t.page === s || t.name.toLowerCase() === s || t.groupName.toLowerCase() === s);
        return i;
    }
    function open(tab) {
        if (tab && findTab(tab) >= 0)
            show(findTab(tab));
        visible = true;
        Qt.callLater(applyFrame);
    }
    function close() {
        if (closing)
            return;
        closing = true;
        if (Prefs.closeAnim && visible) {
            clock = 0;
            phase = "close";
        } else {
            visible = false;
        }
    }
    // a page inside this window can ask it to get out of the way (Noctalia's desktop-widget edit button does)
    function closeRequested() {
        close();
    }
    function applyFrame() {
        const w = frame.Window.window;
        if (!w)
            return;
        Win.WindowFrame.hideTitleBar(w);
        Win.WindowFrame.setTopmost(w, Cae.WinSettings.nexusTopmost);
        Win.WindowFrame.bringToFront(w);
        applyCapture();
    }
    // the window always shows in screenshots, recordings and screen sharing: the live glass now grabs the screen
    // behind it with BackdropGrab (the window left out of that grab only), so nothing excludes it from capture.
    // (Older builds set WDA_EXCLUDEFROMCAPTURE here: cleared, in case a window still has it.)
    function applyCapture() {
        const w = frame.Window.window;
        if (w)
            Win.WindowFrame.excludeFromCapture(w, false);
    }
    // the search box is the first thing anyone types into, so it starts focused (was click-to-focus only,
    // which made the window look like its search did nothing)
    // (not in the VS menu: there the window keeps the keys, so Q E A D work the moment it opens)
    function focusSearch() {
        if (!visible)
            return;
        if (Prefs.vsMenu)
            frame.forceActiveFocus();
        else
            search.focusInput();
    }

    // ── the command keys, shared by the keyboard (Shortcuts below) and the VS menu's clickable keycaps ──
    function navSection(d) {
        const n = Cat.groups.length;
        go(Cat.groups[(cur.groupIdx + d + n) % n].id, "");
        keepKeys();
    }
    // a page that focuses its own text box on open would swallow the next Q / E / A / D: take the keys back
    function keepKeys() {
        if (Prefs.vsMenu)
            Qt.callLater(() => frame.forceActiveFocus());
    }
    function navTab(d) {
        const ts = curGroup.tabs;
        if (ts.length < 2)
            return navSection(d);          // one-tab section: the tab keys move on to the next section
        go(curGroup.id, ts[(cur.tabIdx + d + ts.length) % ts.length].id);
        keepKeys();
    }
    function navSearch() {
        search.focusInput();
    }
    // Back, one step at a time: put a held bar widget back, then leave the search, then the section's first tab,
    // then home; on home (the main menu) it closes the window.
    function navBack() {
        if (win.studio) {
            win.leaveStudio();        // Esc folds the studio back to the window first
            return;
        }
        if (Cae.BarLayout.heldId !== "")
            Cae.BarLayout.cancelHeld();
        else if (query !== "" || search.text !== "") {
            search.text = "";
            frame.forceActiveFocus();
        } else if (frame.Window.activeFocusItem && frame.Window.activeFocusItem.cursorPosition !== undefined)
            frame.forceActiveFocus();      // out of any text field first
        else if (cur.tabIdx > 0) {
            go(curGroup.id, "");
            keepKeys();
        } else if (curIdx !== 0) {
            show(0);
            keepKeys();
        } else
            close();
    }

    title: "Aether settings — " + cur.name
    color: "transparent"
    surfaceFormat.opaque: false
    implicitWidth: Prefs.winW(screen ? screen.width : 1600, Prefs.size)
    implicitHeight: Prefs.winH(screen ? screen.height : 900, Prefs.size)
    minimumSize.width: 860
    minimumSize.height: 560

    Component.onCompleted: {
        Prefs.shown = true;
        Sfx.warm();
        if (startTab) {
            const i = findTab(startTab);
            if (i >= 0)
                curIdx = i;
        }
        Qt.callLater(applyFrame);
        Qt.callLater(focusSearch);   // the window is created already visible, so onVisibleChanged never fires
        startOpen(false);
        Qt.callLater(win.syncStudio);
    }
    Component.onDestruction: Prefs.shown = false
    onVisibleChanged: if (visible) {
        Qt.callLater(applyFrame);
        Qt.callLater(focusSearch);
    }

    Connections {
        target: Cae.WinSettings
        function onNexusTopmostChanged() { win.applyFrame(); }
    }

    // glass: the same surface colour, just not solid - the desktop (or the video under it) shows through
    readonly property color bg: Prefs.glass ? M3.alpha(M3.surface, Math.max(0.15, Math.min(0.95, Prefs.glassTint))) : M3.surface

    // the card that springs open (a circle -> the splash card -> the whole window) and folds back on close
    Rectangle {
        id: card
        visible: win.phase !== "idle"
        anchors.centerIn: parent
        width: Math.max(0, win.g.w)
        height: Math.max(0, win.g.h)
        radius: Math.min(win.g.r, width / 2, height / 2)
        color: win.bg
        border.width: 1
        border.color: M3.edge
        opacity: win.g.cardA
        clip: true
        // a faint wash of the accent from the top, like the splash's glow
        Rectangle {
            anchors.fill: parent
            radius: parent.radius
            opacity: win.g.splashOp * 0.6
            gradient: Gradient {
                GradientStop { position: 0; color: M3.alpha(M3.primary, 0.10) }
                GradientStop { position: 0.6; color: M3.alpha(M3.primary, 0) }
            }
        }
    }
    SplashCard {
        id: splash
        anchors.centerIn: parent
        visible: opacity > 0.001 && win.phase === "open" && win.splashNow
        opacity: win.g.splashOp
        scale: win.g.splashScale
        t: win.g.splashT === undefined ? 0 : win.g.splashT
        accent: M3.primary
    }

    Rectangle {
        id: frame
        anchors.fill: parent
        radius: Prefs.winRadius
        color: win.phase !== "idle" ? "transparent"
            : frame.vs ? "transparent" : win.bg
        border.width: 1
        border.color: win.phase === "idle" ? (M3.atlas ? M3.edge : M3.alpha(M3.outlineVariant, 0.6)) : "transparent"
        opacity: win.g.bodyOp
        scale: win.g.bodyScale
        clip: true
        focus: true
        // Escape is a window Shortcut now (win.navBack, below): it works wherever the focus is, text fields included.

        readonly property int railW: 96

        // ── the fighting-game select screen (Prefs.vsMenu): VsBack under the pages, VsFront over them ──
        // the select-screen menu is the window's own look; the rice studio takes the whole window, so it is off
        // there (otherwise the studio would be squeezed into the select screen's right-hand column)
        readonly property bool vs: Prefs.vsMenu && !win.studio
        readonly property real vsLeftW: Math.round(Math.max(300, width * 0.30))
        readonly property real vsPageX: vsLeftW + 40 + 56
        // depth: where the mouse is, -1..1 on both axes, eased so the layers float after it
        property real px: 0
        property real py: 0
        Behavior on px { SmoothedAnimation { velocity: 2.2 } }
        Behavior on py { SmoothedAnimation { velocity: 2.2 } }
        HoverHandler {
            enabled: frame.vs && Prefs.vsDepth
            onPointChanged: {
                frame.px = Math.max(-1, Math.min(1, point.position.x / frame.width * 2 - 1));
                frame.py = Math.max(-1, Math.min(1, point.position.y / frame.height * 2 - 1));
            }
            onHoveredChanged: if (!hovered) { frame.px = 0; frame.py = 0; }
        }
        // Q / E: section, A / D: tab, Ctrl+F: search, Esc: back. Window shortcuts, so they work whatever has the
        // focus; a text field still gets its own letters (it claims printable keys before any shortcut does).
        Shortcut { sequences: ["Q"]; enabled: frame.vs; onActivated: win.navSection(-1) }
        Shortcut { sequences: ["E"]; enabled: frame.vs; onActivated: win.navSection(1) }
        Shortcut { sequences: ["A"]; enabled: frame.vs; onActivated: win.navTab(-1) }
        Shortcut { sequences: ["D"]; enabled: frame.vs; onActivated: win.navTab(1) }
        Shortcut { sequences: ["Ctrl+F"]; onActivated: win.navSearch() }
        Shortcut { sequences: ["Esc"]; onActivated: win.navBack() }
        Shortcut { sequences: ["F2"]; onActivated: Prefs.setVsMenu(!Prefs.vsMenu) }   // classic <-> select screen
        // the window is left out of screen capture while the live glass is on: this saves what it shows, to check it
        Shortcut {
            sequences: ["Ctrl+Shift+F12"]
            onActivated: frame.grabToImage(r => r.saveToFile(((Quickshell.env("TEMP") || "C:/Temp") + "/aether-settings-shot.png").split("\\").join("/")))
        }

        StarField {
            anchors.fill: parent
            count: 14
            running: visible && win.visible
            visible: Prefs.stars && !Prefs.reduceMotion && !frame.vs
            opacity: 0.55
        }

        // what the VS menu's liquid glass bends: the screen BEHIND the window, live. BackdropGrab grabs the screen
        // where the window is with the window itself left out (only from its own grab: screenshots and recordings
        // still see it), so that grab is the backdrop the glass refracts - the windows, icons and wallpaper really
        // behind it. (Apple's glass works the same way: it samples the layers under it.) Under the
        // capture, the wallpaper at the same spot, for the moment before the first frame. Your video, if one is set,
        // replaces both (Panel > Background video).
        Item {
            id: bgLayer
            anchors.fill: parent
            readonly property var qw: frame.Window.window
            // the window's monitor as Qt's screen info (what ScreenCapture takes), found by name from Quickshell's screen
            readonly property var scr: {
                const all = Qt.application.screens, nm = win.screen ? win.screen.name : "";
                for (let i = 0; i < all.length; i++)
                    if (all[i].name === nm)
                        return all[i];
                return all.length ? all[0] : null;
            }
            // the window's top-left on its monitor (logical px); the backdrop is the monitor, shifted by that
            readonly property real sx: qw && scr ? qw.x - scr.virtualX : 0
            readonly property real sy: qw && scr ? qw.y - scr.virtualY : 0
            readonly property real sw: scr ? scr.width : frame.width
            readonly property real sh: scr ? scr.height : frame.height
            readonly property bool live: frame.vs && Prefs.liqLive && !bgVideo.visible && win.visible
            Image {
                id: wallImg
                visible: frame.vs && !bgVideo.visible && status === Image.Ready
                x: -bgLayer.sx
                y: -bgLayer.sy
                width: bgLayer.sw
                height: bgLayer.sh
                source: frame.vs && Cae.Wallpapers.current ? "file:///" + String(Cae.Wallpapers.current).split("\\").join("/") : ""
                sourceSize.width: 1920
                fillMode: Image.PreserveAspectCrop
                asynchronous: true
                cache: true
            }
            // the live backdrop: what is on screen behind the window, grabbed with the window itself left out
            // (Magnification API), so the window still shows in screenshots and recordings. About 30 grabs a
            // second while the backdrop moves, a few while it is still, none while the window is hidden.
            Loader {
                id: grabLoader
                anchors.fill: parent
                active: bgLayer.live
                source: "BackdropGrabLayer.qml"
                visible: status === Loader.Ready && item && item.ready
            }
            // Your own video behind the pages (Panel page -> Background video). Loaded only when a path is set and
            // motion is not reduced; the VS menu plays it even with Reduce motion on (you picked it).
            Video {
                id: bgVideo
                anchors.fill: parent
                visible: Prefs.bgVideo.length > 0 && (!Prefs.reduceMotion || frame.vs)
                source: visible ? "file:///" + Prefs.bgVideo.split("\\").join("/") : ""
                loops: MediaPlayer.Infinite
                muted: true
                autoPlay: true
                fillMode: VideoOutput.PreserveAspectCrop
            }
            Rectangle {
                anchors.fill: parent
                visible: bgVideo.visible
                color: Qt.rgba(0, 0, 0, Prefs.bgVideoDim)
            }
        }
        readonly property bool hasBack: frame.vs && (bgLayer.live || wallImg.visible || bgVideo.visible)
        // keep the window out of its own capture whenever the glass reads the screen (else it would refract itself)
        onHasBackChanged: win.applyCapture()
        // the backdrop as a texture for the glass: live, the size of the window. The layer itself is never drawn:
        // the glass draws it, bent
        ShaderEffectSource {
            id: backdrop
            width: frame.width
            height: frame.height
            visible: false
            sourceItem: frame.hasBack ? bgLayer : null
            live: true
            hideSource: true
        }
        // the window's glass only (not the small glass pieces inside it): what is behind, softened, so the pages read
        // over it. Panel > Liquid glass > Blur; 0 is clear glass
        MultiEffect {
            id: blurFx
            width: frame.width
            height: frame.height
            visible: frame.hasBack && Prefs.liqBlur > 0
            source: visible ? backdrop : null
            autoPaddingEnabled: false
            blurEnabled: true
            blur: Prefs.liqBlur
            blurMax: 64
            blurMultiplier: 0.6
        }
        ShaderEffectSource {
            id: blurred
            width: frame.width
            height: frame.height
            visible: false
            sourceItem: blurFx.visible ? blurFx : null
            live: true
            hideSource: true
        }
        // liquid glass over the whole window: the scene behind, refracted through a convex rim on every edge, a few %
        // of tint, the rim catching the light and reflecting the scene. Tunable in Panel > Fighting-game menu.
        VsGlass {
            anchors.fill: parent
            visible: frame.hasBack
            source: visible ? (blurFx.visible ? blurred : backdrop) : null
            srcW: frame.width
            srcH: frame.height
            originX: 0
            originY: 0
            radius: frame.radius
            tint: M3.surfaceLow
        }

        // Menu FX: effects from the local art folder, the slab behind the title, the user's character (MenuFx.qml)
        MenuFx {
            id: menuFx
            anchors.fill: parent
            headerX: frame.railW
            // its own switch, like the splash: Performance mode forces Reduce motion on. The VS menu draws its own
            // layers and only borrows the art index from it.
            visible: Prefs.menuFx && !frame.vs && !win.studio   // the studio is its own bench, not the menu's art
            running: visible && win.visible && win.phase === "idle"
            page: win.curIdx
            group: win.cur.groupIdx
        }

        VsBack {
            id: vsBack
            anchors.fill: parent
            visible: frame.vs
            win: win
            fx: menuFx
            leftW: frame.vsLeftW
            px: frame.px
            py: frame.py
            running: visible && win.visible && win.phase === "idle"
            panelX: pagesHolder.x
            panelY: pagesHolder.y
            panelW: pagesHolder.width
            panelH: pagesHolder.height
            backdrop: frame.hasBack ? backdrop : null
            transform: Translate { x: vsFront.sx; y: vsFront.sy }
        }

        // drag the window by any empty part of the header
        Item {
            x: frame.vs ? frame.vsPageX : frame.railW
            width: parent.width - x
            height: 84
            DragHandler {
                target: null
                onActiveChanged: if (active) frame.Window.window.startSystemMove()
            }
        }

        // rail
        Rectangle {
            id: rail
            visible: !frame.vs && !win.studio
            width: frame.railW
            height: parent.height
            color: M3.alpha(M3.surfaceLow, 0.72)
            radius: frame.radius
            transform: Translate { x: win.g.railOff }
            Rectangle {   // square off the rail's right edge (only its outer corners follow the window)
                anchors.right: parent.right
                width: parent.radius
                height: parent.height
                color: parent.color
                visible: parent.radius > 0
            }

            // the selection marker, sliding down the rail edge as you change group
            Rectangle {
                id: railMark
                x: 4
                y: win.cur.groupIdx * 56 + 21
                width: 3
                height: 22
                radius: 1.5
                color: M3.primary
                Behavior on y { NumberAnimation { duration: M3.d(320); easing.type: Easing.BezierSpline; easing.bezierCurve: M3.emph } }
            }

            Rectangle {   // the Aether mark where DarkShadowShell has its profile blob
                x: (parent.width - 48) / 2
                y: 18
                width: 48
                height: 48
                radius: 16
                color: M3.primaryContainer
                Image {   // the Aether mark (assets/aether-mark.png, from the logo art)
                    anchors.centerIn: parent
                    source: "../../assets/aether-mark.png"
                    width: 40
                    height: 40 * 384 / 636
                    sourceSize.width: 80
                    smooth: true
                    mipmap: true
                }
                DragHandler {
                    target: null
                    onActiveChanged: if (active) frame.Window.window.startSystemMove()
                }
            }

            Flickable {
                y: 82
                width: parent.width
                height: parent.height - y - 8
                contentHeight: railCol.height
                clip: true
                boundsBehavior: Flickable.StopAtBounds
                Column {
                    id: railCol
                    width: parent.width
                    Repeater {
                        model: Cat.groups
                        Item {
                            id: ri
                            required property var modelData
                            required property int index
                            readonly property bool on: win.cur.groupIdx === index
                            width: railCol.width
                            height: 56
                            Rectangle {
                                anchors.horizontalCenter: parent.horizontalCenter
                                y: 4
                                width: ri.on || riArea.containsMouse ? 56 : 24
                                height: 32
                                radius: 16
                                color: ri.on ? M3.secondaryContainer : (riArea.containsMouse ? M3.alpha(M3.ink, 0.08) : "transparent")
                                Behavior on width { NumberAnimation { duration: M3.d(260); easing.type: M3.springy } }
                                Behavior on color { ColorAnimation { duration: 140 } }
                            }
                            Image {   // a shell's own tab (serpantinum) shows that shell's logo
                                visible: source != ""
                                anchors.horizontalCenter: parent.horizontalCenter
                                y: 9
                                width: 22
                                height: 22
                                source: Cat.logoFile(ri.modelData.id) ? "logos/" + Cat.logoFile(ri.modelData.id) : ""
                                sourceSize.width: 44
                                sourceSize.height: 44
                                fillMode: Image.PreserveAspectFit
                                opacity: ri.on ? 1 : 0.75
                                layer.enabled: !!Cat.darkLogos[ri.modelData.id]
                                layer.effect: MultiEffect { brightness: 0.85 }   // black mark -> light, like the icons
                            }
                            Icon {
                                visible: !Cat.logoFile(ri.modelData.id)
                                anchors.horizontalCenter: parent.horizontalCenter
                                y: 8
                                name: ri.modelData.icon
                                size: 22
                                color: ri.on ? M3.inkSecondaryC : M3.inkDim
                            }
                            T {
                                anchors.horizontalCenter: parent.horizontalCenter
                                y: 38
                                text: ri.modelData.name
                                font.pixelSize: 11
                                font.weight: ri.on ? Font.DemiBold : Font.Normal
                                color: ri.on ? M3.ink : M3.inkDim
                            }
                            MouseArea {
                                id: riArea
                                anchors.fill: parent
                                hoverEnabled: true
                                cursorShape: Qt.PointingHandCursor
                                onClicked: win.go(ri.modelData.id, "")
                            }
                        }
                    }
                }
            }
        }

        // header
        T {
            visible: !frame.vs && !win.studio
            x: frame.railW + 28
            y: 20
            transform: Translate { y: win.g.headOff }
            text: win.cur.groupName.toUpperCase()
            font.pixelSize: 11
            font.letterSpacing: 1.4
            font.weight: Font.Medium
            color: M3.primary
        }
        T {
            kind: "title"
            visible: !frame.vs && !win.studio
            x: frame.railW + 28
            y: 38
            width: tryVs.x - x - 16
            elide: Text.ElideRight
            transform: Translate { y: win.g.headOff }
            text: win.cur.name
            font.pixelSize: 30
            font.weight: Font.DemiBold
        }

        // the select screen is opt-in: one click (or F2) to try it
        Btn {
            id: tryVs
            visible: !frame.vs && !win.studio
            x: search.x - width - 10
            y: 24
            text: "Try the select-screen menu"
            variant: "outlined"
            transform: Translate { y: win.g.headOff }
            onClicked: Prefs.setVsMenu(true)
        }
        Field {
            id: search
            visible: !win.studio
            x: closeBtn.x - width - 12
            y: 22
            width: Math.min(280, Math.max(170, frame.width * 0.27))
            height: 40
            radius: 20
            placeholder: "Search settings and every option"
            transform: Translate { y: win.g.headOff }
            onTextChanged: { win.query = text; win.picked = false; }
            onAccepted: if (win.hits.length) win.pick(win.hits[0])
        }

        Rectangle {
            id: closeBtn
            visible: !win.studio
            transform: Translate { y: win.g.headOff }
            x: frame.width - width - 18
            y: 22
            width: 40
            height: 40
            radius: 20
            color: closeArea.containsMouse ? M3.alpha(M3.ink, 0.1) : "transparent"
            Icon {
                anchors.centerIn: parent
                name: "close"
                glyph: "✕"
                size: 20
                color: M3.ink
            }
            MouseArea {
                id: closeArea
                anchors.fill: parent
                hoverEnabled: true
                cursorShape: Qt.PointingHandCursor
                onClicked: win.close()
            }
        }

        // tabs of the group (hidden when it has one)
        Item {
            id: tabs
            x: frame.railW + 20
            y: 84
            width: frame.width - x - 20
            height: 44
            visible: win.curGroup.tabs.length > 1 && !frame.vs && !win.studio
            transform: Translate { y: win.g.headOff * 1.4 }

            // which tab is on: one pill slides under the labels, the underline follows it
            function sync() {
                for (let i = 0; i < tabRow.children.length; ++i) {
                    const c = tabRow.children[i];
                    if (c && c.on === true) {
                        tabPill.x = c.x + 4;
                        tabPill.width = c.width - 8;
                        underline.x = c.x + 12;
                        underline.width = c.width - 24;
                        return;
                    }
                }
            }
            Rectangle {
                id: tabPill
                y: 4
                height: parent.height - 8
                width: 0
                radius: 12 * M3.shapeK
                color: M3.alpha(M3.primary, 0.12)
                Behavior on x { NumberAnimation { duration: M3.d(320); easing.type: Easing.BezierSpline; easing.bezierCurve: M3.emph } }
                Behavior on width { NumberAnimation { duration: M3.d(320); easing.type: Easing.BezierSpline; easing.bezierCurve: M3.emph } }
            }
            Row {
                id: tabRow
                height: parent.height
                Repeater {
                    model: win.curGroup.tabs
                    Item {
                        id: ti
                        required property var modelData
                        required property int index
                        readonly property bool on: win.cur.tabIdx === index
                        width: tl.implicitWidth + 32 + (tic.visible ? 26 : 0)
                        height: tabRow.height
                        Icon {
                            id: tic
                            visible: Prefs.tabIcons && (ti.modelData.icon || "").length > 0
                            name: ti.modelData.icon || ""
                            anchors.left: parent.left
                            anchors.leftMargin: 12
                            anchors.verticalCenter: parent.verticalCenter
                            size: 16
                            scale: ti.on ? 1 : 0.9
                            Behavior on scale { NumberAnimation { duration: M3.d(220) } }
                            color: ti.on ? M3.primary : M3.inkDim
                        }
                        T {
                            id: tl
                            anchors.verticalCenter: parent.verticalCenter
                            anchors.left: tic.visible ? tic.right : parent.left
                            anchors.leftMargin: tic.visible ? 8 : 16
                            text: ti.modelData.name
                            font.pixelSize: 14
                            font.weight: Font.Medium
                            color: ti.on ? M3.primary : M3.inkDim
                        }
                        MouseArea {
                            anchors.fill: parent
                            cursorShape: Qt.PointingHandCursor
                            onClicked: win.go(win.curGroup.id, ti.modelData.id)
                        }
                        onOnChanged: if (on) tabs.sync()
                        onWidthChanged: if (on) tabs.sync()
                        // a jump straight to a later tab of another group: the Row places it after it is made
                        onXChanged: if (on) tabs.sync()
                        Component.onCompleted: if (on) tabs.sync()
                    }
                }
            }
            Rectangle {
                id: underline
                y: parent.height - 3
                height: 3
                radius: 1.5
                color: M3.primary
                Behavior on x { NumberAnimation { duration: M3.d(320); easing.type: Easing.BezierSpline; easing.bezierCurve: M3.emph } }
                Behavior on width { NumberAnimation { duration: M3.d(320); easing.type: Easing.BezierSpline; easing.bezierCurve: M3.emph } }
            }
            Rectangle {
                y: parent.height - 1
                width: parent.width
                height: 1
                color: M3.alpha(M3.outlineVariant, 0.5)
            }
        }

        // the studio bench: one flat surface, so the page reads over any wallpaper
        Rectangle {
            visible: win.studio
            x: 0
            y: 0
            width: frame.width
            height: frame.height
            color: M3.surface
        }

        // pages
        Item {
            id: pagesHolder
            x: frame.vs ? frame.vsPageX : win.studio ? 0 : frame.railW
            y: frame.vs ? 190 : win.studio ? 0 : tabs.visible ? 136 : 92
            width: frame.vs ? frame.width - x - 20 : win.studio ? frame.width : frame.width - frame.railW
            height: frame.vs ? frame.height - y - 52 : win.studio ? frame.height : frame.height - y
            clip: true
            // VS: on a section change the page glides up into place and fades in
            property real slam: 0
            NumberAnimation on slam { id: slamIn; running: false; from: 1; to: 0; duration: 420; easing.type: Easing.OutCubic }
            readonly property int gIdx: win.cur.groupIdx
            onGIdxChanged: if (frame.vs && win.visible) slamIn.restart()
            transform: [
                Translate { y: win.g.pageOff },
                Translate { x: frame.vs ? vsFront.sx : 0; y: frame.vs ? vsFront.sy + pagesHolder.slam * 36 : 0 }
            ]
            opacity: 1 - pagesHolder.slam

            Repeater {
                model: win.flat
                PageSlot {
                    id: slot
                    required property var modelData
                    required property int index
                    idx: index
                    cur: win.curIdx
                    nav: win
                    page: modelData.piece ? pieceC : modelData.page === "home" ? homeC : modelData.page === "rice" ? riceC : modelData.page === "helper" ? helperC : modelData.page === "looks" ? looksC : modelData.page === "mix" ? mixC : modelData.page === "panel" ? panelC : modelData.page === "more" ? moreC : modelData.page === "store" ? storeC : modelData.page === "yours" ? yoursC : modelData.page === "configs" ? configsC : modelData.page === "serp" ? serpC : modelData.page === "aetherbar" ? aBarC : modelData.page === "aetherdock" ? aDockC : modelData.page === "aetherdash" ? aDashC : modelData.page === "dss" ? dssBarC : modelData.page === "dsswidgets" ? dssWidgetsC : modelData.page === "dssdock" ? dssDockC : modelData.page === "dsswm" ? wmC : modelData.page === "dsskeys" ? keysC : modelData.page === "dssmon" ? monC : modelData.page === "performance" ? perfC : modelData.page === "gamemode" ? gameC : modelData.page === "menu" ? menuC : modelData.page === "winsys" ? winsysC : aboutC

                    Component { id: pieceC; PiecePage { win: win; pieceId: slot.modelData.piece; query: slot.on ? win.query : "" } }
                    Component { id: homeC; HomePage { win: win } }
                    Component { id: winsysC; WinSysPage { win: win; section: slot.modelData.section } } // Windows settings
                    Component { id: riceC; RicePage { win: win } } // Rice: the whole look, as a full-screen studio
                    Component { id: helperC; HelperPage { win: win } } // Helper (>aether <words>)
                    Component { id: looksC; LooksPage {} }
                    Component { id: mixC; MixPage { win: win } }
                    Component { id: panelC; PanelPage { win: win } }
                    Component { id: perfC; PerfPage {} }
                    Component { id: gameC; GameModePage {} } // Performance > Game mode
                    Component { id: menuC; MenuPage {} }
                    Component { id: moreC; MorePage { win: win } }
                    Component { id: storeC; StorePage { win: win } }
                    Component { id: yoursC; PiecesPage { win: win } }
                    Component { id: configsC; ConfigsPage { win: win } }
                    Component { id: aboutC; AboutPage {} }
                    Component { id: serpC; SerpPage {} }
                    Component { id: aBarC; AetherPage { win: win; section: "bar" } }
                    Component { id: aDockC; AetherPage { win: win; section: "dock" } }
                    Component { id: aDashC; AetherPage { win: win; section: "dash" } }
                    Component { id: dssBarC; DssPage { section: "bar" } }
                    Component { id: dssWidgetsC; DssPage { section: "widgets" } }
                    Component { id: dssDockC; DssPage { section: "dock" } }
                    Component { id: wmC; WmPage { section: "windows" } }
                    Component { id: keysC; WmPage { section: "keybinds" } }
                    Component { id: monC; WmPage { section: "monitors" } }
                }
            }
        }

        VsFront {
            id: vsFront
            anchors.fill: parent
            visible: frame.vs
            win: win
            fx: menuFx
            leftW: frame.vsLeftW
            px: frame.px
            running: visible && win.visible && win.phase === "idle"
            chr: vsBack.charStage
        }
        // (no overlay past the window edge any more: the generated shards and blobs it threw read as fake. VsFxOverlay
        // is kept in the folder but not loaded.)

        // the studio's way out: always in reach, whatever the page is scrolled to
        Btn {
            visible: win.studio
            z: 70
            anchors.right: parent.right
            anchors.rightMargin: 26
            anchors.top: parent.top
            anchors.topMargin: 54
            text: "Done"
            sym: "check"
            primary: true
            onClicked: win.leaveStudio()
        }

        // search results (pages and options); the open page also hides options that do not match
        Rectangle {
            visible: win.hits.length > 0 && !win.picked
            x: search.x
            y: search.y + search.height + 6
            z: 50
            width: search.width
            height: hitCol.height + 12
            radius: M3.rM
            color: M3.surfaceHighest
            border.width: 1
            border.color: M3.alpha(M3.outlineVariant, 0.6)
            Column {
                id: hitCol
                y: 6
                width: parent.width
                Repeater {
                    model: win.hits
                    Rectangle {
                        id: hit
                        required property var modelData
                        width: hitCol.width
                        height: 44
                        color: hitArea.containsMouse ? M3.alpha(M3.ink, 0.08) : "transparent"
                        Column {
                            x: 30
                            width: parent.width - 44
                            anchors.verticalCenter: parent.verticalCenter
                            T {
                                text: hit.modelData.name
                                font.pixelSize: 13
                                font.family: hit.modelData.kind === "key" ? "Cascadia Mono" : ""
                                color: hit.modelData.kind === "key" ? M3.primary : M3.ink
                                elide: Text.ElideRight
                                width: parent.width
                            }
                            T {
                                width: parent.width
                                text: hit.modelData.kind === "key" && hit.modelData.about !== "" ? hit.modelData.groupName + " - " + hit.modelData.about : hit.modelData.groupName
                                font.pixelSize: 11
                                color: M3.inkDim
                                elide: Text.ElideRight
                            }
                        }
                        // an option, rather than a page: its key in mono, the part it lives in under it
                        Icon {
                            visible: hit.modelData.kind === "key"
                            anchors.left: parent.left
                            anchors.leftMargin: 14
                            anchors.verticalCenter: parent.verticalCenter
                            name: "tune"
                            glyph: "›"
                            size: 15
                            color: M3.primary
                        }
                        MouseArea {
                            id: hitArea
                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onClicked: win.pick(hit.modelData)
                        }
                    }
                }
            }
        }

        // resize from the bottom-right corner (no system frame)
        MouseArea {
            x: frame.width - 16
            y: frame.height - 16
            width: 16
            height: 16
            z: 100
            cursorShape: Qt.SizeFDiagCursor
            onPressed: frame.Window.window.startSystemResize(Qt.BottomEdge | Qt.RightEdge)
        }
    }
}
