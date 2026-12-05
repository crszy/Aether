// The menu: what the launcher looks like when it is open - its glass, how tight its list is, whether apps show
// icons. Applied to modules/launcher (Wrapper.qml for the glass, items/AppItem.qml for the rows), so the change is
// visible the next time the menu opens.
import QtQuick
import Quickshell
import qs.services as Cae
import qs.utils as CU
import "root:/modules/radial/RadialThemes.js" as RT

PageScroll {
    id: page

    SectionTitle {
        text: "Menu surface"
        sub: "The launcher keeps its own liquid glass; turn it on here even when the rest of the shell uses the plain blob."
    }
    ToggleRow {
        label: "Liquid glass"
        desc: "Refraction and blur behind the menu instead of an opaque card"
        checked: Prefs.menuGlass
        onToggled: v => Prefs.setMenuGlass(v)
    }
    SliderRow {
        label: "Glass tint"
        desc: "How much of the wallpaper comes through the menu"
        from: 0.2
        to: 0.95
        step: 0.05
        decimals: 2
        value: Prefs.menuTint
        onCommitted: v => Prefs.setMenuTint(v)
    }

    SectionTitle {
        text: "List"
        sub: ""
    }
    ToggleRow {
        label: "Compact rows"
        desc: "Tighter app rows and no second description line - more apps on screen at once"
        checked: Prefs.menuCompact
        onToggled: v => Prefs.setMenuCompact(v)
    }
    ToggleRow {
        label: "App icons"
        desc: "Off: a text-only menu, which is also the cheapest to draw"
        checked: Prefs.menuIcons
        onToggled: v => Prefs.setMenuIcons(v)
    }

    SectionTitle {
        text: "Radial menu"
        sub: "A pie menu around the mouse, in the spirit of Kando. Point and click, or press, drag and let go - a stroke can run through submenus. Ctrl+Alt+Space (change it under keybinds: caelestia:radial)."
    }
    ToggleRow {
        label: "Radial menu"
        desc: "Off: the shortcut does nothing and nothing of the menu is loaded"
        checked: Cae.WinSettings.radialMenu
        onToggled: v => Cae.WinSettings.radialMenu = v
    }
    SegRow {
        label: "Opening effect"
        desc: "Shatter: the screen cracks and falls apart into depth around a rift the menu comes out of. Calm: the screen dims and zooms back."
        options: [{ value: "shatter", label: "Shatter" }, { value: "calm", label: "Calm" }, { value: "off", label: "Off" }]
        current: Cae.WinSettings.radialEffect
        onChosen: v => Cae.WinSettings.radialEffect = v
    }
    SegRow {
        label: "Menus from"
        desc: "Aether: ~/.config/caelestia/radial.json (made for you the first time). Kando: the menus.json of an installed Kando, used as it is - Aether's own is the fallback."
        options: [{ value: "aether", label: "Aether" }, { value: "kando", label: "Kando" }]
        current: Cae.WinSettings.radialSource
        onChosen: v => Cae.WinSettings.radialSource = v
    }
    // the look: Aether's glass, one of Kando's themes, or whatever an installed Kando is set to
    Column {
        id: themePick
        width: parent.width
        spacing: 6
        readonly property var themes: [{ id: "kando", name: "Kando's choice", author: "" }].concat(RT.list())
        readonly property var cur: themes.find(t => t.id === Cae.WinSettings.radialTheme) || themes[1]
        T { text: "Theme"; font.pixelSize: 13; font.weight: Font.Medium }
        T {
            width: parent.width
            wrapMode: Text.WordWrap
            font.pixelSize: 12
            color: M3.inkDim
            text: "Kando's menu themes, redrawn for Aether (Simon Schneegans, CC0; Purity by Luctarie, CC-BY-4.0). Kando's choice follows %APPDATA%/kando/config.json: its theme (one you installed too), the colours you set for it and its zoom, dead zone and fade times."
        }
        Flow {
            width: parent.width
            spacing: 8
            Repeater {
                model: themePick.themes
                Btn {
                    required property var modelData
                    readonly property bool on: themePick.cur.id === modelData.id
                    variant: on ? "filled" : "outlined"
                    sym: on ? "check" : (modelData.id === "kando" ? "settings_suggest" : "donut_large")
                    text: modelData.name
                    onClicked: {
                        Cae.WinSettings.radialTheme = modelData.id;
                        Cae.WinSettings.radialThemePreset = "";
                    }
                }
            }
        }
        T {
            visible: (themePick.cur.presets || []).length > 0
            text: "Colours"
            font.pixelSize: 13
            font.weight: Font.Medium
            topPadding: 4
        }
        Flow {
            visible: (themePick.cur.presets || []).length > 0
            width: parent.width
            spacing: 8
            Repeater {
                model: [""].concat(themePick.cur.presets || [])
                Btn {
                    required property var modelData
                    readonly property bool on: Cae.WinSettings.radialThemePreset === modelData
                    variant: on ? "filled" : "outlined"
                    sym: on ? "check" : "palette"
                    text: modelData === "" ? "Its own" : modelData
                    onClicked: Cae.WinSettings.radialThemePreset = modelData
                }
            }
        }
    }
    Row {
        spacing: 10
        Btn {
            text: "Try it"
            sym: "radio_button_checked"
            variant: "filled"
            onClicked: Cae.WinSettings.ipc("radial", "test", [])
        }
        Btn {
            text: "Edit the menu file"
            sym: "edit"
            onClicked: {
                const kando = Cae.WinSettings.radialSource === "kando";
                const f = kando ? (Quickshell.env("APPDATA") || "").replace(/\\/g, "/") + "/kando/menus.json" : CU.Paths.config + "/radial.json";
                Quickshell.execDetached(["notepad.exe", f.replace(/\//g, "\\")]);
            }
        }
    }

    SectionTitle {
        text: "Open now"
    }
    T {
        width: parent.width
        text: "Menu changes apply the next time the launcher opens. The launcher's own file options (search behaviour, favourite apps, providers) live under Panels → Launcher."
        font.pixelSize: 12
        color: M3.inkDim
        wrapMode: Text.WordWrap
    }
}
