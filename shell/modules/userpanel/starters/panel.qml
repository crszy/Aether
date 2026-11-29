// A blank panel made by the Aether Helper ("hotwire"). Save this file and the open panel rebuilds - no restart.
// Open / close it with the command you hotwired (type it in the launcher), or: qs ipc call user toggle __NAME__
//
// Where it sits:  position  center | top | bottom | left | right | top-left | top-right | bottom-left | bottom-right
//                 margin    gap to that edge        fullWidth / fullHeight   stretch across the screen
// Building blocks (import qs.modules.userpanel.kit):
//   Tabs { titles: ["A", "B"]; icons: ["lyrics", "movie"]; ...one child per tab... }
//   Lyrics {}   Lyrics { lines: 1 }          the song playing now (DMS lyrics)
//   Uptime {}   Uptime { of: "pc" }          how long Aether / the PC has been up
//   Video { source: "~/Videos/clip.mp4" }    an mp4 (muted + looping by default; muted: false for sound)
//   Console { shell: "pwsh" }                a small terminal box (one command per line; not vim/ssh)
// Colours come from Colours.palette (m3surface, m3primary, m3onSurface ...) so it follows your theme.
// `close()` closes the panel; `backdrop: 0` removes the dim behind it.
import QtQuick
import QtQuick.Layouts
import qs.components
import qs.services
import qs.modules.userpanel.kit

Rectangle {
    id: root

    property string panelName: ""
    property string position: "__POSITION__"
    property real margin: 0
    property bool fullWidth: false
    property real backdrop: 0.2
    signal close()

    implicitWidth: 720
    implicitHeight: 380
    radius: 24
    color: Colours.palette.m3surfaceContainer

    ColumnLayout {
        anchors.fill: parent
        anchors.margins: 20
        spacing: 12

        StyledText {
            text: "__NAME__"
            font.pointSize: 16
            font.bold: true
            color: Colours.palette.m3onSurface
        }

        StyledText {
            Layout.fillWidth: true
            Layout.fillHeight: true
            wrapMode: Text.Wrap
            color: Colours.palette.m3onSurfaceVariant
            text: "Empty panel. Open this file (Helper: edit panel __NAME__) and put your parts here - the list at the top shows what is ready to use."
        }

        Uptime {
            format: "Aether up %1"
            color: Colours.palette.m3outline
        }
    }
}
