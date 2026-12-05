// Aether shell (AGPL-3.0-or-later). The Desktops widget's menu: your desktops (click one to go there), then
// Rename, Delete, Create new desktop, Set wallpaper on this desktop and Set wallpaper on all desktops (those two
// open your wallpaper grid). A window of its own over the screen so renaming gets the keyboard; clicking
// anywhere else or Escape closes it.
pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Effects
import Quickshell
import Quickshell.Wayland
import Caelestia.Config
import qs.services

PanelWindow {
    id: win
    property real px: 0          // where the menu hangs from (window = screen coordinates)
    property real py: 0
    property string mode: "menu" // menu | rename | wallsThis | wallsMon | wallsAll
    signal done()

    readonly property var cfg: AetherBarConfig
    // the desktop showing on the monitor this menu opened on (not the focused one)
    readonly property var monitor: Hypr.monitorFor(win.screen)
    readonly property string monName: monitor?.name ?? ""
    readonly property int cur: monitor?.activeWorkspace?.id ?? Hypr.activeWsId
    readonly property var desks: {
        const ids = [];
        const l = Hypr.workspaces.values;
        for (let i = 0; i < l.length; i++)
            // this monitor's desktops only (AetherWM gives each monitor its own block of 10 ids)
            if (l[i].id > 0 && Math.floor((l[i].id - 1) / 10) === Math.floor((cur - 1) / 10) && ids.indexOf(l[i].id) < 0)
                ids.push(l[i].id);
        if (ids.indexOf(cur) < 0)
            ids.push(cur);
        return ids.sort((a, b) => a - b);
    }

    color: "transparent"
    anchors { top: true; left: true; right: true; bottom: true }
    exclusionMode: ExclusionMode.Ignore
    WlrLayershell.layer: WlrLayer.Overlay
    WlrLayershell.namespace: "aether-deskmenu"
    WlrLayershell.keyboardFocus: WlrKeyboardFocus.Exclusive

    MouseArea {
        anchors.fill: parent
        acceptedButtons: Qt.LeftButton | Qt.RightButton
        onClicked: win.done()
    }
    Item {
        anchors.fill: parent
        focus: win.mode !== "rename"
        Keys.onEscapePressed: win.done()
    }

    Rectangle {
        id: box
        readonly property bool walls: win.mode === "wallsThis" || win.mode === "wallsMon" || win.mode === "wallsAll"
        width: walls ? 620 : 270
        height: walls ? 430 : col.implicitHeight + 16
        x: Math.max(10, Math.min(win.px - 10, win.width - width - 10))
        y: Math.min(win.py + 6, win.height - height - 10)
        radius: 20
        color: AetherStyle.surface
        border.width: 1
        border.color: Qt.alpha(AetherStyle.outlineVar, 0.6)
        layer.enabled: true
        layer.effect: MultiEffect {
            shadowEnabled: true
            shadowColor: "#000000"
            shadowOpacity: 0.4
            shadowBlur: 0.8
            shadowVerticalOffset: 4
        }
        MouseArea { anchors.fill: parent; acceptedButtons: Qt.LeftButton | Qt.RightButton }

        opacity: 0
        scale: 0.94
        transformOrigin: Item.TopLeft
        Component.onCompleted: { opacity = 1; scale = 1; }
        Behavior on opacity { NumberAnimation { duration: 160 } }
        Behavior on scale { NumberAnimation { duration: 260; easing.type: Easing.OutBack } }

        component Row2: Rectangle {
            id: r2
            property string icon: ""
            property string label: ""
            property string hint: ""
            property bool sel: false
            property bool danger: false
            property bool off: false
            signal clicked()
            width: col.width
            height: 36
            radius: 11
            opacity: off ? 0.4 : 1
            color: sel ? AetherStyle.primaryContainer : r2m.containsMouse && !off ? Qt.alpha(AetherStyle.primary, 0.14) : "transparent"
            ASym { x: 10; anchors.verticalCenter: parent.verticalCenter; text: r2.icon; size: 18; fill: r2.sel ? 1 : 0; color: r2.danger ? AetherStyle.errorAccent : AetherStyle.textMain }
            ATxt { x: 38; anchors.verticalCenter: parent.verticalCenter; width: parent.width - 48 - hintT.width; text: r2.label; color: r2.danger ? AetherStyle.errorAccent : AetherStyle.textMain }
            ATxt { id: hintT; anchors.right: parent.right; anchors.rightMargin: 10; anchors.verticalCenter: parent.verticalCenter; text: r2.hint; font.pixelSize: 11; color: AetherStyle.textSub }
            MouseArea {
                id: r2m
                anchors.fill: parent
                hoverEnabled: true
                cursorShape: r2.off ? Qt.ArrowCursor : Qt.PointingHandCursor
                onClicked: if (!r2.off) r2.clicked()
            }
        }

        // ---- the menu ----
        Column {
            id: col
            visible: !box.walls
            x: 8
            y: 8
            width: parent.width - 16
            spacing: 1
            ATxt { x: 10; height: 26; text: "Desktops"; font.pixelSize: 11; font.weight: Font.Bold; color: AetherStyle.textSub }
            Repeater {
                model: win.desks
                Row2 {
                    required property int modelData
                    icon: "desktop_windows"
                    label: win.cfg.deskName(modelData)
                    hint: win.cfg.deskWall(modelData) !== "" ? "own wallpaper" : ""
                    sel: modelData === win.cur
                    onClicked: {
                        Hypr.focusWorkspace(modelData);
                        win.done();
                    }
                }
            }
            Rectangle { width: col.width; height: 1; color: Qt.alpha(AetherStyle.outlineVar, 0.5) }
            Item { width: 1; height: 4 }

            // rename in place
            Rectangle {
                visible: win.mode === "rename"
                width: col.width
                height: 38
                radius: 11
                color: AetherStyle.palette.m3surfaceContainerHigh
                border.width: 2
                border.color: AetherStyle.primary
                TextInput {
                    id: nameIn
                    x: 12
                    width: parent.width - 24
                    anchors.verticalCenter: parent.verticalCenter
                    font.family: Tokens.font.body.small.family
                    font.pixelSize: 13
                    color: AetherStyle.textMain
                    selectByMouse: true
                    selectionColor: AetherStyle.primary
                    clip: true
                    onAccepted: {
                        win.cfg.setDeskName(win.cur, text);
                        win.done();
                    }
                    Keys.onEscapePressed: win.mode = "menu"
                }
            }
            Row2 {
                visible: win.mode !== "rename"
                icon: "edit"
                label: "Rename"
                onClicked: {
                    nameIn.text = win.cfg.deskNames[win.cur - 1] || "";
                    win.mode = "rename";
                    nameIn.forceActiveFocus();
                    nameIn.selectAll();
                }
            }
            Row2 {
                icon: "add"
                label: "Create new desktop"
                onClicked: {
                    Hypr.focusWorkspace(Math.max(...win.desks) + 1);
                    win.done();
                }
            }
            Row2 {
                icon: "wallpaper"
                label: "Set wallpaper on this desktop"
                onClicked: win.mode = "wallsThis"
            }
            Row2 {
                icon: "monitor"
                label: "Set wallpaper on this monitor"
                onClicked: win.mode = "wallsMon"
            }
            Row2 {
                icon: "photo_library"
                label: "Set wallpaper on all desktops"
                onClicked: win.mode = "wallsAll"
            }
            Row2 {
                visible: win.cfg.deskWall(win.cur) !== ""
                icon: "hide_image"
                label: "Use the shared wallpaper here"
                onClicked: {
                    win.cfg.setDeskWall(win.cur, "");
                    win.done();
                }
            }
            Row2 {
                visible: win.cfg.deskWall(win.cur) === "" && win.cfg.monWall(win.monName) !== ""
                icon: "hide_image"
                label: "Use the shared wallpaper on this monitor"
                onClicked: {
                    win.cfg.setMonWall(win.monName, "");
                    win.done();
                }
            }
            Row2 {
                icon: "delete"
                label: "Delete this desktop"
                danger: true
                off: win.desks.length <= 1
                onClicked: {
                    const n = win.cur;
                    Hypr.dispatch("removeworkspace " + n);
                    win.cfg.dropDesk(n);
                    win.done();
                }
            }
        }

        // ---- the wallpaper grid ----
        Item {
            visible: box.walls
            anchors.fill: parent
            anchors.margins: 16
            Row {
                id: wh
                spacing: 8
                ABtn { size: 28; icon: "arrow_back"; onClicked: win.mode = "menu" }
                ATxt {
                    anchors.verticalCenter: parent.verticalCenter
                    text: win.mode === "wallsAll" ? "Wallpaper for every desktop" : win.mode === "wallsMon" ? "Wallpaper for this monitor" : "Wallpaper for " + win.cfg.deskName(win.cur)
                    font.pixelSize: 15
                    font.weight: Font.Bold
                }
            }
            Loader {
                y: wh.height + 10
                width: parent.width
                height: parent.height - y
                active: box.walls
                sourceComponent: CardWalls {
                    columns: 4
                    onPick: path => {
                        if (win.mode === "wallsAll")
                            win.cfg.setAllWalls(path);
                        else if (win.mode === "wallsMon")
                            win.cfg.setMonWall(win.monName, path);
                        else
                            win.cfg.setDeskWall(win.cur, path);
                        // the global wallpaper (colours) only follows when this is the focused monitor
                        if (win.mode === "wallsAll" || win.monName === "" || win.monName === (Hypr.focusedMonitor?.name ?? ""))
                            Wallpapers.setWallpaper(path);
                        win.done();
                    }
                }
            }
        }
    }
}
