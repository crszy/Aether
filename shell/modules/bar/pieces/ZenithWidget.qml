// Mix & match bar piece: a Zenith bar widget ("zenith:<Widget>"). Zenith's widgets are made for a horizontal
// top bar only, so in a side bar they are turned on their side.
import QtQuick
import Quickshell

Item {
    id: root

    property ShellScreen screen
    property string widgetId: ""
    property bool vertical: true

    readonly property var widgets: ({
        Workspaces: "Left/Workspaces", Tray: "Right/Tray", Resources: "Right/Resources",
        Network: "Right/Network", QuickSettings: "Right/QuickSettingsCluster"
    })
    readonly property string file: widgets[widgetId] ?? ""

    visible: file !== ""
    readonly property real pw: widget.item?.implicitWidth ?? 0
    readonly property real ph: widget.item?.implicitHeight ?? 0
    implicitWidth: vertical ? ph : pw
    implicitHeight: vertical ? pw : ph

    Loader {
        id: widget

        anchors.centerIn: parent
        rotation: root.vertical ? -90 : 0
        active: root.file !== ""
        source: active ? Qt.resolvedUrl(`../../../zenith/bar/${root.file}.qml`) : ""
    }
}
