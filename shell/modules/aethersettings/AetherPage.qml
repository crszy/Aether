// Aether shell (AGPL-3.0-or-later). Settings for the Aether shell's own parts: the bar (Ryoku-style rail with
// widgets from Ryoku, end-4, serpantinum and DarkShadowShell), the island dock and the dashboard.
// Everything is saved to ~/.config/caelestia/aether-bar.json through AetherBarConfig and shows live.
pragma ComponentBehavior: Bound
import QtQuick
import qs.services as Cae
import qs.modules.aetherbar as AB
import "../aetherbar/AetherWidgets.js" as W
import "../rice/pieceCatalog.js" as Pieces

PageScroll {
    id: page

    property var win: null
    property string section: "bar"     // bar | dock | dash
    readonly property var cfg: AB.AetherBarConfig
    property string target: "end"      // the zone "Add a widget" puts things in

    readonly property bool inUse: section === "dock" ? Cae.WinSettings.mixDock === "aether" : Cae.WinSettings.mixBar === "aether"
    readonly property var zoneNames: {
        const v = cfg.vertical;
        const l = [{ value: "start", label: v ? "Top" : "Left" }, { value: "center", label: "Middle" }, { value: "end", label: v ? "Bottom" : "Right" }];
        if (cfg.rail)
            l.push({ value: "railStart", label: "Rail top" }, { value: "railItems", label: "Rail middle" }, { value: "railEnd", label: "Rail bottom" });
        return l;
    }

    SectionTitle {
        text: page.section === "bar" ? "Aether bar" : page.section === "dock" ? "Aether dock" : "Aether dashboard"
        sub: page.section === "dash" ? "Opens from the Aether logo, the clock or the song on the Aether bar."
            : page.inUse ? "In use now. Changes show straight away."
            : "Not in use: pick Aether for this part in Mix & match (or the Aether preset in Looks) to see it. Settings are kept either way."
    }
    Btn {
        visible: !page.inUse && page.section !== "dash"
        variant: "filled"
        text: "Use the Aether " + (page.section === "dock" ? "dock" : "bar")
        sym: "check"
        onClicked: Cae.WinSettings[page.section === "dock" ? "mixDock" : "mixBar"] = "aether"
    }

    // ================= bar =================
    Column {
        visible: page.section === "bar"
        width: parent.width
        spacing: 10

        SectionTitle { text: "Looks in one click"; sub: "Each sets the bar's shape and widgets, with the notch or the side rail in it. Change any part after, one by one." }
        Flow {
            width: parent.width
            spacing: 10
            Btn { text: "Hyprland look"; sym: "view_column_2"; onClicked: page.cfg.applyPreset("hypr") }
            Btn { text: "Notch look"; sym: "call_to_action"; onClicked: page.cfg.applyPreset("notch") }
            Btn { text: "Side-rail look"; sym: "view_sidebar"; onClicked: page.cfg.applyPreset("rail") }
            Btn { variant: "outlined"; text: "Aether default"; sym: "restart_alt"; onClicked: page.cfg.applyPreset("aether") }
            Btn { visible: page.cfg.hasLastLook; variant: "outlined"; text: "Back to the bar before"; sym: "undo"; onClicked: page.cfg.restoreLook() }
        }
        Btn {
            visible: page.cfg.barClosed
            variant: "filled"
            text: "Show the bar again"
            sym: "visibility"
            onClicked: page.cfg.barClosed = false
        }

        SegRow {
            label: "Shape"
            desc: "Floating rail, edge to edge, a pill per group, dark pills with a notch in the middle, no background, or a Hyprland-style Waybar"
            options: [{ value: "floating", label: "Floating" }, { value: "full", label: "Full" }, { value: "islands", label: "Islands" }, { value: "notch", label: "Notch" }, { value: "black", label: "Black" }, { value: "minimal", label: "Minimal" }, { value: "hypr", label: "Hyprland" }]
            current: page.cfg.style
            onChosen: v => page.cfg.style = v
        }
        ToggleRow { visible: page.cfg.style === "islands"; label: "Every widget its own island"; desc: "Off: one island per group (left, middle, right)"; checked: page.cfg.islandEach; onToggled: v => page.cfg.islandEach = v }
        SliderRow { visible: page.cfg.style === "islands" && page.cfg.islandEach; label: "Space between islands"; from: 0; to: 20; step: 1; unit: " px"; value: page.cfg.islandGap; onCommitted: v => page.cfg.islandGap = Math.round(v) }
        SegRow {
            label: "Edge"
            desc: "Along the top, or down the left or right side"
            options: [{ value: "top", label: "Top" }, { value: "left", label: "Left" }, { value: "right", label: "Right" }]
            current: page.cfg.position
            onChosen: v => page.cfg.position = v
        }
        SliderRow { label: "Height"; from: 28; to: 56; step: 1; unit: " px"; value: page.cfg.barHeight; onCommitted: v => page.cfg.barHeight = Math.round(v) }
        SliderRow { label: "See-through"; desc: "1 is solid"; from: 0.3; to: 1; step: 0.01; decimals: 2; value: page.cfg.barOpacity; onCommitted: v => page.cfg.barOpacity = v }
        SliderRow { visible: page.cfg.style !== "full"; label: "Space round it"; from: 0; to: 24; step: 1; unit: " px"; value: page.cfg.gap; onCommitted: v => page.cfg.gap = Math.round(v) }
        SliderRow { visible: page.cfg.style !== "full"; label: "Roundness"; from: 0; to: 28; step: 1; unit: " px"; value: page.cfg.radius; onCommitted: v => page.cfg.radius = Math.round(v) }
        ToggleRow { label: "Keep windows below the bar"; desc: "Off lets windows go under it"; checked: page.cfg.reserve; onToggled: v => page.cfg.reserve = v }
        ToggleRow { label: "Hide the bar until the mouse touches its edge"; checked: page.cfg.autoHide; onToggled: v => page.cfg.autoHide = v }
        ToggleRow { label: "Slide away for fullscreen apps"; desc: "The bar and dock move out of the way while a game or video is fullscreen, and slide back when you leave it"; checked: page.cfg.fsHide; onToggled: v => page.cfg.fsHide = v }
        ToggleRow { label: "Right-click menu on the bar"; desc: "Task Manager, screenshot, auto-hide, reload, close"; checked: page.cfg.barMenu; onToggled: v => page.cfg.barMenu = v }

        SectionTitle { text: "What's on it"; sub: "Arrows move a widget, × takes it off. Each row is one part of the bar (and of the side rail, when it is on)." }
        Repeater {
            model: page.zoneNames
            Rectangle {
                id: zc
                required property var modelData
                readonly property var items: page.cfg.zone(modelData.value)
                width: parent.width
                height: zflow.height + 56
                radius: M3.rM
                color: M3.surfaceC
                T {
                    x: 18
                    y: 14
                    text: zc.modelData.label
                    font.pixelSize: 14
                    font.weight: Font.Medium
                }
                T {
                    anchors.right: parent.right
                    anchors.rightMargin: 18
                    y: 16
                    text: zc.items.length === 0 ? "empty" : zc.items.length + (zc.items.length === 1 ? " widget" : " widgets")
                    color: M3.inkDim
                    font.pixelSize: 12
                }
                Flow {
                    id: zflow
                    x: 14
                    y: 42
                    width: parent.width - 28
                    spacing: 6
                    Repeater {
                        model: zc.items
                        Chip {
                            required property string modelData
                            required property int index
                            readonly property var w: W.byId(modelData)
                            label: w ? w.name : modelData
                            canLeft: index > 0
                            canRight: index < zc.items.length - 1
                            onMoveLeft: page.cfg.moveAt(zc.modelData.value, index, -1)
                            onMoveRight: page.cfg.moveAt(zc.modelData.value, index, 1)
                            onRemoved: page.cfg.removeAt(zc.modelData.value, index)
                        }
                    }
                }
            }
        }

        Item {
            width: parent.width
            height: addTitle.height
            SectionTitle {
                id: addTitle
                width: parent.width - addSeg.width - 16
                text: "Add a widget"
                sub: "Pick where it goes, then click one. Any widget from any shell works on this bar, and so do your own."
            }
            Seg {
                id: addSeg
                anchors.right: parent.right
                anchors.bottom: parent.bottom
                options: page.zoneNames
                current: page.target
                onChosen: v => page.target = v
            }
        }
        Repeater {
            model: W.groups(Pieces.barWidgets, Cae.UserExt.widgetNames)
            Column {
                id: src
                required property var modelData
                width: parent.width
                spacing: 6
                T { text: src.modelData.name; font.pixelSize: 12; font.weight: Font.DemiBold; color: M3.inkDim }
                Flow {
                    width: parent.width
                    spacing: 8
                    Repeater {
                        model: src.modelData.items
                        Rectangle {
                            id: tile
                            required property var modelData
                            readonly property bool on: page.cfg.zone(page.target).indexOf(modelData.id) >= 0 && modelData.id !== "spacer"
                            width: 220
                            height: 58
                            radius: M3.rM
                            color: on ? M3.surfaceC : tm.containsMouse ? M3.surfaceHighest : M3.secondaryContainer
                            opacity: on ? 0.55 : 1
                            Behavior on color { ColorAnimation { duration: 140 } }
                            Icon {
                                x: 14
                                anchors.verticalCenter: parent.verticalCenter
                                name: tile.modelData.icon
                                size: 20
                                color: M3.inkSecondaryC
                            }
                            Column {
                                x: 46
                                width: parent.width - 56
                                anchors.verticalCenter: parent.verticalCenter
                                spacing: 2
                                T { text: tile.modelData.name + (tile.on ? "  ✓" : ""); font.pixelSize: 13; font.weight: Font.Medium; width: parent.width; elide: Text.ElideRight }
                                T { kind: "reading"; text: tile.modelData.desc; font.pixelSize: 11; color: M3.inkDim; width: parent.width; elide: Text.ElideRight }
                            }
                            MouseArea {
                                id: tm
                                anchors.fill: parent
                                hoverEnabled: true
                                cursorShape: tile.on ? Qt.ArrowCursor : Qt.PointingHandCursor
                                onClicked: if (!tile.on) page.cfg.addWidget(tile.modelData.id, page.target)
                            }
                        }
                    }
                }
            }
        }

        SectionTitle { text: "Workspaces and clock" }
        SliderRow { label: "Workspaces shown"; desc: "Per screen"; from: 2; to: 10; step: 1; value: page.cfg.workspaces; onCommitted: v => page.cfg.workspaces = Math.round(v) }
        ToggleRow { label: "Numbers instead of dots"; checked: page.cfg.wsNumbers; onToggled: v => page.cfg.wsNumbers = v }
        ToggleRow { label: "24-hour clock"; checked: page.cfg.clock24h; onToggled: v => page.cfg.clock24h = v }
        ToggleRow { label: "Date beside the time"; checked: page.cfg.clockDate; onToggled: v => page.cfg.clockDate = v }
        ToggleRow { label: "Frosted bar"; checked: page.cfg.frost; onToggled: v => page.cfg.frost = v }
        ToggleRow { label: "Glow round the bar"; checked: page.cfg.barGlow; onToggled: v => page.cfg.barGlow = v }
        ToggleRow { label: "Aether logo in colour"; checked: page.cfg.logoColor; onToggled: v => page.cfg.logoColor = v }
        ToggleRow { label: "Lively motion"; checked: page.cfg.barMotion; onToggled: v => page.cfg.barMotion = v }
        ToggleRow { label: "Panels slide out when you hover the bar"; checked: page.cfg.barPopouts; onToggled: v => page.cfg.barPopouts = v }
        ToggleRow { label: "Dashboard from the middle of the bar"; checked: page.cfg.barDash; onToggled: v => page.cfg.barDash = v }

        Btn {
            variant: "outlined"
            text: "Put the widgets back as they were"
            sym: "restart_alt"
            onClicked: page.cfg.resetLayout()
        }

        // ---- the notch and the side rail: parts of the Aether bar ----
        SectionTitle { text: "Notch"; sub: "A notch in the bar showing the song or the time; click it and it grows into the island panel. Add the Notch widget to any part of the bar." }
        SegRow {
            visible: page.cfg.notch
            label: "Notch colour"
            desc: "Black like the island bars, or the Aether bar's own colour, see-through and roundness, or your accent colour. The island panel follows it."
            options: [{ value: "black", label: "Black" }, { value: "bar", label: "Match the bar" }, { value: "accent", label: "Accent" }]
            current: page.cfg.notchColor
            onChosen: v => page.cfg.notchColor = v
        }
        ToggleRow {
            label: "Hang from the top edge"
            desc: "On: the middle of the bar hangs from the screen edge like a notch. Off: it floats as a pill like the rest"
            checked: page.cfg.style === "notch"
            onToggled: v => page.cfg.style = v ? "notch" : "islands"
        }
        Row {
            spacing: 10
            Btn {
                visible: !page.cfg.notch
                text: "Put the notch in the middle of the bar"
                sym: "add"
                onClicked: page.cfg.addWidget("notch", "center")
            }
            Btn {
                visible: page.cfg.notch || page.cfg.style === "notch"
                text: "Remove the notch"
                sym: "delete"
                variant: "outlined"
                onClicked: page.cfg.removeNotch()
            }
        }
        ToggleRow { visible: page.cfg.notch; label: "On every screen"; desc: "Off: only the main screen"; checked: page.cfg.notchAll; onToggled: v => page.cfg.notchAll = v }
        ToggleRow { visible: page.cfg.notch; label: "Notifications drop out of it"; desc: "A banner for a few seconds (not in do not disturb)"; checked: page.cfg.notchBanner; onToggled: v => page.cfg.notchBanner = v }
        PickRow {
            visible: page.cfg.notch
            label: "Its panel's tabs"
            all: [{ id: "media", name: "Media" }, { id: "today", name: "Today" }, { id: "walls", name: "Wallpapers" }, { id: "weather", name: "Weather" }]
            chosen: page.cfg.notchTabs
            onPicked: l => page.cfg.notchTabs = l
        }

        SectionTitle { text: "Side rail"; sub: "A second Aether bar down the side of the screen. Its top, middle and bottom are rows in \"What's on it\" above; any widget fits, and the Apps, Weather, System and Today panel widgets slide their panels out beside it." }
        ToggleRow { label: "Side rail"; checked: page.cfg.rail; onToggled: v => page.cfg.rail = v }
        ToggleRow { visible: page.cfg.rail; label: "On the right"; desc: "It moves to the other side when the bar is on the same one"; checked: page.cfg.railRight; onToggled: v => page.cfg.railRight = v }
        SegRow {
            visible: page.cfg.rail
            label: "Its look"
            options: [{ value: "black", label: "Black" }, { value: "floating", label: "Floating" }, { value: "full", label: "Full" }, { value: "islands", label: "Islands" }, { value: "minimal", label: "Minimal" }]
            current: page.cfg.railStyle
            onChosen: v => page.cfg.railStyle = v
        }
        SliderRow { visible: page.cfg.rail; label: "Width"; from: 36; to: 72; step: 1; unit: " px"; value: page.cfg.railWidth; onCommitted: v => page.cfg.railWidth = Math.round(v) }
        SliderRow { visible: page.cfg.rail; label: "Space round it"; from: 0; to: 24; step: 1; unit: " px"; value: page.cfg.railGap; onCommitted: v => page.cfg.railGap = Math.round(v) }
        ToggleRow { visible: page.cfg.rail; label: "Keep windows beside it"; desc: "Off lets windows go under it"; checked: page.cfg.railReserve; onToggled: v => page.cfg.railReserve = v }

        SectionTitle { text: "Named desktops"; sub: "Add the Named desktop widget to rename desktops and give each its own wallpaper." }
        ToggleRow { label: "Show the desktop's name when you switch"; checked: page.cfg.deskToast; onToggled: v => page.cfg.deskToast = v }
        Btn {
            visible: page.cfg.deskWalls.length > 0 || page.cfg.deskNames.length > 0 || page.cfg.monWalls.length > 0
            variant: "outlined"
            text: "Forget desktop names and wallpapers"
            sym: "delete_sweep"
            onClicked: {
                page.cfg.deskNames = [];
                page.cfg.deskWalls = [];
                page.cfg.monWalls = [];
            }
        }

        SectionTitle { text: "More bar settings"; sub: "The Aether bar takes ideas from these shells; their own bars have their own pages." }
        Row {
            spacing: 10
            Btn { text: "DarkShadowShell bar"; sym: "dark_mode"; onClicked: page.win && page.win.go("dss", "dss") }
            Btn { text: "serpantinum"; sym: "widgets"; onClicked: page.win && page.win.go("serp", "") }
        }
    }

    // ================= dock =================
    Column {
        visible: page.section === "dock"
        width: parent.width
        spacing: 10

        ToggleRow { label: "Dock"; desc: "Touch the dock's edge of a screen to bring it out"; checked: page.cfg.dock; onToggled: v => page.cfg.dock = v }
        SegRow {
            label: "Where"
            desc: "Along the bottom (a bar of apps with a pin button, like Ambxst's dock) or on the left edge"
            options: [{ value: "bottom", label: "Bottom" }, { value: "left", label: "Left" }]
            current: page.cfg.dockPos
            onChosen: v => page.cfg.dockPos = v
        }
        ToggleRow { label: "Keep it out"; desc: "Stays shown and keeps windows clear of it, instead of hiding until the edge is touched (the pin button on the dock does the same)"; checked: page.cfg.dockKeep; onToggled: v => page.cfg.dockKeep = v }
        SliderRow { label: "Icon size"; from: 32; to: 64; step: 1; unit: " px"; value: page.cfg.dockIcon; onCommitted: v => page.cfg.dockIcon = Math.round(v) }
        ToggleRow { label: "Icons grow under the mouse"; checked: page.cfg.dockMagnify; onToggled: v => page.cfg.dockMagnify = v }
        ToggleRow { label: "Show open apps too"; desc: "Not just the ones you pinned"; checked: page.cfg.dockRunning; onToggled: v => page.cfg.dockRunning = v }
        ToggleRow { visible: page.cfg.dockRunning; label: "Only this screen's apps"; desc: "Each screen's dock shows the apps open on that screen and its current workspace; pinned apps stay on every dock, their dot lights where they're open"; checked: page.cfg.dockHere; onToggled: v => page.cfg.dockHere = v }

        SectionTitle { text: "Pinned apps"; sub: "Right-click an app in the dock to pin or unpin it. × here unpins." }
        T {
            visible: page.cfg.dockApps.length === 0
            text: "Nothing pinned yet."
            color: M3.inkDim
            font.pixelSize: 13
        }
        Flow {
            width: parent.width
            spacing: 6
            Repeater {
                model: page.cfg.dockApps
                Chip {
                    required property string modelData
                    required property int index
                    label: modelData
                    canLeft: index > 0
                    canRight: index < page.cfg.dockApps.length - 1
                    onMoveLeft: page.movePin(index, -1)
                    onMoveRight: page.movePin(index, 1)
                    onRemoved: page.cfg.togglePin(modelData)
                }
            }
        }
    }

    // ================= dashboard =================
    Column {
        visible: page.section === "dash"
        width: parent.width
        spacing: 10

        ToggleRow { label: "Lyrics as a chat"; desc: "Each line is a message bubble, like a text conversation"; checked: page.cfg.lyricsBubbles; onToggled: v => page.cfg.lyricsBubbles = v }
        ToggleRow { label: "Lyric effects"; desc: "Zoom, glow and sparkle on the line being sung"; checked: page.cfg.lyricsFx; onToggled: v => page.cfg.lyricsFx = v }
        Btn {
            variant: "filled"
            text: "Open the dashboard"
            sym: "space_dashboard"
            onClicked: page.cfg.toggleDash("home")
        }
    }

    function movePin(i, step) {
        const l = page.cfg.dockApps.slice();
        const j = i + step;
        if (j < 0 || j >= l.length)
            return;
        const t = l[i];
        l[i] = l[j];
        l[j] = t;
        page.cfg.dockApps = l;
    }
}
