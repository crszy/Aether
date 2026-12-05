// The VS menu's hits do not stop at the window's edge: a click-through overlay, the size of the settings window plus a
// wide margin all round, shown only while something flies. Shards and gooey blobs burst out of the impact point and
// leave the window, stretched along their speed and wobbling back to round as they slow (squash and stretch, the
// Caelestia-elastic way); art from the local folder spins out past the edge; and a new character leaps out at you
// over the window frame before it settles on its stage. Nothing here takes input (mask: an empty region).
import QtQuick
import Quickshell
import Quickshell.Wayland

PanelWindow {
    id: o

    property var host: null           // the settings FloatingWindow
    property Item frame: null         // its content item: our coordinates are frame's, shifted by pad
    property var fx: null
    property color hot: "white"
    property color tint: "white"
    readonly property int pad: 280
    readonly property var qw: frame ? frame.Window.window : null
    readonly property real wx: qw ? qw.x : 0
    readonly property real wy: qw ? qw.y : 0

    screen: host ? host.screen : null
    color: "transparent"
    anchors.left: true
    anchors.top: true
    margins.left: Math.round(wx - (screen ? screen.x : 0) - pad)
    margins.top: Math.round(wy - (screen ? screen.y : 0) - pad)
    implicitWidth: (frame ? frame.width : 800) + pad * 2
    implicitHeight: (frame ? frame.height : 600) + pad * 2
    exclusionMode: ExclusionMode.Ignore
    WlrLayershell.layer: WlrLayer.Overlay
    WlrLayershell.namespace: "aether-vs-fx"
    mask: Region {}
    visible: busy
    readonly property bool busy: t < 1 || g.t < 1

    // ── the burst: from (ix, iy) in frame coordinates ──
    property real t: 1
    property real ix: 0
    property real iy: 0
    property var parts: []
    property var art1: null
    property var art2: null
    readonly property real dur: 1.1
    function rnd(a, b) { return a + Math.random() * (b - a); }
    function burst(x, y, big, kinds) {
        ix = x;
        iy = y;
        const n = big ? 30 : 16;
        const a = [];
        for (let i = 0; i < n; i++) {
            const ang = rnd(-Math.PI, Math.PI);
            const sp = rnd(big ? 900 : 650, big ? 2300 : 1500);
            a.push({
                vx: Math.cos(ang) * sp, vy: Math.sin(ang) * sp - rnd(100, 500),
                k: rnd(1.6, 3.2),                       // drag
                blob: i % 4 === 0,                      // gooey round ones; the rest are shards
                s: i % 4 === 0 ? rnd(16, 34) : rnd(5, 9),
                c: i % 3,                               // hot / tint / ink
                life: rnd(0.65, 1)
            });
        }
        parts = a;
        // no art outside the window: folder art often has a solid background and shows as a box on the desktop
        art1 = null;
        art2 = null;
        artDir = Math.random() < 0.5 ? -1 : 1;
        run.restart();
    }
    property real artDir: 1
    NumberAnimation on t { id: run; running: false; from: 0; to: 1; duration: o.dur * 1000; easing.type: Easing.Linear }

    Item {
        id: field
        x: o.pad
        y: o.pad
        visible: o.t < 1
        Repeater {
            model: o.parts.length
            Item {
                id: q
                required property int index
                readonly property var d: o.parts[index] || ({ vx: 0, vy: 0, k: 2, blob: false, s: 6, c: 0, life: 1 })
                readonly property real s: o.t * o.dur                                   // seconds since the hit
                readonly property real e: Math.exp(-d.k * s)
                readonly property real vx: d.vx * e
                readonly property real vy: d.vy * e + 1500 * s                           // drag, then gravity
                readonly property real sp: Math.sqrt(vx * vx + vy * vy)
                readonly property real lt: Math.min(1, o.t / d.life)
                readonly property real wob: Math.sin(s * 34 + index) * 0.22 * Math.exp(-5 * s)
                readonly property real st: 1 + Math.min(d.blob ? 1.6 : 4.5, sp / (d.blob ? 700 : 260)) + wob
                x: o.ix + d.vx / d.k * (1 - e)
                y: o.iy + d.vy / d.k * (1 - e) + 750 * s * s
                rotation: Math.atan2(vy, vx) * 180 / Math.PI
                opacity: lt < 0.75 ? 1 : 1 - (lt - 0.75) / 0.25
                Rectangle {
                    width: q.d.s * q.st
                    height: q.d.s / Math.sqrt(q.st)
                    x: -width / 2
                    y: -height / 2
                    radius: height / 2
                    color: q.d.c === 1 ? o.tint : q.d.c === 2 ? M3.ink : o.hot
                    scale: q.d.blob ? (q.lt < 0.85 ? 1 : 1 - (q.lt - 0.85) / 0.15 * 0.9) : 1
                    border.width: 0
                    border.color: "#070707"
                }
            }
        }
        // art spun out past the window edge, stretched the way it travels
        Image {
            visible: o.art1 !== null
            source: o.fx && o.art1 ? o.fx.url(o.art1) : ""
            sourceSize.width: 600
            width: 420
            height: width * (o.art1 ? o.art1.h / o.art1.w : 1)
            readonly property real k: 1 - Math.pow(1 - o.t, 3)
            x: o.ix - width / 2 + o.artDir * k * (o.frame ? o.frame.width * 0.55 + 200 : 600)
            y: o.iy - height / 2 - k * 160 + o.t * o.t * 260
            rotation: o.artDir * o.t * 220
            transform: Scale { origin.x: 210; origin.y: 210; xScale: 1 + 0.9 * (1 - o.t); yScale: 1 / (1 + 0.9 * (1 - o.t)) }
            opacity: (o.t < 0.1 ? o.t / 0.1 : 1 - (o.t - 0.1) / 0.9) * (o.fx ? o.fx.amt : 0)
        }
        Image {
            visible: o.art2 !== null
            source: o.fx && o.art2 ? o.fx.url(o.art2) : ""
            sourceSize.width: 600
            width: 360
            height: width * (o.art2 ? o.art2.h / o.art2.w : 1)
            readonly property real k: 1 - Math.pow(1 - o.t, 3)
            x: o.ix - width / 2 - o.artDir * k * (o.frame ? o.frame.width * 0.4 + 160 : 500)
            y: o.iy - height / 2 + k * 260
            rotation: -o.artDir * o.t * 160
            scale: 0.6 + o.t * 1.3
            opacity: (o.t < 0.1 ? o.t / 0.1 : 1 - (o.t - 0.1) / 0.9) * 0.9 * (o.fx ? o.fx.amt : 0)
        }
    }

    // ── the character leaping out at you over the frame ──
    property string ghostUrl: ""
    property rect ghostR: Qt.rect(0, 0, 0, 0)
    function leap(url, r) {
        ghostUrl = url;
        ghostR = r;
        ga.restart();
    }
    Item {
        id: g
        property real t: 1
        visible: t < 1
        x: o.pad + o.ghostR.x
        y: o.pad + o.ghostR.y
        width: o.ghostR.width
        height: o.ghostR.height
        NumberAnimation on t { id: ga; running: false; from: 0; to: 1; duration: 560; easing.type: Easing.Linear }
        readonly property real pop: Math.sin(Math.PI * Math.min(1, t * 1.15))
        Image {
            anchors.fill: parent
            source: o.ghostUrl
            sourceSize.height: 1100
            fillMode: Image.PreserveAspectFit
            verticalAlignment: Image.AlignBottom
            mirror: Prefs.menuCharFlip
            opacity: 0.85 * (1 - g.t)
            transform: [
                Scale {
                    origin.x: g.width / 2; origin.y: g.height
                    xScale: 1 + 0.32 * g.pop - 0.12 * Math.sin(g.t * 18) * (1 - g.t)
                    yScale: 1 + 0.48 * g.pop + 0.12 * Math.sin(g.t * 18) * (1 - g.t)
                },
                Translate { x: -60 * g.pop; y: -40 * g.pop }
            ]
        }
    }
}
