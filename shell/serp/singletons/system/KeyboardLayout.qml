// serpantinum (https://github.com) - Copyright (C) 2026 Illia Miroshnichenko, AGPL-3.0.
// Windows changes by dotfiles/serp-port.js (Aether, AGPL-3.0-or-later).
pragma Singleton
import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Hyprland
import "../../"

Singleton {
    id: root

    readonly property bool isWindows: Qt.platform.os === "windows"

    property string layout: isWindows ? "EN" : "US"
    property bool ready: false
    property int subscribers: 0
    readonly property bool active: subscribers > 0

    property string mainKeyboard: ""

    function subscribe() {
        subscribers++;
        if (subscribers === 1) start();
    }

    function unsubscribe() {
        if (subscribers <= 0) return;
        subscribers--;
        if (subscribers === 0) stop();
    }

    function start() {
        if (isWindows) {
            winWatcher.running = false;
            winWatcher.running = true;
            return;
        }
        if (Compositor.name === "niri") {
            NiriState.subscribe();
            applyNiriLayout();
            return;
        }
        if (Compositor.name === "sway") {
            SwayState.subscribeKeyboard();
            applySwayLayout();
            return;
        }
        if (Compositor.name === "mango") {
            MangoState.subscribeKeyboard();
            applyMangoLayout();
            return;
        }
        if (Compositor.name === "umbriel") {
            UmbrielState.subscribeKeyboard();
            applyUmbrielLayout();
            return;
        }
        if (Compositor.name !== "hyprland") return;
        devicesPoller.running = false;
        devicesPoller.running = true;
    }

    function stop() {
        if (isWindows) {
            winWatcher.running = false;
            return;
        }
        if (Compositor.name === "niri") {
            NiriState.unsubscribe();
            return;
        }
        if (Compositor.name === "sway") {
            SwayState.unsubscribeKeyboard();
            return;
        }
        if (Compositor.name === "mango") {
            MangoState.unsubscribeKeyboard();
            return;
        }
        if (Compositor.name === "umbriel") {
            UmbrielState.unsubscribeKeyboard();
            return;
        }
        devicesPoller.running = false;
    }

    function refresh() {
        if (!active) return;
        if (isWindows) {
            if (!winWatcher.running) winWatcher.running = true;
            return;
        }
        if (Compositor.name !== "hyprland") return;
        devicesPoller.running = false;
        devicesPoller.running = true;
    }

    function switchNext() {
        if (isWindows) {
            Quickshell.execDetached(["powershell.exe", "-NoProfile", "-WindowStyle", "Hidden", "-ExecutionPolicy", "Bypass", "-File", Quickshell.shellPath("assets/serp-bar-keyboard.ps1"), "-Action", "next"]);
            return;
        }
        if (Compositor.name === "niri") {
            Quickshell.execDetached(["where.exe", "/q", "serp-linux-only", "niri", "msg", "action", "switch-layout", "next"]);
        } else if (Compositor.name === "sway") {
            Quickshell.execDetached(["where.exe", "/q", "serp-linux-only", "swaymsg", "input", "type:keyboard", "xkb_switch_layout", "next"]);
        } else if (Compositor.name === "mango") {
            Quickshell.execDetached(["where.exe", "/q", "serp-linux-only", "mmsg", "dispatch", "switch_keyboard_layout"]);
        } else if (Compositor.name === "umbriel") {
            Quickshell.execDetached(["where.exe", "/q", "serp-linux-only", "umbriel", "msg", "keyboard-layout-next"]);
        } else {
            Quickshell.execDetached(["where.exe", "/q", "serp-linux-only", "hyprctl", "switchxkblayout", "main", "next"]);
        }
    }

    function applyNiriLayout() {
        if (!NiriState.keyboardReady) return;
        let txt = NiriState.shortKeyboardLayout;
        if (txt !== "") root.layout = txt;
        root.ready = true;
    }

    Connections {
        target: NiriState
        enabled: !root.isWindows && Compositor.name === "niri" && root.active
        function onShortKeyboardLayoutChanged() { root.applyNiriLayout(); }
        function onKeyboardReadyChanged() { root.applyNiriLayout(); }
    }

    function applySwayLayout() {
        if (!SwayState.keyboardReady) return;
        root.layout = SwayState.shortKeyboardLayout;
        root.ready = true;
    }

    Connections {
        target: SwayState
        enabled: !root.isWindows && Compositor.name === "sway" && root.active
        function onShortKeyboardLayoutChanged() { root.applySwayLayout(); }
        function onKeyboardReadyChanged() { root.applySwayLayout(); }
    }

    function applyMangoLayout() {
        if (!MangoState.keyboardReady) return;
        root.applyLayoutName(MangoState.keyboardLayout);
    }

    Connections {
        target: MangoState
        enabled: !root.isWindows && Compositor.name === "mango" && root.active
        function onKeyboardLayoutChanged() { root.applyMangoLayout(); }
        function onKeyboardReadyChanged() { root.applyMangoLayout(); }
    }

    function applyUmbrielLayout() {
        if (!UmbrielState.keyboardReady) return;
        root.applyLayoutName(UmbrielState.keyboardLayout);
    }

    Connections {
        target: UmbrielState
        enabled: !root.isWindows && Compositor.name === "umbriel" && root.active
        function onKeyboardLayoutChanged() { root.applyUmbrielLayout(); }
        function onKeyboardReadyChanged() { root.applyUmbrielLayout(); }
    }

    function applyLayoutName(name) {
        let txt = (name && name !== "null") ? String(name) : (isWindows ? "EN" : "US");
        root.layout = txt.substring(0, 2).toUpperCase();
        root.ready = true;
    }

    Connections {
        target: (!root.isWindows && Compositor.name === "hyprland") ? Hyprland : null
        enabled: !root.isWindows && Compositor.name === "hyprland" && root.active
        function onRawEvent(event) {
            if (!event || event.name !== "activelayout") return;
            let args = event.parse(2);
            if (args.length === 2 && root.mainKeyboard !== "" && args[0] === root.mainKeyboard) {
                root.applyLayoutName(args[1]);
            } else if (!devicesPoller.running) {
                devicesPoller.running = true;
            }
        }
    }

    Process {
        id: winWatcher
        command: ["powershell.exe", "-NoProfile", "-WindowStyle", "Hidden", "-ExecutionPolicy", "Bypass", "-File", Quickshell.shellPath("assets/serp-bar-keyboard.ps1"), "-Action", "watch"]
        stdout: SplitParser {
            onRead: data => {
                let line = data.trim();
                if (line === "") return;
                if (line.charAt(0) === "{") {
                    try {
                        let info = JSON.parse(line);
                        if (info && info.code) root.applyLayoutName(info.code);
                    } catch (e) {}
                } else {
                    root.applyLayoutName(line);
                }
            }
        }
    }

    Process {
        id: devicesPoller
        command: ["where.exe", "/q", "serp-linux-only", "hyprctl", "devices", "-j"]
        environment: ({ "LC_ALL": "C" })
        stdout: StdioCollector {
            onStreamFinished: {
                let keyboards = [];
                try {
                    keyboards = JSON.parse(this.text).keyboards || [];
                } catch (e) {}
                let kb = keyboards.find(k => k.main === true) || keyboards[0] || null;
                root.mainKeyboard = kb ? String(kb.name || "") : "";
                root.applyLayoutName(kb ? kb.active_keymap : "");
            }
        }
    }
}
