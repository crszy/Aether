// Aether radial menu - the window (AGPL-3.0-or-later, part of the Aether shell).
// A still of the screen is taken first (nothing is drawn until then, so the still is the real desktop). Then, with
// the "shatter" effect, the still cracks from the mouse and falls apart into depth (assets/shaders/radial_shatter)
// while the menu flies out of the rift. "calm" dims and zooms the still instead, "off" only darkens the screen.
// How the menu itself looks is its theme (host.theme, RadialThemes.js): Aether's glass orbs or one of Kando's themes
// (Default, Clean Circle, Neon Lights, Purity, Rainbow Labels) with Kando's colour names, sizes and pointer wave.
//   point at an item (anywhere in its direction) and click, or press, drag and let go (marking, like Kando);
//   dragging past the ring onto a submenu opens it where the mouse is, so a whole path is one stroke.
//   right-click / Backspace: back (or close)   Esc: close   1-9: pick an item   an item's quick-select key picks it
// What an item opens comes out of it: the item grows into a card toward the middle of the screen as the menu goes,
// so the wallpaper picker or Task Manager opens from where it was picked.
pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Effects
import QtQuick.Shapes
import Quickshell
import Quickshell.Wayland
import qs.services
import "RadialData.js" as RD

PanelWindow {
    id: win

    required property var host
    signal finished

    readonly property string effect: WinSettings.radialEffect
    readonly property bool wantCapture: effect === "shatter" || effect === "calm"
    // what plays: a shatter needs the still; without one it falls back to calm
    property string mode: "off"
    property bool ready: false
    property bool closing: false
    property var pending: []

    // ---- the theme ----
    readonly property var th: host.theme
    readonly property string style: th.style
    readonly property bool orb: style === "orb"
    readonly property real zoom: host.zoom
    readonly property bool anim: host.animations
    function col(name: string, def: color): color {
        const c = th.c ? th.c[name] : undefined;
        return c !== undefined ? c : def;
    }
    function hue(a: real, l: real, alpha: real): color { return Qt.hsla(((a % 360) + 360) % 360 / 360, 0.5, l, alpha); }

    readonly property color accent: AetherStyle.primary
    readonly property color accent2: AetherStyle.tertiary
    readonly property color glass: Qt.rgba(AetherStyle.surface.r, AetherStyle.surface.g, AetherStyle.surface.b, 0.72)
    // the theme's colours under one set of names
    readonly property color ink: orb ? AetherStyle.textMain
        : style === "neon" ? "white"
        : style === "labels" ? col("label-color", "#ddd")
        : col("text-color", "#222")
    readonly property color hi: orb ? accent
        : style === "disc" ? col("hover-color", "#ffc8c8")
        : style === "clean" ? col("action-icon-color", "#ffc8e1")
        : style === "neon" ? col("glow-color", "#ff8cd2")
        : style === "purity" ? col("sector-color-action", "#c676ff")
        : hue(hoverAngle, 0.6, 1)
    readonly property color plate: orb ? glass
        : style === "disc" || style === "clean" ? col("background-color", "white")
        : style === "purity" ? col("ring-color", "#dd0d0d0d")
        : style === "labels" ? col("label-background-color", "#333")
        : Qt.rgba(0, 0, 0, 0.55)
    readonly property color conn: orb ? accent
        : style === "disc" ? col("hover-color", "#ffc8c8")
        : style === "clean" ? col("background-color", "white")
        : style === "neon" ? col("connector-color", "#ffc8ff")
        : style === "labels" ? hue(hoverAngle, 0.6, 1)
        : col("wedge-color", "#8000ff")

    property real fx: 0      // 0..1 the opening effect
    property real time: 0    // seconds, for everything that idles (rings, pulses, floating orbs)
    property real mx: host.cx
    property real my: host.cy
    property bool dragging: false
    property bool pressing: false
    property bool markedIn: false   // this press already carried the stroke into a submenu
    property real pa: 0             // the angle the mouse points at, from the centre

    // the menu levels: { node, x, y, back } - back is the angle toward the parent (null at the root)
    property var stack: []
    property var level: null
    readonly property var items: level ? level.node.children : []
    readonly property var angles: level ? RD.layout(items, level.back) : []
    // how far the items sit: Aether's ring grows with the count; Kando's themes keep their distance, at least
    // 10px a sibling, as Kando does
    readonly property real ring: orb ? Math.max(118, Math.min(190, items.length * 19))
        : style === "purity" ? th.distance
        : Math.max(th.distance, 10 * items.length)
    readonly property real childSize: orb ? 58 : th.child
    property int hover: -1   // index, -1 the centre, -2 back
    readonly property real hoverAngle: hover >= 0 ? (angles[hover] ?? 0) : hover === -2 && level && level.back !== null ? level.back : pa
    readonly property real span: 360 / Math.max(1, items.length + (level && level.back !== null ? 1 : 0))
    readonly property real reach: (ring + childSize * 0.9 + (style === "labels" ? 160 : 40)) * zoom

    // the picked item leaving as a card: { x, y, node, size, color }, and its progress
    property var launch: null
    property int launchIndex: -1
    property real lp: 0
    // a submenu opening: a ring bursts from where it opens
    property real burst: 1
    property point burstAt: Qt.point(0, 0)

    // one of the menu's own panels (tasks, walls, media, power) - what an item shows here instead of opening an app.
    // It comes out of the item and stays: the menu waits behind it, Esc / right-click / its x go back to the ring.
    property string panel: ""
    property var panelFrom: null      // { x, y, node, size, color } of the item it came out of
    property real pp: 0               // 0..1 how far it is open
    readonly property real ppc: Math.max(0, Math.min(1, pp))
    property string panelQuery: ""    // typed while it is open: the panels filter by it
    readonly property color panelColor: panelFrom ? panelFrom.color : accent
    property var afterClose: null          // something to do once the menu is gone (the Power panel)
    readonly property var panelNames: ({ tasks: "Tasks", walls: "Wallpapers", media: "Media", power: "Power" })

    screen: host.screen
    color: "transparent"
    anchors { top: true; left: true; right: true; bottom: true }
    exclusionMode: ExclusionMode.Ignore
    WlrLayershell.layer: WlrLayer.Overlay
    WlrLayershell.namespace: "aether-radial"
    WlrLayershell.keyboardFocus: WlrKeyboardFocus.Exclusive

    Component.onCompleted: {
        level = { node: host.menu.root, x: 0, y: 0, back: null };
        level = { node: host.menu.root, x: clampX(host.cx), y: clampY(host.cy), back: null };
        if (!wantCapture || !host.shotUrl)
            start();
        else
            fallback.start();
    }

    // the screen's size, not the window's: the window may not be laid out yet when the menu is placed
    function clampX(x: real): real { return Math.max(reach + 20, Math.min(host.screen.width - reach - 20, x)); }
    function clampY(y: real): real { return Math.max(reach * 0.8 + 20, Math.min(host.screen.height - reach * 0.8 - 20, y)); }
    function angDiff(a: real, b: real): real { const d = Math.abs(a - b) % 360; return d > 180 ? 360 - d : d; }
    function polar(a: real, r: real): point { const t = a * Math.PI / 180; return Qt.point(Math.sin(t) * r, -Math.cos(t) * r); }
    function outCubic(p: real): real { return 1 - Math.pow(1 - Math.max(0, Math.min(1, p)), 3); }

    function start(): void {
        if (ready)
            return;
        fallback.stop();
        mode = effect === "shatter" && shot.hasContent ? "shatter" : (wantCapture && shot.hasContent ? "calm" : "off");
        ready = true;
        pieDelay.duration = mode === "shatter" ? 330 : 0;
        fxIn.start();
        pieIn.start();
        if (host.startPanel && panelNames[host.startPanel])
            openPanel(-1, null, host.startPanel);
    }

    function close(): void {
        if (closing)
            return;
        closing = true;
        fxIn.stop();
        pieIn.stop();
        outAnim.start();
    }
    function done(): void {
        const run = pending;
        const after = afterClose;
        host.shown = false;
        host.startPanel = "";
        if (run.length)
            host.run(run);
        if (after)
            Qt.callLater(after);
        win.finished();
    }
    function closeThen(fn: var): void {
        afterClose = fn;
        close();
    }

    // which panel an item's actions mean: an "aether-panel" action, or what used to open an app for it -
    // Task Manager and the wallpaper picker show here instead (so menus written before the panels get them too)
    function panelFor(actions: var): string {
        const list = actions || [];
        for (const a of list) {
            const t = a.type, d = a.data || {};
            if (t === "aether-panel")
                return String(a.panel || d.panel || "");
        }
        if (list.length !== 1)
            return "";
        const a = list[0], d = a.data || {};
        const cmd = String(a.command || d.command || "").trim().toLowerCase();
        if (a.type === "execute-command" && /^(taskmgr|taskmgr\.exe|.*\\taskmgr\.exe)$/.test(cmd))
            return "tasks";
        if (a.type === "aether-ipc" && (a.target || d.target) === "aether" && (a.function || d.function) === "walls")
            return "walls";
        return "";
    }
    function openPanel(i: int, node: var, name: string): void {
        const p = i >= 0 ? itemPos(i) : Qt.point(pie.x, pie.y);
        const size = i >= 0 ? childSize * zoom * (orb ? 1.24 : th.hoverScale) : (orb ? 92 : th.center) * zoom;
        panelFrom = {
            x: p.x, y: p.y, size: size,
            node: node || { name: panelNames[name], icon: ({ tasks: "monitoring", walls: "wallpaper", media: "music_note", power: "power_settings_new" })[name], iconTheme: "material-symbols-rounded" },
            color: i < 0 || orb ? accent : style === "labels" ? hue(angles[i], 0.8, 1) : hi
        };
        launchIndex = i;
        panelQuery = "";
        panel = name;
        hover = -1;
        panelOut.stop();
        panelIn.restart();
    }
    function closePanel(): void {
        if (!panel || panelOut.running)
            return;
        if (host.startPanel) {   // opened straight into it: nothing behind to go back to
            close();
            return;
        }
        panelIn.stop();
        panelOut.restart();
    }
    function panelGone(): void {
        panel = "";
        panelFrom = null;
        launchIndex = -1;
        panelQuery = "";
        updateHover();
    }

    function updateHover(): void {
        if (!level)
            return;
        const dx = mx - pie.x, dy = my - pie.y;
        pa = (Math.atan2(dx, -dy) * 180 / Math.PI + 360) % 360;
        if (Math.hypot(dx, dy) < host.deadZone * zoom) {
            hover = -1;
            return;
        }
        let best = -1, bd = 1e9;
        for (let i = 0; i < angles.length; i++) {
            const d = angDiff(pa, angles[i]);
            if (d < bd) { bd = d; best = i; }
        }
        if (level.back !== null && angDiff(pa, level.back) < bd)
            best = -2;
        hover = best;
    }

    function itemPos(i: int): point {
        const p = polar(angles[i], ring * zoom);
        return Qt.point(pie.x + p.x, pie.y + p.y);
    }
    function newLevel(node: var, x: real, y: real, back: var): void {
        level = { node: node, x: clampX(x), y: clampY(y), back: back };
        hover = -1;
        pie.t = 0.2;
        pieDelay.duration = 0;
        pieIn.restart();
        burstAt = Qt.point(level.x, level.y);
        if (anim)
            burstAnim.restart();
    }
    function enter(i: int, atMouse: bool): void {
        const node = items[i];
        const p = itemPos(i);
        if (atMouse)
            markedIn = true;
        stack = stack.concat([level]);
        newLevel(node, atMouse ? mx : p.x, atMouse ? my : p.y, (angles[i] + 180) % 360);
    }
    function back(): void {
        if (!stack.length) {
            close();
            return;
        }
        const up = stack[stack.length - 1];
        stack = stack.slice(0, -1);
        newLevel(up.node, up.x, up.y, up.back);
    }
    function activate(i: int): void {
        if (i === -2) { back(); return; }
        if (i < 0 || i >= items.length) return;
        const node = items[i];
        if (node.children) {
            enter(i, false);
            return;
        }
        const pn = panelFor(node.actions);
        if (pn && panelNames[pn]) {
            openPanel(i, node, pn);
            return;
        }
        pending = node.actions || [];
        if (anim) {
            const p = itemPos(i);
            launchIndex = i;
            launch = { x: p.x, y: p.y, node: node, size: childSize * zoom * (orb ? 1.24 : th.hoverScale), color: orb ? accent : style === "labels" ? hue(angles[i], 0.8, 1) : hi };
        }
        close();
    }

    Connections {
        target: win.host
        function onShownChanged(): void {
            if (!win.host.shown)
                win.close();
        }
    }

    // no still in time (capture off, or nothing came): open without one
    Timer { id: fallback; interval: 600; onTriggered: win.start() }

    NumberAnimation {
        id: fxIn
        target: win; property: "fx"; to: 1
        duration: win.mode === "shatter" ? 1150 : Math.max(160, win.host.fadeIn + 110)
        easing.type: win.mode === "shatter" ? Easing.Linear : Easing.OutCubic
    }
    SequentialAnimation {
        id: pieIn
        PauseAnimation { id: pieDelay; duration: 0 }
        NumberAnimation { target: pie; property: "t"; to: 1; duration: win.anim ? (win.orb ? 480 : 380) : 1; easing.type: Easing.OutCubic }
    }
    SequentialAnimation {
        id: outAnim
        ParallelAnimation {
            SequentialAnimation {
                NumberAnimation { target: pie; property: "t"; to: 0; duration: win.anim ? Math.max(90, win.host.fadeOut) : 1; easing.type: Easing.InCubic }
                // the shards fly back and snap together
                NumberAnimation { target: win; property: "fx"; to: 0; duration: win.mode === "shatter" ? 460 : 180; easing.type: Easing.InOutQuad }
            }
            NumberAnimation { target: win; property: "lp"; from: 0; to: 1; duration: win.launch ? 560 : 0 }
            NumberAnimation { target: win; property: "pp"; to: 0; duration: win.panel ? 300 : 0; easing.type: Easing.InCubic }
        }
        ScriptAction { script: win.done() }
    }
    // a panel coming out of its item (with a little overshoot) and going back into it
    NumberAnimation {
        id: panelIn
        target: win; property: "pp"; to: 1
        duration: win.anim ? 620 : 1
        easing.type: Easing.OutBack; easing.overshoot: 1.1
    }
    SequentialAnimation {
        id: panelOut
        NumberAnimation { target: win; property: "pp"; to: 0; duration: win.anim ? 340 : 1; easing.type: Easing.InCubic }
        ScriptAction { script: win.panelGone() }
    }
    NumberAnimation {
        id: burstAnim
        target: win; property: "burst"; from: 0; to: 1; duration: 520; easing.type: Easing.OutCubic
    }
    FrameAnimation {
        running: win.ready
        onTriggered: win.time += frameTime
    }

    // ---- the still of the screen ----
    // taken by RadialMenu just before this window opened (Screenshot falls back to a GDI copy where Windows
    // Graphics Capture refuses the monitor, which a live ScreencopyView cannot)
    Image {
        id: shot
        readonly property bool hasContent: status === Image.Ready
        anchors.fill: parent
        source: win.wantCapture && win.host.shotUrl ? win.host.shotUrl : ""
        cache: false
        asynchronous: true
        onStatusChanged: {
            if (status === Image.Ready || status === Image.Error)
                win.start();
        }
    }
    ShaderEffectSource {
        id: still
        anchors.fill: parent
        sourceItem: shot
        hideSource: true
        // shown as it is in "calm" (zoomed and dimmed); the shatter samples it instead
        visible: win.ready && win.mode === "calm"
        scale: 1 + 0.035 * win.fx
        opacity: 1
    }

    ShaderEffect {
        anchors.fill: parent
        visible: win.ready && win.mode === "shatter"
        property variant source: still
        property size size: Qt.size(width, height)
        property point cursor: Qt.point(win.host.cx, win.host.cy)
        property real progress: win.fx
        property real time: win.time
        property real cell: Math.max(90, height / 6)
        property real hole: 220
        property color accent: win.orb ? win.accent : win.hi
        property color accent2: win.orb ? win.accent2 : win.conn
        fragmentShader: Quickshell.shellPath("assets/shaders/radial_shatter.frag.qsb")
    }

    // a darkening that keeps the menu readable over anything
    Rectangle {
        anchors.fill: parent
        visible: win.ready
        color: "black"
        opacity: win.fx * (win.mode === "shatter" ? 0.0 : win.mode === "calm" ? 0.45 : 0.22)
    }
    Shape {
        anchors.fill: parent
        visible: win.ready && (win.mode === "shatter" || win.style === "purity")
        opacity: win.fx * (win.style === "purity" ? 1 : 0.55)
        ShapePath {
            strokeColor: "transparent"
            fillGradient: RadialGradient {
                centerX: pie.x; centerY: pie.y; focalX: pie.x; focalY: pie.y
                centerRadius: win.style === "purity" ? Math.max(win.width, win.height) * 0.75 : win.ring * 2.4
                focalRadius: 0
                // Purity's own background: its main colour round the menu, the secondary one at the edges
                GradientStop { position: 0.0; color: win.style === "purity" ? win.col("background-main", "transparent") : "#c0000000" }
                GradientStop { position: 1.0; color: win.style === "purity" ? win.col("background-secondary", "#d9000000") : "transparent" }
            }
            PathRectangle { x: 0; y: 0; width: win.width; height: win.height }
        }
    }

    // ---- input ----
    MouseArea {
        anchors.fill: parent
        hoverEnabled: true
        acceptedButtons: Qt.LeftButton | Qt.RightButton | Qt.MiddleButton
        onPositionChanged: m => {
            win.mx = m.x;
            win.my = m.y;
            if (win.panel)
                return;   // the ring waits behind the panel
            win.updateHover();
            if (win.dragging && win.hover >= 0 && win.items[win.hover].children
                    && Math.hypot(win.mx - pie.x, win.my - pie.y) > (win.ring + 30) * win.zoom)
                win.enter(win.hover, true);   // marking: the stroke carries on into the submenu
        }
        onPressed: m => {
            if (m.button === Qt.LeftButton) {
                win.dragging = true;
                win.pressing = true;
                win.markedIn = false;
            }
        }
        onReleased: m => {
            win.dragging = false;
            win.pressing = false;
            if (win.closing || !win.ready)
                return;
            if (win.panel) {   // a click beside the panel (or a right-click anywhere): back to the ring
                if (m.button === Qt.MiddleButton) win.close();
                else win.closePanel();
                return;
            }
            if (m.button === Qt.RightButton) {
                win.back();
                return;
            }
            if (m.button === Qt.MiddleButton) {
                win.close();
                return;
            }
            win.updateHover();
            if (win.hover === -1 && win.markedIn)
                return;   // let go right where a stroke opened a submenu: it stays open
            if (win.hover === -1)
                win.back();   // the centre: up a level, or close at the top
            else
                win.activate(win.hover);
        }
    }

    Item {
        anchors.fill: parent
        focus: true
        Keys.onPressed: e => {
            if (win.closing)
                return;
            if (win.panel) {
                // Esc: back to the ring; typing filters what the panel shows
                if (e.key === Qt.Key_Escape) {
                    if (win.panelQuery) win.panelQuery = "";
                    else win.closePanel();
                } else if (e.key === Qt.Key_Backspace) {
                    if (win.panelQuery) win.panelQuery = win.panelQuery.slice(0, -1);
                    else win.closePanel();
                } else if (e.text && e.text.charCodeAt(0) >= 32 && !(e.modifiers & (Qt.ControlModifier | Qt.AltModifier))) {
                    win.panelQuery += e.text;
                }
                e.accepted = true;
                return;
            }
            if (e.key === Qt.Key_Escape) win.close();
            else if (e.key === Qt.Key_Backspace) win.back();
            else if ((e.key === Qt.Key_Return || e.key === Qt.Key_Enter) && win.hover !== -1) win.activate(win.hover);
            else if (e.key >= Qt.Key_1 && e.key <= Qt.Key_9) win.activate(e.key - Qt.Key_1);
            else if (e.text) {
                const k = e.text.toLowerCase();
                const i = win.items.findIndex(it => it.key && it.key === k);
                if (i >= 0) win.activate(i);
            }
            e.accepted = true;
        }
    }

    // ---- the trail: where each open submenu came from, as Kando draws its parents ----
    Shape {
        anchors.fill: parent
        visible: win.ready && win.stack.length > 0
        opacity: Math.min(1, pie.t * 1.4) * (1 - win.ppc)
        preferredRendererType: Shape.CurveRenderer
        ShapePath {
            strokeColor: Qt.rgba(win.conn.r, win.conn.g, win.conn.b, win.orb ? 0.45 : 0.8)
            strokeWidth: (win.orb ? 2 : Math.max(2, (win.th.connector || 6) * 0.6)) * win.zoom
            fillColor: "transparent"
            capStyle: ShapePath.RoundCap
            joinStyle: ShapePath.RoundJoin
            PathPolyline { path: win.stack.map(l => Qt.point(l.x, l.y)).concat([Qt.point(pie.x, pie.y)]) }
        }
    }
    Repeater {
        model: win.ready ? win.stack.length : 0
        delegate: Rectangle {
            required property int index
            readonly property var lv: win.stack[index]
            readonly property real s: (win.orb ? 26 : Math.max(18, win.childSize * 0.5)) * win.zoom
            x: lv.x - s / 2; y: lv.y - s / 2
            width: s; height: s; radius: s / 2
            color: win.style === "neon" ? "transparent" : win.plate
            border.width: win.style === "neon" ? 2 : 1
            border.color: win.style === "neon" ? win.hi : Qt.rgba(1, 1, 1, 0.25)
            opacity: 0.85 * (1 - win.ppc)
            RadialIcon {
                anchors.centerIn: parent
                node: parent.lv.node
                size: parent.s * 0.55
                tint: win.orb ? AetherStyle.textSub : win.style === "clean" ? win.col("submenu-icon-color", "#333") : win.ink
            }
        }
    }

    // a submenu opening: a ring bursts out from its centre
    Rectangle {
        visible: win.burst < 1 && win.ready
        readonly property real r: (win.orb ? 46 : win.th.center / 2) * win.zoom + win.burst * win.ring * 1.25 * win.zoom
        x: win.burstAt.x - r; y: win.burstAt.y - r
        width: r * 2; height: r * 2; radius: r
        color: "transparent"
        border.width: 3 * (1 - win.burst) + 1
        border.color: win.hi
        opacity: (1 - win.burst) * 0.8
    }

    // ---- the menu ----
    Item {
        id: pie
        property real t: 0
        x: win.level ? win.level.x : 0
        y: win.level ? win.level.y : 0
        Behavior on x { enabled: win.ready && win.anim; NumberAnimation { duration: 280; easing.type: Easing.OutCubic } }
        Behavior on y { enabled: win.ready && win.anim; NumberAnimation { duration: 280; easing.type: Easing.OutCubic } }
        visible: win.ready
        opacity: Math.min(1, t * 2) * (1 - win.ppc)
        scale: win.zoom * (1 - 0.3 * win.ppc)

        // tilts toward the mouse, with perspective: the near side swells, the far side falls away
        readonly property real tilt: !win.host.pointerFx ? 0 : win.orb ? 14 : 7
        readonly property real tx: Math.max(-1, Math.min(1, (win.mx - x) / (win.ring * 2 * win.zoom)))
        readonly property real ty: Math.max(-1, Math.min(1, (win.my - y) / (win.ring * 2 * win.zoom)))
        transform: [
            Rotation { axis { x: 0; y: 1; z: 0 } angle: pie.tx * pie.tilt; distanceToPlane: 900 },
            Rotation { axis { x: 1; y: 0; z: 0 } angle: -pie.ty * pie.tilt; distanceToPlane: 900 }
        ]

        // the selection wedge, out from the centre over the screen (Kando's drawSelectionWedges)
        Item {
            visible: !win.orb && win.th.wedges && win.style !== "purity" && win.hover !== -1 && !win.closing
            opacity: Math.min(1, pie.t * 1.5)
            Shape {
                id: wedges
                preferredRendererType: Shape.CurveRenderer
                property real at: win.hoverAngle
                Behavior on at { enabled: win.anim; RotationAnimation { duration: 160; direction: RotationAnimation.Shortest; easing.type: Easing.OutCubic } }
                readonly property real r0: win.th.center * 0.5
                readonly property real r1: win.ring * 3.2
                readonly property real mid: (r0 + r1) / 2
                // the rest of the circle, darker
                ShapePath {
                    fillColor: "transparent"
                    strokeColor: win.style === "disc" ? win.col("wedge-color", "#33000000") : "transparent"
                    strokeWidth: wedges.r1 - wedges.r0
                    capStyle: ShapePath.FlatCap
                    PathAngleArc {
                        centerX: 0; centerY: 0; radiusX: wedges.mid; radiusY: wedges.mid
                        startAngle: wedges.at - 90 + win.span / 2
                        sweepAngle: 360 - win.span
                    }
                }
                // the pointed-at sector
                ShapePath {
                    fillColor: "transparent"
                    strokeColor: win.style === "disc" ? win.col("wedge-highlight-color", "#1a000000") : win.col("wedge-color", "#1aff8cd2")
                    strokeWidth: wedges.r1 - wedges.r0
                    capStyle: ShapePath.FlatCap
                    PathAngleArc {
                        centerX: 0; centerY: 0; radiusX: wedges.mid; radiusY: wedges.mid
                        startAngle: wedges.at - 90 - win.span / 2
                        sweepAngle: win.span
                    }
                }
            }
            // the lines between the sectors (Kando's drawWedgeSeparators)
            Repeater {
                model: win.th.separators ? win.angles.length + (win.level && win.level.back !== null ? 1 : 0) : 0
                delegate: Rectangle {
                            id: nsep
                    required property int index
                    readonly property var all: win.level && win.level.back !== null ? win.angles.concat([win.level.back]).sort((a, b) => a - b) : win.angles.slice().sort((a, b) => a - b)
                    readonly property real a: { const n = all.length, a0 = all[index], a1 = all[(index + 1) % n] + (index + 1 === n ? 360 : 0); return (a0 + a1) / 2; }
                    readonly property real r0: win.th.center * 0.5
                    width: 1.5
                    height: win.ring * 3
                    x: -0.75
                    y: -height - r0
                    // turned round the menu's centre, below the line's foot
                    transform: Rotation { origin.x: 0.75; origin.y: nsep.height + nsep.r0; angle: nsep.a }
                    gradient: Gradient {
                        GradientStop { position: 0; color: "transparent" }
                        GradientStop { position: 1; color: win.col("separator-color", "#33ffffff") }
                    }
                }
            }
        }

        Item {
            id: layerBox
            readonly property real half: win.reach / win.zoom + 40
            x: -half; y: -half; width: half * 2; height: half * 2
            layer.enabled: true
            layer.effect: MultiEffect {
                shadowEnabled: win.style !== "neon"
                shadowBlur: win.orb ? 0.9 : 0.6
                shadowVerticalOffset: win.orb ? 12 : 4
                shadowHorizontalOffset: win.orb ? 0 : 2
                shadowColor: win.orb ? "#d0000000" : "#80000000"
            }

            Item {
                id: c
                x: layerBox.half; y: layerBox.half

                // ---------- Aether: the plate, a glass disc under the ring ----------
                Rectangle {
                    visible: win.orb
                    readonly property real r: win.ring + 52
                    x: -r; y: -r; width: r * 2; height: r * 2; radius: r
                    color: Qt.rgba(win.glass.r, win.glass.g, win.glass.b, 0.38)
                    border.width: 1
                    border.color: Qt.rgba(1, 1, 1, 0.08)
                    scale: 0.6 + 0.4 * pie.t
                }
                Rectangle {
                    visible: win.orb
                    readonly property real r: win.ring
                    x: -r; y: -r; width: r * 2; height: r * 2; radius: r
                    color: "transparent"
                    border.width: 1.5
                    border.color: Qt.rgba(win.accent.r, win.accent.g, win.accent.b, 0.28 + 0.1 * Math.sin(win.time * 2))
                    scale: pie.t
                }
                // the arc of the pointed-at item
                Shape {
                    id: wedge
                    visible: win.orb && win.hover !== -1
                    preferredRendererType: Shape.CurveRenderer
                    property real at: win.hoverAngle
                    Behavior on at { RotationAnimation { duration: 120; direction: RotationAnimation.Shortest } }
                    ShapePath {
                        fillColor: "transparent"
                        strokeColor: Qt.rgba(win.accent.r, win.accent.g, win.accent.b, 0.22)
                        strokeWidth: 76
                        capStyle: ShapePath.FlatCap
                        PathAngleArc {
                            centerX: 0; centerY: 0
                            radiusX: win.ring; radiusY: win.ring
                            startAngle: wedge.at - 90 - Math.min(90, win.span) / 2
                            sweepAngle: Math.min(90, win.span)
                        }
                    }
                }

                // ---------- Purity: the dark ring band, its sectors and the inner circle ----------
                Item {
                    visible: win.style === "purity"
                    scale: 0.7 + 0.3 * pie.t
                    Shape {
                        preferredRendererType: Shape.CurveRenderer
                        ShapePath {
                            fillColor: win.col("ring-color", "#dd0d0d0d")
                            strokeColor: "transparent"
                            fillRule: ShapePath.OddEvenFill
                            PathAngleArc { centerX: 0; centerY: 0; radiusX: win.th.ringOuter; radiusY: win.th.ringOuter; startAngle: 0; sweepAngle: 360 }
                            PathAngleArc { centerX: 0; centerY: 0; radiusX: win.th.ringInner; radiusY: win.th.ringInner; startAngle: 0; sweepAngle: 360 }
                        }
                    }
                    Shape {
                        id: sector
                        visible: win.hover >= 0 || win.hover === -2
                        preferredRendererType: Shape.CurveRenderer
                        property real at: win.hoverAngle
                        Behavior on at { enabled: win.anim; RotationAnimation { duration: 180; direction: RotationAnimation.Shortest; easing.type: Easing.OutCubic } }
                        readonly property bool sub: win.hover >= 0 && !!(win.items[win.hover] && win.items[win.hover].children)
                        ShapePath {
                            fillColor: "transparent"
                            strokeColor: sector.sub ? win.col("sector-color-submenu", "#d16700ed") : win.col("sector-color-action", "#d1c676ff")
                            strokeWidth: win.th.ringOuter - win.th.ringInner
                            capStyle: ShapePath.FlatCap
                            PathAngleArc {
                                centerX: 0; centerY: 0
                                radiusX: (win.th.ringOuter + win.th.ringInner) / 2; radiusY: radiusX
                                startAngle: sector.at - 90 - win.span / 2
                                sweepAngle: win.span
                            }
                        }
                    }
                    Repeater {
                        model: win.angles.length + (win.level && win.level.back !== null ? 1 : 0)
                        delegate: Rectangle {
                            id: psep
                            required property int index
                            readonly property var all: win.level && win.level.back !== null ? win.angles.concat([win.level.back]).sort((a, b) => a - b) : win.angles.slice().sort((a, b) => a - b)
                            readonly property real a: { const n = all.length, a0 = all[index], a1 = all[(index + 1) % n] + (index + 1 === n ? 360 : 0); return (a0 + a1) / 2; }
                            width: 1.5
                            height: win.th.ringOuter - win.th.ringInner
                            x: -0.75
                            y: -win.th.ringOuter
                            transformOrigin: Item.Bottom
                            transform: Rotation { origin.x: 0.75; origin.y: win.th.ringOuter; angle: psep.a }
                            color: Qt.rgba(1, 1, 1, 0.07)
                        }
                    }
                    // the wedge: a short arc on the inner circle toward the mouse
                    Shape {
                        visible: win.hover !== -1
                        preferredRendererType: Shape.CurveRenderer
                        ShapePath {
                            fillColor: "transparent"
                            strokeColor: win.col("wedge-color", "#808400ff")
                            strokeWidth: 8
                            capStyle: ShapePath.RoundCap
                            PathAngleArc {
                                centerX: 0; centerY: 0
                                radiusX: win.th.ringInner - 8; radiusY: radiusX
                                startAngle: win.pa - 90 - 22
                                sweepAngle: 44
                            }
                        }
                    }
                }

                // ---------- Neon Lights: the rings round the centre and the arrow ----------
                Item {
                    visible: win.style === "neon"
                    // the slow ring when nothing is pointed at, the fast one (twice as big) when something is
                    Repeater {
                        model: 2
                        delegate: Shape {
                            id: nring
                            required property int index
                            readonly property bool fast: index === 1
                            readonly property bool lit: fast === (win.hover !== -1)
                            readonly property real r: win.th.center / 2
                            preferredRendererType: Shape.CurveRenderer
                            opacity: lit ? 1 : 0
                            scale: (fast ? (lit ? 2 : 1.4) : (lit ? 1 : 1.5)) * (0.5 + 0.5 * pie.t)
                            Behavior on opacity { NumberAnimation { duration: 260 } }
                            Behavior on scale { NumberAnimation { duration: 320; easing.type: Easing.OutCubic } }
                            rotation: win.time * 360 / (fast ? 2 : 10)
                            ShapePath {
                                strokeColor: "transparent"
                                fillRule: ShapePath.OddEvenFill
                                fillGradient: ConicalGradient {
                                    centerX: 0; centerY: 0; angle: 0
                                    GradientStop { position: 0.0; color: win.col("glow-color", "#bfff8cd2") }
                                    GradientStop { position: 0.35; color: "transparent" }
                                    GradientStop { position: 0.5; color: Qt.rgba(win.hi.r, win.hi.g, win.hi.b, 0.6) }
                                    GradientStop { position: 0.85; color: "transparent" }
                                    GradientStop { position: 1.0; color: win.col("glow-color", "#bfff8cd2") }
                                }
                                PathAngleArc { centerX: 0; centerY: 0; radiusX: nring.r; radiusY: nring.r; startAngle: 0; sweepAngle: 360 }
                                PathAngleArc { centerX: 0; centerY: 0; radiusX: nring.r - (nring.fast ? 2 : 3); radiusY: radiusX; startAngle: 0; sweepAngle: 360 }
                            }
                        }
                    }
                    layer.enabled: true
                    layer.effect: MultiEffect {
                        blurEnabled: true
                        blur: 0.25
                        brightness: 0.15
                    }
                }
                // Clean Circle and Neon Lights: an arrow on the centre's edge that points at the item
                Item {
                    id: arrow
                    visible: (win.style === "clean" || win.style === "neon") && win.hover !== -1
                    property real at: win.dragging ? win.pa : win.hoverAngle
                    Behavior on at { enabled: win.anim; RotationAnimation { duration: 140; direction: RotationAnimation.Shortest } }
                    rotation: at
                    Shape {
                        y: -win.th.center / 2 - (win.style === "neon" ? 10 : 9)
                        scale: win.style === "neon" ? 1.6 : 1
                        preferredRendererType: Shape.CurveRenderer
                        ShapePath {
                            fillColor: win.style === "neon" ? win.hi : win.col("background-color", "white")
                            strokeColor: "transparent"
                            startX: -10; startY: 10
                            PathLine { x: 0; y: 0 }
                            PathLine { x: 10; y: 10 }
                            PathLine { x: -10; y: 10 }
                        }
                    }
                }

                // ---------- Kando's connector: from the centre to the pointed-at item ----------
                Rectangle {
                    visible: !win.orb && win.th.connector > 0 && win.hover >= 0 && win.style !== "purity"
                    readonly property real len: win.ring * (win.hover >= 0 ? 1 : 0)
                    width: win.th.connector
                    height: len
                    x: -width / 2
                    y: -len
                    radius: width / 2
                    transformOrigin: Item.Bottom
                    rotation: win.hoverAngle
                    color: win.conn
                    opacity: win.style === "neon" ? 0.9 : 1
                    Behavior on rotation { enabled: win.anim; RotationAnimation { duration: 150; direction: RotationAnimation.Shortest; easing.type: Easing.OutCubic } }
                }
                // Aether: a beam from the centre to the pointed-at item
                Item {
                    visible: win.orb && win.hover >= 0
                    rotation: win.hoverAngle
                    Rectangle {
                        width: 2
                        height: win.ring - 80
                        x: -1
                        y: -win.ring + 34
                        gradient: Gradient {
                            GradientStop { position: 0; color: "transparent" }
                            GradientStop { position: 1; color: win.accent }
                        }
                    }
                }

                // ---------- back toward the parent ----------
                Rectangle {
                    visible: win.level && win.level.back !== null
                    readonly property real s: win.orb ? 34 : Math.max(26, win.childSize * 0.6)
                    readonly property point p: win.level && win.level.back !== null ? win.polar(win.level.back, win.orb ? win.ring * 0.62 : Math.max(win.th.center * 0.5 + s, win.ring * 0.7)) : Qt.point(0, 0)
                    width: s; height: s; radius: s / 2
                    x: p.x - s / 2; y: p.y - s / 2
                    color: win.hover === -2 ? (win.orb ? win.accent : win.style === "neon" ? "transparent" : win.hi) : (win.style === "neon" ? "transparent" : win.plate)
                    border.width: win.style === "neon" ? 2 : 1
                    border.color: win.style === "neon" ? win.hi : Qt.rgba(1, 1, 1, 0.18)
                    scale: (win.hover === -2 ? 1.2 : 1) * pie.t
                    Behavior on scale { NumberAnimation { duration: 140; easing.type: Easing.OutBack } }
                    Text {
                        anchors.centerIn: parent
                        text: "undo"
                        font.family: "Material Symbols Rounded"
                        font.pixelSize: parent.s * 0.52
                        color: win.orb ? (win.hover === -2 ? AetherStyle.surface : AetherStyle.textMain) : win.ink
                    }
                }

                // ---------- the items ----------
                Repeater {
                    model: win.items.length
                    delegate: Item {
                        id: it
                        required property int index
                        readonly property var node: win.items[index]
                        readonly property bool on: win.hover === index
                        readonly property bool sub: !!(node && node.children)
                        readonly property real a: win.angles[index] ?? 0
                        // staggered: each item leaves the centre a little after the one before
                        readonly property real local: Math.max(0, Math.min(1, pie.t * 1.5 - index * 0.5 / Math.max(1, win.items.length)))
                        readonly property real ease: { const s = 1.6, u = local - 1; return 1 + (s + 1) * u * u * u + s * u * u; }
                        // Kando's wave: the pointed-at item grows, the others by how near they point to the mouse
                        readonly property real wave: {
                            if (win.hover < 0 || !win.host.pointerFx)
                                return 1;
                            if (on)
                                return win.th.hoverScale;
                            const base = win.th.waveBase !== undefined ? win.th.waveBase : win.th.hoverScale;
                            return base - Math.pow(win.angDiff(win.pa, a) / 180, win.th.wavePow) * win.th.wave;
                        }
                        // a slow float, so the orbs never sit quite still
                        readonly property real bob: win.orb && win.anim ? Math.sin(win.time * 1.6 + index * 1.3) * 2.5 : 0
                        readonly property point p: win.polar(a, win.ring * ease + (on && win.orb ? 8 : 0) + bob)
                        x: p.x; y: p.y
                        z: on ? 2 : 1
                        opacity: Math.min(1, local * 3) * (win.launchIndex === index ? 0 : 1)
                        scale: wave * (on && win.pressing ? 0.9 : 1) * (0.35 + 0.65 * ease)
                        Behavior on scale {
                            enabled: win.anim
                            NumberAnimation {
                                duration: win.orb ? 170 : (win.style === "disc" ? 250 : 200)
                                easing.type: Easing.BezierSpline
                                // Default's springy curve; the others ease
                                easing.bezierCurve: win.orb ? [0.34, 1.56, 0.64, 1, 1, 1] : win.style === "disc" ? [0.775, 1.325, 0.535, 1, 1, 1] : [0.25, 0.1, 0.25, 1, 1, 1]
                            }
                        }

                        readonly property real s: win.style === "clean" && sub ? win.th.submenu : win.childSize
                        readonly property color face: win.style === "labels" ? win.hue(a, on ? 0.9 : 0.8, 1)
                            : win.style === "disc" ? (on ? win.col("hover-color", "#ffc8c8") : win.col("background-color", "white"))
                            : win.style === "clean" ? win.col("background-color", "white")
                            : "transparent"
                        readonly property color iconTint: win.orb ? (on ? AetherStyle.surface : AetherStyle.textMain)
                            : win.style === "clean" ? (sub ? win.col("submenu-icon-color", "#333") : win.col("action-icon-color", "#ffc8e1"))
                            : win.style === "neon" ? "white"
                            : win.style === "purity" ? (on ? win.col("icon-hover-color", "white") : win.col("icon-color", "#e6ffffff"))
                            : win.style === "labels" ? win.col("icon-color", "#333")
                            : win.col("text-color", "#3c3c3c")

                        // Aether's glass orb
                        Rectangle {
                            id: orbFace
                            visible: win.orb
                            width: it.s; height: it.s; radius: it.s / 2
                            x: -it.s / 2; y: -it.s / 2
                            gradient: Gradient {
                                GradientStop { position: 0; color: it.on ? Qt.lighter(win.accent, 1.15) : Qt.rgba(1, 1, 1, 0.16) }
                                GradientStop { position: 1; color: it.on ? win.accent : win.glass }
                            }
                            border.width: 1
                            border.color: it.on ? Qt.lighter(win.accent, 1.4) : Qt.rgba(1, 1, 1, 0.2)
                            // the shine on top of the glass
                            Rectangle {
                                x: parent.width * 0.18; y: parent.height * 0.08
                                width: parent.width * 0.64; height: parent.height * 0.34
                                radius: height / 2
                                color: Qt.rgba(1, 1, 1, it.on ? 0.28 : 0.12)
                            }
                        }
                        // Kando's discs (Default, Rainbow Labels, Clean Circle's submenus)
                        Rectangle {
                            visible: win.style === "disc" || win.style === "labels" || (win.style === "clean" && it.sub)
                            width: it.s; height: it.s; radius: it.s / 2
                            x: -it.s / 2; y: -it.s / 2
                            color: it.face
                            Behavior on color { ColorAnimation { duration: 150 } }
                            border.width: win.style === "disc" ? 1 : 0
                            border.color: win.col("border-color", "#6d6d6d")
                        }
                        // grandchildren: a submenu shows where its items will be
                        Repeater {
                            model: it.sub && (win.orb || win.th.grand > 0) ? it.node.children.length : 0
                            delegate: Rectangle {
                                required property int index
                                readonly property var la: RD.layout(it.node.children, (it.a + 180) % 360)
                                readonly property real gs: win.orb ? 5 : win.th.grand * 0.6
                                readonly property point q: win.polar(la[index], win.orb ? it.s / 2 + 7 : win.th.grandDistance + (win.style === "neon" ? 6 : 0))
                                width: gs; height: gs; radius: gs / 2
                                x: q.x - gs / 2; y: q.y - gs / 2
                                color: win.orb ? (it.on ? win.accent : AetherStyle.textSub)
                                    : win.style === "neon" ? win.hi
                                    : win.style === "labels" ? win.hue(it.a, 0.6, 1)
                                    : win.style === "purity" ? win.col("icon-color", "white")
                                    : win.col("background-color", "white")
                                border.width: win.style === "disc" ? 1 : 0
                                border.color: win.col("border-color", "#6d6d6d")
                            }
                        }
                        // the icon (Neon Lights' glows)
                        RadialIcon {
                            id: icon
                            anchors.centerIn: parent
                            node: it.node
                            size: win.orb ? 26 : win.style === "clean" && !it.sub ? it.s * 0.75 : win.style === "purity" ? it.s * 0.7 : it.s * 0.55
                            tint: it.iconTint
                            layer.enabled: win.style === "neon" || (win.style === "clean" && !it.sub)
                            layer.effect: MultiEffect {
                                shadowEnabled: true
                                shadowBlur: win.style === "neon" ? 1 : 0.5
                                shadowScale: win.style === "neon" ? 1.15 : 1
                                shadowColor: win.style === "neon" ? win.hi : "#99000000"
                                shadowVerticalOffset: win.style === "neon" ? 0 : 2
                                blurMax: win.style === "neon" ? 24 : 12
                            }
                        }
                        // Rainbow Labels: a pill with the name beside each item, on the outer side
                        Rectangle {
                            id: pill
                            visible: win.style === "labels"
                            readonly property real side: win.angDiff(it.a, 0) < 12 ? 0 : win.angDiff(it.a, 180) < 12 ? 0 : (it.a < 180 ? 1 : -1)
                            readonly property real vert: side !== 0 ? 0 : (win.angDiff(it.a, 0) < 12 ? -1 : 1)
                            width: Math.min(160, lbl.implicitWidth + 22)
                            height: 26
                            radius: 13
                            x: side > 0 ? it.s / 2 + 6 : side < 0 ? -it.s / 2 - 6 - width : -width / 2
                            y: vert < 0 ? -it.s / 2 - 6 - height : vert > 0 ? it.s / 2 + 6 : -height / 2
                            color: win.col("label-background-color", "#333")
                            border.width: 2
                            border.color: it.on ? "white" : win.hue(it.a, 0.6, 1)
                            Text {
                                id: lbl
                                anchors.centerIn: parent
                                width: Math.min(implicitWidth, 138)
                                elide: Text.ElideRight
                                text: it.node ? it.node.name : ""
                                font.pixelSize: 12
                                font.weight: Font.DemiBold
                                color: win.col("label-color", "#ddd")
                            }
                        }
                        // number hint
                        Text {
                            visible: it.index < 9 && win.style !== "labels"
                            text: it.index + 1
                            x: it.s * 0.38; y: -it.s * 0.6
                            font.pixelSize: 10
                            font.bold: true
                            color: win.orb ? AetherStyle.textSub : win.ink
                            opacity: (win.orb ? 0.7 : 0.55) * it.ease
                        }
                    }
                }

                // ---------- the centre: what is pointed at, or the menu's name ----------
                Item {
                    id: core
                    readonly property var shown: win.hover >= 0 ? win.items[win.hover] : win.level ? win.level.node : null
                    readonly property real s: win.orb ? 92 : win.style === "purity" ? (win.th.ringInner - 12) * 2 : win.th.center
                    readonly property bool named: win.hover !== -1 && win.th.centerText
                    scale: (0.4 + 0.6 * pie.t) * (win.style === "disc" && win.hover >= 0 ? 1.1 : 1) * (win.pressing && win.hover === -1 ? 0.9 : 1)
                    Behavior on scale { enabled: win.anim && pie.t >= 1; NumberAnimation { duration: 200; easing.type: Easing.OutBack } }

                    Rectangle {
                        visible: win.style !== "neon"
                        width: core.s; height: core.s; radius: core.s / 2
                        x: -core.s / 2; y: -core.s / 2
                        color: win.orb ? win.glass
                            : win.style === "purity" ? win.col("background-secondary", "#d9000000")
                            : win.style === "labels" ? win.col("label-background-color", "#333")
                            : win.style === "disc" && win.hover === -1 && win.dragging ? win.col("hover-color", "#ffc8c8")
                            : win.col("background-color", "white")
                        border.width: win.orb ? 2 : win.style === "purity" ? 2 : 0
                        border.color: win.orb ? Qt.rgba(win.accent.r, win.accent.g, win.accent.b, 0.55 + 0.25 * Math.sin(win.time * 3))
                            : win.col("inner-circle", "#66ffffff")
                    }
                    Column {
                        anchors.centerIn: parent
                        spacing: 2
                        RadialIcon {
                            anchors.horizontalCenter: parent.horizontalCenter
                            visible: win.orb || !core.named
                            node: core.shown
                            size: win.orb ? 24 : core.s * (win.style === "neon" ? 0.42 : 0.38)
                            tint: win.orb ? win.accent : win.style === "clean" ? win.col("submenu-icon-color", "#333") : win.style === "labels" ? win.col("label-color", "#ddd") : win.ink
                            layer.enabled: win.style === "neon"
                            layer.effect: MultiEffect {
                                shadowEnabled: true
                                shadowBlur: 1
                                shadowScale: 1.15
                                shadowColor: win.hi
                                shadowVerticalOffset: 0
                                blurMax: 24
                            }
                        }
                        Text {
                            anchors.horizontalCenter: parent.horizontalCenter
                            visible: win.orb || core.named
                            width: core.s - (win.orb ? 12 : 16)
                            horizontalAlignment: Text.AlignHCenter
                            wrapMode: win.orb ? Text.NoWrap : Text.WordWrap
                            maximumLineCount: win.orb ? 1 : 3
                            elide: Text.ElideRight
                            text: win.hover === -2 ? "Back" : (core.shown ? core.shown.name : "")
                            font.pixelSize: win.orb ? 11 : 14
                            font.weight: Font.DemiBold
                            color: win.orb ? AetherStyle.textMain : win.ink
                        }
                    }
                }
            }
        }
    }

    // ---- what was picked, coming out of the menu ----
    // the item swells into a card that flies to the middle of the screen and opens there, as the menu goes
    Item {
        id: card
        visible: win.launch !== null && win.lp > 0
        readonly property real e: win.outCubic(win.lp / 0.7)
        readonly property real s0: win.launch ? win.launch.size : 0
        readonly property real w1: Math.min(620, win.width * 0.36)
        readonly property real h1: Math.min(400, win.height * 0.38)
        readonly property real cw: s0 + (w1 - s0) * e
        readonly property real ch: s0 + (h1 - s0) * e
        x: (win.launch ? win.launch.x + (win.width / 2 - win.launch.x) * e : 0) - cw / 2
        y: (win.launch ? win.launch.y + (win.height / 2 - win.launch.y) * e : 0) - ch / 2
        width: cw; height: ch
        opacity: win.lp < 0.62 ? 1 : Math.max(0, 1 - (win.lp - 0.62) / 0.38)
        scale: 1 + 0.06 * Math.max(0, win.lp - 0.62) / 0.38

        layer.enabled: visible
        layer.effect: MultiEffect {
            shadowEnabled: true
            shadowBlur: 1
            shadowColor: "#b0000000"
            shadowVerticalOffset: 14
        }
        Rectangle {
            anchors.fill: parent
            radius: card.s0 / 2 + (24 - card.s0 / 2) * card.e
            color: Qt.rgba(AetherStyle.surface.r, AetherStyle.surface.g, AetherStyle.surface.b, 0.55 + 0.35 * card.e)
            border.width: 1.5
            border.color: win.launch ? win.launch.color : "white"
            gradient: Gradient {
                GradientStop { position: 0; color: win.launch ? Qt.rgba(win.launch.color.r, win.launch.color.g, win.launch.color.b, 0.55 * (1 - card.e * 0.6)) : "transparent" }
                GradientStop { position: 1; color: Qt.rgba(AetherStyle.surface.r, AetherStyle.surface.g, AetherStyle.surface.b, 0.85) }
            }
        }
        Column {
            anchors.centerIn: parent
            spacing: 10
            RadialIcon {
                anchors.horizontalCenter: parent.horizontalCenter
                node: win.launch ? win.launch.node : null
                size: 26 + 34 * card.e
                tint: win.launch ? win.launch.color : AetherStyle.textMain
            }
            Text {
                anchors.horizontalCenter: parent.horizontalCenter
                text: win.launch ? win.launch.node.name : ""
                opacity: Math.max(0, card.e * 1.6 - 0.6)
                font.pixelSize: 18
                font.weight: Font.DemiBold
                color: AetherStyle.textMain
            }
        }
    }
    // a ring where the item was picked
    Rectangle {
        visible: win.launch !== null && win.lp > 0 && win.lp < 0.6
        readonly property real r: (win.launch ? win.launch.size / 2 : 0) + win.lp * 160
        x: (win.launch ? win.launch.x : 0) - r; y: (win.launch ? win.launch.y : 0) - r
        width: r * 2; height: r * 2; radius: r
        color: "transparent"
        border.width: 2
        border.color: win.launch ? win.launch.color : "white"
        opacity: 1 - win.lp / 0.6
    }

    // ---- the menu's own panels ----
    // the item grows into the panel: from its place on the ring to the middle of the screen, rounding from a circle into
    // a card, with the item's icon riding up into the header. Its content fades in once it is (nearly) there.
    Item {
        id: pcard
        visible: win.panel !== "" && win.pp > 0.001
        readonly property real e: win.pp
        readonly property real s0: win.panelFrom ? win.panelFrom.size : 60
        readonly property real w1: Math.min(980, win.width * 0.62)
        readonly property real h1: Math.min(660, win.height * 0.7)
        readonly property real cw: Math.max(10, s0 + (w1 - s0) * e)
        readonly property real ch: Math.max(10, s0 + (h1 - s0) * Math.min(1.04, e))
        readonly property real fromX: win.panelFrom ? win.panelFrom.x : win.width / 2
        readonly property real fromY: win.panelFrom ? win.panelFrom.y : win.height / 2
        readonly property real show: Math.max(0, Math.min(1, (win.pp - 0.55) / 0.4))
        x: fromX + (win.width / 2 - fromX) * win.ppc - cw / 2
        y: fromY + (win.height / 2 - fromY) * win.ppc - ch / 2
        width: cw; height: ch

        // the glow it leaves behind on the way
        Rectangle {
            anchors.centerIn: parent
            width: parent.width + 60; height: parent.height + 60
            radius: 50
            color: "transparent"
            border.width: 26
            border.color: Qt.rgba(win.panelColor.r, win.panelColor.g, win.panelColor.b, 0.10 * (1 - pcard.show * 0.6))
        }
        Rectangle {
            id: pbg
            anchors.fill: parent
            radius: Math.min(pcard.s0 / 2 + (28 - pcard.s0 / 2) * win.ppc, Math.min(width, height) / 2)
            color: Qt.rgba(AetherStyle.surface.r, AetherStyle.surface.g, AetherStyle.surface.b, 0.78 + 0.14 * win.ppc)
            border.width: 1.5
            border.color: Qt.rgba(win.panelColor.r, win.panelColor.g, win.panelColor.b, 0.55)
            gradient: Gradient {
                GradientStop { position: 0; color: Qt.rgba(win.panelColor.r, win.panelColor.g, win.panelColor.b, 0.30 * (1 - win.ppc * 0.7)) }
                GradientStop { position: 0.35; color: Qt.rgba(AetherStyle.surface.r, AetherStyle.surface.g, AetherStyle.surface.b, 0.9) }
                GradientStop { position: 1; color: Qt.rgba(AetherStyle.surface.r, AetherStyle.surface.g, AetherStyle.surface.b, 0.94) }
            }
            layer.enabled: pcard.visible
            layer.effect: MultiEffect {
                shadowEnabled: true
                shadowBlur: 1
                shadowColor: "#c0000000"
                shadowVerticalOffset: 18
            }
        }
        // clicks on the panel stay on the panel (beside it, they go back to the ring)
        MouseArea {
            anchors.fill: parent
            acceptedButtons: Qt.LeftButton | Qt.RightButton
            onClicked: m => { if (m.button === Qt.RightButton) win.closePanel(); }
            onWheel: w => w.accepted = true
        }

        // header: the item's icon (flown up from the middle), its name, what you typed, close
        RadialIcon {
            id: picon
            node: win.panelFrom ? win.panelFrom.node : null
            size: 26 + 8 * pcard.show + 20 * (1 - win.ppc)
            tint: win.panelColor
            x: (pcard.width - size) / 2 + (22 - (pcard.width - size) / 2) * pcard.show
            y: (pcard.height - size) / 2 + (20 - (pcard.height - size) / 2) * pcard.show
        }
        Text {
            x: 22 + picon.size + 12
            y: 20 + (picon.size - height) / 2
            opacity: pcard.show
            text: win.panelFrom ? (win.panelNames[win.panel] || win.panelFrom.node.name) : ""
            font.pixelSize: 22
            font.weight: Font.Bold
            color: AetherStyle.textMain
        }
        Rectangle {
            id: qpill
            anchors { right: pclose.left; rightMargin: 10; verticalCenter: pclose.verticalCenter }
            opacity: pcard.show
            visible: win.panel === "tasks" || win.panel === "walls"
            width: Math.min(300, Math.max(150, qtext.implicitWidth + 50))
            height: 34
            radius: 17
            color: Qt.rgba(1, 1, 1, 0.06)
            border.width: 1
            border.color: win.panelQuery ? win.panelColor : Qt.rgba(1, 1, 1, 0.12)
            Text {
                x: 12; anchors.verticalCenter: parent.verticalCenter
                text: "search"
                font.family: "Material Symbols Rounded"
                font.pixelSize: 18
                color: AetherStyle.textSub
            }
            Text {
                id: qtext
                x: 36; anchors.verticalCenter: parent.verticalCenter
                width: parent.width - 46
                elide: Text.ElideLeft
                text: win.panelQuery || "Type to filter"
                font.pixelSize: 13
                color: win.panelQuery ? AetherStyle.textMain : AetherStyle.textSub
            }
            // a caret that blinks
            Rectangle {
                visible: win.panelQuery !== "" && Math.floor(win.time * 2) % 2 === 0
                x: qtext.x + Math.min(qtext.width, qtext.implicitWidth) + 2
                anchors.verticalCenter: parent.verticalCenter
                width: 2; height: 16
                color: win.panelColor
            }
        }
        RadialBtn {
            id: pclose
            anchors { right: parent.right; top: parent.top; rightMargin: 18; topMargin: 18 }
            opacity: pcard.show
            size: 34
            sym: win.host.startPanel ? "close" : "arrow_back"
            accent: win.panelColor
            onClicked: win.closePanel()
        }

        Loader {
            id: pbody
            anchors { left: parent.left; right: parent.right; top: parent.top; bottom: parent.bottom; leftMargin: 22; rightMargin: 22; topMargin: 72; bottomMargin: 20 }
            active: win.panel !== ""
            asynchronous: false
            opacity: pcard.show
            visible: opacity > 0.01
            // the content settles in from slightly below
            transform: Translate { y: 18 * (1 - pcard.show) }
            sourceComponent: win.panel === "tasks" ? tasksC : win.panel === "walls" ? wallsC : win.panel === "media" ? mediaC : win.panel === "power" ? powerC : null
        }
    }
    Component { id: tasksC; RadialTasks { win: win } }
    Component { id: wallsC; RadialWalls { win: win } }
    Component { id: mediaC; RadialMedia { win: win } }
    Component { id: powerC; RadialPower { win: win } }
}
