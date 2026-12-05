// Aether radial menu - the Power panel (AGPL-3.0-or-later, part of the Aether shell).
// Lock and sleep go on a click; sign out, restart and shut down are press-and-hold, so they cannot happen by accident.
// The menu closes first, then it happens.
pragma ComponentBehavior: Bound
import QtQuick
import Quickshell
import Quickshell.Windows as Win
import qs.services

Item {
    id: pw

    required property var win
    readonly property color accent: win.panelColor
    readonly property var acts: [
        { id: "lock", sym: "lock", t: "Lock", hold: 0, run: () => Win.Session.lock() },
        { id: "sleep", sym: "bedtime", t: "Sleep", hold: 0, run: () => Win.Session.suspend() },
        { id: "logout", sym: "logout", t: "Sign out", hold: 700, run: () => Win.Session.logout() },
        { id: "reboot", sym: "restart_alt", t: "Restart", hold: 700, run: () => Win.Session.reboot() },
        { id: "shutdown", sym: "power_settings_new", t: "Shut down", hold: 900, run: () => Win.Session.shutdown() }
    ]

    Text {
        anchors { horizontalCenter: parent.horizontalCenter; top: parent.top; topMargin: 4 }
        text: "Hold to sign out, restart or shut down"
        font.pixelSize: 12
        color: AetherStyle.textSub
    }

    Row {
        id: tiles
        anchors.centerIn: parent
        spacing: 14
        Repeater {
            model: pw.acts
            Item {
                id: tile
                required property var modelData
                required property int index
                width: Math.min(130, (pw.width - 4 * 14) / 5)
                height: width * 1.25
                // they rise in one after another
                opacity: 0
                property real lift: 30
                Component.onCompleted: { opacity = 1; lift = 0; }
                Behavior on opacity { NumberAnimation { duration: 260 + tile.index * 70 } }
                Behavior on lift { NumberAnimation { duration: 420 + tile.index * 70; easing.type: Easing.OutBack } }
                transform: Translate { y: tile.lift }

                property real fill: 0
                readonly property bool danger: modelData.hold > 0
                readonly property color tone: danger ? AetherStyle.errorAccent : pw.accent

                Rectangle {
                    anchors.fill: parent
                    radius: 24
                    color: tma.containsMouse ? Qt.rgba(tile.tone.r, tile.tone.g, tile.tone.b, 0.18) : Qt.rgba(1, 1, 1, 0.05)
                    border.width: 1
                    border.color: Qt.rgba(tile.tone.r, tile.tone.g, tile.tone.b, tma.containsMouse ? 0.8 : 0.25)
                    scale: tma.pressed ? 0.95 : tma.containsMouse ? 1.05 : 1
                    Behavior on scale { NumberAnimation { duration: 160; easing.type: Easing.OutCubic } }
                    Behavior on color { ColorAnimation { duration: 140 } }
                    // the hold fills it from the bottom
                    Rectangle {
                        anchors { left: parent.left; right: parent.right; bottom: parent.bottom }
                        height: parent.height * tile.fill
                        radius: 24
                        color: Qt.rgba(tile.tone.r, tile.tone.g, tile.tone.b, 0.5)
                    }
                    Column {
                        anchors.centerIn: parent
                        spacing: 10
                        Text {
                            anchors.horizontalCenter: parent.horizontalCenter
                            text: tile.modelData.sym
                            font.family: "Material Symbols Rounded"
                            font.pixelSize: 40
                            color: tile.danger ? AetherStyle.errorAccent : pw.accent
                        }
                        Text {
                            anchors.horizontalCenter: parent.horizontalCenter
                            text: tile.fill > 0 ? "Hold…" : tile.modelData.t
                            font.pixelSize: 14
                            font.weight: Font.Medium
                            color: AetherStyle.textMain
                        }
                    }
                }
                NumberAnimation {
                    id: holdAnim
                    target: tile; property: "fill"; from: 0; to: 1; duration: Math.max(1, tile.modelData.hold)
                    onFinished: if (tile.fill >= 1) pw.win.closeThen(tile.modelData.run)
                }
                MouseArea {
                    id: tma
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onPressed: if (tile.modelData.hold > 0) holdAnim.restart()
                    onReleased: {
                        if (tile.modelData.hold > 0 && tile.fill < 1) {
                            holdAnim.stop();
                            tile.fill = 0;
                        }
                    }
                    onClicked: if (tile.modelData.hold <= 0) pw.win.closeThen(tile.modelData.run)
                }
            }
        }
    }
}
