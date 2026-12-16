.pragma library

// The rice file's vocabulary. One place that says what a key is, what it does in plain English, and (for the
// ones with a fixed set of answers) what the answers are. RiceFile.qml validates against this, RicePage draws it
// as the list you pick from, and docs/RICING.md is written from the same words.
//
// sections (the first word before the dot decides where a key goes):
//   bar.*  dock.*  dash.*        ~/.config/caelestia/aether-bar.json   (the Aether bar you see by default)
//   windows.*                    ~/.config/caelestia/windows.json       (which shell draws what, window options)
//   caelestia.<part>.<option>    ~/.config/caelestia/<part>.json        (Caelestia's own options)
//   colours.scheme / .flavour    the colour scheme (caelestia scheme set)
//
// values = the only answers allowed (strict). hint = examples, anything allowed. No def: "capture" writes the
// current value, so the file always describes the desktop you actually have.

var shells = "aether, caelestia, noctalia, dms, zenith, end4, ryoku, serp, dss, off";
// the same shells as a list to click: "picks" are suggestions, not a rule - a mix key also takes "user:<Name>" (a
// piece you built) and, for desktop widgets, a comma list, so RiceFile does not validate against them
var shellPicks = ["aether", "caelestia", "noctalia", "dms", "zenith", "end4", "ryoku", "serp", "dss", "off"];

