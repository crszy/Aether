// Aether shell (AGPL-3.0-or-later). The frosted panel the apps / forecast / stats / today widgets slide out:
// beside a side bar (full height), or hanging under a top bar below the button that opened it. Apps (search +
// grid), Weather, System (CPU / memory / GPU rings and graphs) and Today (calendar + notifications).
// Click the button again, press Escape or move off the panel for a moment to close it.
pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Effects
import Quickshell
import Quickshell.Wayland
import qs.services
import qs.components.effects

Variants {
    model: Screens.screens

    PanelWindow {
        id: win

        required property ShellScreen modelData
        readonly property var cfg: AetherBarConfig
        readonly property string openItem: cfg.railScreen === modelData ? cfg.railPanel : ""
        readonly property string edge: cfg.panelEdge
        readonly property bool side: edge === "left" || edge === "right"
        readonly property real margin: 8
        readonly property real panelW: Math.min(420, modelData.width * 0.3)
        readonly property real panelH: side ? modelData.height - margin * 2 : Math.min(640, modelData.height * 0.72)
        property real t: openItem !== "" ? 1 : 0
        Behavior on t { NumberAnimation { duration: 380; easing.type: Easing.OutCubic } }
        property string shownItem: ""
        onOpenItemChanged: {
            if (openItem !== "")
                shownItem = openItem;
            else
                hoverArmed = false;   // the next open arms it again on the first hover
        }

        screen: modelData
        visible: t > 0.01
        color: "transparent"
        anchors { top: true; bottom: side; left: edge !== "right"; right: edge !== "left" }
        implicitWidth: cfg.panelInset + panelW + 30
        implicitHeight: cfg.panelInset + panelH + 30
        exclusionMode: ExclusionMode.Ignore
        WlrLayershell.layer: WlrLayer.Top
        WlrLayershell.namespace: "aether-panel"
        WlrLayershell.keyboardFocus: openItem === "apps" ? WlrKeyboardFocus.OnDemand : WlrKeyboardFocus.None
        mask: Region { item: panel }

        // closes when the mouse has left the panel for a moment. Armed only once the pointer has been over it:
        // a panel opened from the rail, a keybind or IPC is not under the pointer yet, so the timer would close
        // it 1.4 s after it appeared.
        property bool hoverArmed: false
        Timer {
            running: win.openItem !== "" && win.hoverArmed && !panelHover.hovered
            interval: 1400
            onTriggered: win.cfg.railPanel = ""
        }

        Item {
            id: panel
            readonly property real away: (1 - win.t) * 40
            x: win.edge === "left" ? win.cfg.panelInset + 10 - away
                : win.edge === "right" ? win.width - win.cfg.panelInset - 10 - width + away
                : Math.max(win.margin, Math.min(win.cfg.panelAt - width / 2, win.width - width - win.margin))
            y: win.side ? win.margin : win.cfg.panelInset + 10 - away
            width: win.panelW
            height: win.panelH
            opacity: win.t
            HoverHandler {
                id: panelHover
                onHoveredChanged: if (hovered) win.hoverArmed = true
            }

            Rectangle {
                id: glass
                anchors.fill: parent
                radius: 26
                color: Qt.alpha(AetherStyle.surface, 0.86)
                border.width: 1
                border.color: Qt.alpha(AetherStyle.outlineVar, 0.5)
                layer.enabled: true
                layer.effect: MultiEffect {
                    shadowEnabled: true
                    shadowColor: "#000000"
                    shadowOpacity: 0.4
                    shadowBlur: 0.8
                    shadowVerticalOffset: 4
                }
            }
            // the wallpaper, blurred, through the glass
            Loader {
                anchors.fill: parent
                active: WinSettings.glass === "liquid"
                sourceComponent: LiquidGlass {
                    radius: 26
                    bezel: 10
                    refraction: 6
                    source: Wallpapers.current ? "file:///" + Wallpapers.current.split("\\").join("/") : ""
                    screenSize: Qt.size(win.modelData.width, win.modelData.height)
                    windowOrigin: Qt.point(panel.x + (win.edge === "right" ? win.modelData.width - win.width : 0), panel.y)
                    opacity: 0.85
                    tint: Qt.alpha(AetherStyle.surface, 0.5)
                }
            }
            MouseArea { anchors.fill: parent }   // clicks in the panel stay in it

            Item {
                anchors.fill: parent
                anchors.margins: 18
                focus: true
                Keys.onEscapePressed: win.cfg.railPanel = ""
                ATxt {
                    id: title
                    text: win.shownItem === "apps" ? "Apps" : win.shownItem === "forecast" ? "Weather" : win.shownItem === "stats" ? "System" : "Today"
                    font.pixelSize: 20
                    font.weight: Font.Bold
                }
                ATxt {
                    anchors.right: parent.right
                    anchors.verticalCenter: title.verticalCenter
                    text: Time.format("dddd d MMMM")
                    color: AetherStyle.textSub
                    font.pixelSize: 12
                }
                Loader {
                    id: content
                    y: title.height + 14
                    width: parent.width
                    height: parent.height - y
                    active: win.t > 0.01
                    sourceComponent: win.shownItem === "apps" ? appsC : win.shownItem === "forecast" ? weatherC : win.shownItem === "stats" ? systemC : todayC
                    onLoaded: if (win.shownItem === "apps") Qt.callLater(() => item && item.focusSearch && item.focusSearch())
                }
            }
        }

        Component { id: appsC; CardApps { onLaunched: AetherBarConfig.railPanel = "" } }
        Component { id: weatherC; CardWeather {} }
        Component { id: systemC; CardSystem {} }
        Component { id: todayC; CardToday {} }
    }
}
