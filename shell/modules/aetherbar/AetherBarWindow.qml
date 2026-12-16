// Aether shell (AGPL-3.0-or-later). One Aether bar on one screen: a Ryoku-style rail along the top, left or right
// edge with three zones (start / centre / end; top to bottom on a side bar). Used twice: the main bar
// (AetherBar.qml: `position`, `style`, start / center / end) and the side rail (AetherRail.qml: `railEdge`,
// `railStyle`, railStart / railItems / railEnd). Looks:
// "floating" (Ryoku's rail, a gap all round), "full" (edge to edge), "islands" (DarkShadowShell: a pill per zone),
// "notch" (a solid dark pill per zone, on a top bar the centre one hangs from the edge with curved ears),
// "black" (one solid dark pill, the rival side rail), "minimal" (no background, just the widgets) and "hypr" (a
// near-black strip in the wallpaper's hue with bare widgets on it, a Hyprland Waybar; HyprWidget.qml).
// Right-click an empty part of the bar for its menu (`barMenu`): Task Manager, screenshot, auto-hide, reload, close.
// With `autoHide` (main bar) it slides away until the mouse touches its edge.
pragma ComponentBehavior: Bound

import QtQuick
import Caelestia.Config
import QtQuick.Effects
import QtQuick.Shapes
import Quickshell
import Quickshell.Wayland
import Quickshell.Windows as Win
import qs.services
import qs.components.effects

