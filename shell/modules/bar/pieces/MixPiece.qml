// Mix & match: one bar piece from any shell by id ("noctalia:Tray", "dms:CpuMonitor", "zenith:Resources", ...),
// "user:<Name>" = your own widgets/<Name>.qml in ~/.config/caelestia/user;
// "aether:<id>" = the Aether bar's own widgets (ids in aetherbar/AetherWidgets.js, e.g. "aether:rings").
// For every bar but Caelestia's (the Aether bar, end-4's, your own bars ...). Unknown ids show nothing.
import QtQuick
import Quickshell

Item {
    id: root

    property ShellScreen screen
    property string pieceId: ""
    property bool vertical: false

    readonly property var wrappers: ({ noctalia: "NoctaliaWidget", dms: "DmsWidget", zenith: "ZenithWidget", end4: "End4Widget", user: "UserWidget", aether: "AetherWidget" })

    implicitWidth: piece.item?.implicitWidth ?? 0
    implicitHeight: piece.item?.implicitHeight ?? 0

    onPieceIdChanged: load()
    onScreenChanged: load()
    onVerticalChanged: load()   // the bar moved to another edge

    function load(): void {
        // (worked out here, not in bindings: those are not updated yet when pieceIdChanged runs)
        const sep = pieceId.indexOf(":");
        const w = sep > 0 ? wrappers[pieceId.slice(0, sep)] : undefined;
        const widgetId = pieceId.slice(sep + 1);
        if (!w || !screen || !(w === "UserWidget" ? /^[A-Za-z0-9][\w-]*$/ : w === "AetherWidget" ? /^[a-z]+$/ : /^[A-Z]\w*$/).test(widgetId)) {
            piece.source = "";
            return;
        }
        // vertical goes in at creation: the wrappers pick their layout when they load the widget
        piece.setSource(Qt.resolvedUrl(`${w}.qml`), { vertical: root.vertical, screen: root.screen, widgetId: widgetId });
    }

    Loader {
        id: piece

        asynchronous: true   // starts fresh: inside a bar the widget would sit deeper than Qt creates in one go (10 levels)

        anchors.centerIn: parent
    }
}
