//@ pragma Env QS_CRASHREPORT_URL=https://github.com/caelestia-dots/shell/issues/new?template=crash.yml
//@ pragma DefaultEnv QS_NO_RELOAD_POPUP=1
// QS_DROP_EXPENSIVE_FONTS=1 removed: quickshell-windows ignores DropExpensiveFonts and warned about it
// on every launch (launch.cpp). It changed nothing on this port.
//@ pragma DefaultEnv QSG_RENDER_LOOP=threaded
//@ pragma DefaultEnv QT_QUICK_FLICKABLE_WHEEL_DECELERATION=10000

import QtQuick
import Quickshell
import Caelestia.Config
import qs.services
import qs.modules.areapicker
import qs.modules.aetherpicker
import qs.modules.launcher   // LauncherPicker: Caelestia's launcher wallpaper gallery in a window of its own (whole-distro looks)
import qs.modules.snip       // SnipTool: region screenshot for Windows (Pictures\Aether Snips + clipboard)
import qs.modules.background
import qs.modules.drawers
import qs.modules.lock
import qs.modules.switcher
import qs.modules.waybar
import qs.modules.splash
import qs.modules.welcome
import qs.modules.nexus
import qs.modules.aethersettings as AS
import qs.modules.captions
import qs.modules.userpanel   // your own panels (~/.config/caelestia/user/panels)
import qs.modules.aetherbar   // the Aether shell's own bar, island dock and dashboard (Mix & match > "Aether")
import qs.modules.radial      // the radial menu (Ctrl+Alt+Space, opt-in; reads Kando menus too)
import qs.modules.aether      // Aether style parts (AetherCard, AetherWavy, AetherBlobs, AetherLogo) - your files can use them
import qs.shims      // Windows stand-ins the ported shells use (IdleMonitor ...)
import qs.dms        // the same for DMS
import qs.end4       // and end-4
import qs.noctalia   // only so the QML scanner finds Noctalia's folders; nothing of it is compiled until Mix & match uses it
import qs.daemons

