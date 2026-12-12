import QtQuick
import Quickshell
import Quickshell.Io
import Caelestia
import Caelestia.Config
import qs.components.misc
import qs.services
import qs.modules.aetherbar as AB
import qs.modules.nexus
import qs.modules.rice
import qs.modules.aethersettings as AS

Scope {
    id: root

    property bool launcherInterrupted
    readonly property bool hasFullscreen: Hypr.focusedWorkspace?.toplevels.values.some(t => t.lastIpcObject.fullscreen > 1) ?? false

    // Super+W / `aether walls`: which picker Settings > Desktop > Wallpaper (or Home > Wallpaper picker) names.
    //   aether     Aether's own grid of thumbnails
    //   caelestia  Caelestia's own: its launcher with ">wallpaper " typed in, so its wallpaper gallery drops down
    //   strip      the slanted strip gallery (Aether's take on Caelestia's row, a standalone overlay)
    // A whole-distro desktop loads no Caelestia launcher at all (shell.qml gates Drawers on !distroMode), so there
    // "caelestia" falls back to the strip rather than doing nothing.
    function openWallPicker(tap: bool): void {
        const style = WinSettings.pickerStyle;
        if (style === "caelestia") {
            // LauncherPicker opens Caelestia's launcher when it is the one in use, else hosts the same panel in its own
            // window (a distro look loads no launcher of ours; another shell's launcher has no wallpaper gallery)
            WinSettings.ipc("launcherpick", "open", []);
            return;
        }
        if (style === "strip") {
            WinSettings.ipc("aetherpicker", "open", ["wallpaper"]);
            return;
        }
        tap ? AB.AetherBarConfig.pickerTap() : AB.AetherBarConfig.pickerPress();
    }

    // qmllint disable unresolved-type
    CustomShortcut {
        // qmllint enable unresolved-type
        // Caelestia's colour schemes (">scheme "), whichever shell's launcher is in use
        name: "schemes"
        description: "Pick a colour scheme"
        onPressed: WinSettings.ipc("launcherpick", "scheme", [])
    }

    // qmllint disable unresolved-type
    CustomShortcut {
        // qmllint enable unresolved-type
        name: "nexus"
        description: "Open nexus"
        onPressed: WindowFactory.create()
    }

    // qmllint disable unresolved-type
    CustomShortcut {
        // qmllint enable unresolved-type
        // always Aether's own settings (opens on Setup), whichever shell's settings window the style picks
        name: "nexusAether"
        description: "Open Aether's own settings (Setup)"
        onPressed: WindowFactory.create(null, { caelestia: true, startPage: "Setup" })
    }

    // qmllint disable unresolved-type
    CustomShortcut {
        // qmllint enable unresolved-type
        name: "showall"
        description: "Toggle launcher, dashboard and osd"
        onPressed: {
            if (root.hasFullscreen)
                return;
            const v = ShellState.forActive();
            v.launcher = v.dashboard = v.osd = v.utilities = !(v.launcher || v.dashboard || v.osd || v.utilities);
        }
    }

    // qmllint disable unresolved-type
    CustomShortcut {
        // qmllint enable unresolved-type
        name: "dashboard"
        description: "Toggle dashboard"
        onPressed: {
            if (root.hasFullscreen)
                return;
            // Aether's own bar has its own dashboard (home / media / lyrics / walls / system); with it on screen
            // Super+A opens that one instead of Caelestia's, which is not drawn while another bar is in use
            if (!WinSettings.distroMode && WinSettings.mixBar === "aether") {
                AB.AetherBarConfig.toggleDash("home");
                return;
            }
            const screenState = ShellState.forActive();
            screenState.dashboard = !screenState.dashboard;
        }
    }

    // qmllint disable unresolved-type
    CustomShortcut {
        // qmllint enable unresolved-type
        name: "session"
        description: "Toggle session menu"
        onPressed: {
            if (root.hasFullscreen)
                return;
            if (WinSettings.distroMode) {   // a whole distro: its own power dialog
                WinSettings.distroCommand("power");
                return;
            }
            // your own session menu (windows.json "sessionMenu": "user:<Name>") replaces Caelestia's
            const mine = UserExt.userName(WinSettings.sessionMenu);
            if (mine) {
                UserExt.togglePanel(mine);
                return;
            }
            const screenState = ShellState.forActive();
            screenState.session = !screenState.session;
        }
    }

    // qmllint disable unresolved-type
    CustomShortcut {
        // qmllint enable unresolved-type
        name: "launcher"
        description: "Toggle launcher"
        onPressed: root.launcherInterrupted = false
        onReleased: {
            if (!root.launcherInterrupted && !root.hasFullscreen) {
                if (WinSettings.distroMode) {   // a whole distro: its overview (GNOME Activities ...)
                    WinSettings.distroCommand("overview");
                    root.launcherInterrupted = false;
                    return;
                }
                const screenState = ShellState.forCursor() || ShellState.forActive();
                if (!screenState) { root.launcherInterrupted = false; return; }
                screenState.launcher = !screenState.launcher;
            }
            root.launcherInterrupted = false;
        }
    }

    // qmllint disable unresolved-type
    CustomShortcut {
        // qmllint enable unresolved-type
        name: "wallpicker"
        description: "Wallpaper picker (press again for the next one, hold to freeze)"
        onPressed: root.openWallPicker(false)
        onReleased: AB.AetherBarConfig.pickerRelease()
    }

    // the old name, so a keybinds.json that still says caelestia:wallpaper opens the picker too
    // qmllint disable unresolved-type
    CustomShortcut {
        // qmllint enable unresolved-type
        name: "wallpaper"
        description: "Wallpaper picker"
        onPressed: root.openWallPicker(false)
        onReleased: AB.AetherBarConfig.pickerRelease()
    }

    // qmllint disable unresolved-type
    CustomShortcut {
        // qmllint enable unresolved-type
        name: "launcherInterrupt"
        description: "Interrupt launcher keybind"
        onPressed: root.launcherInterrupted = true
    }

    // qmllint disable unresolved-type
    CustomShortcut {
        // qmllint enable unresolved-type
        name: "sidebar"
        description: "Toggle sidebar"
        onPressed: {
            if (root.hasFullscreen || !Config.sidebar.enabled)
                return;
            const screenState = ShellState.forActive();
            screenState.sidebar = !screenState.sidebar;
        }
    }

    // qmllint disable unresolved-type
    CustomShortcut {
        // qmllint enable unresolved-type
        name: "utilities"
        description: "Toggle utilities"
        onPressed: {
            if (root.hasFullscreen)
                return;
            const screenState = ShellState.forActive();
            screenState.utilities = !screenState.utilities;
        }
    }

    IpcHandler {
        function toggle(drawer: string): void {
            if (WinSettings.distroMode && (drawer === "launcher" || drawer === "session")) {
                WinSettings.distroCommand(drawer === "launcher" ? "overview" : "power");
                return;
            }
            if (list().split("\n").includes(drawer)) {
                if (root.hasFullscreen && ["launcher", "session", "dashboard"].includes(drawer))
                    return;
                const screenState = drawer === "launcher" ? ShellState.forCursor() : ShellState.forActive();
                screenState[drawer] = !screenState[drawer];
            } else {
                console.warn(lc, `Drawer "${drawer}" does not exist`);
            }
        }

        function list(): string {
            const screenState = ShellState.forActive();
            return Object.keys(screenState).filter(k => typeof screenState[k] === "boolean").join("\n");
        }

        function isOpen(drawer: string): string {
            const screenState = ShellState.forActive();
            if (typeof screenState[drawer] !== "boolean")
                return "unknown";
            return screenState[drawer] ? "1" : "0";
        }

        target: "drawers"
    }

    IpcHandler {
        function open(): void {
            WindowFactory.create();
        }

        function openPage(page: string): void {
            WindowFactory.create(null, { startPage: page });
        }

        // always Caelestia's Settings, whatever the Settings style is (the way back from Noctalia's)
        function openCaelestia(): void {
            WindowFactory.create(null, { caelestia: true, startPage: "Setup" });
        }

        target: "nexus"
    }

    // Aether Settings (all shells in one window): `qs ipc call aether settings`, `>aether` in the launchers.
    // Opens the new window (modules/aethersettings) unless Settings style is "rice" (Aether classic).
    IpcHandler {
        function settings(): void {
            if (WinSettings.settingsStyle === "rice")
                RiceFactory.open("");
            else
                AS.AetherSettings.open("");
        }

        // deep link to one page: `qs ipc call aether settingsPage wallpaper` (a tab id or a group id)
        function settingsPage(page: string): void {
            if (WinSettings.settingsStyle === "rice")
                RiceFactory.open(page);
            else
                AS.AetherSettings.open(page);
        }

        // only the first-start setup still lives in the classic window (the store, your pieces and configs are pages
        // of Aether settings now)
        function open(tab: string): void {
            if (WinSettings.settingsStyle === "rice" || tab === "setup")
                RiceFactory.open(tab);
            else
                AS.AetherSettings.open(tab);
        }

        function close(): void {
            if (AS.AetherSettings.current)
                AS.AetherSettings.current.close();
            if (RiceFactory.current)
                RiceFactory.current.visible = false;
            AB.AetherBarConfig.dashOpen = false;   // the Aether dash too: it would come back over Settings
        }

        // reload the shell (same as the Helper's "reload shell" Reload button); the name is not "reload" so it
        // can never be read as a qs command
        function reloadShell(): void {
            Quickshell.reload(false);
        }

        // the Aether dashboard: home | music | lyrics | walls | system (same tab again closes it)
        function walls(): void { root.openWallPicker(true); }
        function dash(tab: string): void {
            AB.AetherBarConfig.toggleDash(tab || "home");
        }

        // Caelestia's own dashboard by name, whichever shell's bar is in use (same call again closes it)
        function caelestiaDash(): void {
            const s = ShellState.forCursor();
            if (!s)
                return;
            if (s.dashboard) {
                s.dashboard = false;
                return;
            }
            ShellState.caeDashAsked = true;
            s.dashboard = true;
        }

        // the Helper: `qs ipc call aether helper "bar noctalia"`, `>aether <words>` in the launchers (always the new
        // window: the helper lives there)
        function helper(text: string): void {
            AS.AetherSettings.ask(text);
        }

        // AetherStore: open it and look inside a rice (link, or a folder / .zip on this PC)
        function store(url: string): void {
            if (WinSettings.settingsStyle === "rice") {
                RiceFactory.open("store");
                if (RiceFactory.current)
                    RiceFactory.current.storeLook(url);
                return;
            }
            AS.AetherSettings.open("store");
            AS.StoreHub.look(url);
        }

        target: "aether"
    }

    IpcHandler {
        function info(title: string, message: string, icon: string): void {
            Toaster.toast(title, message, icon, Toast.Info);
        }

        function success(title: string, message: string, icon: string): void {
            Toaster.toast(title, message, icon, Toast.Success);
        }

        function warn(title: string, message: string, icon: string): void {
            Toaster.toast(title, message, icon, Toast.Warning);
        }

        function error(title: string, message: string, icon: string): void {
            Toaster.toast(title, message, icon, Toast.Error);
        }

        target: "toaster"
    }

    LoggingCategory {
        id: lc

        name: "caelestia.qml.shortcuts"
        defaultLogLevel: LoggingCategory.Info
    }
}
