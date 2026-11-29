pragma ComponentBehavior: Bound

// A miniature of what Super+W will open. It goes through the same PickerLayout the real panel uses, so edge,
// depth, size, shape, surface and dim are literally the same code - they cannot drift apart. Only the content
// differs: here it is a drawing of thumbnails plus the ">wallpaper" bar, because the real launcher panel would
// pull the whole launcher and its wallpaper list into the settings window.
import QtQuick
import qs.services as Cae
import qs.modules.launcher

Item {
    id: root

    implicitHeight: 190
    implicitWidth: parent ? parent.width : 600

    Rectangle {   // the screen, with a hint of a desktop
        id: screen

        anchors.fill: parent
        radius: M3.rM
        color: M3.surfaceC
        clip: true

        Row {
            anchors.fill: parent
            anchors.margins: 10
            spacing: 8

            Repeater {
                model: 3

                Rectangle {
                    width: (screen.width - 44) / 3
                    height: screen.height - 20
                    radius: M3.rS
                    color: M3.alpha(M3.primary, 0.10 + index * 0.04)
                }
            }
        }

        PickerLayout {
            anchors.fill: parent
            padding: 10
            margin: 14
            surfaceColour: M3.surfaceHigh
            outlineColour: M3.outline
            accentColour: M3.primary

            Item {   // the drawn panel content
                width: 300
                height: 92

                Row {
                    id: thumbs

                    anchors.horizontalCenter: parent.horizontalCenter
                    anchors.top: parent.top
                    anchors.topMargin: 12
                    spacing: 6

                    Repeater {
                        model: 5

                        Rectangle {
                            width: (parent.parent.width - 40) / 5
                            height: width * 0.66
                            radius: Math.min(6, M3.rS)
                            color: M3.alpha(M3.primary, 0.18 + (index === 2 ? 0.25 : 0))
                            border.width: index === 2 ? 1.5 : 0
                            border.color: M3.primary
                        }
                    }
                }

                Rectangle {   // the search bar with the query that opens Caelestia's gallery
                    anchors.horizontalCenter: parent.horizontalCenter
                    anchors.bottom: parent.bottom
                    width: parent.width - 30
                    height: 18
                    radius: 9
                    color: M3.alpha(M3.ink, 0.10)

                    Text {
                        anchors.left: parent.left
                        anchors.leftMargin: 8
                        anchors.verticalCenter: parent.verticalCenter
                        text: ">wallpaper"
                        font.pixelSize: 9
                        color: M3.inkDim
                    }
                }
            }
        }
    }
}
