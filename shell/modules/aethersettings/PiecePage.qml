pragma ComponentBehavior: Bound
// One part of the desktop: which shell draws it, then every option every shell has for it.
import QtQuick
import qs.services as Cae
import qs.utils as CU
import "catalog.js" as Cat

PageScroll {
    id: page

    property var win: null
    property string pieceId: ""
    // serpantinum and DarkShadowShell keep their settings on their own pages: link there when one draws this part
    readonly property string cur: piece && piece.mix ? String(Cae.WinSettings[piece.mix]) : ""
    readonly property bool ownPage: (cur === "dss" || cur === "serp" || cur === "aether") && !(piece && piece.options.some(o => o.shell === cur))
    property string query: ""
    readonly property var piece: Cat.pieces[pieceId] || null
    readonly property string cae: CU.Paths.config
    readonly property string noc: CU.Paths.home + "/.config/noctalia/settings.json"

    // Aether's bar corners: a rounded corner cannot be rounder than half the bar's height, so that, not the
    // 64 px the file allows, is the real limit - shown and enforced here instead of silently capped later
    readonly property real barHeight: Cae.BarFiles.aether ? Number(Cae.BarFiles.aether.barHeight) : 38
    readonly property real maxRadius: Math.max(0, Math.floor(page.barHeight / 2))

    // the shell in use first, so in Simple mode its options are the ones at the top
    readonly property var ordered: {
        if (!piece)
            return [];
        const cur = piece.mix ? String(Cae.WinSettings[piece.mix]) : "";
        const opts = piece.options.slice();
        return opts.filter(o => o.shell === cur).concat(opts.filter(o => o.shell !== cur));
    }

    function sourcePath(o) {
        return o.shell === "noctalia" ? noc : cae + "/" + o.file;
    }

    T {
        kind: "reading"
        width: parent.width
        text: page.piece ? page.piece.desc : ""
        color: M3.inkDim
        font.pixelSize: 13
        wrapMode: Text.WordWrap
    }

    // what all of this costs, live, while you choose it
    CostStrip {}

    // which shell draws this part comes first: everything below is that shell's options
    SectionTitle {
        visible: !!(page.piece && page.piece.mix)
        text: page.piece && page.piece.choices ? "Mode" : "Drawn by"
        sub: page.piece && page.piece.choices ? "" : "Click a shell to use its version of this part. You can switch back any time."
    }
    ShellPicker {
        visible: !!(page.piece && page.piece.mix)
        piece: page.piece
    }

    // a part borrowed from a rice (config:<name>): that rice's own settings change how it looks and works
    // (SekaiPop: Settings > General > Quick Panel > Phone wallpaper is the launcher's background)
    ActionRow {
        readonly property string rice: page.piece && page.piece.mix && String(Cae.WinSettings[page.piece.mix]).startsWith("config:") ? String(Cae.WinSettings[page.piece.mix]).slice(7) : ""
        id: riceRow
        visible: rice !== ""
        label: `${rice}'s own settings`
        desc: `How ${rice}'s part looks and works (background, layout, behaviour) is set in ${rice} itself. Its files: ~/.config/quickshell/${rice}`
        Btn {
            primary: true
            sym: "tune"
            text: "Open settings"
            onClicked: Cae.GuestHost.openSettings(riceRow.rice)
        }
        Btn {
            variant: "text"
            sym: "folder_open"
            text: "Files"
            onClicked: Qt.openUrlExternally("file:///" + `${Cae.GuestHost.base}/${riceRow.rice}`)
        }
    }

    // which picker Super+W opens (the only place this is set that is one click from the wallpaper options)
    SegRow {
        visible: page.pieceId === "wallpaper"
        label: "Wallpaper picker (Super+W)"
        desc: Cae.WinSettings.distroMode ? "Caelestia's: its launcher's >wallpaper gallery, in a window of its own here - a whole-distro desktop loads no launcher" : "Caelestia's: its launcher's >wallpaper gallery, dropping down over the desktop"
        options: [{ value: "aether", label: "Thumbnails" }, { value: "caelestia", label: "Caelestia's" }, { value: "strip", label: "Strip" }]
        current: Cae.WinSettings.pickerStyle
        onChosen: v => Cae.WinSettings.pickerStyle = v
    }

    // Caelestia's picker is a panel of its own, so every part of how it appears is a setting here.
    // Same keys work from a shell: qs ipc call windows set pickerEdge left
    SectionTitle {
        visible: page.pieceId === "wallpaper"
        text: "Caelestia's picker"
        sub: "Where its panel comes out and how it looks. Aether's thumbnails and the strip have no panel to place."
    }
    PickerPreview {
        visible: page.pieceId === "wallpaper"
    }
    SegRow {
        visible: page.pieceId === "wallpaper"
        label: "Comes out of"
        desc: "The screen edge it slides out of"
        options: [{ value: "bottom", label: "Bottom" }, { value: "left", label: "Left" }, { value: "right", label: "Right" }, { value: "top", label: "Top" }]
        current: Cae.WinSettings.pickerEdge
        onChosen: v => Cae.WinSettings.pickerEdge = v
    }
    SegRow {
        visible: page.pieceId === "wallpaper"
        label: "Depth"
        desc: "How far it leans back into the screen from that edge"
        options: [{ value: "flat", label: "Flat" }, { value: "subtle", label: "Subtle" }, { value: "deep", label: "Deep" }]
        current: Cae.WinSettings.pickerDepth
        onChosen: v => Cae.WinSettings.pickerDepth = v
    }
    SegRow {
        visible: page.pieceId === "wallpaper"
        label: "Size"
        desc: "Scale of the whole panel"
        options: [{ value: "small", label: "Small" }, { value: "medium", label: "Medium" }, { value: "large", label: "Large" }]
        current: Cae.WinSettings.pickerSize
        onChosen: v => Cae.WinSettings.pickerSize = v
    }
    SegRow {
        visible: page.pieceId === "wallpaper"
        label: "Shape"
        desc: "Corners: squared off, soft, or round"
        options: [{ value: "square", label: "Square" }, { value: "soft", label: "Soft" }, { value: "round", label: "Round" }]
        current: Cae.WinSettings.pickerShape
        onChosen: v => Cae.WinSettings.pickerShape = v
    }
    SegRow {
        visible: page.pieceId === "wallpaper"
        label: "Surface"
        desc: "Solid, just an outline, or translucent like glass"
        options: [{ value: "surface", label: "Solid" }, { value: "outline", label: "Outline" }, { value: "glass", label: "Glass" }]
        current: Cae.WinSettings.pickerSkin
        onChosen: v => Cae.WinSettings.pickerSkin = v
    }
    SegRow {
        visible: page.pieceId === "wallpaper"
        label: "Backdrop"
        desc: "How much the desktop behind it is dimmed"
        options: [{ value: "none", label: "None" }, { value: "light", label: "Light" }, { value: "dark", label: "Dark" }]
        current: Cae.WinSettings.pickerScrim
        onChosen: v => Cae.WinSettings.pickerScrim = v
    }

    SectionTitle {
        visible: page.pieceId === "windows"
        text: "Game mode"
        sub: "What Aether stops doing by itself while game mode is on, so a game gets the machine."
    }
    ToggleRow {
        visible: page.pieceId === "windows"
        label: "Strip the shells"
        desc: "Solid surfaces, no shadows, no dimming behind Caelestia's picker - the shells stop drawing glass while a game runs"
        checked: Cae.WinSettings.gmShells
        onToggled: v => Cae.WinSettings.gmShells = v
    }

    // the schema layer: named, typed rows, rendered from schema.js; the bar groups live on the bar page
    SchemaRows {
        visible: page.pieceId === "windows"
        page: "windows"
    }
    // what the bar looks like right now, drawn from the layout and the numbers below it
    BarPreview {
        visible: page.pieceId === "bar"
    }

    // the one merged bar layout: widgets from any shell, one place each
    BarLayoutRows {
        visible: page.pieceId === "bar"
    }

    // the corner setting, limited by what a corner can physically be
    SliderRow {
        visible: page.pieceId === "bar"
        label: "Bar corner radius"
        desc: "Rounded corners, up to " + page.maxRadius + " px - half the bar's height (" + page.barHeight + " px). Past that a corner has nowhere to go, so it is not offered."
        from: 0
        to: page.maxRadius
        step: 1
        decimals: 0
        unit: " px"
        value: Math.min(Cae.BarFiles.aether ? Number(Cae.BarFiles.aether.radius) : 0, page.maxRadius)
        onCommitted: v => Cae.BarFiles.write("aetherBar", "radius", Math.min(v, page.maxRadius))
    }
    // liquid glass: the wallpaper behind the bar instead of a flat surface (WinSettings.glass; Aether's bar uses it)
    SegRow {
        visible: page.pieceId === "bar"
        label: "Liquid glass"
        desc: Cae.WinSettings.distroMode ? "Off while a whole-distro look runs: those desktops draw their own surfaces." : "The wallpaper shows through the bar and fades with its opacity. The preview above shows it on."
        options: [{ value: "off", label: "Off" }, { value: "liquid", label: "Liquid glass" }]
        current: Cae.WinSettings.glass
        onChosen: v => Cae.WinSettings.glass = v
    }
    SchemaRows {
        visible: page.pieceId === "bar"
        page: "bar"
    }

    // and everything else those files contain: its own tab, so it is reachable without scrolling a 7000 px page
    MergedOptionsRows {
        visible: page.pieceId === "barall"
    }


    Item {
        width: parent.width
        height: optTitle.height
        SectionTitle {
            id: optTitle
            width: parent.width - modeSeg.width - 16
            text: "Options"
            sub: Prefs.expert ? "Every option of every shell, read from and written to each shell's own file. Changes are live."
                : "The shell you use comes first; the others are folded. Changes are live. Pick All options to see file paths and every setting."
        }
        Seg {
            id: modeSeg
            anchors.right: parent.right
            anchors.bottom: parent.bottom
            options: [{ value: "simple", label: "Simple" }, { value: "all", label: "All options" }]
            current: Prefs.expert ? "all" : "simple"
            onChosen: v => Prefs.setExpert(v === "all")
        }
    }
    Rectangle {
        visible: page.ownPage
        width: parent.width
        height: 76
        radius: M3.rL
        color: M3.secondaryContainer
        ShellLogo {
            id: ownLogo
            x: 16
            anchors.verticalCenter: parent.verticalCenter
            size: 44
            shell: page.cur
            colour: M3.wall ? M3.primary : Cat.shell(page.cur).colour
            icon: page.cur === "dss" ? "dark_mode" : page.cur === "aether" ? "auto_awesome" : "widgets"
        }
        T {
            anchors.left: ownLogo.right
            anchors.leftMargin: 14
            anchors.right: ownBtn.left
            anchors.rightMargin: 12
            anchors.verticalCenter: parent.verticalCenter
            text: Cat.shell(page.cur).name + " draws this now. Its settings have their own page."
            color: M3.inkSecondaryC
            font.pixelSize: 14
            wrapMode: Text.WordWrap
        }
        Btn {
            id: ownBtn
            anchors.right: parent.right
            anchors.rightMargin: 16
            anchors.verticalCenter: parent.verticalCenter
            variant: "filled"
            text: "Open its settings"
            sym: "arrow_forward"
            onClicked: page.win && page.win.go(page.cur, page.cur === "aether" ? (page.pieceId === "dock" ? "aetherdock" : "aetherbar") : page.cur === "dss" && page.pieceId === "dock" ? "dssdock" : "")
        }
    }
    Repeater {
        model: page.ordered
        JsonSection {
            required property var modelData
            title: modelData.title || (Cat.shell(modelData.shell).name + " · " + page.piece.name.toLowerCase())
            path: page.sourcePath(modelData)
            section: modelData.section || ""
            include: modelData.include || ""
            exclude: modelData.exclude || "pinHash|pinSalt"
            choices: modelData.choices || ({})
            multiChoices: modelData.multiChoices || ({})
            query: page.query
            accent: M3.wall ? M3.primary : Cat.shell(modelData.shell).colour
            active: !!page.piece.mix && Cae.WinSettings[page.piece.mix] === modelData.shell
        }
    }
}
