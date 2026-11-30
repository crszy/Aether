// Aether shell (AGPL-3.0-or-later). Today as a card (the notch's Today tab, the side rail's calendar): your
// notifications (Focus = do not disturb, Clear all, x on each, "You're all caught up" when there are none) and a
// month calendar you can page through. Side by side when wide, the calendar on top when narrow.
pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Widgets
import Caelestia.State
import qs.services

Item {
    id: card
    property bool dark: false
    readonly property bool wide: width > 560
    readonly property color fg: dark ? "#ffffff" : AetherStyle.textMain
    readonly property color sub: dark ? Qt.rgba(1, 1, 1, 0.6) : AetherStyle.textSub
    readonly property color tile: dark ? Qt.rgba(1, 1, 1, 0.07) : Qt.alpha(AetherStyle.palette.m3surfaceContainerHigh, 0.8)
    readonly property var notifs: Notifs.notClosed.slice().reverse()

    // ---------------- calendar ----------------
    Item {
        id: cal
        x: card.wide ? card.width - width : 0
        y: 0
        width: card.wide ? Math.min(300, card.width * 0.42) : card.width
        height: card.wide ? card.height : 268
        property int monthOff: 0
        readonly property date shown: {
            const n = new Date();
            return new Date(n.getFullYear(), n.getMonth() + monthOff, 1);
        }
        readonly property var cells: {
            const first = shown;
            const lead = (first.getDay() + 6) % 7;          // weeks start on Monday
            const days = new Date(first.getFullYear(), first.getMonth() + 1, 0).getDate();
            const prevDays = new Date(first.getFullYear(), first.getMonth(), 0).getDate();
            const now = new Date();
            const out = [];
            for (let i = 0; i < 42; i++) {
                const d = i - lead + 1;
                const inMonth = d >= 1 && d <= days;
                out.push({
                    n: inMonth ? d : (d < 1 ? prevDays + d : d - days),
                    inMonth: inMonth,
                    today: inMonth && monthOff === 0 && d === now.getDate()
                });
            }
            return out;
        }
        Rectangle {
            anchors.fill: parent
            radius: 18
            color: card.tile
        }
        Item {
            id: calHead
            x: 14
            y: 10
            width: parent.width - 28
            height: 30
            ATxt {
                anchors.verticalCenter: parent.verticalCenter
                text: Qt.formatDate(cal.shown, "MMMM yyyy")
                font.pixelSize: 15
                font.weight: Font.Bold
                color: card.fg
            }
            Row {
                anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter
                spacing: 4
                ABtn { size: 26; icon: "chevron_left"; base: card.fg; onClicked: cal.monthOff-- }
                ABtn { size: 26; icon: "today"; base: card.fg; visible: cal.monthOff !== 0; onClicked: cal.monthOff = 0 }
                ABtn { size: 26; icon: "chevron_right"; base: card.fg; onClicked: cal.monthOff++ }
            }
        }
        Grid {
            id: grid
            x: 10
            y: calHead.y + calHead.height + 6
            columns: 7
            readonly property real cw: (cal.width - 20) / 7
            readonly property real ch: Math.max(22, Math.min(cw, (cal.height - y - 10) / 7))
            Repeater {
                model: ["M", "T", "W", "T", "F", "S", "S"]
                ATxt {
                    required property string modelData
                    width: grid.cw
                    height: grid.ch
                    horizontalAlignment: Text.AlignHCenter
                    text: modelData
                    font.pixelSize: 11
                    font.weight: Font.Bold
                    color: card.sub
                }
            }
            Repeater {
                model: cal.cells
                Item {
                    id: dc
                    required property var modelData
                    width: grid.cw
                    height: grid.ch
                    Rectangle {
                        anchors.centerIn: parent
                        width: Math.min(parent.width, parent.height) - 4
                        height: width
                        radius: width / 2
                        color: dc.modelData.today ? AetherStyle.primary : "transparent"
                    }
                    ATxt {
                        anchors.centerIn: parent
                        text: dc.modelData.n
                        font.pixelSize: 12
                        font.weight: dc.modelData.today ? Font.Bold : Font.Normal
                        color: dc.modelData.today ? AetherStyle.palette.m3onPrimary : dc.modelData.inMonth ? card.fg : Qt.alpha(card.sub, 0.45)
                    }
                }
            }
        }
    }

    // ---------------- notifications ----------------
    Item {
        id: list
        x: 0
        y: card.wide ? 0 : cal.height + 12
        width: card.wide ? card.width - cal.width - 14 : card.width
        height: card.height - y
        Item {
            id: nHead
            width: parent.width
            height: 32
            Row {
                anchors.verticalCenter: parent.verticalCenter
                spacing: 8
                ATxt { text: "Notifications"; font.pixelSize: 15; font.weight: Font.Bold; color: card.fg; anchors.verticalCenter: parent.verticalCenter }
                Rectangle {
                    visible: card.notifs.length > 0
                    anchors.verticalCenter: parent.verticalCenter
                    width: Math.max(20, nc.implicitWidth + 10)
                    height: 20
                    radius: 10
                    color: AetherStyle.primary
                    ATxt { id: nc; anchors.centerIn: parent; text: card.notifs.length; font.pixelSize: 11; font.weight: Font.Bold; color: AetherStyle.palette.m3onPrimary }
                }
            }
            Row {
                anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter
                spacing: 6
                ABtn {
                    size: 28
                    icon: PersistentState.doNotDisturb ? "do_not_disturb_on" : "do_not_disturb_off"
                    label: "Focus"
                    base: card.fg
                    on: PersistentState.doNotDisturb
                    onClicked: PersistentState.doNotDisturb = !PersistentState.doNotDisturb
                }
                ABtn {
                    size: 28
                    icon: "clear_all"
                    label: "Clear all"
                    base: card.fg
                    visible: card.notifs.length > 0
                    onClicked: {
                        const l = Notifs.notClosed.slice();
                        for (let i = 0; i < l.length; i++)
                            l[i].close();
                    }
                }
            }
        }
        Column {
            anchors.centerIn: parent
            visible: card.notifs.length === 0
            spacing: 6
            ASym { anchors.horizontalCenter: parent.horizontalCenter; text: "done_all"; size: 36; color: card.sub }
            ATxt { anchors.horizontalCenter: parent.horizontalCenter; text: "You're all caught up"; color: card.sub }
        }
        ListView {
            id: lv
            y: nHead.height + 8
            width: parent.width
            height: parent.height - y
            clip: true
            spacing: 8
            model: card.notifs
            boundsBehavior: Flickable.StopAtBounds
            add: Transition { NumberAnimation { properties: "opacity"; from: 0; to: 1; duration: 200 } }
            remove: Transition { NumberAnimation { properties: "x"; to: lv.width; duration: 220; easing.type: Easing.InCubic } }
            displaced: Transition { NumberAnimation { properties: "y"; duration: 220; easing.type: Easing.OutCubic } }
            delegate: Rectangle {
                id: nd
                required property var modelData
                width: lv.width
                height: Math.max(58, nCol.implicitHeight + 20)
                radius: 14
                color: card.tile
                ClippingRectangle {
                    id: nIcon
                    x: 10
                    anchors.verticalCenter: parent.verticalCenter
                    width: 36
                    height: 36
                    radius: 10
                    color: Qt.alpha(AetherStyle.primary, 0.2)
                    Image {
                        anchors.fill: parent
                        source: nd.modelData.image !== "" ? nd.modelData.image : (nd.modelData.appIcon !== "" ? Quickshell.iconPath(nd.modelData.appIcon, true) : "")
                        fillMode: Image.PreserveAspectCrop
                        asynchronous: true
                        sourceSize.width: 72
                    }
                    ASym {
                        anchors.centerIn: parent
                        visible: nd.modelData.image === "" && nd.modelData.appIcon === ""
                        text: "notifications"
                        size: 18
                        color: AetherStyle.primary
                    }
                }
                Column {
                    id: nCol
                    x: nIcon.x + nIcon.width + 10
                    anchors.verticalCenter: parent.verticalCenter
                    width: parent.width - x - 40
                    spacing: 2
                    Row {
                        width: parent.width
                        spacing: 6
                        ATxt { text: nd.modelData.appName || "App"; font.pixelSize: 11; color: card.sub; width: Math.min(implicitWidth, parent.width - tm.width - 6) }
                        ATxt { id: tm; text: nd.modelData.timeStr || ""; font.pixelSize: 11; color: card.sub }
                    }
                    ATxt { width: parent.width; text: nd.modelData.summary; font.weight: Font.DemiBold; color: card.fg }
                    ATxt {
                        width: parent.width
                        visible: text !== ""
                        text: nd.modelData.body
                        textFormat: Text.PlainText
                        maximumLineCount: 2
                        wrapMode: Text.Wrap
                        font.pixelSize: 12
                        color: card.sub
                    }
                }
                ABtn {
                    anchors.right: parent.right
                    anchors.rightMargin: 8
                    anchors.top: parent.top
                    anchors.topMargin: 8
                    size: 22
                    icon: "close"
                    base: card.fg
                    onClicked: nd.modelData.close()
                }
            }
        }
    }
}
