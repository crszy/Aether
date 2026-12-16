.pragma library
.import "../rice/pieceCatalog.js" as Pieces
.import "../../distros/catalog.js" as Distros
// What the merged Aether Settings panel shows. The shells, parts, looks and config sources are the same as the
// classic panel (modules/rice/RiceWindow.qml): keep the two in step when a shell or a part is added.
// groups = the rail (DarkShadowShell's navigation), each with its tabs; a tab with `piece` is drawn from `pieces`.

var shells = [
    { id: "aether", name: "Aether", colour: "#d0bcff", ported: true, blurb: "Ryoku-style bar, island dock, its own dashboard" },
    { id: "caelestia", name: "Caelestia", colour: "#9ecbff", ported: true, blurb: "Material 3, blobs and drawers" },
    { id: "noctalia", name: "Noctalia", colour: "#f7d774", ported: true, blurb: "Warm, minimal, lots of widgets" },
    { id: "dms", name: "DankMaterialShell", colour: "#c39bff", ported: true, blurb: "Dank bar, dash, islands" },
    { id: "zenith", name: "Zenith", colour: "#7ee0c3", ported: true, blurb: "Dynamic island, focus tools" },
    { id: "end4", name: "end-4 illogical-impulse", colour: "#ffb4ab", ported: true, blurb: "Material bar, sidebars, overview" },
    { id: "ryoku", name: "Ryoku", colour: "#e86a6a", ported: true, blurb: "A whole desktop: top bar, Stage, dock" },
    { id: "debian", name: "Debian (GNOME)", colour: "#d70a53", ported: true, blurb: "Debian 13 GNOME: black top bar, calendar, quick settings" },
    { id: "serp", name: "serpantinum", colour: "#b8a4ff", ported: true, blurb: "Widget bar, floating panels, guide (AGPL-3.0)" },
    { id: "dss", name: "DarkShadowShell", colour: "#9fb4ff", ported: true, blurb: "Dynamic island bar, desktop widgets, dock (MIT)" }
];

