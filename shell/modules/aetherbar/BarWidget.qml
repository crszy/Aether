// Aether shell (AGPL-3.0-or-later). Every widget the Aether bar can show, picked by `wid` (ids in AetherWidgets.js).
// The ideas come from Ryoku's rail widgets (RailWorkspaces, RailClock, RailMusic, RailSysmon, RailTray, RailStatus),
// end-4's bar (active window, weather, media buttons), serpantinum's date and DarkShadowShell's keyboard chip;
// the code is Aether's own, on Aether's services.
pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Shapes
import Quickshell
import Quickshell.Widgets
import Quickshell.Services.SystemTray
import Quickshell.Services.UPower
import Quickshell.Windows as Win
import Caelestia.Config
import Caelestia.Services
import Caelestia.State
import qs.components
import qs.components.effects
import qs.services
import qs.utils
import qs.modules.aether as Ae
import qs.modules.userpanel as UP

Loader {
    id: w

    required property string wid
    property var screen: null
    property real barH: 38
    // on a side bar (left / right edge) widgets stack top to bottom; `edge` says which edge the bar is on and
    // `inset` how far the bar reaches into the screen (panels and menus open beside it)
    property bool vertical: false
    property string edge: "top"
    // the bar's look (floating / full / islands / notch / black / minimal / hypr): the Notch widget leaves its black
    // shape to a "notch" bar, whose centre already hangs from the edge
    property string barLook: ""
    property bool barEach: false        // Islands, one per widget: the notch is then an island the bar's full height
    property real barRadius: 19         // the bar's corner radius (a notch that matches the bar rounds like it)
    property bool barGlass: false       // the bar draws Liquid Glass (a notch that matches the bar does too)
    property real inset: barH + 8
    property bool pops: false           // the bar has slide-out panels (`barPopouts` / `barDash`)
    // where a panel opened from `it` hangs: its centre along the bar
    function panelAt(it) {
        const p = it.mapToItem(null, it.width / 2, it.height / 2);
        return vertical ? p.y : p.x;
    }
    function openPanel(id, it) {
        AetherBarConfig.toggleRail(id, w.screen, w.edge, w.panelAt(it), w.inset);
    }

    readonly property string fontFamily: Tokens.font.body.small.family
    readonly property var st: screen ? ShellState.forScreen(screen) : null

    sourceComponent: {
        // your own widget: "user:<Name>" = ~/.config/caelestia/user/widgets/<Name>.qml (as in the other bars)
        if (/^user:[A-Za-z0-9][\w-]*$/.test(wid))
            return userC;
        // any other shell's bar widget: "dms:CpuMonitor", "noctalia:Tray", "zenith:Resources", "end4:Clock"
        if (/^(dms|noctalia|zenith|end4):[A-Z]\w*$/.test(wid))
            return guestC;
        // an app of your own: "app:<id>" - drag one onto a bar zone in Settings > Rice (or write it in the rice file)
        if (wid.indexOf("app:") === 0)
            return appC;
        // the hypr look draws these its own way (HyprWidget.qml); the last three are its own widgets on every look
        if (w.barLook === "hypr" && ["workspaces", "window", "clock", "volume", "network"].indexOf(wid) >= 0)
            return hyprC;
        // a bare power button, its panel slides out of the bar (without panels: the button that unfolds)
        if (w.barLook === "hypr" && wid === "power" && w.pops && AetherBarConfig.barPopouts)
            return hyprC;
        switch (wid) {
        case "cpu":
        case "openapps":
        case "powermode":
        case "bluetooth":
        case "layout": return hyprC;
        case "logo": return logoC;
        case "workspaces": return wsC;
        case "clock": return clockC;
        case "date": return dateC;
        case "music": return musicC;
        case "media": return mediaC;
        case "sysmon": return sysC;
        case "tray": return trayC;
        case "volume": return volC;
        case "network": return netC;
        case "battery": return batC;
        case "notifs": return notifC;
        case "power": return powerC;
        case "window": return winC;
        case "weather": return weatherC;
        case "keyboard": return kbC;
        case "spacer": return spacerC;
        case "desktops": return deskC;
        case "rings": return ringsC;
        case "island": return islandC;
        case "datetime": return dtC;
        case "apps":
        case "forecast":
        case "stats":
        case "today": return panelC;
        case "notch":
            // on a top bar: a gap the notch island fills; on a side bar it is the island chip
            if (w.vertical || w.edge !== "top")
                return islandC;
            return AetherBarConfig.notchAll || !w.screen || w.screen === Screens.screens[0] ? notchC : null;
        }
        return null;
    }

    component Label: Text {
        color: AetherStyle.textMain
        font.family: w.fontFamily
        font.pixelSize: w.vertical ? 11 : 13
        font.weight: Font.Medium
        verticalAlignment: Text.AlignVCenter
        horizontalAlignment: Text.AlignHCenter
    }
    component Sym: MaterialIcon {
        color: AetherStyle.textMain
    }

    // ---- your own widget (user/widgets/<Name>.qml); saving the file reloads it, a mistake shows its error ----
    Component {
        id: userC
        UP.UserPiece {
            kind: "widgets"
            name: w.wid.slice(5)
            context: ({ vertical: w.vertical, screen: w.screen })
        }
    }

    // ---- another shell's bar widget (modules/bar/pieces), drawn smaller when it is thicker than this bar ----
    Component {
        id: guestC
        Item {
            id: guest
            readonly property real pw: guestL.item?.implicitWidth ?? 0
            readonly property real ph: guestL.item?.implicitHeight ?? 0
            readonly property real across: w.vertical ? pw : ph
            readonly property real fit: across > w.barH ? w.barH / across : 1
            readonly property bool empty: pw <= 0 || ph <= 0      // nothing to show (a battery on a desktop PC)
            implicitWidth: pw * fit
            implicitHeight: ph * fit
            Loader {
                id: guestL
                anchors.centerIn: parent
                scale: guest.fit
                // by path, not by type: AetherWidget.qml in that folder uses this file
                source: Qt.resolvedUrl("../bar/pieces/MixPiece.qml")
                onLoaded: {
                    item.vertical = Qt.binding(() => w.vertical);
                    item.pieceId = Qt.binding(() => w.wid);
                    item.screen = Qt.binding(() => w.screen);     // last: it loads once there is a screen
                }
            }
        }
    }

    // ---- the hypr look's widgets ----
    Component {
        id: hyprC
        HyprWidget {
            wid: w.wid
            screen: w.screen
            barH: w.barH
            vertical: w.vertical
            bare: w.barLook === "hypr"
            pops: w.pops
        }
    }

    // ---- an app on the bar: "app:<id>" (app ids are the ones the launcher and dock use) ----
    Component {
        id: appC
        Chip {
            id: ac
            barH: w.barH
            vertical: w.vertical
            pad: 7
            readonly property string appId: w.wid.slice(4)
            readonly property var entry: DesktopEntries.heuristicLookup(ac.appId)
            onClicked: {
                if (ac.entry)
                    ac.entry.execute();
                else
                    Quickshell.execDetached([ac.appId]);
            }
            IconImage {
                id: acIcon
                width: Math.max(14, w.barH - 18)
                height: width
                visible: acIcon.status === Image.Ready
                source: Quickshell.iconPath(ac.entry && ac.entry.icon ? ac.entry.icon : ac.appId, "application-x-executable")
            }
            // an icon Windows will not give us (some .exe entries have none) still needs a button, not a blank
            Sym {
                visible: acIcon.status !== Image.Ready
                text: "apps"
            }
        }
    }

    // ---- Aether logo: the dashboard ----
    Component {
        id: logoC
        Chip {
            id: lc
            barH: w.barH
            vertical: w.vertical
            pad: 9
            active: AetherBarConfig.dashOpen && AetherBarConfig.dashTab === "home"
            onClicked: AetherBarConfig.toggleDash("home", w.screen)
            Ae.AetherLogo {
                visible: !AetherBarConfig.logoColor
                size: 18
                arcColour: AetherStyle.primary
                live: lc.hovered        // plays its entrance, then holds still unless the mouse is on it
            }
            Image {
                visible: AetherBarConfig.logoColor
                width: 28
                height: 17
                source: visible ? Quickshell.shellPath("assets/aether-mark.png") : ""
                sourceSize: Qt.size(56, 34)
                fillMode: Image.PreserveAspectFit
                smooth: true
            }
        }
    }

    // ---- workspaces (Ryoku): a pill slides to the one you are on, filled dots have windows ----
    Component {
        id: wsC
        Chip {
            id: wsChip
            barH: w.barH
            vertical: w.vertical
            hoverable: false
            pad: 6
            readonly property var occ: {
                const o = {};
                const l = Hypr.workspaces.values;
                for (let i = 0; i < l.length; i++)
                    if (l[i].id > 0 && l[i].toplevels.values.length > 0)
                        o[l[i].id] = true;
                return o;
            }
            // each monitor has its own group of workspaces (1-N, N+1-2N... as Caelestia's bar): show this screen's group
            readonly property var mon: w.screen ? Hypr.monitorFor(w.screen) : null
            readonly property int activeId: mon && mon.activeWorkspace ? mon.activeWorkspace.id : Hypr.activeWsId
            readonly property int count: Math.max(1, AetherBarConfig.workspaces)
            readonly property int base: Math.floor(Math.max(0, activeId - 1) / count) * count
            readonly property real dot: w.barH - 18
            onWheel: e => {
                const next = wsChip.activeId + (e.angleDelta.y < 0 ? 1 : -1);
                if (next > wsChip.base && next <= wsChip.base + wsChip.count)
                    Hypr.focusWorkspace(next);
            }
            Item {
                width: wsRow.width
                height: wsRow.height
                Rectangle {   // the active pill
                    readonly property int idx: wsChip.activeId - wsChip.base - 1
                    readonly property real len: wsChip.dot * (AetherBarConfig.wsNumbers ? 1 : 1.9) + 4
                    x: w.vertical ? -2 : idx * (wsChip.dot + 4) - 2
                    y: w.vertical ? idx * (wsChip.dot + 4) - 2 : -2
                    width: w.vertical ? wsChip.dot + 4 : len
                    height: w.vertical ? len : wsChip.dot + 4
                    radius: Math.min(width, height) / 2
                    color: AetherStyle.primary
                    Behavior on x { NumberAnimation { duration: 380; easing.type: Easing.OutBack; easing.overshoot: 1.3 } }
                    Behavior on y { NumberAnimation { duration: 380; easing.type: Easing.OutBack; easing.overshoot: 1.3 } }
                }
                Grid {
                    id: wsRow
                    rows: w.vertical ? -1 : 1
                    columns: w.vertical ? 1 : -1
                    spacing: 4
                    Repeater {
                        model: wsChip.count
                        Item {
                            id: cell
                            required property int index
                            readonly property int ws: wsChip.base + index + 1
                            readonly property bool on: wsChip.activeId === ws
                            readonly property bool used: !!wsChip.occ[ws]
                            readonly property real len: on && !AetherBarConfig.wsNumbers ? wsChip.dot * 1.9 : wsChip.dot
                            width: w.vertical ? wsChip.dot : len
                            height: w.vertical ? len : wsChip.dot
                            Behavior on width { NumberAnimation { duration: 320; easing.type: Easing.OutCubic } }
                            Behavior on height { NumberAnimation { duration: 320; easing.type: Easing.OutCubic } }
                            Rectangle {
                                visible: !AetherBarConfig.wsNumbers
                                anchors.centerIn: parent
                                width: cell.on ? 0 : (cell.used ? 8 : 6)
                                height: width
                                radius: width / 2
                                color: cell.used ? AetherStyle.textMain : AetherStyle.outlineVar
                                Behavior on width { NumberAnimation { duration: 220 } }
                            }
                            Text {
                                visible: AetherBarConfig.wsNumbers
                                anchors.centerIn: parent
                                text: AetherBarConfig.deskNum(cell.ws)
                                font.family: w.fontFamily
                                font.pixelSize: 12
                                font.weight: cell.on ? Font.Bold : Font.Medium
                                color: cell.on ? AetherStyle.palette.m3onPrimary : (cell.used ? AetherStyle.textMain : AetherStyle.textSub)
                            }
                            MouseArea {
                                anchors.fill: parent
                                anchors.margins: -2
                                cursorShape: Qt.PointingHandCursor
                                onClicked: if (!cell.on) Hypr.focusWorkspace(cell.ws)
                            }
                        }
                    }
                }
            }
        }
    }

    // ---- clock (Ryoku): click for the dashboard ----
    Component {
        id: clockC
        Chip {
            barH: w.barH
            vertical: w.vertical
            active: AetherBarConfig.dashOpen && AetherBarConfig.dashTab === "home"
            onClicked: AetherBarConfig.toggleDash("home", w.screen)
            Label {
                text: w.vertical ? Time.format(AetherBarConfig.clock24h ? "HH\nmm" : "h\nmm\nAP") : Time.format(AetherBarConfig.clock24h ? "HH:mm" : "h:mm AP")
                font.pixelSize: w.vertical ? 14 : 14
                font.weight: Font.DemiBold
                lineHeight: w.vertical ? 0.95 : 1
            }
            Label {
                visible: AetherBarConfig.clockDate && !w.vertical
                text: Time.format("ddd d MMM")
                color: AetherStyle.textSub
            }
        }
    }
    Component {
        id: dateC
        Chip {
            barH: w.barH
            vertical: w.vertical
            onClicked: AetherBarConfig.toggleDash("home", w.screen)
            Sym { text: "calendar_today" }
            Label { text: w.vertical ? Time.format("d") : Time.format("dddd d MMMM") }
        }
    }

    // ---- now playing (Ryoku RailMusic): cover, title, a little equaliser while playing ----
    Component {
        id: musicC
        Chip {
            id: mc
            readonly property var p: Players.active
            // the spin and the equaliser move on one shared 10 fps tick, so the bar redraws 10 times a second
            // while music plays (it was a 20 fps spin plus three out-of-step equaliser timers, ~40 redraws a second per bar)
            property real spin: 0
            property var eq: [4, 4, 4]
            visible: !!p && (p.trackTitle || "") !== ""
            barH: w.barH
            vertical: w.vertical
            pad: 6
            active: AetherBarConfig.dashOpen && (AetherBarConfig.dashTab === "music" || AetherBarConfig.dashTab === "lyrics")
            onClicked: m => {
                if (m.button === Qt.MiddleButton)
                    mc.p.togglePlaying();
                else
                    AetherBarConfig.toggleDash(m.button === Qt.RightButton ? "lyrics" : "music", w.screen);
            }
            onWheel: e => e.angleDelta.y < 0 ? mc.p.next() : mc.p.previous()
            ClippingRectangle {
                width: w.barH - 16
                height: width
                radius: width / 2
                color: AetherStyle.primaryContainer
                Image {
                    anchors.fill: parent
                    source: mc.p ? (mc.p.trackArtUrl || "") : ""
                    fillMode: Image.PreserveAspectCrop
                    asynchronous: true
                    rotation: mc.spin
                }
                Timer {
                    interval: 100
                    repeat: true
                    running: mc.visible && !!mc.p && mc.p.isPlaying && !WinSettings.gameStopVisualizer
                    onTriggered: {
                        mc.spin = (mc.spin + 360 * 100 / 14000) % 360;
                        mc.eq = [3 + Math.random() * 9, 3 + Math.random() * 9, 3 + Math.random() * 9];
                    }
                }
            }
            Label {
                visible: !w.vertical
                text: mc.p ? mc.p.trackTitle + (mc.p.trackArtist ? "  ·  " + mc.p.trackArtist : "") : ""
                width: Math.min(implicitWidth, 220)
                elide: Text.ElideRight
            }
            Row {   // the equaliser
                spacing: 2
                height: 12
                Repeater {
                    model: 3
                    Rectangle {
                        required property int index
                        width: 3
                        radius: 1.5
                        color: AetherStyle.primary
                        anchors.bottom: parent.bottom
                        height: mc.eq[index]
                    }
                }
            }
        }
    }
    Component {
        id: mediaC
        Chip {
            id: md
            readonly property var p: Players.active
            visible: !!p
            barH: w.barH
            vertical: w.vertical
            hoverable: false
            Repeater {
                model: [["skip_previous", 0], [md.p && md.p.isPlaying ? "pause" : "play_arrow", 1], ["skip_next", 2]]
                Sym {
                    required property var modelData
                    text: modelData[0]
                    fill: 1
                    MouseArea {
                        anchors.fill: parent
                        anchors.margins: -4
                        cursorShape: Qt.PointingHandCursor
                        onClicked: parent.modelData[1] === 0 ? md.p.previous() : parent.modelData[1] === 1 ? md.p.togglePlaying() : md.p.next()
                    }
                }
            }
        }
    }

    // ---- system monitor (Ryoku RailSysmon): CPU and memory, from Windows' own counters ----
    Component {
        id: sysC
        Chip {
            id: sc
            barH: w.barH
            vertical: w.vertical
            property int cpu: 0
            property int ram: 0
            property var last: null
            onClicked: AetherBarConfig.toggleDash("system", w.screen)
            Timer {
                interval: 2000
                repeat: true
                running: true
                triggeredOnStart: true
                onTriggered: {
                    const s = Win.FsUtils.systemStats();
                    if (!s || !s.total)
                        return;
                    if (sc.last) {
                        const busy = (s.kernel - sc.last.kernel) + (s.user - sc.last.user);
                        const idle = s.idle - sc.last.idle;
                        if (busy > 0)
                            sc.cpu = Math.max(0, Math.min(100, Math.round((1 - idle / busy) * 100)));
                    }
                    sc.last = { idle: s.idle, kernel: s.kernel, user: s.user };
                    sc.ram = Math.round((1 - s.available / s.total) * 100);
                }
            }
            Sym { text: "memory"; color: sc.cpu > 80 ? AetherStyle.errorAccent : AetherStyle.textMain }
            Label { text: sc.cpu + "%" }
            Sym { text: "memory_alt"; color: sc.ram > 85 ? AetherStyle.errorAccent : AetherStyle.textMain }
            Label { text: sc.ram + "%" }
        }
    }

    // ---- tray ----
    // Left-click opens the app, right-click opens the app's own menu (like the Windows tray). Middle-click or
    // Shift+right-click opens Aether's menu: hide the icon behind the arrow, compact tray, open file location, end task.
    Component {
        id: trayC
        Chip {
            id: tc
            barH: w.barH
            vertical: w.vertical
            hoverable: false
            readonly property bool hypr: w.barLook === "hypr"
            readonly property real icon: hypr ? 17 : w.barH - 18
            readonly property bool empty: all.length === 0
            pad: hypr ? 0 : 6
            gap: !hypr ? 6 : w.vertical ? 12 : 11     // Chip takes 2 off between stacked pieces
            property bool expanded: false
            readonly property var all: SystemTray.items.values.filter(i => i.status !== Status.Passive)
            readonly property int hiddenCount: all.filter(i => (AetherBarConfig.trayHidden || []).indexOf(i.id) >= 0).length
            readonly property bool compact: AetherBarConfig.trayCompact
            visible: all.length > 0
            Repeater {
                id: trayRep
                model: tc.all.filter(i => (tc.expanded && !tc.compact) || (!tc.compact && (AetherBarConfig.trayHidden || []).indexOf(i.id) < 0))
                MouseArea {
                    id: ti
                    required property var modelData
                    readonly property bool tucked: (AetherBarConfig.trayHidden || []).indexOf(modelData.id) >= 0
                    width: tc.icon
                    height: width
                    acceptedButtons: Qt.LeftButton | Qt.RightButton | Qt.MiddleButton
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: m => {
                        if (m.button === Qt.LeftButton)
                            modelData.activate();
                        else if (m.button === Qt.RightButton && !(m.modifiers & Qt.ShiftModifier))
                            modelData.secondaryActivate();    // the app's own right-click menu
                        else {
                            trayMenu.item = modelData;
                            trayMenu.at = ti;
                            trayMenu.visible = true;
                        }
                    }
                    IconImage {
                        anchors.fill: parent
                        source: Icons.getTrayIcon(ti.modelData.id, ti.modelData.icon)
                        opacity: ti.tucked ? 0.55 : 1
                        scale: ti.containsMouse ? 1.15 : 1
                        Behavior on scale { NumberAnimation { duration: 180; easing.type: Easing.OutBack } }
                    }
                }
            }
            // the arrow: shows the hidden icons (or, compact, all of them)
            MouseArea {
                id: arrow
                visible: tc.compact || tc.hiddenCount > 0
                width: tc.icon
                height: width
                hoverEnabled: true
                cursorShape: Qt.PointingHandCursor
                acceptedButtons: Qt.LeftButton | Qt.RightButton
                onClicked: m => {
                    if (m.button === Qt.RightButton)
                        AetherBarConfig.trayCompact = !AetherBarConfig.trayCompact;
                    else if (tc.compact)
                        trayFly.visible = !trayFly.visible;
                    else
                        tc.expanded = !tc.expanded;
                }
                Sym {
                    anchors.centerIn: parent
                    text: tc.compact ? (w.vertical ? (w.edge === "right" ? "chevron_left" : "chevron_right") : "keyboard_arrow_up") : w.vertical ? (tc.expanded ? "expand_less" : "expand_more") : (tc.expanded ? "chevron_right" : "chevron_left")
                    rotation: tc.compact && trayFly.visible ? 180 : 0
                    opacity: arrow.containsMouse || trayFly.visible ? 1 : 0.75
                    Behavior on rotation { NumberAnimation { duration: 220; easing.type: Easing.OutCubic } }
                }
            }

            // compact tray: every icon in a small panel under the arrow (left-click opens, right-click its menu)
            PopupWindow {
                id: trayFly
                anchor.item: arrow
                anchor.rect.y: w.vertical ? arrow.height / 2 - implicitHeight / 2 : arrow.height + 10
                anchor.rect.x: !w.vertical ? arrow.width / 2 - implicitWidth / 2 : w.edge === "right" ? -implicitWidth - 14 : arrow.width + 14
                readonly property int cols: Math.min(4, Math.max(1, tc.all.length))
                implicitWidth: cols * 40 + 16
                implicitHeight: Math.ceil(tc.all.length / cols) * 40 + 16
                color: "transparent"
                visible: false
                Rectangle {
                    anchors.fill: parent
                    radius: 16
                    color: AetherStyle.surface
                    border.width: 1
                    border.color: Qt.alpha(AetherStyle.outlineVar, 0.6)
                    Grid {
                        x: 8
                        y: 8
                        columns: trayFly.cols
                        Repeater {
                            model: trayFly.visible ? tc.all : []
                            MouseArea {
                                id: fi
                                required property var modelData
                                width: 40
                                height: 40
                                acceptedButtons: Qt.LeftButton | Qt.RightButton | Qt.MiddleButton
                                hoverEnabled: true
                                cursorShape: Qt.PointingHandCursor
                                onClicked: m => {
                                    if (m.button === Qt.LeftButton) {
                                        trayFly.visible = false;
                                        modelData.activate();
                                    } else if (m.button === Qt.RightButton && !(m.modifiers & Qt.ShiftModifier)) {
                                        trayFly.visible = false;
                                        modelData.secondaryActivate();    // the app's own right-click menu
                                    } else {
                                        trayFly.visible = false;
                                        trayMenu.item = modelData;
                                        trayMenu.at = arrow;
                                        trayMenu.visible = true;
                                    }
                                }
                                Rectangle {
                                    anchors.fill: parent
                                    anchors.margins: 2
                                    radius: 10
                                    color: fi.containsMouse ? Qt.alpha(AetherStyle.primary, 0.14) : "transparent"
                                }
                                IconImage {
                                    anchors.centerIn: parent
                                    width: 22
                                    height: 22
                                    source: Icons.getTrayIcon(fi.modelData.id, fi.modelData.icon)
                                }
                            }
                        }
                    }
                    HoverHandler {
                        id: flyHover
                    }
                }
                Timer {    // closes once the mouse has left it for a moment
                    running: trayFly.visible && !flyHover.hovered && !arrow.containsMouse
                    interval: 1600
                    onTriggered: trayFly.visible = false
                }
            }

            PopupWindow {
                id: trayMenu
                property var item: null
                property Item at: arrow
                anchor.item: at
                anchor.rect.y: !at ? 0 : w.vertical ? at.height / 2 - implicitHeight / 2 : at.height + 10
                anchor.rect.x: !at ? 0 : !w.vertical ? at.width / 2 - implicitWidth / 2 : w.edge === "right" ? -implicitWidth - 14 : at.width + 14
                implicitWidth: 230
                implicitHeight: tmCol.height + 12
                color: "transparent"
                visible: false
                Rectangle {
                    anchors.fill: parent
                    radius: 16
                    color: AetherStyle.surface
                    border.width: 1
                    border.color: Qt.alpha(AetherStyle.outlineVar, 0.6)
                    Column {
                        id: tmCol
                        x: 6
                        y: 6
                        width: parent.width - 12
                        Repeater {
                            model: trayMenu.item ? [
                                { icon: "menu", label: "App menu", run: () => trayMenu.item.secondaryActivate() },
                                { icon: AetherBarConfig.isTrayHidden(trayMenu.item.id) ? "visibility" : "visibility_off",
                                  label: AetherBarConfig.isTrayHidden(trayMenu.item.id) ? "Show on the bar" : "Hide behind the arrow",
                                  run: () => AetherBarConfig.toggleTrayHidden(trayMenu.item.id) },
                                { icon: AetherBarConfig.trayCompact ? "unfold_more" : "unfold_less",
                                  label: AetherBarConfig.trayCompact ? "Full tray" : "Compact tray",
                                  run: () => AetherBarConfig.trayCompact = !AetherBarConfig.trayCompact }
                            ].concat(typeof trayMenu.item.endTask === "function" ? [
                                { icon: "folder_open", label: "Open file location", run: () => trayMenu.item.openFileLocation() },
                                { icon: "close", label: "End task", run: () => trayMenu.item.endTask(), off: !trayMenu.item.canEndTask() }
                            ] : []) : []
                            Rectangle {
                                id: mr
                                required property var modelData
                                width: tmCol.width
                                height: 34
                                radius: 10
                                opacity: mr.modelData.off ? 0.4 : 1
                                color: mra.containsMouse && !mr.modelData.off ? Qt.alpha(AetherStyle.primary, 0.14) : "transparent"
                                Sym {
                                    x: 10
                                    anchors.verticalCenter: parent.verticalCenter
                                    text: mr.modelData.icon
                                }
                                Label {
                                    x: 38
                                    anchors.verticalCenter: parent.verticalCenter
                                    text: mr.modelData.label
                                }
                                MouseArea {
                                    id: mra
                                    anchors.fill: parent
                                    hoverEnabled: true
                                    cursorShape: mr.modelData.off ? Qt.ArrowCursor : Qt.PointingHandCursor
                                    onClicked: {
                                        if (mr.modelData.off)
                                            return;
                                        trayMenu.visible = false;
                                        mr.modelData.run();
                                    }
                                }
                            }
                        }
                    }
                    HoverHandler {
                        id: tmHover
                    }
                }
                Timer {    // closes once the mouse has left it for a moment
                    running: trayMenu.visible && !tmHover.hovered
                    interval: 1600
                    onTriggered: trayMenu.visible = false
                }
            }
        }
    }

    // ---- volume ----
    Component {
        id: volC
        Chip {
            barH: w.barH
            vertical: w.vertical
            onClicked: m => {
                if (m.button === Qt.LeftButton && Audio.sink && Audio.sink.audio)
                    Audio.sink.audio.muted = !Audio.muted;
            }
            onWheel: e => e.angleDelta.y > 0 ? Audio.incrementVolume(0.05) : Audio.decrementVolume(0.05)
            Sym { text: Icons.getVolumeIcon(Audio.volume, Audio.muted) }
            Label { text: Math.round(Audio.volume * 100) + "%" }
        }
    }

    // ---- network ----
    Component {
        id: netC
        Chip {
            barH: w.barH
            vertical: w.vertical
            pad: 8
            onClicked: Quickshell.execDetached(["explorer.exe", "ms-settings:network-status"])
            Sym {
                text: !Nmcli.isConnected ? "signal_wifi_off" : Win.Network.ethernetConnected ? "lan" : "wifi"
                color: Nmcli.isConnected ? AetherStyle.textMain : AetherStyle.textSub
            }
        }
    }

    // ---- battery (laptops only) ----
    Component {
        id: batC
        Chip {
            id: bc
            readonly property var dev: UPower.displayDevice
            readonly property bool laptop: !!dev && dev.ready && dev.isLaptopBattery
            readonly property int pct: laptop ? Math.round(dev.percentage * 100) : 0
            readonly property bool charging: laptop && dev.state === UPowerDeviceState.Charging
            visible: laptop
            barH: w.barH
            vertical: w.vertical
            onClicked: Quickshell.execDetached(["explorer.exe", "ms-settings:batterysaver"])
            Sym {
                text: bc.charging ? "battery_charging_full" : bc.pct > 90 ? "battery_full" : bc.pct > 60 ? "battery_5_bar" : bc.pct > 30 ? "battery_3_bar" : bc.pct > 12 ? "battery_1_bar" : "battery_alert"
                color: bc.pct <= 12 && !bc.charging ? AetherStyle.errorAccent : AetherStyle.textMain
            }
            Label { text: bc.pct + "%" }
        }
    }

    // ---- notifications ----
    Component {
        id: notifC
        Chip {
            id: nc
            readonly property int n: Notifs.notClosed.length
            readonly property bool dnd: PersistentState.doNotDisturb
            barH: w.barH
            vertical: w.vertical
            pad: 8
            active: !!w.st && w.st.sidebar
            onClicked: m => {
                if (m.button === Qt.RightButton)
                    PersistentState.doNotDisturb = !PersistentState.doNotDisturb;
                else if (w.st)
                    w.st.sidebar = !w.st.sidebar;
            }
            Sym {
                text: nc.dnd ? "notifications_off" : nc.n > 0 ? "notifications_unread" : "notifications"
                fill: nc.n > 0 ? 1 : 0
            }
            Rectangle {
                visible: nc.n > 0
                width: Math.max(18, cnt.implicitWidth + 8)
                height: 18
                radius: 9
                color: AetherStyle.primary
                Text {
                    id: cnt
                    anchors.centerIn: parent
                    text: nc.n > 99 ? "99+" : nc.n
                    font.family: w.fontFamily
                    font.pixelSize: 11
                    font.weight: Font.Bold
                    color: AetherStyle.palette.m3onPrimary
                }
            }
        }
    }

    // ---- power: a row that opens out of the button (lock, sleep, sign out, restart, shut down) ----
    Component {
        id: powerC
        Chip {
            id: pc
            property bool open: false
            property int armed: -1
            barH: w.barH
            vertical: w.vertical
            pad: 8
            active: open
            onClicked: { open = !open; armed = -1; }
            onHoveredChanged: if (!hovered) closeT.restart(); else closeT.stop()
            Timer { id: closeT; interval: 2200; onTriggered: { pc.open = false; pc.armed = -1; } }
            readonly property var acts: [
                { icon: "lock", tip: "Lock", run: () => WinSettings.ipc("lock", "lock", []) },
                { icon: "bedtime", tip: "Sleep", run: () => SessionManager.suspend() },
                { icon: "logout", tip: "Sign out", confirm: true, run: () => SessionManager.logout() },
                { icon: "restart_alt", tip: "Restart", confirm: true, run: () => SessionManager.reboot() },
                { icon: "power_settings_new", tip: "Shut down", confirm: true, run: () => SessionManager.poweroff() }
            ]
            Grid {
                rows: w.vertical ? -1 : 1
                columns: w.vertical ? 1 : -1
                spacing: 2
                width: w.vertical || pc.open ? implicitWidth : 0
                height: !w.vertical || pc.open ? implicitHeight : 0
                clip: true
                Behavior on width { NumberAnimation { duration: 320; easing.type: Easing.OutCubic } }
                Behavior on height { NumberAnimation { duration: 320; easing.type: Easing.OutCubic } }
                Repeater {
                    model: pc.acts.slice(0, 4)
                    Rectangle {
                        id: pb
                        required property var modelData
                        required property int index
                        width: w.barH - 12
                        height: width
                        radius: width / 2
                        color: pc.armed === index ? AetherStyle.errorContainer : (pa.containsMouse ? AetherStyle.palette.m3surfaceContainerHigh : "transparent")
                        MaterialIcon {
                            anchors.centerIn: parent
                            text: pc.armed === pb.index ? "check" : pb.modelData.icon
                            color: pc.armed === pb.index ? AetherStyle.textOnError : AetherStyle.textMain
                        }
                        MouseArea {
                            id: pa
                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onClicked: {
                                if (pb.modelData.confirm && pc.armed !== pb.index) {
                                    pc.armed = pb.index;
                                    return;
                                }
                                pc.open = false;
                                pb.modelData.run();
                            }
                        }
                    }
                }
            }
            Sym {
                text: pc.armed === 4 ? "check" : "power_settings_new"
                color: pc.open ? AetherStyle.errorAccent : AetherStyle.textMain
                MouseArea {
                    anchors.fill: parent
                    anchors.margins: -6
                    enabled: pc.open
                    cursorShape: Qt.PointingHandCursor
                    onClicked: {
                        if (pc.armed !== 4) {
                            pc.armed = 4;
                            return;
                        }
                        pc.open = false;
                        pc.acts[4].run();
                    }
                }
            }
        }
    }

    // ---- active window (end-4) ----
    Component {
        id: winC
        Chip {
            id: wc
            readonly property var t: Hypr.activeToplevel
            readonly property string title: t ? (t.title || "") : ""
            visible: title !== ""
            barH: w.barH
            vertical: w.vertical
            hoverable: false
            IconImage {
                width: 16
                height: 16
                visible: source !== ""
                source: {
                    const c = wc.t && wc.t.lastIpcObject ? (wc.t.lastIpcObject.class || "") : "";
                    const e = c !== "" ? DesktopEntries.heuristicLookup(c) : null;
                    return e && e.icon ? Quickshell.iconPath(e.icon, true) : "";
                }
            }
            Label {
                visible: !w.vertical
                text: wc.title
                width: Math.min(implicitWidth, 280)
                elide: Text.ElideRight
                color: AetherStyle.textSub
            }
        }
    }

    // ---- weather (end-4) ----
    Component {
        id: weatherC
        Chip {
            barH: w.barH
            vertical: w.vertical
            visible: !!Weather.cc
            onClicked: AetherBarConfig.toggleDash("home", w.screen)
            Sym { text: Weather.icon }
            Label { text: Weather.temp }
        }
    }

    // ---- keyboard layout (DarkShadowShell) ----
    Component {
        id: kbC
        Chip {
            barH: w.barH
            vertical: w.vertical
            hoverable: false
            Sym { text: Hypr.capsLock ? "keyboard_capslock_badge" : "keyboard" }
            Label { text: Hypr.kbLayout }
        }
    }

    // ---- named desktop: the desktop you are on, by name. Click (or right-click) for the desktops menu: go to
    // another, rename, create, delete, a wallpaper for this desktop or for all. The wheel steps through them. ----
    Component {
        id: deskC
        Chip {
            id: dc
            property bool menu: false
            readonly property int ws: Hypr.activeWsId
            barH: w.barH
            vertical: w.vertical
            pad: 12
            active: menu
            onClicked: menu = !menu
            onWheel: e => {
                const n = dc.ws + (e.angleDelta.y > 0 ? -1 : 1);
                // stay on this monitor's block of 10
                if (n >= 1 && Math.floor((n - 1) / 10) === Math.floor((dc.ws - 1) / 10))
                    Hypr.focusWorkspace(n);
            }
            Sym { text: "desktop_windows"; fill: dc.menu ? 1 : 0 }
            Label { text: w.vertical ? String(AetherBarConfig.deskNum(dc.ws)) : AetherBarConfig.deskName(dc.ws) }
            Sym { visible: !w.vertical; text: "expand_more"; opacity: 0.6; rotation: dc.menu ? 180 : 0; Behavior on rotation { NumberAnimation { duration: 200 } } }
            LazyLoader {
                active: dc.menu
                DeskMenu {
                    screen: w.screen
                    // the menu's window covers the screen: hang it under the chip, or beside it on a side bar
                    px: !w.vertical ? dc.mapToItem(null, 0, 0).x : w.edge === "right" ? w.screen.width - w.inset - 300 : w.inset + 10
                    py: !w.vertical ? dc.mapToItem(null, 0, dc.height).y : dc.mapToItem(null, 0, 0).y
                    onDone: dc.menu = false
                }
            }
        }
    }

    // ---- CPU / memory / GPU rings (the GPU one only with an NVIDIA card); click for the details ----
    Component {
        id: ringsC
        Chip {
            id: rc
            barH: w.barH
            vertical: w.vertical
            pad: 8
            readonly property real rs: w.barH - 14
            Component.onCompleted: AetherStats.users++
            Component.onDestruction: AetherStats.users--
            onClicked: {
                if (AetherBarConfig.rail)
                    w.openPanel("stats", rc);
                else
                    AetherBarConfig.toggleDash("system", w.screen);
            }
            ARing { size: rc.rs; value: AetherStats.cpu; icon: "memory"; iconSize: rc.rs * 0.55 }
            ARing { size: rc.rs; value: AetherStats.ram; icon: "memory_alt"; iconSize: rc.rs * 0.55 }
            ARing { size: rc.rs; value: AetherStats.gpu; icon: "developer_board"; iconSize: rc.rs * 0.55; visible: AetherStats.hasGpu }
        }
    }

    // ---- island chip: what is playing (or the time), opens the notch island's panel under it ----
    Component {
        id: islandC
        Chip {
            id: ic
            readonly property var p: Players.active
            barH: w.barH
            vertical: w.vertical
            pad: 10
            active: AetherBarConfig.islandOpen && AetherBarConfig.islandScreen === w.screen
            onClicked: m => {
                if (m.button === Qt.MiddleButton && ic.p)
                    ic.p.togglePlaying();
                else
                    AetherBarConfig.toggleIsland(m.button === Qt.RightButton ? "today" : "media", w.screen);
            }
            onWheel: e => {
                if (!ic.p)
                    return;
                if (e.angleDelta.y > 0)
                    ic.p.previous();
                else
                    ic.p.next();
            }
            Sym { text: ic.p ? (ic.p.isPlaying ? "graphic_eq" : "music_note") : "radio_button_checked"; color: AetherStyle.primary }
            Label {
                visible: !w.vertical
                text: ic.p && ic.p.trackTitle ? ic.p.trackTitle : Time.format(AetherBarConfig.clock24h ? "HH:mm" : "h:mm AP")
                width: Math.min(implicitWidth, 200)
                elide: Text.ElideRight
            }
        }
    }

    // ---- date and time in one, plain text (for a centred clock) ----
    Component {
        id: dtC
        Chip {
            id: dtc
            barH: w.barH
            vertical: w.vertical
            pad: 10
            onClicked: AetherBarConfig.rail ? w.openPanel("today", dtc) : AetherBarConfig.toggleDash("home", w.screen)
            Label { text: Time.format(w.vertical ? (AetherBarConfig.clock24h ? "HH\nmm" : "h\nmm\nAP") : "ddd d MMM   " + (AetherBarConfig.clock24h ? "HH:mm" : "h:mm AP")); font.weight: Font.DemiBold }
        }
    }

    // ---- panel buttons (the side rail's, usable on any bar): apps, forecast, stats, today. Each slides out its
    // frosted panel beside a side bar or under a top bar; click again, press Escape or move off it to close ----
    Component {
        id: panelC
        Chip {
            id: pnc
            readonly property bool sel: AetherBarConfig.railPanel === w.wid && AetherBarConfig.railScreen === w.screen
            readonly property int badge: w.wid === "today" ? Notifs.notClosed.length : 0
            barH: w.barH
            vertical: w.vertical
            pad: 8
            active: sel
            onClicked: w.openPanel(w.wid, pnc)
            Item {
                width: 22
                height: 22
                Sym {
                    anchors.centerIn: parent
                    text: w.wid === "apps" ? "apps" : w.wid === "forecast" ? (Weather.cc ? Weather.icon : "partly_cloudy_day") : w.wid === "stats" ? "monitoring" : "calendar_month"
                    fill: pnc.sel ? 1 : 0
                    color: pnc.sel ? AetherStyle.palette.m3onPrimaryContainer : AetherStyle.textMain
                }
                Rectangle {
                    visible: pnc.badge > 0
                    x: parent.width - 8
                    y: -6
                    width: Math.max(15, bdg.implicitWidth + 6)
                    height: 15
                    radius: 7.5
                    color: "#e5484d"
                    Text { id: bdg; anchors.centerIn: parent; text: pnc.badge > 99 ? "99+" : pnc.badge; font.family: w.fontFamily; font.pixelSize: 9; font.weight: Font.Bold; color: "#ffffff" }
                }
            }
            Label {
                visible: w.wid === "forecast" && !!Weather.cc && !w.vertical
                text: Weather.temp
            }
        }
    }

    // ---- notch: a gap in the bar as wide as the resting island; the island (AetherIsland) hangs from the top
    // edge into it. Tells the island where it is ----
    Component {
        id: notchC
        Item {
            id: nt
            readonly property var p: Players.active
            readonly property bool playing: !!p && (p.trackTitle || "") !== ""
            readonly property real ear: 12
            // the island's resting size (AetherIsland uses the same numbers, so it opens out of exactly this shape)
            readonly property real pillW: (playing ? 360 : 170) + (ntHover.hovered ? 16 : 0)
            property real shapeW: pillW + ear * 2
            Behavior on shapeW { NumberAnimation { duration: 460; easing.type: Easing.OutBack; easing.overshoot: 0.9 } }
            width: (playing ? 360 : 170) + 24 + 8
            height: w.barH - 8
            Behavior on width { NumberAnimation { duration: 460; easing.type: Easing.OutBack; easing.overshoot: 0.9 } }
            readonly property string sname: w.screen ? w.screen.name : ""
            // how far above this item the screen's top edge is (the notch hangs from it)
            property real topOff: 0
            // while the island is open on this screen it draws itself; the notch here steps aside
            readonly property bool islandUp: AetherBarConfig.islandOpen && (AetherBarConfig.islandScreen === w.screen || AetherBarConfig.islandScreen === null)
            // Notch colour (Settings > Aether bar > Notch): black like the rival island, the Aether bar's own
            // colour, see-through and roundness, or the accent colour
            readonly property string nc: AetherBarConfig.notchColor
            readonly property color fill: nc === "bar" ? Qt.alpha(AetherStyle.surface, AetherBarConfig.barOpacity) : nc === "accent" ? AetherStyle.primaryContainer : "#000000"
            readonly property color ink: nc === "bar" ? AetherStyle.textMain : nc === "accent" ? AetherStyle.textOnPrimaryContainer : "#ffffff"
            function report() {
                if (!w.screen || !nt.visible)
                    return;
                nt.topOff = -nt.mapToItem(null, 0, 0).y;
                const c = nt.mapToItem(null, nt.width / 2, nt.height);
                const old = AetherBarConfig.notchSlots[nt.sname];
                const slot = { x: Math.round(c.x), h: Math.round(c.y + 4) };
                if (!old || old.x !== slot.x || old.h !== slot.h)
                    AetherBarConfig.setNotchSlot(nt.sname, slot);
            }
            Timer {
                interval: 400
                repeat: true
                running: true
                triggeredOnStart: true
                onTriggered: nt.report()
            }
            Component.onDestruction: AetherBarConfig.setNotchSlot(nt.sname, null)

            property var eq: [4, 6, 4, 5]
            Timer {
                interval: 280   // a step, no tween: the bar redraws ~4 times a second instead of nonstop (smooth WM / Alt+Tab)
                repeat: true
                running: nt.playing && nt.p.isPlaying && !nt.islandUp && !WinSettings.gameStopVisualizer
                onTriggered: nt.eq = [3 + Math.random() * 11, 3 + Math.random() * 11, 3 + Math.random() * 11, 3 + Math.random() * 11]
            }

            // the black notch: from the screen's top edge down to just under the bar, its top corners curving out
            Item {
                id: ntBody
                readonly property real corner: Math.min(20, height / 2)
                // stays inside the bar like every other widget (it used to hang from the screen's top edge and
                // poke out over the bar - two bars on top of each other). A "notch" bar draws the hanging shape.
                x: (nt.width - width) / 2
                y: w.barEach ? -4 : 0
                width: nt.pillW
                height: nt.height + (w.barEach ? 8 : 0)
                opacity: nt.islandUp ? 0 : 1
                Behavior on opacity { NumberAnimation { duration: 120 } }
                HoverHandler { id: ntHover }
                Rectangle {
                    anchors.fill: parent
                    visible: w.barLook !== "notch"
                    radius: nt.nc === "black" ? height / 2 : Math.min(height / 2, w.barRadius)
                    color: nt.fill
                    border.width: nt.nc === "bar" ? 1 : 0
                    border.color: w.barGlass ? Qt.rgba(1, 1, 1, 0.22) : Qt.alpha(AetherStyle.outlineVar, 0.6)
                    // "Match the bar" on a Liquid Glass bar: the same glass as the islands round it
                    Loader {
                        id: ntGlass
                        readonly property real r: parent.radius
                        anchors.fill: parent
                        active: nt.nc === "bar" && w.barGlass
                        sourceComponent: LiquidGlass {
                            radius: ntGlass.r
                            bezel: Math.min(10, Math.min(width, height) * 0.32)
                            refraction: 8
                            rim: 0.9
                            source: Wallpapers.current ? "file:///" + Wallpapers.current.split("\\").join("/") : ""
                            screenSize: w.screen ? Qt.size(w.screen.width, w.screen.height) : Qt.size(1920, 1080)
                            opacity: Math.max(0.7, AetherBarConfig.barOpacity)
                            tint: Qt.alpha(AetherStyle.surface, Math.min(0.55, AetherBarConfig.barOpacity * 0.45))
                        }
                    }
                }
                MouseArea {
                    anchors.fill: parent
                    acceptedButtons: Qt.LeftButton | Qt.RightButton | Qt.MiddleButton
                    cursorShape: Qt.PointingHandCursor
                    onClicked: m => {
                        if (m.button === Qt.MiddleButton) {
                            nt.p && nt.p.togglePlaying();
                            return;
                        }
                        AetherBarConfig.islandScreen = w.screen;
                        AetherBarConfig.islandOpen = true;
                    }
                    onWheel: e => {
                        if (nt.p)
                            e.angleDelta.y < 0 ? nt.p.next() : nt.p.previous();
                    }
                }
                // cover, title, equaliser, time (the weather or a clock icon when nothing plays)
                Item {
                    x: 12
                    y: (parent.height - height) / 2
                    width: parent.width - 24
                    height: nt.height
                    ClippingRectangle {
                        id: ntArt
                        visible: nt.playing
                        anchors.verticalCenter: parent.verticalCenter
                        width: Math.max(16, parent.height - 8)
                        height: width
                        radius: width / 2
                        color: AetherStyle.primaryContainer
                        Image {
                            anchors.fill: parent
                            source: nt.p ? (nt.p.trackArtUrl || "") : ""
                            fillMode: Image.PreserveAspectCrop
                            asynchronous: true
                            sourceSize.width: 64
                        }
                    }
                    Text {
                        visible: nt.playing
                        x: ntArt.width + 10
                        anchors.verticalCenter: parent.verticalCenter
                        width: ntEq.x - x - 10
                        text: nt.p ? nt.p.trackTitle : ""
                        elide: Text.ElideRight
                        color: nt.ink
                        font.family: w.fontFamily
                        font.pixelSize: 13
                        font.weight: Font.Medium
                    }
                    Sym {
                        visible: !nt.playing
                        anchors.verticalCenter: parent.verticalCenter
                        text: Weather.cc ? Weather.icon : "schedule"
                        color: Qt.alpha(nt.ink, 0.8)
                    }
                    Row {
                        id: ntEq
                        visible: nt.playing
                        x: ntTime.x - width - 10
                        anchors.verticalCenter: parent.verticalCenter
                        height: 14
                        spacing: 2
                        Repeater {
                            model: 4
                            Rectangle {
                                required property int index
                                width: 3
                                radius: 1.5
                                anchors.bottom: parent.bottom
                                color: AetherStyle.primary
                                height: nt.p && nt.p.isPlaying ? nt.eq[index] : 3
                            }
                        }
                    }
                    Text {
                        id: ntTime
                        x: parent.width - width
                        anchors.verticalCenter: parent.verticalCenter
                        text: Time.format(AetherBarConfig.clock24h ? "HH:mm" : "h:mm AP")
                        color: nt.ink
                        font.family: w.fontFamily
                        font.pixelSize: 13
                        font.weight: Font.DemiBold
                    }
                }
            }
        }
    }

    Component {
        id: spacerC
        Item {
            width: w.vertical ? w.barH - 8 : 9
            height: w.vertical ? 9 : w.barH - 8
            Rectangle {
                anchors.centerIn: parent
                width: w.vertical ? parent.width * 0.5 : 1
                height: w.vertical ? 1 : parent.height * 0.5
                color: AetherStyle.outlineVar
            }
        }
    }
}
