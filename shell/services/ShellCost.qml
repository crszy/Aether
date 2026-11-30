pragma Singleton

// What Aether costs right now, split by part: the shells (Quickshell/Caelestia) and AetherWM separately, GPU
// memory, who else is on the card, and the machine's own RAM. Sampled by modules/aethersettings/cost.ps1
// (a fresh PowerShell per sample: nothing long-lived to leak) and only while a page is showing a number.
import QtQuick
import Quickshell
import Quickshell.Io

Singleton {
    id: root

    readonly property string helper: Quickshell.shellPath("modules/aethersettings/cost.ps1")

    // the shells
    property int shellRamMB: -1
    property int shellCpuPct: -1
    property int shellGpuPct: -1
    // AetherWM
    property int wmRamMB: -1
    property int wmCpuPct: -1
    property int wmGpuPct: -1
    // the card and the machine
    property int gpuPct: -1        // every GPU engine of every process, summed
    property int vramMB: -1        // GPU-local memory in use by everything
    property int vramShellMB: -1
    property int vramWmMB: -1
    property int memPct: -1        // whole machine RAM in use
    property string topName: ""    // busiest process that is not Aether
    property int topGpuPct: -1
    property int helperCount: 0    // the shell's helper children (widget scripts...), already inside shellRam/Cpu/Gpu
    property int helperRamMB: 0
    property bool sampled: false

    // what Aether itself holds: what a game does not get
    readonly property int aetherGpuPct: (shellGpuPct < 0 && wmGpuPct < 0) ? -1
        : Math.max(0, shellGpuPct) + Math.max(0, wmGpuPct)
    readonly property int aetherVramMB: (vramShellMB < 0 && vramWmMB < 0) ? -1
        : Math.max(0, vramShellMB) + Math.max(0, vramWmMB)
    readonly property int otherGpuPct: (gpuPct < 0 || aetherGpuPct < 0) ? -1
        : Math.max(0, gpuPct - aetherGpuPct)
    readonly property int aetherCpuPct: (shellCpuPct < 0 && wmCpuPct < 0) ? -1
        : Math.max(0, shellCpuPct) + Math.max(0, wmCpuPct)
    readonly property int aetherRamMB: (shellRamMB < 0 && wmRamMB < 0) ? -1
        : Math.max(0, shellRamMB) + Math.max(0, wmRamMB)

    // kept for CostStrip and anything else that asks for one number per machine resource
    readonly property int ramMB: aetherRamMB
    readonly property int cpuPct: aetherCpuPct

    // set by the page that is showing a number
    property bool wanted: false

    function num(j, k, def): int {
        const v = Number(j[k]);
        return isFinite(v) ? Math.round(v) : def;
    }

    function parse(out: string): void {
        const t = String(out).trim();
        const i = t.indexOf("{");
        if (i < 0)
            return;
        let j = null;
        try {
            j = JSON.parse(t.slice(i));
        } catch (e) {
            return;
        }
        if (!j)
            return;
        root.shellRamMB = root.num(j, "shellRam", root.shellRamMB);
        root.shellCpuPct = root.num(j, "shellCpu", root.shellCpuPct);
        root.shellGpuPct = root.num(j, "shellGpu", root.shellGpuPct);
        root.wmRamMB = root.num(j, "wmRam", root.wmRamMB);
        root.wmCpuPct = root.num(j, "wmCpu", root.wmCpuPct);
        root.wmGpuPct = root.num(j, "wmGpu", root.wmGpuPct);
        root.gpuPct = root.num(j, "gpu", root.gpuPct);
        root.vramMB = root.num(j, "vram", root.vramMB);
        root.vramShellMB = root.num(j, "vramShell", root.vramShellMB);
        root.vramWmMB = root.num(j, "vramWm", root.vramWmMB);
        root.memPct = root.num(j, "memPct", root.memPct);
        root.topGpuPct = root.num(j, "topGpu", root.topGpuPct);
        root.topName = typeof j.top === "string" ? j.top : "";
        root.helperCount = Math.max(0, root.num(j, "helpers", 0));
        root.helperRamMB = Math.max(0, root.num(j, "helperRam", 0));
        root.sampled = true;
    }

    Timer {
        interval: 8000
        running: root.wanted
        repeat: true
        triggeredOnStart: true

        onTriggered: if (!proc.running)
            proc.running = true
    }

    Process {
        id: proc

        command: ["powershell.exe", "-NoProfile", "-ExecutionPolicy", "Bypass", "-File", root.helper]

        stdout: StdioCollector {
            onStreamFinished: root.parse(this.text)
        }
    }
}
