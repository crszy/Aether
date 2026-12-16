// Hours over minutes, heavy and tight; the minutes wear the wallpaper's colour.
import QtQuick
import QtQuick.Layouts

ColumnLayout {
    id: root

    required property Item clock

    spacing: 14 * clock.u

    Repeater {
        model: 2

        // the text box is taller than its digits: this row is only as high as the digits
        Item {
            id: line

            required property int index

            Layout.alignment: root.clock.side
            implicitWidth: digits.implicitWidth
            implicitHeight: 178 * root.clock.u

            FaceText {
                id: digits

                anchors.centerIn: parent
                text: line.index ? root.clock.mm : root.clock.hh
                color: line.index ? root.clock.pal.m3primary : root.clock.pal.m3onSurface
                px: 236 * root.clock.u
                font.weight: 800
                font.letterSpacing: -6 * root.clock.u
                font.features: ({ "tnum": 1 })
            }
        }
    }
    FaceDate {
        Layout.alignment: root.clock.side
        clock: root.clock
    }
}
