pragma ComponentBehavior: Bound

// Your own whole bar: windows.json "mixBar": "user:<Name>" = ~/.config/caelestia/user/bars/<Name>.qml, one per
// monitor. The file is one visual item; Aether stretches it along the edge it asks for and keeps windows off it.
// It may set (all optional):
//   property string position: "top"     top | bottom | left | right
//   property int thickness: 38          the bar's height (its width on a side bar)
//   property int margin: 0              gap to the screen edge and to both ends
//   property bool reserve: true         false = windows go under the bar
// and is given, if it declares them: `property ShellScreen screen`, `property bool vertical`.
// Put any shell's widgets on it with BarPiece (import qs.modules.userpanel.kit). Saving the file reloads it; a
// file with a mistake shows the error where the bar would be.
import QtQuick
import Quickshell
import Quickshell.Wayland
import qs.components.containers
import qs.services

Scope {
    id: scope

    readonly property string name: UserExt.userName(WinSettings.mixBar)

    Variants {
        model: scope.name === "" ? [] : Quickshell.screens

        StyledWindow {
            id: win

            required property ShellScreen modelData

            readonly property string pos: ["top", "bottom", "left", "right"].includes(piece.item?.position) ? piece.item.position : "top"
            readonly property bool vertical: pos === "left" || pos === "right"
            readonly property int margin: Math.max(0, Number(piece.item?.margin ?? 0) || 0)
            readonly property int thick: piece.error !== "" ? piece.implicitHeight + 12 : Math.max(8, Number(piece.item?.thickness ?? 38) || 38)
            readonly property bool reserve: piece.ready && (piece.item.reserve ?? true) === true

            screen: modelData
            name: "aether-user-bar"
            WlrLayershell.layer: WlrLayer.Top
            WlrLayershell.keyboardFocus: WlrKeyboardFocus.None
            exclusionMode: reserve ? ExclusionMode.Normal : ExclusionMode.Ignore
            exclusiveZone: reserve ? thick + margin : 0

            anchors.top: pos !== "bottom"
            anchors.bottom: pos !== "top"
            anchors.left: pos !== "right"
            anchors.right: pos !== "left"
            implicitWidth: thick + margin
            implicitHeight: thick + margin

            UserPiece {
                id: piece

                kind: "bars"
                name: scope.name
                fill: true
                context: ({ screen: win.modelData, vertical: win.vertical })
                anchors.fill: parent
                anchors.topMargin: win.pos === "bottom" ? 0 : win.margin
                anchors.bottomMargin: win.pos === "top" ? 0 : win.margin
                anchors.leftMargin: win.pos === "right" ? 0 : win.margin
                anchors.rightMargin: win.pos === "left" ? 0 : win.margin
            }
        }
    }
}
