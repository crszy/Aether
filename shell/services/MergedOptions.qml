pragma Singleton

// EVERY option, merged by name. Instead of hand-listing the ones worth a row, this walks the bar files the shells
// read, flattens them, and produces one row per option path. An option spelled the same in two files becomes ONE
// row that writes both - no per-shell picking, no duplicates. Where the shells spell the same idea differently the
// hand-written schema.js rows still do the translation; those paths are passed in through `exclude` so nothing is
// offered twice.
//   booleans  -> a switch
//   numbers   -> a slider ONLY where this file knows the real range (knownBounds). A number whose meaning is not
//                known here (displayType, capitalisation, a file's version field) gets no slider at all - it is
//                listed as skipped and left in the JSON, because a slider over an unknown range is a lie.
//   strings   -> not offered (theme names, paths, commands have no honest generic control: they stay in the JSON)
//   arrays / objects -> walked into; lists stay in the JSON view
import QtQuick
import Quickshell

Singleton {
    id: root

    readonly property var stores: ["aetherBar", "caelestiaBar", "riceBar"]
    readonly property var storeNames: ({
            aetherBar: "Aether",
            caelestiaBar: "Caelestia",
            riceBar: "DarkShadowShell"
        })

    // The ranges that are actually true for these files. Anything not listed here gets no slider.
    // path -> from, to, step, decimals, unit. The comments say where the truth comes from.
    readonly property var knownBounds: ({
            barHeight: { from: 24, to: 64, step: 1, decimals: 0, unit: " px" },          // the merged Height row's range
            height: { from: 24, to: 64, step: 1, decimals: 0, unit: " px" },
            radius: { from: 0, to: 32, step: 1, decimals: 0, unit: " px" },               // capped again at height/2
            gap: { from: 0, to: 32, step: 1, decimals: 0, unit: " px" },
            barOpacity: { from: 0.2, to: 1, step: 0.02, decimals: 2, unit: "" },          // a fraction, by definition
            opacity: { from: 0.2, to: 1, step: 0.02, decimals: 2, unit: "" },
            workspaces: { from: 1, to: 20, step: 1, decimals: 0, unit: "" },              // how many exist to switch to
            "workspaces.shown": { from: 1, to: 20, step: 1, decimals: 0, unit: "" },
            "workspaces.maxWindowIcons": { from: 0, to: 20, step: 1, decimals: 0, unit: "" },
            tray_size: { from: 12, to: 32, step: 1, decimals: 0, unit: " px" },           // an icon size
            dockIcon: { from: 24, to: 96, step: 2, decimals: 0, unit: " px" },
            island_close: { from: 1, to: 30, step: 1, decimals: 0, unit: " s" },          // seconds before it closes
            dragThreshold: { from: 0, to: 60, step: 1, decimals: 0, unit: " px" }
        })

    property var exclude: []   // "store:path" pairs the hand-written rows already cover

    readonly property var rows: root.build()
    readonly property var skippedNumbers: root.findSkippedNumbers()

    function boundsFor(path: string): var {
        const b = root.knownBounds[path];
        return b ? b : null;
    }

    function flatten(obj: var, prefix: string, out: var): void {
        for (let k in obj) {
            const v = obj[k];
            if (v === null || v === undefined)
                continue;
            const p = prefix.length > 0 ? prefix + "." + k : k;
            if (Array.isArray(v))
                continue;   // lists (widget order, exclusions) have their own editors
            if (typeof v === "object") {
                root.flatten(v, p, out);
                continue;
            }
            out.push({
                path: p,
                value: v
            });
        }
    }

    // every scalar of every store, or only those not already covered
    function scalars(onlyUncovered: bool): var {
        const seen = [];
        for (let i = 0; i < root.stores.length; i++) {
            const name = root.stores[i];
            const data = BarFiles.store(name);
            if (!data)
                continue;
            const flat = [];
            root.flatten(data, "", flat);
            for (let j = 0; j < flat.length; j++) {
                const f = flat[j];
                const kind = typeof f.value === "boolean" ? "bool" : typeof f.value === "number" ? "number" : typeof f.value === "string" ? "string" : "";
                if (kind === "")
                    continue;
                if (onlyUncovered && root.exclude.indexOf(name + ":" + f.path) >= 0)
                    continue;
                seen.push({
                    store: name,
                    path: f.path,
                    kind: kind,
                    value: f.value
                });
            }
        }
        return seen;
    }

    function build(): var {
        const map = {};
        const all = root.scalars(true);
        for (let j = 0; j < all.length; j++) {
            const f = all[j];
            if (f.kind === "string")
                continue;   // strings have no honest generic control
            if (f.kind === "number" && !root.boundsFor(f.path))
                continue;   // unknown range: no slider at all
            if (!map[f.path]) {
                map[f.path] = {
                    path: f.path,
                    kind: f.kind,
                    stores: [],
                    sample: f.value
                };
            }
            if (map[f.path].stores.indexOf(f.store) < 0)
                map[f.path].stores.push(f.store);
        }
        const out = [];
        for (let p in map)
            out.push(map[p]);
        out.sort((a, b) => a.path < b.path ? -1 : a.path > b.path ? 1 : 0);
        return out;
    }

    // numbers that had no known range, so the page can say so instead of pretending they do not exist
    function findSkippedNumbers(): var {
        const all = root.scalars(true);
        const out = [];
        for (let i = 0; i < all.length; i++) {
            const f = all[i];
            if (f.kind === "number" && !root.boundsFor(f.path) && out.indexOf(f.path) < 0)
                out.push(f.path);
        }
        return out;
    }

    // "showOnHover" -> "Show on hover", "workspaces.shown" -> "Shown"
    function label(path: string): string {
        const last = path.split(".").pop();
        const words = last.replace(/([a-z0-9])([A-Z])/g, "$1 $2").replace(/_/g, " ").toLowerCase();
        return words.charAt(0).toUpperCase() + words.slice(1);
    }

    function section(path: string): string {
        const parts = path.split(".");
        if (parts.length === 1)
            return "The bar itself";
        return parts.slice(0, -1).join(" · ");
    }

    function where(row: var): string {
        const names = [];
        for (let i = 0; i < row.stores.length; i++)
            names.push(root.storeNames[row.stores[i]] || row.stores[i]);
        return names.join(" + ");
    }

    function write(row: var, value: var): void {
        const b = root.boundsFor(row.path);
        const v = row.kind === "number" && b ? Math.min(b.to, Math.max(b.from, value)) : value;
        for (let i = 0; i < row.stores.length; i++)
            BarFiles.write(row.stores[i], row.path, v);
    }
}
