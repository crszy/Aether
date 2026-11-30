pragma Singleton

// Opens Aether settings (one window, reused); WindowFactory and `qs ipc call aether open <tab>` send here when
// Settings style = "aether".
import QtQuick
import Quickshell

Singleton {
    id: root

    property var current: null
    // what the Helper page should answer when it opens (>aether <words>); the page clears it
    property string pending: ""
    // the Helper's undo list lives here so closing the settings window doesn't forget it
    property var helperUndo: []

    function ask(text: string): void {
        root.pending = text || "";
        root.open("helper");
    }

    function open(tab: string): void {
        if (root.current && !root.current.closing) {
            root.current.open(tab);
            return;
        }
        root.current = comp.createObject(root, { startTab: tab || "" });
    }

    Component {
        id: comp

        AetherSettingsWindow {
            id: w
            visible: true
            // hide first, destroy a moment later (destroying in the same instant hung the GUI thread in the Nexus)
            onVisibleChanged: if (!visible) {
                closing = true;
                if (root.current === w)
                    root.current = null;
                killer.start();
            }
            Timer {
                id: killer
                interval: 400
                onTriggered: w.destroy()
            }
        }
    }
}