var groups = [
    {
        name: "Wallpaper",
        sub: "pictures and videos - one for each surface if you like",
        keys: [
            { k: "wall.folder", about: "the folder the picker reads: every picture and video in it, and in its subfolders" },
            { k: "wall.desktop", about: "the wallpaper behind everything: a picture, or a video for a live wallpaper" },
            { k: "wall.launcher", about: "the wallpaper while the launcher is open (empty = the desktop's own)" },
            { k: "wall.lock", about: "the lock screen's wallpaper (empty = the desktop's own)" }
        ]
    },
    {
        name: "The bar you see",
        sub: "aether-bar.json - the Aether bar (default look)",
        keys: [
            { k: "bar.style", about: "floating rail, full-width bar, one island per zone, a notch, no background, or a Hyprland Waybar",
              values: ["floating", "full", "islands", "notch", "minimal", "hypr"] },
            { k: "bar.position", about: "which screen edge the bar sits on", values: ["top", "left", "right"] },
            { k: "bar.barHeight", about: "how tall the bar is, in pixels" },
            { k: "bar.barOpacity", about: "how solid its background is: 0.4 see-through to 1 solid" },
            { k: "bar.gap", about: "space between the floating bar and the screen edge, in pixels" },
            { k: "bar.radius", about: "corner roundness of the bar, in pixels" },
            { k: "bar.reserve", about: "keep windows from sliding under the bar" },
            { k: "bar.autoHide", about: "hide the bar until the pointer touches its edge" },
            { k: "bar.barMenu", about: "right-clicking the bar opens a menu (task manager, screenshot, reload)" },
            { k: "bar.islandEach", about: "island style: every widget its own pill instead of one per zone" },
            { k: "bar.islandGap", about: "island style: space between the pills, in pixels" },
            { k: "bar.notchColor", about: "notch style: black, the bar's colour, or the accent", values: ["black", "bar", "accent"] },
            { k: "bar.notchBanner", about: "notch style: new notifications drop out of the notch" },
            { k: "bar.rail", about: "a second bar down the left or right edge (apps, forecast, stats)" },
            { k: "bar.railRight", about: "put that rail on the right edge" },
            { k: "bar.railWidth", about: "how wide the rail is, in pixels" },
            { k: "bar.railStyle", about: "the rail's own shape, or any bar style",
              values: ["black", "floating", "full", "islands", "notch", "minimal"] },
            { k: "bar.clock24h", about: "24-hour clock (off = 12-hour)" },
            { k: "bar.clockDate", about: "show the date next to the time" },
            { k: "bar.start", about: "widgets at the bar's start, in order, comma separated (clock, music, tray, volume, network, notifs, power, sysmon)" },
            { k: "bar.center", about: "widgets in the middle, comma separated" },
            { k: "bar.end", about: "widgets at the bar's end, in order, comma separated" },
            { k: "bar.workspaces", about: "how many workspace dots to show at least" },
            { k: "bar.wsNumbers", about: "workspace numbers instead of dots" },
            { k: "bar.trayCompact", about: "show only a tray arrow; the icons open in a small panel" },
            { k: "bar.frost", about: "a frosted bar: the wallpaper blurred through it" },
            { k: "bar.frostBlur", about: "how blurred, 0 to 1" },
            { k: "bar.barGlow", about: "a soft accent glow round the bar's outline" },
            { k: "bar.logoColor", about: "the Aether logo in its own colours" },
            { k: "bar.barMotion", about: "livelier motion: a pill follows the pointer, panels spring out" },
            { k: "bar.barPopouts", about: "hovering a widget slides its panel out of the bar" },
            { k: "bar.barDash", about: "hovering the middle of the bar slides out a dashboard" },
            { k: "bar.barDashParts", about: "its parts: profile, usage, lyrics, audio, terminal, and nova (NovaAPO next to the sound, if you have it)" },
            { k: "bar.resetVolume", about: "what its Reset volumes button sets the main volume to" }
        ]
    },
    {
        name: "The dock",
        sub: "aether-bar.json - the Aether dock",
        keys: [
            { k: "dock.dock", about: "a dock of your apps along an edge" },
            { k: "dock.dockPos", about: "which edge", values: ["bottom", "left"] },
            { k: "dock.dockIcon", about: "icon size in the dock, in pixels" },
            { k: "dock.dockMagnify", about: "icons grow under the pointer" },
            { k: "dock.dockRunning", about: "show apps that are running even when unpinned" },
            { k: "dock.dockKeep", about: "keep the dock out instead of hiding it until the edge is touched" },
            { k: "dock.dockHere", about: "the dock stays on the workspace you are on" },
            { k: "dock.dockApps", about: "pinned apps, comma separated (app ids, e.g. aetherstudio, firefox)" }
        ]
    },
    {
        name: "Which shell draws what",
        sub: "windows.json - mix and match",
        keys: [
            { k: "windows.mixBar", about: "which shell draws the bar", picks: shellPicks },
            { k: "windows.mixLauncher", about: "which launcher your launcher key opens", picks: shellPicks },
            { k: "windows.mixNotifs", about: "which shell draws notification pop-ups", picks: shellPicks },
            { k: "windows.mixOsd", about: "which shell draws the volume / brightness pop-up", picks: shellPicks },
            { k: "windows.mixLock", about: "which shell draws the lock screen", picks: shellPicks },
            { k: "windows.mixWallpaper", about: "which shell draws the wallpaper and desktop clock", picks: shellPicks },
            { k: "windows.mixDock", about: "which shell draws the dock", picks: shellPicks },
            { k: "windows.mixDesktopWidgets", about: "which shell draws desktop widgets (Other... takes a comma list)", picks: shellPicks },
            { k: "windows.titleBars", about: "how Windows title bars are drawn",
              values: ["system", "themed", "strip", "discord", "kde", "dms", "adwaita"] },
            { k: "windows.glass", about: "Apple-style Liquid Glass on Aether's own panels", values: ["off", "liquid"] },
            { k: "windows.barColour", about: "the Caelestia bar and frame colour: #rrggbb, or \"\" for the scheme's" },
            { k: "windows.aetherColours", about: "Aether's own windows: the Aether purple, or your colour scheme",
              values: ["aether", "scheme"] },
            { k: "windows.nexusOpacity", about: "how solid Aether Settings' own background is, 0.2 to 1" },
            { k: "windows.nexusBackdrop", about: "its blur style",
              values: ["blur", "acrylic", "mica", "tabbed", "none"] },
            { k: "windows.lockStyle", about: "the lock screen: this shell's, or Windows' own",
              values: ["caelestia", "windows"] },
            { k: "windows.lockBlur", about: "blur of the desktop behind the lock screen, 0 to 1" },
            { k: "windows.lockFace", about: "the clock on AetherLock",
              values: ["plain", "flip", "vintage", "vertical", "mac", "tall", "pixel", "cyber", "terminal"] },
            { k: "windows.lockFacePlace", about: "where that clock sits", values: ["top", "center", "left", "right"] },
            { k: "windows.lockFaceSize", about: "how big that clock is, 0.5 to 1.6" },
            { k: "windows.pickerStyle", about: "the wallpaper picker (Super+W): thumbnails, Caelestia's, or a strip",
              values: ["aether", "caelestia", "strip"] },
            { k: "windows.distro", about: "a whole Linux desktop instead of a mix: debian, mint, fedora ... (\"\" = off)" }
        ]
    },
    {
        name: "Colours",
        sub: "caelestia scheme set",
        keys: [
            { k: "colours.scheme", about: "your colour scheme",
              values: ["aether", "caelestia", "catppuccin", "darkgreen", "dracula", "everblush", "everforest", "gruvbox",
                       "nord", "oldworld", "onedark", "rosepine", "shadotheme", "solarized", "tokyonight", "dynamic"] },
            { k: "colours.flavour", about: "the flavour of that scheme (catppuccin: frappe, latte, macchiato, mocha; gruvbox: hard, medium, soft; rosepine: dawn, main, moon)" }
        ]
    },
    {
        name: "Caelestia's own options",
        sub: "~/ .config/caelestia/*.json - used when Caelestia draws that part",
        keys: [
            { k: "caelestia.appearance.font.scale", about: "text size everywhere in Caelestia's parts: 1 normal, 1.2 bigger" },
            { k: "caelestia.appearance.rounding.scale", about: "corner roundness everywhere" },
            { k: "caelestia.appearance.spacing.scale", about: "space between things" },
            { k: "caelestia.appearance.padding.scale", about: "padding inside panels" },
            { k: "caelestia.bar.persistent", about: "Caelestia's bar always on screen (off = shows on hover)" },
            { k: "caelestia.bar.showOnHover", about: "Caelestia's bar appears when the pointer touches its edge" }
        ]
    }
];

