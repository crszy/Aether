pragma Singleton

// Aether: your own launcher commands (~/.config/caelestia/user/commands.json) for Ryoku's launcher.
// Ryoku only lists them; Aether runs them (ryoku-shell aether run <name> -> qs ipc call user run <name>).
import QtQuick
import Quickshell
import Quickshell.Io

Singleton {
    id: root

    readonly property string home: String(Quickshell.env("HOME") || Quickshell.env("USERPROFILE") || "").replace(/\\/g, "/")
    property var commands: []

    property var rices: []   // saved rices [{ id, name, auto }], newest first (Aether's saves.ps1 writes the file)

    // ">rices", ">rices save <name>", ">rices load <name>": what Aether's own launchers list (UserExt.riceMatching);
    // null when the text is something else
    function riceList(text: string): var {
        const m = /^>\s*rices?(?:\s+(.*))?$/i.exec(String(text || "").trim());
        if (!m)
            return null;
        const item = (name, description, run) => ({ id: "aether:" + run, name: name, description: description, argv: ["ryoku-shell", "aether", "run", run] });
        const open = item("rices", "Saved rices - open the list, or type a name to put one back", "rices");
        const save = item("rices save", "Keep the look you have now. Type a name after it, or leave it to today's date", "rices save");
        const rest = (m[1] || "").trim();
        const named = /^save(?:\s+(.*))?$/i.exec(rest);
        if (named) {
            const label = (named[1] || "").trim().slice(0, 60);
            return [label ? item("rices save " + label, "Keep the look you have now under this name", "rices save n:" + encodeURIComponent(label)) : save];
        }
        const low = rest.toLowerCase();
        const word = low.replace(/^load(\s+|$)/, "");
        const out = [open, save].filter(c => low === "" || c.name.startsWith("rices " + low));
        const seen = {};
        for (const s of root.rices) {
            if (s.auto)
                continue;
            const k = String(s.name).toLowerCase();
            seen[k] = (seen[k] || 0) + 1;
            const label = seen[k] > 1 ? s.name + " (" + seen[k] + ")" : String(s.name);
            if (word === "" || "load".startsWith(word) || label.toLowerCase().includes(word))
                out.push(item("rices load " + label, "Put it back - Aether restarts", "rices #" + s.id));
        }
        return (out.length ? out : [open, save]).slice(0, 30);
    }

    // [{ id, name, description, argv }] for a typed ">...": the saved rices, or Aether Settings + your commands whose
    // name starts with / contains the query. argv goes to Ryoku's Spawn.run
    function list(text: string): var {
        const saved = root.riceList(text);
        if (saved)
            return saved;
        const q = String(text || "").replace(/^>\s*/, "").trim().toLowerCase();
        const out = [];
        if ("aether".indexOf(q) === 0 && q.length > 0)
            out.push({ id: "aether:settings", name: "Aether Settings", description: "Every shell, rices and pieces", argv: ["ryoku-shell", "aether"] });
        for (const c of root.commands) {
            const n = String(c.name).toLowerCase();
            if (q.length === 0 || n.indexOf(q) >= 0)
                out.push({ id: "aether:user:" + c.name, name: String(c.name), description: String(c.description || "Your command (commands.json)"), argv: ["ryoku-shell", "aether", "run", String(c.name)] });
        }
        // from the third letter on: shorter text is still a search of the launcher's own
        if (q.length === 0 || (q.length >= 3 && "rices".startsWith(q)))
            out.push(root.riceList(">rices")[0]);
        return out;
    }

    // the same as rows for Ryoku's own launcher (its package search hands the text over without the ">")
    function rows(text: string, Spawn: var): var {
        return root.list(">" + String(text || "").replace(/^>\s*/, "")).map(e => ({
            id: e.id, title: e.name, subtitle: e.description, icon: "", type: "Aether", score: 0,
            actions: [{ id: "run", name: "Open", icon: "", execute: function () { Spawn.run(e.argv); } }]
        }));
    }

    FileView {
        path: `${root.home}/.local/state/caelestia/rices.json`
        watchChanges: true
        printErrors: false
        onFileChanged: reload()
        onLoaded: {
            try {
                root.rices = (JSON.parse(text()).saves || []).filter(s => s && s.id && s.name);
            } catch (e) {}   // half written: the change that finishes it comes next
        }
    }
    FileView {
        path: `${root.home}/.config/caelestia/user/commands.json`
        watchChanges: true
        printErrors: false
        onFileChanged: reload()
        onLoaded: {
            try {
                const j = JSON.parse(text());
                const list = Array.isArray(j) ? j : (j.commands ?? []);
                root.commands = list.filter(c => c && typeof c.name === "string" && c.name.length > 0);
            } catch (e) {
                console.warn("[aether] commands.json:", e);
            }
        }
    }
}
