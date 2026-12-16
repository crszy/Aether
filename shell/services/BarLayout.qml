pragma Singleton

// ONE bar layout for every shell. ~/.config/caelestia/bar-layout.json holds widgets in plain words
// (launcher, workspaces, title, clock, music, tray, ...) in three zones: start, center, end. Every change is
// translated into the bar files the shells actually read:
//   Aether  aether-bar.json        start / center / end            (logo, window, notifs, sysmon, weather, ...)
//   DSC     rice/bar.json          layout.left / center / right    (launcher, title, notifications, bluetooth, island)
// A widget can only sit in one zone, so nothing can appear twice. A shell with no widget for an id simply does not
// get it in its list; the editor says which shell draws what instead of pretending.
import QtQuick
import Quickshell
import Quickshell.Io
import qs.utils
import "../modules/aetherbar/AetherWidgets.js" as AW

Singleton {
    id: root

    readonly property string path: Paths.config + "/bar-layout.json"

    // canonical id -> what each shell calls it (null: that shell has no such widget)
    readonly property var catalog: [
        { id: "launcher", label: "Launcher", icon: "apps", aether: "logo", dsc: "launcher" },
        { id: "workspaces", label: "Workspaces", icon: "workspaces", aether: "workspaces", dsc: "workspaces" },
        { id: "title", label: "Window title", icon: "web_asset", aether: "window", dsc: "title" },
        { id: "clock", label: "Clock", icon: "schedule", aether: "clock", dsc: "island" },
        { id: "date", label: "Date", icon: "calendar_today", aether: "date", dsc: null },
        { id: "music", label: "Now playing", icon: "music_note", aether: "music", dsc: "music" },
        { id: "media", label: "Media buttons", icon: "play_arrow", aether: "media", dsc: null },
        { id: "sysmon", label: "CPU / RAM", icon: "monitor_heart", aether: "sysmon", dsc: null },
        { id: "tray", label: "Tray", icon: "expand_more", aether: "tray", dsc: "tray" },
        { id: "volume", label: "Volume", icon: "volume_up", aether: "volume", dsc: "volume" },
        { id: "network", label: "Network", icon: "wifi", aether: "network", dsc: "network" },
        { id: "bluetooth", label: "Bluetooth", icon: "bluetooth", aether: "bluetooth", dsc: "bluetooth" },
        { id: "battery", label: "Battery", icon: "battery_full", aether: "battery", dsc: "battery" },
        { id: "notifs", label: "Notifications", icon: "notifications", aether: "notifs", dsc: "notifications" },
        { id: "power", label: "Power", icon: "power_settings_new", aether: "power", dsc: "power" },
        { id: "weather", label: "Weather", icon: "partly_cloudy_day", aether: "weather", dsc: null },
        { id: "keyboard", label: "Keyboard", icon: "keyboard", aether: "keyboard", dsc: null },
        { id: "spacer", label: "Spacer", icon: "drag_handle", aether: "spacer", dsc: null }
    ]

    // the icon a widget draws with, for the chips and the bar preview
    function iconOf(id: string): string {
        const w = root.spec(id);
        return w && w.icon ? w.icon : "circle";
    }

    readonly property var zones: ["start", "center", "end"]
    readonly property var zoneNames: [
        { key: "start", label: "Left" },
        { key: "center", label: "Centre" },
        { key: "end", label: "Right" }
    ]

    property var layout: null      // { start: [...], center: [...], end: [...] }
    property bool wantSeed: false  // the bar files were not read yet when seeding was asked for

    function spec(id: string): var {
        for (let i = 0; i < root.catalog.length; i++) {
            if (root.catalog[i].id === id)
                return root.catalog[i];
        }
        // your own widget (~/.config/caelestia/user/widgets/<Name>.qml): only the Aether bar draws those
        if (String(id).indexOf("user:") === 0 && UserExt.validName(String(id).slice(5)))
            return { id: id, label: String(id).slice(5), icon: "widgets", aether: id, dsc: null, user: true };
        // an app on the bar, and the Aether bar's own widgets the other shells have no word for
        if (String(id).indexOf("app:") === 0)
            return { id: id, label: String(id).slice(4), icon: "apps", aether: id, dsc: null, aetherOnly: true };
        // another shell's own widget ("dms:CpuMonitor"): the Aether bar hosts those
        if (/^(dms|noctalia|zenith|end4):[A-Z]\w*$/.test(String(id)))
            return { id: id, label: AW.guest(id).name, icon: "extension", aether: id, dsc: null, aetherOnly: true };
        for (let i = 0; i < AW.list.length; i++) {
            if (AW.list[i].id === id)
                return { id: id, label: AW.list[i].name, icon: AW.list[i].icon, aether: id, dsc: null, aetherOnly: true };
        }
        return null;
    }

    // the Aether bar's word for a widget -> the plain one used here
    function fromAether(wid: string): string {
        for (let i = 0; i < root.catalog.length; i++) {
            if (root.catalog[i].aether === wid)
                return root.catalog[i].id;
        }
        return wid;
    }

    // The Aether bar is changed in many places (a look, the rice file, dragging on the Rice page, by hand). This
    // layout follows it and NEVER writes back from here: doing that put an old list over the bar right after every
    // change of look. Only an edit of this layout itself (save) is translated into the bars.
    function adopt(): void {
        const a = BarFiles.aether;
        if (!root.layout || !a)
            return;
        const l = { start: [], center: [], end: [] };
        const seen = [];
        for (let z = 0; z < root.zones.length; z++) {
            const name = root.zones[z];
            const onBar = Array.isArray(a[name]) ? a[name] : [];
            for (let i = 0; i < onBar.length; i++) {
                const id = root.fromAether(String(onBar[i]));
                if (seen.indexOf(id) >= 0 || !root.spec(id))
                    continue;
                seen.push(id);
                l[name].push(id);
            }
        }
        if (JSON.stringify(l) === JSON.stringify({ start: root.layout.start, center: root.layout.center, end: root.layout.end }))
            return;
        root.layout = l;
        root.store();
    }

    Connections {
        target: BarFiles

        function onAetherChanged(): void {
            root.adopt();
        }
    }

    function label(id: string): string {
        const s = root.spec(id);
        return s ? s.label : id;
    }

    // which shells can actually draw it - shown so a list never silently loses a widget
    function note(id: string): string {
        const s = root.spec(id);
        if (!s)
            return "not a known widget";
        if (s.user)
            return "your widget - Aether bar only";
        if (s.aetherOnly)
            return "Aether only";
        if (s.aether && s.dsc)
            return "";
        return s.aether ? "Aether only" : "DarkShadowShell only";
    }

    function zoneItems(name: string): var {
        return root.layout && root.layout[name] ? root.layout[name] : [];
    }

    function inLayout(id: string): string {
        for (let z = 0; z < root.zones.length; z++) {
            if (root.zoneItems(root.zones[z]).indexOf(id) >= 0)
                return root.zones[z];
        }
        return "";
    }

    function available(): var {
        const out = [];
        for (let i = 0; i < root.catalog.length; i++) {
            if (root.inLayout(root.catalog[i].id) === "")
                out.push(root.catalog[i].id);
        }
        const mine = UserExt.widgetNames || [];
        for (let i = 0; i < mine.length; i++) {
            if (root.inLayout("user:" + mine[i]) === "")
                out.push("user:" + mine[i]);
        }
        return out;
    }

    function add(name: string, id: string): void {
        if (!root.layout || root.inLayout(id) !== "")
            return;   // one place only
        root.layout[name].push(id);
        root.save();
    }

    // What the editor has picked up. Kept here (not in the page) so the settings window's own Escape can
    // release it first and only then fall through to clearing the search / closing the window.
    property string heldId: ""
    property string heldZone: ""

    function cancelHeld(): void {
        root.heldId = "";
        root.heldZone = "";
    }

    // pick up, or drop before another widget (same zone = reorder, other zone = move)
    function pick(zoneName: string, id: string): void {
        if (root.heldId === "") {
            root.heldId = id;
            root.heldZone = zoneName;
            return;
        }
        if (root.heldId === id) {
            root.cancelHeld();
            return;
        }
        root.moveBefore(root.heldZone, root.heldId, zoneName, id);
        root.cancelHeld();
    }

    function dropAtEnd(zoneName: string): void {
        if (root.heldId === "")
            return;
        root.moveBefore(root.heldZone, root.heldId, zoneName, "");
        root.cancelHeld();
    }

    // move a widget without deleting it: to the front of beforeId in toZone, or to the end of that zone.
    // This is both the reorder (same zone) and the move between zones (different zone).
    function moveBefore(fromZone: string, id: string, toZone: string, beforeId: string): void {
        if (!root.layout || !root.layout[fromZone] || !root.layout[toZone])
            return;
        const from = root.layout[fromZone].indexOf(id);
        if (from < 0)
            return;
        root.layout[fromZone].splice(from, 1);
        const target = root.layout[toZone];
        const i = beforeId ? target.indexOf(beforeId) : -1;
        if (i >= 0)
            target.splice(i, 0, id);
        else
            target.push(id);
        root.save();
    }

    function remove(name: string, id: string): void {
        if (!root.layout)
            return;
        const i = root.layout[name].indexOf(id);
        if (i < 0)
            return;
        root.layout[name].splice(i, 1);
        root.save();
    }

    function save(): void {
        root.layout = JSON.parse(JSON.stringify(root.layout));
        root.store();
        root.translate();
    }

    // what this object wrote lately: reading it back is not an edit by hand
    property string lastText: ""
    property var ownTexts: []

    function store(): void {
        const t = JSON.stringify(root.layout, null, 2) + "\n";
        root.lastText = t;
        root.ownTexts = root.ownTexts.concat([t]);
        ownTimer.restart();
        file.setText(t);
    }

    Timer {
        id: ownTimer

        interval: 3000
        onTriggered: root.ownTexts = []
    }

    // canonical list -> each shell's own ids, same zones, duplicates dropped per shell too
    function translate(): void {
        if (!root.layout)
            return;
        const aether = { start: [], center: [], end: [] };
        const dsc = { start: [], center: [], end: [] };
        for (let z = 0; z < root.zones.length; z++) {
            const name = root.zones[z];
            const items = root.zoneItems(name);
            for (let i = 0; i < items.length; i++) {
                const s = root.spec(items[i]);
                if (!s)
                    continue;
                if (s.aether && aether[name].indexOf(s.aether) < 0)
                    aether[name].push(s.aether);
                if (s.dsc && dsc[name].indexOf(s.dsc) < 0)
                    dsc[name].push(s.dsc);
            }
        }
        BarFiles.writePaths("aetherBar", [["start", aether.start], ["center", aether.center], ["end", aether.end]]);
        BarFiles.writePaths("riceBar", [["layout.left", dsc.start], ["layout.center", dsc.center], ["layout.right", dsc.end]]);
    }

    // First run: the union of what the bars already show, so nothing disappears and both keep their widgets.
    function seed(): void {
        const a = BarFiles.aether;
        const r = BarFiles.rice;
        if (!a && !r) {
            root.wantSeed = true;   // files not read yet; the timer below tries again
            return;
        }
        // only the ids the shells spell differently need translating back; music/media are separate widgets
        const back = {
            notifications: "notifs", island: "clock"
        };
        const l = { start: [], center: [], end: [] };
        const holds = (id) => l.start.indexOf(id) >= 0 || l.center.indexOf(id) >= 0 || l.end.indexOf(id) >= 0;
        const addTo = (zoneName, ids, aether) => {
            for (let i = 0; ids && i < ids.length; i++) {
                const id = aether ? root.fromAether(String(ids[i])) : back[ids[i]] || ids[i];
                if (root.spec(id) && !holds(id))
                    l[zoneName].push(id);
            }
        };
        if (a) {
            addTo("start", a.start, true);
            addTo("center", a.center, true);
            addTo("end", a.end, true);
        }
        if (r && r.layout) {
            addTo("start", r.layout.left);
            addTo("center", r.layout.center);
            addTo("end", r.layout.right);
        }
        if (l.start.length + l.center.length + l.end.length === 0) {
            l.start = ["launcher", "workspaces", "title"];
            l.center = ["clock"];
            l.end = ["music", "sysmon", "tray", "volume", "network", "notifs", "power"];
        }
        root.layout = l;
        root.save();
    }

    Timer {
        interval: 400
        repeat: true
        running: root.wantSeed

        onTriggered: if (BarFiles.aether || BarFiles.rice) {
            root.wantSeed = false;
            root.seed();
        }
    }

    FileView {
        id: file

        path: root.path
        watchChanges: true
        printErrors: false
        onFileChanged: reload()
        onLoaded: {
            const t = text();
            if (t === root.lastText || root.ownTexts.indexOf(t) >= 0)
                return;
            if (t === "" && root.layout)
                return;                 // emptied to be written again: the change that fills it comes next
            const first = root.lastText === "";
            try {
                const j = JSON.parse(t);
                root.layout = {
                    start: Array.isArray(j.start) ? j.start : [],
                    center: Array.isArray(j.center) ? j.center : [],
                    end: Array.isArray(j.end) ? j.end : []
                };
                root.lastText = t;
                if (first)
                    root.adopt();       // starting up: the bar may have changed since this was written
                else
                    root.translate();   // edited by hand: the bars follow
            } catch (e) {
                root.layout = null;
                root.seed();
            }
        }
        // seed on every read failure, not just a missing file: layout null leaves zoneItems() empty and every bar blank
        onLoadFailed: root.seed()
    }
}
