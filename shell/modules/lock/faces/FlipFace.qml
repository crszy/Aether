// Split-flap clock. Modern: one dark card per pair. Vintage: a light card per digit with serif numbers in a case,
// like an old station clock.
import QtQuick
import QtQuick.Layouts

ColumnLayout {
    id: root

    required property Item clock
    property bool vintage: false

    readonly property var pal: clock.pal
    readonly property real u: clock.u
    readonly property var groups: [clock.hh, clock.mm].concat(clock.seconds ? [clock.ss] : [])

    spacing: 20 * u

    Rectangle {
        Layout.alignment: root.clock.side
        implicitWidth: cards.implicitWidth + (root.vintage ? 44 * root.u : 0)
        implicitHeight: cards.implicitHeight + (root.vintage ? 44 * root.u : 0)
        radius: 26 * root.u
        color: root.vintage ? root.pal.m3surfaceContainerLowest : "transparent"
        border.width: root.vintage ? Math.max(1, 2 * root.u) : 0
        border.color: root.pal.m3outlineVariant

        Row {
            id: cards

            anchors.centerIn: parent
            spacing: (root.vintage ? 26 : 18) * root.u

            Repeater {
                model: root.groups.length

                Row {
                    id: group

                    required property int index
                    readonly property string text: root.groups[index] ?? ""

                    spacing: 6 * root.u

                    Repeater {
                        model: root.vintage ? 2 : 1

                        FlipCard {
                            required property int index

                            width: (root.vintage ? 100 : 226) * root.u
                            height: (root.vintage ? 158 : 206) * root.u
                            value: root.vintage ? group.text.charAt(index) : group.text
                            card: root.vintage ? root.pal.m3inverseSurface : root.pal.m3surfaceContainerHigh
                            ink: root.vintage ? root.pal.m3inverseOnSurface : root.pal.m3onSurface
                            seam: root.vintage ? root.pal.m3surfaceContainerLowest : root.pal.m3surface
                            rad: (root.vintage ? 10 : 24) * root.u
                            px: (root.vintage ? 136 : 164) * root.u
                            family: root.vintage ? "Georgia" : root.clock.sans
                            weight: root.vintage ? 400 : 700
                        }
                    }
                }
            }
        }
    }
    FaceDate {
        Layout.alignment: root.clock.side
        clock: root.clock
        family: root.vintage ? "Georgia" : root.clock.sans
    }
}
