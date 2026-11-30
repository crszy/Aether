// Aether shell (AGPL-3.0-or-later). The island dock: hidden on an edge of every screen (the bottom by default, or the
// left), it slides out as an island of your apps when the mouse touches that edge. Pinned apps first, then a divider
// and the ones running (a dot shows which are open, a longer one the focused app). Icons swell under the mouse.
// Left-click opens or focuses, middle-click opens another, right-click pins or unpins. The pin button keeps the
// whole dock out. The bottom layout takes its look from Ambxst's dock (pin button, dividers, apps button), written
// here for Aether; the app model follows DarkShadowShell's dock (MIT).
// While a fullscreen app has focus it stays away (AetherBarConfig.fsHide).
// Shown while Mix & match > Dock is "aether" (and the dock is on in Settings > Bar > Aether bar).
pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Effects
import Quickshell
import Quickshell.Wayland
import Quickshell.Widgets
import Quickshell.Windows as Win
import qs.services
import qs.utils

// One dock per monitor. The model is Quickshell.screens, not Screens.screens: that one is filtered through
// GlobalConfig, which is still loading when this is created, so it can hold a single screen and the other
// monitors' docks were never made (the bar, created a moment later, got all of them). Quickshell.screens is
// complete from the first frame, and tells us when a monitor is plugged in.
Variants {
    model: Quickshell.screens

    Scope {
        id: dock

        required property ShellScreen modelData
        readonly property var cfg: AetherBarConfig
        readonly property bool horiz: cfg.dockPos !== "left"
        readonly property real icon: cfg.dockIcon
        // the island's thickness (across the edge it sits on)
        readonly property real dockW: icon + 22
        readonly property real spacing: 6
        readonly property real pad: 11
        readonly property real scrW: dock.modelData.width || 1600
        readonly property real scrH: dock.modelData.height || 900

        // away while a fullscreen app has focus
        readonly property bool away: cfg.fsHide && Win.WindowManager.fullscreenApp
        property bool reveal: false
        readonly property bool out: cfg.dock && !away && (reveal || cfg.dockKeep)
        property real t: 0
        Behavior on t { NumberAnimation { duration: dock.out ? 520 : 300; easing.type: Easing.Linear } }
        onOutChanged: t = out ? 1 : 0
        Component.onCompleted: t = out ? 1 : 0
        onAwayChanged: if (away) reveal = false
        // out with a little overshoot (an island popping out), back in smoothly
        readonly property real et: out ? 1 + 2.4 * Math.pow(t - 1, 3) + 1.4 * Math.pow(t - 1, 2) : 1 - Math.pow(1 - t, 3)
        function stg(i) {
            const k = Math.max(0, Math.min(1, (t - Math.min(i, 14) * 0.035) / 0.6));
            return 1 - Math.pow(1 - k, 3);
        }

        Timer {
            id: hideT
            interval: 420
            onTriggered: dock.reveal = false
        }

        // the windows this dock counts: with dockHere, only the ones on this screen and on its current
        // workspace, so each screen's dock shows its own apps (nothing from another monitor or workspace).
        // Pinned apps stay on every dock; their dot lights only where the app is open.
        function here() {
            const all = ToplevelManager.toplevels.values;
            if (!cfg.dockHere)
                return all;
            const name = dock.modelData.name;
            // the window tracker places every toplevel on a screen. Right after start it has placed none:
            // filtering then would empty every dock, so show them all until it does
            let placed = 0;
            for (let i = 0; i < all.length; i++)
                placed += (all[i].screens || []).length;
            if (placed === 0)
                return all;
            const onScreen = all.filter(t => (t.screens || []).some(x => x && x.name === name));
            // the workspace: AetherWM / Hyprland lists each workspace's windows. Without a window manager
            // there is no list (or an empty one everywhere), then the screen alone decides
            const mon = Hypr.monitorFor(dock.modelData);
            const ws = mon ? mon.activeWorkspace : null;
            if (!ws || !ws.toplevels)
                return onScreen;
            let known = 0;
            const wss = Hypr.workspaces.values;
            for (let i = 0; i < wss.length; i++)
                known += wss[i].toplevels ? wss[i].toplevels.values.length : 0;
            if (known === 0)
                return onScreen;
            const inWs = ws.toplevels.values.map(h => h.wayland).filter(x => !!x);
            return onScreen.filter(t => inWs.indexOf(t) >= 0);
        }
        function apps() {
            const tl = cfg.dockRunning ? here() : [];
            const pinned = [];
            const running = [];
            const used = {};
            const list = cfg.dockApps || [];
            for (let i = 0; i < list.length; i++) {
                const e = DesktopEntries.heuristicLookup(list[i]);
                if (!e)
                    continue;
                const ids = [list[i].toLowerCase(), (e.id || "").toLowerCase(), (e.startupClass || "").toLowerCase()];
                let t = null;
                for (let j = 0; j < tl.length; j++) {
                    const id = (tl[j].appId || "").toLowerCase();
                    if (id !== "" && ids.indexOf(id) >= 0) {
                        t = tl[j];
                        break;
                    }
                }
                if (t)
                    used[(t.appId || "").toLowerCase()] = true;
                pinned.push({ kind: "app", entry: e, tl: t, key: list[i], pinned: true });
            }
            for (let j = 0; j < tl.length; j++) {
                const id = (tl[j].appId || "").toLowerCase();
                if (id === "" || used[id])
                    continue;
                used[id] = true;
                running.push({ kind: "app", entry: DesktopEntries.heuristicLookup(tl[j].appId), tl: tl[j], key: tl[j].appId, pinned: false });
            }
            return { pinned: pinned, running: running };
        }
        // every cell of the island in order, each with its resting (unmagnified) length and centre along the dock,
        // measured from the island's start: magnification reads these, so a size never depends on itself
        function build() {
            const a = apps();
            const out = [];
            if (horiz)
                out.push({ kind: "pin" });
            if (horiz && (a.pinned.length || a.running.length))
                out.push({ kind: "sep" });
            for (const x of a.pinned)
                out.push(x);
            if (a.pinned.length && a.running.length)
                out.push({ kind: "sep" });
            for (const x of a.running)
                out.push(x);
            if (horiz && out.length > 1)
                out.push({ kind: "sep" });
            out.push({ kind: "apps" });
            let at = pad;
            for (let i = 0; i < out.length; i++) {
                const len = out[i].kind === "app" ? icon : out[i].kind === "sep" ? 1 : icon * 0.8;
                out[i].len = len;
                out[i].mid = at + len / 2;
                at += len + spacing;
            }
            return { cells: out, length: at - spacing + pad };
        }
        readonly property var layout: build()
        readonly property var items: layout.cells
        function iconFor(it) {
            const names = [it.entry ? it.entry.icon : "", it.tl ? (it.tl.appId || "") : "", it.tl ? (it.tl.appId || "").toLowerCase() : ""];
            for (let i = 0; i < names.length; i++) {
                const p = names[i] ? Quickshell.iconPath(names[i], true) : "";
                if (p !== "")
                    return p;
            }
            return Quickshell.iconPath("application-x-executable", true);
        }
        function nameFor(it) {
            return it.entry ? it.entry.name : (it.tl ? (it.tl.title || it.tl.appId) : "");
        }
        function tip(text, mid) {
            nameTag.text = text;
            nameTag.mid = mid;
        }

        // ---- the edge that brings it out ----
        PanelWindow {
            screen: dock.modelData
            visible: dock.cfg.dock && !dock.away && !dock.out && dock.t < 0.05
            color: "transparent"
            anchors.left: !dock.horiz
            anchors.bottom: dock.horiz
            implicitWidth: dock.horiz ? Math.round(dock.scrW * 0.6) : 3
            implicitHeight: dock.horiz ? 3 : Math.round(dock.scrH * 0.7)
            exclusionMode: ExclusionMode.Ignore
            WlrLayershell.layer: WlrLayer.Top
            WlrLayershell.namespace: "aether-dock-edge"
            MouseArea {
                anchors.fill: parent
                hoverEnabled: true
                onEntered: {
                    hideT.stop();
                    dock.reveal = true;
                }
            }
        }

        // ---- the island ----
        PanelWindow {
            id: win
            screen: dock.modelData
            visible: dock.cfg.dock && (dock.out || dock.t > 0.01)
            color: "transparent"
            anchors.left: !dock.horiz
            anchors.bottom: dock.horiz
            // the island plus room to swell and for its shadow
            readonly property real across: dock.icon * 1.6 + 40
            readonly property real along: Math.min((dock.horiz ? dock.scrW : dock.scrH) - 80, dock.layout.length + dock.icon * 1.2 + 40)
            implicitWidth: dock.horiz ? along : across
            implicitHeight: dock.horiz ? across : along
            // kept out: windows keep clear of it (not while it is away for a fullscreen app)
            readonly property bool reserves: dock.cfg.dockKeep && dock.horiz && !dock.away
            exclusiveZone: reserves ? dock.dockW + 10 : 0
            exclusionMode: reserves ? ExclusionMode.Normal : ExclusionMode.Ignore
            WlrLayershell.layer: WlrLayer.Overlay
            WlrLayershell.namespace: "aether-dock"

            // the mouse along the dock, from the island's resting start
            property real mouseAt: -1000
            readonly property real restStart: ((dock.horiz ? width : height) - dock.layout.length) / 2

            MouseArea {
                id: hover
                anchors.fill: parent
                hoverEnabled: true
                onEntered: hideT.stop()
                onExited: {
                    win.mouseAt = -1000;
                    hideT.restart();
                }
                onPositionChanged: m => win.mouseAt = (dock.horiz ? m.x : m.y) - win.restStart
            }

            Rectangle {
                id: island
                readonly property real hideBy: (1 - dock.et) * (dock.dockW + 30)
                x: dock.horiz ? (parent.width - width) / 2 : 10 - hideBy
                y: dock.horiz ? parent.height - 10 - height + hideBy : (parent.height - height) / 2
                width: dock.horiz ? row.width + dock.pad * 2 : dock.dockW
                height: dock.horiz ? dock.dockW : row.height + dock.pad * 2
                radius: Math.min(28, dock.dockW / 2)
                color: Qt.alpha(AetherStyle.surface, Math.max(0.6, AetherBarConfig.barOpacity))
                border.width: 1
                border.color: WinSettings.glass === "liquid" ? Qt.rgba(1, 1, 1, 0.22) : Qt.alpha(AetherStyle.outlineVar, 0.6)
                opacity: Math.min(1, dock.t * 2)
                scale: 0.86 + 0.14 * dock.et
                transformOrigin: dock.horiz ? Item.Bottom : Item.Left
                Behavior on width { NumberAnimation { duration: 180; easing.type: Easing.OutCubic } }
                Behavior on height { NumberAnimation { duration: 180; easing.type: Easing.OutCubic } }
                layer.enabled: true
                layer.effect: MultiEffect {
                    shadowEnabled: true
                    shadowColor: "#000000"
                    shadowOpacity: 0.4
                    shadowBlur: 0.8
                    shadowHorizontalOffset: dock.horiz ? 0 : 3
                    shadowVerticalOffset: dock.horiz ? 3 : 0
                }

                // one row (bottom) or one column (left); 99 columns is "never wraps"
                Grid {
                    id: row
                    x: dock.horiz ? dock.pad : 0
                    y: dock.horiz ? 0 : dock.pad
                    columns: dock.horiz ? 99 : 1
                    columnSpacing: dock.spacing
                    rowSpacing: dock.spacing
                    verticalItemAlignment: Grid.AlignVCenter
                    horizontalItemAlignment: Grid.AlignHCenter

                    Repeater {
                        model: dock.items
                        Item {
                            id: cell
                            required property var modelData
                            required property int index
                            readonly property string kind: modelData.kind
                            readonly property real d: Math.abs(win.mouseAt - modelData.mid)
                            readonly property real mag: kind === "app" && AetherBarConfig.dockMagnify ? 1 + 0.42 * Math.max(0, 1 - d / (dock.icon * 2.2)) : 1
                            readonly property real len: modelData.len * (kind === "app" ? 0.85 + 0.15 * mag : 1)
                            readonly property bool running: kind === "app" && !!modelData.tl
                            readonly property bool focused: running && modelData.tl.activated
                            property real hop: 0
                            width: dock.horiz ? len : dock.dockW
                            height: dock.horiz ? dock.dockW : len
                            opacity: dock.stg(index)
                            transform: Translate {
                                x: dock.horiz ? 0 : (1 - dock.stg(cell.index)) * -24
                                y: dock.horiz ? (1 - dock.stg(cell.index)) * 24 : 0
                            }

                            // divider
                            Rectangle {
                                visible: cell.kind === "sep"
                                anchors.centerIn: parent
                                width: dock.horiz ? 1 : dock.icon * 0.6
                                height: dock.horiz ? dock.icon * 0.6 : 1
                                color: Qt.alpha(AetherStyle.textMain, 0.18)
                            }

                            // open / focused marker: under the icon (bottom) or on the outer edge (left)
                            Rectangle {
                                visible: cell.running
                                readonly property real l: cell.focused ? dock.icon * 0.55 : 6
                                x: dock.horiz ? (parent.width - width) / 2 : 3
                                y: dock.horiz ? parent.height - 7 : (parent.height - height) / 2
                                width: dock.horiz ? l : 4
                                height: dock.horiz ? 4 : l
                                radius: 2
                                color: cell.focused ? AetherStyle.primary : AetherStyle.textSub
                                Behavior on width { NumberAnimation { duration: 260; easing.type: Easing.OutBack } }
                                Behavior on height { NumberAnimation { duration: 260; easing.type: Easing.OutBack } }
                            }
                            IconImage {
                                visible: cell.kind === "app"
                                anchors.centerIn: parent
                                anchors.horizontalCenterOffset: dock.horiz ? 0 : -dock.icon * (cell.mag - 1) * 0.3
                                anchors.verticalCenterOffset: dock.horiz ? -2 : 0
                                implicitSize: dock.icon
                                source: cell.kind === "app" ? dock.iconFor(cell.modelData) : ""
                                scale: (ca.pressed ? 0.88 : 1) * cell.mag
                                transformOrigin: dock.horiz ? Item.Bottom : Item.Left
                                transform: Translate {
                                    x: dock.horiz ? 0 : cell.hop
                                    y: dock.horiz ? -cell.hop : 0
                                }
                                Behavior on scale { NumberAnimation { duration: 140; easing.type: Easing.OutCubic } }
                            }
                            // the pin button and the apps button
                            Rectangle {
                                visible: cell.kind === "pin" || cell.kind === "apps"
                                readonly property bool on: cell.kind === "pin" && dock.cfg.dockKeep
                                anchors.centerIn: parent
                                width: dock.icon * 0.72
                                height: width
                                radius: width / 3
                                color: on || ca.containsMouse ? AetherStyle.primaryContainer : Qt.alpha(AetherStyle.textMain, 0.08)
                                Behavior on color { ColorAnimation { duration: 150 } }
                                Text {
                                    anchors.centerIn: parent
                                    text: cell.kind === "pin" ? "push_pin" : "apps"
                                    rotation: cell.kind === "pin" && !parent.on ? 45 : 0
                                    Behavior on rotation { NumberAnimation { duration: 220; easing.type: Easing.OutBack } }
                                    font.family: "Material Symbols Rounded"
                                    font.pixelSize: dock.icon * 0.4
                                    color: parent.on || ca.containsMouse ? AetherStyle.textOnPrimaryContainer : AetherStyle.textMain
                                }
                            }
                            // a small bounce when an app is launched
                            SequentialAnimation {
                                id: bounce
                                NumberAnimation { target: cell; property: "hop"; to: 14; duration: 160; easing.type: Easing.OutQuad }
                                NumberAnimation { target: cell; property: "hop"; to: 0; duration: 420; easing.type: Easing.OutBounce }
                            }
                            MouseArea {
                                id: ca
                                anchors.fill: parent
                                enabled: cell.kind !== "sep"
                                hoverEnabled: true
                                cursorShape: Qt.PointingHandCursor
                                acceptedButtons: Qt.LeftButton | Qt.RightButton | Qt.MiddleButton
                                onEntered: dock.tip(cell.kind === "pin" ? (dock.cfg.dockKeep ? "Let the dock hide" : "Keep the dock out") : cell.kind === "apps" ? (dock.layout.cells.length <= 1 ? "Apps · right-click one in the dock to pin it" : "All apps") : dock.nameFor(cell.modelData), cell.modelData.mid)
                                onPositionChanged: m => {
                                    const p = cell.mapToItem(hover, m.x, m.y);
                                    win.mouseAt = (dock.horiz ? p.x : p.y) - win.restStart;
                                }
                                onClicked: m => {
                                    const it = cell.modelData;
                                    if (cell.kind === "pin") {
                                        dock.cfg.dockKeep = !dock.cfg.dockKeep;
                                        dock.tip(dock.cfg.dockKeep ? "Let the dock hide" : "Keep the dock out", it.mid);
                                    } else if (cell.kind === "apps") {
                                        dock.reveal = false;
                                        ShellState.forScreen(dock.modelData).launcher = true;
                                    } else if (m.button === Qt.RightButton) {
                                        const id = it.entry ? (it.entry.id || it.key) : it.key;
                                        AetherBarConfig.togglePin(String(id).replace(/\.desktop$/, ""));
                                    } else if (m.button === Qt.LeftButton && it.tl) {
                                        it.tl.activate();
                                    } else if (it.entry) {
                                        bounce.restart();
                                        it.entry.execute();
                                    }
                                }
                            }
                        }
                    }
                }
            }
        }

        // the hovered app's name, above the island (bottom) or beside it (left): its own small window so the
        // island's stays tight
        PanelWindow {
            screen: dock.modelData
            visible: win.visible && hover.containsMouse && nameTag.text !== "" && win.mouseAt > -500
            color: "transparent"
            anchors.left: true
            anchors.top: !dock.horiz
            anchors.bottom: dock.horiz
            margins.left: dock.horiz ? Math.max(0, (dock.scrW - win.implicitWidth) / 2 + win.restStart + nameTag.mid - implicitWidth / 2) : dock.dockW + 18
            margins.top: dock.horiz ? 0 : Math.max(0, (dock.scrH - win.implicitHeight) / 2 + win.restStart + nameTag.mid - 16)
            margins.bottom: dock.horiz ? dock.dockW + 10 + dock.icon * 0.45 + 14 : 0
            implicitWidth: nameTag.implicitWidth + 24
            implicitHeight: 32
            exclusionMode: ExclusionMode.Ignore
            WlrLayershell.layer: WlrLayer.Overlay
            WlrLayershell.namespace: "aether-dock-tip"
            Rectangle {
                anchors.fill: parent
                radius: 16
                color: AetherStyle.palette.m3inverseSurface
                Text {
                    id: nameTag
                    property real mid: 0
                    anchors.centerIn: parent
                    color: AetherStyle.palette.m3inverseOnSurface
                    font.pixelSize: 13
                    font.weight: Font.Medium
                }
            }
        }
    }
}
