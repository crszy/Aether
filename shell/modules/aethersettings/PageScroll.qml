// Adapted from DarkShadowShell (https://github.com/shadowww-dev/DarkShadowShell), quickshell/rice-settings.
// MIT License, Copyright (c) 2026 shadowww-dev - see LICENSE-DarkShadowShell in this folder.
import QtQuick

// Scrollable page body: put rows inside, they stack in a Column.
Item {
    id: ps
    default property alias content: col.data
    property alias column: col
    property alias flick: flick
    // A page is a column of rows, not a dashboard stretched to the window: past this width the content stops
    // growing and stays centred, which is what keeps a full-screen settings page from 90% empty space.
    property real maxContentWidth: 100000

    // scroll so `item` (a row of this page) sits near the top, e.g. a section that just appeared further down
    function reveal(item: Item): void {
        if (!item)
            return;
        const y = item.mapToItem(col, 0, 0).y - 12;
        flick.contentY = Math.max(0, Math.min(y, flick.contentHeight - flick.height));
    }

    Flickable {
        id: flick
        anchors.fill: parent
        anchors.margins: 24
        anchors.topMargin: 6
        contentWidth: width
        contentHeight: col.implicitHeight + 24
        clip: true
        boundsBehavior: Flickable.StopAtBounds

        Behavior on contentY {
            enabled: !flick.dragging && !flick.flicking && !flickWheel.active
            NumberAnimation { duration: 120; easing.type: Easing.OutCubic }
        }
        WheelScroll { id: flickWheel; flick: flick }

        Column {
            id: col
            width: Math.min(flick.width, ps.maxContentWidth)
            spacing: 10
        }
    }
}
