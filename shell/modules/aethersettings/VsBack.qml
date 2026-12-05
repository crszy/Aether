// The select screen behind the settings pages (Prefs.vsMenu). Right: your character with its VFX art (VsChar), big; left: the
// sections on a wheel you turn like a game menu: the chosen one sits big, its neighbours curve away above and below.
// Scroll, drag, Q / E, or click one to turn it. Right: the section's title (slammed in), its tabs, and the panel the
// page sits on. The tab strip is liquid glass over the live video (VsGlass); the whole window is one too.
// One colour: the wallpaper's own (M3.vsHot), unless a fixed colour is picked. Layers drift with the mouse (px / py).
// Display font: Matcha Squishy if the user has it locally, else the bundled DynaPuff (OFL).
import QtQuick
import QtQuick.Shapes
import QtQuick.Effects
import Quickshell
import Quickshell.Io
import "catalog.js" as Cat

Item {
    id: vs

    property var win: null
    property var fx: null             // MenuFx: the local art folder (auras, bursts)
    property real leftW: 340
    property real px: 0
    property real py: 0
    property bool running: true
    // where the page panel goes (the window's pagesHolder)
    property real panelX: 0
    property real panelY: 0
    property real panelW: 0
    property real panelH: 0
    property Item backdrop: null      // the video as a texture (the window's ShaderEffectSource), for the glass

    readonly property color hot: M3.vsHot
    readonly property color ink: M3.ink
    readonly property color dim: M3.inkDim
    readonly property color base: M3.wallDeep
    readonly property color onHot: M3.inkPrimary
    readonly property int gi: win ? win.cur.groupIdx : 0
    readonly property int ti: win ? win.cur.tabIdx : 0
    readonly property int n: Cat.groups.length
    // the squishy display face: the user's own Matcha Squishy (personal-use licence, so it only ever comes from their
    // menu-art folder), else DynaPuff, which ships (OFL)
    readonly property string matchaPath: ((Quickshell.env("LOCALAPPDATA") || "") + "\\aether\\menu-art\\fonts\\MatchaSquishy.otf").split("\\").join("/")
    property bool matchaHere: false
    readonly property string display: matchaHere && matchaF.status === FontLoader.Ready ? matchaF.name
        : puffF.status === FontLoader.Ready ? puffF.name : Fonts.title
    property alias charStage: chr
    // the user's video plays behind everything (Panel page -> Background video): the layers let it through
    readonly property bool vid: Prefs.bgVideo.length > 0
    readonly property real see: vid ? 0.6 : 1
    property real clock: 0
    FrameAnimation { running: vs.running; onTriggered: vs.clock += Math.min(frameTime, 0.05) }
    FileView { path: vs.matchaPath; printErrors: false; onLoaded: vs.matchaHere = true; onLoadFailed: vs.matchaHere = false }
    FontLoader { id: matchaF; source: vs.matchaHere ? "file:///" + vs.matchaPath : "" }
    FontLoader { id: puffF; source: "../../assets/fonts/DynaPuff.ttf" }

    function url(e) { return fx && e ? fx.url(e) : "" }

    // a new character on every section or tab; the title springs in on a new section
    readonly property int idx: win ? win.curIdx : 0
    onIdxChanged: chr.changes++
    onGiChanged: {
        if (running) titleIn.restart();
        if (pick !== gi) { pick = gi; turnTo(gi); }
    }
    Component.onCompleted: { pos = gi; goal = gi; pick = gi; if (fx && fx.hasArt) fx.idxChanged(); }

    // ════════ the ring: pos follows goal with a spring; goal is unbounded so it always turns the short way ════════
    property int pick: 0              // where the ring points (commits to the window after a short pause)
    property real goal: 0
    property real pos: 0
    Behavior on pos { SpringAnimation { spring: 5; damping: 0.62; epsilon: 0.002; mass: 0.7 } }
    function wrap(i) { return ((i % n) + n) % n }
    function turnTo(i) {
        let d = wrap(i - wrap(Math.round(goal)));
        if (d > n / 2) d -= n;
        goal = Math.round(goal) + d;
        pos = goal;
    }
    function step(k) {
        pick = wrap(pick + k);
        turnTo(pick);
        commit.restart();
        Sfx.play(k > 0 ? "page-next" : "page-prev");
    }
    function choose(i) {
        pick = i;
        turnTo(i);
        commit.stop();
        if (win && i !== gi) win.go(Cat.groups[i].id, "");
    }
    Timer {
        id: commit
        interval: 240
        onTriggered: if (vs.win && vs.pick !== vs.gi) vs.win.go(Cat.groups[vs.pick].id, "")
    }

    // ════════ background: the left side a shade lighter, fading into the page side; a glow of the accent ════════
    Rectangle {
        id: side
        visible: !vs.backdrop      // over liquid glass the desktop shows as it is: no dark slab on the left
        width: vs.leftW + 70
        height: vs.height
        gradient: Gradient {
            orientation: Gradient.Horizontal
            GradientStop { position: 0; color: M3.alpha(M3.surfaceLow, vs.see) }
            GradientStop { position: 0.75; color: M3.alpha(M3.surfaceLow, 0.85 * vs.see) }
            GradientStop { position: 1; color: M3.alpha(M3.surfaceLow, 0) }
        }
    }
    // ════════ the character: alive, random from the user's folder (VsChar). It owns the right side: pinned to
    // the bottom-right corner, cut by the window's edges as if stepping in, behind the page, seen through the glass ════════
    Item {
        x: vs.leftW + 40
        y: 0
        width: vs.width - x
        height: vs.height          // to the bottom edge: the window cuts its feet off
        VsChar {
            id: chr
            anchors.fill: parent
            big: true
            fx: vs.fx
            running: vs.running
            clock: vs.clock
            px: vs.px
            py: vs.py
            hot: vs.hot
        }
        // drop a PNG on the stage: it stays (Random turns off)
        DropArea {
            anchors.fill: parent
            keys: ["text/uri-list"]
            onDropped: d => {
                const u = d.urls && d.urls.length ? String(d.urls[0]) : "";
                if (/\.(png|webp|gif)$/i.test(u)) {
                    Prefs.setMenuChar(decodeURIComponent(u.replace(/^file:\/\/\//, "")).split("/").join("\\"));
                    Prefs.setVsRandomChar(false);
                }
            }
        }
    }
    // keep the ring readable over the character: the left edge fades to the surface
    Rectangle {
        visible: !vs.backdrop
        width: vs.leftW * 0.8
        height: vs.height
        gradient: Gradient {
            orientation: Gradient.Horizontal
            GradientStop { position: 0; color: M3.alpha(M3.surfaceLow, vs.vid ? 0.8 : 0.92) }
            GradientStop { position: 0.55; color: M3.alpha(M3.surfaceLow, vs.vid ? 0.4 : 0.55) }
            GradientStop { position: 1; color: M3.alpha(M3.surfaceLow, 0) }
        }
    }

    // ════════ the ring ════════
    Item {
        id: ring
        width: side.width
        height: vs.height - 44
        readonly property real rad: 640
        readonly property real stepA: 6.6 * Math.PI / 180
        readonly property real cx: 96 - rad        // the selected item's left edge sits at x = 96
        readonly property real cy: height * 0.44
        transform: Translate { x: vs.px * 6; y: vs.py * 4 }

        // scroll or drag anywhere on the left side to turn it
        WheelHandler {
            acceptedDevices: PointerDevice.Mouse | PointerDevice.TouchPad
            property real acc: 0
            onWheel: e => {
                acc += e.angleDelta.y;
                while (Math.abs(acc) >= 120) {
                    vs.step(acc > 0 ? -1 : 1);
                    acc -= acc > 0 ? 120 : -120;
                }
            }
        }
        DragHandler {
            target: null
            property real last: 0
            onActiveChanged: last = 0
            onTranslationChanged: {
                const k = Math.trunc((translation.y - last) / 56);
                if (k !== 0) { vs.step(-k); last += k * 56; }
            }
        }

        Repeater {
            model: Cat.groups
            Item {
                id: it
                required property var modelData
                required property int index
                // where this one is on the ring: -n/2..n/2, 0 is chosen
                readonly property real d: {
                    let v = ((index - vs.pos) % vs.n + vs.n) % vs.n;
                    return v > vs.n / 2 ? v - vs.n : v;
                }
                readonly property real ad: Math.abs(d)
                readonly property real sel: Math.max(0, 1 - ad)
                readonly property real a: d * ring.stepA
                visible: ad < 4.4
                x: ring.cx + ring.rad * Math.cos(a)
                y: ring.cy + ring.rad * Math.sin(a) - height / 2
                z: 10 - ad
                width: pill.width
                height: pill.height
                opacity: Math.max(0, Math.min(1, 1 - Math.max(0, ad - 0.6) * 0.22, (4.4 - ad) * 1.5))
                scale: 1 - Math.min(ad, 4) * 0.07
                transformOrigin: Item.Left

                Rectangle {   // a soft shadow under the chosen one
                    x: 4; y: 8
                    width: pill.width; height: pill.height; radius: pill.radius
                    color: Qt.rgba(0, 0, 0, 0.35 * it.sel)
                    visible: it.sel > 0.05
                    layer.enabled: visible
                    layer.effect: MultiEffect { blurEnabled: true; blur: 0.8; blurMax: 24 }
                }
                Rectangle {
                    id: pill
                    width: row.width + 30
                    height: 42 + 14 * it.sel
                    radius: height / 2
                    color: area.containsMouse && it.sel < 0.5 ? M3.alpha(M3.surfaceHighest, 0.92) : M3.alpha(M3.surfaceHigh, 0.78)
                    border.width: 1
                    border.color: M3.alpha(vs.ink, 0.07)
                    Behavior on color { ColorAnimation { duration: 120 } }
                    Rectangle {   // the accent fill, growing in as it comes to the middle
                        anchors.fill: parent
                        radius: parent.radius
                        color: vs.hot
                        opacity: it.sel
                    }
                    Row {
                        id: row
                        x: 8
                        anchors.verticalCenter: parent.verticalCenter
                        spacing: 10
                        Rectangle {
                            width: 28 + 10 * it.sel; height: width; radius: width / 2
                            anchors.verticalCenter: parent.verticalCenter
                            color: it.sel > 0.5 ? M3.alpha(vs.onHot, 0.14) : M3.alpha(vs.ink, 0.06)
                            Image {
                                visible: source != ""
                                anchors.centerIn: parent
                                width: parent.width * 0.58; height: width
                                source: Cat.logoFile(it.modelData.id) ? "logos/" + Cat.logoFile(it.modelData.id) : ""
                                sourceSize.width: 48; sourceSize.height: 48
                                fillMode: Image.PreserveAspectFit
                                layer.enabled: !!Cat.darkLogos[it.modelData.id] && it.sel < 0.5
                                layer.effect: MultiEffect { brightness: 0.85 }
                            }
                            Icon {
                                visible: !Cat.logoFile(it.modelData.id)
                                anchors.centerIn: parent
                                name: it.modelData.icon
                                size: 16 + 4 * it.sel
                                color: M3.mix(vs.dim, vs.onHot, it.sel)
                            }
                        }
                        Text {
                            anchors.verticalCenter: parent.verticalCenter
                            text: it.modelData.name
                            font.family: vs.display
                            font.pixelSize: 17 + 8 * it.sel
                            color: M3.mix(vs.ink, vs.onHot, it.sel)
                        }
                    }
                }
                MouseArea {
                    id: area
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: vs.choose(it.index)
                }
            }
        }
    }
    // a quiet hint under the ring
    Text {
        x: 40
        y: vs.height - 44 - 34
        visible: y < vs.height - 80
        text: "scroll · drag · Q / E"
        font.family: Fonts.ui
        font.pixelSize: 11
        font.letterSpacing: 1
        color: M3.alpha(vs.dim, 0.6)
    }

    // ════════ the title ════════
    Item {
        id: title
        x: vs.panelX
        y: 22
        width: vs.width - x - 330
        height: 96
        // slammed in: on screen at once, big and off to the left, then hits its place in ~150 ms
        property real k: 1
        NumberAnimation on k { id: titleIn; from: 0; to: 1; duration: 150; easing.type: Easing.OutExpo }
        transform: Translate { x: vs.px * 6; y: vs.py * 4 }
        Text {
            id: cap
            text: (vs.gi + 1) + " of " + vs.n
            font.family: Fonts.ui
            font.pixelSize: 12
            font.letterSpacing: 1.5
            font.weight: Font.Medium
            color: vs.dim
        }
        Text {
            y: 16
            width: title.width
            text: vs.win ? vs.win.cur.groupName : ""
            font.family: vs.display
            font.pixelSize: 58
            fontSizeMode: Text.HorizontalFit
            minimumPixelSize: 32
            color: vs.ink
            transform: [
                Scale { origin.y: 70; xScale: 1.28 - 0.28 * title.k; yScale: 1.28 - 0.28 * title.k },
                Translate { x: (1 - title.k) * -60 }
            ]
        }
    }

    // the light on the glass comes from the top-left and leans with the mouse
    readonly property real lightX: -0.55 - vs.px * 0.45
    readonly property real lightY: -0.85 - vs.py * 0.25

    // ════════ the tabs: on a strip of glass. A new section cuts them in left to right (40 ms apart, no bounce);
    // the highlight snaps to the chosen tab in ~140 ms and stops dead ════════
    VsGlass {
        id: segGlass
        visible: segs.visible
        x: segs.x + 2
        y: segs.y + 6
        width: Math.min(segs.width - 4, segRow.width + 12)
        height: 48
        radius: 24
        bezel: 16
        refraction: 22
        frost: 0.1
        tintAmt: 0.22
        source: vs.backdrop
        srcW: vs.width
        srcH: vs.height
        lightX: vs.lightX
        lightY: vs.lightY
    }
    Flickable {
        id: segs
        x: vs.panelX - 2
        y: 120
        width: vs.width - x - 20
        height: 60
        contentWidth: segRow.width + 16
        clip: true
        interactive: contentWidth > width
        boundsBehavior: Flickable.StopAtBounds
        visible: vs.win ? vs.win.curGroup.tabs.length > 1 : false
        Rectangle {   // the highlight
            id: hi
            readonly property Item at: segRep.count > vs.ti ? segRep.itemAt(vs.ti) : null
            x: at ? at.x + segRow.x : 0
            y: segRow.y
            width: at ? at.width : 0
            height: 36
            radius: 18
            color: vs.hot
            Behavior on x { NumberAnimation { duration: 140; easing.type: Easing.OutExpo } }
            Behavior on width { NumberAnimation { duration: 140; easing.type: Easing.OutExpo } }
        }
        Row {
            id: segRow
            x: 8
            y: 12
            spacing: 6
            Repeater {
                id: segRep
                model: vs.win ? vs.win.curGroup.tabs : []
                Rectangle {
                    id: seg
                    required property var modelData
                    required property int index
                    readonly property bool on: vs.ti === index
                    width: sl.implicitWidth + 34
                    height: 36
                    radius: 18
                    color: on ? "transparent" : (sArea.containsMouse ? M3.alpha(vs.ink, 0.12) : "transparent")
                    // in: cut in one after another
                    property bool shown: false
                    Timer { running: true; interval: 30 + seg.index * 40; onTriggered: seg.shown = true }
                    opacity: shown ? 1 : 0
                    transform: Translate { x: seg.shown ? 0 : -10; y: sArea.pressed ? 1 : 0 }
                    Text {
                        id: sl
                        anchors.centerIn: parent
                        text: seg.modelData.name
                        font.family: vs.display
                        font.pixelSize: 15
                        color: seg.on ? vs.onHot : (sArea.containsMouse ? vs.ink : vs.dim)
                    }
                    MouseArea {
                        id: sArea
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: {
                            Sfx.play("select");
                            vs.win.go(vs.win.curGroup.id, seg.modelData.id);
                        }
                    }
                }
            }
        }
    }

    // ════════ the panel the page sits on: a plain dark scrim for reading. The glass is the whole window
    // (AetherSettingsWindow), not this box ════════
    Rectangle {
        x: vs.panelX
        y: vs.panelY
        width: vs.panelW
        height: vs.panelH
        radius: 28
        color: M3.alpha(M3.surfaceLow, vs.backdrop ? 0.4 : 0.9)
    }
}
