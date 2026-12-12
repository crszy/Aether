// Aether shell (AGPL-3.0-or-later). Named desktops: each Windows virtual desktop (= workspace) can have a name
// and a wallpaper of its own (the Desktops bar widget's right-click menu sets them; aether-bar.json keeps them
// in deskNames / deskWalls). Switching desktop changes the wallpaper (desktops without one get the wallpaper you
// last picked for all), and with `deskToast` the desktop's name pops up at the bottom of the screen.
pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Wayland
import qs.services

Scope {
    id: root
    readonly property var cfg: AetherBarConfig
    readonly property int ws: Hypr.activeWsId
    property bool applying: false
    property string lastWant: ""     // what apply() last set: its late change event must not be filed as a pick

    function norm(p) {
        return Wallpapers.norm(String(p || "").replace(/^file:\/+/, ""));
    }
    readonly property string mon: Hypr.focusedMonitor?.name ?? ""
    function apply() {
        // the global wallpaper (colours, lock screen) follows the focused monitor's active desktop
        const own = cfg.deskWall(ws) || cfg.monWall(mon);
        const want = own !== "" ? own : cfg.baseWall;
        if (want !== "" && norm(want) !== norm(Wallpapers.actualCurrent)) {
            applying = true;
            lastWant = want;
            Wallpapers.setWallpaper(want);
            applyT.restart();
        }
    }
    Timer {
        id: applyT
        interval: 1500
        onTriggered: root.applying = false
    }

    Component.onCompleted: {
        // actualCurrent is "" until Wallpapers has read its file: assigning then would wipe the shared wallpaper
        if (cfg.deskWall(ws) === "" && cfg.monWall(mon) === "" && Wallpapers.actualCurrent !== "")
            cfg.baseWall = Wallpapers.actualCurrent;
        apply();
    }
    onMonChanged: apply()
    onWsChanged: {
        apply();
        if (cfg.deskToast) {
            toast.text = cfg.deskName(ws);
            toast.mon = Hypr.focusedMonitor?.name ?? "";
            toast.show();
        }
    }
    // a wallpaper picked some other way (Super+W, random) goes where this desktop's wallpaper comes from:
    // the desktop's own, else this monitor's, else the shared one
    Connections {
        target: Wallpapers
        function onActualCurrentChanged() {
            const w = Wallpapers.actualCurrent;
            if (root.applying) {
                // the wallpaper we asked for has arrived: drop the guard now, not when the 1500 ms fallback fires
                if (root.norm(w) === root.norm(root.lastWant))
                    root.applying = false;
                return;
            }
            if (root.norm(w) === root.norm(root.lastWant))
                return;
            if (root.cfg.deskWall(root.ws) !== "")
                root.cfg.setDeskWall(root.ws, w);
            else if (root.cfg.monWall(root.mon) !== "")
                root.cfg.setMonWall(root.mon, w);
            else
                root.cfg.baseWall = w;
        }
    }
    Connections {
        target: root.cfg
        function onDeskWallsChanged() {
            root.apply();
        }
        function onMonWallsChanged() {
            root.apply();
        }
    }

    // ---- the toast ----
    QtObject {
        id: toast
        property string text: ""
        property string mon: ""    // the monitor the switch happened on: the toast shows only there
        property real t: 0
        function show() {
            t = 1;
            hideT.restart();
        }
    }
    Timer {
        id: hideT
        interval: 1400
        onTriggered: toast.t = 0
    }

    Variants {
        model: root.cfg.deskToast ? Screens.screens : []
        PanelWindow {
            id: tw
            required property ShellScreen modelData
            readonly property bool mine: toast.mon === "" || (Hypr.monitorFor(modelData)?.name ?? "") === toast.mon
            property real t: mine ? toast.t : 0
            Behavior on t { NumberAnimation { duration: 320; easing.type: Easing.OutCubic } }
            screen: modelData
            visible: t > 0.01
            color: "transparent"
            anchors { bottom: true; left: true; right: true }
            implicitHeight: 110
            exclusionMode: ExclusionMode.Ignore
            WlrLayershell.layer: WlrLayer.Overlay
            WlrLayershell.namespace: "aether-desktoast"
            mask: Region {}

            Rectangle {
                anchors.horizontalCenter: parent.horizontalCenter
                y: parent.height - height - 40 + (1 - tw.t) * 24
                opacity: tw.t
                scale: 0.9 + 0.1 * tw.t
                width: tr.implicitWidth + 40
                height: 46
                radius: 23
                color: "#000000"
                border.width: 1
                border.color: Qt.rgba(1, 1, 1, 0.08)
                Row {
                    id: tr
                    anchors.centerIn: parent
                    spacing: 10
                    ASym { anchors.verticalCenter: parent.verticalCenter; text: "desktop_windows"; size: 18; color: AetherStyle.primary }
                    ATxt { anchors.verticalCenter: parent.verticalCenter; text: toast.text; font.pixelSize: 15; font.weight: Font.Bold; color: "#ffffff" }
                    ATxt { anchors.verticalCenter: parent.verticalCenter; text: root.cfg.deskNum(root.ws); font.pixelSize: 12; color: Qt.rgba(1, 1, 1, 0.5) }
                }
            }
        }
    }
}