var pieces = {
    bar: { name: "Bar", icon: "toolbar", desc: "The bar along the screen edge", mix: "mixBar", user: "bars", from: ["aether", "caelestia", "noctalia", "zenith", "dms", "end4", "ryoku", "debian", "serp", "dss"],
        options: [{ shell: "caelestia", file: "windows.json", include: "^barPieces$", title: "Widgets from the other shells", multiChoices: { barPieces: Pieces.barWidgets } },
            { shell: "caelestia", file: "bar.json" }, { shell: "caelestia", file: "taskbar.json", title: "Caelestia · running apps" }, { shell: "noctalia", section: "bar" }] },
    // every option the bar files hold, generated: its own tab so it is one click away instead of 7000 px down
    barall: { name: "All bar options", icon: "tune", desc: "Every option in the bar files, one row each, merged by name. Switches and bounded sliders only.",
        options: [] },
    titlebars: { name: "Title bars", icon: "web_asset", desc: "The title bar Windows draws on apps: theme it Linux-style or strip it", mix: "titleBars",
        choices: [{ id: "system", name: "Windows", colour: "#8a8f98", ported: true, blurb: "As Windows draws them" }, { id: "themed", name: "Themed", colour: "#9ecbff", ported: true, blurb: "Linux-style, in your colours" }, { id: "strip", name: "Stripped", colour: "#ffb4ab", ported: true, blurb: "Gone; Super+drag moves windows" }],
        options: [{ shell: "caelestia", file: "windows.json", include: "^titleBar", title: "Title bars and apps that keep theirs" }] },
    wallpaper: { name: "Wallpaper", icon: "wallpaper", desc: "Wallpaper and desktop clock", mix: "mixWallpaper", from: ["caelestia", "noctalia", "dms", "end4", "ryoku", "serp"],
        options: [{ shell: "caelestia", file: "background.json" }, { shell: "noctalia", section: "wallpaper" }] },
    dock: { name: "Dock", icon: "dock_to_bottom", desc: "A dock of your apps", mix: "mixDock", from: ["aether", "noctalia", "dms", "end4", "ryoku", "serp", "dss"],
        options: [{ shell: "noctalia", section: "dock" }] },
    widgets: { name: "Widgets", icon: "widgets", desc: "Clocks, media and more on the desktop", mix: "mixDesktopWidgets", from: ["noctalia", "dms", "ryoku", "serp", "dss"],
        options: [{ shell: "noctalia", section: "desktopWidgets" }] },
    notifs: { name: "Notifications", icon: "notifications", desc: "Pop-ups and history", mix: "mixNotifs", from: ["caelestia", "noctalia", "zenith", "dms", "end4", "ryoku", "serp", "dss"],
        options: [{ shell: "caelestia", file: "notifs.json" }, { shell: "caelestia", file: "windows.json", include: "^notif", title: "Caelestia · which monitor" }, { shell: "noctalia", section: "notifications" }] },
    osd: { name: "OSD", icon: "tune", desc: "The volume and brightness pop-up", mix: "mixOsd", user: "osd", from: ["caelestia", "noctalia", "zenith", "dms", "end4", "ryoku", "serp", "dss"],
        options: [{ shell: "caelestia", file: "osd.json" }, { shell: "noctalia", section: "osd" }] },
    lock: { name: "Lock screen", icon: "lock", desc: "What locking shows, and its features", mix: "mixLock", user: "lock", from: ["caelestia", "noctalia", "zenith", "dms", "end4", "ryoku"],
        options: [{ shell: "caelestia", file: "lock.json" }, { shell: "caelestia", file: "windows.json", include: "^lock", title: "Pieces from other shells, live monitors, blur, style", choices: { lockClock: Pieces.lockPieces, lockFace: Pieces.lockFaces, lockFacePlace: Pieces.lockFacePlaces, lockMedia: Pieces.lockPieces, lockWallpaper: Pieces.lockWallpaper } }, { shell: "noctalia", section: "general", include: "lock", title: "Noctalia · lock screen" }] },
    launcher: { name: "Launcher", icon: "apps", desc: "What the launcher key opens", mix: "mixLauncher", from: ["caelestia", "noctalia", "zenith", "dms", "end4", "ryoku", "serp", "dss"],
        options: [{ shell: "caelestia", file: "launcher.json" }, { shell: "noctalia", section: "appLauncher" }] },
    control: { name: "Control centre", icon: "toggle_on", desc: "Quick toggles and sliders",
        options: [{ shell: "noctalia", section: "controlCenter" }, { shell: "caelestia", file: "utilities.json", title: "Caelestia · utilities" }] },
    dashboard: { name: "Dashboard", icon: "space_dashboard", desc: "Media, weather, performance",
        options: [{ shell: "caelestia", file: "dashboard.json" }, { shell: "noctalia", section: "systemMonitor" }] },
    sidebar: { name: "Sidebar", icon: "view_sidebar", desc: "Notification centre and side panels",
        options: [{ shell: "caelestia", file: "sidebar.json" }] },
    session: { name: "Session", icon: "power_settings_new", desc: "Lock, log out, restart",
        options: [{ shell: "caelestia", file: "session.json" }, { shell: "noctalia", section: "sessionMenu" }] },
    look: { name: "Look & colours", icon: "palette", desc: "Fonts, roundness, transparency, colours",
        options: [{ shell: "caelestia", file: "appearance.json", title: "Caelestia · fonts, roundness, see-through" }, { shell: "caelestia", file: "border.json", title: "Caelestia · screen border" }, { shell: "noctalia", section: "ui", title: "Noctalia · fonts and sizes" }, { shell: "noctalia", section: "colorSchemes", title: "Noctalia · colour schemes" }] },
    audio: { name: "Audio", icon: "volume_up", desc: "Volume steps, visualiser",
        options: [{ shell: "noctalia", section: "audio" }, { shell: "caelestia", file: "services.json" }] },
    general: { name: "General", icon: "settings", desc: "Everything else",
        options: [{ shell: "caelestia", file: "general.json" }, { shell: "caelestia", file: "paths.json" }, { shell: "noctalia", section: "general", exclude: "lock|pinHash|pinSalt" }] },
    windows: { name: "Windows", icon: "desktop_windows", desc: "Taskbar, startup, the Settings window",
        options: [{ shell: "caelestia", file: "windows.json", exclude: "^(lock|notif|mix|pin|settingsStyle|rice|shellConfig|ryokuPieces|wallpaperPicker|titleBar|barPieces)" }] }
};