ShellRoot {
    id: root

    settings.watchFiles: true

    Component.onCompleted: {
        // Force certain singletons to load on shell init instead of lazily
        Notifs;
        WinSettings;
        LinuxCompat; // Windows: the ported shells' wl-copy, xdg-open, wpctl... answered here
        GuestHost; // Windows: runs a rice that lends parts (Mix & match "config:<name>") as a hidden second instance
        RyokuHost; // Windows: runs Ryoku (its own Quickshell instance) while Mix & match picks it
        ConfigParts;
        RiceFile; // one file for the whole look (rice.conf): read + applied here so a rice is on at startup
        UserExt; // your own widgets, panels and launcher commands (~/.config/caelestia/user)
        BarLayout; // the one merged bar layout: loaded here so it is authoritative even if Settings is never opened
        HyprConf;
        Recorder; // Windows: ffmpeg screen recording; loaded here so `qs ipc call recorder` works from a keybind
        Players;
        Brightness;
        Weather.reload();

        if (GlobalConfig.utilities.vpn.enabled)
            VPN;
    }

    FontLoader {
        source: Quickshell.shellPath("assets/google-sans-flex/GoogleSansFlex-VariableFont_GRAD,ROND,opsz,slnt,wdth,wght.ttf")
    }

    Binding {
        target: ShellState
        property: "shellRoot"
        value: root
    }

    // Modules
    LazyLoader {   // Mix & match: Caelestia's wallpaper/desktop unless Noctalia's is picked
        active: WinSettings.wallpaperLayer === "caelestia" // off while Wallpaper Engine runs
        Background {}
    }
    LazyLoader {   // Wallpaper Engine draws on some screens only: keep Aether's wallpaper on the others
        active: WinSettings.wallpaperLayer === "off" && WinSettings.weRectsKnown
        WeGapWallpaper {}
    }
    LazyLoader {   // Caelestia's frame, bar, launcher, notifications, OSD... - not in a whole-distro desktop
        active: !WinSettings.distroMode
        Drawers {}
    }
    LazyLoader {   // the Aether shell's bar (Ryoku-style rail) - while Mix & match > Bar is "aether"
        active: !WinSettings.distroMode && WinSettings.mixBar === "aether" && !AetherBarConfig.barReloading && !AetherBarConfig.barClosed
        AetherBar {}
    }
    LazyLoader {   // a whole bar of your own (~/.config/caelestia/user/bars/<Name>.qml) - "mixBar": "user:<Name>"
        active: !WinSettings.distroMode && UserExt.userName(WinSettings.mixBar) !== ""
        UserBar {}
    }
    // Parts of the Aether bar: the side rail (a second bar), the panels its apps / forecast / stats / today
    // widgets open, and the island its Notch and Island widgets grow into
    LazyLoader {
        active: !WinSettings.distroMode && WinSettings.mixBar === "aether" && !AetherBarConfig.barReloading && !AetherBarConfig.barClosed && AetherBarConfig.rail
        AetherRail {}
    }
    LazyLoader {   // also for the Aether widgets ("aether:today" ...) you put on another bar
        readonly property bool elsewhere: UserExt.userName(WinSettings.mixBar) !== ""
            || (WinSettings.mixBar === "ryoku" ? WinSettings.ryokuPieces : WinSettings.mixBar === "caelestia" ? GlobalConfig.bar.entries.values.filter(e => e.enabled).map(e => e.id) : WinSettings.barPieces ?? []).some(p => String(p).startsWith("aether:"))
        active: !WinSettings.distroMode && (elsewhere || (WinSettings.mixBar === "aether" && !AetherBarConfig.barReloading && !AetherBarConfig.barClosed))
        AetherPanel {}
    }
    LazyLoader {
        active: !WinSettings.distroMode && WinSettings.mixBar === "aether" && !AetherBarConfig.barReloading && !AetherBarConfig.barClosed && (AetherBarConfig.hasAny("notch") || AetherBarConfig.hasAny("island"))
        AetherIsland {}
    }
    // named desktops: work with whichever bar you use
    LazyLoader {
        active: !WinSettings.distroMode && (AetherBarConfig.deskToast || AetherBarConfig.deskWalls.length > 0 || AetherBarConfig.monWalls.length > 0 || AetherBarConfig.has("desktops"))
        AetherDesks {}
    }
    LazyLoader {   // the Aether shell's island dock on the left edge - while Mix & match > Dock is "aether"
        active: !WinSettings.distroMode && WinSettings.mixDock === "aether"
        AetherDock {}
    }
    LazyLoader {   // the Aether dashboard (opened from the Aether bar, or Settings > Aether shell > Dashboard)
        active: !WinSettings.distroMode && (WinSettings.mixBar === "aether" || AetherBarConfig.dashOpen)
        AetherDash {}
    }
    LazyLoader {   // the desktop right-click menu (Aether)
        active: !WinSettings.distroMode && AetherBarConfig.menuOpen
        AetherDeskMenu {}
    }
    LazyLoader {   // the wallpaper picker (Super+W)
        active: AetherBarConfig.pickerOpen
        AetherWallPicker {}
    }
    AreaPicker {}
    AetherPicker {}
    LauncherPicker {}
    SnipTool {}
    RadialMenu {}   // off until Settings > Panels > Menu > Radial menu; tiny while off (the window is lazy)
    Lock {
        id: lock
    }
    Switcher {}
    ConfigIntro {}
    LazyLoader {   // end-4 illogical-impulse (built in, GPL-3.0) - only while Mix & match uses one of its parts
        active: WinSettings.end4Any
        source: Quickshell.shellPath("end4/End4Host.qml")
    }
    LazyLoader {   // DankMaterialShell / Dux Shell (built in, MIT) - only while Mix & match uses one of its parts
        active: WinSettings.dmsAny
        source: Quickshell.shellPath("dms/DmsHost.qml")
    }
    LazyLoader {   // Zenith (built in, public domain) - only while Mix & match uses one of its parts
        active: WinSettings.zenithAny
        source: Quickshell.shellPath("zenith/ZenithShell.qml")
    }
    LazyLoader {   // serpantinum (built in, AGPL-3.0) - only while Mix & match uses one of its parts
        active: WinSettings.serpAny
        source: Quickshell.shellPath("serp/SerpShell.qml")
    }
    LazyLoader {   // DarkShadowShell (built in, MIT) - only while Mix & match uses one of its parts
        active: WinSettings.dssAny
        source: Quickshell.shellPath("dss/DssShell.qml")
    }
    LazyLoader {   // Noctalia v4 (built in, MIT) - only loaded (even compiled) when Settings > Mix & match uses one of its parts
        active: WinSettings.noctaliaAny
        source: Quickshell.shellPath("noctalia/NoctaliaShell.qml")
    }
    LazyLoader {   // Linux distro looks (Debian GNOME, ...) - only while Mix & match uses one of them
        active: WinSettings.distroAny
        source: Quickshell.shellPath("distros/DistroHost.qml")
    }
    Splash {}
    UserPanels {}
    UserOsd {}       // your own volume / brightness pop-up (mixOsd "user:<Name>")
    UserLockPreview {} // a safe look at your own lock screen (lockpreview open <Name>) - never locks
    UserDesktop {}   // your own desktop widgets (user/desktop)
    RyokuPieceHost {} // your bar pieces on Ryoku's bar (while Ryoku draws the bar)
    UserMods {}      // your mods: code that runs with Aether (user/mods, like Windhawk mods)
    UserTerminals {} // your terminals in your colours (user/terminals.json: Alacritty, Windows Terminal, templates)
    LazyLoader {   // title bars drawn by the shell over apps (Mix & match > Title bars: DankMaterialShell's, Discord-style)
        active: WinSettings.captionSkin
        Captions {}
    }
    LazyLoader {   // Waybar for Windows (Settings > Setup / Windows), config in ~\.config\waybar
        active: WinSettings.waybar
        Waybar {}
    }

    // first start after Aether's installer: open the "Make it yours" setup once the settings are read
    Timer {
        running: WinSettings.loaded && WinSettings.setupPending
        interval: 2500
        onTriggered: {
            WinSettings.setupPending = false;
            AS.AetherSettings.open("looks");
        }
    }

    // Daemons
    Shortcuts {}
    BatteryMonitor {}
    GameMode {}
    IdleInhibit {}
    NightLight {}    // night light for every look (Aether Settings > Windows settings > Display)
    KeySounds {}     // Ryoku's key sounds for every look (Aether Settings > Windows settings > Mouse & keyboard)
    RyokuPalette {}  // ~/.cache/ryoku/colors.json from Aether's scheme + the palette bridge (Windows settings > Personalisation)
    // IdleMonitors: not on Windows (no IdleMonitor type; Windows handles idle lock/sleep)
}
