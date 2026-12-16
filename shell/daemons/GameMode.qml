import QtQuick
import Quickshell
import Quickshell.Io
import Caelestia
import Caelestia.Config
import Caelestia.I18n
import Caelestia.State
import Quickshell.Windows as Win
import qs.services

Scope {
    id: root

    // Aether: on by itself while a game / fullscreen app has focus (WinSettings.autoGameMode). Then only the
    // costly looks go (animations, blur, shadows) - gaps and rounding stay, so other windows do not move; the
    // shells drop their own heavy parts (eg. a video wallpaper) while RuntimeState.gameMode is on.
    property bool autoOn: false
    onAutoOnChanged: if (root.autoAdopted) WinSettings.gmAutoOn = root.autoOn

    // RuntimeState.gameMode outlives a reload of the shell, autoOn did not: a game mode that a game had turned on
    // then counted as one turned on by hand, and stayed on after the game closed (2026-12-14)
    property bool autoAdopted: false
    function adoptAuto(): void {
        if (root.autoAdopted || !WinSettings.loaded)
            return;
        root.autoAdopted = true;
        if (RuntimeState.gameMode && WinSettings.gmAutoOn) {
            root.autoOn = true;
            // the window manager still has game mode's values, so turning it off has something to undo
            root.applied = true;
            root.appliedAuto = true;
        }
        WinSettings.gmAutoOn = root.autoOn;
        root.followFullscreen();
    }
    // what it turns off follows Settings > Windows extras (WinSettings.gm*)
    readonly property var autoOptions: {
        const o = {};
        if (WinSettings.gmWmEffects) {
            o["animations:enabled"] = 0;
            o["decoration:blur:enabled"] = 0;
            o["decoration:shadow:enabled"] = 0;
        }
        if (WinSettings.gmBorders)
            o["general:border_size"] = 0;
        if (WinSettings.gmGaps) {
            o["general:gaps_in"] = 0;
            o["general:gaps_out"] = 0;
        }
        if (WinSettings.gmRounding)
            o["decoration:rounding"] = 0;
        return o;
    }

    // notifications go silent while game mode is on (WinSettings.gmDnd); the earlier state comes back after
    property bool dndSetByUs: false
    function setDnd(on: bool): void {
        if (on && WinSettings.gmDnd && !PersistentState.doNotDisturb) {
            PersistentState.doNotDisturb = true;
            root.dndSetByUs = true;
        } else if (!on && root.dndSetByUs) {
            PersistentState.doNotDisturb = false;
            root.dndSetByUs = false;
        }
    }

    // the user's own commands for game mode on / off (Settings > Game mode), run hidden through PowerShell
    function runUserCmd(cmd): void {
        const c = typeof cmd === "string" ? cmd.trim() : "";
        if (c.length > 0)
            Quickshell.execDetached(["powershell.exe", "-NoProfile", "-WindowStyle", "Hidden", "-ExecutionPolicy", "Bypass",
                "-Command", c]);
    }

    function summary(): string {
        const parts = [];
        if (WinSettings.gmWmEffects) parts.push(Tr.tr("effects"));
        if (WinSettings.gmBorders) parts.push(Tr.tr("borders"));
        if (WinSettings.gmGaps) parts.push(Tr.tr("gaps"));
        if (WinSettings.gmWallpaper) parts.push(Tr.tr("moving wallpaper"));
        if (WinSettings.gmVisualizer) parts.push(Tr.tr("visualizer"));
        if (WinSettings.gmDnd) parts.push(Tr.tr("notifications"));
        return parts.length ? Tr.tr("Paused: ") + parts.join(", ") : Tr.tr("Nothing paused (see Settings > Game mode)");
    }

    // the audio visualizer's sound capture (WASAPI loopback) stops while a game runs, and comes back after
    property bool visualizerWasOn: false
    readonly property bool stopVisualizer: WinSettings.gameStopVisualizer
    onStopVisualizerChanged: {
        if (root.stopVisualizer) {
            root.visualizerWasOn = Win.AudioVisualizer.running;
            Win.AudioVisualizer.running = false;
        } else if (root.visualizerWasOn) {
            Win.AudioVisualizer.running = true;
            root.visualizerWasOn = false;
        }
    }

    // Aether: game mode also follows a list of games (Settings > Game mode > Games), running focused or not.
    // A line is "Game.exe" or "Game.exe = shell"; that shell replaces Settings > Game mode > Switch shells for it.
    property string runningGame: ""
    property string runningGameShell: ""

    function gameList(): var {
        const out = [];
        const lines = String(WinSettings.gmGames || "").replace(/,/g, String.fromCharCode(10)).split(String.fromCharCode(10));
        for (let i = 0; i < lines.length; i++) {
            const line = lines[i].replace(/#.*$/, "").trim();
            if (!line.length)
                continue;
            const eq = line.indexOf("=");
            let exe = (eq >= 0 ? line.slice(0, eq) : line).trim();
            if (exe.length && !/\.exe$/i.test(exe))
                exe += ".exe";
            if (exe.length)
                out.push({ exe: exe, shell: eq >= 0 ? line.slice(eq + 1).trim().toLowerCase() : "" });
        }
        return out;
    }

    // The same list goes to %USERPROFILE%\.config\aether\games.txt, which AetherWM and the shell's key hook read:
    // while one of these games is in front, their binds without the Windows key let the keys through to the game
    // (Overwatch uses Alt+T and Alt+number). Engines and game library folders are known without being listed.
    readonly property string gamesFileDir: `${String(Quickshell.env("USERPROFILE") || "").replace(/\\/g, "/")}/.config/aether`

    function writeGamesFile(): void {
        if (!WinSettings.loaded || !String(Quickshell.env("USERPROFILE") || "").length)
            return;
        const nl = String.fromCharCode(10);
        const lines = ["# Written by Aether from Settings > Game mode > Games: edit the list there.",
            "# One game per line: an exe name (Game.exe) or a piece of its folder (\\My Games\\).", ""];
        const games = root.gameList();
        for (let i = 0; i < games.length; i++)
            lines.push(games[i].exe);
        const text = lines.join(nl) + nl;
        if (gamesFile.lastWritten === text)
            return;
        Win.FsUtils.makePath(root.gamesFileDir);
        gamesFile.lastWritten = text;
        gamesFile.setText(text);
    }

    FileView {
        id: gamesFile

        property string lastWritten: ""

        path: root.gamesFileDir.length > 12 ? `${root.gamesFileDir}/games.txt` : ""
        printErrors: false
    }

    Connections {
        target: WinSettings
        function onGmGamesChanged(): void {
            root.writeGamesFile();
        }
        function onLoadedChanged(): void {
            root.writeGamesFile();
        }
    }

    function pollGames(): void {
        const games = root.gameList();
        let found = null;
        for (let i = 0; i < games.length && !found; i++)
            if (Win.FsUtils.processRunning([games[i].exe]))
                found = games[i];
        root.runningGame = found ? found.exe : "";
        root.runningGameShell = found ? found.shell : "";
        root.followFullscreen();
    }

    Timer {
        id: gamePoll

        interval: 4000
        repeat: true
        triggeredOnStart: true
        running: WinSettings.loaded && String(WinSettings.gmGames || "").trim().length > 0
        onTriggered: root.pollGames()
        onRunningChanged: if (!running && root.runningGame !== "") {
            root.runningGame = "";
            root.runningGameShell = "";
            root.followFullscreen();
        }
    }

    // Aether: AetherWM writes the path of a running game it recognised (engine, game library folder, Roblox,
    // games.txt) to game-running.txt - game mode turns on for it without listing it here (2026-12-07)
    property string wmGame: ""
    FileView {
        id: wmGameFile

        path: root.gamesFileDir.length > 12 ? `${root.gamesFileDir}/game-running.txt` : ""
        watchChanges: true
        printErrors: false
        onFileChanged: reload()
        onLoaded: {
            root.wmGame = String(wmGameFile.text() || "").trim();
            root.followFullscreen();
        }
        onLoadFailed: {
            root.wmGame = "";
            root.followFullscreen();
        }
    }

    function followFullscreen(): void {
        const want = (Win.WindowManager.fullscreenApp && WinSettings.autoGameMode) || root.runningGame !== "" || root.wmGame !== "";
        if (want && !RuntimeState.gameMode) {
            root.autoOn = true;
            RuntimeState.gameMode = true;
        } else if (!want && root.autoOn) {
            RuntimeState.gameMode = false;
            root.autoOn = false;
        }
    }

    // Aether: "switch shells" - every part (bar, notifications, OSD, launcher, dock, desktop widgets) goes to one
    // shell while game mode is on, and back after. Wallpaper and lock stay (the wallpaper has its own pause switch).
    readonly property var shellParts: ["mixBar", "mixNotifs", "mixOsd", "mixLauncher", "mixDock", "mixDesktopWidgets"]
    readonly property var partShells: ({
        mixDock: ["noctalia", "dms", "end4", "off"],
        mixDesktopWidgets: ["noctalia", "dms", "dss", "serp", "ryoku", "off"]
    })

    function switchShells(target): void {
        const t = String(target || "").trim().toLowerCase();
        if (!t.length || WinSettings.distroMode)
            return;
        const saved = {};
        for (let i = 0; i < root.shellParts.length; i++) {
            const part = root.shellParts[i];
            const allowed = root.partShells[part];
            if (allowed && allowed.indexOf(t) < 0)
                continue; // that shell has no such part: leave it as it is
            saved[part] = WinSettings[part];
            WinSettings[part] = t;
        }
        if (!String(WinSettings.gmSavedMix || "").length) // a second switch keeps the very first state
            WinSettings.gmSavedMix = JSON.stringify(saved);
    }

    function restoreShells(): void {
        if (!String(WinSettings.gmSavedMix || "").length)
            return;
        let saved = {};
        try {
            saved = JSON.parse(WinSettings.gmSavedMix);
        } catch (e) {
            saved = {};
        }
        for (const part in saved)
            if (root.shellParts.indexOf(part) >= 0 && typeof saved[part] === "string")
                WinSettings[part] = saved[part];
        WinSettings.gmSavedMix = "";
    }

    Connections {
        function onFullscreenAppChanged(): void {
            root.followFullscreen();
        }

        target: Win.WindowManager
    }

    // the values Game mode overwrote, as they were before it touched them (2026-12-09)
    property var savedOptions: ({})

    function applyGameMode(): void {
        const options = (root.autoOn || WinSettings.gmManualSame) ? root.autoOptions : GlobalConfig.utilities.gameMode.options;
        if (Object.keys(options).length > 0) {
            // remember each option once, before the first write, so the way back needs no config reload
            const saved = root.savedOptions;
            for (const key in options) {
                if (!(key in saved) && Hypr.options[key] !== undefined)
                    saved[key] = Hypr.options[key];
            }
            root.savedOptions = saved;
            Hypr.extras.applyOptions(options);
        }
    }

    // A config reload used to be the way back, and reloading re-ran every `exec` line and re-applied the rules
    // to every window on each trip out of a game (alt-tab in and out of Overwatch did it on every switch)
    function restoreGameModeOptions(): void {
        const saved = root.savedOptions;
        root.savedOptions = ({});
        if (Object.keys(saved).length > 0)
            Hypr.extras.applyOptions(saved);
        else
            Hypr.extras.message("reload"); // nothing remembered: re-read the config, as before
    }

    // on/off in quick succession (a fullscreen window flickering, a screenshot overlay) collapses into the last state:
    // the window manager gets one change, so an "on" can never arrive after the "off" and leave animations off
    property bool pendingEnableDisable: false
    Timer {
        id: settle

        interval: 150
        onTriggered: root.applyState(root.pendingEnableDisable)
    }

    function syncState(enableDisable: bool): void {
        root.pendingEnableDisable = root.pendingEnableDisable || enableDisable;
        settle.restart();
    }

    property bool applied: false
    property bool appliedAuto: false

    function applyState(enableDisable: bool): void {
        root.pendingEnableDisable = false;
        if (RuntimeState.gameMode === root.applied && enableDisable)
            return; // flipped and flipped back: nothing changed
        root.applied = RuntimeState.gameMode;
        if (RuntimeState.gameMode) {
            root.applyGameMode();
            if (enableDisable) {
                root.setDnd(true);
                root.runUserCmd(WinSettings.gmCmdOn);
                root.switchShells(root.runningGameShell || WinSettings.gmShell);
            }
            root.appliedAuto = root.autoOn;
            if (GlobalConfig.utilities.toasts.gameModeChanged && WinSettings.gmToast && enableDisable && !root.autoOn)
                Toaster.toast(Tr.tr("Game mode on"), root.summary(), "gamepad");
        } else if (enableDisable) {
            root.restoreGameModeOptions();
            root.setDnd(false);
            root.restoreShells();
            root.runUserCmd(WinSettings.gmCmdOff);
            if (GlobalConfig.utilities.toasts.gameModeChanged && WinSettings.gmToast && !root.appliedAuto)
                Toaster.toast(Tr.tr("Game mode off"), Tr.tr("Everything is back to normal"), "gamepad");
        }
    }

    Component.onCompleted: {
        // Aether: game mode that "Game mode by itself" turned on is saved like a manual one; if Aether stopped while
        // it was on, it came back on with nothing left to turn it off (animations, blur and shadows stayed off for
        // good). With the automatic mode on and nothing fullscreen focused, it starts off.
        root.adoptAuto();
        root.clearStaleAuto();
        syncState(false);
        root.followFullscreen();
    }

    function clearStaleAuto(): void {
        if (WinSettings.loaded && RuntimeState.gameMode && WinSettings.autoGameMode && !Win.WindowManager.fullscreenApp
                && !root.autoOn) {
            RuntimeState.gameMode = false;
            // the window manager may still have animations off from that earlier game mode: restore its settings
            Hypr.extras.message("reload");
        }
    }

    property bool staleChecked: false
    Connections {
        target: WinSettings
        function onLoadedChanged(): void {
            if (!root.staleChecked && WinSettings.loaded) {
                root.staleChecked = true;
                root.adoptAuto();
                root.clearStaleAuto();
                if (!RuntimeState.gameMode)
                    root.restoreShells(); // Aether stopped mid-game: put the shells back
            }
        }
    }

    Connections {
        function onGameModeChanged(): void {
            root.syncState(true);
        }

        target: RuntimeState
    }

    Connections {
        function onConfigReloaded(): void {
            if (RuntimeState.gameMode)
                root.applyGameMode();
        }

        target: Hypr
    }

    IpcHandler {
        function isEnabled(): bool {
            return RuntimeState.gameMode;
        }

        function toggle(): void {
            RuntimeState.gameMode = !RuntimeState.gameMode;
        }

        function enable(): void {
            RuntimeState.gameMode = true;
        }

        function disable(): void {
            RuntimeState.gameMode = false;
        }

        target: "gameMode"
    }
}