// the rail. page: a page of its own (HomePage, LooksPage ...), piece: drawn by PiecePage
// every tab carries a Material Symbols icon; the window draws it before the label when Prefs.tabIcons is on
var groups = [
    { id: "home", name: "Home", icon: "home", tabs: [{ id: "home", name: "Home", icon: "home", page: "home" }] },
    // one plain-text file for the whole look, the way a Hyprland conf or a YASB config works: edit, save, live
    { id: "rice", name: "Rice", icon: "palette", tabs: [{ id: "rice", name: "Rice file", icon: "description", page: "rice", words: "save restore backup saved rices look" }] },
    // type what you want (or >aether <words> in a launcher): live preview, undo, export for an AI, import packs
    { id: "helper", name: "Helper", icon: "support_agent", tabs: [{ id: "helper", name: "Helper", icon: "support_agent", page: "helper" }] },
    { id: "shells", name: "Shells", icon: "auto_awesome", tabs: [{ id: "looks", name: "Looks", icon: "palette", page: "looks" }, { id: "mix", name: "Mix & match", icon: "join_inner", page: "mix" }] },
    { id: "bar", name: "Bar", icon: "toolbar", tabs: [{ id: "bar", name: "Bar", icon: "toolbar", piece: "bar" }, { id: "barall", name: "All options", icon: "tune", piece: "barall" }, { id: "titlebars", name: "Title bars", icon: "web_asset", piece: "titlebars" }] },
    { id: "desktop", name: "Desktop", icon: "wallpaper", tabs: [{ id: "wallpaper", name: "Wallpaper", icon: "wallpaper", piece: "wallpaper" }, { id: "dock", name: "Dock", icon: "dock_to_bottom", piece: "dock" }, { id: "widgets", name: "Widgets", icon: "widgets", piece: "widgets" }] },
    { id: "alerts", name: "Alerts", icon: "notifications", tabs: [{ id: "notifs", name: "Notifications", icon: "notifications", piece: "notifs" }, { id: "osd", name: "OSD", icon: "brand_awareness", piece: "osd" }, { id: "lock", name: "Lock screen", icon: "lock", piece: "lock" }] },
    { id: "panels", name: "Panels", icon: "space_dashboard", tabs: [{ id: "launcher", name: "Launcher", icon: "apps", piece: "launcher" }, { id: "menu", name: "Menu", icon: "menu", page: "menu" }, { id: "control", name: "Control centre", icon: "toggle_on", piece: "control" }, { id: "dashboard", name: "Dashboard", icon: "space_dashboard", piece: "dashboard" }, { id: "sidebar", name: "Sidebar", icon: "view_sidebar", piece: "sidebar" }, { id: "session", name: "Session", icon: "power_settings_new", piece: "session" }] },
    { id: "perf", name: "Performance", icon: "speed", tabs: [{ id: "perf", name: "Performance", icon: "monitor_heart", page: "performance" }, { id: "gamemode", name: "Game mode", icon: "sports_esports", page: "gamemode" }] },
    { id: "look", name: "Look", icon: "palette", tabs: [{ id: "look", name: "Colours & fonts", icon: "palette", piece: "look" }, { id: "panel", name: "This panel", icon: "tune", page: "panel" }] },
    { id: "system", name: "System", icon: "settings", tabs: [{ id: "general", name: "General", icon: "settings", piece: "general" }, { id: "windows", name: "Windows", icon: "desktop_windows", piece: "windows" }, { id: "audio", name: "Audio", icon: "volume_up", piece: "audio" }] },
    // what you'd open Windows' Settings app for (WinSysPage.qml; winsys.ps1 for the parts only Windows can change)
    { id: "winset", name: "Windows settings", icon: "computer", tabs: [{ id: "wsound", name: "Sound", icon: "volume_up", page: "winsys", section: "sound", words: "audio volume speakers headphones microphone mixer mute" }, { id: "wdisplay", name: "Display", icon: "monitor", page: "winsys", section: "display", words: "screen monitor resolution refresh rate hz scale hdr brightness night light" }, { id: "wmotion", name: "Animations", icon: "animation", page: "winsys", section: "motion", words: "animation effects motion transparency speed" }, { id: "wpersonal", name: "Personalisation", icon: "palette", page: "winsys", section: "personal", words: "dark mode light mode theme colours accent title bars" }, { id: "wpower", name: "Power", icon: "power_settings_new", page: "winsys", section: "power", words: "sleep screen off power plan battery" }, { id: "winput", name: "Mouse & keyboard", icon: "mouse", page: "winsys", section: "input", words: "mouse pointer speed acceleration scroll keyboard repeat" }, { id: "wmore", name: "More", icon: "apps", page: "winsys", section: "more", words: "bluetooth network wifi apps update accounts time language privacy storage" }] },
    // the Aether shell (AGPL-3.0): its bar, island dock and dashboard (~/.config/caelestia/aether-bar.json)
    { id: "aether", name: "Aether shell", icon: "auto_awesome", tabs: [{ id: "aetherbar", name: "Bar", icon: "toolbar", page: "aetherbar" }, { id: "aetherdock", name: "Dock", icon: "dock_to_bottom", page: "aetherdock" }, { id: "aetherdash", name: "Dashboard", icon: "space_dashboard", page: "aetherdash" }] },
    // serpantinum (AGPL-3.0): its own settings window, whole, inside this one
    { id: "serp", name: "serpantinum", icon: "widgets", tabs: [{ id: "serp", name: "serpantinum", icon: "widgets", page: "serp" }] },
    // DarkShadowShell (MIT): its bar, desktop widgets and dock settings (~/.config/rice/bar.json, desktop.json)
    { id: "dss", name: "DarkShadowShell", icon: "dark_mode", tabs: [{ id: "dss", name: "Bar & island", icon: "dark_mode", page: "dss" }, { id: "dsswidgets", name: "Desktop widgets", icon: "widgets", page: "dsswidgets" }, { id: "dssdock", name: "Dock", icon: "dock_to_bottom", page: "dssdock" }, { id: "dsswm", name: "Windows & tiling", icon: "desktop_windows", page: "dsswm" }, { id: "dsskeys", name: "Keybinds", icon: "keyboard", page: "dsskeys" }, { id: "dssmon", name: "Monitors", icon: "monitor", page: "dssmon" }] },
    // AetherStore and your own code (moved in from the classic window): rices from anywhere, your QML pieces, Quickshell configs
    { id: "store", name: "Store", icon: "storefront", tabs: [{ id: "store", name: "AetherStore", icon: "storefront", page: "store" }, { id: "yours", name: "Your pieces", icon: "extension", page: "yours" }, { id: "configs", name: "Quickshell configs", icon: "folder_code", page: "configs" }] },
    { id: "more", name: "More", icon: "apps", tabs: [{ id: "more", name: "More", icon: "apps", page: "more" }] },
    { id: "about", name: "About", icon: "info", tabs: [{ id: "about", name: "About", icon: "info", page: "about" }] }
];

