// This panel: DarkShadowShell's own look settings (motion, shapes, text, components, sounds) plus which settings
// window Aether opens.
import QtQuick
import qs.services as Cae

PageScroll {
    id: page

    property var win: null

    SectionTitle {
        text: "Atlas look and splash"
        sub: "The look of the AtlasSplash card: dark greys, one accent, and a card that springs open from a circle. The preview plays the real motion and starts over when you change anything here."
    }
    SplashPreview {
        win: page.win
    }
    SegRow {
        label: "Colours"
        desc: "Atlas: the splash's greys and your accent. Wallpaper: the Aether / wallpaper scheme"
        options: [{ value: "atlas", label: "Atlas" }, { value: "wallpaper", label: "Wallpaper" }]
        current: Prefs.theme
        onChosen: v => Prefs.setTheme(v)
    }
    SettingRow {
        label: "Accent"
        desc: Prefs.theme === "atlas" ? "The key colour on switches, the rail, the splash" : "Pick one to switch back to Atlas colours"
        reserved: 7 * 36 + 10
        Row {
            anchors.right: parent.right
            anchors.rightMargin: 18
            anchors.verticalCenter: parent.verticalCenter
            spacing: 8
            Repeater {
                model: ["#58A0FF", "#A78BFA", "#5CE1E6", "#57F287", "#FF6B9A", "#FFB547", "#ED4245"]
                Rectangle {
                    id: sw
                    required property string modelData
                    readonly property bool on: Prefs.theme === "atlas" && Prefs.accent.toUpperCase() === modelData
                    width: 28
                    height: 28
                    radius: 14
                    color: modelData === "auto" ? M3.wallHot : modelData
                    border.width: on ? 3 : 0
                    border.color: M3.ink
                    scale: swArea.containsMouse ? 1.12 : 1
                    Behavior on scale { NumberAnimation { duration: M3.d(160); easing.type: M3.springy } }
                    MouseArea {
                        id: swArea
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: {
                            Prefs.setAccent(sw.modelData);
                            Prefs.setTheme("atlas");
                        }
                    }
                }
            }
        }
    }
    SegRow {
        label: "Splash"
        desc: "The card with the Aether mark before the window opens"
        options: [{ value: "always", label: "Always" }, { value: "first", label: "First time" }, { value: "off", label: "Off" }]
        current: Prefs.splashMode
        onChosen: v => Prefs.setSplashMode(v)
    }
    SliderRow {
        label: "Splash length"
        desc: "How long the card stays before it springs out"
        from: 1.2
        to: 4
        step: 0.1
        decimals: 1
        unit: " s"
        value: Prefs.splashLen
        onCommitted: v => Prefs.setSplashLen(v)
    }
    SliderRow {
        label: "Bounce"
        desc: "0: settles calmly. 1: the splash's spring. 2: extra wobble"
        from: 0
        to: 2
        step: 0.1
        decimals: 1
        value: Prefs.bounce
        onCommitted: v => Prefs.setBounce(v)
    }
    ToggleRow {
        label: "Morphing blob"
        desc: "The soft shape turning behind the mark"
        checked: Prefs.blob
        onToggled: v => Prefs.setBlob(v)
    }
    ToggleRow {
        label: "Loading lines and bar"
        desc: "The status text and the slim progress bar on the card"
        checked: Prefs.splashStatus
        onToggled: v => Prefs.setSplashStatus(v)
    }
    ToggleRow {
        label: "Close animation"
        desc: "Fold back into a circle when the window closes"
        checked: Prefs.closeAnim
        onToggled: v => Prefs.setCloseAnim(v)
    }
    SliderRow {
        label: "Window corners"
        from: 0
        to: 32
        step: 1
        unit: " px"
        value: Prefs.winRadius
        onCommitted: v => Prefs.setWinRadius(v)
    }

    SectionTitle {
        text: "Which settings opens"
        sub: "What the settings key, the bar and the launcher open."
    }
    SegRow {
        label: "Settings window"
        options: [{ value: "aether", label: "Aether" }, { value: "rice", label: "Aether classic" }, { value: "caelestia", label: "Caelestia" }, { value: "noctalia", label: "Noctalia" }]
        current: Cae.WinSettings.settingsStyle
        onChosen: v => Cae.WinSettings.settingsStyle = v
    }
    ToggleRow {
        label: "Always on top"
        desc: "Keep settings above other windows (tilers leave it alone)"
        checked: Cae.WinSettings.nexusTopmost
        onToggled: v => Cae.WinSettings.nexusTopmost = v
    }

    SectionTitle {
        text: "Glass and background"
        sub: "A translucent panel over your desktop, or your own video behind the pages. Both cost GPU time: Performance page turns them off in one click."
    }
    ToggleRow {
        label: "Glass surface"
        desc: "The same panel colour, not solid, so the desktop shows through"
        checked: Prefs.glass
        onToggled: v => Prefs.setGlass(v)
    }
    SliderRow {
        label: "Glass tint"
        desc: "Higher: more solid and easier to read"
        from: 0.15
        to: 0.95
        step: 0.05
        decimals: 2
        value: Prefs.glassTint
        onCommitted: v => Prefs.setGlassTint(v)
    }
    Field {
        id: videoPath
        width: parent.width
        placeholder: "Background video: C:\\path\\to\\loop.mp4"
        text: Prefs.bgVideo
        onAccepted: Prefs.setBgVideo(videoPath.text.trim())
    }
    Row {
        width: parent.width
        spacing: 10
        Btn {
            text: "Use this video"
            sym: "movie"
            primary: true
            onClicked: Prefs.setBgVideo(videoPath.text.trim())
        }
        Btn {
            text: "Clear"
            variant: "outlined"
            onClicked: {
                videoPath.text = "";
                Prefs.setBgVideo("");
            }
        }
    }
    SliderRow {
        label: "Video dim"
        desc: "A dark scrim over the footage so the text stays readable"
        from: 0
        to: 0.9
        step: 0.05
        decimals: 2
        value: Prefs.bgVideoDim
        onCommitted: v => Prefs.setBgVideoDim(v)
    }

    SectionTitle {
        text: "Fighting-game menu"
        sub: "The select-screen look: every section on a roster on the left, the tabs as slanted segments, a hit on every change. Q / E change section, A / D change tab. A random character from your own folder (%LOCALAPPDATA%\aether\menu-art\chars, nothing of it ships) steps up on every change; drop any PNG on the left half to pin one."
    }
    ToggleRow {
        label: "Select-screen menu"
        desc: "Off: the classic rail and tabs. F2 switches either way"
        checked: Prefs.vsMenu
        onToggled: v => Prefs.setVsMenu(v)
    }
    ToggleRow {
        label: "Depth"
        desc: "The layers tilt and slide after the mouse"
        checked: Prefs.vsDepth
        onToggled: v => Prefs.setVsDepth(v)
    }
    SectionTitle {
        text: "Liquid glass"
        sub: "The select-screen window is one slab of glass over whatever is behind it: the screen under the window is read live and bends through its rim (refraction, with a little colour split), the rim catches the light and reflects the scene. No blur. A background video, if set, is used instead."
    }
    ToggleRow {
        label: "Live glass"
        desc: "Read the screen behind the window every frame. While on, the window is left out of screenshots and screen sharing. Off: the glass bends your wallpaper"
        checked: Prefs.liqLive
        onToggled: v => Prefs.setLiqLive(v)
    }
    SliderRow {
        label: "Blur"
        desc: "How much the window's glass softens what is behind it. 0 is clear glass"
        from: 0; to: 1; step: 0.05; decimals: 2
        value: Prefs.liqBlur
        onCommitted: v => Prefs.setLiqBlur(v)
    }
    SliderRow {
        label: "Refraction"
        desc: "How hard the rim bends what is behind, px"
        from: 0; to: 120; step: 2; decimals: 0
        value: Prefs.liqRefraction
        onCommitted: v => Prefs.setLiqRefraction(v)
    }
    SliderRow {
        label: "Rim width"
        desc: "How far in from the edge the glass is curved, px"
        from: 6; to: 90; step: 2; decimals: 0
        value: Prefs.liqRim
        onCommitted: v => Prefs.setLiqRim(v)
    }
    SliderRow {
        label: "Tint"
        desc: "5-12 % reads as glass; more turns it into a panel"
        from: 0; to: 0.4; step: 0.01; decimals: 2
        value: Prefs.liqTint
        onCommitted: v => Prefs.setLiqTint(v)
    }
    SliderRow {
        label: "Light"
        desc: "Where the light comes from, degrees (225 = top-left)"
        from: 0; to: 359; step: 15; decimals: 0
        value: Prefs.liqLight
        onCommitted: v => Prefs.setLiqLight(v)
    }
    SliderRow {
        label: "Reflection"
        desc: "How much of the scene the rim reflects"
        from: 0; to: 1; step: 0.05; decimals: 2
        value: Prefs.liqReflect
        onCommitted: v => Prefs.setLiqReflect(v)
    }
    ToggleRow {
        label: "Random character"
        desc: "A new one from your folder on every section and tab. Off: the one you dropped stays"
        checked: Prefs.vsRandomChar
        onToggled: v => Prefs.setVsRandomChar(v)
    }
    ToggleRow {
        label: "Effects out of the window"
        desc: "Shards, blobs and the character burst out past the edge of this window (click-through)"
        checked: Prefs.vsOutFx
        onToggled: v => Prefs.setVsOutFx(v)
    }
    SettingRow {
        label: "Menu colour"
        desc: "Wallpaper (first) follows your wallpaper's colours; the whole window takes it on"
        reserved: 7 * 36 + 10
        Row {
            anchors.right: parent.right
            anchors.rightMargin: 18
            anchors.verticalCenter: parent.verticalCenter
            spacing: 8
            Repeater {
                model: ["auto", "#FF3B30", "#F4F2EE", "#FFB547", "#58A0FF", "#A78BFA", Prefs.accent.toUpperCase()]
                Rectangle {
                    id: vsw
                    required property string modelData
                    readonly property bool on: Prefs.vsAccent.toString().toUpperCase() === modelData.toUpperCase()
                    width: 28
                    height: 28
                    radius: 4
                    rotation: 45
                    color: modelData
                    border.width: on ? 3 : 0
                    border.color: M3.ink
                    Rectangle {   // "auto": split with the wallpaper's second colour
                        visible: vsw.modelData === "auto"
                        width: parent.width / 2; height: parent.height
                        x: parent.width / 2
                        color: M3.wallAlt
                    }
                    scale: vswArea.containsMouse ? 1.12 : 1
                    Behavior on scale { NumberAnimation { duration: M3.d(160); easing.type: M3.springy } }
                    MouseArea {
                        id: vswArea
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: Prefs.setVsAccent(vsw.modelData)
                    }
                }
            }
        }
    }

    SectionTitle {
        text: "Menu FX"
    }
    ToggleRow {
        label: "Effects"
        desc: "Lightning, flares, smoke and meteors from your art folder, a burst on every page change"
        checked: Prefs.menuFx
        onToggled: v => Prefs.setMenuFx(v)
    }
    SliderRow {
        label: "Effect strength"
        desc: "0: only the slab and speed lines"
        from: 0
        to: 1
        step: 0.05
        decimals: 2
        value: Prefs.menuFxAmount
        onCommitted: v => Prefs.setMenuFxAmount(v)
    }
    ToggleRow {
        label: "Slab and speed lines"
        desc: "The slanted bar that slams in behind the page title"
        checked: Prefs.menuSlab
        onToggled: v => Prefs.setMenuSlab(v)
    }
    Field {
        id: fxDir
        width: parent.width
        placeholder: "Art folder (empty = %LOCALAPPDATA%\\aether\\menu-art\\vfx)"
        text: Prefs.menuFxDir
        onAccepted: Prefs.setMenuFxDir(fxDir.text.trim())
    }
    Field {
        id: charPath
        width: parent.width
        placeholder: "Character: C:\\path\\to\\any.png (stays on this PC)"
        text: Prefs.menuChar
        onAccepted: Prefs.setMenuChar(charPath.text.trim())
    }
    Row {
        width: parent.width
        spacing: 10
        Btn {
            text: "Use this character"
            sym: "person"
            primary: true
            onClicked: Prefs.setMenuChar(charPath.text.trim())
        }
        Btn {
            text: "Clear"
            variant: "outlined"
            onClicked: {
                charPath.text = "";
                Prefs.setMenuChar("");
            }
        }
    }
    SliderRow {
        label: "Character size"
        desc: "Share of the window's height"
        from: 0.4
        to: 1
        step: 0.05
        decimals: 2
        value: Prefs.menuCharSize
        onCommitted: v => Prefs.setMenuCharSize(v)
    }
    SliderRow {
        label: "Character opacity"
        desc: "Lower it if the character sits under text"
        from: 0.1
        to: 1
        step: 0.05
        decimals: 2
        value: Prefs.menuCharOpacity
        onCommitted: v => Prefs.setMenuCharOpacity(v)
    }
    ToggleRow {
        label: "Face the other way"
        desc: "Mirror the character"
        checked: Prefs.menuCharFlip
        onToggled: v => Prefs.setMenuCharFlip(v)
    }

    SectionTitle {
        text: "Motion"
    }
    SegRow {
        label: "Style"
        desc: "Expressive: a little spring. Standard: calm curves"
        options: [{ value: "expressive", label: "Expressive" }, { value: "standard", label: "Standard" }]
        current: Prefs.motion
        onChosen: v => Prefs.setMotion(v)
    }
    SliderRow {
        label: "Speed"
        from: 0.5
        to: 2
        step: 0.05
        decimals: 2
        unit: "×"
        value: Prefs.motionSpeed
        onCommitted: v => Prefs.setMotionSpeed(v)
    }
    SliderRow {
        label: "Scroll speed"
        desc: "How far one wheel notch scrolls a page"
        from: 0.3
        to: 3
        step: 0.05
        decimals: 2
        unit: "×"
        value: Prefs.scroll
        onCommitted: v => Prefs.setScroll(v)
    }
    ToggleRow {
        label: "Shooting stars"
        desc: "The stars drifting behind the pages"
        checked: Prefs.stars
        onToggled: v => Prefs.setStars(v)
    }
    ToggleRow {
        label: "Icons in tabs"
        desc: "A symbol before every tab label"
        checked: Prefs.tabIcons
        onToggled: v => Prefs.setTabIcons(v)
    }

    SectionTitle {
        text: "Shapes and text"
    }
    SliderRow {
        label: "Corners"
        desc: "Rounder or squarer cards and buttons"
        from: 0.3
        to: 1.5
        step: 0.05
        decimals: 2
        unit: "×"
        value: Prefs.cornerScale
        onCommitted: v => Prefs.setCornerScale(v)
    }
    SliderRow {
        label: "Text size"
        from: 0.85
        to: 1.3
        step: 0.05
        decimals: 2
        unit: "×"
        value: Prefs.textScale
        onCommitted: v => Prefs.setTextScale(v)
    }
    ToggleRow {
        label: "Heavier headings"
        checked: Prefs.emphHeadings
        onToggled: v => Prefs.setEmphHeadings(v)
    }
    ToggleRow {
        label: "Round letters"
        desc: "Google Sans Flex only (its roundness axis)"
        checked: Prefs.roundText
        onToggled: v => Prefs.setRoundText(v)
    }
    SliderRow {
        label: "Window size"
        desc: "Used the next time settings opens"
        from: 0.75
        to: 1.5
        step: 0.05
        decimals: 2
        unit: "×"
        value: Prefs.size
        onCommitted: v => Prefs.setSize(v)
    }

    SectionTitle {
        text: "Components"
    }
    ToggleRow {
        label: "Icons in switches"
        desc: "A check or a cross in the switch handle"
        checked: Prefs.switchIcons
        onToggled: v => Prefs.setSwitchIcons(v)
    }
    SliderRow {
        label: "Slider thickness"
        from: 0.6
        to: 1.6
        step: 0.1
        decimals: 1
        unit: "×"
        value: Prefs.sliderThick
        onCommitted: v => Prefs.setSliderThick(v)
    }
    ToggleRow {
        label: "Wavy sliders"
        desc: "The track waves while you drag"
        checked: Prefs.wavy
        onToggled: v => Prefs.setWavy(v)
    }

    SectionTitle {
        text: "Sounds"
        sub: "Soft taps when you click, switch and slide in this window (DarkShadowShell's tap pack). Nothing else plays them."
    }
    ToggleRow {
        label: "Interface sounds"
        checked: Prefs.sfx
        onToggled: v => Prefs.setSfx(v)
    }
    SliderRow {
        label: "Volume"
        from: 0
        to: 100
        step: 1
        unit: "%"
        value: Prefs.sfxVolume
        onCommitted: v => Prefs.setSfxVolume(v)
    }
}
