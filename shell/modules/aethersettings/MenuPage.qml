// The menu: what the launcher looks like when it is open - its glass, how tight its list is, whether apps show
// icons. Applied to modules/launcher (Wrapper.qml for the glass, items/AppItem.qml for the rows), so the change is
// visible the next time the menu opens.
import QtQuick
import qs.services as Cae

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