var presets = [
    { id: "aether", name: "Aether", colour: "#d0bcff", icon: "auto_awesome", blurb: "A piece of every shell, coloured by your wallpaper, Aether's own lock and pop-up",
      mix: { mixBar: "aether", mixLauncher: "dms", mixNotifs: "end4", mixOsd: "user:AetherPill", mixLock: "user:AetherLock", mixWallpaper: "caelestia", mixDock: "aether", mixDesktopWidgets: "off" }, also: { aetherColours: "scheme", splashStyle: "aether", splashEnabled: true, titleBars: "themed" }, scheme: "dynamic" },
    { id: "caelestia", name: "Caelestia", colour: "#9ecbff", icon: "bubble_chart", blurb: "Blobs, drawers and a slim side bar",
      mix: { mixBar: "caelestia", mixLauncher: "caelestia", mixNotifs: "caelestia", mixOsd: "caelestia", mixLock: "caelestia", mixWallpaper: "caelestia", mixDock: "off", mixDesktopWidgets: "off" } },
    { id: "end4", name: "end-4", colour: "#ffb4ab", icon: "view_quilt", blurb: "Material top bar, sidebars, overview",
      mix: { mixBar: "end4", mixLauncher: "end4", mixNotifs: "end4", mixOsd: "end4", mixLock: "caelestia", mixWallpaper: "caelestia", mixDock: "off", mixDesktopWidgets: "off" } },
    { id: "dms", name: "DankMaterial", colour: "#c39bff", icon: "space_dashboard", blurb: "Dank bar, dock, desktop widgets",
      mix: { mixBar: "dms", mixLauncher: "dms", mixNotifs: "dms", mixOsd: "dms", mixLock: "caelestia", mixWallpaper: "dms", mixDock: "dms", mixDesktopWidgets: "dms" } },
    { id: "noctalia", name: "Noctalia", colour: "#f7d774", icon: "nights_stay", blurb: "Warm and minimal, lots of widgets",
      mix: { mixBar: "noctalia", mixLauncher: "noctalia", mixNotifs: "noctalia", mixOsd: "noctalia", mixLock: "caelestia", mixWallpaper: "noctalia", mixDock: "noctalia", mixDesktopWidgets: "noctalia" } },
    { id: "zenith", name: "Zenith", colour: "#7ee0c3", icon: "blur_circular", blurb: "A dynamic island and focus tools",
      mix: { mixBar: "zenith", mixLauncher: "zenith", mixNotifs: "zenith", mixOsd: "zenith", mixLock: "caelestia", mixWallpaper: "caelestia", mixDock: "off", mixDesktopWidgets: "off" } },
    { id: "ryoku", name: "Ryoku", colour: "#e86a6a", icon: "landscape", blurb: "A whole desktop: top bar, Stage, dock, sidebar",
      mix: { mixBar: "ryoku", mixLauncher: "ryoku", mixNotifs: "ryoku", mixOsd: "ryoku", mixLock: "ryoku", mixWallpaper: "ryoku", mixDock: "ryoku", mixDesktopWidgets: "ryoku" } },
    { id: "serp", name: "serpantinum", colour: "#b8a4ff", icon: "widgets", blurb: "A widget bar with floating panels and serp's guide",
      mix: { mixBar: "serp", mixLauncher: "serp", mixNotifs: "serp", mixOsd: "serp", mixLock: "caelestia", mixWallpaper: "caelestia", mixDock: "off", mixDesktopWidgets: "off" } },
    { id: "dss", name: "DarkShadowShell", colour: "#9fb4ff", icon: "dark_mode", blurb: "A dynamic island bar with DarkShadowShell's menus, desktop widgets and dock",
      mix: { mixBar: "dss", mixLauncher: "dss", mixNotifs: "dss", mixOsd: "dss", mixLock: "caelestia", mixWallpaper: "caelestia", mixDock: "dss", mixDesktopWidgets: "dss" } }
];

