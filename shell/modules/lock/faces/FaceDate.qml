// The date line of a lock clock, on a small see-through pill so it reads on any wallpaper (pill: false = text only).
import QtQuick

Rectangle {
    id: root

    required property Item clock
    property bool pill: true
    property alias px: label.px
    property alias weight: label.font.weight
    property string family: clock.sans

    visible: clock.showDate
    implicitWidth: label.implicitWidth + (pill ? 36 * clock.u : 0)
    implicitHeight: label.implicitHeight + (pill ? 14 * clock.u : 0)
    radius: height / 2
    color: pill ? Qt.alpha(clock.pal.m3surfaceContainer, 0.72) : "transparent"

    FaceText {
        id: label

        anchors.centerIn: parent
        text: root.clock.day
        color: root.clock.pal.m3onSurface
        px: 20 * root.clock.u
        font.family: root.family
        font.weight: 500
    }
}
