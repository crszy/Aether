import QtQuick
import qs.services as Cae

PageScroll {
    id: page

    // What Aether costs, split up, and the switches that give it back to the card. The numbers are
    // ShellCost's: per-process RAM/CPU/GPU from cost.ps1 while this page is on screen, GPU memory per
    // process, and the busiest process that is not Aether (a game, usually).
    readonly property var cost: Cae.ShellCost

    readonly property int aetherGpu: cost.aetherGpuPct
    readonly property int otherGpu: cost.otherGpuPct
    readonly property int cardBusy: cost.gpuPct
    // the card is loaded AND Aether is a visible part of that load: the moment a game can feel it
    readonly property bool tight: cardBusy >= 60 && aetherGpu >= 3
    // how long a parked desktop stays parked (the restore has to live outside the shell: nothing in here survives it)
    property int parkHours: 1
    // parking asks twice: a single misclick would otherwise cost the whole desktop until the timer fires
    property bool parkArmed: false

    // ---------------------------------------------------------------- what is on, and roughly what it costs
    // Weights are a reading of what each thing draws per frame, relative to the bare shell. They are not
    // measured per feature (no counter exists for that), so the page says "about" everywhere it uses them.
    readonly property real baseWeight: 1.0
    readonly property var features: [
        { id: "video", name: "Background video", desc: "The mp4 looping behind this panel", w: 3.0,
          on: Prefs.bgVideo.length > 0 && !Prefs.reduceMotion },
        { id: "glass", name: "Panel glass", desc: "Translucent tint layer over the pages", w: 1.2,
          on: Prefs.glass && !Prefs.reduceMotion },
        { id: "menu", name: "Menu glass", desc: "The same surface over the launcher", w: 0.6,
          on: Prefs.menuGlass },
        { id: "stars", name: "Shooting stars", desc: "Animated star field behind the pages", w: 0.8,
          on: Prefs.stars && !Prefs.reduceMotion },
        { id: "wm", name: "Window animations", desc: "AetherWM sliding and fading every window", w: 0.8,
          on: Prefs.perfMode !== "aggressive" },
        { id: "motion", name: "Page transitions", desc: "Springy changes between Settings pages", w: 0.4,
          on: !Prefs.reduceMotion }
    ]

    readonly property real onWeight: {
        let s = page.baseWeight;
        for (let i = 0; i < page.features.length; i++) {
            if (page.features[i].on)
                s += page.features[i].w;
        }
        return s;
    }

    // a feature's share of everything Aether is spending right now, 0 when it is off
    function share(f): real {
        return f.on ? Math.round(f.w / page.onWeight * 100) : 0;
    }
    // the same share as a slice of the measured Aether GPU figure, one decimal
    function gpuOf(f): string {
        if (!f.on || page.aetherGpu <= 0)
            return "";
        return "≈" + (Math.round(f.w / page.onWeight * page.aetherGpu * 10) / 10) + "% GPU";
    }
    function baseShare(): real {
        return Math.round(page.baseWeight / page.onWeight * 100);
    }

    function setFeature(id: string, v: bool): void {
        // switching a visual back on has to leave "reduce motion" first, or the switch would do nothing
        if (v && Prefs.reduceMotion)
            Prefs.setReduceMotion(false);
        if (id === "video") {
            if (!v)
                Prefs.setBgVideo("");
            else if (Prefs.lastVideo && Prefs.lastVideo.length > 0)
                Prefs.setBgVideo(Prefs.lastVideo);
        } else if (id === "glass") {
            Prefs.setGlass(v);
        } else if (id === "menu") {
            Prefs.setMenuGlass(v);
        } else if (id === "stars") {
            Prefs.setStars(v);
        } else if (id === "wm") {
            const mode = v ? "off" : "aggressive";
            Prefs.setPerfMode(mode);
            Cae.Perf.apply(mode);
        } else if (id === "motion") {
            Prefs.setReduceMotion(!v);
        }
    }

    function dropEverything(): void {
        Prefs.setBgVideo("");
        Prefs.setGlass(false);
        Prefs.setMenuGlass(false);
        Prefs.setStars(false);
        Prefs.setReduceMotion(true);
        Prefs.setPerfMode("aggressive");
        Cae.Perf.apply("aggressive");
    }

    function mb(v: int): string {
        if (v < 0)
            return "—";
        return v >= 1024 ? (Math.round(v / 102.4) / 10) + " GB" : v + " MB";
    }
    function pc(v: int): string {
        return v < 0 ? "—" : v + "%";
    }
    // one line per process row; the machine row talks about the whole machine, not about Aether
    function procText(r): string {
        if (r.name === "Whole machine")
            return "RAM " + page.pc(r.ram) + "   ·   GPU " + page.pc(r.gpu) + "   ·   VRAM " + page.mb(r.vram);
        return page.mb(r.ram) + "   ·   CPU " + page.pc(r.cpu) + "   ·   GPU " + page.pc(r.gpu) + "   ·   VRAM " + page.mb(r.vram);
    }

    Binding {
        target: Cae.ShellCost
        property: "wanted"
        value: page.visible
    }

    Component.onCompleted: Cae.ShellCost.wanted = true

    // ---------------------------------------------------------------- right now
    SectionTitle {
        text: "What Aether is using"
        sub: "Separate processes: the Caelestia shell (bar, panels, this window) and AetherWM. GPU is the busiest engine sum on the card; VRAM is GPU memory actually held. Sampled every 8 s while this page is open."
    }

    Rectangle {
        width: parent.width
        height: barCol.implicitHeight + 32
        radius: M3.rM
        color: M3.surfaceC

        Column {
            id: barCol
            x: 18
            y: 16
            width: parent.width - 36
            spacing: 10

            Row {
                width: parent.width
                spacing: 8
                T {
                    text: page.cardBusy < 0 ? "Card: —" : "Card: " + page.cardBusy + "% busy"
                    font.pixelSize: 14
                    font.weight: Font.Medium
                }
                T {
                    text: page.aetherGpu < 0 ? "" : "· Aether holds " + page.aetherGpu + "% of it"
                    font.pixelSize: 13
                    color: page.tight ? M3.error : M3.inkDim
                    anchors.verticalCenter: parent.verticalCenter
                }
            }

            Rectangle {
                id: track
                width: parent.width
                height: 10
                radius: 5
                color: M3.alpha(M3.ink, 0.1)

                Rectangle {
                    id: fill
                    width: (page.cardBusy > 0 && page.aetherGpu > 0)
                        ? Math.min(parent.width, Math.max(5, parent.width * Math.min(1, page.aetherGpu / page.cardBusy)))
                        : 0
                    height: parent.height
                    radius: 5
                    color: page.tight ? M3.error : M3.primary
                    Behavior on width { NumberAnimation { duration: 400; easing.type: Easing.OutCubic } }
                    Behavior on color { ColorAnimation { duration: 220 } }
                }
            }

            Row {
                width: parent.width
                spacing: 16

                Row {
                    spacing: 6
                    Rectangle { width: 8; height: 8; radius: 4; color: page.tight ? M3.error : M3.primary; anchors.verticalCenter: parent.verticalCenter }
                    T { text: "Aether " + page.pc(page.aetherGpu); font.pixelSize: 12; color: M3.ink; anchors.verticalCenter: parent.verticalCenter }
                }
                Row {
                    spacing: 6
                    Rectangle { width: 8; height: 8; radius: 4; color: M3.alpha(M3.ink, 0.22); anchors.verticalCenter: parent.verticalCenter }
                    T {
                        text: page.cost.topName.length > 0
                            ? page.cost.topName + " " + page.pc(page.cost.topGpuPct)
                            : (page.otherGpu < 0 ? "everything else —" : "everything else " + page.otherGpu + "%")
                        font.pixelSize: 12
                        color: M3.inkDim
                        anchors.verticalCenter: parent.verticalCenter
                    }
                }
                T {
                    text: "VRAM " + page.mb(page.cost.aetherVramMB)
                    font.pixelSize: 12
                    color: M3.inkDim
                    anchors.verticalCenter: parent.verticalCenter
                }
            }
        }
    }

    Rectangle {
        width: parent.width
        height: procCol.implicitHeight + 28
        radius: M3.rM
        color: M3.surfaceC

        Column {
            id: procCol
            x: 18
            y: 14
            width: parent.width - 36
            spacing: 0

            Repeater {
                model: [
                    { name: page.cost.helperCount > 0 ? "Caelestia shell + " + page.cost.helperCount + (page.cost.helperCount === 1 ? " helper" : " helpers") : "Caelestia shell", ram: page.cost.shellRamMB, cpu: page.cost.shellCpuPct, gpu: page.cost.shellGpuPct, vram: page.cost.vramShellMB, strong: false },
                    { name: "AetherWM", ram: page.cost.wmRamMB, cpu: page.cost.wmCpuPct, gpu: page.cost.wmGpuPct, vram: page.cost.vramWmMB, strong: false },
                    { name: "Aether together", ram: page.cost.aetherRamMB, cpu: page.cost.aetherCpuPct, gpu: page.aetherGpu, vram: page.cost.aetherVramMB, strong: true },
                    { name: "Whole machine", ram: page.cost.memPct, cpu: -1, gpu: page.cardBusy, vram: page.cost.vramMB, strong: false }
                ]

                Item {
                    id: prow
                    required property var modelData
                    width: procCol.width
                    height: 30
                    T {
                        text: prow.modelData.name
                        font.pixelSize: 13
                        font.weight: prow.modelData.strong ? Font.DemiBold : Font.Normal
                        color: prow.modelData.strong ? M3.ink : M3.inkDim
                        anchors.verticalCenter: parent.verticalCenter
                    }
                    T {
                        text: page.procText(prow.modelData)
                        font.pixelSize: 12
                        color: prow.modelData.strong ? M3.primary : M3.inkDim
                        horizontalAlignment: Text.AlignRight
                        anchors.right: parent.right
                        anchors.verticalCenter: parent.verticalCenter
                    }
                }
            }
        }
    }

    // ---------------------------------------------------------------- where it goes, and the switch for each
    SectionTitle {
        text: "Where the GPU time goes"
        sub: "Rough split of Aether's own GPU time from what is switched on — about right for comparing the switches, not a counter per feature. Turn one off here and the number above it drops."
    }

    Rectangle {
        width: parent.width
        height: featCol.implicitHeight + 16
        radius: M3.rM
        color: M3.surfaceC

        Column {
            id: featCol
            x: 18
            y: 8
            width: parent.width - 36
            spacing: 0

            Repeater {
                model: page.features

                Item {
                    id: frow
                    required property var modelData
                    readonly property int sharePct: page.share(frow.modelData)
                    width: featCol.width
                    height: 62

                    Column {
                        id: ftext
                        anchors.left: parent.left
                        anchors.verticalCenter: parent.verticalCenter
                        width: frow.width - 230
                        spacing: 3
                        T {
                            text: frow.modelData.name
                            font.pixelSize: 14
                            font.weight: Font.Medium
                            elide: Text.ElideRight
                            width: parent.width
                        }
                        T {
                            text: frow.modelData.desc
                            kind: "reading"
                            font.pixelSize: 12
                            color: M3.inkDim
                            elide: Text.ElideRight
                            width: parent.width
                        }
                        Rectangle {
                            visible: frow.modelData.on
                            width: Math.max(2, parent.width * frow.sharePct / 100)
                            height: 3
                            radius: 2
                            color: M3.primary
                            Behavior on width { NumberAnimation { duration: 320; easing.type: Easing.OutCubic } }
                        }
                    }

                    T {
                        id: fshare
                        text: frow.modelData.on ? ("about " + frow.sharePct + "%" + (page.gpuOf(frow.modelData).length > 0 ? "  ·  " + page.gpuOf(frow.modelData) : "")) : "off"
                        font.pixelSize: 12
                        color: frow.modelData.on ? M3.ink : M3.inkDim
                        horizontalAlignment: Text.AlignRight
                        anchors.right: ftog.left
                        anchors.rightMargin: 14
                        anchors.verticalCenter: parent.verticalCenter
                    }

                    Tog {
                        id: ftog
                        checked: frow.modelData.on
                        anchors.right: parent.right
                        anchors.verticalCenter: parent.verticalCenter
                        onToggled: function (v) { page.setFeature(frow.modelData.id, v) }
                    }
                }
            }

            Item {
                width: featCol.width
                height: 40

                Column {
                    anchors.left: parent.left
                    anchors.verticalCenter: parent.verticalCenter
                    spacing: 2
                    T { text: "Everything else in the shell"; font.pixelSize: 13; color: M3.inkDim }
                    T { text: "Bar, widgets, wallpaper, this window"; kind: "reading"; font.pixelSize: 11; color: M3.inkDim }
                }
                T {
                    text: "about " + page.baseShare() + "%"
                    font.pixelSize: 12
                    color: M3.inkDim
                    horizontalAlignment: Text.AlignRight
                    anchors.right: parent.right
                    anchors.verticalCenter: parent.verticalCenter
                }
            }
        }
    }

    // ---------------------------------------------------------------- the point: a game needs the card
    SectionTitle {
        text: "Before you launch a game"
        sub: "Aether keeps drawing the bar, the panels and the animation over the game. On a card with no headroom that is how a session ends in a stutter or a black screen."
    }

    Rectangle {
        width: parent.width
        height: tightCol.implicitHeight + 28
        radius: M3.rM
        color: M3.alpha(M3.error, 0.14)
        border.width: 1
        border.color: M3.alpha(M3.error, 0.45)
        visible: page.tight

        Column {
            id: tightCol
            x: 18
            y: 14
            width: parent.width - 36
            spacing: 6
            T {
                text: "The card is loaded and Aether is part of the load"
                font.pixelSize: 14
                font.weight: Font.Medium
                color: M3.ink
            }
            T {
                width: parent.width
                wrapMode: Text.WordWrap
                font.pixelSize: 12
                color: M3.inkDim
                text: "Aether holds " + page.pc(page.aetherGpu) + " of the " + page.pc(page.cardBusy) + " busy"
                    + (page.cost.topName.length > 0 ? ", " + page.cost.topName + " has " + page.pc(page.cost.topGpuPct) : "")
                    + ". Lower it below, or use the button, before the game needs the whole card."
            }
        }
    }

    Row {
        spacing: 10
        Btn {
            text: "Give the card to the game"
            sym: "bolt"
            primary: true
            onClicked: page.dropEverything()
        }
        Btn {
            text: "Re-apply animation mode"
            sym: "play_arrow"
            variant: "outlined"
            onClicked: Cae.Perf.apply(Prefs.perfMode)
        }
    }

    T {
        width: parent.width
        text: Cae.Perf.busy ? "Working…" : (Cae.Perf.last.length > 0 ? Cae.Perf.last : "aetherwmc: nothing sent yet")
        font.pixelSize: 12
        color: M3.inkDim
        wrapMode: Text.WordWrap
    }

    SectionTitle {
        text: "Animation mode (AetherWM)"
        sub: "Balanced drops the window-move animation, Aggressive drops every animation and takes this panel's effects with it."
    }

    SegRow {
        label: "Mode"
        options: [{ value: "off", label: "Off" }, { value: "balanced", label: "Balanced" }, { value: "aggressive", label: "Aggressive" }]
        current: Prefs.perfMode
        onChosen: function (v) {
            Prefs.setPerfMode(v);
            Cae.Perf.apply(v);
            if (v === "aggressive") {
                Prefs.setGlass(false);
                Prefs.setStars(false);
                Prefs.setReduceMotion(true);
            } else if (v === "balanced") {
                Prefs.setStars(false);
                Prefs.setReduceMotion(true);
            } else {
                Prefs.setReduceMotion(false);
                Prefs.setStars(true);
            }
        }
    }

    // ---------------------------------------------------------------- the hard floor
    SectionTitle {
        text: "The floor"
        sub: "Every switch above still leaves a desktop running: Qt plus the QML scene are 100-150 MB before anything is drawn, and this window adds hundreds more while it is open. 50 MB is below that, so getting there means parking the desktop, not trimming it."
    }

    Rectangle {
        width: parent.width
        height: floorCol.implicitHeight + 28
        radius: M3.rM
        color: M3.surfaceC

        Column {
            id: floorCol
            x: 18
            y: 14
            width: parent.width - 36
            spacing: 4

            Repeater {
                model: [
                    { name: "Shell, this window closed", v: "100–150 MB  ·  ~1% CPU  ·  ~0% GPU", alt: false },
                    { name: "Shell, this window open (now)", v: page.mb(page.cost.shellRamMB) + "  ·  " + page.pc(page.cost.shellCpuPct) + " CPU  ·  " + page.pc(page.cost.shellGpuPct) + " GPU", alt: false },
                    { name: "Parked, AetherWM only", v: "27 MB  ·  ~0% CPU  ·  ~0% GPU", alt: true }
                ]

                Item {
                    id: f2
                    required property var modelData
                    width: floorCol.width
                    height: 24
                    T {
                        text: f2.modelData.name
                        font.pixelSize: 13
                        color: f2.modelData.alt ? M3.primary : M3.inkDim
                        anchors.verticalCenter: parent.verticalCenter
                    }
                    T {
                        text: f2.modelData.v
                        font.pixelSize: 12
                        font.weight: f2.modelData.alt ? Font.Medium : Font.Normal
                        color: f2.modelData.alt ? M3.primary : M3.inkDim
                        horizontalAlignment: Text.AlignRight
                        anchors.right: parent.right
                        anchors.verticalCenter: parent.verticalCenter
                    }
                }
            }

            T {
                width: parent.width
                wrapMode: Text.WordWrap
                font.pixelSize: 12
                color: M3.inkDim
                text: "Parked keeps AetherWM running, so windows still tile and move; the bar, the panels and Aether's hotkeys stop with the shell."
            }
        }
    }

    SegRow {
        label: "Come back in"
        options: [{ value: "1", label: "1 h" }, { value: "2", label: "2 h" }, { value: "4", label: "4 h" }]
        current: String(page.parkHours)
        onChosen: function (v) { page.parkHours = Number(v) }
    }

    Row {
        spacing: 10
        Btn {
            text: page.parkArmed ? "Confirm: park for " + page.parkHours + " h" : "Park Aether"
            sym: page.parkArmed ? "warning" : "bedtime"
            variant: page.parkArmed ? "danger" : "filled"
            onClicked: {
                if (!page.parkArmed) {
                    page.parkArmed = true;
                    disarm.restart();
                    return;
                }
                page.parkArmed = false;
                disarm.stop();
                Cae.Perf.park(page.parkHours);
            }
        }
        Btn {
            visible: page.parkArmed
            text: "Cancel"
            variant: "text"
            onClicked: { page.parkArmed = false; disarm.stop(); }
        }
    }
    Timer {
        id: disarm
        interval: 5000
        onTriggered: page.parkArmed = false
    }

    T {
        width: parent.width
        wrapMode: Text.WordWrap
        font.pixelSize: 12
        color: M3.inkDim
        text: "A one-shot scheduled task (AetherRestore) starts the shell again at the chosen time — it is created before anything is stopped, and if it cannot be created nothing is stopped. Until that task fires there is no bar, no panels and no hotkey that can bring the desktop back, which is why the button asks twice."
    }

    SectionTitle {
        text: "Or a smaller shell"
        sub: "Everything above trims this shell, and it still draws the bar, the panels, the stars and every page of this window. Aether Lite is a separate Quickshell config — the wallpaper and one 30 px taskbar — that draws none of it. Measured idle with the same 60 s window: this shell about 535 MB / 4% CPU / 8% GPU, Lite 236 MB / ~0.1% CPU / 0% GPU. Lite has no settings window and none of Aether's global hotkeys; windows keep tiling."
    }

    Row {
        spacing: 10
        Btn {
            text: "Switch to Aether Lite"
            sym: "speed"
            variant: "outlined"
            onClicked: Cae.Perf.switchToLite()
        }
    }

    T {
        width: parent.width
        wrapMode: Text.WordWrap
        font.pixelSize: 12
        color: M3.inkDim
        text: "The desktop restarts on Lite and this window closes with it. Lite's taskbar has an Aether button that starts this shell again (from a terminal: Caelestia.exe --config aether)."
    }
}
