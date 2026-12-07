// Aether radial menu - the Wallpapers panel: pick a wallpaper without leaving the menu (AGPL-3.0-or-later).
// Every wallpaper of the Wallpapers folder as a thumbnail; a click sets it and the panel stays, so you can try a few.
// Typing filters by name. Random / Next set one too; the folder button opens the folder in Explorer.
pragma ComponentBehavior: Bound
import QtQuick
import Quickshell
import qs.services
import qs.utils

Item {
    id: wp

    required property var win
    readonly property string q: win.panelQuery.toLowerCase()
    readonly property color accent: win.panelColor
    readonly property var walls: Wallpapers.list.filter(w => !wp.q || String(w.relativePath).toLowerCase().includes(wp.q))

    function url(p: string): string {
        return p ? "file:///" + String(p).split("\\").join("/") : "";
    }

    Row {
        id: bar
        anchors { left: parent.left; right: parent.right; top: parent.top }
        spacing: 8
        Text {
            anchors.verticalCenter: parent.verticalCenter
            width: bar.width - tools.width - 8
            elide: Text.ElideMiddle
            text: wp.walls.length + " wallpapers  ·  now: " + String(Wallpapers.actualCurrent).split(/[\\/]/).pop()
            font.pixelSize: 12; font.weight: Font.DemiBold; font.letterSpacing: 0.4
            color: AetherStyle.textSub
        }
        Row {
            id: tools
            spacing: 6
            RadialBtn { size: 30; sym: "shuffle"; text: "Random"; accent: wp.accent; onClicked: Wallpapers.setRandom() }
            RadialBtn { size: 30; sym: "skip_next"; text: "Next"; accent: wp.accent; onClicked: Wallpapers.nextWallpaper() }
            RadialBtn {
                size: 30; sym: "folder_open"; accent: wp.accent
                onClicked: {
                    Quickshell.execDetached([(Quickshell.env("LOCALAPPDATA") || "") + "\\AetherShell\\aether-files\\aether-files.exe", String(Paths.wallsdir).split("/").join("\\")]);
                    wp.win.close();
                }
            }
        }
    }

    GridView {
        id: grid
        anchors { left: parent.left; right: parent.right; top: bar.bottom; topMargin: 12; bottom: parent.bottom }
        clip: true
        readonly property int cols: Math.max(2, Math.floor(width / 190))
        cellWidth: Math.floor(width / cols)
        cellHeight: Math.round(cellWidth * 9 / 16) + 8
        model: wp.walls
        boundsBehavior: Flickable.StopAtBounds
        cacheBuffer: 400

        Text {
            anchors.centerIn: parent
            visible: wp.walls.length === 0
            width: parent.width * 0.8
            horizontalAlignment: Text.AlignHCenter
            wrapMode: Text.WordWrap
            text: Wallpapers.list.length ? "Nothing called that" : "No wallpapers yet - put pictures in " + Paths.wallsdir
            font.pixelSize: 14
            color: AetherStyle.textSub
        }

        delegate: Item {
            id: cell
            required property var modelData
            required property int index
            readonly property bool current: Wallpapers.norm(modelData.path) === Wallpapers.norm(Wallpapers.actualCurrent)
            readonly property bool video: /\.(mp4|webm|mkv|mov|avi)$/i.test(modelData.path || "")
            width: grid.cellWidth
            height: grid.cellHeight
            // they come in one after another
            opacity: 0
            scale: 0.85
            Component.onCompleted: { opacity = 1; scale = 1; }
            Behavior on opacity { NumberAnimation { duration: 220 + Math.min(12, cell.index) * 35 } }
            Behavior on scale { NumberAnimation { duration: 320 + Math.min(12, cell.index) * 35; easing.type: Easing.OutBack } }

            Rectangle {
                id: frame
                anchors.fill: parent
                anchors.margins: 4
                radius: 12
                color: Qt.rgba(1, 1, 1, 0.05)
                border.width: cell.current ? 2.5 : cma.containsMouse ? 1.5 : 0
                border.color: cell.current ? wp.accent : Qt.rgba(1, 1, 1, 0.5)
                scale: cma.pressed ? 0.95 : cma.containsMouse ? 1.04 : 1
                z: cma.containsMouse ? 2 : 0
                Behavior on scale { NumberAnimation { duration: 160; easing.type: Easing.OutCubic } }

                Image {
                    id: img
                    anchors.fill: parent
                    anchors.margins: frame.border.width
                    visible: !cell.video
                    source: cell.video ? "" : wp.url(cell.modelData.path)
                    sourceSize: Qt.size(320, 180)
                    fillMode: Image.PreserveAspectCrop
                    asynchronous: true
                    cache: true
                    layer.enabled: true
                    layer.smooth: true
                }
                Text {
                    anchors.centerIn: parent
                    visible: cell.video || img.status !== Image.Ready
                    text: cell.video ? "movie" : "image"
                    font.family: "Material Symbols Rounded"
                    font.pixelSize: 30
                    color: AetherStyle.textSub
                }
                // the name, on hover
                Rectangle {
                    anchors { left: parent.left; right: parent.right; bottom: parent.bottom; margins: 6 }
                    height: 22
                    radius: 8
                    color: Qt.rgba(0, 0, 0, 0.6)
                    opacity: cma.containsMouse ? 1 : 0
                    Behavior on opacity { NumberAnimation { duration: 140 } }
                    Text {
                        anchors.fill: parent
                        anchors.leftMargin: 8; anchors.rightMargin: 8
                        verticalAlignment: Text.AlignVCenter
                        elide: Text.ElideMiddle
                        text: String(cell.modelData.relativePath)
                        font.pixelSize: 11
                        color: "white"
                    }
                }
                Rectangle {
                    visible: cell.current
                    anchors { right: parent.right; top: parent.top; margins: 6 }
                    width: 22; height: 22; radius: 11
                    color: wp.accent
                    Text {
                        anchors.centerIn: parent
                        text: "check"
                        font.family: "Material Symbols Rounded"
                        font.pixelSize: 16
                        color: AetherStyle.surface
                    }
                }
                MouseArea {
                    id: cma
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: Wallpapers.setWallpaper(cell.modelData.path)
                }
            }
        }
    }
}
