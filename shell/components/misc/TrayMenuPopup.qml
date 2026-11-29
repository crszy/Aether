// A tray icon's menu, for the bars that don't draw one of their own. The bar gives it its colours.
pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Hyprland

PopupWindow {
    id: root

    property color background: "#1e1e1e"
    property color foreground: "#eeeeee"
    property color hover: Qt.alpha(foreground, 0.1)
    property color outline: Qt.alpha(foreground, 0.2)
    property real radius: 10
    property string fontFamily: Qt.application.font.family
    property int fontSize: 13
    property int edges: Edges.Bottom // the side of the icon the menu opens on
    property var extraActions: [] // the bar's own entries under the app's: [{ label: string, run: function }]

    property var trayItem: null
    property var stack: [] // the submenus gone into

    function openFor(item: var, anchorItem: Item): void {
        const again = visible && trayItem === item;
        close();
        // Windows: asks the app for its menu; false when the app shows its own
        if (again || !item.openMenu())
            return;

        trayItem = item;
        anchor.item = anchorItem;
        visible = true;
        surface.forceActiveFocus();
    }

    function close(): void {
        visible = false;
        stack = [];
        trayItem = null;
    }

    anchor.edges: root.edges
    anchor.gravity: root.edges
    implicitWidth: 260
    implicitHeight: Math.min(column.implicitHeight + 12, 640)
    color: "transparent"
    visible: false

    // Windows: the app's menu turned out to be one only the app can show
    Connections {
        target: root.trayItem
        ignoreUnknownSignals: true

        function onHasMenuChanged(): void {
            if (!root.trayItem?.menu)
                root.close();
        }
    }

    HyprlandFocusGrab {
        active: root.visible
        windows: [root, root.anchor.item?.QsWindow.window].filter(w => !!w)
        onCleared: root.close()
    }

    QsMenuOpener {
        id: opener

        menu: root.stack.length > 0 ? root.stack[root.stack.length - 1] : (root.trayItem?.menu ?? null)
    }

    component MenuRow: Rectangle {
        id: row

        property string label
        property string mark: ""
        property bool submenu: false
        property bool usable: true

        signal clicked

        width: column.width
        height: 32
        radius: Math.max(0, root.radius - 4)
        color: area.containsMouse && usable ? root.hover : "transparent"

        Text {
            x: 8
            anchors.verticalCenter: parent.verticalCenter
            text: row.mark
            color: root.foreground
            font.family: root.fontFamily
            font.pixelSize: root.fontSize
        }

        Text {
            x: 28
            width: parent.width - 48
            anchors.verticalCenter: parent.verticalCenter
            elide: Text.ElideRight
            textFormat: Text.PlainText
            text: row.label
            color: root.foreground
            opacity: row.usable ? 1 : 0.45
            font.family: root.fontFamily
            font.pixelSize: root.fontSize
        }

        Text {
            visible: row.submenu
            anchors.right: parent.right
            anchors.rightMargin: 10
            anchors.verticalCenter: parent.verticalCenter
            text: "›"
            color: root.foreground
            font.pixelSize: root.fontSize + 3
        }

        MouseArea {
            id: area

            anchors.fill: parent
            hoverEnabled: true
            enabled: row.usable
            cursorShape: Qt.PointingHandCursor
            onClicked: row.clicked()
        }
    }

    component Line: Item {
        width: column.width
        height: 9

        Rectangle {
            anchors.centerIn: parent
            width: parent.width - 16
            height: 1
            color: root.outline
        }
    }

    Rectangle {
        id: surface

        anchors.fill: parent
        radius: root.radius
        color: root.background
        border.width: 1
        border.color: root.outline
        focus: true

        Keys.onEscapePressed: {
            if (root.stack.length > 0)
                root.stack = root.stack.slice(0, -1);
            else
                root.close();
        }

        Flickable {
            anchors.fill: parent
            anchors.margins: 6
            contentHeight: column.implicitHeight
            boundsBehavior: Flickable.StopAtBounds
            clip: true

            Column {
                id: column

                width: parent.width

                MenuRow {
                    visible: root.stack.length > 0
                    mark: "‹"
                    label: root.stack.length > 0 ? root.stack[root.stack.length - 1].text : ""
                    onClicked: root.stack = root.stack.slice(0, -1)
                }

                Repeater {
                    model: opener.children

                    Loader {
                        id: entry

                        required property var modelData

                        sourceComponent: modelData.isSeparator ? separator : item

                        Component {
                            id: separator

                            Line {}
                        }

                        Component {
                            id: item

                            MenuRow {
                                label: entry.modelData.text
                                mark: entry.modelData.checkState !== Qt.Checked ? "" : entry.modelData.buttonType === QsMenuButtonType.RadioButton ? "●" : "✓"
                                submenu: entry.modelData.hasChildren
                                usable: entry.modelData.enabled
                                onClicked: {
                                    if (entry.modelData.hasChildren) {
                                        root.stack = root.stack.concat([entry.modelData]);
                                    } else {
                                        entry.modelData.triggered();
                                        root.close();
                                    }
                                }
                            }
                        }
                    }
                }

                Line {
                    visible: root.extraActions.length > 0
                }

                Repeater {
                    model: root.extraActions

                    MenuRow {
                        required property var modelData

                        label: modelData.label
                        onClicked: {
                            modelData.run();
                            root.close();
                        }
                    }
                }
            }
        }
    }
}
