// Keyboard shortcuts: your own binds (%LOCALAPPDATA%/caelestia/keybinds.json), in words. Press the keys you
// want instead of typing them, then pick what they should open. Windows reloads the file the moment it is saved.
import QtQuick
import Quickshell
import Quickshell.Io
import qs.services as Cae
import qs.utils

Column {
    id: page

    readonly property string file: `${Paths.appConfig}/keybinds.json`

    // what the file says right now
    property var doc: null            // the whole JSON, so nothing of yours is dropped when we write
    property var mine: []             // the entries with keys: one row each
    property var others: []           // {base, disabled} entries (a built-in you switched off)
    property int rev: 0               // bumped on every read, so the rows rebuild
    property string problem: ""       // a file we cannot read is never overwritten

    // the shortcut being added
    property bool adding: false
    property string keys: ""
    property string hint: ""
    // A shortcut is the modifiers you pick here plus the one key you press. Picking the modifiers with clicks
    // means it works everywhere (some input paths deliver a key with no modifier flags), and nothing is typed.
    property bool modSuper: true
    property bool modCtrl: false
    property bool modAlt: false
    property bool modShift: false
    readonly property var modList: {
        const out = [];
        if (page.modSuper) out.push("Super");
        if (page.modCtrl) out.push("Ctrl");
        if (page.modAlt) out.push("Alt");
        if (page.modShift) out.push("Shift");
        return out;
    }
    readonly property string mods: page.modList.join("+")
    readonly property bool modsOkay: page.modSuper || page.modCtrl || page.modAlt

    // what a shortcut can open: the shell's own actions, by the name keybinds.json uses
    readonly property var actions: [
        { id: "launcher", name: "The launcher", why: "Apps, files and commands" },
        { id: "dashboard", name: "The dashboard", why: "Clock, media, performance, weather" },
        { id: "session", name: "The power menu", why: "Shut down, restart, sign out" },
        { id: "lock", name: "Lock the screen", why: "Ask for the password" },
        { id: "sidebar", name: "Notifications", why: "History and the calendar" },
        { id: "utilities", name: "Quick settings", why: "Volume, Wi-Fi, Bluetooth, brightness" },
        { id: "wallpicker", name: "The wallpaper picker", why: "Grid of your pictures" },
        { id: "switcher", name: "Switch windows", why: "Alt+Tab's list" },
        { id: "taskview", name: "All windows", why: "Every window of every desktop" },
        { id: "radial", name: "The radial menu", why: "A pie menu at the pointer" },
        { id: "snip", name: "Screenshot", why: "Pick an area and keep or copy it" },
        { id: "nexus", name: "Settings", why: "This window" }
    ]

    readonly property var actionNames: {
        const out = {};
        for (const a of page.actions)
            out[a.id] = a.name;
        out.showall = "Close every panel";
        out.schemes = "The colour scheme picker";
        out.nexusAether = "Aether's settings";
        out.wallpaper = "The wallpaper picker";
        out.unlock = "Unlock the screen";
        return out;
    }

    function nameOf(b: var): string {
        if (b.action === "global") {
            const n = String(b.name || "").replace(/^caelestia:/, "");
            return page.actionNames[n] || n;
        }
        if (b.action === "exec")
            return "Runs " + page.shortCmd(String(b.command || ""));
        if (b.action === "dispatch")
            return String(b.dispatch || "A window action");
        return String(b.action || "?");
    }

    function shortCmd(c: string): string {
        const first = String(c).replace(/^"|"$/g, "").split(" ")[0];
        return first.split(/[\\/]/).pop() || first;
    }

    function parse(): void {
        const t = store.text();
        let d = null;
        try { d = JSON.parse(t); } catch (e) { d = null; }
        if (!d || typeof d !== "object") {
            page.problem = t === "" ? "" : "keybinds.json has a typo, so it is left alone: " + page.file;
            page.doc = null;
            page.mine = [];
            page.others = [];
            return;
        }
        page.problem = "";
        page.doc = d;
        const binds = d.binds || [];
        page.mine = binds.filter(b => b && b.keys);
        page.others = binds.filter(b => b && !b.keys);
    }

    function save(binds: var): void {
        if (!page.doc)
            return;
        const next = Object.assign({}, page.doc);
        next.extends = next.extends || "defaults";
        next.binds = page.others.concat(binds);
        store.setText(JSON.stringify(next, null, 2) + "\n");
        page.doc = next;
        page.mine = binds;
        page.rev++;
    }

    function remove(keys: string): void {
        page.save(page.mine.filter(b => String(b.keys).toLowerCase() !== String(keys).toLowerCase()));
    }

    function add(actionId: string): void {
        const k = page.keys;
        page.save(page.mine.filter(b => String(b.keys).toLowerCase() !== k.toLowerCase())
            .concat([{ keys: k, action: "global", name: "caelestia:" + actionId }]));
        page.adding = false;
        page.keys = "";
        page.hint = "";
    }

    function reset(): void {
        if (!page.doc)
            return;
        const next = Object.assign({}, page.doc, { extends: page.doc.extends || "defaults", binds: page.others });
        store.setText(JSON.stringify(next, null, 2) + "\n");
        page.doc = next;
        page.mine = [];
        page.rev++;
    }

    // the key pressed, in keybinds.json's spelling ("Super+Shift+D")
    function keyName(e: var): string {
        const k = e.key;
        if (k === Qt.Key_Control || k === Qt.Key_Shift || k === Qt.Key_Alt || k === Qt.Key_Meta)
            return "";
        if (k >= Qt.Key_A && k <= Qt.Key_Z)
            return String.fromCharCode(k);
        if (k >= Qt.Key_0 && k <= Qt.Key_9)
            return String(k - Qt.Key_0);
        if (k >= Qt.Key_F1 && k <= Qt.Key_F24)
            return "F" + (k - Qt.Key_F1 + 1);
        const map = {
            [Qt.Key_Space]: "Space", [Qt.Key_Return]: "Return", [Qt.Key_Enter]: "Return",
            [Qt.Key_Escape]: "Escape", [Qt.Key_Tab]: "Tab", [Qt.Key_Backspace]: "Backspace",
            [Qt.Key_Delete]: "Delete", [Qt.Key_Insert]: "Insert", [Qt.Key_Home]: "Home",
            [Qt.Key_End]: "End", [Qt.Key_PageUp]: "PageUp", [Qt.Key_PageDown]: "PageDown",
            [Qt.Key_Left]: "Left", [Qt.Key_Right]: "Right", [Qt.Key_Up]: "Up", [Qt.Key_Down]: "Down",
            [Qt.Key_Print]: "Print", [Qt.Key_Pause]: "Pause", [Qt.Key_Minus]: "Minus",
            [Qt.Key_Equal]: "Equal", [Qt.Key_Plus]: "Plus", [Qt.Key_Comma]: "Comma",
            [Qt.Key_Period]: "Period", [Qt.Key_Slash]: "Slash", [Qt.Key_Backslash]: "Backslash",
            [Qt.Key_Semicolon]: "Semicolon", [Qt.Key_Apostrophe]: "Apostrophe", [Qt.Key_QuoteLeft]: "Grave",
            [Qt.Key_BracketLeft]: "BracketLeft", [Qt.Key_BracketRight]: "BracketRight"
        };
        return map[k] || "";
    }

    function grab(e: var): void {
        const key = page.keyName(e);
        if (key === "")
            return;
        e.accepted = true;
        // a physical modifier still counts if the event carries one
        if ((e.modifiers & Qt.MetaModifier) && !page.modSuper) page.modSuper = true;
        if ((e.modifiers & Qt.ControlModifier) && !page.modCtrl) page.modCtrl = true;
        if ((e.modifiers & Qt.AltModifier) && !page.modAlt) page.modAlt = true;
        if ((e.modifiers & Qt.ShiftModifier) && !page.modShift) page.modShift = true;
        if (!page.modsOkay) {
            page.hint = "Pick Super, Ctrl or Alt first - a bare key would take over typing everywhere.";
            return;
        }
        page.hint = "";
        page.keys = page.mods + "+" + key;
    }

    width: parent ? parent.width : 900
    spacing: 16

    FileView {
        id: store

        path: page.file
        watchChanges: true
        printErrors: false
        blockLoading: true
        onLoaded: page.parse()
        onFileChanged: reload()
        onLoadFailed: page.problem = "No keybinds.json yet - add a shortcut and it is written for you."
    }

    RiceSect {
        title: "YOUR SHORTCUTS"
        sub: "These win over the shipped ones on the same keys. Saved to " + page.file + " the moment you change one."

        T {
            visible: page.problem.length > 0
            width: parent.width
            wrapMode: Text.WordWrap
            text: page.problem
            font.pixelSize: 12
            color: M3.inkDim
        }

        Repeater {
            model: page.mine

            Rectangle {
                id: brow
                required property var modelData
                width: parent.width
                height: 56
                radius: M3.rM
                color: bHover.hovered ? M3.surfaceHigh : M3.surfaceC
                Behavior on color { ColorAnimation { duration: 140 } }
                HoverHandler { id: bHover }

                Row {
                    anchors.left: parent.left
                    anchors.leftMargin: 16
                    anchors.right: parent.right
                    anchors.rightMargin: 12
                    anchors.verticalCenter: parent.verticalCenter
                    spacing: 14

                    Rectangle {
                        width: Math.max(78, keyText.implicitWidth + 22)
                        height: 30
                        radius: 8
                        color: M3.surfaceHighest
                        anchors.verticalCenter: parent.verticalCenter
                        T {
                            id: keyText
                            anchors.centerIn: parent
                            text: brow.modelData.keys
                            font.pixelSize: 12
                            font.weight: Font.DemiBold
                            color: M3.ink
                        }
                    }
                    Column {
                        width: parent.width - 78 - 14 - 60
                        anchors.verticalCenter: parent.verticalCenter
                        spacing: 1
                        T {
                            text: page.nameOf(brow.modelData)
                            font.pixelSize: 13
                            elide: Text.ElideRight
                            width: parent.width
                        }
                        T {
                            text: brow.modelData.action === "exec" ? String(brow.modelData.command || "") : "Built into the shell"
                            font.pixelSize: 11
                            color: M3.inkDim
                            elide: Text.ElideMiddle
                            width: parent.width
                        }
                    }
                    Btn {
                        anchors.verticalCenter: parent.verticalCenter
                        text: "Remove"
                        variant: "text"
                        onClicked: page.remove(String(brow.modelData.keys))
                    }
                }
            }
        }

        T {
            visible: page.mine.length === 0 && page.problem.length === 0
            text: "None of your own yet - the shipped ones still work."
            font.pixelSize: 12
            color: M3.inkDim
        }
    }

    RiceSect {
        title: "ADD A SHORTCUT"
        sub: "Press the keys first, then pick what they open. Nothing to type."

        Rectangle {
            width: parent.width
            height: addCol.implicitHeight + 28
            radius: M3.rM
            color: M3.surfaceC

            Column {
                id: addCol
                x: 16
                y: 14
                width: parent.width - 32
                spacing: 10

                // which modifiers the shortcut carries, one click each
                Row {
                    width: parent.width
                    spacing: 6
                    T {
                        anchors.verticalCenter: parent.verticalCenter
                        text: "Hold"
                        font.pixelSize: 12
                        color: M3.inkDim
                    }
                    Repeater {
                        model: [
                            { key: "Super", sym: "keyboard_command_key" },
                            { key: "Ctrl", sym: "keyboard_control_key" },
                            { key: "Alt", sym: "keyboard_option_key" },
                            { key: "Shift", sym: "shift" }
                        ]
                        Rectangle {
                            id: mchip
                            required property var modelData
                            readonly property bool on: mchip.modelData.key === "Super" ? page.modSuper
                                : mchip.modelData.key === "Ctrl" ? page.modCtrl
                                : mchip.modelData.key === "Alt" ? page.modAlt : page.modShift
                            width: mchipText.implicitWidth + 30
                            height: 34
                            radius: 17
                            color: mchip.on ? M3.primary : (mHover.hovered ? M3.surfaceHigh : M3.surfaceHighest)
                            Behavior on color { ColorAnimation { duration: 140 } }
                            HoverHandler { id: mHover }
                            T {
                                id: mchipText
                                anchors.centerIn: parent
                                text: mchip.modelData.key
                                font.pixelSize: 12
                                font.weight: mchip.on ? Font.DemiBold : Font.Normal
                                color: mchip.on ? M3.inkPrimary : M3.ink
                            }
                            MouseArea {
                                anchors.fill: parent
                                cursorShape: Qt.PointingHandCursor
                                onClicked: {
                                    const k = mchip.modelData.key;
                                    if (k === "Super") page.modSuper = !page.modSuper;
                                    else if (k === "Ctrl") page.modCtrl = !page.modCtrl;
                                    else if (k === "Alt") page.modAlt = !page.modAlt;
                                    else page.modShift = !page.modShift;
                                    page.keys = "";
                                }
                            }
                        }
                    }
                }

                Row {
                    width: parent.width
                    spacing: 10
                    Btn {
                        text: page.adding ? "Cancel" : page.keys !== "" ? "Press another key" : "Press the key"
                        sym: page.adding ? "close" : "keyboard"
                        variant: page.adding || page.keys !== "" ? "outlined" : "filled"
                        onClicked: {
                            page.adding = !page.adding;
                            page.keys = "";
                            page.hint = "";
                            if (page.adding)
                                grabber.forceActiveFocus();
                        }
                    }
                    Rectangle {
                        visible: page.keys !== ""
                        width: Math.max(96, preview.implicitWidth + 24)
                        height: 40
                        radius: 10
                        color: M3.primary
                        T {
                            id: preview
                            anchors.centerIn: parent
                            text: page.keys
                            font.pixelSize: 13
                            font.weight: Font.DemiBold
                            color: M3.inkPrimary
                        }
                    }
                    T {
                        visible: page.adding && page.keys === ""
                        anchors.verticalCenter: parent.verticalCenter
                        text: page.modsOkay ? "Listening - press one key (" + page.mods + " + ...)" : "Pick Super, Ctrl or Alt on the left first"
                        font.pixelSize: 12
                        color: M3.inkDim
                    }
                }

                T {
                    visible: page.hint.length > 0
                    width: parent.width
                    wrapMode: Text.WordWrap
                    text: page.hint
                    font.pixelSize: 12
                    color: M3.inkDim
                }

                T {
                    visible: page.keys !== ""
                    text: "What should " + page.keys + " open?"
                    font.pixelSize: 13
                    font.weight: Font.Medium
                }

                Flow {
                    width: parent.width
                    spacing: 6
                    visible: page.keys !== ""

                    Repeater {
                        model: page.actions

                        Rectangle {
                            id: achip
                            required property var modelData
                            width: Math.max(150, Math.max(achipText.implicitWidth, achipWhy.implicitWidth) + 28)
                            height: 46
                            radius: M3.rS
                            color: aHover.hovered ? M3.secondaryContainer : M3.surfaceHigh
                            HoverHandler { id: aHover }
                            Column {
                                anchors.left: parent.left
                                anchors.leftMargin: 12
                                anchors.right: parent.right
                                anchors.rightMargin: 12
                                anchors.verticalCenter: parent.verticalCenter
                                spacing: 1
                                T {
                                    id: achipText
                                    text: achip.modelData.name
                                    font.pixelSize: 12
                                    font.weight: Font.Medium
                                }
                                T {
                                    id: achipWhy
                                    text: achip.modelData.why
                                    font.pixelSize: 10
                                    color: M3.inkDim
                                }
                            }
                            MouseArea {
                                anchors.fill: parent
                                cursorShape: Qt.PointingHandCursor
                                onClicked: page.add(achip.modelData.id)
                            }
                        }
                    }
                }
            }
        }

        // the keyboard itself: only while "listening", so the rest of the page types normally
        FocusScope {
            id: grabber
            width: 1
            height: 1
            focus: false
            Keys.onPressed: function(e) {
                if (!page.adding)
                    return;
                page.grab(e);
            }
        }
    }

    RiceSect {
        title: "START OVER"
        sub: "Puts the shipped shortcuts back. Your own entries are removed; settings and everything else stay."

        Btn {
            text: "Reset my shortcuts"
            sym: "restart_alt"
            variant: "outlined"
            onClicked: page.reset()
        }
    }
}
