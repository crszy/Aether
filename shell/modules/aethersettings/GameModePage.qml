pragma ComponentBehavior: Bound
// Game mode: what Aether does while you play. Every choice here is a windows.json key (WinSettings.gm*), read by
// daemons/GameMode.qml - the same options as the classic settings' Windows page, in this panel (Performance > Game mode).
import QtQuick
import Caelestia.State
import qs.services as Cae

PageScroll {
    id: page

    // the switch itself, with what it does right now
    Rectangle {
        width: parent.width
        height: 104
        radius: M3.rXL
        color: RuntimeState.gameMode ? M3.primaryContainer : M3.surfaceC
        Behavior on color { ColorAnimation { duration: 200 } }

        Column {
            anchors.left: parent.left
            anchors.leftMargin: 24
            anchors.right: gmBtn.left
            anchors.rightMargin: 16
            anchors.verticalCenter: parent.verticalCenter
            spacing: 4
            T {
                kind: "title"
                text: RuntimeState.gameMode ? "Game mode is on" : "Game mode is off"
                font.pixelSize: 22
                font.weight: Font.DemiBold
            }
            T {
                kind: "reading"
                width: parent.width
                text: Cae.WinSettings.autoGameMode ? "It also turns on by itself when a game or a fullscreen app has focus." : "Only you turn it on: the button here, the bar's game mode button or its shortcut."
                color: M3.inkDim
                font.pixelSize: 12
                wrapMode: Text.WordWrap
            }
        }
        Btn {
            id: gmBtn
            anchors.right: parent.right
            anchors.rightMargin: 24
            anchors.verticalCenter: parent.verticalCenter
            text: RuntimeState.gameMode ? "Turn off" : "Turn on"
            sym: "sports_esports"
            primary: true
            onClicked: RuntimeState.gameMode = !RuntimeState.gameMode
        }
    }

    SectionTitle {
        text: "When it turns on"
        sub: "Changes apply the next time game mode turns on."
    }
    ToggleRow {
        label: "Turn on by itself"
        desc: "Starts when a game or another fullscreen app has focus, stops when you leave it"
        checked: Cae.WinSettings.autoGameMode
        onToggled: v => Cae.WinSettings.autoGameMode = v
    }
    ToggleRow {
        label: "Same choices for the manual switch"
        desc: "The button and shortcut do exactly what you pick below (off: the shell's old fixed list)"
        checked: Cae.WinSettings.gmManualSame
        onToggled: v => Cae.WinSettings.gmManualSame = v
    }
    ToggleRow {
        label: "Show the on / off pop-up"
        desc: "Only when you switch it yourself, never for the automatic one"
        checked: Cae.WinSettings.gmToast
        onToggled: v => Cae.WinSettings.gmToast = v
    }

    SectionTitle {
        text: "Windows"
        sub: "What the window manager stops drawing."
    }
    ToggleRow {
        label: "Window effects off"
        desc: "No window animations, blur or shadows"
        checked: Cae.WinSettings.gmWmEffects
        onToggled: v => Cae.WinSettings.gmWmEffects = v
    }
    ToggleRow {
        label: "Window borders off"
        desc: "Hides the focus borders around windows"
        checked: Cae.WinSettings.gmBorders
        onToggled: v => Cae.WinSettings.gmBorders = v
    }
    ToggleRow {
        label: "No gaps between windows"
        desc: "Tiled windows touch each other and the screen edge (they move when it turns on)"
        checked: Cae.WinSettings.gmGaps
        onToggled: v => Cae.WinSettings.gmGaps = v
    }
    ToggleRow {
        label: "Square window corners"
        desc: "No rounded corners on tiled windows"
        checked: Cae.WinSettings.gmRounding
        onToggled: v => Cae.WinSettings.gmRounding = v
    }

    SectionTitle {
        text: "Your shell"
        sub: "What the bar, panels and desktop drop while you play."
    }
    ToggleRow {
        label: "Plain shells"
        desc: "Bar, launcher and panels drop glass, shadows and dimming"
        checked: Cae.WinSettings.gmShells
        onToggled: v => Cae.WinSettings.gmShells = v
    }
    ToggleRow {
        label: "Audio visualizer off"
        desc: "Stops the bar's music bars and the sound capture behind them"
        checked: Cae.WinSettings.gmVisualizer
        onToggled: v => Cae.WinSettings.gmVisualizer = v
    }
    ToggleRow {
        label: "Pause moving wallpapers"
        desc: "Video and animated wallpapers stop and free their GPU memory"
        checked: Cae.WinSettings.gmWallpaper
        onToggled: v => Cae.WinSettings.gmWallpaper = v
    }
    ToggleRow {
        label: "Silence notifications"
        desc: "Do not disturb while you play; it goes back to how it was after"
        checked: Cae.WinSettings.gmDnd
        onToggled: v => Cae.WinSettings.gmDnd = v
    }
    SegRow {
        label: "Switch shells"
        desc: "Bar, pop-ups, launcher, dock and widgets move to one shell while you play, and come back after (wallpaper and lock stay)"
        options: [{ value: "", label: "Keep" }, { value: "off", label: "Off" }, { value: "caelestia", label: "Caelestia" }, { value: "noctalia", label: "Noctalia" }, { value: "dms", label: "DMS" }]
        current: Cae.WinSettings.gmShell
        onChosen: v => Cae.WinSettings.gmShell = v
    }

    SectionTitle {
        text: "Games"
        sub: "Game mode turns on while any of these runs - this works with \"Turn on by itself\" off too, and even when the game is not fullscreen or focused. Separate them with commas; add \"= shell\" to pick a shell for that game (off, caelestia, noctalia, dms). Saved when you press Enter or click away."
    }
    Field {
        width: parent.width
        text: Cae.WinSettings.gmGames
        placeholder: "Empty - for example: MyGame.exe, OtherGame.exe = off"
        onEditingFinished: if (text !== Cae.WinSettings.gmGames) Cae.WinSettings.gmGames = text
    }

    SectionTitle {
        text: "Your own commands"
        sub: "A PowerShell command that runs hidden, eg. Stop-Process -Name Discord. Saved when you press Enter or click away; leave empty for nothing."
    }
    T {
        text: "When game mode turns on"
        font.pixelSize: 13
        font.weight: Font.Medium
    }
    Field {
        width: parent.width
        text: Cae.WinSettings.gmCmdOn
        placeholder: "Nothing"
        onEditingFinished: if (text !== Cae.WinSettings.gmCmdOn) Cae.WinSettings.gmCmdOn = text
    }
    T {
        text: "When game mode turns off"
        font.pixelSize: 13
        font.weight: Font.Medium
    }
    Field {
        width: parent.width
        text: Cae.WinSettings.gmCmdOff
        placeholder: "Nothing"
        onEditingFinished: if (text !== Cae.WinSettings.gmCmdOff) Cae.WinSettings.gmCmdOff = text
    }
}
