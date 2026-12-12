// Aether shell (AGPL-3.0-or-later). The notch island: a black island hanging from the top edge of the screen,
// its top corners curving out into the edge ("ears"). Works on its own over any bar, or with none
// (Settings > Aether shell > Bar > Notch island).
//  - Resting: the song's cover, its title, a little equaliser and the time (just the time when nothing plays).
//  - Click it: it grows into a panel with tabs (Media, Today, Wallpapers, Weather; which and in what order is
//    `notchTabs`) and the date and time; it folds back when the mouse has been off it for a moment.
//  - A new notification drops out of it as a banner for a few seconds (`notchBanner`); click the banner for Today.
// Middle-click plays / pauses, the wheel skips. Only the island itself takes the mouse; the rest of its window
// lets clicks through.
pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Shapes
import QtQuick.Effects
import Quickshell
import Quickshell.Wayland
import Quickshell.Widgets
import Caelestia.State
import qs.services

Variants {
    // with only the Island chip on the bar (no resting notch) every screen gets one, shown just while it is open
    model: Screens.screens

    PanelWindow {

        id: win

        required property ShellScreen modelData
        readonly property var cfg: AetherBarConfig
        // where the bar's Notch widget sits on this screen ({x, h}); null when this screen's bar has none
        readonly property var slot: cfg.notchSlots[modelData.name] || null
        readonly property var p: Players.active
        readonly property bool playing: !!p && (p.trackTitle || "") !== ""
        readonly property bool open: cfg.islandOpen && (cfg.islandScreen === modelData || cfg.islandScreen === null)
        property var banner: null
        readonly property string mode: open ? "open" : banner ? "banner" : "pill"
        readonly property var tabs: {
            const all = {
                media: { id: "media", name: "Media", icon: "music_note" },
                today: { id: "today", name: "Today", icon: "today" },
                walls: { id: "walls", name: "Wallpapers", icon: "wallpaper" },
                weather: { id: "weather", name: "Weather", icon: "partly_cloudy_day" }
            };
            const l = cfg.notchTabs.filter(t => !!all[t]).map(t => all[t]);
            return l.length > 0 ? l : [all.media];
        }
        readonly property string tab: tabs.some(t => t.id === cfg.islandTab) ? cfg.islandTab : tabs[0].id
        // the notch colour (Settings > Aether bar > Notch), as on the bar's Notch widget; the opened panel stays
        // nearly solid even with a see-through bar, so what is in it reads over any window
        readonly property color fill: cfg.notchColor === "bar" ? Qt.alpha(AetherStyle.surface, Math.max(0.92, cfg.barOpacity))
            : cfg.notchColor === "accent" ? AetherStyle.primaryContainer : "#000000"
        readonly property color ink: cfg.notchColor === "bar" ? AetherStyle.textMain : cfg.notchColor === "accent" ? AetherStyle.textOnPrimaryContainer : "#ffffff"

        // sizes of the island for each mode (without the ears)
        readonly property real ear: 12
        readonly property real pillH: slot ? slot.h : Math.max(32, cfg.barHeight)
        // the pill does not grow on hover: a hovered size that included the grown edge kept the pointer inside, so it
        // could stay expanded after the pointer left (hover still shows in its colour)
        readonly property real targetW: mode === "open" ? Math.min(800, modelData.width - 60)
            : mode === "banner" ? 460
            : playing ? 360 : 170
        readonly property real targetH: mode === "open" ? Math.min(460, modelData.height - 80)
            : mode === "banner" ? 86
            : pillH
        property real bw: targetW
        property real bh: targetH
        Behavior on bw { NumberAnimation { duration: 460; easing.type: Easing.OutBack; easing.overshoot: 0.9 } }
        Behavior on bh { NumberAnimation { duration: 460; easing.type: Easing.OutBack; easing.overshoot: 0.9 } }
        readonly property real corner: Math.min(mode === "open" ? 30 : 20, bh / 2)

        screen: modelData
        // at rest the bar's Notch widget draws the notch itself (always solid, whatever window is on top); this
        // window opens over it, out of the same shape, for the panel and banners, and goes once it has folded back
        readonly property bool wanted: mode === "open" || (mode === "banner" && !!slot)
        visible: wanted || Math.abs(bh - targetH) > 1 || Math.abs(bw - targetW) > 1
        color: "transparent"
        anchors { top: true; left: true; right: true }
        implicitHeight: Math.min(480, modelData.height - 40) + 20
        exclusionMode: ExclusionMode.Ignore
        WlrLayershell.layer: WlrLayer.Top
        WlrLayershell.namespace: "aether-notch"
        mask: Region { item: body }

        // ---- the banner: the newest notification, for a few seconds ----
        // the newest notification is list[0] (Notifs prepends). Track that object, not the count: one closing and one
        // arriving in the same tick leaves the count unchanged, and [n - 1] is the oldest entry
        property var seenTop: Notifs.list[0] ?? null
        Connections {
            target: Notifs
            function onListChanged() {
                const top = Notifs.list[0] ?? null;
                if (top && top !== win.seenTop && !top.closed && win.cfg.notchBanner && !PersistentState.doNotDisturb && !win.open) {
                    win.banner = top;
                    bannerT.restart();
                }
                win.seenTop = top;
            }
        }
        Timer {
            id: bannerT
            interval: 5000
            onTriggered: if (!hover.hovered) win.banner = null; else restart()
        }

        // folds back once the mouse has been off it a moment
        Timer {
            running: win.open && !hover.hovered
            interval: win.slot ? 900 : 2500
            onTriggered: win.cfg.islandOpen = false
        }

        // the equaliser (and nothing else) ticks while a song plays
        property var eq: [4, 6, 4, 5]
        Timer {
            interval: 280   // a step, no tween: the bar redraws ~4 times a second instead of nonstop (smooth WM / Alt+Tab)
            repeat: true
            running: win.mode === "pill" && win.playing && win.p.isPlaying && !WinSettings.gameStopVisualizer
            onTriggered: win.eq = [3 + Math.random() * 11, 3 + Math.random() * 11, 3 + Math.random() * 11, 3 + Math.random() * 11]
        }

        // the shape lives outside `body` (which clips its content), so its shadow is not cut off
            // the black shape with its ears (with the bar pills' drop shadow, so the panel and banner match the bar)
            Shape {
                x: body.x
                y: body.y
                width: body.width
                height: body.height
                layer.enabled: true
                layer.effect: MultiEffect {
                    shadowEnabled: true
                    shadowColor: "#000000"
                    shadowOpacity: 0.35
                    shadowBlur: 0.6
                    shadowVerticalOffset: 3
                }
                preferredRendererType: Shape.CurveRenderer
                ShapePath {
                    readonly property real r: win.ear
                    fillColor: win.fill
                    strokeColor: "transparent"
                    startX: 0
                    startY: 0
                    PathArc { x: win.ear; y: win.ear; radiusX: win.ear; radiusY: win.ear }
                    PathLine { x: win.ear; y: body.height - win.corner }
                    PathArc { x: win.ear + win.corner; y: body.height; radiusX: win.corner; radiusY: win.corner; direction: PathArc.Counterclockwise }
                    PathLine { x: body.width - win.ear - win.corner; y: body.height }
                    PathArc { x: body.width - win.ear; y: body.height - win.corner; radiusX: win.corner; radiusY: win.corner; direction: PathArc.Counterclockwise }
                    PathLine { x: body.width - win.ear; y: win.ear }
                    PathArc { x: body.width; y: 0; radiusX: win.ear; radiusY: win.ear }
                    PathLine { x: 0; y: 0 }
                }
            }

        Item {
            id: body
            x: win.slot ? Math.max(0, Math.min(win.slot.x - width / 2, win.width - width)) : (win.width - width) / 2
            y: 0
            width: win.bw + win.ear * 2
            height: win.bh
            clip: true

            HoverHandler { id: hover }

            MouseArea {
                anchors.fill: parent
                z: -1
                enabled: win.mode !== "open"
                acceptedButtons: Qt.LeftButton | Qt.RightButton | Qt.MiddleButton
                cursorShape: Qt.PointingHandCursor
                onClicked: m => {
                    if (m.button === Qt.MiddleButton) {
                        win.p && win.p.togglePlaying();
                        return;
                    }
                    if (win.mode === "banner") {
                        win.banner = null;
                        win.cfg.islandTab = "today";
                    }
                    win.cfg.islandScreen = win.modelData;
                    win.cfg.islandOpen = true;
                }
                onWheel: e => {
                    if (!win.p)
                        return;
                    e.angleDelta.y < 0 ? win.p.next() : win.p.previous();
                }
            }

            // ---------------- resting ----------------
            Item {
                id: pill
                x: win.ear + 8
                width: body.width - win.ear * 2 - 16
                height: win.pillH
                opacity: win.mode === "pill" ? 1 : 0
                visible: opacity > 0
                Behavior on opacity { NumberAnimation { duration: 180 } }
                ClippingRectangle {
                    id: pArt
                    visible: win.playing
                    anchors.verticalCenter: parent.verticalCenter
                    width: parent.height - 12
                    height: width
                    radius: width / 2
                    color: AetherStyle.primaryContainer
                    Image {
                        anchors.fill: parent
                        source: win.p ? (win.p.trackArtUrl || "") : ""
                        fillMode: Image.PreserveAspectCrop
                        asynchronous: true
                        sourceSize.width: 64
                    }
                }
                ATxt {
                    visible: win.playing
                    x: pArt.width + 10
                    anchors.verticalCenter: parent.verticalCenter
                    width: eqRow.x - x - 10
                    text: win.p ? win.p.trackTitle : ""
                    color: win.ink
                    font.weight: Font.Medium
                }
                ASym {
                    visible: !win.playing
                    anchors.verticalCenter: parent.verticalCenter
                    text: Weather.cc ? Weather.icon : "schedule"
                    size: 18
                    color: Qt.alpha(win.ink, 0.8)
                }
                Row {
                    id: eqRow
                    visible: win.playing
                    x: pTime.x - width - 10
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
                            height: win.p && win.p.isPlaying ? win.eq[index] : 3
                        }
                    }
                }
                ATxt {
                    id: pTime
                    x: parent.width - width
                    anchors.verticalCenter: parent.verticalCenter
                    text: Time.format(AetherBarConfig.clock24h ? "HH:mm" : "h:mm AP")
                    color: win.ink
                    font.weight: Font.DemiBold
                }
            }

            // ---------------- banner ----------------
            Item {
                x: win.ear + 14
                y: 10
                width: body.width - win.ear * 2 - 28
                height: body.height - 20
                opacity: win.mode === "banner" ? 1 : 0
                visible: opacity > 0
                Behavior on opacity { NumberAnimation { duration: 220 } }
                ClippingRectangle {
                    id: bIcon
                    anchors.verticalCenter: parent.verticalCenter
                    width: 46
                    height: 46
                    radius: 14
                    color: Qt.alpha(AetherStyle.primary, 0.3)
                    Image {
                        anchors.fill: parent
                        source: win.banner ? (win.banner.image !== "" ? win.banner.image : (win.banner.appIcon !== "" ? Quickshell.iconPath(win.banner.appIcon, true) : "")) : ""
                        fillMode: Image.PreserveAspectCrop
                        asynchronous: true
                        sourceSize.width: 92
                    }
                    ASym {
                        anchors.centerIn: parent
                        visible: !!win.banner && win.banner.image === "" && win.banner.appIcon === ""
                        text: "notifications"
                        color: win.ink
                    }
                }
                Column {
                    x: bIcon.width + 12
                    anchors.verticalCenter: parent.verticalCenter
                    width: parent.width - x - 30
                    spacing: 1
                    ATxt { width: parent.width; text: win.banner ? (win.banner.appName || "Notification") + "  ·  now" : ""; font.pixelSize: 11; color: Qt.alpha(win.ink, 0.55) }
                    ATxt { width: parent.width; text: win.banner ? win.banner.summary : ""; font.weight: Font.Bold; color: win.ink }
                    ATxt { width: parent.width; text: win.banner ? win.banner.body : ""; textFormat: Text.PlainText; font.pixelSize: 12; color: Qt.alpha(win.ink, 0.75); visible: text !== "" }
                }
                ABtn {
                    anchors.right: parent.right
                    anchors.verticalCenter: parent.verticalCenter
                    size: 24
                    icon: "close"
                    base: win.ink
                    onClicked: win.banner = null
                }
            }

            // ---------------- open ----------------
            Item {
                id: panel
                x: win.ear + 18
                y: 12
                width: body.width - win.ear * 2 - 36
                height: body.height - 24
                opacity: win.mode === "open" ? 1 : 0
                visible: opacity > 0.01
                Behavior on opacity { NumberAnimation { duration: win.open ? 260 : 120 } }

                Item {
                    id: head
                    width: parent.width
                    height: 36
                    Row {
                        spacing: 6
                        anchors.verticalCenter: parent.verticalCenter
                        Repeater {
                            model: win.tabs
                            Rectangle {
                                id: tb
                                required property var modelData
                                readonly property bool sel: win.tab === modelData.id
                                readonly property int count: modelData.id === "today" ? Notifs.notClosed.length : 0
                                width: tbRow.implicitWidth + 24
                                height: 32
                                radius: 16
                                color: sel ? AetherStyle.primary : tbm.containsMouse ? Qt.alpha(win.ink, 0.12) : Qt.alpha(win.ink, 0.06)
                                Behavior on color { ColorAnimation { duration: 160 } }
                                Row {
                                    id: tbRow
                                    anchors.centerIn: parent
                                    spacing: 6
                                    ASym {
                                        anchors.verticalCenter: parent.verticalCenter
                                        text: tb.modelData.id === "weather" && Weather.cc ? Weather.icon : tb.modelData.icon
                                        size: 16
                                        fill: tb.sel ? 1 : 0
                                        color: tb.sel ? AetherStyle.palette.m3onPrimary : win.ink
                                    }
                                    ATxt {
                                        anchors.verticalCenter: parent.verticalCenter
                                        text: tb.modelData.name
                                        font.pixelSize: 12
                                        font.weight: Font.DemiBold
                                        color: tb.sel ? AetherStyle.palette.m3onPrimary : win.ink
                                    }
                                    Rectangle {
                                        visible: tb.count > 0
                                        anchors.verticalCenter: parent.verticalCenter
                                        width: Math.max(18, tc.implicitWidth + 8)
                                        height: 18
                                        radius: 9
                                        color: tb.sel ? AetherStyle.palette.m3onPrimary : AetherStyle.errorAccent
                                        ATxt { id: tc; anchors.centerIn: parent; text: tb.count; font.pixelSize: 10; font.weight: Font.Bold; color: tb.sel ? AetherStyle.primary : win.ink }
                                    }
                                }
                                MouseArea {
                                    id: tbm
                                    anchors.fill: parent
                                    hoverEnabled: true
                                    cursorShape: Qt.PointingHandCursor
                                    onClicked: win.cfg.islandTab = tb.modelData.id
                                }
                            }
                        }
                    }
                    Row {
                        anchors.right: parent.right
                        anchors.verticalCenter: parent.verticalCenter
                        spacing: 10
                        ATxt { anchors.verticalCenter: parent.verticalCenter; text: Time.format("ddd d MMM"); color: Qt.alpha(win.ink, 0.6) }
                        ATxt { anchors.verticalCenter: parent.verticalCenter; text: Time.format(AetherBarConfig.clock24h ? "HH:mm" : "h:mm AP"); font.pixelSize: 16; font.weight: Font.Bold; color: win.ink }
                    }
                }

                Loader {
                    id: content
                    y: head.height + 14
                    width: parent.width
                    height: parent.height - y
                    active: win.mode === "open" || panel.visible
                    sourceComponent: win.tab === "today" ? todayC : win.tab === "walls" ? wallsC : win.tab === "weather" ? weatherC : mediaC
                    opacity: status === Loader.Ready ? 1 : 0
                    Behavior on opacity { NumberAnimation { duration: 200 } }
                }
            }
        }

        Component { id: mediaC; CardMedia { dark: win.ink.hslLightness > 0.5 } }
        Component { id: todayC; CardToday { dark: win.ink.hslLightness > 0.5 } }
        Component { id: wallsC; CardWalls { dark: win.ink.hslLightness > 0.5 } }
        Component { id: weatherC; CardWeather { dark: win.ink.hslLightness > 0.5 } }
    }
}
