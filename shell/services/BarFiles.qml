pragma Singleton

// The bars keep their layout in a file of their own:
//   Aether             ~/.config/caelestia/aether-bar.json
//   Caelestia          ~/.config/caelestia/bar.json
//   DarkShadowShell    ~/.config/rice/bar.json
// The schema rows (modules/aethersettings/schema.js + SchemaRows.qml) read and write them through here.
//
// Deliberately NOT a JsonAdapter: those only know the keys they declare, so writing back a file whose nested
// objects they never saw (Caelestia's bar.json has scrollActions, popouts, workspaces...) would drop them. This
// keeps the whole parsed object, changes one leaf, and writes the file back unchanged everywhere else.
import QtQuick
import Quickshell
import Quickshell.Io
import qs.utils

Singleton {
    id: root

    readonly property string aetherPath: Paths.config + "/aether-bar.json"
    readonly property string caelestiaPath: Paths.config + "/bar.json"
    readonly property string ricePath: Paths.home + "/.config/rice/bar.json"

    property var aether: null      // the parsed file, or null until it is read (missing file = no rows to write)
    property var caelestia: null
    property var rice: null

    function store(name: string): var {
        return name === "aetherBar" ? root.aether : name === "caelestiaBar" ? root.caelestia : name === "riceBar" ? root.rice : null;
    }

    function read(name: string, key: string): var {
        let node = root.store(name);
        if (!node)
            return undefined;
        const parts = key.split(".");
        for (let i = 0; i < parts.length; i++) {
            if (node === null || node === undefined)
                return undefined;
            node = node[parts[i]];
        }
        return node;
    }

    function write(name: string, key: string, value: var): void {
        const base = root.store(name);
        if (!base)
            return;
        const parts = key.split(".");
        let node = base;
        for (let i = 0; i < parts.length - 1; i++) {
            if (!node || node[parts[i]] === undefined)
                return;
            node = node[parts[i]];
        }
        const last = parts[parts.length - 1];
        const cur = node[last];
        if (cur === undefined)
            return;   // never invent keys in someone else's file
        node[last] = typeof cur === "boolean" ? value === true || value === "true" || value === "1"
            : typeof cur === "number" ? Number(value) : value;

        // a fresh object, so every row bound to this store re-reads
        const copy = JSON.parse(JSON.stringify(base));
        if (name === "aetherBar") {
            root.aether = copy;
            aetherFile.setText(JSON.stringify(copy, null, 4) + "\n");
        } else if (name === "caelestiaBar") {
            root.caelestia = copy;
            caeFile.setText(JSON.stringify(copy, null, 2) + "\n");
        } else {
            root.rice = copy;
            riceFile.setText(JSON.stringify(copy) + "\n");
        }
    }

    // set several paths of one file in a single write (the merged layout writes 3-6 keys at once)
    function writePaths(name: string, pairs: var): void {
        const base = root.store(name);
        if (!base)
            return;
        for (let i = 0; i < pairs.length; i++) {
            const parts = pairs[i][0].split(".");
            let node = base;
            for (let j = 0; j < parts.length - 1; j++) {
                if (!node || node[parts[j]] === undefined)
                    break;
                node = node[parts[j]];
            }
            if (node && node[parts[parts.length - 1]] !== undefined)
                node[parts[parts.length - 1]] = pairs[i][1];
        }
        const copy = JSON.parse(JSON.stringify(base));
        if (name === "aetherBar") {
            root.aether = copy;
            aetherFile.setText(JSON.stringify(copy, null, 4) + "\n");
        } else if (name === "caelestiaBar") {
            root.caelestia = copy;
            caeFile.setText(JSON.stringify(copy, null, 2) + "\n");
        } else {
            root.rice = copy;
            riceFile.setText(JSON.stringify(copy) + "\n");
        }
    }

    FileView {
        id: aetherFile

        path: root.aetherPath
        watchChanges: true
        printErrors: false
        onFileChanged: reload()
        onLoaded: {
            try {
                root.aether = JSON.parse(text());
            } catch (e) {
                root.aether = null;
            }
        }
        onLoadFailed: root.aether = null
    }

    FileView {
        id: caeFile

        path: root.caelestiaPath
        watchChanges: true
        printErrors: false
        onFileChanged: reload()
        onLoaded: {
            try {
                root.caelestia = JSON.parse(text());
            } catch (e) {
                root.caelestia = null;
            }
        }
        onLoadFailed: root.caelestia = null
    }

    FileView {
        id: riceFile

        path: root.ricePath
        watchChanges: true
        printErrors: false
        onFileChanged: reload()
        onLoaded: {
            try {
                root.rice = JSON.parse(text());
            } catch (e) {
                root.rice = null;
            }
        }
        onLoadFailed: root.rice = null
    }
}
