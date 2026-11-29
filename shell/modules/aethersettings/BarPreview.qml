// The bar as it will be: drawn from the same layout and the same numbers the shells read (bar-layout.json,
// aether-bar.json), with the real icons in the real order, at the real height, corner radius, gap and opacity.
// It is not a picture of a bar and it is never blank - move a widget or drag a slider and this changes with it.
import QtQuick
import qs.services as Cae

Item {
    id: root

    readonly property var lay: Cae.BarLayout.layout || ({
            start: [],
            center: [],
            end: []
        })
    readonly property var conf: Cae.BarFiles.aether || ({})
    readonly property real barH: conf.barHeight !== undefined ? Number(conf.barHeight) : 25
    readonly property real radius: Math.min(root.barH / 2, conf.radius !== undefined ? Number(conf.radius) : 12)
    readonly property real gap: conf.gap !== undefined ? Number(conf.gap) : 8
    readonly property real alpha: conf.barOpacity !== undefined ? Number(conf.barOpacity) : 0.8
    readonly property bool glass: Cae.WinSettings.glass === "liquid" && !Cae.WinSettings.distroMode
    readonly property real iconSize: Math.max(10, Math.min(20, root.barH * 0.58))

    property string now: Qt.formatTime(new Date(), "HH:mm")

    width: parent ? parent.width : 0
    height: 96

    Timer {
        interval: 10000
        running: root.visible
        repeat: true
        triggeredOnStart: true
        onTriggered: root.now = Qt.formatTime(new Date(), "HH:mm")
    }

    Rectangle {   // the desktop behind it, so translucency and corners are visible for what they are
        anchors.fill: parent
        radius: M3.rM
        clip: true
        color: M3.alpha(M3.primary, 0.16)

        Rectangle {
            width: parent.width * 0.55
            height: parent.height * 1.4
            x: parent.width * 0.1
            y: -parent.height * 0.3
            radius: width / 2
            color: M3.alpha(M3.primary, 0.42)
            opacity: 0.55
        }
        Rectangle {
            width: parent.width * 0.45
            height: parent.height * 1.2
            x: parent.width * 0.58
            y: parent.height * 0.1
            radius: width / 2
            color: M3.alpha(M3.secondaryContainer, 0.8)
            opacity: 0.45
        }

        Rectangle {   // the bar
            id: bar

            anchors.left: parent.left
            anchors.right: parent.right
            anchors.top: parent.top
            anchors.leftMargin: root.gap
            anchors.rightMargin: root.gap
            anchors.topMargin: 8
            height: root.barH
            radius: root.radius
            color: M3.alpha(M3.surface, root.glass ? root.alpha * 0.5 : root.alpha)
            border.width: root.glass ? 1 : 0
            border.color: M3.alpha(M3.ink, 0.18)

            component W: Icon {
                required property string wid
                name: Cae.BarLayout.iconOf(wid)
                size: root.iconSize
                color: M3.ink
            }

            component Zone: Row {
                required property string zone
                spacing: root.barH * 0.42
                                    Repeater {
                        model: (root.lay && root.lay[zone]) || []
                        Item {
                            id: atom

                            required property string modelData

                            width: inner.width
                            height: bar.height
                            Row {
                                id: inner

                                anchors.verticalCenter: parent.verticalCenter
                                spacing: 4
                                W {
                                    wid: atom.modelData
                                }
                                T {
                                    visible: atom.modelData === "clock"
                                    anchors.verticalCenter: parent.verticalCenter
                                    text: root.now
                                    font.pixelSize: Math.max(8, root.barH * 0.38)
                                    color: M3.ink
                                }
                            }
                        }
                    }
            }

            Zone {
                zone: "start"
                anchors.left: parent.left
                anchors.leftMargin: root.barH * 0.45
                anchors.verticalCenter: parent.verticalCenter
            }
            Zone {
                zone: "center"
                anchors.horizontalCenter: parent.horizontalCenter
                anchors.verticalCenter: parent.verticalCenter
            }
            Zone {
                zone: "end"
                anchors.right: parent.right
                anchors.rightMargin: root.barH * 0.45
                anchors.verticalCenter: parent.verticalCenter
            }

            T {   // told plainly, so nobody has to guess whether this is the real thing
                visible: !root.lay || ((root.lay.start || []).length + (root.lay.center || []).length + (root.lay.end || []).length) === 0
                anchors.centerIn: parent
                text: "the bar has no widgets yet - add one below"
                font.pixelSize: 11
                color: M3.inkDim
            }
        }
    }

    T {
        anchors.top: parent.top
        anchors.topMargin: 78
        anchors.left: parent.left
        width: parent.width
        text: "Aether's bar: " + Math.round(root.barH) + " px, corners " + Math.round(root.radius) + " px, gap "
            + Math.round(root.gap) + " px, opacity " + root.alpha.toFixed(2) + (root.glass ? ", liquid glass on" : "")
            + " - the same numbers the shell reads. Move a widget and this follows."
        font.pixelSize: 11
        color: M3.inkDim
        wrapMode: Text.WordWrap
    }
}
