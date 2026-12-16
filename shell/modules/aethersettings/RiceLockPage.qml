// Lock screen: which design draws it, and what it shows. A design is picked the way a wallpaper is: one row
// each, what it looks like, and the one button that puts it on.
import QtQuick
import qs.services as Cae
import qs.modules.lock.faces

Column {
    id: lock

    readonly property var rice: Cae.RiceFile
    readonly property string now: String(Cae.WinSettings.mixLock || "caelestia")
    readonly property var wall: String(lock.rice.value("wall.lock") || "")

    // Caelestia's own lock, then every lock file in ~/.config/caelestia/user/lock (Aether's AetherLock and
    // Hyprlock's style ship there; anything you add appears too)
    readonly property var designs: {
        const out = [{
            id: "caelestia",
            name: "Caelestia's lock screen",
            why: "The one this desktop ships with: a big clock, the date, your media and a blurred wallpaper. Aether's theme colours it."
        }];
        const mine = Cae.UserExt.lockNames || [];
        for (const n of mine) {
            out.push({
                id: "user:" + n,
                name: n === "AetherLock" ? "AetherLock" : n === "Hyprlock" ? "Hyprlock's style" : n,
                why: n === "AetherLock" ? "Aether's own design: clock, date and a soft blur, drawn from its QML file."
                    : n === "Hyprlock" ? "Draws the lock screen your hyprlock.conf describes, so a Linux rice's lock comes with it."
                    : "Your own file in ~/.config/caelestia/user/lock - edit it and the change shows next time you lock."
            });
        }
        return out;
    }

    // the clock styles AetherLock can draw (modules/lock/faces)
    readonly property bool aetherOn: lock.now === "user:AetherLock"
    readonly property var faces: [
        { id: "plain", name: "Thin" }, { id: "flip", name: "Flip" }, { id: "vintage", name: "Station" },
        { id: "vertical", name: "Stacked" }, { id: "mac", name: "Mac" }, { id: "tall", name: "Tall" },
        { id: "pixel", name: "Dots" }, { id: "cyber", name: "Cyber" }, { id: "terminal", name: "Terminal" }
    ]

    width: parent ? parent.width : 900
    spacing: 16

    RiceSect {
        title: "THE DESIGN"
        sub: "What locking the PC (Super+Shift+L) draws. The small button previews it over your desktop without locking you out."

        Repeater {
            model: lock.designs

            Rectangle {
                id: dcard
                required property var modelData
                readonly property bool on: lock.now === dcard.modelData.id
                width: parent.width
                height: 70
                radius: M3.rM
                color: dcard.on ? M3.surfaceC : (dHover.hovered ? M3.surfaceHigh : M3.surfaceC)
                border.width: dcard.on ? 2 : 0
                border.color: M3.primary
                Behavior on color { ColorAnimation { duration: 140 } }
                HoverHandler { id: dHover }

                Row {
                    anchors.left: parent.left
                    anchors.leftMargin: 16
                    anchors.right: parent.right
                    anchors.rightMargin: 16
                    anchors.verticalCenter: parent.verticalCenter
                    spacing: 12

                    Rectangle {
                        width: 38; height: 38; radius: 19
                        anchors.verticalCenter: parent.verticalCenter
                        color: dcard.on ? M3.primary : M3.surfaceHigh
                        Icon {
                            anchors.centerIn: parent
                            name: dcard.on ? "check" : "lock"
                            size: 18
                            color: dcard.on ? M3.inkPrimary : M3.inkDim
                        }
                    }
                    Column {
                        width: parent.width - 38 - 12 - 268
                        anchors.verticalCenter: parent.verticalCenter
                        spacing: 2
                        T {
                            text: dcard.modelData.name
                            font.pixelSize: 14
                            font.weight: Font.Medium
                            elide: Text.ElideRight
                            width: parent.width
                        }
                        T {
                            text: dcard.modelData.why
                            font.pixelSize: 12
                            color: M3.inkDim
                            elide: Text.ElideRight
                            width: parent.width
                        }
                    }
                    Row {
                        anchors.verticalCenter: parent.verticalCenter
                        spacing: 8
                        Btn {
                            // a user design previews by name; Caelestia's own is what the preview already shows
                            visible: dcard.modelData.id !== "caelestia"
                            text: "Preview"
                            sym: "visibility"
                            variant: "outlined"
                            onClicked: Cae.WinSettings.ipc("lockpreview", "open", [Cae.UserExt.userName(dcard.modelData.id)])
                        }
                        Btn {
                            text: dcard.on ? "In use" : "Use it"
                            sym: dcard.on ? "check" : ""
                            variant: dcard.on ? "outlined" : "filled"
                            enabled: !dcard.on
                            onClicked: Cae.WinSettings.mixLock = dcard.modelData.id
                        }
                    }
                }
            }
        }
    }

    RiceSect {
        title: "THE CLOCK"
        sub: lock.aetherOn ? "How AetherLock draws the time. The colours follow your wallpaper."
            : "How AetherLock draws the time. Another design is in use now: pick AetherLock above to see these when you lock."

        Grid {
            id: tiles
            width: parent.width
            columns: 3
            spacing: 8

            Repeater {
                model: lock.faces

                Rectangle {
                    id: tile
                    required property var modelData
                    readonly property bool on: Cae.WinSettings.lockFace === tile.modelData.id
                    width: (tiles.width - 2 * tiles.spacing) / 3
                    height: 150
                    radius: M3.rM
                    color: tHover.hovered && !tile.on ? M3.surfaceHigh : M3.surfaceC
                    border.width: tile.on ? 2 : 0
                    border.color: M3.primary
                    Behavior on color { ColorAnimation { duration: 140 } }
                    HoverHandler { id: tHover; cursorShape: Qt.PointingHandCursor }
                    TapHandler { onTapped: Cae.WinSettings.lockFace = tile.modelData.id }

                    Item {
                        anchors.fill: parent
                        anchors.margins: 14
                        anchors.bottomMargin: 34

                        LockFace {
                            anchors.centerIn: parent
                            face: tile.modelData.id
                            u: 0.5
                            seconds: false
                            scale: Math.min(parent.width / Math.max(1, implicitWidth), parent.height / Math.max(1, implicitHeight))
                        }
                    }
                    T {
                        anchors.horizontalCenter: parent.horizontalCenter
                        anchors.bottom: parent.bottom
                        anchors.bottomMargin: 10
                        text: tile.modelData.name
                        font.pixelSize: 12
                        font.weight: tile.on ? Font.DemiBold : Font.Normal
                        color: tile.on ? M3.primary : M3.inkDim
                    }
                }
            }
        }

        SegRow {
            label: "Where it sits"
            desc: "At a side it shrinks to stay clear of the password box."
            options: [{ value: "top", label: "Top" }, { value: "center", label: "Lower" }, { value: "left", label: "Left" }, { value: "right", label: "Right" }]
            current: Cae.WinSettings.lockFacePlace
            onChosen: function(v) { Cae.WinSettings.lockFacePlace = v }
        }
        SliderRow {
            label: "Clock size"
            desc: "1 is the normal size. It never grows over the password box."
            from: 0.5; to: 1.6; step: 0.05; decimals: 2
            value: Number(Cae.WinSettings.lockFaceSize)
            onCommitted: function(v) { Cae.WinSettings.lockFaceSize = v }
        }
        ToggleRow {
            label: "Show seconds"
            desc: "Stacked, Mac and Tall stay without them."
            checked: Cae.WinSettings.lockFaceSeconds === true
            onToggled: function(v) { Cae.WinSettings.lockFaceSeconds = v }
        }
        ToggleRow {
            label: "Show the date"
            desc: "The line with the day and month."
            checked: Cae.WinSettings.lockFaceDate === true
            onToggled: function(v) { Cae.WinSettings.lockFaceDate = v }
        }
        SettingRow {
            label: "See it full size"
            desc: "Shows AetherLock over your desktop without locking. Esc closes it."
            Btn {
                anchors.right: parent.right
                anchors.rightMargin: 16
                anchors.verticalCenter: parent.verticalCenter
                text: "Preview"
                sym: "visibility"
                variant: "outlined"
                onClicked: Cae.WinSettings.ipc("lockpreview", "open", ["AetherLock"])
            }
        }
    }

    RiceSect {
        title: "WHAT IT SHOWS"
        sub: "These stay the same whichever design is on."

        // lockBlur is an amount, not a switch: 0.3 here means the wallpaper shows through blurred by 30%
        SliderRow {
            label: "Blur behind the clock"
            desc: "How soft the picture is under the clock. 0 is a sharp wallpaper, 0.8 is almost a colour wash."
            from: 0; to: 0.8; step: 0.05; decimals: 2
            value: Number(Cae.WinSettings.lockBlur)
            onCommitted: function(v) { Cae.WinSettings.lockBlur = v }
        }

        // the clock and the media card are pieces (Caelestia's own, another shell's, or one of your files);
        // they are picked in the option wall, where every choice is listed - a switch here would be a lie
        SettingRow {
            label: "The clock and the media card"
            desc: "Pieces from Caelestia, another shell you have, or your own: see Lock screen in the option wall."
        }

        ToggleRow {
            label: "Lock when the shell starts"
            desc: "A fresh start asks for your password first."
            checked: Cae.WinSettings.lockOnStart === true
            onToggled: function(v) { Cae.WinSettings.lockOnStart = v }
        }

        ToggleRow {
            label: "Win+L opens this lock"
            desc: "Windows' own lock screen never shows: Win+L locks with this one. Ctrl+Alt+Del loses its Lock entry while this is on."
            checked: Cae.WinSettings.lockReplaceWinL === true
            onToggled: function(v) { Cae.WinSettings.lockReplaceWinL = v }
        }

        ToggleRow {
            label: "Lock Windows too"
            desc: Cae.WinSettings.lockReplaceWinL === true
                ? "Off while Win+L opens this lock: only this one shows."
                : "Locking here also locks Windows: you sign in to Windows first, then this lock. Win+L still shows only the Windows one."
            checked: Cae.WinSettings.lockWindowsToo === true && Cae.WinSettings.lockReplaceWinL !== true
            onToggled: function(v) { Cae.WinSettings.lockWindowsToo = v }
        }
    }

    RiceSect {
        title: "ITS WALLPAPER"
        sub: "Empty means it uses the desktop's picture."

        Rectangle {
            width: parent.width
            height: 64
            radius: M3.rM
            color: M3.surfaceC

            Row {
                anchors.left: parent.left
                anchors.leftMargin: 18
                anchors.verticalCenter: parent.verticalCenter
                spacing: 12
                Icon { anchors.verticalCenter: parent.verticalCenter; name: "wallpaper"; size: 18; color: M3.primary }
                Column {
                    anchors.verticalCenter: parent.verticalCenter
                    spacing: 2
                    T { text: "Lock screen picture"; font.pixelSize: 14; font.weight: Font.Medium }
                    T {
                        text: lock.wall === "" ? "Using the desktop's picture" : lock.wall
                        font.pixelSize: 12
                        color: M3.inkDim
                        width: 460
                        elide: Text.ElideMiddle
                    }
                }
            }
            Row {
                anchors.right: parent.right
                anchors.rightMargin: 14
                anchors.verticalCenter: parent.verticalCenter
                spacing: 8
                Btn {
                    text: "Use the desktop's picture"
                    variant: "outlined"
                    onClicked: {
                        lock.rice.setNow("wall.lock", "");
                        Cae.Wallpapers.setWallpaper(String(lock.rice.value("wall.desktop") || Cae.Wallpapers.current));
                    }
                }
                Btn {
                    text: "Pick one"
                    sym: "wallpaper"
                    onClicked: Cae.WinSettings.ipc("aetherpicker", "open", ["wallpaper"])
                    visible: lock.wall !== ""
                }
            }
        }
    }
}
