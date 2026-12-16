pragma ComponentBehavior: Bound
// Rice: the whole look in one plain-text file (~/.config/caelestia/rice.conf) - but you never have to type.
// Every option is a control you can click: a picker for the ones with a fixed set of answers, a switch for on/off,
// a slider for numbers, swatches for colours, and the bar's widgets are chips you drag between three zones.
// The file stays the truth: every click writes its line, so the same rice can still be copied, shared and edited
// by hand. "Show the file" at the bottom is the raw text for people who want it.
import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Widgets
import qs.services as Cae
import qs.modules.aetherbar as AB
import qs.utils

Item {
    id: tab

    property var win: null                                   // the settings window (it owns the full-screen morph)
    readonly property bool studio: page.win ? page.win.studio === true : false
    // Which section the rail has picked: "" is the whole page, "preview" / "wall" / "bardock" / "lockpage" / "recipes" / "saves"
    // the one block about it, "all" the option wall, and a part id just that part.
    property string section: ""
    // the option wall opens showing everything: a page of closed headers told nobody what the shell can do. The
    // button folds it back down for anyone who wants the short list.
    property bool allOpen: true
    // open or fold every part at once. The parts own their own state, so one header can still be closed on its own
    // without taking the rest with it.
    function setAll(open: bool): void {
        tab.allOpen = open;
        for (const id in page.partMap) {
            const it = page.partMap[id];
            if (it)
                it.keyOpen = open;
        }
    }
    function shows(kind: string): bool {
        return tab.section === "" || tab.section === kind;
    }
    // how many live options a part has, for the numbers down the rail
    function liveCount(pid: string): int {
        let n = 0;
        for (const p of page.gallery) {
            if (p.id !== pid)
                continue;
            for (const k of p.keys)
                if (!page.blocked(k) && page.rice.value(k) !== undefined)
                    n++;
        }
        return n;
    }
    function goSection(k: string): void {
        tab.section = k;
        if (page.flick)
            page.flick.contentY = 0;
    }
    function railIcon(pid: string): string {
        const m = {
            bar: "toolbar", dock: "dock", launcher: "apps", lock: "lock", notifications: "notifications",
            wallpaper: "wallpaper", colours: "palette", fonts: "text_fields", windows: "window",
            osd: "picture_in_picture", settings: "settings"
        };
        return m[pid] || "tune";
    }

    // ── the rail: this tab's menu, the way the other shells' settings put their sections down one side. Every
    // part is named here with its number of options, so nothing is more than one click away. ──
    Rectangle {
        id: rail

        visible: tab.studio
        anchors.left: parent.left
        anchors.leftMargin: 12
        anchors.top: parent.top
        anchors.topMargin: 12
        anchors.bottom: parent.bottom
        anchors.bottomMargin: 12
        width: tab.studio ? 300 : 0
        // DarkShadowShell's panel: a 28 px card on the surface colour, one hairline, a soft shadow
        radius: 28
        color: M3.surface
        border.width: 1
        border.color: M3.alpha(M3.outline, 0.45)
        clip: true

        readonly property var entries: {
            const out = [
                { key: "", name: "Overview", icon: "dashboard" },
                { key: "preview", name: "How it looks", icon: "visibility" },
                { key: "wall", name: "Wallpaper", icon: "wallpaper" },
                { key: "bardock", name: "Bar and dock", icon: "toolbar" },
                { key: "dash", name: "Dashboard", icon: "space_dashboard" },
                { key: "lockpage", name: "Lock screen", icon: "lock" },
                { key: "keys", name: "Keyboard", icon: "keyboard" },
                { key: "saves", name: "Saved rices", icon: "bookmarks" },
                { key: "recipes", name: "Recipes", icon: "auto_awesome" }
            ];
            // Simple mode (Prefs.expert off, the default) stops here: the pages above cover what a new ricer
            // changes. Every option of every shell is one switch away, under the list.
            if (!Prefs.expert)
                return out;
            out.push({ sep: true, name: "PARTS" });
            out.push({ key: "all", name: "All options", icon: "list", count: page.tileCount });
            for (const p of page.gallery)
                out.push({ key: p.id, name: p.name, icon: page.partIcon(p.id), count: tab.liveCount(p.id) });
            return out;
        }

        // the panel's own header, the way DarkShadowShell opens its edit panel: a filled blob, a title, a line under it
        Item {
            id: railHead
            x: 14
            y: 14
            width: rail.width - 28
            height: 52
            Rectangle {
                width: 44
                height: 44
                anchors.verticalCenter: parent.verticalCenter
                radius: 22
                color: M3.primary
                Icon {
                    anchors.centerIn: parent
                    name: "palette"
                    glyph: "\u25d0"
                    size: 20
                    color: M3.inkPrimary
                }
            }
            Column {
                x: 56
                anchors.verticalCenter: parent.verticalCenter
                spacing: 1
                T {
                    text: "Rice studio"
                    font.pixelSize: 17
                    font.weight: Font.DemiBold
                }
                T {
                    text: "Customize your desktop"
                    font.pixelSize: 11
                    color: M3.inkDim
                }
            }
        }

        Flickable {
            anchors.fill: parent
            anchors.margins: 14
            anchors.topMargin: 78
            contentHeight: railCol.implicitHeight
            clip: true
            boundsBehavior: Flickable.StopAtBounds

            Column {
                id: railCol
                width: rail.width - 28
                spacing: 1

                Repeater {
                    model: rail.entries
                    Rectangle {
                        id: rr
                        required property var modelData
                        readonly property bool sep: modelData.sep === true
                        readonly property bool on: !rr.sep && tab.section === rr.modelData.key
                        width: railCol.width
                        height: rr.sep ? 30 : 46
                        radius: rr.sep ? 0 : 22
                        // DarkShadowShell's section row: a 22 px card, filled when it is the one you are on
                        color: rr.sep ? "transparent" : (rr.on ? M3.surfaceC : (rrHover.hovered ? M3.alpha(M3.ink, 0.05) : "transparent"))
                        Behavior on color { ColorAnimation { duration: 110 } }

                        T {
                            visible: rr.sep
                            anchors.left: parent.left
                            anchors.leftMargin: 12
                            anchors.bottom: parent.bottom
                            anchors.bottomMargin: 5
                            text: rr.sep ? rr.modelData.name : ""
                            font.pixelSize: 9
                            font.letterSpacing: 0.8
                            font.weight: Font.DemiBold
                            color: M3.inkDim
                        }
                        Row {
                            visible: !rr.sep
                            anchors.fill: parent
                            anchors.leftMargin: 8
                            anchors.rightMargin: 10
                            spacing: 10
                            Rectangle {   // the accent is the pointer of this menu: only the row you are on carries it
                                anchors.verticalCenter: parent.verticalCenter
                                width: 32
                                height: 32
                                radius: 16
                                color: rr.on ? M3.primary : "transparent"
                                Behavior on color { ColorAnimation { duration: 180 } }
                                Icon {
                                    anchors.centerIn: parent
                                    name: rr.modelData.icon || "tune"
                                    size: 17
                                    color: rr.on ? M3.inkPrimary : M3.inkDim
                                }
                            }
                            // one line per row, the count on the right: a two-line row under every name made a
                            // long list read as a wall of text instead of a menu
                            T {
                                anchors.verticalCenter: parent.verticalCenter
                                width: parent.width - 80
                                text: rr.modelData.name
                                elide: Text.ElideRight
                                font.pixelSize: 13
                                font.weight: rr.on ? Font.DemiBold : Font.Medium
                                color: M3.ink
                            }
                            T {
                                anchors.verticalCenter: parent.verticalCenter
                                text: rr.modelData.count !== undefined ? rr.modelData.count : ""
                                font.pixelSize: 11
                                color: M3.inkDim
                            }
                        }
                        HoverHandler { id: rrHover }
                        MouseArea {
                            anchors.fill: parent
                            enabled: !rr.sep
                            cursorShape: Qt.PointingHandCursor
                            onClicked: tab.goSection(rr.modelData.key)
                        }
                    }
                }
                Item { width: 1; height: 8 }

                // the one switch between Simple and every option; the same Prefs.expert the other pages use
                Rectangle {
                    width: railCol.width
                    height: 62
                    radius: 22
                    color: M3.alpha(M3.ink, 0.04)
                    Column {
                        anchors.left: parent.left
                        anchors.leftMargin: 14
                        anchors.right: expertTog.left
                        anchors.rightMargin: 10
                        anchors.verticalCenter: parent.verticalCenter
                        spacing: 2
                        T {
                            text: "Every option"
                            font.pixelSize: 13
                            font.weight: Font.Medium
                        }
                        T {
                            width: parent.width
                            text: Prefs.expert ? page.tileCount + " options in " + page.gallery.length + " parts" : "Off: only the pages above"
                            font.pixelSize: 11
                            color: M3.inkDim
                            elide: Text.ElideRight
                        }
                    }
                    Tog {
                        id: expertTog
                        anchors.right: parent.right
                        anchors.rightMargin: 12
                        anchors.verticalCenter: parent.verticalCenter
                        checked: Prefs.expert
                        onToggled: v => Prefs.setExpert(v)
                    }
                }
                Item { width: 1; height: 8 }
            }
        }
    }

    PageScroll {
        id: page

        anchors.fill: parent
        anchors.leftMargin: tab.studio ? 324 : 0
        maxContentWidth: 1260

        property var win: tab.win
        readonly property bool studio: tab.studio
        readonly property var rice: Cae.RiceFile
    // one search box, in the page header, on every page
    property string search: ""
    readonly property string query: String(page.search).trim().toLowerCase()

    // ── the gallery: every option, one tile each, laid out in grids ──
    // Built from services/riceAll.js (tools/gen-rice-all.ps1 reads the config files and writes it), plus the two
    // colour keys, which live in Caelestia's palette as a pair rather than in a config file.
    readonly property var gallery: {
        const out = [];
        for (const p of page.rice.parts())
            out.push(p);
        out.push({
            id: "colours",
            name: "Colour scheme",
            sub: "colours.scheme, colours.flavour - the palette every window is drawn from",
            keys: ["colours.scheme", "colours.flavour"]
        });
        return out;
    }
    property int tileCount: 0
    // the page header: the name of the page you are on and one line under it. The rail owns "Rice studio";
    // this says where you are, the way every settings application does.
    readonly property string headTitle: {
        const map = { "": "Overview", all: "All options", preview: "How it looks", wall: "Wallpaper",
                      bardock: "Bar and dock", dash: "Dashboard", lockpage: "Lock screen", keys: "Keyboard",
                      recipes: "Recipes", saves: "Saved rices" };
        if (map[tab.section] !== undefined)
            return map[tab.section];
        for (const p of page.gallery)
            if (p.id === tab.section)
                return p.name;
        return "Overview";
    }
    readonly property string headSub: {
        const total = page.tileCount + " options in " + page.gallery.length + " parts";
        switch (tab.section) {
        case "": return Prefs.expert ? total + ". Everything here is live." : "Pick a picture, colours and a bar. Every change is live.";
        case "all": return total + ", grouped by the part that owns them.";
        case "preview": return "Drawn by the same components your shell draws, over your wallpaper.";
        case "wall": return "One picture for the desktop; the launcher and the lock can have their own.";
        case "bardock": return "Every control says what it does, and the chips under them arrange what it holds.";
        case "dash": return "What the dashboard shows, and tabs of your own - a terminal, fastfetch, a picture.";
        case "lockpage": return "Which design draws the lock screen, what it shows, and its picture.";
        case "keys": return "Your own keyboard shortcuts: press the keys, pick what they open.";
        case "recipes": return "Whole looks in one click - each one writes the lines it needs.";
        case "saves": return "Keep this look under a name, and put it back whenever you want.";
        }
        for (const p of page.gallery)
            if (p.id === tab.section)
                return String(p.sub || "Every option in this part.");
        return "Every option in this part.";
    }
    // the option wall is a page of its own: the overview shows the preview and the parts, not 365 rows
    readonly property bool wallShown: page.query !== "" || tab.section === "all"
        || (tab.section !== "" && tab.section !== "preview" && tab.section !== "wall"
            && tab.section !== "bardock" && tab.section !== "dash" && tab.section !== "lockpage"
            && tab.section !== "keys" && tab.section !== "recipes" && tab.section !== "saves")
    property var partMap: ({})        // part id -> its block, so a jump chip can scroll to it
    function regPart(id: string, it: var): void {
        if (!page.partMap[id])
            page.partMap[id] = it;
    }
    function jumpTo(pid: string): void {
        const it = page.partMap[pid];
        if (it)
            page.reveal(it);
    }
    // counted once, not on every store change: 500 lookups per keystroke is not worth a live number
    function recount(): void {
        let n = 0;
        for (const p of page.gallery) {
            for (const k of p.keys) {
                if (!page.blocked(k) && page.rice.value(k) !== undefined)
                    n++;
            }
        }
        page.tileCount = n;
    }
    // keys the bar editor owns: they are chips you drag, not values you slide
    function blocked(k: string): bool {
        return k === "bar.start" || k === "bar.center" || k === "bar.end";
    }
    // the last thing in a key, in words: caelestia.appearance.font.body.large.size -> "Size". A leaf that is
    // vague on its own (size, weight, family) keeps its parent too, so a grid of tiles can be read without
    // following every key: large.size -> "Large size", body.family -> "Body family".
    function labelOf(k: string): string {
        const parts = String(k).split(".");
        const leaf = parts[parts.length - 1];
        const parent = parts.length > 1 ? parts[parts.length - 2] : "";
        const vague = ["size", "weight", "family", "italic", "colour", "Color", "enabled"];
        let word = leaf;
        if (vague.indexOf(leaf) >= 0 && parent !== "")
            word = parent + " " + leaf;
        const words = word.replace(/([a-z0-9])([A-Z])/g, "$1 $2").replace(/_/g, " ").trim();
        return words.charAt(0).toUpperCase() + words.slice(1);
    }
    // the key without the part's own name, which the banner above it already says
    function pathOf(k: string): string {
        const s = String(k);
        return s.startsWith("caelestia.") ? s.slice(s.indexOf(".", 10) + 1) : s;
    }
    function partIcon(id: string): string {
        switch (id) {
        case "aetherbar": return "toolbar";
        case "windows": return "window";
        case "dss": return "splitscreen";
        case "appearance": return "palette";
        case "background": return "wallpaper";
        case "bar": return "dock";
        case "border": return "crop_square";
        case "dashboard": return "dashboard";
        case "general": return "settings";
        case "launcher": return "apps";
        case "lock": return "lock";
        case "nexus": return "grid_view";
        case "notifs": return "notifications";
        case "osd": return "volume_up";
        case "paths": return "folder";
        case "radial": return "donut_large";
        case "services": return "cloud";
        case "session": return "power_settings_new";
        case "sidebar": return "view_sidebar";
        case "taskbar": return "view_agenda";
        case "titlebar": return "title";
        case "utilities": return "widgets";
        case "colours": return "format_paint";
        }
        return "tune";
    }

    // ── sections inside a part ──
    // A part with ten options is one list; a part with fifty is a wall. The long ones are split into named
    // sections, the way serpantinum's guide splits its page: the first rule that matches a key wins, the last
    // rule of a list is the catch-all (match: null), and every rule is a plain pattern on the key.
    function sectionRules(id: string): var {
        switch (id) {
        case "aetherbar":
            return [
                { name: "The bar", match: /^bar\.(?!rail|notch|island|clock|workspaces|ws|desk|tray|lyrics|launcherWall|lockWall|monWalls|sharedWall)/ },
                { name: "Rail", match: /^bar\.rail/ },
                { name: "Notch", match: /^bar\.notch/ },
                { name: "Island", match: /^bar\.island/ },
                { name: "Clock", match: /^bar\.clock/ },
                { name: "Workspaces and desks", match: /^bar\.(workspaces|ws|desk)/ },
                { name: "Tray and lyrics", match: /^bar\.(tray|lyrics)/ },
                { name: "Wallpapers", match: /^bar\.(launcherWall|lockWall|monWalls|sharedWall)/ },
                { name: "Dock", match: /^dock\./ },
                { name: "", match: null }
            ];
        case "windows":
            return [
                { name: "Which shell draws what", match: /^windows\.mix/ },
                { name: "Game mode", match: /^windows\.(gm|autoGameMode)/ },
                { name: "Lock screen", match: /^windows\.lock/ },
                { name: "Launcher and pickers", match: /^windows\.picker/ },
                { name: "Radial menu", match: /^windows\.radial/ },
                { name: "Control centre", match: /^windows\.nexus/ },
                { name: "Splash", match: /^windows\.splash/ },
                { name: "Title bars", match: /^windows\.(titleBar|titlebar)/ },
                { name: "Distro mode", match: /^windows\.distro/ },
                { name: "Window managers", match: /^windows\.(hyprland|komorebi|waybar|whkd|hideTaskbar|taskbarPeek)/ },
                { name: "Wallpaper and glass", match: /^windows\.(wallpaper|rice|glass)/ },
                { name: "The shell", match: null }
            ];
        case "dss":
            return [
                { name: "The bar", match: /^dss\.(?!island_|layout\.|logo)/ },
                { name: "Island", match: /^dss\.island_/ },
                { name: "Layout", match: /^dss\.layout\./ },
                { name: "Logo", match: /^dss\.logo/ },
                { name: "", match: null }
            ];
        case "appearance":
            return [
                { name: "Fonts", match: /\.font\./ },
                { name: "Animation", match: /\.anim\./ },
                { name: "Rounding and spacing", match: /\.(rounding|spacing|padding)\./ },
                { name: "Transparency", match: /\.transparency\./ },
                { name: "Scale", match: null }
            ];
        case "background":
            return [
                { name: "Wallpaper", match: /wallpaper/ },
                { name: "Desktop clock", match: /desktopClock\./ },
                { name: "Visualiser", match: /visualiser\./ },
                { name: "The desktop", match: null }
            ];
        case "bar":
            return [
                { name: "The bar", match: /^caelestia\.bar\.(?!workspaces|tray|clock|activeWindow|scrollActions|popouts)/ },
                { name: "Workspaces", match: /\.workspaces\./ },
                { name: "Tray", match: /\.tray\./ },
                { name: "Clock", match: /\.clock\./ },
                { name: "Active window", match: /\.activeWindow\./ },
                { name: "Scroll actions", match: /\.scrollActions\./ },
                { name: "Popouts", match: /\.popouts\./ },
                { name: "", match: null }
            ];
        case "dashboard":
            return [
                { name: "What it shows", match: /^caelestia\.dashboard\.(show|performance)/ },
                { name: "Live data", match: /UpdateInterval/ },
                { name: "", match: null }
            ];
        case "general":
            return [
                { name: "Apps", match: /\.apps\./ },
                { name: "Idle and battery", match: /\.(idle|battery)\./ },
                { name: "", match: null }
            ];
        case "launcher":
            return [
                { name: "Prefixes", match: /Prefix/ },
                { name: "Apps and results", match: /(favouriteApps|hiddenApps|maxShown|maxWallpapers|useFuzzy)/ },
                { name: "", match: null }
            ];
        case "services":
            return [
                { name: "Weather", match: /weather/ },
                { name: "Sound and light", match: /(audio|Volume|brightness|visualiser)/ },
                { name: "Clock and units", match: /(clockFormat|dataUnits|sensorUnits)/ },
                { name: "", match: null }
            ];
        case "taskbar":
            return [
                { name: "Badges", match: /badge/ },
                { name: "Clicking", match: /(click|scroll|tooltip|sort|group)/ },
                { name: "Look", match: /(background|indicator|highlightFocused|minimisedOpacity|iconScale|spacing)/ },
                { name: "Apps", match: null }
            ];
        case "utilities":
            return [
                { name: "Cards", match: /\.cards\./ },
                { name: "Game mode", match: /gameMode/ },
                { name: "Toasts", match: /toasts/ },
                { name: "VPN", match: /\.vpn\./ },
                { name: "", match: null }
            ];
        }
        return [];
    }
    // a shell id in words: "dss" on a card means nothing to anyone
    function shellOf(id: var): string {
        const s = String(id === undefined || id === null ? "" : id);
        if (s === "" || s === "off")
            return "";
        if (s.indexOf("user:") === 0)
            return s.slice(5) + " (yours)";
        switch (s) {
        case "aether": return "Aether";
        case "caelestia": return "Caelestia";
        case "dss": return "DarkShadowShell";
        case "ryoku": return "Ryoku";
        case "wing": return "Wing";
        case "noctalia": return "Noctalia";
        case "dms": return "DankMaterialShell";
        case "zenith": return "Zenith";
        case "end4": return "end-4";
        case "serp": return "Serpantinum";
        }
        return s;
    }
    // any list in the store as an array of strings: a real list, a comma string, or nothing
    function listOf(k: string): var {
        const v = page.rice.value(k);
        const out = [];
        if (v === undefined || v === null)
            return out;
        if (typeof v === "string")
            return v.split(",").map(s => s.trim()).filter(s => s.length > 0);
        for (let i = 0; i < v.length; i++)
            out.push(String(v[i]));
        return out;
    }

    // ── which dock is actually on ──
    // The dock is not one switch. windows.mixDock names the shell that draws it, and Aether's own dock has a
    // second switch (dock.dock). Reading only the second one told people with a working dock that they had none,
    // so both are read here and the card says which one is doing the work.
    readonly property string dockMix: String(page.rice.value("windows.mixDock") || "off")
    readonly property bool aetherDockOn: page.rice.value("dock.dock") === true
    // true when Aether's own dock is the one we may change (it is drawn, or nothing else is)
    readonly property bool aetherDockWanted: page.dockMix === "aether" || page.dockMix === "" || page.dockMix === "off"
    // who draws it, in words; "" when nothing does
    readonly property string dockWho: {
        if (page.dockMix === "aether")
            return page.aetherDockOn ? "Aether" : "";
        if (page.dockMix === "" || page.dockMix === "off")
            return "";
        return page.shellOf(page.dockMix);
    }
    readonly property bool dockOn: page.dockWho !== ""
    readonly property string dockWhy: {
        if (page.dockMix === "aether")
            return "Aether's dock is switched off.";
        if (page.dockMix === "" || page.dockMix === "off")
            return "No dock is switched on.";
        return page.dockWho + " is set to draw your dock, but it has none on.";
    }
    // the apps pinned in the dock that is on: Aether's own list, DarkShadowShell's, or - for a shell whose list
    // we cannot read - the launcher's favourites, which is what those shells pin anyway
    readonly property var dockApps: {
        if (page.dockMix === "aether")
            return page.listOf("dock.dockApps");
        // another shell's list: only the entries this machine actually has, or the card would show six Linux
        // app names packed into grey squares on a Windows desktop
        const own = page.dockMix === "dss" ? page.listOf("dss.dock.apps") : [];
        const keep = [];
        for (const a of own)
            if (DesktopEntries.heuristicLookup(String(a)))
                keep.push(a);
        if (keep.length >= 2)
            return keep;
        const favs = [];
        for (const f of page.listOf("caelestia.launcher.favouriteApps"))
            if (DesktopEntries.heuristicLookup(String(f)))
                favs.push(f);
        if (favs.length > 0)
            return favs;
        return page.appList(6).map(a => a.id);
    }
    readonly property string wallBehind: String(page.rice.value("wall.desktop") || "")

    // ── apps ──
    // one list, built once: a fresh array per evaluation would rebuild every chip on every change
    property var appCache: []
    function loadApps(): void {
        const all = DesktopEntries.applications ? DesktopEntries.applications.values : [];
        const out = [];
        for (let i = 0; i < all.length; i++) {
            const e = all[i];
            if (!e || !e.name || e.noDisplay === true)
                continue;
            out.push({ id: String(e.id), name: String(e.name), icon: String(e.icon || "") });
        }
        out.sort((a, b) => a.name.localeCompare(b.name));
        page.appCache = out;
    }
    function appList(limit: int): var {
        return page.appCache.slice(0, limit > 0 ? limit : page.appCache.length);
    }
    // a chip's words: a widget's name, or the app's own name for an "app:<id>" entry
    function chipName(wid: string): string {
        if (String(wid).indexOf("app:") === 0) {
            const e = DesktopEntries.heuristicLookup(String(wid).slice(4));
            return e && e.name ? String(e.name) : String(wid).slice(4);
        }
        return page.rice.widgetName(wid);
    }
    function appIconPath(wid: string): string {
        const id = String(wid).slice(4);
        const e = DesktopEntries.heuristicLookup(id);
        return Quickshell.iconPath(e && e.icon ? String(e.icon) : id, "image-missing");
    }
    // is this app already on the bar or in the dock? (palette chips are the ones that are not)
    function usedApp(id: string): bool {
        return page.inBar("app:" + id) || page.listFor("dock").indexOf(id) >= 0;
    }

    // ── revealing an option the search sent us to ──
    property string flashKey: ""        // the row to light up for a moment
    property var rowMap: ({})           // key -> its row, so the page can scroll to one
    function regRow(k: string, it: var): void {
        if (!page.rowMap[k])
            page.rowMap[k] = it;
    }
    function revealKey(k: string): void {
        if (!k || k === "")
            return;
        page.flashKey = k;
        revealTimer.restart();
    }
    Timer {
        id: revealTimer
        interval: 140
        repeat: true
        property int tries: 0
        onTriggered: {
            const it = page.rowMap[page.flashKey];
            if (it) {
                page.reveal(it);
                it.hi = true;
                hiTimer.restart();
                revealTimer.stop();
                revealTimer.tries = 0;
                return;
            }
            if (++revealTimer.tries > 14) {     // it never appeared: stop looking
                revealTimer.stop();
                revealTimer.tries = 0;
            }
        }
    }
    Timer {
        id: hiTimer
        interval: 1400
        onTriggered: {
            const it = page.rowMap[page.flashKey];
            if (it)
                it.hi = false;
        }
    }
    Connections {
        target: page.win
        function onRiceKeyChanged(): void { page.revealKey(page.win.riceKey); }
        function onStudioChanged(): void {
            page.flashKey = "";
            page.recount();
            if (page.win.studio)
                page.flick.contentY = 0;      // the studio always opens at the top
        }
    }

    property string tplWanted: ""      // the recipe waiting for "Sure?"
    property bool showText: false      // the raw file, for people who want to type
    property string picked: ""         // the wallpaper the surface buttons use

    // drag and drop: the widget being dragged, where it came from, and where the pointer is (in the flick's space)
    property string dragId: ""
    property string dragFrom: ""
    property real dragX: 0
    property real dragY: 0
    property string hoverZone: ""
    property bool didDrag: false       // so the click that ends a drag does not also add or remove the chip
    readonly property bool dragging: dragId !== ""
    property string dragNotice: ""    // one line, when a drop was refused and why
    property var dockCard: null       // the dock card, so it can be a drop target like the three zones

    // ── wallpaper ──
    readonly property var walls: Cae.Wallpapers.list.slice(0, 60)
    readonly property int wallCount: Cae.Wallpapers.list.length
    function isVideo(p: string): bool {
        return /\.(mp4|webm|mkv|mov|avi|m4v|wmv|flv)$/i.test(String(p));
    }
    function fileName(p: string): string {
        const s = String(p).split("\\").join("/");
        return s.slice(s.lastIndexOf("/") + 1);
    }
    function setWall(key: string, path: string): void {
        page.rice.setNow(key, path);
        Sfx.play("done");
    }
    function setFolder(p: string): void {
        page.rice.setNow("wall.folder", p);
        Sfx.play("done");
    }

    // ── the bar's zones ──
    function zoneList(z: string): var {
        return page.listOf("bar." + z);
    }
    // a drop target as a list: the three bar zones, and the dock - so an app can be dragged from one to the other
    function listFor(z: string): var {
        return z === "dock" ? page.listOf("dock.dockApps") : page.zoneList(z);
    }
    function writeList(z: string, a: var): void {
        page.rice.setNow(z === "dock" ? "dock.dockApps" : "bar." + z, a);
    }
    function inBar(id: string): bool {
        return page.listFor("start").indexOf(id) >= 0 || page.listFor("center").indexOf(id) >= 0
            || page.listFor("end").indexOf(id) >= 0 || page.listFor("dock").indexOf(id) >= 0;
    }
    function zoneItem(name: string): var {
        if (name === "start")
            return zoneStart;
        if (name === "center")
            return zoneCenter;
        if (name === "end")
            return zoneEnd;
        if (name === "dock")
            return page.dockCard;
        if (name === "palette")
            return palette;
        return null;
    }
    function zoneAt(x: real, y: real): string {
        for (const name of ["start", "center", "end", "dock", "palette"]) {
            const it = page.zoneItem(name);
            if (!it)
                continue;
            const p = it.mapFromItem(page.flick, x, y);
            if (p.x >= 0 && p.y >= 0 && p.x <= it.width && p.y <= it.height)
                return name;
        }
        return "";
    }
    function indexAt(zone: string, x: real, y: real): int {
        const it = page.zoneItem(zone);
        if (!it || !it.flow)
            return 999;
        const p = it.mapFromItem(page.flick, x, y);
        let n = 0;
        for (const c of it.flow.children) {
            if (c.wid === undefined || !c.visible)
                continue;
            if (c.x + c.width / 2 < p.x)
                n++;
        }
        return n;
    }
    // a bar zone holds widgets and apps ("app:<id>"); the dock holds plain app ids. Moving between them converts,
    // so an app dragged off the bar lands in the dock, and one dragged out of the dock lands on the bar.
    function moveWidget(wid: string, from: string, to: string, at: int): void {
        if (from === "" || to === "")
            return;
        const isApp = String(wid).indexOf("app:") === 0 || from === "dock";
        if (to === "dock" || from === "dock") {
            if (!isApp) {
                page.dragNotice = "Only apps go in the dock - that is a widget.";
                return;
            }
            if (!page.aetherDockWanted) {
                page.dragNotice = page.dockWho + " draws your dock, so Aether's list is not the one on screen. Turn Aether's dock on above to change it.";
                return;
            }
        }
        if (to === "palette") {          // dragged out: gone from the bar / unpinned from the dock
            const a = page.listFor(from);
            const i = a.indexOf(wid);
            if (i < 0)
                return;
            a.splice(i, 1);
            page.writeList(from, a);
            page.dragNotice = "";
            Sfx.play("switch-off");
            return;
        }
        let id = wid;
        if (to === "dock")
            id = String(wid).replace(/^app:/, "");
        else if (from === "dock")
            id = "app:" + String(wid).replace(/^app:/, "");
        // a chip from the palette is in no list yet: a drop puts it in the zone
        if (from === "palette") {
            const into = page.listFor(to);
            if (into.indexOf(id) >= 0)
                return;
            into.splice(Math.max(0, Math.min(at, into.length)), 0, id);
            page.writeList(to, into);
            page.dragNotice = "";
            Sfx.play("select");
            return;
        }
        const src = page.listFor(from);
        const i = src.indexOf(wid);
        if (i < 0)
            return;
        src.splice(i, 1);
        const dst = from === to ? src : page.listFor(to);
        if (dst.indexOf(id) >= 0) {      // already there: put the source back, nothing to do
            src.splice(i, 0, wid);
            return;
        }
        dst.splice(Math.max(0, Math.min(at, dst.length)), 0, id);
        page.writeList(from, src);
        if (from !== to)
            page.writeList(to, dst);
        page.dragNotice = "";
        Sfx.play("select");
    }
    // a click is the same thing without the dragging: a palette chip joins the end of the bar, a bar chip leaves it
    function addWidget(wid: string): void {
        const a = page.listFor("end");
        if (a.indexOf(wid) >= 0)
            return;
        a.push(wid);
        page.writeList("end", a);
        page.dragNotice = "";
        Sfx.play("select");
    }
    function removeWidget(wid: string, zone: string): void {
        const a = page.listFor(zone);
        const i = a.indexOf(wid);
        if (i < 0)
            return;
        a.splice(i, 1);
        page.writeList(zone, a);
        Sfx.play("switch-off");
    }
    // the three cards at the top: where each one sends you
    // the pointer's scene position, in the flick's own coordinates (so it does not matter where the page is scrolled)
    function trackDrag(sp: var): void {
        const p = page.flick.mapFromItem(null, sp.x, sp.y);
        page.dragX = p.x;
        page.dragY = p.y;
        page.hoverZone = page.zoneAt(p.x, p.y);
    }
    function drop(): void {
        const z = page.hoverZone;
        if (z !== "")
            page.moveWidget(page.dragId, page.dragFrom, z, page.indexAt(z, page.dragX, page.dragY));
        page.cancelDrag();
    }
    function cancelDrag(): void {
        page.dragId = "";
        page.dragFrom = "";
        page.hoverZone = "";
        page.didDrag = false;      // a drag cancels its tap, so the next click on a chip must not be swallowed
    }

    // ── the file ──
    function refreshEditor(): void {
        editor.text = page.rice.lastText;
    }
    function save(): void {
        page.rice.write(editor.text);
        Sfx.play("done");
    }
    function useTemplate(t: var): void {
        if (page.tplWanted !== t.id) {
            page.tplWanted = t.id;
            return;
        }
        page.tplWanted = "";
        page.rice.useTemplate(t.id);
        page.refreshEditor();
        Sfx.play("done");
    }
    function copyRice(): void {
        Quickshell.clipboardText = editor.text;
        Sfx.play("done");
    }

    Connections {
        target: page.rice
        function onLastTextChanged(): void {
            if (!editor.activeFocus)
                page.refreshEditor();
        }
    }

    // a folder picker: Windows' own dialog, so nobody has to type a path
    Process {
        id: folderPick
        command: ["powershell", "-NoProfile", "-STA", "-Command",
            "Add-Type -AssemblyName System.Windows.Forms; $d = New-Object System.Windows.Forms.FolderBrowserDialog; " +
            "$d.Description = 'Pick the folder your wallpapers are in'; $d.ShowNewFolderButton = $true; " +
            "if ($d.ShowDialog() -eq 'OK') { Write-Output $d.SelectedPath }"]
        stdout: StdioCollector {
            onStreamFinished: {
                const p = text.trim();
                if (p.length > 0)
                    page.setFolder(p);
            }
        }
    }

    // room for the bar: the studio is full screen, so the bar floats over its top edge
    Item {
        visible: page.studio
        width: 1
        height: 44
    }

    // ═══════════════════════════════════════════════════════════ the page header
    // A settings page says which page it is: one title, one line under it, the search on the right. Nothing else -
    // no second "Rice studio", no counters, no paragraph explaining what a settings page is.
    Item {
        visible: page.studio
        width: parent.width
        height: visible ? 56 : 0

        Field {
            id: headField
            anchors.right: parent.right
            anchors.verticalCenter: parent.verticalCenter
            width: 300
            placeholder: "Search options"
            onTextChanged: page.search = text
        }
        Column {
            anchors.left: parent.left
            anchors.right: headField.left
            anchors.rightMargin: 20
            anchors.verticalCenter: parent.verticalCenter
            spacing: 1

            T {
                text: page.headTitle
                font.pixelSize: 21
                font.weight: Font.DemiBold
                color: M3.ink
            }
            T {
                width: parent.width
                text: page.headSub
                font.pixelSize: 12
                color: M3.inkDim
                elide: Text.ElideRight
            }
        }
    }

    // ═══════════════════════════════════════════════════════════ overview
    // The desktop first, because that is what someone came to look at. Then three rows for the three choices that
    // make it, then the parts. No option rows here: those have their own page, and 365 of them on the way in was
    // the reason this tab read as a wall.
    DesktopStage {
        visible: tab.section === ""
        width: parent.width
        height: visible ? implicitHeight : 0
    }

    SectionTitle {
        visible: tab.section === ""
        text: "Three choices"
        sub: "The colours, the picture, the bars. Everything else is detail."
    }

    Rectangle {
        visible: tab.section === ""
        width: parent.width
        height: visible ? startCol.implicitHeight : 0
        radius: 16
        color: M3.surfaceLow
        border.width: 1
        border.color: M3.alpha(M3.ink, 0.10)
        clip: true

        Column {
            id: startCol
            width: parent.width

            Repeater {
                model: [
                    { t: "Colours", now: String(page.rice.value("colours.scheme") || "the scheme's own"), go: "colours", b: "Change" },
                    { t: "Wallpaper", now: page.fileName(String(page.rice.value("wall.desktop") || "")), go: "wall", b: "Choose" },
                    { t: "Bar and dock", now: page.dockOn ? "Aether's bar, " + page.dockWho + "'s dock" : "Aether's bar, no dock on", go: "bardock", b: "Arrange" }
                ]
                Item {
                    id: startRow
                    required property var modelData
                    required property int index
                    width: startCol.width
                    height: 50

                    Rectangle {
                        visible: startRow.index > 0
                        anchors.top: parent.top
                        anchors.left: parent.left
                        anchors.right: parent.right
                        anchors.leftMargin: 16
                        anchors.rightMargin: 16
                        height: 1
                        color: M3.alpha(M3.ink, 0.07)
                    }
                    T {
                        anchors.left: parent.left
                        anchors.leftMargin: 16
                        anchors.verticalCenter: parent.verticalCenter
                        width: 130
                        text: startRow.modelData.t
                        font.pixelSize: 13
                        font.weight: Font.Medium
                        color: M3.ink
                    }
                    T {
                        anchors.left: parent.left
                        anchors.leftMargin: 146
                        anchors.right: startBtn.left
                        anchors.rightMargin: 12
                        anchors.verticalCenter: parent.verticalCenter
                        text: startRow.modelData.now
                        font.pixelSize: 12
                        color: M3.inkDim
                        elide: Text.ElideRight
                    }
                    Btn {
                        id: startBtn
                        anchors.right: parent.right
                        anchors.rightMargin: 8
                        anchors.verticalCenter: parent.verticalCenter
                        variant: "text"
                        text: startRow.modelData.b
                        onClicked: page.goSection(startRow.modelData.go)
                    }
                    MouseArea {
                        anchors.fill: parent
                        anchors.rightMargin: startBtn.width + 12
                        cursorShape: Qt.PointingHandCursor
                        onClicked: page.goSection(startRow.modelData.go)
                    }
                }
            }
        }
    }

    SectionTitle {
        visible: tab.section === ""
        text: Prefs.expert ? "Every part" : "Want more?"
        sub: Prefs.expert ? "One page each, everything the shell can do is in one of them."
            : "The pages on the left are what most rices change. Every option of every shell (" + page.tileCount
              + " of them) is behind one switch."
    }

    Btn {
        visible: tab.section === "" && !Prefs.expert
        text: "Show every option"
        onClicked: Prefs.setExpert(true)
    }

    Rectangle {
        visible: tab.section === "" && Prefs.expert
        width: parent.width
        height: visible ? partRows.implicitHeight : 0
        radius: 16
        color: M3.surfaceLow
        border.width: 1
        border.color: M3.alpha(M3.ink, 0.10)
        clip: true

        Grid {
            id: partRows
            width: parent.width
            columns: 2
            rowSpacing: 0
            columnSpacing: 0

            Repeater {
                model: page.gallery.concat([{ id: "all", name: "All options", keys: [] }])
                Item {
                    id: partRow
                    required property var modelData
                    width: partRows.width / 2
                    height: 40

                    readonly property bool last: partRow.modelData.id === "all"
                    Rectangle {
                        anchors.fill: parent
                        color: partHover.hovered ? M3.alpha(M3.ink, 0.05) : "transparent"
                        Behavior on color { ColorAnimation { duration: 110 } }
                    }
                    Rectangle {
                        anchors.left: parent.left
                        anchors.right: parent.right
                        anchors.bottom: parent.bottom
                        height: 1
                        color: M3.alpha(M3.ink, 0.06)
                    }
                    Icon {
                        anchors.left: parent.left
                        anchors.leftMargin: 14
                        anchors.verticalCenter: parent.verticalCenter
                        name: partRow.last ? "list" : page.partIcon(partRow.modelData.id)
                        size: 16
                        color: partRow.last ? M3.inkDim : M3.primary
                    }
                    T {
                        anchors.left: parent.left
                        anchors.leftMargin: 42
                        anchors.right: countT.left
                        anchors.rightMargin: 8
                        anchors.verticalCenter: parent.verticalCenter
                        text: partRow.modelData.name
                        font.pixelSize: 13
                        color: M3.ink
                        elide: Text.ElideRight
                    }
                    T {
                        id: countT
                        anchors.right: parent.right
                        anchors.rightMargin: 14
                        anchors.verticalCenter: parent.verticalCenter
                        text: partRow.last ? page.tileCount : tab.liveCount(partRow.modelData.id)
                        font.pixelSize: 11
                        color: M3.inkDim
                    }
                    HoverHandler { id: partHover }
                    MouseArea {
                        anchors.fill: parent
                        cursorShape: Qt.PointingHandCursor
                        onClicked: page.goSection(partRow.last ? "all" : partRow.modelData.id)
                    }
                }
            }
        }
    }

    // ═══════════════════════════════════════════════════════════ how it looks
    DesktopStage {
        visible: tab.shows("preview")
        width: parent.width
        height: visible ? implicitHeight : 0
    }

    Row {
        visible: tab.shows("preview")
        width: parent.width
        height: visible ? 360 : 0
        spacing: 10

        LauncherPreview {
            width: parent.width * 0.61 - 5
            height: parent.height
        }
        SurfacePreview {
            width: parent.width * 0.39 - 5
            height: parent.height
        }
    }

    // ═══════════════════════════════════════════════════════════ the option wall
    // A page of its own (a part, or All options), never stacked under the overview: one line, one button, then
    // the rows. The search sits in the page header above, where it is on every page.
    Item {
        width: parent.width
        height: visible ? 32 : 0
        // a single part already says its own count in its card header: this line is for the whole wall
        visible: tab.section === "all" || page.query !== ""

        T {
            anchors.left: parent.left
            anchors.verticalCenter: parent.verticalCenter
            // the header already carries the count; this line only speaks when a search is filtering
            visible: page.query !== ""
            text: "Matching \"" + page.query + "\""
            font.pixelSize: 12
            color: M3.inkDim
        }
        Btn {
            id: expandBtn
            anchors.right: parent.right
            anchors.verticalCenter: parent.verticalCenter
            variant: "text"
            text: tab.allOpen ? "Fold every part" : "Open every part"
            sym: tab.allOpen ? "unfold_less" : "unfold_more"
            onClicked: tab.setAll(!tab.allOpen)
        }
    }

    Repeater {
        model: page.gallery
        Column {
            id: partBlock
            required property var modelData
            // open by default: the page is the list of what the shell can do, so it shows it. The header folds
            // this one part, "Fold every part" folds the lot.
            property bool keyOpen: true
            readonly property bool open: keyOpen || tab.section === partBlock.modelData.id || page.query !== ""
            // what this build actually has: a key the store does not know is left out rather than shown dead
            readonly property var live: {
                const out = [];
                for (const k of partBlock.modelData.keys) {
                    if (page.blocked(k))
                        continue;
                    if (page.rice.value(k) !== undefined)
                        out.push(String(k));
                }
                return out;
            }
            // what the search box leaves
            readonly property var rows: {
                if (page.query === "")
                    return partBlock.live;
                const toks = page.query.split(/\s+/);
                const out = [];
                for (const k of partBlock.live) {
                    const s = (k + " " + page.rice.about(k)).toLowerCase();
                    let all = true;
                    for (const t of toks) {
                        if (s.indexOf(t) < 0) {
                            all = false;
                            break;
                        }
                    }
                    if (all)
                        out.push(k);
                }
                return out;
            }
            // the rows of a long part, split into named sections; a short part stays one list, because a
            // header over three rows is noise
            readonly property var sections: {
                const rows = partBlock.rows;
                const rules = page.sectionRules(partBlock.modelData.id);
                if (rows.length < 12 || rules.length === 0)
                    return [{ name: "", keys: rows }];
                const groups = [];
                for (const r of rules)
                    groups.push({ name: r.name, keys: [] });
                for (const k of rows) {
                    let at = rules.length - 1;
                    for (let i = 0; i < rules.length; i++) {
                        const r = rules[i];
                        if (r.match === null || r.match.test(k)) {
                            at = i;
                            break;
                        }
                    }
                    groups[at].keys.push(k);
                }
                return groups.filter(g => g.keys.length > 0);
            }
            // the wall is its own page: a part, All options, or a search. The overview never renders 365 rows.
            visible: page.wallShown && partBlock.rows.length > 0
                     && (tab.section === "all" || page.query !== "" || tab.section === partBlock.modelData.id)
            width: parent.width
            spacing: 14
            Component.onCompleted: page.regPart(partBlock.modelData.id, partBlock)

            // one part, one blob, the way serpantinum's guide groups its settings: a header row, then one
            // row per option, hairline between, nothing boxed.
            Rectangle {
                id: partBlob
                width: parent.width
                height: blobCol.implicitHeight
                radius: 22
                clip: true
                color: partBlock.open ? M3.surfaceC : M3.alpha(M3.ink, 0.035)
                border.width: 1
                border.color: M3.alpha(M3.outline, 0.35)
                Behavior on color { ColorAnimation { duration: 200 } }
                Behavior on height { NumberAnimation { duration: 300; easing.type: Easing.OutCubic } }

                Column {
                    id: blobCol
                    width: parent.width

                    Item {   // the header: icon plate, name, what it covers, how many options - click to fold it
                        id: partHead
                        width: parent.width
                        height: 58
                        Rectangle {   // the section's blob: a circle when folded, filled with the accent when open
                            x: 12
                            anchors.verticalCenter: parent.verticalCenter
                            width: 36
                            height: 36
                            radius: 18
                            color: partBlock.open ? M3.primary : M3.surfaceHigh
                            Behavior on color { ColorAnimation { duration: 180 } }
                            Icon {
                                anchors.centerIn: parent
                                name: page.partIcon(partBlock.modelData.id)
                                glyph: "◈"
                                size: 18
                                color: partBlock.open ? M3.inkPrimary : M3.inkDim
                            }
                        }
                        Column {
                            anchors.left: parent.left
                            anchors.leftMargin: 58
                            anchors.right: partCount.left
                            anchors.rightMargin: 12
                            anchors.verticalCenter: parent.verticalCenter
                            spacing: 2
                            T {
                                width: parent.width
                                text: partBlock.modelData.name
                                font.pixelSize: 14
                                font.weight: Font.DemiBold
                                elide: Text.ElideRight
                            }
                            T {
                                width: parent.width
                                text: partBlock.modelData.sub
                                font.pixelSize: 11
                                color: M3.inkDim
                                elide: Text.ElideRight
                            }
                        }
                        T {
                            id: partCount
                            anchors.right: chevron.left
                            anchors.rightMargin: 10
                            anchors.verticalCenter: parent.verticalCenter
                            text: partBlock.rows.length
                            font.pixelSize: 11
                            color: M3.inkDim
                        }
                        Icon {   // Material's own chevron, turned while the part is open
                            id: chevron
                            anchors.right: parent.right
                            anchors.rightMargin: 16
                            anchors.verticalCenter: parent.verticalCenter
                            name: "expand_more"
                            size: 20
                            color: M3.inkDim
                            rotation: partBlock.open ? 180 : 0
                            Behavior on rotation { NumberAnimation { duration: 420; easing.type: Easing.OutCubic } }
                        }
                        MouseArea {
                            anchors.fill: parent
                            cursorShape: Qt.PointingHandCursor
                            onClicked: {
                                if (tab.section === partBlock.modelData.id)
                                    tab.section = "";
                                partBlock.keyOpen = !partBlock.open;
                            }
                        }
                    }

                    Repeater {
                        model: partBlock.sections
                        Column {
                            id: sect
                            required property var modelData
                            required property int index
                            // a Repeater's `visible` does not hide its delegates - the delegate has to carry it
                            visible: partBlock.open
                            width: parent.width

                            // a section is a name, not a box: the hairline above it closes the one before
                            Item {
                                width: parent.width
                                height: sect.modelData.name === "" ? 0 : 40

                                Rectangle {
                                    visible: sect.index > 0
                                    anchors.top: parent.top
                                    anchors.left: parent.left
                                    anchors.right: parent.right
                                    anchors.leftMargin: 16
                                    anchors.rightMargin: 16
                                    height: 1
                                    color: M3.alpha(M3.outlineVariant, 0.4)
                                }
                                T {
                                    anchors.left: parent.left
                                    anchors.leftMargin: 16
                                    anchors.bottom: parent.bottom
                                    anchors.bottomMargin: 8
                                    text: sect.modelData.name.toUpperCase()
                                    font.pixelSize: 10
                                    font.letterSpacing: 1.3
                                    font.weight: Font.Medium
                                    color: M3.inkDim
                                }
                            }

                            Repeater {
                                model: sect.modelData.keys
                                KeyTile {
                                    required property string modelData
                                    required property int index
                                    k: modelData
                                    first: index === 0
                                }
                            }
                        }
                    }

                    Item {
                        width: 1
                        height: partBlock.open ? 8 : 0
                    }
                }
            }
        }
    }
    // ═══════════════════════════════════════════════════════════ the file
    SectionTitle {
        visible: !page.studio
        text: "Rice"
        sub: "One file for the whole look. Every change is live."
    }

    Rectangle {
        id: topCard
        visible: !page.studio
        width: parent.width
        radius: M3.rM
        color: M3.surfaceC
        height: topCol.implicitHeight + 28

        Column {
            id: topCol
            x: 16
            y: 14
            width: parent.width - 32
            spacing: 8

            T {
                width: parent.width
                text: page.rice.path.replace(/\//g, "\\")
                font.family: "Cascadia Mono"
                font.pixelSize: 13
                color: M3.ink
                elide: Text.ElideMiddle
            }
            T {
                width: parent.width
                wrapMode: Text.WordWrap
                text: page.rice.status
                color: page.rice.errors.length > 0 ? M3.error : M3.inkDim
                font.pixelSize: 12
            }
            Flow {
                width: parent.width
                spacing: 8
                Btn {
                    text: "Undo my edits"
                    sym: "undo"
                    onClicked: { page.rice.readNow(); page.refreshEditor(); }
                }
                Btn {
                    text: "Open in an editor"
                    sym: "open_in_new"
                    onClicked: Qt.openUrlExternally("file:///" + page.rice.path)
                }
                Btn {
                    text: "Copy (share it)"
                    sym: "content_copy"
                    onClicked: page.copyRice()
                }
                Btn {
                    text: "Capture my desktop"
                    sym: "photo_camera"
                    onClicked: { page.rice.capture(); page.refreshEditor(); }
                }
            }
        }
    }

    Repeater {
        model: page.rice.errors
        Rectangle {
            id: errRow
            required property var modelData
            width: parent.width
            height: errCol.implicitHeight + 20
            radius: M3.rM
            color: M3.alpha(M3.error, 0.14)
            Column {
                id: errCol
                x: 16
                y: 10
                width: parent.width - 32
                spacing: 2
                T {
                    text: "Line " + errRow.modelData.line
                    font.pixelSize: 12
                    font.weight: Font.Medium
                    color: M3.error
                }
                T {
                    width: parent.width
                    wrapMode: Text.WordWrap
                    text: errRow.modelData.msg
                    font.pixelSize: 12
                    color: M3.ink
                }
            }
        }
    }

    // ═══════════════════════════════════════════════════════════ the bar, in words
    // The chips below arrange what the bar holds; these say what each shape, size and switch does, so a
    // control is never just a name. Reads the same aether-bar.json the bar draws from, so the value shown is
    // the value on screen.
    RiceBarOptions {
        visible: tab.section === "bardock"
        width: parent.width
    }

    // ═══════════════════════════════════════════════════════════ dashboard, lock screen, keyboard
    RiceDashPage {
        visible: tab.section === "dash"
        width: parent.width
    }
    RiceLockPage {
        visible: tab.section === "lockpage"
        width: parent.width
    }
    RiceKeysPage {
        visible: tab.section === "keys"
        width: parent.width
    }
    RiceSavesPage {
        visible: tab.section === "saves"
        width: parent.width
    }

    // ═══════════════════════════════════════════════════════════ wallpaper
    T {
        visible: tab.shows("wall")
        width: parent.width
        text: "Click a picture to use it. Videos play as live wallpapers."
        font.pixelSize: 12
        color: M3.inkDim
    }

    Rectangle {
        width: parent.width
        radius: M3.rM
        color: M3.surfaceC
        visible: tab.shows("wall")
        height: folderCol.implicitHeight + 28

        Column {
            id: folderCol
            x: 16
            y: 14
            width: parent.width - 32
            spacing: 8

            T {
                text: "Folder"
                font.pixelSize: 12
                font.weight: Font.Medium
                color: M3.inkDim
            }
            Row {
                width: parent.width
                spacing: 8
                Field {
                    id: folderField
                    width: Math.max(180, parent.width - 300)
                    text: page.rice.value("wall.folder") || ""
                    placeholder: "C:\\Users\\you\\Pictures\\Wallpapers"
                    onEditingFinished: page.setFolder(text)
                }
                Btn {
                    text: "Choose folder"
                    sym: "folder_open"
                    onClicked: folderPick.running = true
                }
                Btn {
                    text: "Open"
                    sym: "open_in_new"
                    variant: "outlined"
                    onClicked: Qt.openUrlExternally("file:///" + String(page.rice.value("wall.folder") || "").split("\\").join("/"))
                }
            }
            T {
                width: parent.width
                wrapMode: Text.WordWrap
                text: page.wallCount === 0
                    ? "Nothing in that folder yet - put pictures or videos in it and they appear here."
                    : page.wallCount + " picture(s) and video(s)" + (page.wallCount > page.walls.length ? ", showing the first " + page.walls.length : "") + " - click one to use it"
                color: M3.inkDim
                font.pixelSize: 12
            }
        }
    }

    Grid {
        id: wallGrid
        visible: tab.shows("wall")
        width: parent.width
        columns: Math.max(2, Math.min(6, Math.floor(width / 150)))
        columnSpacing: 8
        rowSpacing: 8

        Repeater {
            model: page.walls
            Rectangle {
                id: tile
                required property var modelData
                readonly property string p: String(tile.modelData.path)
                readonly property bool video: page.isVideo(tile.p)
                readonly property bool on: page.rice.value("wall.desktop") === tile.p
                readonly property bool sel: page.picked === tile.p
                width: (wallGrid.width - wallGrid.columnSpacing * (wallGrid.columns - 1)) / wallGrid.columns
                height: Math.round(width * 0.62)
                radius: M3.rS
                color: M3.surfaceHigh
                border.width: tile.sel ? 2 : tile.on ? 2 : 0
                border.color: tile.sel ? M3.primary : M3.ink
                clip: true
                scale: tileHover.hovered ? 1.03 : 1
                Behavior on scale { NumberAnimation { duration: M3.d(160); easing.type: Easing.OutCubic } }

                Image {
                    anchors.fill: parent
                    visible: !tile.video
                    source: tile.video ? "" : "file:///" + tile.p.split("\\").join("/")
                    sourceSize.width: 320
                    asynchronous: true
                    fillMode: Image.PreserveAspectCrop
                }
                Rectangle {
                    anchors.fill: parent
                    visible: tile.video
                    color: M3.surfaceLow
                    Column {
                        anchors.centerIn: parent
                        spacing: 4
                        Icon {
                            anchors.horizontalCenter: parent.horizontalCenter
                            name: "play_circle"
                            size: 26
                            color: M3.primary
                        }
                        T {
                            anchors.horizontalCenter: parent.horizontalCenter
                            text: "live"
                            font.pixelSize: 11
                            color: M3.inkDim
                        }
                    }
                }
                // the name, over the picture
                Rectangle {
                    anchors.left: parent.left
                    anchors.right: parent.right
                    anchors.bottom: parent.bottom
                    height: 20
                    color: M3.alpha(M3.surface, 0.72)
                    T {
                        anchors.fill: parent
                        anchors.leftMargin: 6
                        anchors.rightMargin: 6
                        verticalAlignment: Text.AlignVCenter
                        text: page.fileName(tile.p)
                        font.pixelSize: 10
                        color: M3.ink
                        elide: Text.ElideMiddle
                    }
                }
                HoverHandler { id: tileHover }
                MouseArea {
                    anchors.fill: parent
                    cursorShape: Qt.PointingHandCursor
                    onClicked: {
                        page.picked = tile.p;
                        page.setWall("wall.desktop", tile.p);
                    }
                }
            }
        }
    }

    // one row per surface: what it shows now, and the button that gives it the picked picture
    Repeater {
        model: [
            { key: "wall.desktop", name: "Desktop", sym: "desktop_windows", clearable: false },
            { key: "wall.launcher", name: "Launcher", sym: "apps", clearable: true },
            { key: "wall.lock", name: "Lock screen", sym: "lock", clearable: true }
        ]
        Rectangle {
            id: surf
            required property var modelData
            visible: tab.shows("wall")
            readonly property string cur: String(page.rice.value(surf.modelData.key) || "")
            width: parent.width
            height: 56
            radius: M3.rM
            color: surfHover.hovered ? M3.surfaceHigh : M3.surfaceC
            Behavior on color { ColorAnimation { duration: 140 } }
            HoverHandler { id: surfHover }

            Row {
                anchors.left: parent.left
                anchors.leftMargin: 16
                anchors.verticalCenter: parent.verticalCenter
                spacing: 10
                Icon {
                    anchors.verticalCenter: parent.verticalCenter
                    name: surf.modelData.sym
                    size: 18
                    color: M3.primary
                }
                Column {
                    anchors.verticalCenter: parent.verticalCenter
                    spacing: 1
                    T {
                        text: surf.modelData.name
                        font.pixelSize: 13
                        font.weight: Font.Medium
                        color: M3.ink
                    }
                    T {
                        text: surf.cur === "" ? "the desktop's own" : page.fileName(surf.cur)
                        font.pixelSize: 11
                        color: M3.inkDim
                    }
                }
            }
            Row {
                anchors.right: parent.right
                anchors.rightMargin: 12
                anchors.verticalCenter: parent.verticalCenter
                spacing: 8
                Btn {
                    visible: surf.modelData.clearable && surf.cur !== ""
                    text: "Clear"
                    variant: "text"
                    sym: "close"
                    onClicked: page.setWall(surf.modelData.key, "")
                }
                Btn {
                    text: page.picked === "" ? "Pick a picture first" : "Use the picked one"
                    sym: "check"
                    variant: page.picked === "" ? "outlined" : "filled"
                    onClicked: if (page.picked !== "") page.setWall(surf.modelData.key, page.picked)
                }
            }
        }
    }

    // ═══════════════════════════════════════════════════════════ the bar, by hand
    T {
        visible: tab.shows("bardock")
        width: parent.width
        text: "Drag a chip between Start, Middle and End, or onto the dock. Drag it out to remove it."
        font.pixelSize: 12
        color: M3.inkDim
        wrapMode: Text.WordWrap
    }

    ZoneCard {
        id: zoneStart
        visible: tab.shows("bardock")
        zid: "start"
        zname: "Start"
        zhint: "left edge"
    }
    ZoneCard {
        id: zoneCenter
        visible: tab.shows("bardock")
        zid: "center"
        zname: "Middle"
        zhint: "centre"
    }
    ZoneCard {
        id: zoneEnd
        visible: tab.shows("bardock")
        zid: "end"
        zname: "End"
        zhint: "right edge"
    }

    // everything the bar can hold but does not: drag one up into a zone
    Rectangle {
        id: palette
        visible: tab.shows("bardock")
        readonly property bool hot: page.hoverZone === "palette"
        width: parent.width
        height: paletteCol.implicitHeight + 28
        radius: M3.rM
        color: palette.hot ? M3.alpha(M3.error, 0.16) : M3.surfaceLow
        border.width: 1
        border.color: palette.hot ? M3.error : M3.outlineVariant
        Behavior on color { ColorAnimation { duration: 140 } }

        Column {
            id: paletteCol
            x: 14
            y: 12
            width: parent.width - 28
            spacing: 8
            T {
                text: palette.hot ? "Drop here to take it off the bar or out of the dock" : "Everything else the bar can hold - click one, or drag it up into a zone"
                font.pixelSize: 11
                font.weight: Font.Medium
                color: palette.hot ? M3.error : M3.inkDim
            }
            Flow {
                width: parent.width
                spacing: 6
                // every widget, with the ones on the bar hidden: a model that is built once, not one that is
                // rebuilt whenever the bar changes (a fresh array per evaluation rebuilds every chip)
                Repeater {
                    model: page.rice.widgets()
                    Item {
                        id: palCell
                        required property var modelData
                        visible: !page.inBar(palCell.modelData.id)
                        width: palChip.width
                        height: palChip.height
                        WidgetChip {
                            id: palChip
                            wid: palCell.modelData.id
                            zone: "palette"
                        }
                    }
                }
            }
            // and every app on the machine: drag one onto a bar zone (it becomes an icon button there) or onto
            // the dock (it is pinned). Apps already on the bar or in the dock are not listed again.
            T {
                text: "Your apps - drag one onto the bar or into the dock"
                font.pixelSize: 11
                font.weight: Font.Medium
                color: M3.inkDim
            }
            Flow {
                width: parent.width
                spacing: 6
                Repeater {
                    model: page.appList(60)
                    Item {
                        id: appCell
                        required property var modelData
                        visible: !page.usedApp(appCell.modelData.id)
                        width: appChip.width
                        height: appChip.height
                        WidgetChip {
                            id: appChip
                            wid: "app:" + appCell.modelData.id
                            zone: "palette"
                        }
                    }
                }
            }
            T {
                visible: page.appCache.length === 0
                text: "No apps found yet - they load a moment after the page opens."
                font.pixelSize: 11
                color: M3.inkDim
            }
        }
    }

    // when a drop was refused: why, in one line, instead of nothing happening
    T {
        visible: page.dragNotice !== "" && tab.shows("bardock")
        width: parent.width
        wrapMode: Text.WordWrap
        text: page.dragNotice
        font.pixelSize: 11
        color: M3.primary
    }

    // the chip you are dragging: a copy that follows the pointer, so the flow of the zone never fights the drag
    Rectangle {
        parent: page.flick
        visible: page.dragging
        x: page.dragX - width / 2
        y: page.dragY - height / 2
        width: ghostRow.implicitWidth + 28
        height: 38
        radius: 19
        color: M3.primary
        z: 60
        scale: 1.05
        opacity: 0.95
        Row {
            id: ghostRow
            anchors.centerIn: parent
            spacing: 8
            IconImage {
                anchors.verticalCenter: parent.verticalCenter
                visible: String(page.dragId).indexOf("app:") === 0
                width: 18
                height: 18
                asynchronous: true
                source: String(page.dragId).indexOf("app:") === 0 ? page.appIconPath(page.dragId) : ""
            }
            Icon {
                anchors.verticalCenter: parent.verticalCenter
                visible: String(page.dragId).indexOf("app:") !== 0
                name: page.rice.widgetIcon(page.dragId)
                size: 16
                color: M3.inkPrimary
            }
            T {
                anchors.verticalCenter: parent.verticalCenter
                text: page.chipName(page.dragId)
                font.pixelSize: 13
                font.weight: Font.Medium
                color: M3.inkPrimary
            }
        }
    }

    // ═══════════════════════════════════════════════════════════ recipes
    SectionTitle {
        visible: !page.studio
        text: "Start from a recipe"
        sub: "Each one fills the file and applies straight away."
    }
    // a recipe is a row like every other choice on this page: name, what it does, the one button
    Rectangle {
        visible: tab.section === "recipes" || (!page.studio && tab.section === "")
        width: parent.width
        height: recCol.implicitHeight
        radius: 16
        color: M3.surfaceLow
        border.width: 1
        border.color: M3.alpha(M3.ink, 0.10)
        clip: true

        Column {
            id: recCol
            width: parent.width

            Repeater {
                model: page.rice.templates()
                Item {
                    id: rec
                    required property var modelData
                    required property int index
                    readonly property bool asked: page.tplWanted === rec.modelData.id
                    width: recCol.width
                    height: 54

                    Rectangle {
                        visible: rec.index > 0
                        anchors.top: parent.top
                        anchors.left: parent.left
                        anchors.right: parent.right
                        anchors.leftMargin: 16
                        anchors.rightMargin: 16
                        height: 1
                        color: M3.alpha(M3.ink, 0.07)
                    }
                    T {
                        id: recName
                        anchors.left: parent.left
                        anchors.leftMargin: 16
                        anchors.verticalCenter: parent.verticalCenter
                        width: 200
                        text: rec.modelData.name
                        font.pixelSize: 13
                        font.weight: Font.Medium
                        color: M3.ink
                        elide: Text.ElideRight
                    }
                    T {
                        anchors.left: recName.right
                        anchors.leftMargin: 16
                        anchors.right: recBtn.left
                        anchors.rightMargin: 12
                        anchors.verticalCenter: parent.verticalCenter
                        text: rec.asked ? "Click again to replace your file - copy it first if you want it back." : rec.modelData.about
                        font.pixelSize: 12
                        color: rec.asked ? M3.primary : M3.inkDim
                        elide: Text.ElideRight
                    }
                    Btn {
                        id: recBtn
                        anchors.right: parent.right
                        anchors.rightMargin: 8
                        anchors.verticalCenter: parent.verticalCenter
                        variant: "text"
                        text: rec.asked ? "Replace" : "Apply"
                        onClicked: page.useTemplate(rec.modelData)
                    }
                    MouseArea {
                        anchors.fill: parent
                        anchors.rightMargin: recBtn.width + 12
                        cursorShape: Qt.PointingHandCursor
                        onClicked: page.useTemplate(rec.modelData)
                    }
                }
            }
        }
    }

    // ═══════════════════════════════════════════════════════════ the file itself
    Btn {
        visible: tab.section === "all"
        text: page.showText ? "Hide the file" : "Show the file (type it yourself)"
        sym: page.showText ? "expand_less" : "code"
        variant: "outlined"
        onClicked: {
            page.showText = !page.showText;
            if (page.showText)
                page.refreshEditor();
        }
    }

    Rectangle {
        id: editorCard
        visible: page.showText
        width: parent.width
        height: visible ? edScroll.height + 24 : 0
        radius: M3.rM
        color: M3.surfaceLow
        border.width: editor.activeFocus ? 2 : 1
        border.color: editor.activeFocus ? M3.primary : M3.outlineVariant

        Flickable {
            id: edScroll
            x: 12
            y: 12
            width: parent.width - 24
            height: 340
            contentWidth: width
            contentHeight: Math.max(height, editor.paintedHeight + 20)
            clip: true
            boundsBehavior: Flickable.StopAtBounds

            TextEdit {
                id: editor
                width: edScroll.width - 8
                color: M3.ink
                selectionColor: M3.primary
                selectedTextColor: M3.inkPrimary
                font.family: "Cascadia Mono"
                font.pixelSize: 13
                selectByMouse: true
                wrapMode: TextEdit.NoWrap
                textFormat: TextEdit.PlainText
                Keys.onPressed: e => {
                    if (e.key === Qt.Key_Tab) {
                        editor.insert("  ");
                        e.accepted = true;
                    } else if (e.key === Qt.Key_S && (e.modifiers & Qt.ControlModifier)) {
                        page.save();
                        e.accepted = true;
                    }
                }
            }
        }
    }

    Row {
        visible: page.showText
        spacing: 8
        Btn {
            text: "Save"
            sym: "save"
            primary: true
            onClicked: page.save()
        }
        Btn {
            text: "Undo my edits"
            sym: "undo"
            onClicked: { page.rice.readNow(); page.refreshEditor(); }
        }
    }

    Item {
        width: 1
        height: 20
    }

    Component.onCompleted: {
        refreshEditor();
        page.recount();
        page.loadApps();
        if (page.win && page.win.riceKey)
            page.revealKey(page.win.riceKey);
        page.takeSection();
    }
    // >rices: straight to the saved rices
    function takeSection(): void {
        if (AetherSettings.riceSection === "")
            return;
        tab.goSection(AetherSettings.riceSection);
        AetherSettings.riceSection = "";
    }
    Connections {
        target: AetherSettings
        function onRiceSectionChanged(): void { page.takeSection(); }
    }

    // the desktop files load a moment after the shell starts: read them again until they are there
    Timer {
        interval: 1500
        repeat: true
        running: page.appCache.length === 0
        onTriggered: page.loadApps()
    }

    // ─────────────────────────────────────────────────────────── pieces

    // one zone of the bar: a drop target with the widgets it holds, in order
    component ZoneCard: Rectangle {
        id: zc
        property string zid: ""
        property string zname: ""
        property string zhint: ""
        readonly property bool hot: page.hoverZone === zc.zid
        property var flow: zoneFlow
        width: parent.width
        height: Math.max(64, zoneFlow.implicitHeight + 44)
        radius: M3.rM
        color: zc.hot ? M3.primaryContainer : M3.surfaceC
        border.width: zc.hot ? 2 : 1
        border.color: zc.hot ? M3.primary : M3.outlineVariant
        Behavior on color { ColorAnimation { duration: 140 } }
        Behavior on height { NumberAnimation { duration: M3.d(200); easing.type: Easing.OutCubic } }

        T {
            x: 16
            y: 10
            text: zc.zname + "  ·  " + zc.zhint
            font.pixelSize: 11
            font.weight: Font.Medium
            color: zc.hot ? M3.inkPrimaryC : M3.inkDim
        }
        Flow {
            id: zoneFlow
            x: 14
            y: 28
            width: parent.width - 28
            spacing: 6
            move: Transition {
                NumberAnimation {
                    properties: "x,y"
                    duration: M3.d(200)
                    easing.type: Easing.OutCubic
                }
            }
            Repeater {
                model: page.zoneList(zc.zid)
                Item {
                    id: cell
                    required property string modelData
                    readonly property string wid: cell.modelData   // so the drop position can count the chips
                    width: chipItem.width
                    height: chipItem.height
                    WidgetChip {
                        id: chipItem
                        wid: cell.modelData
                        zone: zc.zid
                    }
                }
            }
        }
        T {
            visible: zoneFlow.children.length === 0
            x: 16
            y: 30
            text: "drop a chip here"
            font.pixelSize: 12
            color: M3.inkDim
            opacity: 0.7
        }
    }

    // a widget or an app on the bar, in the dock, or in the palette: press and drag it. The chip does not move
    // itself (a Flow owns its x/y and snapped it back): a copy under the pointer does, and the chip fades.
    component WidgetChip: Rectangle {
        id: chip
        required property string wid
        required property string zone
        property bool compact: false     // the dock's square icon instead of a pill with a name
        property real size: 34
        readonly property bool isApp: String(chip.wid).indexOf("app:") === 0
        readonly property bool live: page.dragging && page.dragId === chip.wid
        width: chip.compact ? chip.size : chipRow.implicitWidth + 24
        height: chip.compact ? chip.size : 34
        radius: chip.compact ? Math.min(chip.size / 2, 11) : 17
        color: chip.live ? M3.primary : chipHover.hovered ? M3.surfaceHighest : (chip.compact ? "transparent" : M3.surfaceHigh)
        property bool hovered: chipHover.hovered
        opacity: chip.live ? 0.35 : 1
        Behavior on color { ColorAnimation { duration: 140 } }
        Behavior on opacity { NumberAnimation { duration: 120 } }

        Row {
            id: chipRow
            anchors.centerIn: parent
            spacing: 6
            // an app icon Windows will not give us: a plate with the app's first letter, never an empty square
            Rectangle {
                anchors.verticalCenter: parent.verticalCenter
                visible: chip.isApp && appImg.status !== Image.Ready
                width: chip.compact ? Math.round(chip.size * 0.62) : 17
                height: width
                radius: width * 0.26
                color: M3.alpha(M3.primary, 0.3)
                T {
                    anchors.centerIn: parent
                    text: page.chipName(chip.wid).slice(0, 1).toUpperCase()
                    font.pixelSize: Math.max(8, width * 0.6)
                    font.weight: Font.DemiBold
                    color: M3.ink
                }
            }
            IconImage {
                id: appImg
                anchors.verticalCenter: parent.verticalCenter
                visible: chip.isApp && appImg.status === Image.Ready
                width: chip.compact ? Math.round(chip.size * 0.62) : 17
                height: width
                asynchronous: true
                source: chip.isApp ? page.appIconPath(chip.wid) : ""
            }
            Icon {
                anchors.verticalCenter: parent.verticalCenter
                visible: !chip.isApp
                name: page.rice.widgetIcon(chip.wid)
                size: 15
                color: chip.live ? M3.inkPrimary : M3.primary
            }
            T {
                visible: !chip.compact
                anchors.verticalCenter: parent.verticalCenter
                text: page.chipName(chip.wid)
                font.pixelSize: 12
                color: chip.live ? M3.inkPrimary : M3.ink
            }
        }
        HoverHandler {
            id: chipHover
            cursorShape: Qt.SizeAllCursor
        }
        // a click adds or removes; a drag moves it. Both are pointer handlers, not mouse maths: a MouseArea's
        // drag loses the grab to the page's Flickable (the page scrolled instead of the chip moving)
        TapHandler {
            acceptedButtons: Qt.LeftButton
            onTapped: {
                if (page.didDrag) {
                    page.didDrag = false;
                    return;
                }
                if (chip.zone === "palette")
                    page.addWidget(chip.wid);
                else
                    page.removeWidget(chip.wid, chip.zone);
            }
        }
        // the drag itself is a pointer handler, not mouse maths: a Flickable always wins a MouseArea's drag
        // (the page scrolled instead of moving the chip), but a DragHandler takes the grab from it
        DragHandler {
            id: chipDrag
            target: null
            dragThreshold: 6
            acceptedButtons: Qt.LeftButton
            grabPermissions: PointerHandler.CanTakeOverFromAnything
            onActiveChanged: {
                if (chipDrag.active) {
                    page.dragId = chip.wid;
                    page.dragFrom = chip.zone;
                    page.didDrag = true;
                    page.dragNotice = "";
                    return;
                }
                if (page.dragId === chip.wid)
                    page.drop();
            }
            onCentroidChanged: {
                if (!chipDrag.active)
                    return;
                const p = page.flick.mapFromItem(null, chipDrag.centroid.scenePosition.x, chipDrag.centroid.scenePosition.y);
                page.dragX = p.x;
                page.dragY = p.y;
                page.hoverZone = page.zoneAt(p.x, p.y);
            }
        }
    }

    // one option as a row, the way serpantinum's guide draws a setting: the name and what it does on the left,
    // the control on the right, a hairline above it inside the part's blob.
    component KeyTile: Item {
        id: kt
        required property string k
        required property bool first
        property bool hi: false          // the row the search just landed on
        readonly property string kind: page.rice.kindOf(kt.k)
        readonly property var cur: page.rice.value(kt.k)
        readonly property var spec: page.rice.about(kt.k)
        readonly property var opts: page.rice.options(kt.k)
        property var rng: [0, 100, 1, ""]   // set once, so the slider does not jump when its own value changes
        property bool allOpts: false
        readonly property var shownOpts: kt.allOpts ? kt.opts : kt.opts.slice(0, 6)
        readonly property bool over: kt.opts.length > 6 && !kt.allOpts
        readonly property real pad: 16
        readonly property real ctrlW: Math.min(520, Math.max(260, kt.width * 0.5))
        readonly property real ctrlH: kt.kind === "pick" ? pickCol.implicitHeight
            : kt.kind === "text" || kt.kind === "list" ? 38 : (kt.kind === "enum" || kt.kind === "colour") ? 30 : 32
        // a "pick" key: the value now, when it is none of the picks (a piece you built, a comma list)
        readonly property string custom: {
            const s = page.rice.show(kt.cur);
            return kt.kind === "pick" && s !== "" && kt.opts.indexOf(s) < 0 ? s : "";
        }
        property bool otherOpen: false   // the "Other..." box under the picks
        width: parent ? parent.width : 0
        height: rowBox.height + 20
        Component.onCompleted: {
            kt.rng = page.rice.range(kt.k);
            page.regRow(kt.k, kt);
        }

        Rectangle {   // hover, and the flash the search lands with
            anchors.fill: parent
            anchors.margins: 4
            radius: Math.max(4, M3.rM - 6)
            color: kt.hi ? M3.alpha(M3.primary, 0.16) : ktHover.hovered ? M3.alpha(M3.surfaceHigh, 0.5) : "transparent"
            Behavior on color { ColorAnimation { duration: 140 } }
        }
        HoverHandler { id: ktHover }
        Rectangle {   // the hairline goes inside the blob, never across it
            visible: !kt.first
            anchors.top: parent.top
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.leftMargin: kt.pad
            anchors.rightMargin: kt.pad
            height: 1
            color: M3.alpha(M3.outlineVariant, 0.4)
        }

        Item {
            id: rowBox
            x: kt.pad
            y: 10
            width: kt.width - kt.pad * 2
            height: Math.max(textCol.implicitHeight, control.height)

            Column {
                id: textCol
                anchors.left: parent.left
                anchors.verticalCenter: parent.verticalCenter
                width: Math.max(140, parent.width - kt.ctrlW - 24)
                spacing: 2

                T {
                    width: parent.width
                    text: page.labelOf(kt.k)
                    font.pixelSize: 13
                    font.weight: Font.Medium
                    color: M3.ink
                    elide: Text.ElideRight
                }
                T {
                    // the raw key (font.body.family) is for people who edit the file: Simple mode leaves it out
                    visible: kt.spec !== "" || Prefs.expert
                    width: parent.width
                    text: kt.spec !== "" ? kt.spec : page.pathOf(kt.k)
                    font.family: kt.spec !== "" ? Fonts.main : "Cascadia Mono"
                    font.pixelSize: kt.spec !== "" ? 11 : 10
                    color: M3.alpha(M3.inkDim, 0.8)
                    elide: Text.ElideRight
                    maximumLineCount: 1
                }
            }

            Item {   // the control, always on the right edge, so a column of rows reads down one line
                id: control
                anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter
                width: kt.ctrlW
                height: kt.ctrlH

            // a number
            Row {
                visible: kt.kind === "number"
                anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter
                width: 300
                spacing: 12
                Slide {
                    width: parent.width - 76
                    from: kt.rng[0]
                    to: kt.rng[1]
                    step: kt.rng[2]
                    value: typeof kt.cur === "number" ? kt.cur : kt.rng[0]
                    onReleased: v => page.rice.setNow(kt.k, v)
                }
                T {
                    anchors.verticalCenter: parent.verticalCenter
                    text: typeof kt.cur === "number" ? (kt.rng[2] < 1 ? Number(kt.cur).toFixed(2) : Math.round(kt.cur)) : "-"
                    font.pixelSize: 11
                    color: M3.primary
                }
            }

            // on / off
            Item {
                visible: kt.kind === "bool"
                anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter
                width: 52
                height: 32
                Tog {
                    anchors.right: parent.right
                    anchors.verticalCenter: parent.verticalCenter
                    checked: kt.cur === true
                    onToggled: v => page.rice.setNow(kt.k, v)
                }
            }

            // a fixed set of answers, as chips; right-aligned so they sit under the switches
            Flow {
                visible: kt.kind === "enum"
                anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter
                width: Math.min(520, parent.width)
                layoutDirection: Qt.RightToLeft
                spacing: 6
                Repeater {
                    model: kt.shownOpts.slice().reverse()
                    Rectangle {
                        id: optChip
                        required property string modelData
                        readonly property bool on: page.rice.show(kt.cur) === optChip.modelData
                        // DarkShadowShell's pill: a rounded box that becomes a full pill and fills with the accent
                        width: optT.implicitWidth + 22
                        height: 30
                        radius: optChip.on ? 15 : 9
                        color: optChip.on ? M3.primary : optHover.hovered ? M3.surfaceHigh : M3.alpha(M3.ink, 0.05)
                        Behavior on radius { NumberAnimation { duration: 300; easing.type: Easing.OutBack; easing.overshoot: 1.6 } }
                        Behavior on color { ColorAnimation { duration: 160 } }
                        T {
                            id: optT
                            anchors.centerIn: parent
                            text: optChip.modelData === "" ? "auto" : optChip.modelData
                            font.pixelSize: 12
                            font.weight: Font.Medium
                            color: optChip.on ? M3.inkPrimary : M3.ink
                        }
                        HoverHandler { id: optHover }
                        MouseArea {
                            anchors.fill: parent
                            cursorShape: Qt.PointingHandCursor
                            onClicked: {
                                page.rice.setNow(kt.k, optChip.modelData);
                                Sfx.play("select");
                            }
                        }
                    }
                }
                Rectangle {   // and the rest of them, one click away
                    visible: kt.over
                    width: moreT.implicitWidth + 22
                    height: 30
                    radius: 15
                    color: moreHover.hovered ? M3.surfaceHigh : "transparent"
                    border.width: 1
                    border.color: M3.outlineVariant
                    T {
                        id: moreT
                        anchors.centerIn: parent
                        text: "+" + (kt.opts.length - kt.shownOpts.length)
                        font.pixelSize: 11
                        color: M3.inkDim
                    }
                    HoverHandler { id: moreHover }
                    MouseArea {
                        anchors.fill: parent
                        cursorShape: Qt.PointingHandCursor
                        onClicked: kt.allOpts = true
                    }
                }
            }

            // a set of suggestions, by name: every pick is a chip (no "+4", a beginner should see them all), the
            // value now gets a chip of its own when it is none of them, and "Other..." opens a box for anything else
            Column {
                id: pickCol
                visible: kt.kind === "pick"
                anchors.right: parent.right
                width: Math.min(520, parent.width)
                spacing: 6
                Flow {
                    width: parent.width
                    spacing: 6
                    Repeater {
                        model: kt.kind !== "pick" ? []
                            : kt.opts.concat(kt.custom !== "" ? [kt.custom] : []).concat(["\u0001other"])
                        Rectangle {
                            id: pickChip
                            required property string modelData
                            readonly property bool isOther: pickChip.modelData === "\u0001other"
                            readonly property bool on: pickChip.isOther ? kt.otherOpen
                                : page.rice.show(kt.cur) === pickChip.modelData
                            width: pickT.implicitWidth + 22
                            height: 30
                            radius: pickChip.on ? 15 : 9
                            color: pickChip.on ? M3.primary : pickHover.hovered ? M3.surfaceHigh : M3.alpha(M3.ink, 0.05)
                            Behavior on radius { NumberAnimation { duration: 300; easing.type: Easing.OutBack; easing.overshoot: 1.6 } }
                            Behavior on color { ColorAnimation { duration: 160 } }
                            T {
                                id: pickT
                                anchors.centerIn: parent
                                text: pickChip.isOther ? "Other..."
                                    : pickChip.modelData === "off" ? "Off"
                                    : page.shellOf(pickChip.modelData)
                                font.pixelSize: 12
                                font.weight: Font.Medium
                                color: pickChip.on ? M3.inkPrimary : M3.ink
                            }
                            HoverHandler { id: pickHover }
                            MouseArea {
                                anchors.fill: parent
                                cursorShape: Qt.PointingHandCursor
                                onClicked: {
                                    if (pickChip.isOther) {
                                        kt.otherOpen = !kt.otherOpen;
                                        return;
                                    }
                                    kt.otherOpen = false;
                                    page.rice.setNow(kt.k, pickChip.modelData);
                                    Sfx.play("select");
                                }
                            }
                        }
                    }
                }
                Field {
                    visible: kt.otherOpen
                    anchors.right: parent.right
                    width: Math.min(320, parent.width)
                    height: visible ? 38 : 0
                    text: page.rice.show(kt.cur)
                    placeholder: "user:MyPiece, or aether,dss"
                    onEditingFinished: page.rice.setNow(kt.k, text)
                }
            }

            // a colour: the usual suspects, or any hex
            Flow {
                visible: kt.kind === "colour"
                anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter
                width: 246
                spacing: 4
                Repeater {
                    model: ["#ff8800", "#e05c5c", "#7aa2f7", "#9ece6a", "#bb9af7", "#2ac3de", ""]
                    Rectangle {
                        id: swatch
                        required property string modelData
                        readonly property bool on: page.rice.show(kt.cur) === swatch.modelData
                        width: 28
                        height: 28
                        radius: 14
                        color: swatch.modelData === "" ? M3.surfaceHighest : swatch.modelData
                        border.width: swatch.on ? 2 : 1
                        border.color: swatch.on ? M3.primary : M3.outlineVariant
                        T {
                            anchors.centerIn: parent
                            visible: swatch.modelData === ""
                            text: "auto"
                            font.pixelSize: 9
                            color: M3.inkDim
                        }
                        MouseArea {
                            anchors.fill: parent
                            cursorShape: Qt.PointingHandCursor
                            onClicked: page.rice.setNow(kt.k, swatch.modelData)
                        }
                    }
                }
            }

            // free text, or a list of them
            Field {
                visible: kt.kind === "text" || kt.kind === "list"
                anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter
                width: Math.min(320, parent.width)
                height: 38
                text: page.rice.show(kt.cur)
                placeholder: kt.kind === "list" ? "one, two, three" : "not set"
                onEditingFinished: page.rice.setNow(kt.k, text)
            }
            }
        }
    }
    // the desktop as one picture: the wallpaper, the bar on its edge, the dock on its edge. Both halves are the
    // real components - the bar's own widget list, the dock's own shelf - so this is your desktop, not an idea of it.
    component DesktopStage: Item {
        id: dst
        implicitHeight: 250 + 19

        Rectangle {
            id: dstStage
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.top: parent.top
            height: 250
            radius: 22
            clip: true
            color: M3.surfaceLow
            border.width: 1
            border.color: M3.alpha(M3.ink, 0.13)

            Image {
                anchors.fill: parent
                source: page.wallBehind !== "" ? "file:///" + page.wallBehind.split("\\").join("/") : ""
                sourceSize.width: 1600
                asynchronous: true
                fillMode: Image.PreserveAspectCrop
            }
            Rectangle {
                anchors.fill: parent
                visible: page.wallBehind === ""
                color: M3.surfaceC
            }

            // the bar is laid out for a whole screen: below ~900 px its centre zone has no room and its widgets
            // would sit on top of each other, so a narrow stage shows the desktop without it
            Item {
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.top: parent.top
                anchors.margins: 10
                height: 96
                visible: dst.width > 900
                BarPreview { id: dstBar; bare: true }
            }

            DockPreview {
                bare: true
                anchors.fill: parent
            }

            MouseArea {   // a preview: nothing in it opens a panel
                anchors.fill: parent
                z: 99
                onClicked: {}
            }
        }

        Row {
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.top: dstStage.bottom
            anchors.topMargin: 7
            spacing: 10
            T {
                text: "Your desktop"
                font.pixelSize: 11
                font.weight: Font.Medium
                color: M3.inkDim
            }
            T {
                width: parent.width - 100
                text: dstBar.facts
                font.pixelSize: 11
                color: M3.inkDim
                elide: Text.ElideRight
            }
        }
    }

    // the dock: whichever dock is actually on - its real apps, at the real icon size, on the real edge - and,
    // when nothing is drawing one, the one switch that turns Aether's on. Drop an app here to pin it.
    component DockPreview: Rectangle {
        id: dp
        radius: M3.rM
        color: dp.bare ? "transparent" : M3.surfaceLow
        clip: true
        readonly property bool on: page.dockOn
        readonly property bool hot: page.hoverZone === "dock"
        // embedded in the desktop stage: no card of its own, no wallpaper of its own, only the shelf
        property bool bare: false
        readonly property string pos: String(page.rice.value("dock.dockPos") || "bottom")
        readonly property var apps: page.dockApps
        readonly property var entries: {
            const out = [];
            for (const a of dp.apps.slice(0, 8)) {
                const id = String(a).replace(/^app:/, "");
                const e = DesktopEntries.heuristicLookup(id);
                out.push({ key: id, name: e && e.name ? String(e.name) : id, icon: e && e.icon ? String(e.icon) : "" });
            }
            return out;
        }
        readonly property real raw: {
            const v = page.rice.value("dock.dockIcon");
            return typeof v === "number" ? v : 44;
        }
        // as big as the real icon, but never bigger than the card can hold
        readonly property real icon: Math.max(20, Math.min(34, Math.min(dp.raw, (dp.width - 34) / Math.max(1, Math.min(8, dp.apps.length)))))
        // a hairline at rest, so each preview reads as its own card instead of one wide wallpaper
        border.width: dp.bare ? 0 : (dp.hot ? 2 : 1)
        border.color: dp.hot ? M3.primary : M3.alpha(M3.ink, 0.13)
        Component.onCompleted: page.dockCard = dp
        Component.onDestruction: if (page.dockCard === dp) page.dockCard = null

        // the desktop behind it, so a translucent shelf reads as translucent and the card is not a grey box
        Image {
            anchors.fill: parent
            visible: !dp.bare
            source: page.wallBehind !== "" ? "file:///" + page.wallBehind.split("\\").join("/") : ""
            sourceSize.width: 640
            asynchronous: true
            fillMode: Image.PreserveAspectCrop
            opacity: 0.6
        }
        Rectangle {
            anchors.fill: parent
            color: M3.alpha(M3.surface, 0.42)
        }

        T {
            x: 14
            y: 11
            visible: !dp.bare
            text: "The dock"
            font.pixelSize: 11
            font.weight: Font.Medium
            color: M3.inkDim
        }
        T {
            anchors.right: parent.right
            anchors.rightMargin: 14
            anchors.top: parent.top
            anchors.topMargin: 11
            visible: !dp.bare
            text: dp.on ? page.dockWho : "off"
            font.pixelSize: 11
            color: dp.on ? M3.primary : M3.inkDim
            elide: Text.ElideRight
            width: parent.width - 140
            horizontalAlignment: Text.AlignRight
        }

        // the shelf itself, on the edge dock.dockPos names
        Rectangle {
            id: shelf
            visible: dp.on
            anchors.horizontalCenter: parent.horizontalCenter
            anchors.bottom: dp.pos === "top" ? undefined : parent.bottom
            anchors.bottomMargin: dp.bare ? 18 : 40
            anchors.top: dp.pos === "top" ? parent.top : undefined
            anchors.topMargin: dp.bare ? 18 : 30
            width: Math.min(parent.width - 14, discRow.implicitWidth + 16)
            height: dp.icon + 10
            radius: Math.min(height / 2, 16)
            color: M3.alpha(M3.surface, 0.84)
            border.width: 1
            border.color: M3.alpha(M3.ink, 0.16)

            Row {
                id: discRow
                anchors.centerIn: parent
                spacing: 4
                Repeater {
                    model: dp.entries
                    WidgetChip {
                        required property var modelData
                        wid: "app:" + modelData.key
                        zone: "dock"
                        compact: true
                        size: dp.icon
                    }
                }
                T {
                    visible: dp.entries.length === 0
                    anchors.verticalCenter: parent.verticalCenter
                    text: "drop an app here"
                    font.pixelSize: 10
                    color: M3.inkDim
                }
            }
        }

        // nothing is drawing one: say why, and offer the one click that changes it
        Column {
            visible: !dp.on
            anchors.centerIn: parent
            width: parent.width - 32
            spacing: 6
            T {
                width: parent.width
                horizontalAlignment: Text.AlignHCenter
                wrapMode: Text.WordWrap
                text: page.dockWhy
                font.pixelSize: 12
                font.weight: Font.Medium
                color: M3.ink
            }
            T {
                width: parent.width
                horizontalAlignment: Text.AlignHCenter
                wrapMode: Text.WordWrap
                text: "A dock is a row of your apps on one edge of the screen."
                font.pixelSize: 10
                color: M3.inkDim
            }
            Btn {
                anchors.horizontalCenter: parent.horizontalCenter
                text: "Turn Aether's dock on"
                sym: "add"
                primary: true
                onClicked: {
                    page.rice.setNow("dock.dock", true);
                    if (page.dockMix !== "aether")
                        page.rice.setNow("windows.mixDock", "aether");
                }
            }
        }

        // what it is, in words, on the bottom edge - the card says which dock is on, so it can never be wrong
        // about a dock you can see on screen
        Rectangle {
            visible: !dp.bare
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.bottom: parent.bottom
            height: 30
            color: M3.alpha(M3.surface, 0.62)
            T {
                anchors.fill: parent
                anchors.leftMargin: 12
                anchors.rightMargin: 12
                verticalAlignment: Text.AlignVCenter
                text: dp.on
                    ? page.dockWho + " draws it on the " + dp.pos + " - drag an app in or out"
                    : (page.rice.value("windows.hideTaskbar") === false ? "the Windows taskbar is your dock right now" : "nothing on screen is a dock at the moment")
                font.pixelSize: 10
                color: M3.inkDim
                elide: Text.ElideRight
            }
        }
    }

    // the lock screen: the wallpaper it uses, which shell draws it, and its clock and date, which tick
    component SurfacePreview: Rectangle {
        id: sp
        radius: M3.rM
        color: M3.surfaceLow
        // a hairline, so each preview reads as its own card instead of one wide wallpaper
        border.width: 1
        border.color: M3.alpha(M3.ink, 0.13)
        clip: true
        readonly property string wall: {
            const own = String(page.rice.value("wall.lock") || "");
            return own !== "" ? own : String(page.rice.value("wall.desktop") || "");
        }
        readonly property string shell: page.shellOf(page.rice.value("windows.mixLock"))
        property string now: Qt.formatTime(new Date(), "HH:mm")

        // a clock that ticks, so the card is visibly alive even when nothing is being changed
        Timer {
            interval: 10000
            running: sp.visible
            repeat: true
            onTriggered: sp.now = Qt.formatTime(new Date(), "HH:mm")
        }

        Image {
            anchors.fill: parent
            visible: sp.wall !== ""
            source: sp.wall !== "" ? "file:///" + sp.wall.split("\\").join("/") : ""
            sourceSize.width: 640
            asynchronous: true
            fillMode: Image.PreserveAspectCrop
            opacity: 0.7
        }
        Rectangle {
            anchors.fill: parent
            color: M3.alpha(M3.surface, sp.wall === "" ? 0.0 : 0.45)
        }

        // the lock is a centred column, not a full-width one: a 1300 px clock is not what it looks like
        Column {
            x: Math.max(12, (parent.width - width) / 2)
            y: Math.max(10, (parent.height - implicitHeight) / 2)
            width: Math.min(parent.width - 24, 420)
            spacing: 9

            Item {
                width: parent.width
                height: 12
                T {
                    text: "The lock screen"
                    font.pixelSize: 11
                    font.weight: Font.Medium
                    color: M3.inkDim
                }
                T {
                    anchors.right: parent.right
                    text: sp.shell === "" ? "not drawn" : sp.shell
                    font.pixelSize: 11
                    color: sp.shell === "" ? M3.inkDim : M3.primary
                    elide: Text.ElideRight
                    width: Math.min(implicitWidth, parent.width - 120)
                }
            }

            // its clock, the date, your face
            Row {
                spacing: 12
                Rectangle {
                    width: 40
                    height: 40
                    radius: 20
                    anchors.verticalCenter: parent.verticalCenter
                    color: M3.alpha(M3.primary, 0.28)
                    Icon {
                        anchors.centerIn: parent
                        name: "person"
                        size: 21
                        color: M3.ink
                    }
                }
                Column {
                    anchors.verticalCenter: parent.verticalCenter
                    spacing: 1
                    T {
                        text: sp.now
                        font.pixelSize: 30
                        font.weight: Font.DemiBold
                        color: M3.ink
                    }
                    T {
                        text: Qt.formatDate(new Date(), "dddd d MMMM")
                        font.pixelSize: 11
                        color: M3.inkDim
                    }
                }
            }
            T {
                text: "press any key to unlock"
                font.pixelSize: 10
                color: M3.inkDim
            }
            T {
                text: sp.wall === "" ? "the desktop's wallpaper" : page.fileName(sp.wall)
                font.pixelSize: 10
                color: M3.inkDim
                elide: Text.ElideMiddle
                width: parent.width
            }
        }
    }
}

}
