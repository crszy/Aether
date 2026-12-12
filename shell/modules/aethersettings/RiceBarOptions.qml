// The bar and the dock, in words: every row says what it changes on screen, and the value it shows is the one
// the bar is using right now (AetherBarConfig reads the same aether-bar.json the bar draws from).
import QtQuick
import qs.modules.aetherbar as AB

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
                : style === "minimal" ? "No background at all: just the widgets on the wallpaper."
                : "A rounded strip floating a little away from the edge."
            options: [
                { label: "Floating", value: "floating" },
                { label: "Full", value: "full" },
                { label: "Islands", value: "islands" },
                { label: "Notch", value: "notch" },
                { label: "Minimal", value: "minimal" }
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
            checked: opts.cfg.trayHidden === true
            onToggled: function(v) { opts.cfg.trayHidden = v }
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
