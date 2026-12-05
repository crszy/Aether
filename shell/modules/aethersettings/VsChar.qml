// The VS menu's character stage. A random character from a LOCAL folder (Prefs.menuCharDir, default
// %LOCALAPPDATA%\aether\menu-art\chars) on every section / tab change, or the one the user pinned (Prefs.menuChar with
// Random off). Nothing of it ships: no folder, no character, just an empty stage.
// chars.json in that folder (optional) says how each one looks: { "<file name>": { mood, tint, kinds, wind, card } }
//   tint  -> its rim light            kinds -> which art-folder VFX are placed around it (lightning, fire, ...)
//   wind  -> how much it sways        (every picture is drawn at the same on-screen area)
// The VFX are real art from the folder, placed still (behind the body, off each shoulder, on the floor, one in front),
// re-picked on every swap. The swap is a hard cut, the way a fighting game cuts: out, one white impact frame of the
// new silhouette, then it snaps in. No easing tails, no rings, no generated sparkle.
import QtQuick
import QtQuick.Effects
import QtQuick.Shapes
import Qt.labs.folderlistmodel
import Quickshell
import Quickshell.Io

Item {
    id: c

    property var fx: null
    property bool running: true
    property real clock: 0
    property real px: 0
    property real py: 0
    property color hot: "white"
    property int changes: 0      // bump it: a new character
    property bool big: false     // fill the stage, standing in its bottom-right corner and cut by the window's edges,
                                 // as if stepping in from outside (the right side of the VS menu)
    signal swapped()             // the new one just appeared (the overlay makes it leap out at you)

    readonly property string dir: (Prefs.menuCharDir.length ? Prefs.menuCharDir
        : (Quickshell.env("LOCALAPPDATA") || "") + "\\aether\\menu-art\\chars").split("\\").join("/")
    readonly property bool pinned: !Prefs.vsRandomChar && Prefs.menuChar.length > 0
    property var meta: ({})
    property string cur: ""
    property string curName: ""
    readonly property var m: meta[curName] || ({})
    readonly property color tint: m.tint || hot
    readonly property string mood: m.mood || "sparkle"
    readonly property real wind: m.wind !== undefined ? m.wind : 0.5
    readonly property var kinds: m.kinds || ["flare", "particles"]
    readonly property bool has: cur.length > 0 && img.status === Image.Ready
    readonly property string label: curName.length ? curName.replace(/[-_]+/g, " ").toUpperCase() : "EMPTY SLOT"
    readonly property Item art: img

    FolderListModel {
        id: files
        folder: "file:///" + c.dir
        nameFilters: ["*.png", "*.webp"]
        showDirs: false
        onStatusChanged: if (status === FolderListModel.Ready && !c.cur.length) c.roll()
        onCountChanged: if (!c.cur.length) c.roll()
    }
    FileView {
        path: c.dir + "/chars.json"
        watchChanges: true
        printErrors: false
        onFileChanged: reload()
        onLoaded: { try { c.meta = JSON.parse(text()) || {}; } catch (e) { c.meta = {}; } }
        onLoadFailed: c.meta = ({})
    }

    // ── picking ──
    property string nextUrl: ""
    function nameOf(u) { return decodeURIComponent(u.split("/").pop().replace(/\.[^.]+$/, "")); }
    function roll() {
        let u = "";
        if (pinned)
            u = "file:///" + Prefs.menuChar.split("\\").join("/");
        else if (files.count > 0) {
            let i = Math.floor(Math.random() * files.count);
            const at = k => "file:///" + c.dir + "/" + files.get(k, "fileName");
            if (files.count > 1 && at(i) === cur)
                i = (i + 1 + Math.floor(Math.random() * (files.count - 1))) % files.count;
            u = at(i);
        } else if (Prefs.menuChar.length)
            u = "file:///" + Prefs.menuChar.split("\\").join("/");
        if (!u.length) { cur = ""; curName = ""; return; }
        nextUrl = u;
        if (String(pre.source) === u) { if (pre.status !== Image.Loading) swap.restart(); }
        else pre.source = u;
    }
    onChangesChanged: if (running) roll()
    onPinnedChanged: roll()
    Connections { target: Prefs; function onMenuCharChanged() { c.roll(); } }
    // preload the next one off screen, so the swap never shows a half-loaded picture
    Image {
        id: pre
        visible: false
        asynchronous: true
        sourceSize.height: 1100
        onStatusChanged: if (status === Image.Ready || status === Image.Error) swap.restart()
    }


    // ── the swap: a cut. The old one snaps off, the new one is on screen at once as a white silhouette for a few
    // frames (the impact frame), then itself, punched in a few px and settling in ~120 ms. One picture, no echo.
    property real sx: 1
    property real sy: 1
    property real op: 1
    property real drop: 0
    property real slide: 0
    property real flash: 0
    property real pop: 1              // the VFX snapping into place, 0 -> 1
    SequentialAnimation {
        id: swap
        ParallelAnimation {
            NumberAnimation { target: c; property: "op"; to: 0; duration: c.cur.length ? 50 : 0 }
            NumberAnimation { target: c; property: "slide"; to: c.cur.length ? (c.big ? c.fitW * 0.4 : 26) : 0; duration: c.big ? 90 : 50; easing.type: Easing.InQuad }
            NumberAnimation { target: c; property: "pop"; to: 0; duration: 50 }
        }
        ScriptAction {
            script: {
                c.cur = c.nextUrl;
                c.curName = c.nameOf(c.nextUrl);
                c.repick();
                c.slide = c.big ? c.fitW * 0.55 : -34;
                c.drop = c.big ? c.fitH * 0.18 : 0;
                c.sx = 1.07;
                c.sy = 1.07;
                c.flash = 1;
                c.op = 1;
                c.swapped();
            }
        }
        PauseAnimation { duration: 55 }                         // the impact frame holds
        PropertyAction { target: c; property: "flash"; value: 0.35 }
        PauseAnimation { duration: 30 }
        PropertyAction { target: c; property: "flash"; value: 0 }
        ParallelAnimation {
            NumberAnimation { target: c; property: "slide"; to: 0; duration: c.big ? 260 : 130; easing.type: Easing.OutExpo }
            NumberAnimation { target: c; property: "drop"; to: 0; duration: c.big ? 260 : 1; easing.type: Easing.OutExpo }
            NumberAnimation { target: c; property: "sx"; to: 1; duration: 160; easing.type: Easing.OutExpo }
            NumberAnimation { target: c; property: "sy"; to: 1; duration: 160; easing.type: Easing.OutExpo }
            NumberAnimation { target: c; property: "pop"; from: 0; to: 1; duration: 140; easing.type: Easing.OutExpo }
        }
    }

    // every character drawn at the same size: the same area on screen whatever the shape of its picture, never taller
    // than the stage. A wide card and a tall full-body figure end up with the same visual weight.
    readonly property real ar: img.implicitHeight > 0 ? img.implicitWidth / img.implicitHeight : 0.6
    readonly property real fitH: big ? Math.min(height * 1.08, width * 1.05 / ar)
        : Math.min(height * 0.9, width * 1.45 / ar, Math.sqrt(height * height * 0.9 * 0.9 * 0.5 / ar))
    readonly property real fitW: fitH * ar

    // ── its VFX: five pieces of folder art in its own kinds, still ──
    property var picks: [null, null, null, null, null]
    function repick() {
        if (!fx || !fx.hasArt) { picks = [null, null, null, null, null]; return; }
        // "shape" is flat HUD art: keyed, it shows as solid slabs behind the body, so it is never placed here
        let ks = kinds.filter(k => k !== "shape" && (fx.idx[k] || []).length);
        if (!ks.length) ks = ["flare", "smoke"].filter(k => (fx.idx[k] || []).length);
        if (!ks.length) { picks = [null, null, null, null, null]; return; }
        const A = ks[0], B = ks[1] || ks[0];
        const floorK = (fx.idx["smoke"] || []).length && ks.indexOf("rocks") < 0 ? (ks.indexOf("smoke") >= 0 ? "smoke" : B) : B;
        picks = [fx.pick(A), fx.pick(B), fx.pick(A), fx.pick(floorK), fx.pick(A)];
    }
    Connections { target: c.fx; function onIdxChanged() { c.repick(); } }

    readonly property real breath: Math.sin(clock * 2 * Math.PI / 3.4)
    readonly property real sway: Math.sin(clock * 2 * Math.PI / 5.3 + 1.1) + 0.35 * Math.sin(clock * 2 * Math.PI / 2.1)
    // big: past the right edge by a fifth of its width and the feet below the bottom edge, so the window cuts it
    readonly property real cx: big ? width - fitW * 0.3 : width / 2   // the figure's middle
    readonly property real baseY: big ? height + fitH * 0.1 : height  // its feet
    readonly property real artK: 0.88 + 0.12 * pop          // pieces snap in from a little smaller

    // floor: a soft shadow under the feet
    Rectangle {
        x: c.cx - width / 2 + c.px * 14
        y: c.baseY - height * 0.6
        width: c.fitW * 1.3
        height: 40
        radius: height / 2
        visible: c.has
        gradient: Gradient {
            orientation: Gradient.Horizontal
            GradientStop { position: 0; color: "transparent" }
            GradientStop { position: 0.5; color: Qt.rgba(0, 0, 0, 0.55) }
            GradientStop { position: 1; color: "transparent" }
        }
        opacity: c.op
    }

    // behind the body: the big one, then one off each shoulder
    Item {
        anchors.fill: parent
        visible: c.has
        opacity: c.pop
        transform: Translate { x: c.px * 12 + c.slide * 0.5; y: c.py * 6 }
        VsArt {
            fx: c.fx; e: c.picks[0]
            width: Math.max(c.fitW, c.fitH * 0.7) * 1.4 * c.artK
            x: c.cx - width / 2
            y: c.baseY - c.fitH * 0.6 - height / 2
        }
        VsArt {
            fx: c.fx; e: c.picks[1]
            width: c.fitW * 1.0 * c.artK
            x: c.cx - c.fitW * 0.6 - width / 2
            y: c.baseY - c.fitH * 0.42 - height / 2
            rotation: -16
        }
        VsArt {
            fx: c.fx; e: c.picks[2]
            mirror: true
            width: c.fitW * 0.85 * c.artK
            x: c.cx + c.fitW * 0.58 - width / 2
            y: c.baseY - c.fitH * 0.78 - height / 2
            rotation: 20
        }
    }
    // on the floor, under the feet
    VsArt {
        fx: c.fx; e: c.picks[3]
        visible: c.has && ready
        opacity: 0.9 * c.pop
        width: c.fitW * 1.9 * c.artK
        x: c.cx - width / 2 + c.px * 16
        y: c.baseY - height * 0.62
    }

    // ── the character ──
    Item {
        id: stage
        anchors.fill: parent
        opacity: c.op
        transform: [
            Scale {
                origin.x: c.cx; origin.y: c.baseY
                xScale: c.sx * (1 - c.breath * 0.006)
                yScale: c.sy * (1 + c.breath * 0.014)
            },
            Rotation { origin.x: c.cx; origin.y: c.baseY; angle: c.sway * 0.8 * c.wind },
            Translate { x: c.px * 30 + c.slide; y: c.py * 14 + c.drop }
        ]
        Image {
            id: img
            visible: false
            width: c.fitW
            height: c.fitH
            x: c.cx - width / 2
            y: c.baseY - height
            source: c.cur
            asynchronous: true
            sourceSize.height: 1100
            fillMode: Image.PreserveAspectFit
            verticalAlignment: Image.AlignBottom
            mirror: Prefs.menuCharFlip
        }
        // the character, a hard rim in its tint; on a swap, a flat white silhouette for the impact frame
        MultiEffect {
            source: img
            anchors.fill: img
            visible: c.has
            brightness: c.flash
            colorization: c.flash
            colorizationColor: "white"
            shadowEnabled: true
            shadowColor: c.tint
            shadowBlur: 0.25
            blurMax: 16
            shadowOpacity: 0.8 * (1 - c.flash)
            shadowHorizontalOffset: -4 - c.px * 3
            shadowVerticalOffset: -2
            autoPaddingEnabled: true
        }
    }

    // one piece in front, crossing the body low, nearest layer
    VsArt {
        fx: c.fx; e: c.picks[4]
        visible: c.has && ready
        mirror: true
        opacity: 0.92 * c.pop
        width: c.fitW * 0.6 * c.artK
        x: c.cx + c.fitW * 0.34 - width / 2 + c.px * 44 + c.slide
        y: c.baseY - c.fitH * 0.3 - height / 2 + c.py * 20
        rotation: -8
    }
}