PanelWindow {
    id: bar

    required property ShellScreen modelData
    property string edge: "top"                      // top | left | right
    property string look: "floating"
    property real thick: 38                          // the bar's height (its width on a side bar)
    property real barGap: 8
    property var zoneNames: ["start", "center", "end"]
    property bool reserveOn: true
    property bool hides: false                       // auto-hide
    property string ns: "aether-bar"
    property bool moving: false                      // on its way to another edge: out of sight until it is there

    readonly property var cfg: AetherBarConfig
    readonly property bool vertical: edge === "left" || edge === "right"
    readonly property bool full: look === "full"
    readonly property bool islands: look === "islands"
    readonly property bool notch: look === "notch"
    readonly property bool black: look === "black"
    readonly property bool minimal: look === "minimal"
    readonly property bool hypr: look === "hypr"
    readonly property color hyprFill: AetherStyle.surface.hslLightness < 0.5
        ? Qt.hsla(AetherStyle.surface.hslHue, AetherStyle.surface.hslSaturation, Math.min(0.065, AetherStyle.surface.hslLightness), 1) : AetherStyle.surface
    readonly property real endPad: hypr ? 16 : each ? pad : vertical ? 6 : 4     // from the bar's ends to its first widget
    readonly property bool pills: islands || notch
    // Islands with `islandEach`: every widget is its own island with real space between them (else one per group)
    readonly property bool each: islands && AetherBarConfig.islandEach
    // notch / black pills are solid black on a dark theme (the surface colour on a light one, so the text still reads)
    readonly property color notchFill: AetherStyle.surface.hslLightness < 0.5 ? "#000000" : AetherStyle.surface
    readonly property real gap: full ? 0 : barGap
    readonly property real pad: 7                    // an island's room either side of its widget
    // `frost` (the main bar's own switch) or the shell-wide Liquid Glass
    readonly property bool frost: ns === "aether-bar" && AetherBarConfig.frost
    readonly property bool glassOn: (frost || (WinSettings.glass === "liquid" && !WinSettings.distroMode && !hypr)) && !black && !notch
    // the bar's material, which its panels (BarPopout) share so that they look cut from one piece
    readonly property color fill: hypr ? hyprFill : black || notch ? notchFill : AetherStyle.surface
    readonly property color glassTint: frost ? Qt.alpha(hypr ? hyprFill : AetherStyle.surface, AetherBarConfig.barOpacity * 0.6)
        : Qt.alpha(AetherStyle.surface, Math.min(0.55, AetherBarConfig.barOpacity * 0.45))
    readonly property real glassBlur: frost ? AetherBarConfig.frostBlur : 0.35
    readonly property real glassRim: frost ? 0.6 : 0.9
    readonly property real glassBend: frost ? 4 : 8
    readonly property bool glow: ns === "aether-bar" && AetherBarConfig.barGlow && !notch
    // `barMotion`: what the pointer is on, along the strip (set by popLook)
    readonly property bool motion: ns === "aether-bar" && AetherBarConfig.barMotion
    property bool hovOn: false
    property real hovAt: 0
    property real hovLen: 0
    property Item hovItem: null
    property point hovPos: Qt.point(0, 0)
    // the wallpaper this screen shows, which the glass samples
    readonly property string wallSource: {
        const m = Hypr.monitorFor(modelData);
        const ws = m && m.activeWorkspace ? m.activeWorkspace.id : Hypr.activeWsId;
        const p = String((AetherBarConfig.perScreenWalls ? AetherBarConfig.screenWall(modelData.name, ws) : "") || Wallpapers.current || "");
        return p !== "" ? "file:///" + p.split("\\").join("/") : "";
    }
    // the islands' / rail's corner radius (the Notch widget's "Match the bar" colour uses it too)
    readonly property real pillR: full ? 0 : hypr ? Math.min(h / 2, AetherBarConfig.radius) : black ? h / 2 : Math.max(AetherBarConfig.radius, Math.min(h / 2, frameR - gap))
    readonly property real h: thick
    // Caelestia draws a rounded frame round the screen (Settings > Look > border): keep the bar inside it so
    // its corners never cover the frame's rounded corners. Full bars round their outer corners to match.
    readonly property real frameT: strip.Config.border.thickness
    readonly property real frameR: strip.Config.border.rounding

    // slides in from its edge on start, like Ryoku's rails
    property real shown: 0
    Component.onCompleted: shown = away || moving ? 0 : 1
    Behavior on shown { NumberAnimation { duration: bar.moving ? 120 : bar.away ? 320 : bar.hypr ? 450 : 620; easing.type: bar.away || bar.moving ? Easing.InCubic : Easing.OutCubic } }
    onMovingChanged: shown = away || tucked || moving ? 0 : 1

    // a fullscreen app has focus: slide away, and back in when it leaves
    readonly property bool away: AetherBarConfig.fsHide && Win.WindowManager.fullscreenApp
    onAwayChanged: {
        shown = away || tucked || moving ? 0 : 1;
        if (away)
            popName = "";
    }

    // auto-hide: away while the mouse is off the bar (and its menu is shut); touching the edge brings it back
    property bool tucked: false
    readonly property bool wantTucked: hides && !barHover.hovered && !barMenu.visible && popName === ""
    onWantTuckedChanged: {
        if (wantTucked) {
            tuckT.restart();
        } else {
            tuckT.stop();
            tucked = false;
            shown = away || moving ? 0 : 1;
        }
    }
    Timer {
        id: tuckT
        interval: 700
        onTriggered: {
            bar.tucked = true;
            bar.shown = 0;
        }
    }
    Item {
        id: wholeBar
        anchors.fill: parent
        HoverHandler { id: barHover }
    }
    Item {
        id: hotStrip
        x: bar.edge === "right" ? parent.width - 3 : 0
        width: bar.vertical ? 3 : parent.width
        height: bar.vertical ? parent.height : 3
    }
    mask: Region { item: bar.tucked ? hotStrip : wholeBar }

    screen: modelData
    color: "transparent"
    anchors { top: true; bottom: vertical; left: edge !== "right"; right: edge !== "left" }
    implicitHeight: h + gap + 14   // + room for the shadow
    implicitWidth: h + gap + 14
    exclusiveZone: reserveOn && !hides ? h + gap : 0
    exclusionMode: reserveOn && !hides ? ExclusionMode.Normal : ExclusionMode.Ignore
    WlrLayershell.layer: WlrLayer.Top
    WlrLayershell.namespace: ns

    component Zone: Grid {
        id: zone
        required property string name
        rows: bar.vertical ? -1 : 1
        columns: bar.vertical ? 1 : -1
        // each island reaches `pad` past its widget on both sides, so they need 2 * pad more room between them
        spacing: bar.each ? AetherBarConfig.islandGap + bar.pad * 2 : bar.hypr ? 16 : 2
        horizontalItemAlignment: Grid.AlignHCenter
        verticalItemAlignment: Grid.AlignVCenter
        Repeater {
            model: AetherBarConfig.zone(zone.name)
            BarWidget {
                id: bw
                required property string modelData
                wid: modelData
                visible: !(bar.hypr && item && item.empty === true)    // nothing in it: no double gap
                screen: bar.modelData
                barH: bar.h
                vertical: bar.vertical
                edge: bar.edge
                barLook: bar.look
                barEach: bar.each
                barRadius: bar.pillR
                barGlass: bar.glassOn
                pops: bar.popsOn
                inset: bar.gap + bar.h
                scale: bar.motion && bar.hovItem === bw ? 1.08 : 1
                Behavior on scale { NumberAnimation { duration: Tokens.anim.durations.expressiveFastSpatial; easing: Tokens.anim.expressiveFastSpatial } }
                // its own island, the bar's full thickness (the Notch widget draws its own, in the notch colour)
                Island {
                    z: -1
                    visible: bar.each && bw.wid !== "spacer" && bw.wid !== "notch" && (bar.vertical ? bw.height : bw.width) > 0
                    x: bar.vertical ? (bw.width - bar.h) / 2 : -bar.pad
                    y: bar.vertical ? -bar.pad : (bw.height - bar.h) / 2
                    width: bar.vertical ? bar.h : bw.width + bar.pad * 2
                    height: bar.vertical ? bw.height + bar.pad * 2 : bar.h
                    color: Qt.alpha(AetherStyle.surface, AetherBarConfig.barOpacity)
                }
            }
        }
    }

    component Island: Rectangle {
        id: isl
        radius: bar.pillR
        topLeftRadius: bar.full && bar.edge !== "right" ? bar.frameR : radius
        topRightRadius: bar.full && bar.edge !== "left" ? bar.frameR : radius
        bottomLeftRadius: bar.full && bar.edge === "left" ? bar.frameR : radius
        bottomRightRadius: bar.full && bar.edge === "right" ? bar.frameR : radius
        color: AetherStyle.surface
        opacity: 1
        readonly property bool glassy: bar.glassOn
        border.width: bar.full ? 0 : 1
        // a glass island gets a thin light edge (like Apple's): with a plain wallpaper behind it there is little
        // to bend, and without the edge it read as a flat grey pill
        border.color: glassy ? Qt.rgba(1, 1, 1, 0.22) : Qt.alpha(AetherStyle.outlineVar, 0.6)
        // the shadow is its own plain shape under the island (z -1), so it is blurred once - not again on every
        // frame the island's content moves (spinning cover, equaliser): that kept the GPU busy and the bar choppy
        Rectangle {
            z: -1
            anchors.fill: parent
            visible: !bar.full
            radius: parent.radius
            topLeftRadius: parent.topLeftRadius
            topRightRadius: parent.topRightRadius
            bottomLeftRadius: parent.bottomLeftRadius
            bottomRightRadius: parent.bottomRightRadius
            color: Qt.alpha(AetherStyle.surface, Math.max(parent.color.a, 0.5))
            layer.enabled: visible
            layer.effect: MultiEffect {
                shadowEnabled: true
                shadowColor: "#000000"
                shadowOpacity: 0.35
                shadowBlur: 0.6
                shadowVerticalOffset: 3
            }
        }
        // `barGlow`: the outline once more, in the accent and blurred, under the island. It does not move, so it is
        // drawn once. The bar's window reaches 14 px past the bar: enough for it.
        Rectangle {
            z: -2
            anchors.fill: parent
            anchors.margins: -2
            visible: bar.glow && !bar.full
            radius: parent.radius + 2
            color: "transparent"
            border.width: 3
            border.color: Qt.alpha(AetherStyle.primary, 0.6)
            layer.enabled: visible
            layer.effect: MultiEffect {
                blurEnabled: true
                blur: 0.7
                blurMax: 16
            }
        }
        // Liquid Glass (windows.json "glass": "liquid", Settings > Appearance) and `frost`: the wallpaper behind the island,
        // lensed and blurred, tinted with the bar colour at the bar's opacity. Drawn over the island's flat fill.
        Loader {
            anchors.fill: parent
            active: isl.glassy
            sourceComponent: LiquidGlass {
                id: glass
                Connections {    // the bar slides in from its edge: sample where it lands
                    target: bar
                    function onShownChanged() { glass.place(); }
                }
                radius: bar.full ? 0 : isl.radius
                // small islands (one per widget) need a narrower lens edge, or the whole pill is edge
                bezel: Math.min(10, Math.min(width, height) * 0.32)
                refraction: bar.glassBend
                rim: bar.glassRim
                blur: bar.glassBlur
                source: bar.wallSource
                screenSize: Qt.size(bar.modelData.width, bar.modelData.height)
                windowOrigin: Qt.point(bar.edge === "right" ? bar.modelData.width - bar.width : 0, 0)
                // windows.json "barOpacity" has to be the thing you SEE: the glass fades with it, but never so
                // far that its edge light goes (at 0.4 the glass was there yet looked like a flat fill)
                opacity: bar.frost ? 1 : Math.max(0.7, AetherBarConfig.barOpacity)
                tint: bar.glassTint
            }
        }
    }

    // The hypr look sits the same distance from every edge, like the windows beside it. Something thin (the frame's own
    // strip) may already hold part of the far edge: that part counts towards the gap. Anything wider is another bar.
    readonly property real headGap: hypr ? gap : frameT + gap
    readonly property real tailGap: {
        if (!hypr)
            return frameT + gap;
        const held = vertical ? modelData.height - height : modelData.width - width;
        return held > 0 && held < gap ? gap - held : gap;
    }

    Item {
        id: strip
        readonly property real slide: (1 - bar.shown) * (bar.h + bar.gap + 10)
        x: !bar.vertical ? bar.headGap : bar.edge === "left" ? bar.gap - slide : bar.width - bar.gap - bar.h + slide
        y: bar.vertical ? bar.headGap : bar.gap - slide
        width: bar.vertical ? bar.h : parent.width - bar.headGap - bar.tailGap
        height: bar.vertical ? parent.height - bar.headGap - bar.tailGap : bar.h
        opacity: bar.shown

        HoverHandler {
            id: stripHover
            enabled: bar.popsOn || bar.motion
            onPointChanged: if (hovered) bar.popLook(point.position)
            onHoveredChanged: if (!hovered) bar.popLook(null)
        }

        // right-click an empty part of the bar: its menu
        MouseArea {
            anchors.fill: parent
            enabled: AetherBarConfig.barMenu
            acceptedButtons: Qt.RightButton
            onClicked: m => {
                barMenu.at = Qt.point(m.x + strip.x, m.y + strip.y);
                barMenu.visible = !barMenu.visible;
            }
        }

        // one rail behind everything (floating / full / black)
        Island {
            anchors.fill: parent
            visible: !bar.pills && !bar.minimal
            color: bar.black ? bar.notchFill : Qt.alpha(bar.hypr ? bar.hyprFill : AetherStyle.surface, AetherBarConfig.barOpacity)
            border.width: bar.black || bar.full || (bar.hypr && !bar.frost) ? 0 : 1
        }
        // or a pill behind each zone (islands / notch)
        component ZonePill: Island {
            required property Item zone
            property bool on: bar.pills && !bar.each
            visible: on && (bar.vertical ? zone.height : zone.width) > 0
            x: bar.vertical ? 0 : zone.x - 4
            y: bar.vertical ? zone.y - 4 : 0
            width: bar.vertical ? strip.width : zone.width + 8
            height: bar.vertical ? zone.height + 8 : strip.height
            color: bar.notch ? bar.notchFill : Qt.alpha(AetherStyle.surface, AetherBarConfig.barOpacity)
            border.width: bar.notch ? 0 : 1
        }
        ZonePill { zone: startZone }
        ZonePill { zone: centerZone; on: (bar.islands && !bar.each) || (bar.notch && bar.vertical) }
        ZonePill { zone: endZone }

        // notch look on a top bar: the centre pill hangs from the screen's top edge, its top corners curving out into it
        Item {
            id: notchC
            visible: bar.notch && !bar.vertical && centerZone.width > 0
            readonly property real ear: 12
            x: centerZone.x - 10
            y: -strip.y
            width: centerZone.width + 20
            height: strip.y + strip.height
            // the same soft drop shadow as the pills either side (its own shape under the notch, as Island does),
            // so the notch reads as part of this bar and not a flat slab stuck to the edge
            Rectangle {
                z: -1
                anchors.fill: parent
                color: bar.notchFill
                bottomLeftRadius: Math.min(height / 2, 18)
                bottomRightRadius: Math.min(height / 2, 18)
                layer.enabled: notchC.visible
                layer.effect: MultiEffect {
                    shadowEnabled: true
                    shadowColor: "#000000"
                    shadowOpacity: 0.35
                    shadowBlur: 0.6
                    shadowVerticalOffset: 3
                }
            }
            Rectangle {
                anchors.fill: parent
                color: bar.notchFill
                bottomLeftRadius: Math.min(height / 2, 18)
                bottomRightRadius: Math.min(height / 2, 18)
            }
            Shape {
                x: -notchC.ear
                width: notchC.ear
                height: notchC.ear
                preferredRendererType: Shape.CurveRenderer
                ShapePath {
                    fillColor: bar.notchFill
                    strokeWidth: -1
                    startX: 0
                    startY: 0
                    PathLine { x: notchC.ear; y: 0 }
                    PathLine { x: notchC.ear; y: notchC.ear }
                    PathArc { x: 0; y: 0; radiusX: notchC.ear; radiusY: notchC.ear; direction: PathArc.Counterclockwise }
                }
            }
            Shape {
                x: parent.width
                width: notchC.ear
                height: notchC.ear
                preferredRendererType: Shape.CurveRenderer
                ShapePath {
                    fillColor: bar.notchFill
                    strokeWidth: -1
                    startX: 0
                    startY: 0
                    PathLine { x: notchC.ear; y: 0 }
                    PathArc { x: 0; y: notchC.ear; radiusX: notchC.ear; radiusY: notchC.ear; direction: PathArc.Counterclockwise }
                    PathLine { x: 0; y: 0 }
                }
            }
        }

        // `barMotion`: a soft pill under the widget the pointer is on, gliding from one to the next, with a glow at
        // the pointer inside it. Drawn only while the pointer is on the bar; it moves only when the pointer does.
        Rectangle {
            id: hovPill
            readonly property bool on: bar.motion && bar.hovOn && bar.hovLen > 0
            x: bar.vertical ? 4 : bar.hovAt - 6
            y: bar.vertical ? bar.hovAt - 6 : 4
            width: bar.vertical ? strip.width - 8 : bar.hovLen + 12
            height: bar.vertical ? bar.hovLen + 12 : strip.height - 8
            radius: Math.min(width, height) / 2
            color: Qt.alpha(AetherStyle.textMain, 0.08)
            opacity: on ? 1 : 0
            visible: opacity > 0
            clip: true
            Behavior on opacity { NumberAnimation { duration: 160; easing.type: Easing.OutCubic } }
            // it glides only once shown: the first time it appears where the pointer is
            Behavior on x { enabled: hovPill.visible; NumberAnimation { duration: Tokens.anim.durations.expressiveFastSpatial; easing: Tokens.anim.expressiveFastSpatial } }
            Behavior on y { enabled: hovPill.visible; NumberAnimation { duration: Tokens.anim.durations.expressiveFastSpatial; easing: Tokens.anim.expressiveFastSpatial } }
            Behavior on width { enabled: hovPill.visible; NumberAnimation { duration: Tokens.anim.durations.expressiveFastSpatial; easing: Tokens.anim.expressiveFastSpatial } }
            Behavior on height { enabled: hovPill.visible; NumberAnimation { duration: Tokens.anim.durations.expressiveFastSpatial; easing: Tokens.anim.expressiveFastSpatial } }
            Shape {
                readonly property real r: 34
                x: bar.hovPos.x - hovPill.x - r
                y: bar.hovPos.y - hovPill.y - r
                width: r * 2
                height: r * 2
                preferredRendererType: Shape.CurveRenderer
                ShapePath {
                    strokeWidth: -1
                    fillGradient: RadialGradient {
                        centerX: 34; centerY: 34; centerRadius: 34; focalX: 34; focalY: 34
                        GradientStop { position: 0; color: Qt.alpha(AetherStyle.primary, 0.28) }
                        GradientStop { position: 1; color: Qt.alpha(AetherStyle.primary, 0) }
                    }
                    PathAngleArc { centerX: 34; centerY: 34; radiusX: 34; radiusY: 34; startAngle: 0; sweepAngle: 360 }
                }
            }
        }

        Zone {
            id: startZone
            name: bar.zoneNames[0]
            x: bar.vertical ? (strip.width - width) / 2 : bar.endPad
            y: bar.vertical ? bar.endPad : (strip.height - height) / 2
        }
        Zone {
            id: centerZone
            name: bar.zoneNames[1]
            readonly property real sep: bar.each ? AetherBarConfig.islandGap + bar.pad * 2 : bar.hypr ? 16 : 8
            x: bar.vertical ? (strip.width - width) / 2 : Math.max(startZone.x + startZone.width + sep, Math.min((strip.width - width) / 2, endZone.x - width - sep))
            y: !bar.vertical ? (strip.height - height) / 2 : Math.max(startZone.y + startZone.height + sep, Math.min((strip.height - height) / 2, endZone.y - height - sep))
        }
        Zone {
            id: endZone
            name: bar.zoneNames[2]
            x: bar.vertical ? (strip.width - width) / 2 : strip.width - width - bar.endPad
            y: bar.vertical ? strip.height - height - bar.endPad : (strip.height - height) / 2
        }
    }

    // ---- the panel that slides out of the bar (BarPopout.qml) ----
    // Hovering a widget opens its panel after a moment, moving on to another widget moves the panel there, and leaving
    // both bar and panel shuts it. A pinned one (a click, or `aetherbar pop`) waits for a click or Escape instead.
    readonly property bool popsOn: ns === "aether-bar" && (AetherBarConfig.barPopouts || AetherBarConfig.barDash)
    readonly property bool popPinned: popsOn && AetherBarConfig.popPin !== "" && AetherBarConfig.popScreen === modelData.name
    property string popName: ""          // the open panel, "" = none
    property real popAt: 0               // the middle of its widget, along the bar, on the window
    property string popWant: ""          // what the pointer is over now
    property real popWantAt: 0
    readonly property real stripAt: vertical ? strip.y : strip.x
    readonly property real stripLen: vertical ? strip.height : strip.width

    function popFor(wid) {
        if (wid === "clock" && AetherBarConfig.barDash)
            return "dash";
        if (!AetherBarConfig.barPopouts)
            return "";
        return ({ volume: "audio", network: "network", bluetooth: "bluetooth", battery: "battery", powermode: "battery",
            power: "power", openapps: "windows", cpu: "usage", sysmon: "usage" })[wid] || "";
    }
    // every widget with where it is along the strip
    function popSpots() {
        const l = [];
        for (const z of [startZone, centerZone, endZone])
            for (const c of z.children)
                if (c.wid !== undefined && c.visible)
                    l.push({ name: popFor(c.wid), at: vertical ? z.y + c.y : z.x + c.x, len: vertical ? c.height : c.width, item: c });
        return l;
    }
    function popLook(pos) {
        let want = "";
        let s = null;
        if (pos && !barMenu.visible) {
            const p = vertical ? pos.y : pos.x;
            s = popSpots().find(c => p >= c.at - 8 && p <= c.at + c.len + 8) || null;
            const mid = stripLen / 2;
            hovPos = pos;
            if (s) {
                want = s.name;
                popWantAt = stripAt + s.at + s.len / 2;
            } else if (AetherBarConfig.barDash && Math.abs(p - mid) < 60) {
                want = "dash";           // the middle of the bar, whatever is (or is not) there
                popWantAt = stripAt + mid;
            }
        }
        if (s) {
            hovAt = s.at;
            hovLen = s.len;
        }
        hovItem = s ? s.item : null;
        hovOn = s !== null;
        if (!popsOn)
            want = "";
        if (want === popWant)
            return;
        popWant = want;
        if (want !== "" && want !== popName)
            popDwell.restart();
        else
            popDwell.stop();
    }
    Timer {
        id: popDwell
        interval: bar.popPinned ? 250 : bar.popName !== "" ? 40 : 80
        onTriggered: {
            if (bar.popWant === "" || bar.away || barMenu.visible)
                return;
            bar.popAt = bar.popWantAt;
            bar.popName = bar.popWant;
            if (bar.popPinned)
                AetherBarConfig.popPin = "";
        }
    }
    Timer {
        running: bar.popName !== "" && !bar.popPinned && bar.popWant === "" && !(popL.item && (popL.item.hovered || popL.item.busy))
        interval: 280
        onTriggered: bar.popName = ""
    }
    onPopPinnedChanged: popPinNow()
    function popPinNow() {
        if (!popPinned)
            return;
        const s = popSpots().find(c => c.name === AetherBarConfig.popPin);
        popAt = stripAt + (s ? s.at + s.len / 2 : stripLen / 2);
        popName = AetherBarConfig.popPin;
    }
    onPopsOnChanged: if (!popsOn) popName = ""
    Connections {
        target: AetherBarConfig
        function onPopPinChanged() { bar.popPinNow(); }
        function onPopShut() { bar.popName = ""; }
    }
    LazyLoader {
        id: popL
        active: bar.popsOn
        BarPopout { host: bar }
    }

    // ---- the bar's own menu (right-click an empty part of it) ----
    PopupWindow {
        id: barMenu
        onVisibleChanged: if (visible) bar.popName = ""
        property point at: Qt.point(0, 0)
        anchor.window: bar
        anchor.rect.x: !bar.vertical ? Math.max(8, Math.min(at.x - implicitWidth / 2, bar.width - implicitWidth - 8))
            : bar.edge === "left" ? strip.x + strip.width + 8 : strip.x - implicitWidth - 8
        anchor.rect.y: !bar.vertical ? strip.y + strip.height + 8 : Math.max(8, at.y - implicitHeight / 2)
        implicitWidth: 230
        implicitHeight: bmCol.height + 12
        color: "transparent"
        visible: false
        readonly property var acts: [
            { icon: "monitoring", label: "Task Manager", run: () => Quickshell.execDetached(["taskmgr.exe"]) },
            { icon: "screenshot_region", label: "Take a screenshot", run: () => WinSettings.ipc("snip", "open", []) },
            { icon: AetherBarConfig.autoHide ? "vertical_align_bottom" : "vertical_align_top", label: AetherBarConfig.autoHide ? "Turn off auto-hide" : "Auto-hide the bar", run: () => AetherBarConfig.autoHide = !AetherBarConfig.autoHide },
            { icon: "refresh", label: "Reload the bar", run: () => AetherBarConfig.reloadBar() },
            { icon: "close", label: "Close the bar", danger: true, run: () => AetherBarConfig.barClosed = true }
        ]
        Rectangle {
            anchors.fill: parent
            radius: 16
            color: AetherStyle.surface
            border.width: 1
            border.color: Qt.alpha(AetherStyle.outlineVar, 0.6)
            HoverHandler { id: bmHover }
            Timer {
                running: barMenu.visible && !bmHover.hovered
                interval: 1800
                onTriggered: barMenu.visible = false
            }
            Column {
                id: bmCol
                x: 6
                y: 6
                width: parent.width - 12
                Repeater {
                    model: barMenu.acts
                    Rectangle {
                        id: bmi
                        required property var modelData
                        width: bmCol.width
                        height: 34
                        radius: 10
                        color: bma.containsMouse ? Qt.alpha(AetherStyle.primary, 0.14) : "transparent"
                        ASym { x: 10; anchors.verticalCenter: parent.verticalCenter; text: bmi.modelData.icon; size: 18; color: bmi.modelData.danger ? AetherStyle.errorAccent : AetherStyle.textMain }
                        ATxt { x: 38; anchors.verticalCenter: parent.verticalCenter; text: bmi.modelData.label; color: bmi.modelData.danger ? AetherStyle.errorAccent : AetherStyle.textMain }
                        MouseArea {
                            id: bma
                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onClicked: {
                                barMenu.visible = false;
                                bmi.modelData.run();
                            }
                        }
                    }
                }
            }
        }
    }
}
