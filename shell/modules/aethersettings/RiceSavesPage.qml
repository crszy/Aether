// Saved rices: keep the whole look under a name and put it back later. saves.ps1 does the work in its own process;
// putting one back stops the shell, swaps the files and starts it again, so this window closes with it.
import QtQuick
import Quickshell
import Quickshell.Io
import qs.services as Cae

Column {
    id: sp

    property var saves: []
    property var last: null            // how the last "Put it back" ended: { ok, error, name }
    property bool loaded: false
    property bool restoring: false
    property string error: ""
    property string asked: ""          // "<what>:<id>" waiting for a second click
    property string renaming: ""       // id of the row whose name is being typed
    property var queue: []
    property string current: ""        // the action that is running
    readonly property bool saving: sp.current === "save"
    readonly property var mine: sp.saves.filter(s => !s.auto)
    readonly property var autos: sp.saves.filter(s => s.auto)

    function run(args: var): void {
        sp.queue.push(args);
        if (!proc.running)
            sp.next();
    }
    function next(): void {
        sp.current = "";
        if (!sp.queue.length)
            return;
        const args = sp.queue.shift();
        sp.current = args[1];
        proc.command = ["powershell.exe", "-NoProfile", "-NonInteractive", "-WindowStyle", "Hidden", "-ExecutionPolicy", "Bypass",
            "-File", Quickshell.shellPath("modules/aethersettings/saves.ps1")].concat(args);
        proc.running = true;
    }
    // "n:" in front: a name that starts with "-" would read as an option
    function label(n: string): string {
        return "n:" + encodeURIComponent(n);
    }
    function save(): void {
        const n = nameField.text.trim();
        if (sp.saving || sp.restoring)
            return;
        if (n === "") {
            nameField.focusInput();
            return;
        }
        sp.run(["-Action", "save", "-Label", sp.label(n)]);
    }
    function rename(id: string, n: string): void {
        sp.renaming = "";
        if (n.trim() !== "")
            sp.run(["-Action", "rename", "-Id", id, "-Label", sp.label(n.trim())]);
    }
    // the first click asks, the second one does it
    function ask(what: string, id: string): bool {
        const k = what + ":" + id;
        if (sp.asked === k) {
            sp.asked = "";
            return true;
        }
        sp.asked = k;
        askTimer.restart();
        return false;
    }
    function restore(id: string): void {
        sp.restoring = true;
        sp.run(["-Action", "restore", "-Id", id, "-Launcher", StoreHub.launcher.replace(/\//g, "\\")]);
    }
    function when(iso: string): string {
        const d = new Date(iso);
        return isNaN(d.getTime()) ? "" : Qt.formatDateTime(d, "d MMM yyyy, hh:mm");
    }

    width: parent ? parent.width : 900
    spacing: 16

    onVisibleChanged: if (visible) sp.run(["-Action", "list"])
    Component.onCompleted: if (visible) sp.run(["-Action", "list"])

    // saved from a launcher while this page is open
    Connections {
        target: Cae.UserExt
        function onRicesChanged(): void {
            if (sp.visible && !proc.running)
                sp.run(["-Action", "list"]);
        }
    }

    Timer { id: askTimer; interval: 5000; onTriggered: sp.asked = "" }
    // the restart is out of our hands by then: if the shell is still here, say so instead of waiting for ever
    Timer {
        interval: 30000
        running: sp.restoring
        onTriggered: {
            sp.restoring = false;
            sp.error = "The shell did not restart, so nothing was changed. Try again.";
        }
    }

    Process {
        id: proc
        stdout: StdioCollector {
            onStreamFinished: {
                const line = String(this.text || "").trim().split(/\r?\n/).pop();
                let j;
                try {
                    j = JSON.parse(line);
                } catch (e) {
                    j = { ok: false, error: "The helper that saves rices did not answer" };
                }
                if (!j.ok) {
                    sp.error = j.error || "That did not work";
                    sp.restoring = false;
                    return;
                }
                sp.error = "";
                if (j.saves !== undefined) {
                    sp.saves = j.saves;
                    sp.last = j.last || null;
                    sp.loaded = true;
                    Cae.UserExt.reloadRices();   // >rices in the launchers
                }
                if (j.saved) {
                    nameField.text = "";
                    Sfx.play("done");
                }
            }
        }
        onExited: sp.next()
    }

    component SaveRow: Rectangle {
        id: sr
        required property var modelData
        readonly property bool editing: sp.renaming === sr.modelData.id
        width: parent ? parent.width : 400
        height: 78
        radius: M3.rM
        color: srHover.hovered ? M3.surfaceHigh : M3.surfaceC
        Behavior on color { ColorAnimation { duration: 140 } }
        HoverHandler { id: srHover }

        Rectangle {   // its wallpaper, or an icon for a video or a save without a picture
            id: pic
            anchors.left: parent.left
            anchors.leftMargin: 12
            anchors.verticalCenter: parent.verticalCenter
            width: 96
            height: 54
            radius: 10
            color: M3.surfaceHighest
            clip: true
            Icon {
                anchors.centerIn: parent
                visible: img.status !== Image.Ready
                name: "palette"
                size: 20
                color: M3.inkDim
            }
            Image {
                id: img
                anchors.fill: parent
                source: /\.(jpe?g|png|webp|bmp|gif)$/i.test(sr.modelData.wallpaper)
                    ? "file:///" + encodeURI(sr.modelData.wallpaper).replace(/#/g, "%23").replace(/\?/g, "%3F") : ""
                sourceSize.width: 192
                asynchronous: true
                fillMode: Image.PreserveAspectCrop
            }
        }
        Column {
            visible: !sr.editing
            anchors.left: pic.right
            anchors.leftMargin: 14
            anchors.right: btns.left
            anchors.rightMargin: 14
            anchors.verticalCenter: parent.verticalCenter
            spacing: 3
            T { text: sr.modelData.name; width: parent.width; elide: Text.ElideRight; font.pixelSize: 14; font.weight: Font.Medium }
            T {
                text: sp.when(sr.modelData.created) + (sr.modelData.shell && sr.modelData.shell !== "aether" ? "  -  " + sr.modelData.shell : "")
                width: parent.width
                elide: Text.ElideRight
                font.pixelSize: 12
                color: M3.inkDim
            }
        }
        Field {
            id: edit
            visible: sr.editing
            anchors.left: pic.right
            anchors.leftMargin: 14
            anchors.right: btns.left
            anchors.rightMargin: 14
            anchors.verticalCenter: parent.verticalCenter
            onAccepted: sp.rename(sr.modelData.id, edit.text)
        }
        Row {
            id: btns
            anchors.right: parent.right
            anchors.rightMargin: 14
            anchors.verticalCenter: parent.verticalCenter
            spacing: 8
            Btn {
                readonly property bool sure: sp.asked === "delete:" + sr.modelData.id
                visible: !sr.editing
                enabled: !sp.restoring
                text: sure ? "Delete for good?" : "Delete"
                variant: sure ? "danger" : "text"
                onClicked: if (sp.ask("delete", sr.modelData.id)) sp.run(["-Action", "delete", "-Id", sr.modelData.id])
            }
            Btn {
                enabled: !sp.restoring
                text: sr.editing ? "Save name" : (sr.modelData.auto ? "Name and keep" : "Rename")
                variant: "outlined"
                onClicked: {
                    if (sr.editing) {
                        sp.rename(sr.modelData.id, edit.text);
                        return;
                    }
                    edit.text = sr.modelData.name;
                    sp.renaming = sr.modelData.id;
                    edit.focusInput();
                }
            }
            Btn {
                readonly property bool sure: sp.asked === "restore:" + sr.modelData.id
                visible: !sr.editing
                enabled: !sp.restoring
                text: sure ? "Restart and switch?" : "Put it back"
                sym: "settings_backup_restore"
                variant: "filled"
                onClicked: if (sp.ask("restore", sr.modelData.id)) sp.restore(sr.modelData.id)
            }
        }
    }

    RiceSect {
        title: "SAVE WHAT YOU HAVE NOW"
        sub: "Wallpaper, colours, bar, dock, lock screen, widgets, window manager, every shell's own settings, Windows' light or dark mode and accent colour, under one name. From any launcher: >rices save and a name."

        Rectangle {
            width: parent.width
            height: 72
            radius: M3.rM
            color: M3.surfaceC
            Field {
                id: nameField
                anchors.left: parent.left
                anchors.leftMargin: 14
                anchors.right: saveBtn.left
                anchors.rightMargin: 12
                anchors.verticalCenter: parent.verticalCenter
                placeholder: "Name it, for example Night Tokyo"
                onAccepted: sp.save()
            }
            Btn {
                id: saveBtn
                anchors.right: parent.right
                anchors.rightMargin: 14
                anchors.verticalCenter: parent.verticalCenter
                enabled: !sp.saving && !sp.restoring
                text: sp.saving ? "Saving..." : "Save this rice"
                sym: "bookmark_add"
                variant: "filled"
                onClicked: sp.save()
            }
        }
        T {
            visible: text !== ""
            width: parent.width
            wrapMode: Text.WordWrap
            font.pixelSize: 12
            readonly property bool failed: sp.error !== "" || (sp.last !== null && !sp.last.ok)
            color: failed ? M3.error : M3.inkDim
            text: sp.restoring ? "Switching. The desktop goes away for a few seconds and comes back with the saved look."
                : sp.error !== "" ? sp.error
                : sp.last !== null && !sp.last.ok ? "\"" + sp.last.name + "\" could not be put back, so your look was left as it was: " + sp.last.error
                : ""
        }
    }

    RiceSect {
        title: "YOUR SAVED RICES"
        sub: "Putting one back restarts the shell. What you have at that moment is saved first, so you can always go back. Your PIN and this PC's own settings stay. From any launcher: >rices and the name."

        T {
            visible: sp.loaded && sp.mine.length === 0
            text: "Nothing saved yet."
            font.pixelSize: 13
            color: M3.inkDim
        }
        Repeater {
            model: sp.mine
            SaveRow {}
        }
    }

    RiceSect {
        visible: sp.autos.length > 0
        title: "SAVED BEFORE A SWITCH"
        sub: "Made by themselves each time you put a rice back. The newest ten stay; give one a name to keep it."

        Repeater {
            model: sp.autos
            SaveRow {}
        }
    }
}
