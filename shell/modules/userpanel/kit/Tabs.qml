// Kit: tabs. Each child is one page; `titles` names them (and `icons`, Material Symbols names, if you like).
//   import qs.modules.userpanel.kit
//   Tabs {
//       width: 900; height: 360
//       titles: ["Music", "Clip", "Shell"]
//       icons: ["lyrics", "movie", "terminal"]
//       Lyrics {}
//       Video { source: "D:/Clips/intro.mp4" }
//       Console {}
//   }
// Only the open page is visible, so a Video in another tab is paused.
import QtQuick
import QtQuick.Layouts
import qs.components
import qs.services

Item {
    id: root

    property var titles: []
    property var icons: []
    property int current: 0
    property real barHeight: 40
    default property alias pages: stack.data

    implicitWidth: 640
    implicitHeight: 360

    Row {
        id: bar

        anchors.top: parent.top
        anchors.horizontalCenter: parent.horizontalCenter
        height: root.barHeight
        spacing: 6

        Repeater {
            model: root.titles

            Rectangle {
                id: tab

                required property var modelData
                required property int index
                readonly property bool on: root.current === index

                height: root.barHeight - 6
                width: label.implicitWidth + (icon.visible ? icon.implicitWidth + 6 : 0) + 28
                radius: height / 2
                color: on ? Colours.palette.m3secondaryContainer : (hover.containsMouse ? Qt.alpha(Colours.palette.m3onSurface, 0.08) : "transparent")

                Behavior on color {
                    ColorAnimation { duration: 150 }
                }

                Row {
                    anchors.centerIn: parent
                    spacing: 6

                    MaterialIcon {
                        id: icon

                        visible: !!(root.icons && root.icons[tab.index])
                        text: visible ? root.icons[tab.index] : ""
                        color: tab.on ? Colours.palette.m3onSecondaryContainer : Colours.palette.m3onSurfaceVariant
                        anchors.verticalCenter: parent.verticalCenter
                    }

                    StyledText {
                        id: label

                        text: String(tab.modelData)
                        color: tab.on ? Colours.palette.m3onSecondaryContainer : Colours.palette.m3onSurfaceVariant
                        anchors.verticalCenter: parent.verticalCenter
                    }
                }

                MouseArea {
                    id: hover

                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: root.current = tab.index
                }
            }
        }
    }

    StackLayout {
        id: stack

        anchors.top: bar.bottom
        anchors.topMargin: 8
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.bottom: parent.bottom
        currentIndex: root.current
    }
}
