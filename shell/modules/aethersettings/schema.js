// Labelled settings for the keys worth naming, so they read as real options instead of raw JSON.
// SchemaRows.qml renders them:
//   kind "bool"   -> ToggleRow      (true/false)
//   kind "enum"   -> SegRow         (options: [{value, label}])
//   kind "number" -> SliderRow      (from, to, step, decimals, unit)
//
// store decides which file a row reads and writes:
//   "aether"      (default)  windows.json, through WinSettings.keyValue/setKey
//   "caelestiaBar"           ~/.config/caelestia/bar.json, through services/BarFiles.qml
//   "riceBar"                ~/.config/rice/bar.json (DarkShadowShell), same store
// Dotted keys ("scrollActions.volume") reach into nested objects. Only keys that already exist in a file belong
// here: the stores refuse to invent one, so a stale row can never add junk to someone else's config.

var groups = [
    {
        page: "bar",
        name: "Your bar, whichever shell draws it",
        sub: "One row for a thing every bar has. It writes into that bar's own file, so you set it once and whatever you run follows.",
        // no per-shell picking: every target below gets the same value
        items: [
            {
                kind: "number",
                label: "Height",
                desc: "Thickness of the bar in Aether's shell and in DarkShadowShell",
                from: 24,
                to: 64,
                step: 1,
                decimals: 0,
                unit: " px",
                targets: [
                    { store: "aetherBar", key: "barHeight" },
                    { store: "riceBar", key: "height" }
                ]
            },
            {
                kind: "number",
                label: "Opacity",
                desc: "How solid the bar is over the wallpaper, in both",
                from: 0.2,
                to: 1,
                step: 0.02,
                decimals: 2,
                targets: [
                    { store: "aetherBar", key: "barOpacity" },
                    { store: "riceBar", key: "opacity" }
                ]
            },
            {
                kind: "number",
                label: "Workspaces shown",
                desc: "How many the bar lists, in both",
                from: 1,
                to: 10,
                step: 1,
                decimals: 0,
                targets: [
                    { store: "aetherBar", key: "workspaces" },
                    { store: "riceBar", key: "workspaces" },
                    { store: "caelestiaBar", key: "workspaces.shown" }
                ]
            },
            {
                kind: "bool",
                label: "Hide the bar when not in use",
                desc: "It slides away and comes back at the edge - Caelestia's and DarkShadowShell's bars both follow",
                targets: [
                    { store: "caelestiaBar", key: "persistent", negate: true },
                    { store: "riceBar", key: "autohide" }
                ]
            }
        ]
    },
    {
        store: "aether",
        page: "windows",
        name: "Aether's own options",
        sub: "The ones worth a name. Everything else is still in the files below, unchanged.",
        items: [
            {
                key: "hideTaskbar",
                kind: "bool",
                label: "Hide the Windows taskbar",
                desc: "Aether's bar takes over; Windows' own slides in at the edge"
            },
            {
                key: "titlebarMode",
                kind: "enum",
                label: "Linux title bars on apps",
                desc: "Replaces the plain Windows caption with a GNOME-style headerbar. Apps with their own bar (browsers, Discord, games) are never touched",
                options: [
                    { value: "list", label: "Listed apps" },
                    { value: "all", label: "Every app" },
                    { value: "off", label: "Off" }
                ]
            },
            {
                key: "titlebarStyle",
                kind: "enum",
                label: "Title bar look",
                desc: "Follow the active shell's colours, or always GNOME's dark Adwaita",
                options: [
                    { value: "shell", label: "Match the shell" },
                    { value: "adwaita", label: "Adwaita" }
                ]
            },
            {
                key: "notifScreens",
                kind: "enum",
                label: "Notifications show on",
                desc: "Where pop-ups land when something pings you",
                options: [
                    { value: "active", label: "Focused screen" },
                    { value: "all", label: "Every screen" },
                    { value: "primary", label: "Main screen" }
                ]
            },
            {
                key: "nexusOpacity",
                kind: "number",
                label: "Settings window opacity",
                desc: "How solid Aether's settings window is over your desktop",
                from: 0.3,
                to: 1,
                step: 0.02,
                decimals: 2
            },
            {
                key: "nexusTopmost",
                kind: "bool",
                label: "Keep settings on top",
                desc: "Stays above other windows while you tweak things"
            },
            {
                key: "lockOnStart",
                kind: "bool",
                label: "Lock when Aether starts",
                desc: "Ask for your PIN on the lock screen after a restart"
            },
            {
                key: "lockBlur",
                kind: "number",
                label: "Lock screen blur",
                desc: "How soft the wallpaper behind the lock screen is",
                from: 0,
                to: 1,
                step: 0.05,
                decimals: 2
            },
            {
                key: "lockLiveOthers",
                kind: "bool",
                label: "Show other screens on the lock screen",
                desc: "The lock screen also covers the other monitors, not just the one you locked"
            },
            {
                key: "lockLiveDim",
                kind: "number",
                label: "Lock screen dim",
                desc: "Darkening over the wallpaper while locked",
                from: 0,
                to: 1,
                step: 0.05,
                decimals: 2
            }
        ]
    },
    {
        store: "caelestiaBar",
        page: "bar",
        name: "Caelestia's bar",
        sub: "Its own bar.json. Written the way Caelestia writes it: every other key in the file is left alone.",
        items: [
            {
                key: "persistent",
                kind: "bool",
                label: "Always visible",
                desc: "Off: the bar hides and comes back when you point at the edge"
            },
            {
                key: "showOnHover",
                kind: "bool",
                label: "Show on hover",
                desc: "A hidden bar reveals itself when the cursor reaches its edge"
            },
            {
                key: "dragThreshold",
                kind: "number",
                label: "Scroll drag threshold",
                desc: "How far the cursor must travel before a drag on the bar counts",
                from: 0,
                to: 60,
                step: 1,
                decimals: 0,
                unit: " px"
            },
            {
                key: "scrollActions.workspaces",
                kind: "bool",
                label: "Scroll switches workspaces",
                desc: "Wheel over the bar cycles workspaces"
            },
            {
                key: "scrollActions.volume",
                kind: "bool",
                label: "Scroll changes volume",
                desc: "Wheel over the bar turns the volume"
            },
            {
                key: "scrollActions.brightness",
                kind: "bool",
                label: "Scroll changes brightness",
                desc: "Wheel over the bar dims or brightens the screen"
            },
            {
                key: "popouts.activeWindow",
                kind: "bool",
                label: "Window title popout",
                desc: "Clicking the title opens the window's details"
            },
            {
                key: "popouts.tray",
                kind: "bool",
                label: "Tray popout",
                desc: "Clicking the tray opens it as a panel"
            },
            {
                key: "popouts.statusIcons",
                kind: "bool",
                label: "Status icon popout",
                desc: "Clicking volume, network or battery opens the quick panel"
            }
        ]
    },
    {
        store: "riceBar",
        page: "bar",
        name: "DarkShadowShell's bar",
        sub: "Its rice/bar.json. Colours, layout lists and the island's own keys stay as they are in the file.",
        items: [
            {
                key: "enabled",
                kind: "bool",
                label: "Show the bar",
                desc: "Off leaves the desktop without one"
            },
            {
                key: "position",
                kind: "enum",
                label: "Edge",
                desc: "Which edge it sits on - left and right turn it into a vertical bar",
                options: [
                    { value: "top", label: "Top" },
                    { value: "bottom", label: "Bottom" },
                    { value: "left", label: "Left" },
                    { value: "right", label: "Right" }
                ]
            },
            {
                key: "height",
                kind: "number",
                label: "Height",
                desc: "Thickness of the bar (its width when it is vertical)",
                from: 24,
                to: 64,
                step: 1,
                decimals: 0,
                unit: " px"
            },
            {
                key: "opacity",
                kind: "number",
                label: "Opacity",
                desc: "How solid the bar is over the wallpaper",
                from: 0.2,
                to: 1,
                step: 0.02,
                decimals: 2
            },
            {
                key: "workspaces",
                kind: "number",
                label: "Workspaces shown",
                desc: "How many of them the bar lists",
                from: 1,
                to: 10,
                step: 1,
                decimals: 0
            },
            {
                key: "autohide",
                kind: "bool",
                label: "Auto-hide",
                desc: "Slides away until you point at the edge"
            },
            {
                key: "shadow",
                kind: "bool",
                label: "Shadow",
                desc: "A soft drop shadow under the bar"
            },
            {
                key: "seconds",
                kind: "bool",
                label: "Clock shows seconds",
                desc: "Adds seconds to the time in the bar"
            },
            {
                key: "tray_size",
                kind: "number",
                label: "Tray icon size",
                desc: "Size of the small tray icons",
                from: 12,
                to: 28,
                step: 1,
                decimals: 0,
                unit: " px"
            },
            {
                key: "island_dynamic",
                kind: "bool",
                label: "Island widens when needed",
                desc: "The middle island grows for media, notifications and volume"
            },
            {
                key: "island_hover",
                kind: "bool",
                label: "Island opens on hover",
                desc: "Pointing at it is enough to open it"
            },
            {
                key: "island_ws",
                kind: "bool",
                label: "Island shows workspaces",
                desc: "Workspace dots inside the island"
            },
            {
                key: "island_notifs",
                kind: "bool",
                label: "Island shows notifications",
                desc: "A ping appears in the island instead of a corner pop-up"
            },
            {
                key: "island_date",
                kind: "bool",
                label: "Island shows the date",
                desc: "The date sits next to the time"
            },
            {
                key: "island_weather",
                kind: "bool",
                label: "Island shows the weather",
                desc: "Current conditions in the island"
            },
            {
                key: "island_charge",
                kind: "bool",
                label: "Island shows charging",
                desc: "A charging indicator while the machine is plugged in"
            }
        ]
    }
];
