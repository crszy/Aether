// The date on top and bold, slightly see-through digits under it, like a Mac's lock screen. stretch > 1 pulls the
// digits tall.
import QtQuick
import QtQuick.Layouts

ColumnLayout {
    id: root

    required property Item clock
    property real stretch: 1

    spacing: 2 * clock.u

    FaceDate {
        Layout.alignment: root.clock.side
        clock: root.clock
        px: 25 * root.clock.u
        weight: 600
        pill: false
    }
    Item {
        Layout.alignment: root.clock.side
        implicitWidth: digits.implicitWidth
        implicitHeight: 112 * root.clock.u * root.stretch + 22 * root.clock.u

        FaceText {
            id: digits

            anchors.centerIn: parent
            text: root.clock.hh + ":" + root.clock.mm
            color: Qt.alpha(root.clock.pal.m3onSurface, root.stretch > 1 ? 0.72 : 0.86)
            px: 150 * root.clock.u
            font.weight: 700
            font.letterSpacing: -2 * root.clock.u
            font.features: ({ "tnum": 1 })
            transform: Scale {
                origin.y: digits.height / 2
                yScale: root.stretch
            }
        }
    }
}
