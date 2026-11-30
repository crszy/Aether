// Aether shell (AGPL-3.0-or-later). A round (or pill, with a label) button that squashes when pressed.
import QtQuick
import qs.services

Rectangle {
    id: b
    property string icon: ""
    property string label: ""
    property real size: 34
    property bool on: false
    property bool big: false
    property color base: AetherStyle.textMain
    signal clicked(var mouse)
    implicitWidth: label === "" ? size : row.implicitWidth + 24
    implicitHeight: size
    width: implicitWidth
    height: implicitHeight
    radius: height / 2
    color: on || big ? AetherStyle.primary : m.containsMouse ? Qt.alpha(base, 0.16) : Qt.alpha(base, 0.08)
    Behavior on color { ColorAnimation { duration: 150 } }
    scale: m.pressed ? 0.9 : m.containsMouse ? 1.05 : 1
    Behavior on scale { NumberAnimation { duration: 220; easing.type: Easing.OutBack; easing.overshoot: 2 } }
    Row {
        id: row
        anchors.centerIn: parent
        spacing: 6
        ASym {
            visible: b.icon !== ""
            text: b.icon
            size: b.size * (b.label === "" ? 0.55 : 0.5)
            fill: b.on || b.big ? 1 : 0
            color: b.on || b.big ? AetherStyle.palette.m3onPrimary : b.base
            anchors.verticalCenter: parent.verticalCenter
        }
        ATxt {
            visible: b.label !== ""
            text: b.label
            font.pixelSize: 12
            font.weight: Font.Medium
            color: b.on || b.big ? AetherStyle.palette.m3onPrimary : b.base
            anchors.verticalCenter: parent.verticalCenter
        }
    }
    MouseArea {
        id: m
        anchors.fill: parent
        hoverEnabled: true
        cursorShape: Qt.PointingHandCursor
        acceptedButtons: Qt.LeftButton | Qt.RightButton
        onClicked: e => b.clicked(e)
    }
}
