// A cut-corner panel with a split-colour time and a bar that fills with the seconds.
import QtQuick
import QtQuick.Shapes
import qs.services

Item {
    id: root

    required property Item clock

    readonly property var pal: clock.pal
    readonly property real u: clock.u
    readonly property real cut: 30 * u

    implicitWidth: Math.max(digits.implicitWidth, 400 * u) + 72 * u
    implicitHeight: 264 * u

    Shape {
        anchors.fill: parent
        preferredRendererType: Shape.CurveRenderer

        ShapePath {
            strokeWidth: Math.max(1, 2 * root.u)
            strokeColor: root.pal.m3primary
            fillColor: Qt.alpha(root.pal.m3surfaceContainerLowest, 0.78)
            startX: root.cut
            startY: 0
            PathLine { x: root.width; y: 0 }
            PathLine { x: root.width; y: root.height - root.cut }
            PathLine { x: root.width - root.cut; y: root.height }
            PathLine { x: 0; y: root.height }
            PathLine { x: 0; y: root.cut }
            PathLine { x: root.cut; y: 0 }
        }
    }

    FaceText {
        x: 36 * root.u
        y: 20 * root.u
        text: "LOCKED"
        color: root.pal.m3primary
        style: Text.Normal
        px: 16 * root.u
        font.family: root.clock.mono
        font.weight: 700
        font.letterSpacing: 4 * root.u
    }
    FaceText {
        anchors.right: parent.right
        anchors.rightMargin: 36 * root.u
        y: 20 * root.u
        visible: root.clock.showDate
        text: Qt.formatDate(Time.date, "ddd dd.MM.yyyy").toUpperCase()
        color: root.pal.m3onSurfaceVariant
        style: Text.Normal
        px: 16 * root.u
        font.family: root.clock.mono
    }

    Repeater {
        model: [{ dx: -4, c: root.pal.m3tertiary, o: 0.7 }, { dx: 4, c: root.pal.m3primary, o: 0.7 }, { dx: 0, c: root.pal.m3onSurface, o: 1 }]

        FaceText {
            required property var modelData

            anchors.centerIn: parent
            anchors.horizontalCenterOffset: modelData.dx * root.u
            text: digits.text
            color: modelData.c
            opacity: modelData.o
            style: Text.Normal
            px: digits.px
            font.family: digits.font.family
            font.weight: digits.font.weight
        }
    }
    FaceText {
        id: digits

        visible: false
        text: root.clock.hms
        px: 138 * root.u
        font.family: root.clock.mono
        font.weight: 800
    }

    Row {
        id: bar

        readonly property real part: (root.width - 72 * root.u - 29 * spacing) / 30

        x: 36 * root.u
        anchors.bottom: parent.bottom
        anchors.bottomMargin: 26 * root.u
        spacing: 4 * root.u

        Repeater {
            model: 30

            Rectangle {
                required property int index

                width: bar.part
                height: 8 * root.u
                color: Number(root.clock.ss) >= index * 2 ? root.pal.m3primary : Qt.alpha(root.pal.m3onSurface, 0.14)
            }
        }
    }
}
