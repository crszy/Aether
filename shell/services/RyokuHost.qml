// Windows (Aether): runs Ryoku (dotfiles/ryoku-port.js -> <package>/ryoku) while Mix & match picks Ryoku for the bar,
// the way Ryoku runs itself on Linux: its daemon (ryoku-shell daemon, built for Windows by ryoku-go-port.js) starts
// and watches the shell, and Ryogami's daemon runs next to it. Without the built programs (<package>/ryoku/bin) the
// shell is started directly. QML modules come from QML_IMPORT_PATH, Ryoku's programs, Aether's qsw.exe and Git's
// Unix tools go first on PATH, and everything ends with Aether (Process is bound to the shell's lifetime).
pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Windows as WinFs
import qs.utils as CaeU

Singleton {
    id: root

    // A shell reload ("reload shell", a saved file) destroys the Process objects below, which ends only their direct
    // child: the shell and helpers Ryoku's daemon had started kept running, and the reloaded Aether started a second
    // set beside them (two Ryoku bars, extra ryogami). The PIDs survive the reload here, and once it is done the old
    // trees are ended - only processes that are Ryoku's own (by name, or a qs/qsw running Ryoku), never anything else.
    PersistentProperties {
        id: persist

        property var pids: []

        reloadableId: "ryokuHostPids"
        onLoaded: {
            const old = persist.pids || [];
            persist.pids = [];
            root.pidsReady = true;
            if (old.length > 0)
                root.endTrees(old);
            for (const p of [daemonProc, ryogami, rashinProc])
                root.rememberPid(p);
        }
    }
    property bool pidsReady: false
    // the retry timer re-arms the wallpaper socket by flipping this (assigning `connected` broke its binding)
    property bool wantSocket: true

    function rememberPid(p: var): void {
        const id = Number(p && p.running ? p.processId : 0);
        if (!root.pidsReady || !(id > 0) || persist.pids.indexOf(id) >= 0)
            return;
        persist.pids = persist.pids.concat([id]).slice(-12);
    }

    function forgetPid(p: var): void {
        // an exited Process has no id any more: keep only the ones still running
        const live = [daemonProc, ryogami, rashinProc].filter(x => x.running).map(x => Number(x.processId));
        persist.pids = persist.pids.filter(id => live.indexOf(id) >= 0);
    }

    function endTrees(old: var): void {
        const ps = "$old=@(" + old.map(n => String(Math.floor(Number(n)))).join(",") + ");" +
            "$names='ryoku-shell.exe','ryogami.exe','ryoku-rashin.exe','ryoku-wm-hyprland.exe','qsw.exe','qs.exe';" +
            "$all=@(Get-CimInstance Win32_Process);$hit=@($all|Where-Object{$old -contains $_.ProcessId});" +
            "$q=New-Object Collections.Queue;$old|ForEach-Object{$q.Enqueue($_)};$seen=@{};" +
            "while($q.Count){$p=$q.Dequeue();if($seen[$p]){continue};$seen[$p]=1;" +
            "foreach($c in $all|Where-Object{$_.ParentProcessId -eq $p}){$q.Enqueue($c.ProcessId);$hit+=$c}};" +
            "$hit|Where-Object{$names -contains $_.Name.ToLower() -and ($_.Name -notmatch '^qsw?[.]exe$' -or $_.CommandLine -match 'ryoku')}|" +
            "ForEach-Object{Stop-Process -Id $_.ProcessId -Force -ErrorAction SilentlyContinue}";
        Quickshell.execDetached(["powershell.exe", "-NoProfile", "-WindowStyle", "Hidden", "-Command", ps]);
    }

    // Ryoku runs while ANY of its parts is picked in Mix & match; Ryoku shows only those parts (aether-parts.json ->
    // AetherCompat.AetherParts in Ryoku). Its lock (qylock) is its own instance and needs none of this.
    readonly property var parts: ({
        "bar": WinSettings.mixBar === "ryoku",
        "wallpaper": WinSettings.wallpaperLayer === "ryoku",   // off while Wallpaper Engine shows
        "widgets": WinSettings.widgetsOn("ryoku"),
        "dock": WinSettings.mixDock === "ryoku",
        "notifs": WinSettings.mixNotifs === "ryoku",
        "osd": WinSettings.mixOsd === "ryoku",
        "launcher": WinSettings.mixLauncher === "ryoku"
    })
    // "Add widgets" opens Ryoku's Stage editor (the surface that can place widgets from every shell).
    // Ryoku has to run for that, so this keeps it up while the editor is used - even if Mix & match
    // picks another shell for the bar/dock and so on.
    property bool editorWanted: false
    property string editorMonitor: ""
    readonly property bool wanted: editorWanted || Object.values(parts).some(on => on)

    // Opens the Stage editor on one monitor, starting Ryoku if it is not up yet (it takes a while:
    // the call is retried until the instance answers).
    function openWidgetEditor(mon: string): void {
        root.editorMonitor = String(mon || "");
        root.editorWanted = true;
        editorRetry.tries = 0;
        editorRetry.running = true;
        editorRetry.triggered();
    }

    Process {
        id: editorIpc

        command: [`${root.pkg}/qs/qs.exe`, "ipc", "-p", WinSettings.ryokuShell, "call", "desktop", "editSection", "widgets", root.editorMonitor]
        environment: root.env
        stdout: SplitParser {}
        stderr: SplitParser {}
        onExited: (code, status) => {
            if (code === 0)
                editorRetry.running = false;
        }
    }

    Timer {
        id: editorRetry

        property int tries: 0
        interval: 1500
        repeat: true
        running: false
        onTriggered: {
            if (editorIpc.running)
                return;
            if (tries++ > 30) {
                running = false;
                console.warn("Ryoku editor: no instance answered after 45 s");
                return;
            }
            editorIpc.running = true;
        }
    }
    onPartsChanged: writeParts()
    function writeParts(): void {
        if (!WinSettings.loaded)
            return;
        WinFs.FsUtils.makePath(root.runDir);
        partsFile.setText(JSON.stringify(root.parts));
    }
    Connections {
        target: WinSettings
        function onLoadedChanged(): void { root.writeParts(); }
    }
    FileView {
        id: partsFile

        path: `${root.runDir}/aether-parts.json`
        printErrors: false
    }
    readonly property string pkg: WinSettings.packageDir
    readonly property string ryokuDir: pkg ? `${pkg}/ryoku` : ""
    readonly property bool daemons: ryokuDir !== "" && WinFs.FsUtils.classify(`${ryokuDir}/bin/ryoku-shell.exe`) === "file"
    readonly property string runDir: `${String(Quickshell.env("LOCALAPPDATA") || "").replace(/\\/g, "/")}/AetherShell/ryoku-run`

    readonly property var env: ({
        "QML_IMPORT_PATH": root.ryokuDir,
        "QML_XHR_ALLOW_FILE_READ": "1",
        // Ryoku runs on Direct3D 11 like Aether. It used to be forced to OpenGL because one shader
        // (deck-frost.frag.qsb) had no HLSL; all 164 .qsb now carry HLSL. OpenGL with transparent
        // layered windows flashed black on resize/show and cost far more CPU and GPU.
        "PATH": `${root.ryokuDir}/bin;${root.pkg}/qs;C:\\Program Files\\Git\\usr\\bin;` + (Quickshell.env("PATH") || ""),
        // where Ryoku's apps and Aether's own qs.exe / shell are (AetherCompat.RyokuCompat and the daemon use them)
        "RYOKU_DIR": root.ryokuDir,
        // Ryoku's translations (35 languages, from ryoku/i18n/catalog; Linux: /usr/share/ryoku/i18n). The language is
        // the Hub's Global page setting (~/.config/ryoku/shell.json "language"), "auto" follows Windows' locale
        "RYOKU_I18N_DIR": `${root.ryokuDir}/share/i18n`,
        "RYOKU_SHELL": WinSettings.ryokuShell,   // your editable copy (~/.config/quickshell/ryoku) when it exists
        "AETHER_QS_DIR": `${root.pkg}/qs`,
        "AETHER_SHELL": Quickshell.shellPath("shell.qml"),
        // Ryoku's sockets live here (named pipes \\.\pipe\<path> on Windows); its Hyprland provider drives Aether tiling
        "XDG_RUNTIME_DIR": root.runDir,
        "RYOKU_WM": "hyprland",
        // Aether: the one wallpaper folder every shell shares (Ryoku's wallpaper carousel lists it first); a change
        // reaches Ryoku the next time it starts
        "AETHER_WALLPAPERS_DIR": String(CaeU.Paths.wallsdir),
        // Ryogami's wallpaper picker (Ryoku.Ryogami plugin, built by ryogami-picker-build.bat)
        "RYOGAMI_SHELL_QML": `${root.ryokuDir}/apps/ryogami/shell.qml`,
        // Ryoku builds its paths from HOME, which Windows does not always set
        "HOME": Quickshell.env("HOME") || Quickshell.env("USERPROFILE") || ""
    })

    // switched away from Ryoku: stopping the Process alone left Ryoku's window running - Quickshell's own kill
    // ends that instance cleanly
    Component.onCompleted: if (WinSettings.loaded && !root.wanted && root.ryokuDir !== "")
        Quickshell.execDetached(["taskkill.exe", "/F", "/T", "/IM", "ryoku-shell.exe", "/IM", "ryogami.exe", "/IM", "ryoku-wm-hyprland.exe", "/IM", "ryoku-rashin.exe"])

    onWantedChanged: {
        if (root.wanted && root.ryokuDir !== "") {   // a respawn may have replaced the running binding
            respawn.times = [];
            daemonProc.running = true;
            respawn.restart();   // and the helpers, if a respawn replaced their bindings too
        }
        if (!root.wanted)
            root.synced = false;
        if (!root.wanted && root.ryokuDir !== "") {
            // the daemon first (it would start the shell again), then its helpers, then the shell
            Quickshell.execDetached(["taskkill.exe", "/F", "/T", "/IM", "ryoku-shell.exe", "/IM", "ryogami.exe", "/IM", "ryoku-wm-hyprland.exe", "/IM", "ryoku-rashin.exe"]);
            Quickshell.execDetached([`${root.pkg}/qs/qs.exe`, "kill", "-p", WinSettings.ryokuShell]);
        }
    }

    // Ryoku's lock screen (qylock, ryoku/lockscreen): the Windows password through Aether's check, its own instance
    function lock(): bool {
        const shell = `${root.ryokuDir}/lockscreen/lock_shell.qml`;
        if (!root.ryokuDir || WinFs.FsUtils.classify(shell) !== "file")
            return false;
        Quickshell.execDetached({
            command: [`${root.pkg}/qs/qsw.exe`, "-p", shell],
            environment: { "QML_IMPORT_PATH": `${root.ryokuDir}/lockscreen/imports;${root.ryokuDir}`, "QML_XHR_ALLOW_FILE_READ": "1" }
        });
        return true;
    }

    Process {   // the daemon (it starts the shell itself), or the shell alone
        id: daemonProc

        running: root.wanted && root.ryokuDir !== ""
        // it crashed or was killed while Ryoku is still picked: start it again (before, Ryoku stayed gone until Aether reloaded)
        onExited: {
            root.forgetPid(daemonProc);
            if (root.wanted && root.ryokuDir !== "")
                respawn.restart();
        }
        onProcessIdChanged: root.rememberPid(daemonProc)
        command: root.daemons ? [`${root.ryokuDir}/bin/ryoku-shell.exe`, "daemon"] : [`${root.pkg}/qs/qsw.exe`, "-p", WinSettings.ryokuShell]
        environment: root.env
        // drained: a Process with no parser leaves the child's stdout/stderr pipe unread on Windows, and the Go daemon
        // blocked on its first log lines before it ever started the shell (no Ryoku bar or wallpaper, 2026-11-15)
        stdout: SplitParser {}
        stderr: SplitParser { onRead: line => console.info("[ryoku-daemon]", line) }
    }

    Timer {
        id: respawn

        property var times: []
        interval: 3000
        onTriggered: {
            if (!root.wanted || root.ryokuDir === "")
                return;
            // the daemon and its helpers (Ryogami: wallpaper + its socket, Rashin) - whichever is down comes back
            const down = [];
            if (!daemonProc.running)
                down.push(daemonProc);
            if (root.daemons && !ryogami.running && root.hasBin("ryogami.exe"))
                down.push(ryogami);
            if (root.daemons && !rashinProc.running && root.hasBin("ryoku-rashin.exe"))
                down.push(rashinProc);
            if (down.length === 0)
                return;
            // at most 5 restarts a minute, so a program that dies at start cannot loop forever
            const now = Date.now();
            times = times.filter(t => now - t < 60000).concat([now]);
            if (times.length > 5) {
                console.warn("Ryoku: its programs keep exiting, not restarting them again (pick Ryoku again to retry)");
                return;
            }
            for (const p of down)
                p.running = true;
        }
    }

    function hasBin(name: string): bool {
        return WinFs.FsUtils.classify(`${root.ryokuDir}/bin/${name}`) === "file";
    }

    Process {   // Rashin (Ryoku's AI console) - serves only if the user turned it on, like its Linux service
        id: rashinProc

        running: root.wanted && root.daemons && WinFs.FsUtils.classify(`${root.ryokuDir}/bin/ryoku-rashin.exe`) === "file"
        onExited: {
            root.forgetPid(rashinProc);
            if (root.wanted && root.ryokuDir !== "")
                respawn.restart();
        }
        onProcessIdChanged: root.rememberPid(rashinProc)
        command: [`${root.ryokuDir}/bin/ryoku-rashin.exe`, "serve", "--if-enabled"]
        environment: root.env
        // drained: a Process with no parser leaves the child's stdout/stderr pipe unread on Windows, and the Go daemon
        // blocked on its first log lines before it ever started the shell (no Ryoku bar or wallpaper, 2026-11-15)
        stdout: SplitParser {}
        stderr: SplitParser {}
    }

    Process {   // Ryogami's wallpaper daemon
        id: ryogami

        running: root.wanted && root.daemons && WinFs.FsUtils.classify(`${root.ryokuDir}/bin/ryogami.exe`) === "file"
        onExited: {
            root.forgetPid(ryogami);
            if (root.wanted && root.ryokuDir !== "")
                respawn.restart();
        }
        onProcessIdChanged: root.rememberPid(ryogami)
        command: [`${root.ryokuDir}/bin/ryogami.exe`, "daemon"]
        environment: root.env
        // drained: a Process with no parser leaves the child's stdout/stderr pipe unread on Windows, and the Go daemon
        // blocked on its first log lines before it ever started the shell (no Ryoku bar or wallpaper, 2026-11-15)
        stdout: SplitParser {}
        stderr: SplitParser {}
    }

    // ---- one wallpaper for both: Aether's goes to Ryogami (which Ryoku's desktop paints), and one picked in Ryogami
    // comes back to Aether (its colours follow, and switching shells keeps it)
    readonly property string aetherWall: Wallpapers.actualCurrent
    property string ryogamiWall: ""
    // Ryogami's first frames are its own last pick: they never overwrite Aether's until Aether's has been sent
    property bool synced: false

    function norm(p: string): string {
        return String(p || "").replace(/\\/g, "/").toLowerCase();
    }

    function pushWall(): void {
        if (!ryogami.running || !root.aetherWall)
            return;
        root.synced = true;
        if (norm(root.aetherWall) === norm(root.ryogamiWall))
            return;
        wallSet.command = [`${root.ryokuDir}/bin/ryogami.exe`, "wallpaper", "set", String(root.aetherWall).replace(/\//g, "\\")];
        wallSet.running = true;
    }

    onAetherWallChanged: pushWall()

    Process {
        id: wallSet

        environment: root.env
        // drained: a Process with no parser leaves the child's stdout/stderr pipe unread on Windows, and the Go daemon
        // blocked on its first log lines before it ever started the shell (no Ryoku bar or wallpaper, 2026-11-15)
        stdout: SplitParser {}
        stderr: SplitParser {}
    }

    Timer {   // Ryogami restores its own last pick at start: Aether's wallpaper wins once its socket is up
        running: ryogami.running
        interval: 3000
        onTriggered: root.pushWall()
    }

    Socket {   // Ryogami's wallpaper topic (a named pipe on Windows)
        id: wallTopic

        path: `${root.runDir}/ryogami.sock`
        // keep this declarative: assigning `connected` from the retry timer broke the binding, so a stopped Ryogami
        // was still believed connected and the next start never reconnected cleanly (wantSocket forces the retry)
        connected: ryogami.running && root.wantSocket
        onConnectedChanged: if (connected) write("subscribe wallpaper\n")
        parser: SplitParser {
            onRead: line => {
                try {
                    const frame = JSON.parse(line);
                    const path = frame.default ? String(frame.default.path || "") : "";
                    if (!path)
                        return;
                    root.ryogamiWall = path;
                    if (root.synced && root.norm(path) !== root.norm(root.aetherWall) && !(frame.default.live))
                        Wallpapers.setWallpaper(path.replace(/\\/g, "/"));
                } catch (e) {}
            }
        }
    }

    Timer {   // the daemon may come up after the first try
        running: ryogami.running && !wallTopic.connected
        interval: 2000
        repeat: true
        onTriggered: {
            // re-arm the binding for one event-loop turn instead of assigning connected (which would break it)
            root.wantSocket = false;
            Qt.callLater(() => root.wantSocket = true);
        }
    }
}
