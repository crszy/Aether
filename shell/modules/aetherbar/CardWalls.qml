// Aether shell (AGPL-3.0-or-later). Your wallpaper folder as a card (the notch's Wallpapers tab): a grid of
// pictures (4 across by default), the one in use ticked, its file name and "N of M" over the grid, and Random.
// `onPick` lets a piece use the grid for something else (the desktops menu picks a wallpaper for one desktop).
pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Widgets
import qs.services
import qs.utils

Item {
    id: card
    property bool dark: false
    property int columns: 4
    property var onPick: null      // function(path); default: use it everywhere
    readonly property color fg: dark ? "#ffffff" : AetherStyle.textMain
    readonly property color sub: dark ? Qt.rgba(1, 1, 1, 0.6) : AetherStyle.textSub

    function norm(p) {
        return Wallpapers.norm(String(p || "").replace(/^file:\/+/, ""));
    }
    function nameOf(p) {
        const s = String(p || "").split(/[\\/]/).pop();
        return s.replace(/\.[^.]+$/, "");
    }
    readonly property int curIdx: {
        const c = norm(Wallpapers.actualCurrent);
        const l = Wallpapers.list;
        for (let i = 0; i < l.length; i++)
            if (norm(l[i].path) === c)
                return i;
        return -1;
    }

    Item {
        id: head
        width: parent.width
        height: 30
        ATxt {
            anchors.verticalCenter: parent.verticalCenter
            width: parent.width - rnd.width - cnt.width - 20
            text: card.curIdx >= 0 ? card.nameOf(Wallpapers.list[card.curIdx].path) : "Wallpapers"
            font.pixelSize: 14
            font.weight: Font.Bold
            color: card.fg
        }
        ATxt {
            id: cnt
            anchors.right: rnd.left
            anchors.rightMargin: 10
            anchors.verticalCenter: parent.verticalCenter
            text: (card.curIdx >= 0 ? (card.curIdx + 1) + " of " : "") + Wallpapers.list.length
            font.pixelSize: 12
            color: card.sub
        }
        ABtn {
            id: rnd
            anchors.right: parent.right
            anchors.verticalCenter: parent.verticalCenter
            size: 28
            icon: "shuffle"
            label: "Random"
            base: card.fg
            onClicked: {
                if (card.onPick && Wallpapers.list.length > 0)
                    card.onPick(Wallpapers.list[Math.floor(Math.random() * Wallpapers.list.length)].path);
                else
                    Wallpapers.setRandom();
            }
        }
    }
    Column {
        anchors.centerIn: parent
        visible: Wallpapers.list.length === 0
        spacing: 6
        ASym { anchors.horizontalCenter: parent.horizontalCenter; text: "hide_image"; size: 36; color: card.sub }
        ATxt { anchors.horizontalCenter: parent.horizontalCenter; text: "No pictures in " + Paths.shortenHome(Paths.wallsdir); color: card.sub }
    }
    GridView {
        id: gv
        y: head.height + 8
        width: parent.width
        height: parent.height - y
        clip: true
        model: Wallpapers.list
        cellWidth: width / Math.max(1, card.columns)
        cellHeight: cellWidth * 0.62
        boundsBehavior: Flickable.StopAtBounds
        Component.onCompleted: if (card.curIdx >= 0) positionViewAtIndex(card.curIdx, GridView.Center)
        delegate: Item {
            id: wc
            required property var modelData
            required property int index
            readonly property bool cur: index === card.curIdx
            width: gv.cellWidth
            height: gv.cellHeight
            ClippingRectangle {
                anchors.fill: parent
                anchors.margins: 4
                radius: 12
                color: Qt.alpha(card.fg, 0.08)
                border.width: wc.cur ? 3 : 0
                border.color: AetherStyle.primary
                scale: wm.containsMouse ? 1.04 : 1
                Behavior on scale { NumberAnimation { duration: 200; easing.type: Easing.OutCubic } }
                Image {
                    anchors.fill: parent
                    source: wc.modelData.path
                    fillMode: Image.PreserveAspectCrop
                    asynchronous: true
                    sourceSize.width: 300
                    cache: true
                }
                Rectangle {
                    visible: wc.cur
                    anchors.right: parent.right
                    anchors.top: parent.top
                    anchors.margins: 6
                    width: 22
                    height: 22
                    radius: 11
                    color: AetherStyle.primary
                    ASym { anchors.centerIn: parent; text: "check"; size: 14; color: AetherStyle.palette.m3onPrimary }
                }
                MouseArea {
                    id: wm
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: card.onPick ? card.onPick(wc.modelData.path) : Wallpapers.setWallpaper(wc.modelData.path)
                }
            }
        }
    }
}