// "Rice on a plate": whole files you can drop in and then change one line at a time. Every line is a rice key,
// so nothing here needs the Settings window.
var templates = [
    {
        id: "minimal",
        name: "Minimal",
        about: "A slim floating bar with the clock and four controls. No dock, no notch, nothing else on screen.",
        body: [
            "# Minimal - a slim floating bar, nothing else.",
            "",
            "windows.mixBar = aether",
            "windows.titleBars = system",
            "",
            "bar.style = floating",
            "bar.barHeight = 30",
            "bar.barOpacity = 1",
            "bar.gap = 6",
            "bar.radius = 10",
            "bar.start = ",
            "bar.center = clock",
            "bar.end = tray, volume, network, power",
            "bar.rail = false",
            "bar.autoHide = false",
            "bar.reserve = true",
            "",
            "dock.dock = false"
        ].join("\n")
    },
    {
        id: "gruvbox",
        name: "Gruvbox",
        about: "The classic ricing starter: a full-width flat bar, square corners, warm gruvbox colours.",
        body: [
            "# Gruvbox - full width, square, warm.",
            "",
            "colours.scheme = gruvbox",
            "colours.flavour = hard",
            "windows.aetherColours = scheme",
            "windows.mixBar = aether",
            "",
            "bar.style = full",
            "bar.barHeight = 26",
            "bar.barOpacity = 1",
            "bar.gap = 0",
            "bar.radius = 0",
            "bar.reserve = true",
            "bar.center = clock",
            "bar.end = music, sysmon, tray, volume, network, notifs, power",
            "bar.islandEach = false",
            "bar.rail = false",
            "",
            "dock.dock = false"
        ].join("\n")
    },
    {
        id: "catppuccin",
        name: "Catppuccin islands",
        about: "Floating pills for each part of the bar in catppuccin mocha, with room around them.",
        body: [
            "# Catppuccin islands - floating pills, mocha colours.",
            "",
            "colours.scheme = catppuccin",
            "colours.flavour = mocha",
            "windows.aetherColours = scheme",
            "windows.mixBar = aether",
            "",
            "bar.style = islands",
            "bar.barHeight = 34",
            "bar.barOpacity = 0.85",
            "bar.gap = 8",
            "bar.radius = 16",
            "bar.islandEach = true",
            "bar.islandGap = 8",
            "bar.start = ",
            "bar.center = clock",
            "bar.end = tray, volume, notifs, power",
            "",
            "dock.dock = true",
            "dock.dockPos = bottom",
            "dock.dockIcon = 44",
            "dock.dockMagnify = true"
        ].join("\n")
    },
    {
        id: "glass",
        name: "Frosted glass",
        about: "Liquid Glass on Aether's own panels and a clear, round bar over the wallpaper.",
        body: [
            "# Frosted glass - clear bar, Liquid Glass panels.",
            "",
            "windows.glass = liquid",
            "windows.aetherColours = scheme",
            "windows.mixBar = aether",
            "",
            "bar.style = floating",
            "bar.barHeight = 38",
            "bar.barOpacity = 0.45",
            "bar.radius = 24",
            "bar.gap = 10",
            "bar.islandEach = false",
            "bar.center = clock",
            "bar.end = music, tray, volume, notifs, power",
            "",
            "dock.dock = true",
            "dock.dockPos = bottom",
            "dock.dockIcon = 40"
        ].join("\n")
    }
];

