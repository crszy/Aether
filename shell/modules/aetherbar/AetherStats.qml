// Aether shell (AGPL-3.0-or-later). CPU, memory and GPU use for the ring widgets, the notch and the side rail.
// Only runs while something shows it (users > 0): a piece adds itself in Component.onCompleted and takes itself
// off in Component.onDestruction. CPU and memory come from Windows' own counters (FsUtils.systemStats), the GPU
// from nvidia-smi when there is one (no NVIDIA card: gpu stays -1 and the GPU ring hides). History keeps the
// last 30 samples (one a second at 2 s = the last minute) for the sparklines.
pragma Singleton
import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Windows as Win

Singleton {
    id: root

    property int users: 0
    readonly property bool running: users > 0

    property int cpu: 0
    property int ram: 0
    property real ramUsedGb: 0
    property real ramTotalGb: 0
    property var cpuHist: []
    property var ramHist: []
    property var gpuHist: []
    property string cpuName: ""
    property int cores: 0
    property int threads: 0

    property bool gpuChecked: false
    property string gpuSource: ""   // "nvidia" | "counter" | "none" (declared here: the Timer below reads it)
    property bool hasGpu: false
    property int gpu: -1
    property real gpuMemUsed: 0     // GB
    property real gpuMemTotal: 0
    property int gpuTemp: 0
    property string gpuName: ""

    property var last: null
    readonly property int histLen: 30

    function push(list, v) {
        const l = list.slice();
        l.push(v);
        while (l.length > histLen)
            l.shift();
        return l;
    }

    Timer {
        running: root.running
        interval: 2000
        repeat: true
        triggeredOnStart: true
        onTriggered: {
            const s = Win.FsUtils.systemStats();
            if (s && s.total) {
                if (root.last) {
                    const busy = (s.kernel - root.last.kernel) + (s.user - root.last.user);
                    const idle = s.idle - root.last.idle;
                    if (busy > 0)
                        root.cpu = Math.max(0, Math.min(100, Math.round((1 - idle / busy) * 100)));
                }
                root.last = { idle: s.idle, kernel: s.kernel, user: s.user };
                root.ram = Math.round((1 - s.available / s.total) * 100);
                root.ramTotalGb = s.total / 1073741824;
                root.ramUsedGb = (s.total - s.available) / 1073741824;
                root.cpuHist = root.push(root.cpuHist, root.cpu);
                root.ramHist = root.push(root.ramHist, root.ram);
            }
            // nvidia-smi is tried once; if it is missing (AMD / Intel) the Windows GPU counters take over
            if (!root.gpuChecked) {
                root.gpuChecked = true;
                gpuProc.running = true;
            } else if (root.gpuSource === "nvidia" && !gpuProc.running) {
                gpuProc.running = true;
            } else if (root.gpuSource === "counter" && !winGpu.running) {
                winGpu.running = true;
            }
            if (root.cpuName === "" && !cpuProc.running && root.cpuTries < 4) {
                // a failed probe must not block the name for the whole session, but do not respawn PowerShell every tick
                root.cpuTries++;
                cpuProc.running = true;
            }
        }
    }
    property int cpuTries: 0

    Process {
        id: gpuProc
        command: ["nvidia-smi", "--query-gpu=utilization.gpu,memory.used,memory.total,temperature.gpu,name", "--format=csv,noheader,nounits"]
        stdout: StdioCollector {
            onStreamFinished: {
                const line = text.split("\n")[0] || "";
                const f = line.split(",").map(x => x.trim());
                if (f.length < 5 || isNaN(Number(f[0]))) {
                    root.useCounters();
                    return;
                }
                root.hasGpu = true;
                root.gpuSource = "nvidia";
                root.gpu = Number(f[0]);
                root.gpuMemUsed = Number(f[1]) / 1024;
                root.gpuMemTotal = Number(f[2]) / 1024;
                root.gpuTemp = Number(f[3]);
                root.gpuName = f.slice(4).join(",");
                root.gpuHist = root.push(root.gpuHist, root.gpu);
            }
        }
        onExited: code => {
            if (code !== 0)
                root.useCounters();
        }
        onRunningChanged: {
            // a missing nvidia-smi never starts: fall back without waiting for an exit code
            if (!running && root.gpuSource === "")
                root.useCounters();
        }
    }

    function useCounters() {
        if (gpuSource === "nvidia" || gpuSource === "counter")
            return;
        gpuSource = "counter";
        if (!winGpu.running)
            winGpu.running = true;
    }

    // AMD / Intel / any GPU: Windows' own GPU engine counters (3D engine load, dedicated memory), one line every 2 s
    Process {
        id: winGpu
        running: false
        command: ["powershell.exe", "-NoProfile", "-NonInteractive", "-Command",
            "$ErrorActionPreference='SilentlyContinue';" +
            "$n=(Get-CimInstance Win32_VideoController | Where-Object { $_.AdapterRAM -gt 0 } | Sort-Object AdapterRAM -Descending | Select-Object -First 1).Name;" +
            "while($true){" +
            "$u=(Get-Counter '\\GPU Engine(*engtype_3D)\\Utilization Percentage').CounterSamples | Measure-Object CookedValue -Sum;" +
            "$m=(Get-Counter '\\GPU Adapter Memory(*)\\Dedicated Usage').CounterSamples | Measure-Object CookedValue -Maximum;" +
            "[Console]::Out.WriteLine(('{0}|{1}|{2}' -f [math]::Round([math]::Min(100,$u.Sum)),[math]::Round($m.Maximum/1MB),$n));" +
            "[Console]::Out.Flush(); Start-Sleep -Seconds 2 }"]
        stdout: SplitParser {
            onRead: data => {
                const f = data.trim().split("|");
                const u = Number(f[0]);
                if (f.length < 3 || isNaN(u))
                    return;
                root.hasGpu = true;
                root.gpu = u;
                root.gpuMemUsed = Number(f[1]) / 1024;
                if (f[2])
                    root.gpuName = f.slice(2).join("|");
                root.gpuHist = root.push(root.gpuHist, root.gpu);
            }
        }
        onExited: code => {
            if (!root.hasGpu)
                root.gpuSource = "none";
        }
    }
    onRunningChanged: if (!running && winGpu.running) winGpu.running = false

    // the CPU's name and core / thread counts, once
    Process {
        id: cpuProc
        command: ["powershell", "-NoProfile", "-NonInteractive", "-Command",
            "$c = Get-CimInstance Win32_Processor | Select-Object -First 1; \"$($c.Name.Trim())|$($c.NumberOfCores)|$($c.NumberOfLogicalProcessors)\""]
        stdout: StdioCollector {
            onStreamFinished: {
                const f = text.trim().split("|");
                if (f.length >= 3) {
                    root.cpuName = f[0].replace(/\s+/g, " ");
                    root.cores = Number(f[1]) || 0;
                    root.threads = Number(f[2]) || 0;
                }
            }
        }
    }
}