// every look, the Linux distros last: a distro look takes the whole desktop (WinSettings.distro), the others are mixes
var looks = presets.concat(Distros.distros.map(function (d) {
    return { id: d.id, name: d.name, colour: d.accent, icon: "computer", blurb: d.blurb, distro: d.id, mix: {} };
}));

// s = WinSettings. A distro look is on while that distro runs; a mix look only while no distro covers it.
function lookActive(p, s) {
    if (p.distro)
        return s.distro === p.distro;
    return !s.distroMode && Object.keys(p.mix).every(function (k) { return s[k] === p.mix[k]; });
}

function activeLook(s) {
    for (var i = 0; i < looks.length; i++)
        if (lookActive(looks[i], s))
            return looks[i];
    return null;
}

// the parts Mix & match lists, in rail order
var mixParts = ["bar", "launcher", "notifs", "osd", "lock", "wallpaper", "dock", "widgets", "titlebars"];

function shell(id) {
    id = String(id);
    if (id.indexOf("config:") === 0)
        return { id: id, name: id.slice(7), colour: "#9ECAFF", ported: true, blurb: "Borrowed from the rice " + id.slice(7) };
    if (id.indexOf("user:") === 0)
        return { id: id, name: id.slice(5) + " (yours)", colour: "#D0BCFF", ported: true, blurb: "Your own file" };
    if (id === "off")
        return { id: "off", name: "Off", colour: "#8a8f98", ported: true, blurb: "Not shown" };
    for (var i = 0; i < shells.length; i++)
        if (shells[i].id === id)
            return shells[i];
    for (var k in pieces) {
        var ch = pieces[k].choices || [];
        for (var j = 0; j < ch.length; j++)
            if (ch[j].id === id)
                return ch[j];
    }
    return { id: id, name: id, colour: "#8a8f98", ported: false, blurb: "" };
}

