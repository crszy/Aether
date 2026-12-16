// Aether shell (AGPL-3.0-or-later). Your apps as a card (the side rail's apps): a search field and a grid
// (3 across by default) that filters as you type. Enter opens the first match, Escape clears the search.
pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Widgets
import Caelestia.Config
import qs.services

Item {
    id: card
    property bool dark: false
    property int columns: 3
    signal launched()
    readonly property color fg: dark ? "#ffffff" : AetherStyle.textMain
    readonly property color sub: dark ? Qt.rgba(1, 1, 1, 0.6) : AetherStyle.textSub
    readonly property var apps: {
        const q = search.text.trim().toLowerCase();
        // ">": Aether's commands, as in every other launcher (>rices, your commands.json)
        if (q.startsWith(">")) {
            const logo = "file:///" + Quickshell.shellPath("assets/logo.svg");
            const own = "aether".startsWith(q.slice(1).trim()) ? [{ name: "Aether Settings", icon: logo, execute: () => WinSettings.ipc("aether", "settings", []) }] : [];
            return own.concat(UserExt.matching(search.text).map(c => ({ name: c.name, icon: logo, execute: () => UserExt.run(c.name) })));
        }
        const all = DesktopEntries.applications.values.filter(a => !a.noDisplay);
        const l = q === "" ? all : all.filter(a => (a.name || "").toLowerCase().indexOf(q) >= 0
            || (a.genericName || "").toLowerCase().indexOf(q) >= 0
            || (a.keywords || []).join(" ").toLowerCase().indexOf(q) >= 0);
        return l.slice().sort((a, b) => {
            if (q !== "") {
                const sa = (a.name || "").toLowerCase().startsWith(q) ? 0 : 1;
                const sb = (b.name || "").toLowerCase().startsWith(q) ? 0 : 1;
                if (sa !== sb)
                    return sa - sb;
            }
            return (a.name || "").localeCompare(b.name || "");
        });
    }
    function launch(a) {
        if (!a)
            return;
        a.execute();
        search.text = "";
        card.launched();
    }
    function focusSearch() {
        search.forceActiveFocus();
    }

    Rectangle {
        id: field
        width: parent.width
        height: 40
        radius: 20
        color: card.dark ? Qt.rgba(1, 1, 1, 0.09) : Qt.alpha(AetherStyle.palette.m3surfaceContainerHigh, 0.9)
        border.width: search.activeFocus ? 2 : 0
        border.color: AetherStyle.primary
        ASym {
            x: 12
            anchors.verticalCenter: parent.verticalCenter
            text: "search"
            size: 20
            color: card.sub
        }
        TextInput {
            id: search
            x: 40
            width: parent.width - 52
            anchors.verticalCenter: parent.verticalCenter
            color: card.fg
            font.family: Tokens.font.body.small.family
            font.pixelSize: 14
            clip: true
            selectByMouse: true
            selectionColor: AetherStyle.primary
            Keys.onReturnPressed: card.launch(card.apps[0])
            Keys.onEscapePressed: text = ""
            ATxt {
                visible: search.text === ""
                anchors.verticalCenter: parent.verticalCenter
                text: "Search apps"
                color: card.sub
                font.pixelSize: 14
            }
        }
        MouseArea {
            anchors.fill: parent
            z: -1
            onClicked: search.forceActiveFocus()
        }
    }
    ATxt {
        anchors.centerIn: gv
        visible: card.apps.length === 0
        text: "No apps match"
        color: card.sub
    }
    GridView {
        id: gv
        y: field.height + 12
        width: parent.width
        height: parent.height - y
        clip: true
        model: card.apps
        cellWidth: width / Math.max(1, card.columns)
        cellHeight: 96
        boundsBehavior: Flickable.StopAtBounds
        delegate: Item {
            id: ac
            required property var modelData
            required property int index
            width: gv.cellWidth
            height: gv.cellHeight
            Rectangle {
                anchors.fill: parent
                anchors.margins: 3
                radius: 14
                color: am.containsMouse ? Qt.alpha(card.fg, 0.1) : (ac.index === 0 && search.text !== "" ? Qt.alpha(AetherStyle.primary, 0.16) : "transparent")
                Behavior on color { ColorAnimation { duration: 120 } }
            }
            Column {
                anchors.centerIn: parent
                spacing: 6
                scale: am.pressed ? 0.9 : 1
                Behavior on scale { NumberAnimation { duration: 160; easing.type: Easing.OutBack } }
                IconImage {
                    anchors.horizontalCenter: parent.horizontalCenter
                    implicitSize: 40
                    source: String(ac.modelData.icon).startsWith("file:") ? ac.modelData.icon : Quickshell.iconPath(ac.modelData.icon || "application-x-executable", "application-x-executable")
                    asynchronous: true
                }
                ATxt {
                    anchors.horizontalCenter: parent.horizontalCenter
                    width: Math.min(implicitWidth, gv.cellWidth - 12)
                    horizontalAlignment: Text.AlignHCenter
                    text: ac.modelData.name || ""
                    font.pixelSize: 11
                    color: card.fg
                }
            }
            MouseArea {
                id: am
                anchors.fill: parent
                hoverEnabled: true
                cursorShape: Qt.PointingHandCursor
                onClicked: card.launch(ac.modelData)
            }
        }
    }
}
