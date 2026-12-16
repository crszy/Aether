// A whole bar of your own, with widgets from any shell on it. Copy this file, change it, save: it reloads live.
// Use it: Aether Settings > Bar, or windows.json "mixBar": "user:MyBar". Back to the Aether bar: "mixBar": "aether".
import QtQuick
import QtQuick.Layouts
import Quickshell
import qs.services
import qs.modules.userpanel.kit

Rectangle {
    id: bar

    // where it goes: Aether reads these
    property string position: "top"     // top, bottom, left or right
    property int thickness: 40
    property int margin: 8
    // Aether fills these in
    property ShellScreen screen
    property bool vertical: false

    radius: height / 2
    color: Colours.palette.m3surface

    // any widget from any shell: "dms:...", "noctalia:...", "end4:...", "zenith:...", "aether:...", "user:..."
    // (max: a widget thicker than that is drawn smaller; a side bar also needs vertical: bar.vertical)
    RowLayout {
        anchors.left: parent.left
        anchors.leftMargin: 12
        anchors.verticalCenter: parent.verticalCenter
        spacing: 8

        BarPiece { piece: "aether:logo"; max: bar.thickness - 4 }
        BarPiece { piece: "end4:Workspaces"; max: bar.thickness - 4 }
    }

    // plain QML works too
    Text {
        anchors.centerIn: parent
        text: Qt.formatDateTime(clock.date, "ddd d MMM  HH:mm")
        color: Colours.palette.m3onSurface
        font.pixelSize: 14

        SystemClock {
            id: clock
            precision: SystemClock.Minutes
        }
    }

    RowLayout {
        anchors.right: parent.right
        anchors.rightMargin: 12
        anchors.verticalCenter: parent.verticalCenter
        spacing: 8

        BarPiece { piece: "dms:CpuMonitor"; max: bar.thickness - 4 }
        BarPiece { piece: "noctalia:Volume"; max: bar.thickness - 4 }
        BarPiece { piece: "aether:tray"; max: bar.thickness - 4 }
        BarPiece { piece: "aether:power"; max: bar.thickness - 4 }
    }
}
