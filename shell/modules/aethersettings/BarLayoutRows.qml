pragma ComponentBehavior: Bound

// The one bar layout. Three zones, each a line of chips.
//   Click a widget     pick it up (it stays on the bar - nothing is deleted)
//   Click another      put it just before that one - the reorder, and it works across zones
//   Click a zone name  put it at the end of that zone
//   ×  on the chip     take that widget off the bar
//   Escape             put a picked-up widget back (the window's own Escape does this first, see
//                      AetherSettingsWindow.qml - it only clears the search or closes when nothing is held)
// A widget can only be in one zone, so nothing can appear twice. No row asks which shell: this writes
// ~/.config/caelestia/bar-layout.json and BarLayout translates it into every bar's own file.
import QtQuick
import qs.services as Cae

Column {
    id: root

    readonly property string held: Cae.BarLayout.heldId

    function pick(zoneName: string, id: string): void {
        Cae.BarLayout.pick(zoneName, id);
    }

    function dropAtEnd(zoneName: string): void {
        Cae.BarLayout.dropAtEnd(zoneName);
    }

    width: parent ? parent.width : 0
    spacing: 10

    SectionTitle {
        text: "Bar layout"
        sub: root.held.length > 0
            ? "Moving " + Cae.BarLayout.label(root.held) + " - click where it should go, click a zone's name for the end, or Escape to put it back."
            : "Click a widget to pick it up, click another to drop it there, click a zone's name to put it at the end, and × to take it off the bar."
    }

    Repeater {
        model: Cae.BarLayout.zoneNames

        Rectangle {
            id: zoneCard

            required property var modelData

            property bool adding: false

            width: root.width
            height: inner.height + 28
            radius: M3.rM
            color: M3.surfaceC
            border.width: root.held.length > 0 ? 1 : 0
            border.color: M3.alpha(M3.primary, 0.5)

            Column {
                id: inner

                anchors.left: parent.left
                anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter
                anchors.margins: 14
                spacing: 8

                T {   // the zone's name is also the "put it at the end" target
                    text: zoneCard.modelData.label + (root.held.length > 0 ? "   ← put at the end" : "")
                    font.pixelSize: 14
                    font.weight: Font.Medium
                    color: root.held.length > 0 ? M3.primary : M3.ink

                    MouseArea {
                        anchors.fill: parent
                        cursorShape: root.held.length > 0 ? Qt.PointingHandCursor : Qt.ArrowCursor
                        onClicked: root.dropAtEnd(zoneCard.modelData.key)
                    }
                }

                Flow {
                    width: parent.width
                    spacing: 8

                    Repeater {
                        model: Cae.BarLayout.zoneItems(zoneCard.modelData.key)

                        Rectangle {
                            id: chip

                            required property string modelData

                            readonly property string why: Cae.BarLayout.note(chip.modelData)
                            readonly property bool isHeld: root.held === chip.modelData

                            width: chipRow.implicitWidth + 26
                            height: 30
                            radius: 15
                            color: chip.isHeld ? M3.alpha(M3.primary, 0.45)
                                : chipMa.containsMouse ? M3.alpha(M3.primary, 0.30) : M3.alpha(M3.primary, 0.16)
                            border.width: chip.isHeld || chip.why.length > 0 ? 1 : 0
                            border.color: chip.isHeld ? M3.primary : M3.alpha(M3.ink, 0.25)

                            // the whole chip picks up; the × on top of it takes the widget off
                            MouseArea {
                                id: chipMa
                                anchors.fill: parent
                                hoverEnabled: true
                                cursorShape: Qt.PointingHandCursor
                                onClicked: root.pick(zoneCard.modelData.key, chip.modelData)
                            }

                            Row {
                                id: chipRow

                                anchors.centerIn: parent
                                spacing: 8

                                Icon {   // the icon it draws with on the bar
                                    anchors.verticalCenter: parent.verticalCenter
                                    name: Cae.BarLayout.iconOf(chip.modelData)
                                    size: 14
                                    color: M3.ink
                                }

                                T {
                                    anchors.verticalCenter: parent.verticalCenter
                                    text: Cae.BarLayout.label(chip.modelData) + (chip.isHeld ? "  ⇢" : "")
                                    font.pixelSize: 12
                                }

                                T {   // the visible remove
                                    id: xText
                                    anchors.verticalCenter: parent.verticalCenter
                                    text: "×"
                                    font.pixelSize: 15
                                    color: xMa.containsMouse ? M3.ink : M3.inkDim

                                    MouseArea {
                                        id: xMa
                                        anchors.fill: parent
                                        anchors.margins: -7
                                        hoverEnabled: true
                                        cursorShape: Qt.PointingHandCursor
                                        onClicked: Cae.BarLayout.remove(zoneCard.modelData.key, chip.modelData)
                                    }
                                }
                            }
                        }
                    }

                    Rectangle {   // add
                        width: addText.implicitWidth + 26
                        height: 30
                        radius: 15
                        color: addMa.containsMouse ? M3.alpha(M3.ink, 0.16) : M3.alpha(M3.ink, 0.07)

                        T {
                            id: addText
                            anchors.centerIn: parent
                            text: zoneCard.adding ? "close" : "＋ add"
                            font.pixelSize: 12
                            color: M3.inkDim
                        }
                        MouseArea {
                            id: addMa
                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onClicked: zoneCard.adding = !zoneCard.adding
                        }
                    }
                }

                Flow {   // the free widgets
                    width: parent.width
                    spacing: 8
                    visible: zoneCard.adding

                    Repeater {
                        model: Cae.BarLayout.available()

                        Rectangle {
                            id: freeChip

                            required property string modelData

                            readonly property string why: Cae.BarLayout.note(freeChip.modelData)

                            width: freeText.implicitWidth + 22
                            height: 28
                            radius: 14
                            color: freeMa.containsMouse ? M3.alpha(M3.primary, 0.22) : M3.alpha(M3.ink, 0.05)

                            T {
                                id: freeText
                                anchors.centerIn: parent
                                text: Cae.BarLayout.label(freeChip.modelData) + (freeChip.why.length > 0 ? " · " + freeChip.why : "")
                                font.pixelSize: 11
                                color: M3.inkDim
                            }
                            MouseArea {
                                id: freeMa
                                anchors.fill: parent
                                hoverEnabled: true
                                cursorShape: Qt.PointingHandCursor
                                onClicked: Cae.BarLayout.add(zoneCard.modelData.key, freeChip.modelData)
                            }
                        }
                    }
                }
            }
        }
    }
}
