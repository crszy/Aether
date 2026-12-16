// Mix & match bar piece: an end-4 bar widget ("end4:<Widget>"), drawn in end-4's own pill group. Listed are the
// widgets end-4 has for both a side bar and a top bar; `vertical` picks which of the two files is used.
import QtQuick
import QtQuick.Layouts
import Quickshell
import qs.end4.modules.ii.bar as E4Bar

E4Bar.BarGroup {
    id: root

    property ShellScreen screen
    property string widgetId: ""

    // name -> file under end4/modules/ii, and whether it has a "vertical" switch
    readonly property var widgets: vertical ? ({
        Workspaces: ["bar/Workspaces", true],
        SysTray: ["bar/SysTray", true],
        HyprlandXkbIndicator: ["bar/HyprlandXkbIndicator", true],
        LeftSidebarButton: ["bar/LeftSidebarButton", false],
        Resources: ["verticalBar/Resources", false],
        Media: ["verticalBar/VerticalMedia", false],
        Clock: ["verticalBar/VerticalClockWidget", false],
        BatteryIndicator: ["verticalBar/BatteryIndicator", false]
    }) : ({
        Workspaces: ["bar/Workspaces", true],
        SysTray: ["bar/SysTray", true],
        HyprlandXkbIndicator: ["bar/HyprlandXkbIndicator", true],
        LeftSidebarButton: ["bar/LeftSidebarButton", false],
        Resources: ["bar/Resources", false],
        Media: ["bar/Media", false],
        Clock: ["bar/ClockWidget", false],
        BatteryIndicator: ["bar/BatteryIndicator", false]
    })
    readonly property var entry: widgets[widgetId] ?? null

    vertical: true
    padding: 6
    visible: !!entry

    // "vertical" is handed over at creation, so the widget never lays itself out horizontally first
    onEntryChanged: {
        if (entry)
            widget.setSource(Qt.resolvedUrl(`../../../end4/modules/ii/${entry[0]}.qml`), entry[1] ? { vertical: root.vertical } : {});
        else
            widget.source = "";
    }

    Loader {
        id: widget

        Layout.alignment: Qt.AlignCenter
    }
}
