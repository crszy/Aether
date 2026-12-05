// Aether shell (AGPL-3.0-or-later). One Aether bar on one screen: a Ryoku-style rail along the top, left or right
// edge with three zones (start / centre / end; top to bottom on a side bar). Used twice: the main bar
// (AetherBar.qml: `position`, `style`, start / center / end) and the side rail (AetherRail.qml: `railEdge`,
// `railStyle`, railStart / railItems / railEnd). Looks:
// "floating" (Ryoku's rail, a gap all round), "full" (edge to edge), "islands" (DarkShadowShell: a pill per zone),
// "notch" (a solid dark pill per zone, on a top bar the centre one hangs from the edge with curved ears),
// "black" (one solid dark pill, the rival side rail) and "minimal" (no background, just the widgets).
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

    readonly property var cfg: AetherBarConfig
    readonly property bool vertical: edge === "left" || edge === "right"
    readonly property bool full: look === "full"
    readonly property bool islands: look === "islands"
    readonly property bool notch: look === "notch"
    readonly property bool black: look === "black"
    readonly property bool minimal: look === "minimal"
    readonly property bool pills: islands || notch
    // Islands with `islandEach`: every widget is its own island with real space between them (else one per group)
    readonly property bool each: islands && AetherBarConfig.islandEach
    // notch / black pills are solid black on a dark theme (the surface colour on a light one, so the text still reads)
    readonly property color notchFill: AetherStyle.surface.hslLightness < 0.5 ? "#000000" : AetherStyle.surface
    readonly property real gap: full ? 0 : barGap
    readonly property real pad: 7                    // an island's room either side of its widget
    readonly property bool glassOn: WinSettings.glass === "liquid" && !WinSettings.distroMode && !black && !notch
    // the islands' / rail's corner radius (the Notch widget's "Match the bar" colour uses it too)
    readonly property real pillR: full ? 0 : black ? h / 2 : Math.max(AetherBarConfig.radius, Math.min(h / 2, frameR - gap))
    readonly property real h: thick
    // Caelestia draws a rounded frame round the screen (Settings > Look > border): keep the bar inside it so
    // its corners never cover the frame's rounded corners. Full bars round their outer corners to match.
    readonly property real frameT: strip.Config.border.thickness
    readonly property real frameR: strip.Config.border.rounding

    // slides in from its edge on start, like Ryoku's rails
    property real shown: 0
    Component.onCompleted: shown = away ? 0 : 1
    Behavior on shown { NumberAnimation { duration: bar.away ? 320 : 620; easing.type: bar.away ? Easing.InCubic : Easing.OutCubic } }

    // a fullscreen app has focus: slide away, and back in when it leaves
    readonly property bool away: AetherBarConfig.fsHide && Win.WindowManager.fullscreenApp
    onAwayChanged: shown = away || tucked ? 0 : 1

    // auto-hide: away while the mouse is off the bar (and its menu is shut); touching the edge brings it back
    property bool tucked: false
    readonly property bool wantTucked: hides && !barHover.hovered && !barMenu.visible
    onWantTuckedChanged: {
        if (wantTucked) {
            tuckT.restart();
        } else {
            tuckT.stop();
            tucked = false;
            shown = away ? 0 : 1;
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
        spacing: bar.each ? AetherBarConfig.islandGap + bar.pad * 2 : 2
        horizontalItemAlignment: Grid.AlignHCenter
        verticalItemAlignment: Grid.AlignVCenter
        Repeater {
            model: AetherBarConfig.zone(zone.name)
            BarWidget {
                id: bw
                required property string modelData
                wid: modelData
                screen: bar.modelData
                barH: bar.h
                vertical: bar.vertical
                edge: bar.edge
                barLook: bar.look
                barEach: bar.each
                barRadius: bar.pillR
                barGlass: bar.glassOn
                inset: bar.gap + bar.h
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
        // Liquid Glass (windows.json "glass": "liquid", Settings > Appearance): the wallpaper behind the island,
        // lensed and blurred, tinted with the bar colour at the bar's opacity. Drawn over the island's flat fill.
        Loader {
            anchors.fill: parent
            active: isl.glassy
            sourceComponent: LiquidGlass {
                radius: bar.full ? 0 : isl.radius
                // small islands (one per widget) need a narrower lens edge, or the whole pill is edge
                bezel: Math.min(10, Math.min(width, height) * 0.32)
                refraction: 8
                rim: 0.9
                source: Wallpapers.current ? "file:///" + Wallpapers.current.split("\\").join("/") : ""
                screenSize: Qt.size(bar.modelData.width, bar.modelData.height)
                windowOrigin: Qt.point(bar.edge === "right" ? bar.modelData.width - bar.width : 0, 0)
                // windows.json "barOpacity" has to be the thing you SEE: the glass fades with it, but never so
                // far that its edge light goes (at 0.4 the glass was there yet looked like a flat fill)
                opacity: Math.max(0.7, AetherBarConfig.barOpacity)
                tint: Qt.alpha(AetherStyle.surface, Math.min(0.55, AetherBarConfig.barOpacity * 0.45))
            }
        }
    }

    Item {
        id: strip
        readonly property real slide: (1 - bar.shown) * (bar.h + bar.gap + 10)
        x: !bar.vertical ? bar.frameT + bar.gap : bar.edge === "left" ? bar.gap - slide : bar.width - bar.gap - bar.h + slide
        y: bar.vertical ? bar.frameT + bar.gap : bar.gap - slide
        width: bar.vertical ? bar.h : parent.width - (bar.frameT + bar.gap) * 2
        height: bar.vertical ? parent.height - (bar.frameT + bar.gap) * 2 : bar.h
        opacity: bar.shown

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
            color: bar.black ? bar.notchFill : Qt.alpha(AetherStyle.surface, AetherBarConfig.barOpacity)
            border.width: bar.black || bar.full ? 0 : 1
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

        Zone {
            id: startZone
            name: bar.zoneNames[0]
            x: bar.vertical ? (strip.width - width) / 2 : bar.each ? bar.pad : 4
            y: bar.vertical ? (bar.each ? bar.pad : 6) : (strip.height - height) / 2
        }
        Zone {
            id: centerZone
            name: bar.zoneNames[1]
            readonly property real sep: bar.each ? AetherBarConfig.islandGap + bar.pad * 2 : 8
            x: bar.vertical ? (strip.width - width) / 2 : Math.max(startZone.x + startZone.width + sep, Math.min((strip.width - width) / 2, endZone.x - width - sep))
            y: !bar.vertical ? (strip.height - height) / 2 : Math.max(startZone.y + startZone.height + sep, Math.min((strip.height - height) / 2, endZone.y - height - sep))
        }
        Zone {
            id: endZone
            name: bar.zoneNames[2]
            x: bar.vertical ? (strip.width - width) / 2 : strip.width - width - (bar.each ? bar.pad : 4)
            y: bar.vertical ? strip.height - height - (bar.each ? bar.pad : 6) : (strip.height - height) / 2
        }
    }

    // ---- the bar's own menu (right-click an empty part of it) ----
    PopupWindow {
        id: barMenu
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
