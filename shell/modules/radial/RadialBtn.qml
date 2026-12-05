// Aether radial menu - a small pill button for the in-menu panels (AGPL-3.0-or-later, part of the Aether shell).
// A Material Symbols glyph and/or a label. "hold" makes it a press-and-hold button (a fill runs round it; letting go
// early does nothing) - for what cannot be undone, like shutting down or ending a task.
import QtQuick
import qs.services

Rectangle {
    id: b

    property string sym: ""
    property string text: ""
    property color accent: AetherStyle.primary
    property bool on: false
    property bool danger: false
    property int hold: 0          // ms to hold before it fires; 0 = a plain click
    property real fill: 0
    property real size: 34
    readonly property alias hovered: ma.containsMouse
    signal clicked

    readonly property color tone: danger ? AetherStyle.errorAccent : accent
    implicitHeight: size
    implicitWidth: row.implicitWidth + (text ? 26 : 0) + (text ? 0 : size - row.implicitWidth)
    radius: height / 2
    color: on ? Qt.rgba(tone.r, tone.g, tone.b, 0.9)
        : ma.containsMouse ? Qt.rgba(tone.r, tone.g, tone.b, 0.22) : Qt.rgba(1, 1, 1, 0.06)
    border.width: 1
    border.color: Qt.rgba(tone.r, tone.g, tone.b, on ? 1 : ma.containsMouse ? 0.7 : 0.25)
    scale: ma.pressed ? 0.94 : 1
    Behavior on scale { NumberAnimation { duration: 120; easing.type: Easing.OutCubic } }
    Behavior on color { ColorAnimation { duration: 140 } }

    // the hold fill
    Rectangle {
        visible: b.hold > 0 && b.fill > 0
        anchors.left: parent.left
        anchors.verticalCenter: parent.verticalCenter
        height: parent.height
        width: parent.width * b.fill
        radius: b.radius
        color: Qt.rgba(b.tone.r, b.tone.g, b.tone.b, 0.55)
    }
    Row {
        id: row
        anchors.centerIn: parent
        spacing: 6
        Text {
            visible: b.sym !== ""
            anchors.verticalCenter: parent.verticalCenter
            text: b.sym
            font.family: "Material Symbols Rounded"
            font.pixelSize: Math.round(b.size * 0.55)
            color: b.on ? AetherStyle.surface : b.danger ? AetherStyle.errorAccent : AetherStyle.textMain
        }
        Text {
            visible: b.text !== ""
            anchors.verticalCenter: parent.verticalCenter
            text: b.text
            font.pixelSize: Math.round(b.size * 0.38)
            font.weight: Font.Medium
            color: b.on ? AetherStyle.surface : AetherStyle.textMain
        }
    }
    NumberAnimation {
        id: holdAnim
        target: b; property: "fill"; from: 0; to: 1; duration: b.hold
        onFinished: if (b.fill >= 1) { b.fill = 0; b.clicked(); }
    }
    MouseArea {
        id: ma
        anchors.fill: parent
        hoverEnabled: true
        cursorShape: Qt.PointingHandCursor
        onPressed: if (b.hold > 0) holdAnim.restart()
        onReleased: {
            if (b.hold > 0) {
                holdAnim.stop();
                b.fill = 0;
            }
        }
        onClicked: if (b.hold <= 0) b.clicked()
    }
}
