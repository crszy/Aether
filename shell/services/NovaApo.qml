pragma Singleton

// Aether shell (AGPL-3.0-or-later). NovaAPO's chain, for the bar's dashboard. NovaAPO is optional: nothing here starts it
// or needs it, and `available` stays false on a PC without it. The app and its audio engine both follow edits of
// config.txt, so that file is the whole interface. The first edit ever keeps a copy of the original in `backup`.
import QtQuick
import Quickshell
import Quickshell.Io
import qs.utils
import "novaChain.js" as Chain

Singleton {
    id: root

    readonly property string dir: `${Quickshell.env("ProgramFiles") || "C:/Program Files"}/NovaAPO`.split("\\").join("/")
    property bool available: false
    property string work: ""        // what the file says, with the edits not saved yet
    property string disk: ""        // what it said when last read or written
    property bool kept: false       // the original is safe in `backup`
    readonly property var chain: Chain.parse(work)
    // a file that is not UTF-8 would be damaged by saving it
    readonly property bool editable: available && work.indexOf("\ufffd") < 0

    function edit(next) {
        if (!editable || next === work)
            return;
        work = next;
        save.restart();
    }
    function toggle(line) { edit(Chain.toggle(work, line)); }
    function setGain(db) { edit(Chain.setGain(work, db)); }
    function setBand(i, db) { edit(Chain.setBand(work, i, db)); }
    function flat() { edit(Chain.flat(work)); }
    function open() { Quickshell.execDetached([`${dir}/NovaAPO.exe`]); }

    // written once a slider rests: every save makes the engine rebuild the chain
    Timer {
        id: save
        interval: 350
        onTriggered: {
            if (root.work === root.disk)
                return;
            if (!root.kept && !backup.loaded)
                backup.setText(root.disk);
            root.kept = true;       // setText does not make it "loaded"
            root.disk = root.work;
            file.setText(root.work);
        }
    }
    Timer { id: again; interval: 500; onTriggered: file.reload() }

    FileView {
        id: backup
        path: `${Paths.state}/novaapo-config-backup.txt`
        blockLoading: true
        printErrors: false
    }
    FileView {
        id: file
        path: `${root.dir}/config/config.txt`
        watchChanges: true
        printErrors: false
        onFileChanged: reload()
        onLoaded: {
            const t = text();
            root.available = true;
            if (t === root.disk)
                return;             // our own save coming back
            save.stop();            // someone else changed it: theirs wins
            root.disk = t;
            root.work = t;
        }
        onLoadFailed: err => {
            if (root.available && err !== FileViewError.FileNotFound)
                again.restart();    // being replaced right now
            else
                root.available = false;
        }
        onSaveFailed: {
            console.warn("NovaAPO: config.txt was not saved");
            root.disk = "";
            reload();
        }
    }
}
