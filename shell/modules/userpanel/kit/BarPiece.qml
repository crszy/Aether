// Any bar widget from any shell, for your own bars (user/bars/<Name>.qml) or anywhere else:
//   BarPiece { piece: "dms:CpuMonitor" }       DankMaterialShell's      BarPiece { piece: "noctalia:Tray" }
//   BarPiece { piece: "end4:Workspaces" }      end-4's                  BarPiece { piece: "zenith:Resources" }
//   BarPiece { piece: "aether:rings" }         the Aether bar's         BarPiece { piece: "user:Profile" }   yours
// The names: Aether Settings > Bar > "Add a widget", or modules/rice/pieceCatalog.js. `vertical: true` in a side bar.
// `max`: a widget thicker than this is drawn smaller (0 = its own size).
import QtQuick
import Quickshell
import "../../bar/pieces"

Item {
    id: root

    property string piece: ""
    property bool vertical: false
    property real max: 0
    property ShellScreen screen: QsWindow.window?.screen ?? null

    readonly property real across: vertical ? mix.implicitWidth : mix.implicitHeight
    readonly property real fit: max > 0 && across > max ? max / across : 1

    implicitWidth: mix.implicitWidth * fit
    implicitHeight: mix.implicitHeight * fit

    MixPiece {
        id: mix

        anchors.centerIn: parent
        scale: root.fit
        vertical: root.vertical
        pieceId: root.piece
        screen: root.screen
    }
}
