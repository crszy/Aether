// Puts the chosen lock clock on the screen: where it sits (windows.json "lockFacePlace"), how big it is
// ("lockFaceSize"), and how it slides in and out. It shrinks by itself when it would reach the password pill
// (0.62 of the height) or leave the screen.
import QtQuick
import QtQuick.Effects
import qs.services

Item {
    id: root

    property bool on: true              // false = slide away (unlocking)
    property var decel: [0.05, 0.7, 0.1, 1, 1, 1]
    property var accel: [0.3, 0, 0.8, 0.15, 1, 1]

    readonly property string place: WinSettings.lockFacePlace
    readonly property bool side: place === "left" || place === "right"
    readonly property real u: height / 1080
    readonly property real margin: 72 * u
    // the room it may use: above the password pill, or beside it
    readonly property real roomW: side ? width * 0.36 : width * 0.88
    readonly property real roomH: height * (side ? 0.5 : 0.45)
    readonly property real size: Math.max(0.5, Math.min(1.6, Number(WinSettings.lockFaceSize) || 1))
    readonly property real fit: Math.min(1, roomW / Math.max(1, face.implicitWidth), roomH / Math.max(1, face.implicitHeight))
    readonly property real faceW: face.implicitWidth * fit
    readonly property real faceH: face.implicitHeight * fit

    LockFace {
        id: face

        u: root.u * root.size
        side: root.place === "left" ? Qt.AlignLeft : root.place === "right" ? Qt.AlignRight : Qt.AlignHCenter
        transformOrigin: Item.TopLeft
        scale: root.fit
        x: root.place === "left" ? root.margin : root.place === "right" ? root.width - root.margin - root.faceW : (root.width - root.faceW) / 2
        y: root.side || root.place === "center" ? root.height * 0.36 - root.faceH / 2 : root.height * 0.14
        opacity: root.on ? 1 : 0

        // a soft shadow, so thin text and the date stay readable on a bright wallpaper
        layer.enabled: true
        layer.smooth: true
        layer.effect: MultiEffect {
            shadowEnabled: true
            shadowColor: Colours.palette.m3shadow
            shadowOpacity: 0.75
            shadowBlur: 0.7
            blurMax: 40
            shadowVerticalOffset: 2 * root.u
        }

        transform: Translate {
            y: root.on ? 0 : -32

            Behavior on y {
                NumberAnimation { duration: 280; easing.type: Easing.BezierSpline; easing.bezierCurve: root.on ? root.decel : root.accel }
            }
        }

        Behavior on opacity {
            NumberAnimation { duration: 220 }
        }
    }
}
