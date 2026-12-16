// A dot-matrix board: round lamps on a dark plate, the unlit ones just visible.
import QtQuick
import QtQuick.Layouts

ColumnLayout {
    id: root

    required property Item clock

    spacing: 26 * clock.u

    Rectangle {
        Layout.alignment: root.clock.side
        implicitWidth: dots.implicitWidth + 64 * root.clock.u
        implicitHeight: dots.implicitHeight + 64 * root.clock.u
        radius: 24 * root.clock.u
        color: Qt.alpha(root.clock.pal.m3surfaceContainerLowest, 0.84)

        DotText {
            id: dots

            anchors.centerIn: parent
            text: root.clock.hms
            cell: 19 * root.clock.u
            gap: 6 * root.clock.u
            rad: cell / 2
            lit: root.clock.pal.m3primary
            unlit: Qt.alpha(root.clock.pal.m3onSurface, 0.1)
            glyphs: ({
                "0": ["01110", "10001", "10001", "10001", "10001", "10001", "01110"],
                "1": ["00100", "01100", "00100", "00100", "00100", "00100", "01110"],
                "2": ["01110", "10001", "00001", "00110", "01000", "10000", "11111"],
                "3": ["11110", "00001", "00001", "01110", "00001", "00001", "11110"],
                "4": ["10001", "10001", "10001", "11111", "00001", "00001", "00001"],
                "5": ["11111", "10000", "11110", "00001", "00001", "10001", "01110"],
                "6": ["01110", "10000", "10000", "11110", "10001", "10001", "01110"],
                "7": ["11111", "00001", "00010", "00100", "00100", "01000", "01000"],
                "8": ["01110", "10001", "10001", "01110", "10001", "10001", "01110"],
                "9": ["01110", "10001", "10001", "01111", "00001", "00001", "01110"],
                ":": ["0", "0", "1", "0", "1", "0", "0"]
            })
        }
    }
    FaceDate {
        Layout.alignment: root.clock.side
        clock: root.clock
    }
}
