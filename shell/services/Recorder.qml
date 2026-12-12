pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Io
import Caelestia
import qs.services
import qs.utils

Singleton {
    id: root

    readonly property alias running: props.running
    readonly property alias paused: props.paused
    readonly property alias elapsed: props.elapsed
    property int refCount: 0
    property bool needsStart
    property list<string> startArgs
    property bool needsStop
    property bool needsPause

    readonly property bool isWindows: Qt.platform.os === "windows"
    // Linux: gpu-screen-recorder through `caelestia record`. Windows (Aether): ffmpeg directly (see below).
    // The recording card is only offered when the program is really there: it used to appear and then fail on press.
    readonly property bool supported: probe.ok
    // ffmpeg cannot pause a recording; the pause button is hidden on Windows
    readonly property bool canPause: !isWindows

    function start(extraArgs = []): void {
        if (isWindows) {
            win.start(extraArgs.join(""));
            return;
        }
        needsStart = true;
        startArgs = extraArgs;
        checkProc.running = true;
    }

    function stop(): void {
        if (isWindows) {
            win.stop();
            return;
        }
        needsStop = true;
        checkProc.running = true;
    }

    function togglePause(): void {
        if (isWindows)
            return;
        needsPause = true;
        checkProc.running = true;
    }

    PersistentProperties {
        id: props

        property bool running: false
        property bool paused: false
        property real elapsed: 0 // Might get too large for int

        reloadableId: "recorder"
    }

    QtObject {
        id: probe
        property bool ok: false
    }
    Process {
        id: probeProc

        command: root.isWindows ? ["where.exe", "ffmpeg"] : ["sh", "-c", "command -v gpu-screen-recorder >/dev/null 2>&1"]
        Component.onCompleted: running = true
        onExited: code => probe.ok = code === 0
    }

    // ---- Windows: ffmpeg. Desktop Duplication (ddagrab, 60 fps) when the area is on a monitor of the first GPU,
    // GDI (gdigrab, 30 fps) otherwise; x264 on the CPU (works without a hardware encoder, eg. RX 6400).
    // Flags as Caelestia's: "r" = the focused window instead of the whole monitor, "s" = with the microphone.
    QtObject {
        id: win

        property var outputs: [] // [{idx, x, y, w, h}] from aether-outputs.ps1
        property string file
        property bool withAudio
        property bool windowCapture
        property var pending: null // the ffmpeg command waiting for the folder
        property real startedAt: 0
        property bool stopping

        function even(v): int {
            return Math.max(2, Math.floor(v / 2) * 2);
        }

        function area(region): var {
            const t = Hypr.activeToplevel?.lastIpcObject;
            if (region && t?.at && t?.size)
                return { x: t.at[0], y: t.at[1], w: t.size[0], h: t.size[1] };
            const m = Hypr.focusedMonitor?.lastIpcObject;
            if (m && m.width > 0)
                return { x: m.x, y: m.y, w: m.width, h: m.height };
            const s = Quickshell.screens[0];
            return { x: s?.x ?? 0, y: s?.y ?? 0, w: s?.width ?? 1920, h: s?.height ?? 1080 };
        }

        function command(a, mic): list<string> {
            const w = even(a.w), h = even(a.h);
            const out = outputs.find(o => a.x >= o.x && a.y >= o.y && a.x + w <= o.x + o.w && a.y + h <= o.y + o.h);
            const args = ["ffmpeg", "-hide_banner", "-loglevel", "error", "-y"];
            if (mic)
                args.push("-rtbufsize", "64M", "-f", "dshow", "-i", `audio=${mic}`);
            if (out) {
                const full = a.x === out.x && a.y === out.y && w === out.w && h === out.h;
                const grab = `ddagrab=output_idx=${out.idx}:framerate=60:draw_mouse=1` + (full ? "" : `:offset_x=${a.x - out.x}:offset_y=${a.y - out.y}:video_size=${w}x${h}`);
                args.push("-filter_complex", `${grab},hwdownload,format=bgra,format=yuv420p[v]`, "-map", "[v]");
            } else {
                args.push("-f", "gdigrab", "-framerate", "30", "-draw_mouse", "1", "-offset_x", String(a.x), "-offset_y", String(a.y), "-video_size", `${w}x${h}`, "-i", "desktop");
                args.push("-map", mic ? "1:v" : "0:v", "-pix_fmt", "yuv420p");
            }
            if (mic)
                args.push("-map", "0:a", "-c:a", "aac", "-b:a", "160k");
            // fragmented mp4: still playable if ffmpeg is killed instead of stopped
            args.push("-c:v", "libx264", "-preset", "ultrafast", "-crf", "23", "-movflags", "+frag_keyframe+empty_moov", file);
            return args;
        }

        function start(flags): void {
            if (props.running || ffmpeg.running)
                return;
            const dir = Paths.recsdir.replace(/\//g, "\\");
            const stamp = new Date().toISOString().replace(/[-:]/g, "").replace("T", "_").slice(0, 15);
            file = `${dir}\\recording_${stamp}.mp4`;
            withAudio = flags.includes("s");
            windowCapture = flags.includes("r");
            const mic = withAudio ? (Audio.source?.description || Audio.source?.name || "") : "";
            pending = command(area(windowCapture), mic);
            props.running = true;
            props.paused = false;
            props.elapsed = 0;
            mkdir.command = ["cmd", "/c", "mkdir", dir]; // fails harmlessly when it exists
            mkdir.running = true;
        }

        function launch(cmd): void {
            stopping = false;
            startedAt = Date.now();
            ffmpeg.command = cmd;
            ffmpeg.running = true;
        }

        function stop(): void {
            if (!ffmpeg.running) {
                props.running = false;
                return;
            }
            stopping = true;
            ffmpeg.write("q\n"); // ffmpeg finishes the file and exits
            killTimer.restart();
        }

        Component.onCompleted: if (root.isWindows) outputsProc.running = true
    }

    Process {
        id: outputsProc

        command: ["powershell", "-NoProfile", "-ExecutionPolicy", "Bypass", "-File", Quickshell.shellPath("services/aether-outputs.ps1")]
        stdout: StdioCollector {
            onStreamFinished: win.outputs = text.split(/\r?\n/).map(l => l.trim().split(/\s+/).map(Number)).filter(p => p.length === 5 && !p.some(isNaN)).map(p => ({ idx: p[0], x: p[1], y: p[2], w: p[3], h: p[4] }))
        }
    }

    Process {
        id: mkdir

        onExited: {
            if (win.pending) {
                win.launch(win.pending);
                win.pending = null;
            }
        }
    }

    Process {
        id: ffmpeg

        stdinEnabled: true
        stderr: StdioCollector {
            id: ffErr
        }
        onExited: code => {
            killTimer.stop();
            const quick = Date.now() - win.startedAt < 3000;
            if (!win.stopping && quick && win.withAudio) {
                // the microphone could not be opened: record without it
                console.warn("recorder: ffmpeg failed with the microphone, trying without:", ffErr.text);
                win.withAudio = false;
                // keep the same capture area: a window capture must not become a whole-screen one on the retry
                win.launch(win.command(win.area(win.windowCapture), ""));
                return;
            }
            props.running = false;
            props.paused = false;
            if (win.stopping || !quick)
                Toaster.toast(qsTr("Recording saved"), win.file, "videocam");
            else
                Toaster.toast(qsTr("Recording failed"), (ffErr.text || "ffmpeg exited").trim().split("\n").pop(), "error", Toast.Error);
        }
    }

    Timer {
        id: killTimer

        interval: 6000
        onTriggered: ffmpeg.running = false
    }

    // qs ipc call recorder toggle "" (whole monitor) / "s" (with mic) / "r" (focused window); bindable to a key
    IpcHandler {
        target: "recorder"

        function start(flags: string): void {
            root.start(flags ? [`-${flags}`] : []);
        }
        function stop(): void {
            root.stop();
        }
        function toggle(flags: string): void {
            if (root.running)
                root.stop();
            else
                start(flags);
        }
        function isRunning(): bool {
            return root.running;
        }
        function file(): string {
            return win.file;
        }
        // what start would run, without running it
        function dryRun(flags: string): string {
            const mic = flags.includes("s") ? (Audio.source?.description || Audio.source?.name || "") : "";
            return JSON.stringify({ outputs: win.outputs, area: win.area(flags.includes("r")), cmd: win.command(win.area(flags.includes("r")), mic) });
        }
    }

    // ---- Linux: gpu-screen-recorder through `caelestia record`
    Process {
        id: checkProc

        running: !root.isWindows
        command: ["pidof", "gpu-screen-recorder"]
        onExited: code => {
            const running = code === 0;

            if (running && root.needsStop) {
                commandProc.exec(["caelestia", "record"]);
                props.running = false;
                props.paused = false;
            } else if (running && root.needsPause) {
                commandProc.exec(["caelestia", "record", "-p"]);
                props.paused = !props.paused;
            } else if (!running && root.needsStart) {
                commandProc.exec(["caelestia", "record", ...root.startArgs]);
                props.running = true;
                props.paused = false;
                props.elapsed = 0;
            } else if (running !== props.running && !commandProc.running) {
                // The recording was started/stopped outside the shell (e.g. via
                // keybind), or our command finished without reaching the optimistic state
                props.running = running;
                props.paused = false;
                props.elapsed = 0;
            }

            root.needsStart = false;
            root.needsStop = false;
            root.needsPause = false;
        }
    }

    Process {
        id: commandProc

        // The command owns the transition: `caelestia record` blocks on slurp for
        // region captures, and waits for the recorder to finalise the file when
        // stopping. Reconcile once it has actually finished.
        onExited: checkProc.running = true
    }

    // Only poll while something is showing the state, i.e. the utilities drawer is open
    Timer {
        interval: 1000
        running: root.refCount > 0 && !root.isWindows
        repeat: true
        triggeredOnStart: true

        onTriggered: checkProc.running = true
    }

    Connections {
        function onSecondsChanged(): void {
            props.elapsed++;
        }

        enabled: props.running && !props.paused
        target: Time
    }
}
