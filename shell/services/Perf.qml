pragma Singleton

// Performance mode: the one thing a settings panel can actually do about the numbers — stop the desktop from
// spending frames. Balanced turns off the window-move animation (the heaviest one: it animates every app window);
// Aggressive turns every AetherWM animation off and the panel turns its own effects off with it.
// The commands are the same ones the CLI takes: aetherwmc animation [-a <type>] enable|disable.
import QtQuick
import Quickshell
import Quickshell.Io

Singleton {
    id: root

    readonly property string cli: (Quickshell.env("LOCALAPPDATA") || "") + "\\AetherShell\\aetherwm\\bin\\aetherwmc.exe"
    readonly property string parkScript: Quickshell.shellPath("modules/aethersettings/park.ps1")
    readonly property string switchScript: Quickshell.shellPath("modules/aethersettings/switch-shell.ps1")
    readonly property var plans: ({
        off: [["animation", "enable"], ["animation", "-a", "workspace", "enable"], ["animation", "-a", "movement", "enable"]],
        balanced: [["animation", "enable"], ["animation", "-a", "workspace", "enable"], ["animation", "-a", "movement", "disable"]],
        aggressive: [["animation", "disable"]]
    })

    property string last: ""      // what happened last, shown under the buttons
    property var queue: []
    property bool busy: false

    function apply(mode: string): void {
        const plan = root.plans[mode] || [];
        root.queue = plan.slice();
        if (root.queue.length === 0) {
            root.last = "Nothing to change";
            return;
        }
        root.busy = true;
        root.last = "Applying " + mode + "…";
        root.step();
    }

    // Park: stop the shell itself. Every switch above still leaves a QML desktop running (~150 MB, and this window
    // is most of the ~600 MB while it is open); parking leaves AetherWM alone - 27 MB, 0 % CPU, 0 % GPU - and a
    // one-shot task brings the shell back after `hours`. Nothing is stopped if that task cannot be created.
    function park(hours: int): void {
        root.busy = true;
        root.last = "Parking - Aether comes back in " + hours + " h";
        parkProc.command = ["powershell.exe", "-NoProfile", "-ExecutionPolicy", "Bypass", "-File", root.parkScript, "-Hours", String(hours)];
        parkProc.running = true;
    }

    // switch the whole desktop to another Quickshell config (the lite shell lives in ~/.config/quickshell/lite)
    function switchToLite(): void {
        root.busy = true;
        root.last = "Switching to Aether Lite - this window closes with the shell";
        switchProc.command = ["powershell.exe", "-NoProfile", "-ExecutionPolicy", "Bypass", "-File", root.switchScript, "-To", "lite"];
        switchProc.running = true;
    }

    function step(): void {
        if (root.queue.length === 0) {
            root.busy = false;
            return;
        }
        const args = root.queue.shift();
        proc.command = [root.cli].concat(args);
        proc.running = true;
    }

    Process {
        id: switchProc
        running: false
        stdout: StdioCollector {}
        stderr: StdioCollector {
            onStreamFinished: if (this.text.trim().length > 0)
                root.last = this.text.trim().split("\n")[0]
        }
        onExited: function (code) {
            if (code !== 0)
                root.busy = false;
        }
    }

    Process {
        id: parkProc
        running: false
        stdout: StdioCollector {}
        stderr: StdioCollector {
            onStreamFinished: if (this.text.trim().length > 0)
                root.last = this.text.trim().split("\n")[0]
        }
        onExited: function (code) {
            root.busy = false;
            root.last = code === 0 ? "Parked - AetherWM keeps tiling; the shell returns on its own"
                : "Could not schedule the restore, nothing was stopped (" + root.last + ")";
        }
    }

    Process {
        id: proc
        running: false
        stderr: StdioCollector {}
        stdout: StdioCollector {
            onStreamFinished: if (this.text.trim().length > 0)
                root.last = this.text.trim().split("\n")[0]
        }
        onExited: function (code) {
            if (code !== 0)
                root.last = "aetherwmc exited " + code;
            root.step();
        }
    }
}
