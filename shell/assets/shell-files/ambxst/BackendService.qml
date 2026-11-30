import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Hyprland
import Quickshell.Services.SystemTray
import Quickshell.Windows as Win

pragma Singleton

// Windows build of Ambxst's BackendService (put here by the Aether store's installer).
// On Linux this file talks to Ambxst's Go helper program (`ambxst`) over a Unix socket. That helper
// does not exist on Windows, so this version answers the same requests in-process instead:
//   - compositor.*    from Quickshell.Hyprland (Aether's Windows window manager): workspaces,
//                     windows, monitors, and dispatches such as "workspace 3" or "closewindow"
//   - systemmonitor   CPU / RAM from Windows' counters, GPU / disks / names from one PowerShell loop
//                     that only runs while the dashboard's metrics tab is open
//   - clipboard.*     Quickshell.Windows' clipboard history
//   - config.states*  the same states.json Ambxst keeps on Linux
//   - weather.get     open-meteo, like the Linux helper
//   - nightlight.*    Windows' own night light
//   - network.status  Quickshell.Windows' network state
// Anything else answers with an error so callers skip it instead of waiting forever.
// The public API matches the Linux file: call, notify, addSubscription, setSubscriptionActive,
// removeSubscription.
Singleton {
    id: root

    readonly property string socketPath: ""
    property bool connected: true
    property bool socketAvailable: true

    property var subscriptions: ({})
    property int nextSubId: 1

    readonly property var _async: ({ async: true })
    readonly property string _unsupported: "not available on Windows"

    // ---------------------------------------------------------------- public API

    function call(method, params, callback) {
        if (!params) params = {};
        let res = null;
        let err = null;
        try {
            res = root._handle(method, params, (r, e) => {
                if (callback) Qt.callLater(() => callback(r === undefined ? null : r, e || null));
            });
        } catch (e) {
            err = String(e);
        }
        if (res === root._async) return;
        if (res && res.__error) { err = res.__error; res = null; }
        if (callback) {
            const r = res === undefined ? null : res;
            Qt.callLater(() => callback(r, err));
        }
    }

    function notify(method, params) {
        root.call(method, params, undefined);
    }

    function addSubscription(services, callback) {
        const key = root.nextSubId++;
        root.subscriptions[key] = { services: services || [], callback: callback, active: true };
        Qt.callLater(() => root._subscribed(key));
        return key;
    }

    function setSubscriptionActive(key, active) {
        const sub = root.subscriptions[key];
        if (!sub) return;
        const was = sub.active;
        sub.active = active;
        if (active && !was) Qt.callLater(() => root._subscribed(key));
        root._updateMonitor();
    }

    function removeSubscription(key) {
        delete root.subscriptions[key];
        root._updateMonitor();
    }

    // ---------------------------------------------------------------- event plumbing

    function _wants(sub, service) {
        return sub.services.some(s => service === s || service.startsWith(s + "."));
    }

    function _emit(service, data) {
        const keys = Object.keys(root.subscriptions);
        for (let i = 0; i < keys.length; i++) {
            const sub = root.subscriptions[keys[i]];
            if (!sub || !sub.active || !sub.callback || !root._wants(sub, service)) continue;
            try {
                sub.callback(service, data);
            } catch (e) {
                console.warn("BackendService(win): subscriber failed for", service, e);
            }
        }
    }

    // a new or re-activated subscription gets the current state right away, like the Linux helper does
    function _subscribed(key) {
        const sub = root.subscriptions[key];
        if (!sub || !sub.active || !sub.callback) return;
        const send = (service, data) => { try { sub.callback(service, data); } catch (e) {} };
        if (sub.services.indexOf("compositor") >= 0) send("compositor.state", root._compositorState());
        if (sub.services.indexOf("nightlight") >= 0) send("nightlight.state", root._nightLight());
        if (sub.services.indexOf("systemmonitor") >= 0) {
            if (root._static) send("systemmonitor.static", root._static);
            root._updateMonitor();
        }
    }

    // ---------------------------------------------------------------- request handling

    function _handle(method, p, done) {
        const dot = method.indexOf(".");
        const svc = dot >= 0 ? method.substring(0, dot) : method;
        const fn = dot >= 0 ? method.substring(dot + 1) : "";

        switch (svc) {
        case "compositor":
            if (fn === "state") return root._compositorState();
            if (fn === "dispatch") return root._dispatch(p.args || []);
            if (fn === "eval") return {};
            break;
        case "systemmonitor":
            if (fn === "configure") {
                if (p.interval_ms) root._interval = Math.max(500, p.interval_ms);
                if (p.disks) root._disks = p.disks;
                return { ok: true };
            }
            break;
        case "config":
            return root._configCall(fn, p);
        case "weather":
            if (fn === "get") { root._weather(p.location || "", done); return root._async; }
            break;
        case "clipboard":
            return root._clipboardCall(fn, p);
        case "nightlight":
            return root._nightLightCall(fn, p);
        case "network":
            if (fn === "status") return root._networkStatus();
            if (fn === "networks") return [];
            if (fn === "enable") { Win.Network.setWifiRadioEnabled(p.enabled !== false); return { ok: true }; }
            if (fn === "disconnect") { Win.Network.disconnectActive(); return { ok: true }; }
            if (fn === "connect") { Win.Network.connectToNetwork(p.ssid || "", p.password || ""); return { ok: true }; }
            break;
        case "caffeine":
            if (fn === "get") return { inhibit: root._caffeine };
            if (fn === "set" || fn === "toggle") {
                root._caffeine = fn === "toggle" ? !root._caffeine : (p.inhibit === true || p.enabled === true);
                root._emit("caffeine.state", { inhibit: root._caffeine });
                return { inhibit: root._caffeine };
            }
            break;
        case "gamemode":
            if (fn === "get") return { active: false, enabled: false };
            break;
        case "powerprofile":
            if (fn === "current" || fn === "available") return { available: false, backend: "", profile: "", profiles: [] };
            break;
        case "keystore":
            if (fn === "list") return [];
            break;
        case "recorder":
            if (fn === "status") return { recording: false, paused: false };
            if (fn === "dir") return { dir: (Quickshell.env("USERPROFILE") || "") + "/Videos" };
            break;
        case "screenshot":
            if (fn === "dir") return { dir: (Quickshell.env("USERPROFILE") || "") + "/Pictures/Screenshots" };
            break;
        case "sleep":
            if (fn === "setCommands") return { ok: true };
            break;
        case "mods":
            if (fn === "list") return [];
            break;
        case "axctl":
            if (fn === "call") return root._axctl(String(p.method || ""), p.params || {});
            break;
        }
        return { __error: root._unsupported };
    }

    // ---------------------------------------------------------------- compositor

    function _monName(m) {
        return m ? String(m.name || m.id) : "";
    }

    function _compositorState() {
        const mons = Hyprland.monitors.values || [];
        const wss = Hyprland.workspaces.values || [];
        const tls = Hyprland.toplevels.values || [];
        const fm = Hyprland.focusedMonitor;
        const at = Hyprland.activeToplevel;

        const monitors = mons.map(m => {
            const ipc = m.lastIpcObject || {};
            const aw = m.activeWorkspace ? String(m.activeWorkspace.id) : "";
            return {
                id: root._monName(m),
                name: root._monName(m),
                is_focused: m === fm || m.focused === true,
                width: m.width,
                height: m.height,
                refresh_rate: ipc.refreshRate || 60,
                scale: m.scale || 1,
                metadata: { x: m.x, y: m.y, active_workspace: aw, visible_workspace: aw }
            };
        });

        const workspaces = wss.filter(w => w.id > 0).map(w => {
            const mon = root._monName(w.monitor);
            const active = w.monitor && w.monitor.activeWorkspace === w;
            return {
                id: String(w.id),
                name: w.name || String(w.id),
                is_active: !!(active || w.active),
                monitor_id: mon,
                metadata: { index: w.id, monitor_id: mon, layout: "" }
            };
        });

        const windows = tls.map(t => {
            const ipc = t.lastIpcObject || {};
            const atPos = ipc.at || [0, 0];
            const size = ipc.size || [0, 0];
            return {
                id: "0x" + t.address,
                app_id: ipc.class || "",
                title: t.title || ipc.title || "",
                workspace_id: t.workspace ? String(t.workspace.id) : "",
                is_focused: t === at || t.activated === true,
                is_floating: ipc.floating === true,
                is_fullscreen: !!ipc.fullscreen,
                is_hidden: ipc.minimized === true,
                metadata: {
                    monitor_id: root._monName(t.monitor),
                    x: atPos[0], y: atPos[1], width: size[0], height: size[1],
                    is_visible: ipc.minimized !== true
                }
            };
        });

        return { windows: windows, workspaces: workspaces, monitors: monitors, overview_open: false };
    }

    function _addr(a) {
        const s = String(a || "");
        return s.startsWith("address:") ? s : "address:" + (s.startsWith("0x") ? s : "0x" + s);
    }

    // Ambxst turns Hyprland dispatches into axctl argument lists (AxctlService.dispatch); turn them back
    function _dispatch(args) {
        const a = args.map(x => String(x));
        const k = a.slice(0, 2).join(" ");
        let req = "";
        if (k === "system get-compositor") return { exit_code: 0, stdout: "hyprland" };
        if (k === "system execute") req = a.slice(2).join(" ");
        else if (k === "workspace switch") req = "workspace " + (a[2] || "");
        else if (k === "workspace toggle-special") req = "togglespecialworkspace" + (a[2] ? " " + a[2] : "");
        else if (k === "window close") req = a[2] ? "closewindow " + root._addr(a[2]) : "killactive";
        else if (k === "window focus") req = "focuswindow " + root._addr(a[2]);
        else if (k === "window move-to-workspace-silent") req = "movetoworkspacesilent " + a[2] + (a[3] ? "," + root._addr(a[3]) : "");
        else if (k === "window fullscreen") req = "fullscreen " + (a[2] === "1" ? "1" : "0");
        else if (k === "monitor focus") req = "focusmonitor " + (a[2] || "");
        else if (k === "layout list") return { items: [], active: "", compositor: "hyprland" };
        else if (k === "overview toggle" || a[0] === "layout") return { exit_code: 0, stdout: "" };
        else return { exit_code: 1, stdout: "", error: root._unsupported };
        if (req) Hyprland.dispatch(req);
        root._compositorDirty();
        return { exit_code: 0, stdout: "" };
    }

    property string _lastCompositor: ""
    function _compositorDirty() { compositorDebounce.restart(); }

    Timer {
        id: compositorDebounce
        interval: 60
        onTriggered: {
            const st = root._compositorState();
            const s = JSON.stringify(st);
            if (s === root._lastCompositor) return;
            root._lastCompositor = s;
            root._emit("compositor.state", st);
        }
    }

    Connections {
        target: Hyprland
        function onRawEvent(event) { root._compositorDirty(); }
        function onFocusedWorkspaceChanged() { root._compositorDirty(); }
        function onFocusedMonitorChanged() { root._compositorDirty(); }
        function onActiveToplevelChanged() { root._compositorDirty(); }
    }

    // titles and moves don't always raise an event; a cheap check catches them (only sends when something changed)
    Timer {
        interval: 1500
        running: true
        repeat: true
        onTriggered: root._compositorDirty()
    }

    // ---------------------------------------------------------------- system monitor

    property int _interval: 2000
    property var _disks: ["/"]
    property var _static: null
    property var _cpuLast: null
    property int _gpu: 0
    property var _diskPct: ({})
    readonly property string _sysDrive: (Quickshell.env("SystemDrive") || "C:").charAt(0).toUpperCase()

    property bool _monitorOn: false
    function _updateMonitor() {
        const keys = Object.keys(root.subscriptions);
        let on = false;
        for (let i = 0; i < keys.length; i++) {
            const sub = root.subscriptions[keys[i]];
            if (sub && sub.active && sub.services.indexOf("systemmonitor") >= 0) { on = true; break; }
        }
        root._monitorOn = on;
    }

    function _vendor(name) {
        const n = String(name).toLowerCase();
        if (n.indexOf("nvidia") >= 0) return "nvidia";
        if (n.indexOf("amd") >= 0 || n.indexOf("radeon") >= 0) return "amd";
        if (n.indexOf("intel") >= 0) return "intel";
        return "unknown";
    }

    function _driveOf(path) {
        const m = String(path).match(/([A-Za-z]):/);
        return m ? m[1].toUpperCase() : root._sysDrive;
    }

    Timer {
        running: root._monitorOn
        interval: root._interval
        repeat: true
        triggeredOnStart: true
        onTriggered: {
            const s = Win.FsUtils.systemStats();
            if (!s || !s.total) return;
            let cpu = 0;
            if (root._cpuLast) {
                const busy = (s.kernel - root._cpuLast.kernel) + (s.user - root._cpuLast.user);
                const idle = s.idle - root._cpuLast.idle;
                if (busy > 0) cpu = Math.max(0, Math.min(100, (1 - idle / busy) * 100));
            }
            root._cpuLast = { idle: s.idle, kernel: s.kernel, user: s.user };
            const disk = {};
            for (let i = 0; i < root._disks.length; i++) {
                const d = root._disks[i];
                disk[d] = root._diskPct[root._driveOf(d)] || 0;
            }
            const gpuCount = root._static ? root._static.gpu_count : 0;
            const usages = [];
            const temps = [];
            for (let i = 0; i < gpuCount; i++) { usages.push(i === 0 ? root._gpu : 0); temps.push(-1); }
            root._emit("systemmonitor", {
                cpu: { usage: cpu, temp: -1 },
                ram: {                                   // KiB, as on Linux
                    usage: (1 - s.available / s.total) * 100,
                    total: s.total / 1024,
                    used: (s.total - s.available) / 1024,
                    available: s.available / 1024
                },
                disk: { usage: disk },
                gpu: { usages: usages, temps: temps }
            });
        }
    }

    // names once, then GPU load and disk use every 2 s, only while someone watches the metrics
    Process {
        id: sysProc
        running: root._monitorOn
        command: ["powershell.exe", "-NoProfile", "-NonInteractive", "-Command",
            "$ErrorActionPreference='SilentlyContinue';" +
            "$c=(Get-CimInstance Win32_Processor | Select-Object -First 1).Name;" +
            "$g=@(Get-CimInstance Win32_VideoController | Where-Object { $_.AdapterRAM -gt 0 } | Sort-Object AdapterRAM -Descending | ForEach-Object { $_.Name });" +
            "[Console]::Out.WriteLine('S|' + \"$c\".Trim() + '|' + ($g -join ';')); [Console]::Out.Flush();" +
            "while($true){" +
            "$u=(Get-Counter '\\GPU Engine(*engtype_3D)\\Utilization Percentage').CounterSamples | Measure-Object CookedValue -Sum;" +
            "$d=@(Get-CimInstance Win32_LogicalDisk -Filter 'DriveType=3' | Where-Object { $_.Size -gt 0 } | ForEach-Object { $_.DeviceID.Substring(0,1) + '=' + [math]::Round(100 - $_.FreeSpace * 100 / $_.Size) });" +
            "[Console]::Out.WriteLine('L|' + [math]::Round([math]::Min(100, [double]$u.Sum)) + '|' + ($d -join ';')); [Console]::Out.Flush();" +
            "Start-Sleep -Seconds 2 }"]
        stdout: SplitParser {
            onRead: data => {
                const f = data.trim().split("|");
                if (f[0] === "S" && f.length >= 3) {
                    const names = f[2] ? f[2].split(";").filter(x => x) : [];
                    root._static = {
                        cpu_model: f[1].replace(/\s+/g, " "),
                        gpu_names: names,
                        gpu_vendors: names.map(n => root._vendor(n)),
                        gpu_count: names.length,
                        disk_types: {}
                    };
                    root._emit("systemmonitor.static", root._static);
                } else if (f[0] === "L" && f.length >= 3) {
                    root._gpu = Number(f[1]) || 0;
                    const pct = {};
                    (f[2] || "").split(";").forEach(x => {
                        const kv = x.split("=");
                        if (kv.length === 2) pct[kv[0].toUpperCase()] = Number(kv[1]) || 0;
                    });
                    root._diskPct = pct;
                }
            }
        }
    }

    // ---------------------------------------------------------------- saved state (config.states*)

    property var _states: null

    FileView {
        id: statesFile
        path: Quickshell.statePath("states.json")
        blockLoading: true
        printErrors: false
    }

    function _loadStates() {
        if (root._states !== null) return root._states;
        let st = {};
        try {
            const t = statesFile.text();
            if (t && t.trim()) st = JSON.parse(t);
        } catch (e) {
            st = {};
        }
        root._states = (st && typeof st === "object") ? st : {};
        return root._states;
    }

    function _saveStates() {
        statesFile.setText(JSON.stringify(root._states, null, 2));
    }

    function _configCall(fn, p) {
        const st = root._loadStates();
        if (fn === "statesGet") return JSON.parse(JSON.stringify(st));
        if (fn === "stateGet") return st[p.key] === undefined ? null : st[p.key];
        if (fn === "stateSet") { st[p.key] = p.value; root._saveStates(); return { ok: true }; }
        if (fn === "statesSet") {
            const d = p.data || {};
            Object.keys(d).forEach(k => st[k] = d[k]);
            root._saveStates();
            return { ok: true };
        }
        return { __error: root._unsupported };
    }

    // ---------------------------------------------------------------- weather (open-meteo)

    function _get(url, done) {
        const x = new XMLHttpRequest();
        x.onreadystatechange = () => {
            if (x.readyState !== XMLHttpRequest.DONE) return;
            if (x.status !== 200) { done(null, "HTTP " + x.status); return; }
            try { done(JSON.parse(x.responseText), null); } catch (e) { done(null, String(e)); }
        };
        x.open("GET", url);
        x.send();
    }

    function _weather(location, done) {
        const forecast = (lat, lon) => root._get(
            "https://api.open-meteo.com/v1/forecast?latitude=" + lat + "&longitude=" + lon +
            "&current_weather=true&daily=weathercode,temperature_2m_max,temperature_2m_min,sunrise,sunset&timezone=auto",
            (r, e) => done(e ? null : r, e));
        const ll = location.match(/^\s*(-?\d+(\.\d+)?)\s*,\s*(-?\d+(\.\d+)?)\s*$/);
        if (ll) { forecast(ll[1], ll[3]); return; }
        if (location) {
            root._get("https://geocoding-api.open-meteo.com/v1/search?count=1&name=" + encodeURIComponent(location.split(",")[0].trim()),
                (r, e) => {
                    const hit = r && r.results && r.results[0];
                    if (!hit) { done(null, e || "location not found: " + location); return; }
                    forecast(hit.latitude, hit.longitude);
                });
            return;
        }
        // no location set: rough position from the IP address, as the Linux helper does
        root._get("https://ipinfo.io/json", (r, e) => {
            const loc = r && r.loc ? String(r.loc).split(",") : [];
            if (loc.length === 2) { forecast(loc[0], loc[1]); return; }
            root._get("https://ipapi.co/json/", (r2, e2) => {
                if (!r2 || r2.latitude === undefined) { done(null, e2 || e || "no location"); return; }
                forecast(r2.latitude, r2.longitude);
            });
        });
    }

    // ---------------------------------------------------------------- clipboard

    function _clipItems() {
        const lines = Win.Clipboard.entries || [];
        const out = [];
        for (let i = 0; i < lines.length; i++) {
            const tab = lines[i].indexOf("\t");
            if (tab < 0) continue;
            const id = Number(lines[i].substring(0, tab));
            const text = lines[i].substring(tab + 1);
            const img = /^\[\[ binary data \d+x\d+ \]\]$/.test(text);
            out.push({
                id: id,
                preview: text,
                mime_type: img ? "image/png" : "text/plain",
                is_image: img ? 1 : 0,
                content_hash: String(id),
                size: text.length,
                created_at: 0,
                pinned: 0,
                alias: "",
                display_index: i
            });
        }
        return out;
    }

    function _clipboardCall(fn, p) {
        const C = Win.Clipboard;
        switch (fn) {
        case "list": return root._clipItems();
        case "getContent": {
            const it = root._clipItems().find(x => x.id === Number(p.id));
            return { content: it ? it.preview : "" };
        }
        case "copy": C.copy(Number(p.id)); return { ok: true };
        case "copyText": C.copyText(String(p.text || p.content || "")); return { ok: true };
        case "copyFile": return C.copyImageFile(String(p.path || "")) ? { ok: true } : { __error: "copy failed" };
        case "delete": C.deleteEntry(Number(p.id)); return { ok: true };
        case "clear": C.wipe(); return { ok: true };
        case "imagePath": {
            const path = C.imagePath(Number(p.id));
            return path ? { path: path } : { __error: "no image" };
        }
        case "dataUrl": {
            const path = C.imagePath(Number(p.id));
            return path ? { data_url: "file:///" + path.replace(/^\/+/, "") } : { __error: "no image" };
        }
        case "liveMimes": return [];
        case "togglePin": case "setAlias": case "reorder": case "swap": case "setTmpMode":
            return { ok: true };
        }
        return { __error: root._unsupported };
    }

    Connections {
        target: Win.Clipboard
        function onEntriesChanged() { root._emit("clipboard.refresh", {}); }
    }

    // ---------------------------------------------------------------- night light

    property bool _nlActive: false
    property int _nlTemp: 4000
    property bool _caffeine: false

    function _nightLight() { return { active: root._nlActive, temp: root._nlTemp }; }

    function _applyNightLight() {
        if (root._nlActive) Win.NightLight.enable(root._nlTemp);
        else Win.NightLight.disable();
        root._emit("nightlight.state", root._nightLight());
    }

    function _nightLightCall(fn, p) {
        if (fn === "get") return root._nightLight();
        if (fn === "toggle") { root._nlActive = !root._nlActive; root._applyNightLight(); return root._nightLight(); }
        if (fn === "set") {
            if (p.enabled !== undefined) root._nlActive = p.enabled === true;
            if (p.temp !== undefined && p.temp > 0) root._nlTemp = p.temp;
            root._applyNightLight();
            return root._nightLight();
        }
        return { __error: root._unsupported };
    }

    // ---------------------------------------------------------------- axctl: apps, icons, tray

    // On Linux `axctl` (another helper) lists .desktop apps and tray icons. Here: Quickshell's DesktopEntries
    // (the Start menu) and Aether's Windows tray.
    function _app(e) {
        return {
            id: e.id,
            name: e.name,
            genericName: e.genericName || "",
            comment: e.comment || "",
            icon: e.icon || "",
            exec: e.execString || "",
            terminal: e.runInTerminal === true,
            categories: e.categories || [],
            keywords: e.keywords || []
        };
    }

    function _apps() {
        return (DesktopEntries.applications.values || []).filter(e => !e.noDisplay).map(e => root._app(e))
            .sort((a, b) => a.name.localeCompare(b.name));
    }

    function _searchApps(query, limit) {
        const q = String(query || "").toLowerCase().trim();
        const all = root._apps();
        if (!q) return all.slice(0, limit || all.length);
        const scored = [];
        for (let i = 0; i < all.length; i++) {
            const a = all[i];
            const n = a.name.toLowerCase();
            let s = -1;
            if (n === q) s = 100;
            else if (n.startsWith(q)) s = 80;
            else if (n.split(/[\s\-_.]+/).some(w => w.startsWith(q))) s = 60;
            else if (n.indexOf(q) >= 0) s = 40;
            else if ((a.keywords || []).some(k => String(k).toLowerCase().indexOf(q) >= 0) || a.genericName.toLowerCase().indexOf(q) >= 0) s = 20;
            else {
                let j = 0;                                   // letters in order ("vsc" -> Visual Studio Code)
                for (let c = 0; c < n.length && j < q.length; c++) if (n[c] === q[j]) j++;
                if (j === q.length) s = 10;
            }
            if (s >= 0) scored.push({ a: a, s: s });
        }
        scored.sort((x, y) => y.s - x.s || x.a.name.localeCompare(y.a.name));
        return scored.slice(0, limit || 10).map(x => x.a);
    }

    function _icon(name) {
        if (!name) return "";
        const s = String(name);
        if (s.indexOf("://") >= 0) return s;
        if (/^[A-Za-z]:[\\/]/.test(s)) return "file:///" + s.replace(/\\/g, "/");
        return "image://icon/" + s;
    }

    function _trayItem(id) {
        const v = SystemTray.items.values || [];
        for (let i = 0; i < v.length; i++) if (v[i].id === id) return v[i];
        return null;
    }

    function _trayList() {
        return (SystemTray.items.values || []).filter(t => t.status !== Status.Passive).map(t => ({
            id: t.id,
            title: t.title || t.id,
            iconName: "",
            iconPath: t.icon || "",
            toolTipTitle: t.tooltipTitle || "",
            toolTip: t.tooltipDescription || "",
            itemIsMenu: t.onlyMenu === true,
            menu: false                       // no in-shell menu: right click opens the app's own Windows menu
        }));
    }

    function _axctl(m, p) {
        switch (m) {
        case "Application.Top":
        case "Application.List": {
            const all = root._apps();
            return p.limit > 0 ? all.slice(0, p.limit) : all;
        }
        case "Application.Search": return root._searchApps(p.query, p.limit);
        case "Application.Launch": {
            const e = DesktopEntries.byId(String(p.id || ""));
            if (!e) return { __error: "no such app: " + p.id };
            e.execute();
            return { ok: true };
        }
        case "Icon.Resolve": return { path: root._icon(p.name) };
        case "Icon.ResolveMany": {
            const out = {};
            (p.names || []).forEach(n => out[n] = root._icon(n));
            return out;
        }
        case "Tray.List": return root._trayList();
        case "Tray.Activate": { const t = root._trayItem(p.id); if (t) t.activate(); return { ok: !!t }; }
        case "Tray.SecondaryActivate": { const t = root._trayItem(p.id); if (t) t.secondaryActivate(); return { ok: !!t }; }
        case "Tray.ContextMenu": { const t = root._trayItem(p.id); if (t) t.display(null, p.x || 0, p.y || 0); return { ok: !!t }; }
        case "Tray.Scroll": { const t = root._trayItem(p.id); if (t) t.scroll(p.delta || 0, p.orientation === "horizontal"); return { ok: !!t }; }
        case "Notification.History": return [];
        }
        return { __error: root._unsupported };
    }

    // tray icons come and go: tell Ambxst's tray to re-list when the set (or an icon) changes
    property string _trayKey: ""
    Timer {
        interval: 2000
        running: true
        repeat: true
        onTriggered: {
            const k = JSON.stringify(root._trayList().map(t => [t.id, t.iconPath, t.toolTipTitle]));
            if (k === root._trayKey) return;
            const first = root._trayKey === "";
            root._trayKey = k;
            if (!first) root._emit("tray.changed", {});
        }
    }

    // ---------------------------------------------------------------- network

    function _networkStatus() {
        const N = Win.Network;
        const ssid = N.activeSsid || "";
        return {
            wifi: N.wifiAdapterPresent && ssid !== "",
            ethernet: N.ethernetConnected,
            wifi_enabled: N.wifiRadioOn,
            wifi_status: N.wifiConnecting ? "connecting" : (ssid ? (N.hasInternet ? "connected" : "limited") : "disconnected"),
            network_name: ssid,
            strength: N.activeSignalQuality || 0
        };
    }

    Connections {
        target: Win.Network
        function onActiveSsidChanged() { root._emit("network.state", root._networkStatus()); }
        function onEthernetConnectedChanged() { root._emit("network.state", root._networkStatus()); }
        function onWifiRadioOnChanged() { root._emit("network.state", root._networkStatus()); }
    }
}
