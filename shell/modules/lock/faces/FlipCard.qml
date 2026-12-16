// One split-flap card: when the text changes, the top half falls forward and shows the new text underneath.
import QtQuick

Item {
    id: root

    property string value: ""
    property string was: value          // what the card shows until the flap has fallen
    property color card: "black"
    property color ink: "white"
    property color seam: "black"
    property real rad: 16
    property real px: 100
    property string family: ""
    property int weight: 700
    property bool ready: false
    property real turn: 180             // 0..90 the old top half falls, 90..180 the new bottom half lands

    Component.onCompleted: {
        root.was = root.value;
        root.ready = true;
    }
    onValueChanged: if (ready) fall.restart()

    component Half: Item {
        id: half

        property string text: ""
        property bool upper: true
        property real shade: 0

        width: root.width
        height: root.height / 2
        y: upper ? 0 : root.height / 2
        clip: true

        Rectangle {
            y: half.upper ? 0 : -half.height
            width: root.width
            height: root.height
            radius: root.rad
            color: half.upper ? Qt.lighter(root.card, 1.08) : root.card

            FaceText {
                anchors.centerIn: parent
                text: half.text
                color: root.ink
                style: Text.Normal
                px: root.px
                font.family: root.family || Qt.application.font.family
                font.weight: root.weight
                font.features: ({ "tnum": 1, "lnum": 1 })
            }
            Rectangle {
                anchors.fill: parent
                radius: root.rad
                color: "black"
                opacity: half.shade
            }
        }
    }

    Half { text: root.value }
    Half { text: fall.running ? root.was : root.value; upper: false }
    Half {
        visible: root.turn < 90
        text: root.was
        shade: root.turn / 90 * 0.35
        transform: Rotation {
            origin.x: root.width / 2
            origin.y: root.height / 2
            axis { x: 1; y: 0; z: 0 }
            angle: -root.turn
        }
    }
    Half {
        visible: root.turn >= 90 && root.turn < 180
        text: root.value
        upper: false
        shade: (180 - root.turn) / 90 * 0.35
        transform: Rotation {
            origin.x: root.width / 2
            origin.y: 0
            axis { x: 1; y: 0; z: 0 }
            angle: 180 - root.turn
        }
    }
    Rectangle {
        anchors.verticalCenter: parent.verticalCenter
        width: parent.width
        height: Math.max(1, root.height * 0.012)
        color: root.seam
    }

    SequentialAnimation {
        id: fall

        NumberAnimation { target: root; property: "turn"; from: 0; to: 90; duration: 170; easing.type: Easing.InQuad }
        NumberAnimation { target: root; property: "turn"; from: 90; to: 180; duration: 230; easing.type: Easing.OutBounce; easing.amplitude: 0.5 }
        ScriptAction { script: root.was = root.value }
    }
}