// ---- how the page draws a key: a dropdown, a switch, a slider, a colour, or chips you drag around
// A number's range: [smallest, largest, step, unit]. Anything not listed gets 0..100.
var numbers = {
    "bar.barHeight": [20, 80, 1, "px"],
    "bar.barOpacity": [0.3, 1, 0.01, ""],
    "bar.frostBlur": [0, 1, 0.05, ""],
    "bar.resetVolume": [10, 100, 5, " %"],
    "bar.gap": [0, 40, 1, "px"],
    "bar.radius": [0, 40, 1, "px"],
    "bar.islandGap": [0, 30, 1, "px"],
    "bar.railWidth": [36, 90, 1, "px"],
    "bar.workspaces": [1, 12, 1, ""],
    "dock.dockIcon": [24, 80, 1, "px"],
    "windows.nexusOpacity": [0.2, 1, 0.01, ""],
    "windows.lockBlur": [0, 1, 0.01, ""],
    "windows.lockFaceSize": [0.5, 1.6, 0.05, "x"],
    "caelestia.appearance.font.scale": [0.7, 1.6, 0.01, "x"],
    "caelestia.appearance.rounding.scale": [0, 2, 0.05, "x"],
    "caelestia.appearance.spacing.scale": [0.5, 2, 0.05, "x"],
    "caelestia.appearance.padding.scale": [0.5, 2, 0.05, "x"]
};

// the three zones of the bar, drawn as chips you drag between
var widgetZones = ["bar.start", "bar.center", "bar.end"];

