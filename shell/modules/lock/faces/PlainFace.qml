// Big and thin: Aether's own lock clock.
import QtQuick
import QtQuick.Layouts

ColumnLayout {
    id: root

    required property Item clock

    spacing: 0

    FaceText {
        Layout.alignment: root.clock.side
        text: root.clock.hms
        color: root.clock.pal.m3onSurface
        px: 160 * root.clock.u
        font.weight: 200
        font.features: ({ "tnum": 1 })
    }
    FaceDate {
        Layout.alignment: root.clock.side
        clock: root.clock
        weight: 400
    }
}
