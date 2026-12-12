pragma ComponentBehavior: Bound
// Aether Settings > Windows: the parts of the Windows Settings app you use every day, in Aether's panel.
// section: sound | display | motion | personal | power | input | more
//  - sound: the shell's audio service (the same one the volume pop-up uses)
//  - display: the engine's Displays (resolution, refresh, scale, HDR, main display; changes ask to be kept),
//    the shell's brightness, Aether's night light (WinSettings.distroNightLight)
//  - power: the engine's IdlePower (screen off / sleep timers) and powercfg plans
//  - motion, personal, input, power plans: winsys.ps1, in its own process (the settings broadcast waits on other
//    apps, which must never block the shell)
// Everything else opens the matching page of Windows' own Settings app ("More").
import QtQuick
import QtQuick.Effects
import Quickshell
import Quickshell.Io
import Quickshell.Widgets
import Quickshell.Services.Pipewire
import Quickshell.Windows as Win
import Caelestia.Config
import qs.services as Cae

PageScroll {
    id: page
    property string section: "sound"
    property var win: null

    // ---------------- winsys.ps1 ----------------
    readonly property bool usesHelper: ["motion", "personal", "power", "input"].indexOf(section) >= 0
    readonly property string script: Quickshell.shellPath("modules/aethersettings/winsys.ps1")
    property var sys: ({})
    property bool loadedSys: false
    property string sysError: ""
    property var queue: []

    function run(args) {
        queue.push(args);
        if (!proc.running)
            next();
    }
    function next() {
        if (!queue.length)
            return;
        proc.command = ["powershell.exe", "-NoProfile", "-NonInteractive", "-WindowStyle", "Hidden", "-ExecutionPolicy", "Bypass", "-File", page.script].concat(queue.shift());
        proc.running = true;
    }
    function setSys(key, value) {
        const s = Object.assign({}, page.sys);
        s[key] = value;
        page.sys = s;   // shows at once; the helper's answer confirms it
        run(["-Action", "set", "-Key", key, "-Value", String(value)]);
    }
    // Settings app page, or its classic panel where the Settings app can't start (winsys.ps1 "open")
    function openWin(uri) {
        page.sysError = "";
        run(["-Action", "open", "-Key", uri]);
    }

    Process {
        id: proc
        stdout: StdioCollector {
            onStreamFinished: {
                const line = String(this.text || "").trim().split(/\r?\n/).pop();
                try {
                    const j = JSON.parse(line);
                    if (j.ok && j.opened !== undefined) {
                        page.sysError = "";
                    } else if (j.ok) {
                        if (!page.queue.length)
                            page.sys = j;   // a newer change is still queued: keep showing it
                        page.loadedSys = true;
                        page.sysError = "";
                    } else {
                        page.sysError = j.error || "Windows did not take the change";
                    }
                } catch (e) {
                    page.sysError = "The Windows helper did not answer";
                }
            }
        }
        onExited: page.next()
    }
    Component.onCompleted: {
        if (usesHelper)
            run(["-Action", "get"]);
        picDebounce.start();
        if (section === "input")
            listKeyProfiles();
    }

    function msLabel(v) { return v === 0 ? "Never" : v < 60 ? v + " min" : (v / 60) + " h"; }
    readonly property var timeouts: [{ value: "1", label: "1 min" }, { value: "5", label: "5 min" }, { value: "10", label: "10 min" }, { value: "15", label: "15 min" }, { value: "30", label: "30 min" }, { value: "60", label: "1 h" }, { value: "0", label: "Never" }]

    // ---------------- device pictures (devpics.ps1, its own process: a download never holds up a setting) ----------------
    // label -> photo path; a device without one (built-in, virtual, not on Wikimedia Commons) shows its Linux icon
    property var pics: ({})
    property var picAsked: ({})
    property bool picAgain: false
    function devLabel(n) { return n ? (n.description || n.name || "") : ""; }

    // Key sounds: the user's profiles first (a same-named one replaces the shipped one), then the shipped eleven
    readonly property string keyUserDir: (Quickshell.env("LOCALAPPDATA") || "").replace(/\\/g, "/") + "/Aether/ryoku/keysounds"
    readonly property string keyShipDir: Cae.WinSettings.packageDir ? Cae.WinSettings.packageDir + "/ryoku/share/keysounds" : ""
    readonly property bool keyEngine: !!Cae.WinSettings.packageDir
        && Win.FsUtils.classify(Cae.WinSettings.packageDir + "/ryoku/bin/ryoku-keysounds.exe") === "file"
    property var keyProfiles: []
    function listKeyProfiles() {
        const out = [], seen = {};
        [keyUserDir, keyShipDir].forEach(d => {
            if (!d)
                return;
            (Win.FsUtils.listDetailed(d, false) ?? []).filter(e => e.isDir).forEach(e => {
                if (seen[e.name])
                    return;
                seen[e.name] = true;
                const name = e.name.split(/[-_ ]+/).map(w => /^(mx|nk)$/i.test(w) ? w.toUpperCase() : w.charAt(0).toUpperCase() + w.slice(1)).join(" ");
                out.push({ id: e.name, name: name });
            });
        });
        keyProfiles = out;
    }
    onSectionChanged: if (section === "input") listKeyProfiles()
    function devIcon(label, input) {
        const l = label.toLowerCase();
        const f = /headset|hands-free/.test(l) ? "audio-headset" : input ? "audio-input-microphone"
            : /headphone|earphone|earbud|buds|airpods/.test(l) ? "audio-headphones" : "audio-speakers";
        return Quickshell.shellPath("assets/devices/" + f + "-symbolic.svg");
    }
    function utf8b64(s) {
        return Qt.btoa(encodeURIComponent(s).replace(/%([0-9A-F]{2})/g, (m, h) => String.fromCharCode(parseInt(h, 16))));
    }
    function askPics() {
        if (page.section !== "sound" || !Prefs.devicePhotos)
            return;
        if (picProc.running) {
            page.picAgain = true;
            return;
        }
        const want = [];
        const lists = [Cae.Audio.sinks, Cae.Audio.sources];   // list<PwNode>: walked by index, not Array methods
        for (let k = 0; k < lists.length; k++) {
            const ls = lists[k];
            for (let i = 0; ls && i < ls.length; i++) {
                const l = devLabel(ls[i]);
                if (l && !page.picAsked[l] && want.indexOf(l) < 0)
                    want.push(l);
            }
        }
        if (!want.length)
            return;
        const a = Object.assign({}, page.picAsked);
        for (let i = 0; i < want.length; i++)
            a[want[i]] = true;
        page.picAsked = a;
        picProc.command = ["powershell.exe", "-NoProfile", "-NonInteractive", "-WindowStyle", "Hidden", "-ExecutionPolicy", "Bypass", "-File",
            Quickshell.shellPath("modules/aethersettings/devpics.ps1"), "-Names", utf8b64(JSON.stringify(want))];
        picProc.running = true;
    }
    Timer {
        id: picDebounce
        interval: 400
        onTriggered: page.askPics()
    }
    Connections {
        target: Cae.Audio
        function onSinksChanged() { picDebounce.restart(); }
        function onSourcesChanged() { picDebounce.restart(); }
    }
    Connections {
        target: Prefs
        function onDevicePhotosChanged() { picDebounce.restart(); }
    }
    Process {
        id: picProc
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    const j = JSON.parse(String(this.text || "").trim().split(/\r?\n/).pop());
                    if (j.ok && j.pics) {
                        const p = Object.assign({}, page.pics);
                        for (const k in j.pics)
                            if (j.pics[k])
                                p[k] = j.pics[k];
                        page.pics = p;
                    }
                } catch (e) {}
            }
        }
        onExited: if (page.picAgain) {
            page.picAgain = false;
            page.askPics();
        }
    }

    // A speaker/mic row: its photo (or Linux icon) on the left, the switch on the right
    component DeviceRow: SettingRow {
        id: dr
        property string pic: ""
        property url icon
        property bool checked: false
        signal toggled(bool value)
        reserved: 96
        lead: 54

        Rectangle {
            id: tile
            x: 12
            anchors.verticalCenter: parent.verticalCenter
            width: 46
            height: 46
            radius: 12
            color: photo.status === Image.Ready ? "#ffffff" : M3.secondaryContainer
            Behavior on color { ColorAnimation { duration: 200 } }

            ClippingRectangle {
                anchors.fill: parent
                radius: tile.radius
                color: "transparent"
                Image {
                    id: photo
                    anchors.fill: parent
                    source: dr.pic.length && Prefs.devicePhotos ? "file:///" + dr.pic : ""
                    fillMode: Image.PreserveAspectCrop
                    sourceSize: Qt.size(128, 128)
                    asynchronous: true
                    smooth: true
                    mipmap: true
                    opacity: status === Image.Ready ? 1 : 0
                    Behavior on opacity { NumberAnimation { duration: 260 } }
                }
            }
            Image {
                anchors.centerIn: parent
                width: 24
                height: 24
                sourceSize: Qt.size(48, 48)
                source: dr.icon
                visible: photo.status !== Image.Ready
                layer.enabled: true
                layer.effect: MultiEffect {
                    brightness: 1
                    colorization: 1
                    colorizationColor: M3.inkSecondaryC
                }
            }
        }
        Tog {
            anchors.right: parent.right
            anchors.rightMargin: 16
            anchors.verticalCenter: parent.verticalCenter
            checked: dr.checked
            onToggled: function(v) { dr.toggled(v) }
        }
    }

    T {
        visible: page.sysError.length > 0
        width: parent.width
        text: page.sysError
        color: M3.error
        font.pixelSize: 12
        wrapMode: Text.WordWrap
    }
    T {
        visible: page.usesHelper && !page.loadedSys && !page.sysError.length
        text: "Reading your Windows settings..."
        color: M3.inkDim
        font.pixelSize: 13
    }

    // ================= Sound =================
    Column {
        visible: page.section === "sound"
        width: parent.width
        spacing: 8

        SectionTitle { text: "Output"; sub: Cae.Audio.sink ? (Cae.Audio.sink.description || Cae.Audio.sink.name) : "No speakers or headphones found" }
        SliderRow {
            label: "Volume"
            from: 0; to: 100; step: 1; unit: "%"
            value: Math.round(Cae.Audio.volume * 100)
            onCommitted: v => Cae.Audio.setVolume(v / 100)
        }
        ToggleRow {
            label: "Mute"
            checked: Cae.Audio.muted
            onToggled: v => Cae.Audio.setStreamMuted(Cae.Audio.sink, v)
        }
        Repeater {
            model: Cae.Audio.sinks
            DeviceRow {
                required property PwNode modelData
                label: page.devLabel(modelData)
                pic: page.pics[label] || ""
                icon: page.devIcon(label, false)
                desc: Cae.Audio.sink === modelData ? "Playing here" : "Click to play sound here"
                checked: Cae.Audio.sink === modelData
                onToggled: v => { if (v) Cae.Audio.setAudioSink(modelData); }
            }
        }

        SectionTitle { text: "Input"; sub: Cae.Audio.source ? (Cae.Audio.source.description || Cae.Audio.source.name) : "No microphone found" }
        SliderRow {
            label: "Microphone volume"
            from: 0; to: 100; step: 1; unit: "%"
            value: Math.round(Cae.Audio.sourceVolume * 100)
            onCommitted: v => Cae.Audio.setSourceVolume(v / 100)
        }
        ToggleRow {
            label: "Mute microphone"
            checked: Cae.Audio.sourceMuted
            onToggled: v => Cae.Audio.setStreamMuted(Cae.Audio.source, v)
        }
        Repeater {
            model: Cae.Audio.sources
            DeviceRow {
                required property PwNode modelData
                label: page.devLabel(modelData)
                pic: page.pics[label] || ""
                icon: page.devIcon(label, true)
                desc: Cae.Audio.source === modelData ? "Listening here" : "Click to use this microphone"
                checked: Cae.Audio.source === modelData
                onToggled: v => { if (v) Cae.Audio.setAudioSource(modelData); }
            }
        }
        ToggleRow {
            label: "Device photos"
            desc: "Looks up a photo of your headset or mic on Wikimedia Commons; off shows icons only"
            checked: Prefs.devicePhotos
            onToggled: v => Prefs.setDevicePhotos(v)
        }

        SectionTitle { text: "Volume mixer"; sub: Cae.Audio.streams.length ? "Apps playing sound right now" : "No app is playing sound right now" }
        Repeater {
            model: Cae.Audio.streams
            SliderRow {
                required property PwNode modelData
                label: Cae.Audio.getStreamName(modelData)
                from: 0; to: 100; step: 1; unit: "%"
                value: Math.round(Cae.Audio.getStreamVolume(modelData) * 100)
                onCommitted: v => Cae.Audio.setStreamVolume(modelData, v / 100)
            }
        }

        SectionTitle { text: "More sound settings" }
        ActionRow {
            label: "Sound devices, formats, enhancements"
            desc: "Windows' Settings > Sound (or its Sound control panel)"
            Btn { text: "Open"; sym: "open_in_new"; variant: "outlined"; onClicked: page.openWin("ms-settings:sound") }
        }
    }

    // ================= Display =================
    Column {
        visible: page.section === "display"
        width: parent.width
        spacing: 8

        // Windows-style "keep these settings?" after a resolution / refresh / scale change
        Rectangle {
            visible: Win.Displays.pendingConfirmation
            width: parent.width
            height: 76
            radius: M3.rL
            color: M3.primaryContainer
            T {
                anchors.left: parent.left
                anchors.leftMargin: 20
                anchors.verticalCenter: parent.verticalCenter
                text: "Keep these display settings? Going back in " + Win.Displays.confirmSecondsLeft + " s"
                font.pixelSize: 14
                font.weight: Font.Medium
            }
            Row {
                anchors.right: parent.right
                anchors.rightMargin: 16
                anchors.verticalCenter: parent.verticalCenter
                spacing: 8
                Btn { text: "Keep"; sym: "check"; primary: true; onClicked: Win.Displays.keepChanges() }
                Btn { text: "Go back"; sym: "undo"; variant: "outlined"; onClicked: Win.Displays.revertChanges() }
            }
        }
        T {
            visible: Win.Displays.lastError.length > 0
            width: parent.width
            text: Win.Displays.lastError
            color: M3.error
            font.pixelSize: 12
            wrapMode: Text.WordWrap
        }

        SectionTitle { text: "Brightness"; visible: brRep.count > 0 }
        Repeater {
            id: brRep
            model: Cae.Brightness.monitors.filter(m => m.available)
            SliderRow {
                required property var modelData
                label: modelData.modelData ? modelData.modelData.name : "Display"
                from: 0; to: 100; step: 1; unit: "%"
                value: Math.round(modelData.brightness * 100)
                onCommitted: v => modelData.setBrightness(v / 100)
            }
        }

        SectionTitle { text: "Night light"; sub: "Warmer colours on every screen, drawn by Aether (Windows' own night light can stay off)" }
        ToggleRow {
            label: "Night light"
            checked: Cae.WinSettings.distroNightLight
            onToggled: v => Cae.WinSettings.distroNightLight = v
        }
        SliderRow {
            label: "Warmth"
            desc: "Lower is warmer"
            from: 2700; to: 6500; step: 100; unit: " K"
            value: Cae.WinSettings.distroNightTemp
            onCommitted: v => Cae.WinSettings.distroNightTemp = Math.round(v)
        }

        Repeater {
            model: Win.Displays.displays.filter(d => d.active)
            Column {
                id: dsp
                required property var modelData
                readonly property var sizes: (modelData.modes || []).slice().sort((a, b) => b.width * b.height - a.width * a.height)
                readonly property var curMode: sizes.find(m => m.width === modelData.resolutionWidth && m.height === modelData.resolutionHeight) || null
                width: parent.width
                spacing: 8

                SectionTitle {
                    text: (dsp.modelData.name || dsp.modelData.gdiName || "Display") + (dsp.modelData.primary ? " · main display" : "")
                    sub: dsp.modelData.resolutionWidth + " × " + dsp.modelData.resolutionHeight + " at " + dsp.modelData.refreshRate + " Hz" + (dsp.modelData.scaleSupported ? ", " + dsp.modelData.scale + "% scale" : "")
                }
                T { text: "Resolution"; font.pixelSize: 13; font.weight: Font.Medium }
                Flow {
                    width: parent.width
                    spacing: 6
                    Repeater {
                        model: dsp.sizes.slice(0, 12)
                        Btn {
                            required property var modelData
                            readonly property bool on: modelData.width === dsp.modelData.resolutionWidth && modelData.height === dsp.modelData.resolutionHeight
                            text: modelData.width + " × " + modelData.height
                            variant: on ? "filled" : "outlined"
                            onClicked: {
                                if (on) return;
                                const rates = (modelData.rates || []).length ? modelData.rates : [60];
                                Win.Displays.setMode(dsp.modelData.id, modelData.width, modelData.height, rates.indexOf(dsp.modelData.refreshRate) >= 0 ? dsp.modelData.refreshRate : Math.max.apply(null, rates));
                            }
                        }
                    }
                }
                SegRow {
                    visible: dsp.curMode && (dsp.curMode.rates || []).length > 1
                    label: "Refresh rate"
                    desc: "Hz"
                    options: dsp.curMode ? dsp.curMode.rates.slice().sort((a, b) => b - a).slice(0, 6).map(r => ({ value: String(r), label: r + " Hz" })) : []
                    current: String(dsp.modelData.refreshRate)
                    onChosen: v => Win.Displays.setMode(dsp.modelData.id, dsp.modelData.resolutionWidth, dsp.modelData.resolutionHeight, Number(v))
                }
                SegRow {
                    visible: dsp.modelData.scaleSupported && (dsp.modelData.scales || []).length > 1
                    label: "Scale"
                    desc: "Recommended: " + dsp.modelData.scaleRecommended + "%"
                    options: (dsp.modelData.scales || []).slice(0, 7).map(s => ({ value: String(s), label: s + "%" }))
                    current: String(dsp.modelData.scale)
                    onChosen: v => Win.Displays.setScale(dsp.modelData.id, Number(v))
                }
                ToggleRow {
                    visible: dsp.modelData.hdrSupported
                    label: "HDR"
                    desc: "Brighter, more vivid pictures in apps and games that support it"
                    checked: dsp.modelData.hdrEnabled
                    onToggled: v => Win.Displays.setHdrEnabled(dsp.modelData.id, v)
                }
                ActionRow {
                    visible: !dsp.modelData.primary
                    label: "Main display"
                    desc: "Where new windows, the taskbar tray and Aether's pop-ups go"
                    Btn { text: "Make this my main display"; variant: "outlined"; onClicked: Win.Displays.setPrimary(dsp.modelData.id) }
                }
            }
        }

        SectionTitle { text: "More display settings" }
        ActionRow {
            label: "Arrange, rotate, colour profiles, graphics"
            desc: "Windows' Settings > Display"
            Btn { text: "Settings"; sym: "open_in_new"; variant: "outlined"; onClicked: page.openWin("ms-settings:display") }
        }
    }

    // ================= Animations & effects =================
    Column {
        visible: page.section === "motion" && page.loadedSys
        width: parent.width
        spacing: 8

        SectionTitle { text: "Windows"; sub: "The same switches as Settings > Accessibility > Visual effects" }
        ToggleRow {
            label: "Animation effects"
            desc: "Windows' own animations: opening, closing, minimising, menus"
            checked: !!page.sys.animations
            onToggled: v => page.setSys("animations", v)
        }
        ToggleRow {
            label: "Transparency effects"
            desc: "See-through Start, taskbar and app backgrounds"
            checked: !!page.sys.transparency
            onToggled: v => page.setSys("transparency", v)
        }

        SectionTitle { text: "Tiled windows"; sub: "AetherWM's animations, from the animations block of your hyprland.conf"; visible: page.sys.wmAnimations !== null && page.sys.wmAnimations !== undefined }
        ToggleRow {
            visible: page.sys.wmAnimations !== null && page.sys.wmAnimations !== undefined
            label: "Window animations"
            desc: "Windows slide in, out and between tiles (saved in hyprland.conf, applied now)"
            checked: !!page.sys.wmAnimations
            onToggled: v => {
                page.setSys("wmAnimations", v);
                try { Cae.Hypr.extras.applyOptions({ "animations:enabled": v ? 1 : 0 }); } catch (e) {}
            }
        }

        SectionTitle { text: "Aether"; sub: "Aether's own panels" }
        SliderRow {
            label: "Panel animation length"
            desc: "Caelestia's bar, launcher and drawers: 100% is normal, 0% turns them off"
            from: 0; to: 300; step: 10; unit: "%"
            value: Math.round((GlobalConfig.appearance.anim.durations.scale ?? 1) * 100)
            onCommitted: v => GlobalConfig.appearance.anim.durations.scale = v / 100
        }
        SliderRow {
            label: "This settings window's speed"
            desc: "1× is normal, higher is faster"
            from: 0.5; to: 2; step: 0.05; decimals: 2; unit: "×"
            value: Prefs.motionSpeed
            onCommitted: v => Prefs.setMotionSpeed(v)
        }
        ToggleRow {
            label: "Reduce motion in this window"
            desc: "No stars, background video or page transitions"
            checked: Prefs.reduceMotion
            onToggled: v => Prefs.setReduceMotion(v)
        }
    }

    // ================= Personalisation =================
    Column {
        visible: page.section === "personal" && page.loadedSys
        width: parent.width
        spacing: 8

        SectionTitle { text: "Light or dark"; sub: "Settings > Personalization > Colors" }
        SegRow {
            label: "Apps"
            desc: "File Explorer, Settings and apps that follow Windows"
            options: [{ value: "light", label: "Light" }, { value: "dark", label: "Dark" }]
            current: page.sys.appsLight ? "light" : "dark"
            onChosen: v => page.setSys("appsLight", v === "light")
        }
        SegRow {
            label: "Windows"
            desc: "Start, the taskbar, the Action centre"
            options: [{ value: "light", label: "Light" }, { value: "dark", label: "Dark" }]
            current: page.sys.systemLight ? "light" : "dark"
            onChosen: v => page.setSys("systemLight", v === "light")
        }
        ToggleRow {
            label: "Transparency effects"
            desc: "See-through Start, taskbar and app backgrounds"
            checked: !!page.sys.transparency
            onToggled: v => page.setSys("transparency", v)
        }
        ToggleRow {
            label: "Accent colour on title bars"
            desc: "Window title bars and borders take Windows' accent colour"
            checked: !!page.sys.accentTitlebars
            onToggled: v => page.setSys("accentTitlebars", v)
        }

        SectionTitle { text: "Wallpaper and colours" }
        ActionRow {
            label: "Wallpaper"
            desc: "Aether draws your wallpaper and takes its colours from it"
            Btn { text: "Open"; sym: "wallpaper"; variant: "outlined"; onClicked: if (page.win) page.win.goTab("wallpaper") }
        }
        ActionRow {
            label: "Fonts, themes, cursors, Start"
            desc: "Windows' Settings > Personalization"
            Btn { text: "Settings"; sym: "open_in_new"; variant: "outlined"; onClicked: page.openWin("ms-settings:personalization") }
        }
    }

    // ================= Palette bridge (Personalisation; daemons/RyokuPalette.qml runs it) =================
    Column {
        id: bridgeCol
        visible: page.section === "personal"
        width: parent.width
        spacing: 8

        readonly property string addons: Cae.WinSettings.packageDir ? Cae.WinSettings.packageDir + "/ryoku/share/palette-bridge" : ""

        SectionTitle { text: "Colours in your apps"; sub: "Ryoku's palette bridge" }
        ToggleRow {
            label: "Share the wallpaper colours with apps"
            desc: "Zen Browser and Spotify (Spicetify) recolour live from http://127.0.0.1:47616 once their add-on is installed"
            checked: Cae.WinSettings.paletteBridge
            onToggled: v => Cae.WinSettings.paletteBridge = v
        }
        ActionRow {
            visible: Cae.WinSettings.paletteBridge && bridgeCol.addons !== ""
            label: "App add-ons"
            desc: "Zen: open ryoku-zen-palette-1.0.3.xpi from about:addons > Install Add-on From File. Spotify: add ryoku-wallpaper-colors.js as a Spicetify extension"
            Btn { text: "Open folder"; sym: "folder_open"; variant: "outlined"; onClicked: Qt.openUrlExternally("file:///" + bridgeCol.addons) }
        }
    }

    // ================= Power =================
    Column {
        visible: page.section === "power"
        width: parent.width
        spacing: 8

        SectionTitle { text: "Screen and sleep"; sub: Win.IdlePower.lastWriteOk ? "" : "Windows did not take the last change" }
        SegRow {
            label: Win.IdlePower.hasBattery ? "Turn off the screen (plugged in)" : "Turn off the screen after"
            options: page.timeouts
            current: String(Win.IdlePower.screenOffAcMinutes)
            onChosen: v => Win.IdlePower.screenOffAcMinutes = Number(v)
        }
        SegRow {
            label: Win.IdlePower.hasBattery ? "Sleep (plugged in)" : "Sleep after"
            options: page.timeouts
            current: String(Win.IdlePower.sleepAcMinutes)
            onChosen: v => Win.IdlePower.sleepAcMinutes = Number(v)
        }
        SegRow {
            visible: Win.IdlePower.hasBattery
            label: "Turn off the screen (on battery)"
            options: page.timeouts
            current: String(Win.IdlePower.screenOffDcMinutes)
            onChosen: v => Win.IdlePower.screenOffDcMinutes = Number(v)
        }
        SegRow {
            visible: Win.IdlePower.hasBattery
            label: "Sleep (on battery)"
            options: page.timeouts
            current: String(Win.IdlePower.sleepDcMinutes)
            onChosen: v => Win.IdlePower.sleepDcMinutes = Number(v)
        }

        SectionTitle { text: "Power plan"; sub: "Which plan Windows runs (powercfg)"; visible: page.loadedSys }
        Repeater {
            model: page.loadedSys ? (page.sys.plans || []) : []
            ToggleRow {
                required property var modelData
                label: modelData.name
                desc: page.sys.activePlan === modelData.guid ? "In use" : ""
                checked: page.sys.activePlan === modelData.guid
                onToggled: v => { if (v) page.setSys("activePlan", modelData.guid); }
            }
        }

        SectionTitle { text: "More power settings" }
        ActionRow {
            label: "Power buttons, lid, battery saver"
            desc: "Windows' Settings > Power (or Power Options)"
            Btn { text: "Open"; sym: "open_in_new"; variant: "outlined"; onClicked: page.openWin("ms-settings:powersleep") }
        }
    }

    // ================= Mouse & keyboard =================
    Column {
        visible: page.section === "input" && page.loadedSys
        width: parent.width
        spacing: 8

        SectionTitle { text: "Mouse"; sub: "Settings > Bluetooth & devices > Mouse" }
        SliderRow {
            label: "Pointer speed"
            from: 1; to: 20; step: 1
            value: page.sys.mouseSpeed || 10
            onCommitted: v => page.setSys("mouseSpeed", Math.round(v))
        }
        ToggleRow {
            label: "Enhance pointer precision"
            desc: "Mouse acceleration: off is what most players want"
            checked: !!page.sys.precision
            onToggled: v => page.setSys("precision", v)
        }
        SegRow {
            label: "Primary mouse button"
            options: [{ value: "left", label: "Left" }, { value: "right", label: "Right" }]
            current: page.sys.swapButtons ? "right" : "left"
            onChosen: v => page.setSys("swapButtons", v === "right")
        }
        SliderRow {
            label: "Lines to scroll at a time"
            from: 1; to: 20; step: 1
            value: page.sys.wheelLines > 0 && page.sys.wheelLines <= 100 ? page.sys.wheelLines : 3
            onCommitted: v => page.setSys("wheelLines", Math.round(v))
        }

        SectionTitle { text: "Keyboard"; sub: "When a held key starts repeating, and how fast" }
        SliderRow {
            label: "Repeat delay"
            desc: "Shorter starts repeating sooner"
            from: 250; to: 1000; step: 250; unit: " ms"
            value: ((page.sys.kbDelay ?? 1) + 1) * 250
            onCommitted: v => page.setSys("kbDelay", Math.round(v / 250) - 1)
        }
        SliderRow {
            label: "Repeat rate"
            desc: "Higher repeats faster"
            from: 0; to: 31; step: 1
            value: page.sys.kbSpeed ?? 31
            onCommitted: v => page.setSys("kbSpeed", Math.round(v))
        }
        ActionRow {
            label: "Touchpad, pen, typing, languages"
            desc: "Windows' Settings"
            Btn { text: "Touchpad"; sym: "open_in_new"; variant: "outlined"; onClicked: page.openWin("ms-settings:devices-touchpad") }
            Btn { text: "Typing"; sym: "open_in_new"; variant: "outlined"; onClicked: page.openWin("ms-settings:typing") }
        }
    }

    // ================= Key sounds (Mouse & keyboard; daemons/KeySounds.qml runs the engine) =================
    Column {
        visible: page.section === "input"
        width: parent.width
        spacing: 8

        SectionTitle { text: "Key sounds"; sub: "Ryoku's switch sounds on every key press, in every app" }
        ToggleRow {
            label: "Play a sound on every key press"
            desc: Cae.WinSettings.keySounds && !page.keyEngine ? "The engine is missing from this install (ryoku/bin/ryoku-keysounds.exe)"
                : "Real switch recordings (Mechvibes). A change applies within a second"
            checked: Cae.WinSettings.keySounds
            onToggled: v => Cae.WinSettings.keySounds = v
        }
        Column {
            visible: Cae.WinSettings.keySounds
            width: parent.width
            spacing: 8
            T { text: "Sound profile"; font.pixelSize: 13; font.weight: Font.Medium; leftPadding: 4 }
            Flow {
                width: parent.width
                spacing: 8
                Repeater {
                    model: page.keyProfiles
                    Btn {
                        required property var modelData
                        readonly property bool on: (Cae.WinSettings.keySoundProfile || "cherry-mx-brown") === modelData.id
                        variant: on ? "filled" : "outlined"
                        sym: on ? "check" : "keyboard"
                        text: modelData.name
                        onClicked: Cae.WinSettings.keySoundProfile = modelData.id
                    }
                }
            }
            SliderRow {
                label: "Volume"
                from: 0; to: 100; step: 5; unit: "%"
                value: Math.round((Cae.WinSettings.keySoundVolume ?? 0.6) * 100)
                onCommitted: v => Cae.WinSettings.keySoundVolume = Math.round(v) / 100
            }
            ToggleRow {
                label: "Key release sound"
                desc: "A softer sample on the way up as well"
                checked: Cae.WinSettings.keySoundRelease
                onToggled: v => Cae.WinSettings.keySoundRelease = v
            }
            T {
                width: parent.width
                leftPadding: 4
                wrapMode: Text.Wrap
                font.pixelSize: 12
                color: M3.inkDim
                text: "Your own profile: a folder of WAV files named down-1.wav, up-1.wav, space-1.wav, enter-1.wav, backspace-1.wav... in "
                    + page.keyUserDir + ". It shows up here the next time this page opens."
            }
        }
    }

    // ================= More =================
    Column {
        visible: page.section === "more"
        width: parent.width
        spacing: 8

        SectionTitle { text: "Everything else in Windows Settings"; sub: "Opens Windows' own page when Explorer is running; with Aether as your shell, use the tabs here" }
        Repeater {
            model: [
                { label: "Bluetooth & devices", desc: "Pair headphones, controllers, printers", uri: "ms-settings:bluetooth" },
                { label: "Network & internet", desc: "Wi-Fi, Ethernet, VPN, proxy", uri: "ms-settings:network" },
                { label: "Notifications", desc: "Which apps may notify you", uri: "ms-settings:notifications" },
                { label: "Apps", desc: "Installed apps, default apps, startup apps", uri: "ms-settings:appsfeatures" },
                { label: "Default apps", desc: "Browser, music, photos, video", uri: "ms-settings:defaultapps" },
                { label: "Startup apps", desc: "What starts when you sign in", uri: "ms-settings:startupapps" },
                { label: "Accounts", desc: "Your account, sign-in options, PIN", uri: "ms-settings:signinoptions" },
                { label: "Time & language", desc: "Date, time zone, language, region", uri: "ms-settings:dateandtime" },
                { label: "Gaming", desc: "Game mode, Game Bar, captures", uri: "ms-settings:gaming-gamemode" },
                { label: "Accessibility", desc: "Text size, colour filters, narrator", uri: "ms-settings:easeofaccess" },
                { label: "Privacy & security", desc: "Camera, microphone, location", uri: "ms-settings:privacy" },
                { label: "Storage", desc: "Free up space, Storage Sense", uri: "ms-settings:storagesense" },
                { label: "Windows Update", desc: "Updates and restarts", uri: "ms-settings:windowsupdate" },
                { label: "About this PC", desc: "Name, specs, Windows version", uri: "ms-settings:about" }
            ]
            ActionRow {
                required property var modelData
                label: modelData.label
                desc: modelData.desc
                Btn { text: "Open"; sym: "open_in_new"; variant: "outlined"; onClicked: page.openWin(modelData.uri) }
            }
        }
    }
}
