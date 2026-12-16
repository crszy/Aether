// The bar and the dock, in words: every row says what it changes on screen, and the value it shows is the one
// the bar is using right now (AetherBarConfig reads the same aether-bar.json the bar draws from).
import QtQuick
import qs.modules.aetherbar as AB
import qs.services

Column {
    id: opts

    readonly property var cfg: AB.AetherBarConfig
    readonly property string style: String(cfg.style || "floating")
    readonly property string pos: String(cfg.position || "top")

    width: parent ? parent.width : 900
    spacing: 16

    // ── the bar itself ──
    RiceSect {
        title: "THE BAR"
        sub: "The strip along one edge of the screen: what it looks like and when it moves."

        SegRow {
            label: "Shape"
            desc: style === "full" ? "Edge to edge, no gap: the bar is part of the screen frame."
                : style === "islands" ? "One pill per group of widgets, with the wallpaper showing between them."
                : style === "notch" ? "Black pills that hang off the edge, like a laptop notch."
                : style === "hypr" ? "A Hyprland-style Waybar: one dark strip, dots for workspaces, bare icons and small text."
                : style === "minimal" ? "No background at all: just the widgets on the wallpaper."
                : "A rounded strip floating a little away from the edge."
            options: [
                { label: "Floating", value: "floating" },
                { label: "Full", value: "full" },
                { label: "Islands", value: "islands" },
                { label: "Notch", value: "notch" },
                { label: "Minimal", value: "minimal" },
                { label: "Hyprland", value: "hypr" }
            ]
            current: opts.style
            onChosen: function(v) { opts.cfg.style = v }
        }

        SegRow {
            label: "Edge"
            desc: pos === "left" ? "A vertical bar down the left edge; the widgets stack top to bottom."
                : pos === "right" ? "A vertical bar down the right edge; the widgets stack top to bottom."
                : "A horizontal bar across the top of the screen."
            options: [
                { label: "Top", value: "top" },
                { label: "Left", value: "left" },
                { label: "Right", value: "right" }
            ]
            current: opts.pos
            onChosen: function(v) { opts.cfg.position = v }
        }

        SliderRow {
            label: "Thickness"
            desc: "How tall the bar is (how wide, on a side edge). 38 fits a 24 px icon with a little air."
            from: 28; to: 56; step: 1; unit: " px"
            value: Number(opts.cfg.barHeight)
            onCommitted: function(v) { opts.cfg.barHeight = Math.round(v) }
        }

        SliderRow {
            label: "Distance from the edge"
            desc: "Only for the Floating shape: how far the bar floats away from the screen edge."
            from: 0; to: 24; step: 1; unit: " px"
            value: Number(opts.cfg.gap)
            onCommitted: function(v) { opts.cfg.gap = Math.round(v) }
        }

        SliderRow {
            label: "Corner rounding"
            desc: "0 gives square corners; the bar's height or more makes the ends fully round."
            from: 0; to: 30; step: 1; unit: " px"
            value: Number(opts.cfg.radius)
            onCommitted: function(v) { opts.cfg.radius = Math.round(v) }
        }

        SliderRow {
            label: "Solidity"
            desc: "How much wallpaper shows through the bar's background. 1 is solid, 0.4 is glass."
            from: 0.3; to: 1; step: 0.05; decimals: 2
            value: Number(opts.cfg.barOpacity)
            onCommitted: function(v) { opts.cfg.barOpacity = v }
        }

        ToggleRow {
            label: "Keep windows out from under it"
            desc: "Windows shrink so they never start behind the bar. Off, the bar floats over them."
            checked: opts.cfg.reserve === true
            onToggled: function(v) { opts.cfg.reserve = v }
        }

        ToggleRow {
            label: "Step aside for fullscreen apps"
            desc: "The bar hides while a game or a video is fullscreen, and comes back after."
            checked: opts.cfg.fsHide === true
            onToggled: function(v) { opts.cfg.fsHide = v }
        }

        ToggleRow {
            label: "Hide until the pointer reaches the edge"
            desc: "The bar folds away; touching that screen edge brings it back."
            checked: opts.cfg.autoHide === true
            onToggled: function(v) { opts.cfg.autoHide = v }
        }

        ToggleRow {
            label: "Right-click menu on the bar"
            desc: "Right-clicking the bar opens Task Manager, screenshots, reload and close."
            checked: opts.cfg.barMenu === true
            onToggled: function(v) { opts.cfg.barMenu = v }
        }

        Rectangle {
            width: parent.width
            height: 56
            radius: M3.rM
            color: M3.surfaceC
            visible: opts.cfg.barClosed === true
            Row {
                anchors.left: parent.left
                anchors.leftMargin: 18
                anchors.verticalCenter: parent.verticalCenter
                spacing: 12
                Column {
                    anchors.verticalCenter: parent.verticalCenter
                    spacing: 2
                    T { text: "The bar is closed right now"; font.pixelSize: 14; font.weight: Font.Medium }
                    T { text: "Right-clicking it and choosing Close hides it until the shell restarts."; font.pixelSize: 12; color: M3.inkDim }
                }
                Btn {
                    anchors.verticalCenter: parent.verticalCenter
                    text: "Bring it back"
                    sym: "visibility"
                    primary: true
                    onClicked: opts.cfg.barClosed = false
                }
            }
        }
    }

    // ── what it shows ──
    RiceSect {
        title: "WHAT IT SHOWS"
        sub: "The clock, the workspace dots and the tray icons in the corner."

        ToggleRow {
            label: "24-hour clock"
            desc: "13:30 instead of 1:30 PM."
            checked: opts.cfg.clock24h === true
            onToggled: function(v) { opts.cfg.clock24h = v }
        }

        ToggleRow {
            label: "Date under the time"
            desc: "A second, smaller line with the day and date."
            checked: opts.cfg.clockDate === true
            onToggled: function(v) { opts.cfg.clockDate = v }
        }

        ToggleRow {
            label: "Number the desktops"
            desc: "1, 2, 3 instead of one dot per desktop."
            checked: opts.cfg.wsNumbers === true
            onToggled: function(v) { opts.cfg.wsNumbers = v }
        }

        ToggleRow {
            label: "Name the desktop when you switch"
            desc: "A small label pops up at the bottom with the desktop's name."
            checked: opts.cfg.deskToast === true
            onToggled: function(v) { opts.cfg.deskToast = v }
        }

        ToggleRow {
            label: "Tray icons in one button"
            desc: "Hide the tray icons behind one arrow; click it to see them."
            checked: opts.cfg.trayCompact === true
            onToggled: function(v) { opts.cfg.trayCompact = v }
        }

        ToggleRow {
            label: "Hide the tray completely"
            desc: "No tray on the bar at all. New icons still run, they just have no button."
            checked: !opts.cfg.has("tray")
            onToggled: function(v) { opts.cfg.showWidget("tray", !v) }
        }
    }

    // ── glass, logo and clock ──
    RiceSect {
        title: "FROST, GLOW AND CLOCK"
        sub: "How the bar is painted, and how it tells the time. Thickness, opacity and corners are above."

        ToggleRow {
            label: "Frosted bar"
            desc: "The wallpaper shows through the bar, blurred. The bar's opacity sets how strong its own colour is."
            checked: opts.cfg.frost === true
            onToggled: function(v) { opts.cfg.frost = v }
        }

        SliderRow {
            label: "Frost blur"
            desc: "How much the wallpaper behind a frosted bar is blurred."
            from: 0; to: 100; step: 5; unit: " %"
            value: Math.round(Number(opts.cfg.frostBlur) * 100)
            onCommitted: function(v) { opts.cfg.frostBlur = v / 100 }
        }

        ToggleRow {
            label: "Glow round the bar"
            desc: "A soft, blurred outline under the bar in the wallpaper's accent colour."
            checked: opts.cfg.barGlow === true
            onToggled: function(v) { opts.cfg.barGlow = v }
        }

        ToggleRow {
            label: "Lively motion"
            desc: "A pill follows the pointer along the bar, panels spring out and the dashboard's parts come in one after another."
            checked: opts.cfg.barMotion === true
            onToggled: function(v) { opts.cfg.barMotion = v }
        }

        ToggleRow {
            label: "Aether logo in colour"
            desc: "The logo widget in its own colours; off, it takes the wallpaper's."
            checked: opts.cfg.logoColor === true
            onToggled: function(v) { opts.cfg.logoColor = v }
        }

        ToggleRow {
            label: "24-hour clock"
            desc: "Off: 12 hours with AM and PM."
            checked: opts.cfg.clock24h === true
            onToggled: function(v) { opts.cfg.clock24h = v }
        }

        ToggleRow {
            label: "Date by the clock"
            desc: "The day beside the time (under it on a side bar)."
            checked: opts.cfg.clockDate === true
            onToggled: function(v) { opts.cfg.clockDate = v }
        }
    }

    // ── what slides out of the bar ──
    RiceSect {
        title: "PANELS FROM THE BAR"
        sub: "Rest the mouse on a part of the bar and its panel slides out, as on Caelestia's bar. A click keeps it open."

        ToggleRow {
            label: "Panels on hover"
            desc: "Volume, network, Bluetooth, power mode, CPU, open apps and power each slide out their own panel."
            checked: opts.cfg.barPopouts === true
            onToggled: function(v) { opts.cfg.barPopouts = v }
        }

        ToggleRow {
            label: "Dashboard from the middle"
            desc: "Hovering the middle of the bar (or the clock) slides out a dashboard with the parts below."
            checked: opts.cfg.barDash === true
            onToggled: function(v) { opts.cfg.barDash = v }
        }

        ToggleRow {
            label: "Dashboard: profile"
            desc: "Your picture, name, uptime and the time."
            checked: opts.cfg.barDashParts.indexOf("profile") >= 0
            onToggled: function(v) { opts.cfg.setDashPart("profile", v) }
        }

        ToggleRow {
            label: "Dashboard: live usage"
            desc: "Processor, memory and graphics."
            checked: opts.cfg.barDashParts.indexOf("usage") >= 0
            onToggled: function(v) { opts.cfg.setDashPart("usage", v) }
        }

        ToggleRow {
            label: "Dashboard: lyrics"
            desc: "The song playing, its buttons and its lyrics."
            checked: opts.cfg.barDashParts.indexOf("lyrics") >= 0
            onToggled: function(v) { opts.cfg.setDashPart("lyrics", v) }
        }

        ToggleRow {
            label: "Dashboard: sound"
            desc: "Live sound bars, the volume, where it plays, a mixer for every app and a reset button."
            checked: opts.cfg.barDashParts.indexOf("audio") >= 0
            onToggled: function(v) { opts.cfg.setDashPart("audio", v) }
        }

        ToggleRow {
            label: "Dashboard: terminal"
            desc: "Runs one command at a time; its button opens your real terminal."
            checked: opts.cfg.barDashParts.indexOf("terminal") >= 0
            onToggled: function(v) { opts.cfg.setDashPart("terminal", v) }
        }

        ToggleRow {
            visible: NovaApo.available
            label: "Dashboard: NovaAPO"
            desc: "A second tab on the sound card: NovaAPO's effects, mic gain and EQ. Needs the sound part."
            checked: opts.cfg.barDashParts.indexOf("nova") >= 0
            onToggled: function(v) { opts.cfg.setDashPart("nova", v) }
        }

        SliderRow {
            label: "Reset volume to"
            desc: "What the dashboard's Reset volumes button sets the main volume to. Every app goes back to 100 %."
            from: 10; to: 100; step: 5; unit: " %"
            value: Number(opts.cfg.resetVolume)
            onCommitted: function(v) { opts.cfg.resetVolume = Math.round(v) }
        }
    }

    // ── widgets, on or off ──
    RiceSect {
        title: "QUICK WIDGETS"
        sub: "Puts a widget at the end of the bar or takes it off. The bar's layout page moves them around."

        ToggleRow {
            label: "Open apps"
            desc: "An icon for each app open on this workspace."
            checked: opts.cfg.has("openapps")
            onToggled: function(v) { opts.cfg.showWidget("openapps", v) }
        }

        ToggleRow {
            label: "Aether logo"
            desc: "Opens the Aether dashboard."
            checked: opts.cfg.has("logo")
            onToggled: function(v) { opts.cfg.showWidget("logo", v) }
        }

        ToggleRow {
            label: "Power button"
            desc: "Lock, sleep, sign out, restart and shut down."
            checked: opts.cfg.has("power")
            onToggled: function(v) { opts.cfg.showWidget("power", v) }
        }

        ToggleRow {
            label: "Power mode"
            desc: "Power saver, balanced or performance."
            checked: opts.cfg.has("powermode")
            onToggled: function(v) { opts.cfg.showWidget("powermode", v) }
        }

        ToggleRow {
            label: "Bluetooth"
            desc: "On or off, and how many devices are connected."
            checked: opts.cfg.has("bluetooth")
            onToggled: function(v) { opts.cfg.showWidget("bluetooth", v) }
        }
    }

    // ── the dock ──
    RiceSect {
        title: "THE DOCK"
        sub: "A row of your apps on an edge, separate from the bar. Off, the Windows taskbar (or another shell's dock) is what you see."

        ToggleRow {
            label: "Show Aether's dock"
            desc: "Pins your apps in a strip that can hide until you touch its edge."
            checked: opts.cfg.dock === true
            onToggled: function(v) { opts.cfg.dock = v }
        }

        SegRow {
            label: "Dock edge"
            desc: String(opts.cfg.dockPos) === "left" ? "A column of icons on the left edge." : "A row of icons along the bottom."
            options: [
                { label: "Bottom", value: "bottom" },
                { label: "Left", value: "left" }
            ]
            current: String(opts.cfg.dockPos || "bottom")
            onChosen: function(v) { opts.cfg.dockPos = v }
        }

        SliderRow {
            label: "Icon size"
            desc: "How big each app icon is; the dock grows with it."
            from: 28; to: 72; step: 1; unit: " px"
            value: Number(opts.cfg.dockIcon)
            onCommitted: function(v) { opts.cfg.dockIcon = Math.round(v) }
        }

        ToggleRow {
            label: "Grow the icon under the pointer"
            desc: "The classic dock magnify: icons lift and swell as the mouse passes."
            checked: opts.cfg.dockMagnify === true
            onToggled: function(v) { opts.cfg.dockMagnify = v }
        }

        ToggleRow {
            label: "Dot under open apps"
            desc: "A small dot marks apps that are running right now."
            checked: opts.cfg.dockRunning === true
            onToggled: function(v) { opts.cfg.dockRunning = v }
        }

        ToggleRow {
            label: "Keep the dock pinned out"
            desc: "The dock never hides; it stays on screen all the time."
            checked: opts.cfg.dockKeep === true
            onToggled: function(v) { opts.cfg.dockKeep = v }
        }

        ToggleRow {
            label: "Show it on every desktop"
            desc: "On, the dock follows you between desktops. Off, it only shows on the one you pinned it to."
            checked: opts.cfg.dockHere === true
            onToggled: function(v) { opts.cfg.dockHere = v }
        }
    }
}
