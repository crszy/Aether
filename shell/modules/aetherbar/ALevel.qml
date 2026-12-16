// Aether shell (AGPL-3.0-or-later). A level line to drag, 0 to 1.
import QtQuick
import qs.services

Item {
    id: lv
    property real value: 0
    property bool dim: false
    signal moved(real v)
    implicitHeight: 20
    Rectangle {
        anchors.verticalCenter: parent.verticalCenter
        width: parent.width
        height: lm.containsMouse || lm.pressed ? 8 : 5
        radius: height / 2
        color: Qt.alpha(AetherStyle.textMain, 0.14)
        Behavior on height { NumberAnimation { duration: 120 } }
        Rectangle {
            width: Math.max(parent.height, parent.width * Math.max(0, Math.min(1, lv.value)))
            height: parent.height
            radius: height / 2
            color: lv.dim ? Qt.alpha(AetherStyle.textMain, 0.35) : AetherStyle.primary
        }
    }
    MouseArea {
        id: lm
        anchors.fill: parent
        hoverEnabled: true
        preventStealing: true
        cursorShape: Qt.PointingHandCursor
        function put(x) { lv.moved(Math.max(0, Math.min(1, x / width))); }
        onPressed: m => put(m.x)
        onPositionChanged: m => { if (pressed) put(m.x); }
    }
}
