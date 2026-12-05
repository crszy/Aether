// Menu FX: the loud, Persona/Sonic-menu energy behind the settings pages. Everything it draws comes from a LOCAL folder
// (default %LOCALAPPDATA%\aether\menu-art\vfx, with an index.json of kind -> [{f, w, h}]): lightning, flares, smoke,
// space lights, particles, meteors, shapes, fire, explosions. Nothing of it ships in the repo; with no folder it draws
// only its own slab and speed lines. The character slot shows whatever PNG the user picked (Prefs.menuChar).
//   page changes  -> a burst (lightning + flare + shape + speed lines) and the slab slams in again
//   group changes -> the ambient layer and the aura swap, the character slides back in
// Sits behind the header and the pages; costs nothing when the window is closed. It follows its own switch (Look >
// This panel > Menu FX), not Reduce motion: Performance mode turns Reduce motion on, and the user asked for this.
import QtQuick
import Quickshell
import Quickshell.Io

Item {
    id: fx

    property int page: 0
    property int group: 0
    property bool running: true
    property real headerX: 96
    property bool showSlab: true      // the VS menu draws its own title and character
    property bool showChar: true
    readonly property real amt: Prefs.menuFxAmount
    readonly property string root: (Prefs.menuFxDir.length ? Prefs.menuFxDir
        : (Quickshell.env("LOCALAPPDATA") || "") + "\\aether\\menu-art\\vfx").split("\\").join("/")
    property var idx: ({})
    readonly property bool hasArt: Object.keys(idx).length > 0
    clip: true

    FileView {
        path: fx.root + "/index.json"
        watchChanges: true
        printErrors: false
        onFileChanged: reload()
        onLoaded: {
            try { fx.idx = JSON.parse(text()) || {}; } catch (e) { fx.idx = {}; }
            fx.reroll();
        }
        onLoadFailed: fx.idx = {}
    }

    function url(e) { return e ? "file:///" + fx.root + "/" + e.f : ""; }
    function pick(k) {
        // m: "x" fills its whole frame (a sheet of water); "d" is dark ink/smoke that shows as black slabs over a bright
        // backdrop. Neither is ever placed
        const a = (idx[k] || []).filter(e => e.m !== "x" && e.m !== "d");
        return a.length ? a[Math.floor(Math.random() * a.length)] : null;
    }
    function pickAny(ks) { return pick(ks[Math.floor(Math.random() * ks.length)]); }

    // ── per group: the ambient wash, the drifting particles and the aura behind the character ──
    property var amb1: null
    property var amb2: null
    property var parts: null
    property var aura: null
    function reroll() {
        amb1 = pickAny(["space", "smoke"]);
        amb2 = pickAny(["smoke", "space"]);
        parts = pick("particles");
        aura = pickAny(["lightning", "fire", "flare"]);
    }
    // ── per page: the burst ──
    property var b1: null
    property var b2: null
    property var b3: null
    property bool burstLeft: false
    function burst() {
        b1 = pick("lightning");
        b2 = pickAny(["flare", "boom", "space", "fire", "water"]);
        b3 = pickAny(["shape", "shape", "rocks"]);
        burstLeft = Math.random() < 0.5;
        burstAnim.restart();
        slabAnim.restart();
        speedAnim.restart();
    }
    onPageChanged: if (running) burst()
    onGroupChanged: if (running) { reroll(); charAnim.restart(); }

    // ambient: two big soft washes crossing slowly, low and dim so the text stays readable
    Image {
        id: a1
        visible: fx.hasArt && fx.amb1 !== null
        source: fx.url(fx.amb1)
        asynchronous: true
        sourceSize.width: 900
        width: fx.width * 0.9
        height: width * (fx.amb1 ? fx.amb1.h / fx.amb1.w : 1)
        y: fx.height * 0.05
        opacity: 0.3 * fx.amt
        Behavior on opacity { NumberAnimation { duration: 400 } }
        NumberAnimation on x {
            running: fx.running && a1.visible
            loops: Animation.Infinite
            from: -fx.width * 0.35; to: fx.width * 0.45
            duration: 46000
        }
    }
    Image {
        id: a2
        visible: fx.hasArt && fx.amb2 !== null
        source: fx.url(fx.amb2)
        asynchronous: true
        sourceSize.width: 800
        width: fx.width * 0.75
        height: width * (fx.amb2 ? fx.amb2.h / fx.amb2.w : 1)
        y: fx.height - height * 0.8
        opacity: 0.16 * fx.amt
        rotation: 180
        NumberAnimation on x {
            running: fx.running && a2.visible
            loops: Animation.Infinite
            from: fx.width * 0.5; to: -fx.width * 0.4
            duration: 58000
        }
    }
    Image {
        id: pt
        visible: fx.hasArt && fx.parts !== null
        source: fx.url(fx.parts)
        asynchronous: true
        sourceSize.width: 1000
        width: fx.width
        height: width * (fx.parts ? fx.parts.h / fx.parts.w : 1)
        opacity: 0.30 * fx.amt
        SequentialAnimation on y {
            running: fx.running && pt.visible
            loops: Animation.Infinite
            NumberAnimation { from: fx.height * 0.15; to: -fx.height * 0.05; duration: 9000; easing.type: Easing.InOutSine }
            NumberAnimation { from: -fx.height * 0.05; to: fx.height * 0.15; duration: 9000; easing.type: Easing.InOutSine }
        }
    }

    // the slab: a slanted bar of the accent with a black stripe, slammed in behind the page title on every change
    Item {
        id: slab
        x: fx.headerX - 40
        y: 14
        width: Math.min(fx.width * 0.62, 760)
        height: 78
        rotation: -4
        transformOrigin: Item.Left
        opacity: Prefs.menuSlab && fx.showSlab ? 1 : 0
        property real k: 1
        transform: Translate { x: (1 - slab.k) * -slab.width }
        Rectangle {
            x: 18; y: 10
            width: parent.width; height: parent.height - 6
            color: "#000000"
            opacity: 0.55
            transform: Matrix4x4 { matrix: Qt.matrix4x4(1, -0.25, 0, 0, 0, 1, 0, 0, 0, 0, 1, 0, 0, 0, 0, 1) }
        }
        Rectangle {
            width: parent.width; height: parent.height - 6
            color: M3.primary
            opacity: 0.5
            transform: Matrix4x4 { matrix: Qt.matrix4x4(1, -0.25, 0, 0, 0, 1, 0, 0, 0, 0, 1, 0, 0, 0, 0, 1) }
        }
        Rectangle {
            x: 30; y: parent.height - 8
            width: parent.width * 0.8; height: 4
            color: M3.primary
        }
        NumberAnimation on k { id: slabAnim; from: 0; to: 1; duration: 420; easing.type: Easing.OutBack; easing.overshoot: 1.4 }
    }

    // speed lines: thin bars shooting across on a change
    Item {
        id: speed
        anchors.fill: parent
        property real t: 1
        visible: t < 1 && Prefs.menuSlab && fx.showSlab
        Repeater {
            model: 9
            Rectangle {
                required property int index
                readonly property real lane: (index * 37 % 9) / 9
                y: fx.height * (0.12 + lane * 0.8)
                height: index % 3 === 0 ? 3 : 1.5
                width: fx.width * (0.25 + (index % 4) * 0.1)
                x: -width + (fx.width + width * 2) * Math.min(1, speed.t * (1.1 + (index % 3) * 0.25))
                color: index % 4 === 0 ? M3.primary : "#ffffff"
                opacity: 0.55 * (1 - speed.t)
            }
        }
        NumberAnimation on t { id: speedAnim; from: 0; to: 1; duration: 520; easing.type: Easing.OutQuad }
    }

    // the burst: lightning on one side, a flare across, a shape slammed in
    Item {
        id: bst
        anchors.fill: parent
        property real t: 1
        visible: fx.hasArt && t < 1
        readonly property real pop: t < 0.25 ? t / 0.25 : 1
        readonly property real fade: t < 0.35 ? 1 : 1 - (t - 0.35) / 0.65
        Image {
            source: fx.url(fx.b1)
            asynchronous: false
            sourceSize.width: 700
            height: fx.height * 0.85
            width: height * (fx.b1 ? fx.b1.w / fx.b1.h : 1)
            x: fx.burstLeft ? fx.headerX : fx.width - width - 20
            y: fx.height * 0.1
            mirror: fx.burstLeft
            scale: 0.7 + 0.3 * bst.pop
            opacity: bst.fade * fx.amt
        }
        Image {
            source: fx.url(fx.b2)
            sourceSize.width: 900
            width: fx.width * 0.8
            height: width * (fx.b2 ? fx.b2.h / fx.b2.w : 1)
            anchors.centerIn: parent
            scale: 0.5 + 0.7 * bst.pop
            rotation: bst.t * 25
            opacity: 0.7 * bst.fade * fx.amt
        }
        Image {
            source: fx.url(fx.b3)
            sourceSize.width: 600
            width: Math.min(fx.width * 0.45, 600)
            height: width * (fx.b3 ? fx.b3.h / fx.b3.w : 1)
            x: fx.burstLeft ? fx.width - width - 40 : fx.headerX + 30
            y: fx.height * 0.62
            rotation: -8
            scale: 1.4 - 0.4 * bst.pop
            opacity: 0.7 * bst.fade * fx.amt
        }
        NumberAnimation on t { id: burstAnim; from: 0; to: 1; duration: 850; easing.type: Easing.Linear }
    }

    // a meteor now and then
    Image {
        id: met
        property var m: null
        property real t: 1
        visible: fx.hasArt && t < 1 && m !== null
        source: fx.url(m)
        sourceSize.width: 500
        width: 320
        height: width * (m ? m.h / m.w : 1)
        x: fx.width * 0.95 - (fx.width * 0.9) * t
        y: -height + (fx.height * 0.7) * t
        opacity: 0.8 * Math.sin(Math.PI * t) * fx.amt
        NumberAnimation on t { id: metAnim; from: 0; to: 1; duration: 1300; easing.type: Easing.InQuad }
        Timer {
            running: fx.running && fx.hasArt && fx.amt > 0
            repeat: true
            interval: 7000 + Math.random() * 6000
            onTriggered: { met.m = fx.pick("meteor"); metAnim.restart(); interval = 7000 + Math.random() * 6000; }
        }
    }

    // the character: the user's own PNG (Prefs.menuChar), bottom-right, an aura behind it, slides in per group
    Item {
        id: chr
        visible: Prefs.menuChar.length > 0 && fx.showChar
        anchors.right: parent.right
        anchors.bottom: parent.bottom
        width: fx.width * 0.42
        height: fx.height * Prefs.menuCharSize
        property real k: 1
        opacity: Prefs.menuCharOpacity * k
        transform: Translate { x: (1 - chr.k) * 180 }
        Image {
            visible: fx.hasArt && fx.aura !== null
            source: fx.url(fx.aura)
            asynchronous: true
            sourceSize.width: 700
            anchors.centerIn: cimg
            width: cimg.paintedWidth * 1.5
            height: cimg.paintedHeight * 1.2
            fillMode: Image.PreserveAspectCrop
            opacity: 0.45 * fx.amt
            SequentialAnimation on scale {
                running: fx.running && chr.visible
                loops: Animation.Infinite
                NumberAnimation { from: 0.96; to: 1.04; duration: 1600; easing.type: Easing.InOutSine }
                NumberAnimation { from: 1.04; to: 0.96; duration: 1600; easing.type: Easing.InOutSine }
            }
        }
        Image {
            id: cimg
            anchors.fill: parent
            anchors.bottomMargin: bob
            property real bob: 0
            source: Prefs.menuChar.length ? "file:///" + Prefs.menuChar.split("\\").join("/") : ""
            asynchronous: true
            sourceSize.height: 1000
            fillMode: Image.PreserveAspectFit
            horizontalAlignment: Image.AlignRight
            verticalAlignment: Image.AlignBottom
            mirror: Prefs.menuCharFlip
            SequentialAnimation on bob {
                running: fx.running && chr.visible
                loops: Animation.Infinite
                NumberAnimation { from: 0; to: 8; duration: 2200; easing.type: Easing.InOutSine }
                NumberAnimation { from: 8; to: 0; duration: 2200; easing.type: Easing.InOutSine }
            }
        }
        NumberAnimation on k { id: charAnim; from: 0; to: 1; duration: 520; easing.type: Easing.OutBack; easing.overshoot: 1.2 }
    }
}
