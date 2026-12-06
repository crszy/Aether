pragma ComponentBehavior: Bound

// Aether's Alt+Tab switcher for shells that have none of their own (install-config.ps1 puts it next to
// shell.qml and adds AetherTaskView {} to it). Plain QtQuick: needs nothing from the shell.
//   Alt+Tab / Alt+Shift+Tab   live thumbnails, most recently used first; letting go of Alt switches
//   task view                 every window in a grid; click to switch, x to close, Esc leaves
// It stays on the monitor it opened on: moving the mouse to another monitor does not move it.
// Keys: GlobalShortcut caelestia:switcher / switcherBack / taskview. IPC: qs ipc call aethertabs open|next|prev|taskview|close
import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import Quickshell.Widgets
import Quickshell.Hyprland

Scope {
    id: root

    property bool open: false
    property bool taskView: false
    property int index: 0
    property var mru: []
    property var openScreen: null

    readonly property var windows: {
        const all = ToplevelManager.toplevels.values.filter(t => t && t.appId && !["qs", "qsw", "quickshell"].includes(t.appId.toLowerCase()) && !t.parent);
        const known = mru.filter(w => all.includes(w));
        return known.concat(all.filter(w => !known.includes(w)));
    }

    Connections {
        target: ToplevelManager
        function onActiveToplevelChanged(): void {
            const t = ToplevelManager.activeToplevel;
            if (t) root.mru = [t].concat(root.mru.filter(w => w !== t)).slice(0, 64);
        }
    }

    // Opening waits for the cursor position (a few ms): it opens on the monitor under the mouse, not on the one
    // Hyprland last called focused, which lags behind when you work on a monitor without clicking a window there.
    property bool pending: false

    function show(view: bool, step: int): void {
        if (!windows.length) return;
        if (!open && !pending) {
            taskView = view;
            index = view ? 0 : (step < 0 ? windows.length - 1 : Math.min(1, windows.length - 1));
            pending = true;
            cursorQuery.running = true;
        } else if (!taskView) {
            move(step);
        }
    }
    function screenAt(x: real, y: real): var {
        return Quickshell.screens.find(s => x >= s.x && x < s.x + s.width && y >= s.y && y < s.y + s.height) ?? null;
    }
    function finishOpen(cursorScreen: var): void {
        if (!pending) return; // let go of Alt / Esc before the answer came
        pending = false;
        openScreen = cursorScreen ?? Quickshell.screens.find(s => s.name === Hyprland.focusedMonitor?.name) ?? Quickshell.screens[0];
        open = true;
    }
    Process {
        id: cursorQuery
        command: ["hyprctl", "-j", "cursorpos"]
        stdout: StdioCollector {
            onStreamFinished: {
                let s = null;
                try {
                    const p = JSON.parse(text);
                    s = root.screenAt(p.x, p.y);
                } catch (e) {}
                root.finishOpen(s);
            }
        }
        onExited: (code) => { if (code !== 0) root.finishOpen(null); }
    }
    Timer { interval: 400; running: root.pending; onTriggered: root.finishOpen(null) }

    function move(step: int): void {
        if (windows.length) index = ((index + step) % windows.length + windows.length) % windows.length;
    }
    // Through the window manager, so it also switches to the window's workspace (and monitor); a plain activate
    // only works for a window that is already on screen
    function focusWindow(w: var): void {
        const h = Hyprland.toplevels.values.find(t => t && t.wayland === w);
        if (!h || !h.address) {
            w.activate();
            return;
        }
        const address = String(h.address).indexOf("0x") === 0 ? h.address : "0x" + h.address;
        const ws = h.workspace ? h.workspace.id : 0;
        const lua = Hyprland.usingLua !== false;
        if (ws > 0) Hyprland.dispatch(lua ? "hl.dsp.focus({ workspace = " + ws + " })" : "workspace " + ws);
        Hyprland.dispatch(lua ? "hl.dsp.focus({ window = \"address:" + address + "\" })" : "focuswindow address:" + address);
    }
    function commit(): void {
        const w = windows[index];
        const wasOpen = open || pending;
        open = false;
        pending = false;
        if (w && wasOpen) {
            if (w.minimized) w.minimized = false;
            focusWindow(w);
        }
    }
    function cancel(): void { open = false; pending = false; }

    GlobalShortcut { appid: "caelestia"; name: "switcher"; description: "Alt+Tab window switcher"; onPressed: root.show(false, 1) }
    GlobalShortcut { appid: "caelestia"; name: "switcherBack"; description: "Alt+Shift+Tab"; onPressed: root.open ? root.move(-1) : root.show(false, -1) }
    GlobalShortcut { appid: "caelestia"; name: "taskview"; description: "Task view"; onPressed: root.open ? root.cancel() : root.show(true, 0) }

    IpcHandler {
        target: "aethertabs"
        function open(): void { root.show(false, 1); }
        function next(): void { root.open ? root.move(1) : root.show(false, 1); }
        function prev(): void { root.open ? root.move(-1) : root.show(false, -1); }
        function taskview(): void { root.open ? root.cancel() : root.show(true, 0); }
        function close(): void { root.cancel(); }
        function isOpen(): bool { return root.open; }
    }

    LazyLoader {
        active: root.open

        PanelWindow {
            id: win

            screen: root.openScreen
            color: "transparent"
            anchors { top: true; bottom: true; left: true; right: true }
            exclusionMode: ExclusionMode.Ignore
            WlrLayershell.layer: WlrLayer.Overlay
            WlrLayershell.namespace: "aether-tabs"
            WlrLayershell.keyboardFocus: WlrKeyboardFocus.Exclusive

            readonly property int cols: root.taskView ? Math.min(4, root.windows.length) : Math.min(7, root.windows.length)
            readonly property real cardW: Math.max(140, Math.min(root.taskView ? 420 : 280, (width - 200) / Math.max(1, cols) - 16))
            readonly property real cardH: cardW * 0.68

            Rectangle {
                anchors.fill: parent
                color: Qt.rgba(0, 0, 0, root.taskView ? 0.55 : 0.3)
                TapHandler { onTapped: root.cancel() }
            }

            Item {
                anchors.fill: parent
                focus: true
                Component.onCompleted: forceActiveFocus()
                Keys.onPressed: e => {
                    if (e.key === Qt.Key_Escape) root.cancel();
                    else if (e.key === Qt.Key_Return || e.key === Qt.Key_Enter || e.key === Qt.Key_Space) root.commit();
                    else if (e.key === Qt.Key_Backtab || (e.key === Qt.Key_Tab && (e.modifiers & Qt.ShiftModifier)) || e.key === Qt.Key_Left || e.key === Qt.Key_Up) root.move(-1);
                    else if (e.key === Qt.Key_Tab || e.key === Qt.Key_Right || e.key === Qt.Key_Down) root.move(1);
                    else if (e.key === Qt.Key_Delete && root.windows[root.index]) root.windows[root.index].close();
                    else return;
                    e.accepted = true;
                }
                Keys.onReleased: e => {
                    if (!root.taskView && e.key === Qt.Key_Alt) {
                        root.commit();
                        e.accepted = true;
                    }
                }
            }

            Rectangle {
                anchors.centerIn: parent
                width: grid.implicitWidth + 48
                height: grid.implicitHeight + 48
                radius: 24
                color: Qt.rgba(0.11, 0.11, 0.13, 0.92)
                border.width: 1
                border.color: Qt.rgba(1, 1, 1, 0.08)

                GridLayout {
                    id: grid
                    anchors.centerIn: parent
                    columns: Math.max(1, win.cols)
                    rowSpacing: 16
                    columnSpacing: 16

                    Repeater {
                        model: ScriptModel { values: root.windows }

                        Item {
                            id: card
                            required property var modelData
                            required property int index
                            readonly property bool selected: card.index === root.index

                            implicitWidth: win.cardW
                            implicitHeight: win.cardH + title.implicitHeight + 8

                            Rectangle {
                                id: frame
                                anchors.top: parent.top
                                width: parent.width
                                height: win.cardH
                                radius: 14
                                color: Qt.rgba(1, 1, 1, 0.06)
                                border.width: card.selected ? 3 : 0
                                border.color: "#8ab4f8"
                                clip: true

                                WindowThumbnail {
                                    anchors.fill: parent
                                    anchors.margins: 6
                                    captureSource: card.modelData
                                }

                                IconImage {
                                    anchors.right: parent.right
                                    anchors.bottom: parent.bottom
                                    anchors.margins: 8
                                    implicitSize: 32
                                    source: Quickshell.iconPath(DesktopEntries.heuristicLookup(card.modelData.appId)?.icon ?? card.modelData.appId, true)
                                }

                                Rectangle {
                                    visible: root.taskView && cardHover.hovered
                                    anchors.right: parent.right
                                    anchors.top: parent.top
                                    anchors.margins: 6
                                    width: 28
                                    height: 28
                                    radius: 14
                                    color: "#c0392b"
                                    Text { anchors.centerIn: parent; text: "✕"; color: "white"; font.pixelSize: 13 }
                                    TapHandler { onTapped: card.modelData.close() }
                                }
                            }

                            Text {
                                id: title
                                anchors.top: frame.bottom
                                anchors.topMargin: 8
                                width: parent.width
                                horizontalAlignment: Text.AlignHCenter
                                elide: Text.ElideRight
                                font.pixelSize: 13
                                text: card.modelData.title || card.modelData.appId
                                color: card.selected ? "#8ab4f8" : "#e6e6e6"
                            }

                            HoverHandler {
                                id: cardHover
                                onHoveredChanged: if (hovered) root.index = card.index
                            }
                            TapHandler {
                                onTapped: {
                                    root.index = card.index;
                                    root.commit();
                                }
                            }
                        }
                    }
                }
            }
        }
    }
}