// every widget the Aether bar can hold (modules/aetherbar/AetherWidgets.js), for the palette
var widgets = [
    { id: "logo", name: "Aether logo", icon: "auto_awesome" },
    { id: "workspaces", name: "Workspaces", icon: "grid_view" },
    { id: "clock", name: "Clock", icon: "schedule" },
    { id: "music", name: "Now playing", icon: "music_note" },
    { id: "sysmon", name: "System monitor", icon: "memory" },
    { id: "tray", name: "Tray", icon: "more_horiz" },
    { id: "volume", name: "Volume", icon: "volume_up" },
    { id: "network", name: "Network", icon: "wifi" },
    { id: "battery", name: "Battery", icon: "battery_full" },
    { id: "notifs", name: "Notifications", icon: "notifications" },
    { id: "power", name: "Power", icon: "power_settings_new" },
    { id: "window", name: "Active window", icon: "web_asset" },
    { id: "weather", name: "Weather", icon: "partly_cloudy_day" },
    { id: "media", name: "Media buttons", icon: "skip_next" },
    { id: "date", name: "Date", icon: "calendar_today" },
    { id: "keyboard", name: "Keyboard layout", icon: "keyboard" },
    { id: "spacer", name: "Divider", icon: "more_vert" },
    { id: "desktops", name: "Named desktop", icon: "desktop_windows" },
    { id: "rings", name: "System rings", icon: "donut_large" },
    { id: "island", name: "Island chip", icon: "radio_button_checked" },
    { id: "datetime", name: "Date and time", icon: "event" },
    { id: "notch", name: "Notch", icon: "crop_16_9" },
    { id: "apps", name: "Apps panel", icon: "apps" },
    { id: "forecast", name: "Weather panel", icon: "partly_cloudy_day" },
    { id: "stats", name: "System panel", icon: "monitoring" },
    { id: "today", name: "Today panel", icon: "calendar_month" },
    { id: "cpu", name: "CPU", icon: "settings" },
    { id: "bluetooth", name: "Bluetooth", icon: "bluetooth" },
    { id: "layout", name: "Layout button", icon: "view_column_2" },
    { id: "openapps", name: "Open apps", icon: "apps" },
    { id: "powermode", name: "Power mode", icon: "balance" }
];

// A slider's range, for the keys nobody wrote a range for (there are 500 of them, most never in riceKeys):
// scaled to the value the option has now, so a 1500 ms timeout slides in milliseconds and a 0.42 opacity slides
// in hundredths. `cur` is the current value.
function range(k, cur) {
    if (numbers[k])
        return numbers[k];
    const v = typeof cur === "number" && isFinite(cur) ? cur : 0;
    if (v > 0 && v <= 1)
        return [0, 1, 0.01, ""];
    if (v <= 10)
        return [0, 20, 1, ""];
    if (v <= 100)
        return [0, 200, 1, ""];
    const top = Math.ceil((v * 2) / 100) * 100;
    return [0, top, 10, ""];
}

function widgetName(id) {
    for (var i = 0; i < widgets.length; i++)
        if (widgets[i].id === id)
            return widgets[i].name;
    // another shell's widget ("dms:CpuMonitor") or yours ("user:Profile")
    var m = /^(dms|noctalia|zenith|end4|user):(.+)$/.exec(String(id));
    return m ? m[2].replace(/([a-z0-9])([A-Z])/g, "$1 $2") + (m[1] === "user" ? "" : " (" + m[1] + ")") : id;
}

function widgetIcon(id) {
    for (var i = 0; i < widgets.length; i++)
        if (widgets[i].id === id)
            return widgets[i].icon;
    return "widgets";
}

// what control to draw for a key, given the value it has now
function kindOf(k, cur) {
    if (widgetZones.indexOf(k) >= 0)
        return "widgets";
    if (Array.isArray(cur))
        return "list";
    if (/Colour$/.test(k))
        return "colour";
    var e = find(k);
    if (e && e.values)
        return "enum";
    if (e && e.picks)
        return "pick";
    if (typeof cur === "number")
        return "number";
    if (typeof cur === "boolean")
        return "bool";
    return "text";
}

// the words above one key, by key ("bar.style") - used by the page
function find(k) {
    for (var i = 0; i < groups.length; i++)
        for (var j = 0; j < groups[i].keys.length; j++)
            if (groups[i].keys[j].k === k)
                return groups[i].keys[j];
    return null;
}