// the choices for one part: its own list, or every shell + Off + your files
// rices: other Quickshell rices that can lend this part (services/GuestHost.qml; only pop-up parts)
var borrowable = { launcher: true, notifs: true, osd: true, lock: true };
function pickerModel(piece, userNames, rices) {
    if (!piece || !piece.mix)
        return [];
    if (piece.choices)
        return piece.choices.map(function (c) { return { id: c.id, name: c.name, colour: c.colour, blurb: c.blurb, offered: true }; });
    var out = shells.map(function (s) {
        return { id: s.id, name: s.name, colour: s.colour, blurb: s.blurb, offered: s.ported && piece.from.indexOf(s.id) >= 0 };
    });
    out.push({ id: "off", name: "Off", colour: "#8a8f98", blurb: "Not shown", offered: true });
    (userNames || []).forEach(function (n) {
        out.push({ id: "user:" + n, name: n, colour: "#D0BCFF", blurb: "Yours · user/" + piece.user + "/" + n + ".qml", offered: true });
    });
    if (borrowable[mixPartOf(piece)])
        (rices || []).forEach(function (n) {
            out.push({ id: "config:" + n, name: n, colour: "#9ECAFF", blurb: "Borrowed · runs the rice " + n + " hidden and shows only its " + piece.name.toLowerCase(), offered: true });
        });
    return out;
}

// every tab as one flat list, for search and IPC: { group, groupIdx, tab, tabIdx, name, words }
function flatTabs() {
    var out = [];
    groups.forEach(function (g, gi) {
        g.tabs.forEach(function (t, ti) {
            var p = t.piece ? pieces[t.piece] : null;
            out.push({ group: g.id, groupIdx: gi, tab: t.id, tabIdx: ti, name: t.name, groupName: g.name,
                       words: (g.name + " " + t.name + " " + (p ? p.desc : "")).toLowerCase() });
        });
    });
    return out;
}

// "lockScreenBlur" -> "Lock screen blur"
function human(key) {
    var s = String(key).replace(/[_-]+/g, " ").replace(/([a-z0-9])([A-Z])/g, "$1 $2").toLowerCase();
    return s.charAt(0).toUpperCase() + s.slice(1);
}

// shell and look logos in logos/, each project's own mark (Aether's icon by fora, DarkShadowShell's assets/icon.png,
// Debian's from Papirus, GPL-3.0). Ids with no file (zenith, off, your files) fall back to their Material icon.
var logos = { aether: "aether.jpg", caelestia: "caelestia.svg", noctalia: "noctalia.svg", dms: "dms.svg", end4: "end4.svg",
    ryoku: "ryoku.png", debian: "debian.svg", serp: "serp.svg", dss: "dss.png" };

function logoFile(id) {
    return logos[String(id)] || "";
}
// logos drawn in black, shown on a light tile
var darkLogos = { caelestia: true, serp: true };

// card headers in headers/: each shell's own README / site screenshot (credited in NOTICE.md), Aether's banner
var headers = { aether: "aether.jpg", caelestia: "caelestia.jpg", noctalia: "noctalia.jpg", dms: "dms.jpg", end4: "end4.jpg",
    ryoku: "ryoku.jpg", serp: "serp.jpg", dss: "dss.jpg", zenith: "zenith.jpg" };

function headerFile(id) {
    return headers[String(id)] || "";
}

// "mixLauncher" -> "launcher" (the pieces key of a piece)
function mixPartOf(piece) {
    for (var k in pieces)
        if (pieces[k] === piece)
            return k;
    return "";
}
