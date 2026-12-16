// Aether shell (AGPL-3.0-or-later). A progress ring (0-100) with an icon or text in the middle.
import QtQuick
import QtQuick.Shapes
import qs.services

Item {
    id: r
    property real value: 0             // 0-100
    property real size: 26
    property real thickness: 3
    property color colour: value > 85 ? AetherStyle.errorAccent : AetherStyle.primary
    property color track: Qt.alpha(AetherStyle.textMain, 0.15)
    property string icon: ""
    property string label: ""
    property real iconSize: size * 0.48
    property color iconColour: AetherStyle.textMain
    implicitWidth: size
    implicitHeight: size
    // follows `value` only when it moves 2 points or more, with a short tween: the stats tick every 2 s and a
    // 600 ms tween on every tick kept the whole bar redrawing a third of the time (choppy WM / Alt+Tab)
    property real shown: 0
    Component.onCompleted: shown = value
    onValueChanged: if (Math.abs(value - shown) >= 2) {
        sweepA.stop();
        shown = value;
    }
    // from 0 up to the value (`barMotion`, when a panel with the ring opens)
    readonly property bool sweeping: sweepA.running
    function sweep() { sweepA.restart(); }
    NumberAnimation { id: sweepA; target: r; property: "shown"; from: 0; to: r.value; duration: 750; easing.type: Easing.OutCubic }
    Behavior on shown { NumberAnimation { duration: 260; easing.type: Easing.OutCubic } }

    Shape {
        anchors.fill: parent
        preferredRendererType: Shape.CurveRenderer
        ShapePath {
            strokeColor: r.track
            strokeWidth: r.thickness
            fillColor: "transparent"
            capStyle: ShapePath.RoundCap
            PathAngleArc {
                centerX: r.size / 2
                centerY: r.size / 2
                radiusX: (r.size - r.thickness) / 2
                radiusY: radiusX
                startAngle: 0
                sweepAngle: 360
            }
        }
        ShapePath {
            strokeColor: r.colour
            strokeWidth: r.thickness
            fillColor: "transparent"
            capStyle: ShapePath.RoundCap
            PathAngleArc {
                centerX: r.size / 2
                centerY: r.size / 2
                radiusX: (r.size - r.thickness) / 2
                radiusY: radiusX
                startAngle: -90
                sweepAngle: 360 * Math.max(0, Math.min(100, r.shown)) / 100
            }
        }
    }
    ASym {
        visible: r.icon !== ""
        anchors.centerIn: parent
        text: r.icon
        size: r.iconSize
        color: r.iconColour
    }
    ATxt {
        visible: r.label !== ""
        anchors.centerIn: parent
        text: r.label
        font.pixelSize: r.size * 0.22
        font.weight: Font.Bold
    }
}
