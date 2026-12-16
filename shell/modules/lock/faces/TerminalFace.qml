// A terminal window that just ran `date`: block digits with a shadow, and a cursor waiting under them.
import QtQuick
import QtQuick.Layouts

Rectangle {
    id: root

    required property Item clock

    readonly property var pal: clock.pal
    readonly property real u: clock.u
    readonly property var digits: ({
        "0": ["1111", "1001", "1001", "1001", "1111"],
        "1": ["0110", "0010", "0010", "0010", "0111"],
        "2": ["1111", "0001", "1111", "1000", "1111"],
        "3": ["1111", "0001", "0111", "0001", "1111"],
        "4": ["1001", "1001", "1111", "0001", "0001"],
        "5": ["1111", "1000", "1111", "0001", "1111"],
        "6": ["1111", "1000", "1111", "1001", "1111"],
        "7": ["1111", "0001", "0001", "0001", "0001"],
        "8": ["1111", "1001", "1111", "1001", "1111"],
        "9": ["1111", "1001", "1111", "0001", "1111"],
        ":": ["0", "1", "0", "1", "0"]
    })

    implicitWidth: col.implicitWidth + 68 * u
    implicitHeight: col.implicitHeight + 52 * u
    radius: 14 * u
    color: Qt.alpha(pal.m3surfaceContainerLowest, 0.84)
    border.width: 1
    border.color: Qt.alpha(pal.m3outlineVariant, 0.7)

    component Line: FaceText {
        style: Text.Normal
        px: 19 * root.u
        color: root.pal.m3onSurface
        font.family: root.clock.mono
    }

    ColumnLayout {
        id: col

        anchors.centerIn: parent
        spacing: 20 * root.u

        RowLayout {
            spacing: 10 * root.u

            Line { text: "~"; color: root.pal.m3tertiary }
            Line { text: "❯"; color: root.pal.m3primary }
            Line { text: root.clock.seconds ? "date +%T" : "date +%R" }
        }
        Item {
            implicitWidth: front.implicitWidth + shadow.x
            implicitHeight: front.implicitHeight + shadow.y

            DotText {
                id: shadow

                x: 8 * root.u
                y: 8 * root.u
                text: front.text
                glyphs: root.digits
                cell: front.cell
                gap: front.gap
                lit: Qt.alpha(root.pal.m3primary, 0.28)
            }
            DotText {
                id: front

                text: root.clock.hms
                glyphs: root.digits
                cell: Math.max(1, Math.round(26 * root.u))
                gap: 0
                lit: root.pal.m3primary
            }
        }
        RowLayout {
            spacing: 10 * root.u

            Line { visible: root.clock.showDate; text: root.clock.day; color: root.pal.m3onSurfaceVariant }
            Line { visible: !root.clock.showDate; text: "❯"; color: root.pal.m3primary }
            Rectangle {
                implicitWidth: 11 * root.u
                implicitHeight: 22 * root.u
                color: root.pal.m3primary
                opacity: Number(root.clock.ss) % 2 ? 0 : 1
            }
        }
    }
}
