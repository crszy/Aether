// Aether shell (AGPL-3.0-or-later). The Aether bar, island dock and dashboard settings:
// ~/.config/caelestia/aether-bar.json (Settings > Bar > Aether bar edits it; hand edits are picked up live).
// The bar's layout is Ryoku's (start / centre / end zones on a floating rail); the widget list mixes
// Ryoku's catalog with end-4, DarkShadowShell and serpantinum ideas. Widget ids: see AetherWidgets.js.
pragma Singleton
import QtQuick
import Quickshell
import Quickshell.Io
import qs.utils

Singleton {
    id: root

    readonly property string path: `${Paths.config}/aether-bar.json`
    property bool loaded: false

    // runtime only (not saved): the dashboard the clock / music widget opens
    property bool dashOpen: false
    property string dashTab: "home"
    property var dashScreen: null
    function toggleDash(tab, screen) {
        if (dashOpen && (tab === undefined || tab === dashTab)) {
            dashOpen = false;
            return;
        }
        if (tab !== undefined)
            dashTab = tab;
        if (screen !== undefined)
            dashScreen = screen;
        dashOpen = true;
    }

    // runtime only: the desktop right-click menu
    property bool menuOpen: false
    property real menuX: 0
    property real menuY: 0
    property var menuScreen: null
    function openDeskMenu(screen, x, y) {
        menuScreen = screen;
        menuX = x;
        menuY = y;
        menuOpen = true;
    }

    // Ryoku's desktop-widget layer sits above Aether's wallpaper and catches the right-clicks on the bare desktop;
    // it hands them here so the desktop menu is always Aether's (qs ipc call aetherdesk menu <screen> <x> <y>)
    IpcHandler {
        target: "aetherdesk"
        function menu(screen: string, x: string, y: string): void {
            const s = Quickshell.screens.find(sc => sc.name === screen) || Quickshell.screens[0];
            root.openDeskMenu(s, Number(x), Number(y));
        }
    }

    // runtime only: the wallpaper picker (Super+W). Each press of the key moves one wallpaper on, the motion as
    // quick as the presses; holding the key freezes every animation until it is let go.
    property bool pickerOpen: false
    property bool pickerHeld: false
    property real lastPress: 0
    property bool keyDown: false
    property bool releaseSeen: false     // the key's release reaches us (else holding is told by the repeat speed)
    signal pickerAdvance(real interval)
    function pickerPress() {
        const now = Date.now();
        const gap = now - lastPress;
        lastPress = now;
        if (!pickerOpen) {
            pickerHeld = false;
            keyDown = true;
            pickerOpen = true;
            return;
        }
        const repeat = releaseSeen ? keyDown : gap < 90;
        keyDown = true;
        holdT.restart();
        if (repeat) {
            pickerHeld = true;
            return;
        }
        pickerAdvance(gap);
    }
    function pickerTap() {          // from a click or IPC: open, or one step on
        const now = Date.now();
        const gap = now - lastPress;
        lastPress = now;
        if (!pickerOpen) {
            pickerHeld = false;
            pickerOpen = true;
        } else {
            pickerAdvance(gap);
        }
    }
    function pickerRelease() {
        releaseSeen = true;
        keyDown = false;
        pickerHeld = false;
    }
    Timer {
        id: holdT
        interval: 260         // no repeat for a while: the key is up even if its release never came
        onTriggered: {
            root.pickerHeld = false;
            if (!root.releaseSeen)
                root.keyDown = false;
        }
    }

    // runtime only: the notch island (expanded or not, which tab) and the side rail's open panel
    property bool islandOpen: false
    property string islandTab: "media"
    property var islandScreen: null
    function toggleIsland(tab, screen) {
        if (islandOpen && (tab === undefined || tab === islandTab) && (screen === undefined || screen === islandScreen)) {
            islandOpen = false;
            return;
        }
        if (tab !== undefined)
            islandTab = tab;
        if (screen !== undefined)
            islandScreen = screen;
        islandOpen = true;
    }
    // where the notch widget sits on each screen's bar ({x: centre, h: bar bottom}); the island lines up with it
    property var notchSlots: ({})
    function setNotchSlot(screenName, slot) {
        const o = Object.assign({}, notchSlots);
        if (slot)
            o[screenName] = slot;
        else
            delete o[screenName];
        notchSlots = o;
    }
    // the slide-out panel (apps / forecast / stats / today widgets): which, on which screen, and where it hangs from:
    // panelEdge = the edge of the bar the button is on (top / left / right), panelAt = the button's centre along
    // that edge, panelInset = how far the bar reaches into the screen
    property string railPanel: ""        // "" = closed, else apps / forecast / stats / today
    property var railScreen: null
    property string panelEdge: "left"
    property real panelAt: 0
    property real panelInset: 60
    function toggleRail(item, screen, edge, at, inset) {
        item = item === "weather" ? "forecast" : item === "system" ? "stats" : item;
        if (railPanel === item && (screen === undefined || screen === railScreen)) {
            railPanel = "";
            return;
        }
        if (screen !== undefined)
            railScreen = screen;
        if (edge !== undefined) {
            panelEdge = edge;
            panelAt = at || 0;
            panelInset = inset || 60;
        }
        railPanel = item;
    }
    property bool barReloading: false     // "Reload bar" in the bar's right-click menu drops the bar for a moment
    property bool barClosed: false        // "Close bar": gone until Settings brings it back or the shell restarts
    function reloadBar() {
        barReloading = true;
        file.reload();
        reloadT.restart();
    }
    Timer {
        id: reloadT
        interval: 250
        onTriggered: root.barReloading = false
    }

    // named desktops (Windows virtual desktops = workspaces) and a wallpaper per desktop
    // AetherWM numbers workspaces in a block of 10 per monitor (2nd monitor's first = 11): show the monitor's own number
    function deskNum(n) {
        return n > 0 ? (n - 1) % 10 + 1 : n;
    }
    function deskName(n) {
        const v = deskNames[n - 1];
        return v && v !== "" ? v : "Desktop " + deskNum(n);
    }
    function setDeskName(n, name) {
        const l = deskNames.slice();
        while (l.length < n)
            l.push("");
        l[n - 1] = String(name || "").trim();
        adapter.deskNames = l;
    }
    function deskWall(n) {
        return deskWalls[n - 1] || "";
    }
    function setDeskWall(n, path) {
        const l = deskWalls.slice();
        while (l.length < n)
            l.push("");
        l[n - 1] = String(path || "");
        adapter.deskWalls = l;
    }
    property alias baseWall: adapter.sharedWall  // the wallpaper of desktops that have none of their own (kept across restarts)
    // Aether: a wallpaper of its own for a surface, so the launcher or the lock screen can show something else
    // (rice: wall.launcher / wall.lock; "" = the desktop's own)
    property alias launcherWall: adapter.launcherWall
    property alias lockWall: adapter.lockWall
    function setAllWalls(path) {          // one wallpaper on every desktop of every monitor
        baseWall = String(path || "");
        adapter.deskWalls = [];
        adapter.monWalls = [];
    }
    // a wallpaper per monitor: under that monitor's desktops that have none of their own ("monitor name<TAB>path")
    function monWall(mon) {
        const k = String(mon || "") + "\t";
        for (let i = 0; i < monWalls.length; i++)
            if (monWalls[i].startsWith(k))
                return monWalls[i].slice(k.length);
        return "";
    }
    function setMonWall(mon, path) {
        const k = String(mon || "") + "\t";
        const l = monWalls.filter(e => !e.startsWith(k));
        if (String(path || "") !== "")
            l.push(k + String(path));
        adapter.monWalls = l;
    }
    // what one screen draws: its active desktop's wallpaper, else its monitor's, else the shared one ("" = the global)
    function screenWall(mon, ws) {
        return deskWall(ws) || monWall(mon) || baseWall;
    }
    readonly property bool perScreenWalls: deskWalls.length > 0 || monWalls.length > 0
    // forget the name / wallpaper of a removed desktop, the ones after it move down one
    function dropDesk(n) {
        const a = deskNames.slice();
        const b = deskWalls.slice();
        if (a.length >= n)
            a.splice(n - 1, 1);
        if (b.length >= n)
            b.splice(n - 1, 1);
        adapter.deskNames = a;
        adapter.deskWalls = b;
    }

    // ready-made looks; every piece stays separate, so a preset only flips options you can change one by one after
    // the notch and the side rail are parts of Aether's bar (2026-11-30): the notch is a widget ("notch") in any zone,
    // the side rail is a second Aether bar on the left / right edge with its own three zones and look
    function applyPreset(name) {
        if (name === "notch") {
            adapter.position = "top";
            adapter.style = "notch";
            adapter.barHeight = 34;
            adapter.gap = 6;
            adapter.start = ["desktops"];
            adapter.center = ["notch"];
            adapter.end = ["rings", "spacer", "tray", "volume", "notifs", "power"];
            adapter.notchBanner = true;
            adapter.deskToast = true;
            adapter.rail = false;
            adapter.dock = false;
        } else if (name === "rail") {
            adapter.position = "top";
            adapter.style = "minimal";
            adapter.barHeight = 30;
            adapter.gap = 4;
            adapter.start = [];
            adapter.center = ["datetime"];
            adapter.end = ["tray", "power"];
            adapter.rail = true;
            adapter.railStyle = "black";
            adapter.railStart = [];
            adapter.railItems = ["apps", "forecast", "stats", "today"];
            adapter.railEnd = [];
            adapter.barMenu = true;
            adapter.dock = false;
        } else {
            adapter.position = "top";
            adapter.style = "floating";
            adapter.barHeight = 38;
            adapter.gap = 8;
            adapter.rail = false;
            adapter.deskToast = false;
            adapter.dock = true;
            resetLayout();
        }
    }
    // config files from before 2026-11-30 had the notch and the rail as windows of their own
    function migrate() {
        if (adapter.inbar)
            return;
        if (adapter.notch && !has("notch")) {
            const c = center.slice();
            const clock = c.filter(i => i === "clock" || i === "datetime");
            adapter.center = ["notch"].concat(c.filter(i => i !== "clock" && i !== "datetime"));
            if (clock.length > 0)
                adapter.end = clock.concat(end);
        }
        adapter.notch = false;
        adapter.railItems = railItems.map(i => i === "weather" ? "forecast" : i === "system" ? "stats" : i);
        // the island dock hides on the left edge: with a rail there they fought over it
        if (adapter.rail && !adapter.railRight)
            adapter.dock = false;
        adapter.inbar = true;
    }

    // bar
    property alias style: adapter.style            // "floating" | "full" | "islands" (a pill per zone) | "notch" (black pills, the centre hangs from the edge) | "minimal" (no background)
    property alias barHeight: adapter.barHeight
    property alias gap: adapter.gap                // space around a floating bar
    property alias radius: adapter.radius
    property alias barOpacity: adapter.barOpacity
    property alias start: adapter.start
    property alias center: adapter.center
    property alias end: adapter.end
    property alias workspaces: adapter.workspaces  // how many workspace dots at least
    property alias wsNumbers: adapter.wsNumbers    // numbers instead of dots
    property alias clock24h: adapter.clock24h
    property alias clockDate: adapter.clockDate
    property alias reserve: adapter.reserve        // keep windows out from under the bar
    property alias position: adapter.position      // "top" | "left" | "right"
    readonly property bool vertical: position === "left" || position === "right"
    // dock
    property alias dock: adapter.dock
    property alias dockApps: adapter.dockApps
    property alias dockIcon: adapter.dockIcon
    property alias dockMagnify: adapter.dockMagnify
    property alias dockRunning: adapter.dockRunning
    property alias dockPos: adapter.dockPos        // "bottom" (a bar of apps along the bottom, like Ambxst's) | "left"
    property alias dockKeep: adapter.dockKeep      // pinned out: stays shown instead of hiding until the edge is touched
    // the bar and dock slide away while a fullscreen app has focus, and back when it leaves
    property alias fsHide: adapter.fsHide
    // each screen's dock shows only the apps open on that screen and its current workspace
    property alias dockHere: adapter.dockHere
    // dashboard
    property alias lyricsBubbles: adapter.lyricsBubbles
    property alias lyricsFx: adapter.lyricsFx
    // notch island: the "notch" widget on a top bar is a black island hanging from the top edge, in line with the bar
    readonly property bool notch: hasAny("notch")
    property alias notchAll: adapter.notchAll        // on every screen (else the main one)
    property alias notchTabs: adapter.notchTabs      // media / today / walls / weather, in this order
    property alias notchBanner: adapter.notchBanner  // new notifications drop out of the notch
    property alias notchColor: adapter.notchColor    // "black" (the rival island) | "bar" (matches the Aether bar) | "accent"
    property alias islandEach: adapter.islandEach    // Islands shape: every widget its own island (else one per group)
    property alias islandGap: adapter.islandGap      // space between the islands
    // side rail: a second Aether bar down the left (or right) edge; any widget fits in its zones
    property alias rail: adapter.rail
    property alias railStart: adapter.railStart      // top zone
    property alias railItems: adapter.railItems      // middle zone (apps / forecast / stats / today by default)
    property alias railEnd: adapter.railEnd          // bottom zone
    property alias railRight: adapter.railRight
    property alias railReserve: adapter.railReserve
    property alias railStyle: adapter.railStyle      // "black" (one solid pill, the rival look) or any bar style
    property alias railWidth: adapter.railWidth
    property alias railGap: adapter.railGap
    // the rail moves to the other side when the main bar already takes its edge
    readonly property string railEdge: {
        const e = railRight ? "right" : "left";
        return e !== position ? e : (railRight ? "left" : "right");
    }
    // desktops
    property alias deskNames: adapter.deskNames
    property alias deskWalls: adapter.deskWalls
    property alias monWalls: adapter.monWalls
    property alias deskToast: adapter.deskToast      // the desktop's name pops up at the bottom when you switch
    // bar behaviour
    property alias barMenu: adapter.barMenu          // right-click the bar: Task Manager, screenshot, auto-hide, reload, close
    property alias autoHide: adapter.autoHide
    // tray
    property alias trayHidden: adapter.trayHidden    // tray icons tucked into the overflow (right-click one to toggle)
    property alias trayCompact: adapter.trayCompact  // show only an arrow; the icons open in a small panel
    function isTrayHidden(id) {
        return trayHidden.indexOf(id) >= 0;
    }
    function toggleTrayHidden(id) {
        adapter.trayHidden = isTrayHidden(id) ? trayHidden.filter(a => a !== id) : trayHidden.concat([id]);
    }

    // zones: start / center / end (the main bar), railStart / railItems / railEnd (the side rail)
    function zone(name) {
        return name === "start" ? start : name === "center" ? center : name === "railStart" ? railStart
            : name === "railItems" ? railItems : name === "railEnd" ? railEnd : end;
    }
    function setZone(name, list) {
        if (name === "start")
            adapter.start = list;
        else if (name === "center")
            adapter.center = list;
        else if (name === "railStart")
            adapter.railStart = list;
        else if (name === "railItems")
            adapter.railItems = list;
        else if (name === "railEnd")
            adapter.railEnd = list;
        else
            adapter.end = list;
    }
    function has(id) {
        return start.indexOf(id) >= 0 || center.indexOf(id) >= 0 || end.indexOf(id) >= 0;
    }
    function railHas(id) {
        return rail && (railStart.indexOf(id) >= 0 || railItems.indexOf(id) >= 0 || railEnd.indexOf(id) >= 0);
    }
    function hasAny(id) {
        return has(id) || railHas(id);
    }
    function addWidget(id, zoneName) {
        if (zone(zoneName).indexOf(id) >= 0 && id !== "spacer")
            return;
        setZone(zoneName, zone(zoneName).concat([id]));
    }
    // take the notch off completely: the widget out of every part of the bar and rail, and the hanging "Notch" shape
    // back to plain pills (Islands), so nothing of it is left at the top
    function removeNotch() {
        for (const z of ["start", "center", "end", "railStart", "railItems", "railEnd"])
            if (zone(z).indexOf("notch") >= 0)
                setZone(z, zone(z).filter(w => w !== "notch"));
        if (adapter.style === "notch")
            adapter.style = "islands";
    }
    function removeAt(zoneName, index) {
        const l = zone(zoneName).slice();
        l.splice(index, 1);
        setZone(zoneName, l);
    }
    function moveAt(zoneName, index, step) {
        const l = zone(zoneName).slice();
        const j = index + step;
        if (j < 0 || j >= l.length)
            return;
        const t = l[index];
        l[index] = l[j];
        l[j] = t;
        setZone(zoneName, l);
    }
    // one key for a pinned app: case and the .desktop suffix do not matter (the dock passes entry.id, the lists in
    // Settings hold the raw string, so an exact match could add a duplicate instead of unpinning)
    function pinKey(id) {
        return String(id ?? "").toLowerCase().replace(/\.desktop$/, "");
    }
    function isPinned(id) {
        const k = pinKey(id);
        return k !== "" && dockApps.some(a => pinKey(a) === k);
    }
    function togglePin(id) {
        const k = pinKey(id);
        adapter.dockApps = isPinned(id) ? dockApps.filter(a => pinKey(a) !== k) : dockApps.concat([String(id)]);
    }
    function resetLayout() {
        adapter.start = ["logo", "workspaces", "window"];
        adapter.center = ["clock"];
        adapter.end = ["music", "sysmon", "tray", "volume", "network", "battery", "notifs", "power"];
    }

    FileView {
        id: file
        path: root.path
        watchChanges: true
        onFileChanged: reload()
        onLoaded: {
            root.migrate();
            root.loaded = true;
        }
        onLoadFailed: err => {
            if (err === FileViewError.FileNotFound) {
                adapter.inbar = true;
                writeAdapter();
            }
            root.loaded = true;
        }
        onAdapterUpdated: writeAdapter()

        JsonAdapter {
            id: adapter
            property string style: "floating"
            property int barHeight: 38
            property int gap: 8
            property int radius: 19
            property real barOpacity: 0.86
            property list<string> start: ["logo", "workspaces", "window"]
            property list<string> center: ["clock"]
            property list<string> end: ["music", "sysmon", "tray", "volume", "network", "battery", "notifs", "power"]
            property int workspaces: 5
            property bool wsNumbers: false
            property bool clock24h: true
            property bool clockDate: true
            property bool reserve: true
            property string position: "top"
            property bool dock: true
            property list<string> dockApps: []
            property int dockIcon: 44
            property bool dockMagnify: true
            property bool dockRunning: true
            property string dockPos: "bottom"
            property bool dockKeep: false
            property bool fsHide: true
            property bool dockHere: true
            property bool lyricsBubbles: true
            property bool lyricsFx: true
            property list<string> trayHidden: []
            property bool trayCompact: true
            property bool notch: false
            property bool notchAll: false
            property list<string> notchTabs: ["media", "today", "walls", "weather"]
            property bool notchBanner: true
            property string notchColor: "black"
            property bool islandEach: true
            property int islandGap: 6
            property bool rail: false
            property list<string> railStart: []
            property list<string> railItems: ["apps", "forecast", "stats", "today"]
            property list<string> railEnd: []
            property string railStyle: "black"
            property int railWidth: 52
            property int railGap: 8
            property bool inbar: false
            property bool railRight: false
            property bool railReserve: true
            property list<string> deskNames: []
            property list<string> deskWalls: []
            property list<string> monWalls: []
            property string sharedWall: ""
            property string launcherWall: ""
            property string lockWall: ""
            property bool deskToast: false
            property bool barMenu: true
            property bool autoHide: false
        }
    }
}
