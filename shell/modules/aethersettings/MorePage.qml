pragma ComponentBehavior: Bound
// More: shortcuts to the Store pages, the first-start setup, and each shell's own settings window.
import QtQuick
import qs.services as Cae
import qs.modules.rice as Rice

PageScroll {
    id: page

    property var win: null

    readonly property var links: [
        { icon: "storefront", name: "AetherStore", desc: "Get more shells, looks and parts", act: () => page.win.open("store") },
        { icon: "extension", name: "Your pieces", desc: "Your own bar widgets, desktop widgets, lock screens, skins", act: () => page.win.open("yours") },
        { icon: "folder_code", name: "Quickshell configs", desc: "Edit, update, run or reset a config", act: () => page.win.open("configs") },
        { icon: "restart_alt", name: "Setup again", desc: "Run the first-start picker again (its own window)", act: () => Rice.RiceFactory.open("setup") },
        { icon: "tune", name: "Caelestia settings", desc: "Caelestia's own settings window", act: () => Cae.WinSettings.ipc("nexus", "openCaelestia", []) },
        { icon: "settings", name: "Noctalia settings", desc: "Noctalia's own settings window", act: () => Cae.WinSettings.ipc("settings", "open", []) }
    ]

    Repeater {
        model: page.links
        SettingRow {
            id: row
            required property var modelData
            label: modelData.name
            desc: modelData.desc
            reserved: 60
            Icon {
                anchors.right: parent.right
                anchors.rightMargin: 16
                anchors.verticalCenter: parent.verticalCenter
                name: "open_in_new"
                glyph: "↗"
                size: 18
                color: M3.inkDim
            }
            MouseArea {
                anchors.fill: parent
                cursorShape: Qt.PointingHandCursor
                onClicked: {
                    Sfx.play("click");
                    row.modelData.act();
                }
            }
        }
    }
}
