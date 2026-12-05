// The inside of the opening splash (after AtlasSplash's updater card): a blob morphing between soft shapes behind the
// Aether mark, a glow that breathes under it, "Aether", status lines that change, and a slim bar that springs to each
// step. It draws no card of its own: the window (or the preview) draws the card around it. t = seconds since opening.
import QtQuick
import "atlas.js" as A

Item {
    id: sc

    property real t: 0
    property color accent: M3.primary
    property real bounce: Prefs.bounce
    property bool blob: Prefs.blob
    property bool status: Prefs.splashStatus
    property real stepLen: 0.45
    property var lines: ["Loading settings", "Reading your shells", "Starting Aether"]

    width: A.CW
    height: A.CH

    function replay(): void {}

    readonly property real ca: A.easeOut((t - 0.45) / 0.4)
    readonly property real bob: Math.sin(t * 1.3) * -3
    readonly property real lcy: 142

    onTChanged: if (visible && opacity > 0) blobCanvas.requestPaint()

    Canvas {
        id: blobCanvas
        anchors.fill: parent
        renderStrategy: Canvas.Cooperative
        onPaint: {
            const g = getContext("2d");
            g.reset();
            g.clearRect(0, 0, width, height);
            const t = sc.t, cx = width / 2, cy = sc.lcy;
            if (sc.blob && sc.ca > 0.01) {
                const period = 1.3, tm = Math.max(0, t - 0.4), j = Math.floor(tm / period), f = A.bE(tm - j * period, sc.bounce);
                const grow = A.bE(t - 0.35, sc.bounce);
                A.blobPath(g, cx, cy, 98 * grow, t * 0.18, j % A.NS, (j + 1) % A.NS, f);
                g.fillStyle = Qt.rgba(sc.accent.r, sc.accent.g, sc.accent.b, 0.14 * sc.ca);
                g.fill();
            }
            // the soft glow that breathes under the mark
            const oa = A.easeOut((t - 0.95) / 0.15);
            if (oa > 0.01) {
                const pulse = 0.5 + 0.5 * Math.sin(t * 2.4), oe = A.bE(t - 0.95, sc.bounce);
                const gr = (46 + 8 * pulse) * oe + 1, oy = cy + 6 + sc.bob;
                const rg = g.createRadialGradient(cx, oy, 0, cx, oy, gr);
                rg.addColorStop(0, Qt.rgba(sc.accent.r, sc.accent.g, sc.accent.b, 0.30 * oa * (0.6 + 0.4 * pulse)));
                rg.addColorStop(1, Qt.rgba(sc.accent.r, sc.accent.g, sc.accent.b, 0));
                g.fillStyle = rg;
                g.beginPath();
                g.arc(cx, oy, gr, 0, Math.PI * 2);
                g.fill();
            }
        }
    }

    // the Aether mark (assets/aether-mark.png, cut from the logo art): springs up from small with a little settle
    // turn, then bobs; its glow breathes with the one painted under it
    Image {
        id: logo
        readonly property real sp: A.bE(sc.t - 0.40, sc.bounce)
        source: "../../assets/aether-mark.png"
        width: 168
        height: 168 * 384 / 636
        sourceSize.width: 336
        smooth: true
        mipmap: true
        x: sc.width / 2 - width / 2
        y: sc.lcy - height / 2 + sc.bob
        opacity: A.easeOut((sc.t - 0.40) / 0.2)
        scale: 0.55 + 0.45 * sp
        rotation: (1 - sp) * -6
    }

    T {
        kind: "title"
        scaled: false
        anchors.horizontalCenter: parent.horizontalCenter
        y: 236 + (1 - A.bE(sc.t - 0.8, sc.bounce)) * 10
        opacity: A.easeOut((sc.t - 0.8) / 0.35) * sc.ca
        text: "Aether"
        font.pixelSize: 22
        font.weight: Font.Bold
        color: M3.ink
    }

    // status line + bar: one step every stepLen seconds from t = 1
    readonly property real u: Math.max(0, t - 1.0)
    readonly property int idx: Math.min(Math.floor(u / Math.max(0.15, stepLen)), lines.length - 1)
    readonly property real lu: u - idx * Math.max(0.15, stepLen)

    T {
        scaled: false
        visible: sc.status && sc.t > 1.0
        anchors.horizontalCenter: parent.horizontalCenter
        y: 272 + (1 - A.bE(sc.lu, sc.bounce)) * 8
        opacity: A.easeOut(sc.lu / 0.2) * sc.ca
        text: sc.lines[sc.idx]
        font.pixelSize: 13
        color: M3.inkDim
    }

    Item {
        visible: sc.status && sc.t > 1.0
        anchors.horizontalCenter: parent.horizontalCenter
        y: 316
        width: 160
        height: 4
        opacity: A.easeOut((sc.t - 1.0) / 0.3) * sc.ca
        readonly property real prog: {
            const n = sc.lines.length, from = sc.idx / n, to = (sc.idx + 1) / n, s = Math.max(0.15, sc.stepLen);
            if (sc.idx === n - 1)
                return A.lerp(from, 1, A.easeOut(sc.lu / s));
            return A.lerp(from, to, A.clamp01(A.bE(sc.lu / s, sc.bounce) * 0.9 + 0.1 * A.clamp01(sc.lu / s)));
        }
        Rectangle {
            anchors.fill: parent
            radius: 2
            color: M3.surfaceHigh
        }
        Rectangle {
            width: Math.max(4, parent.width * A.clamp01(parent.prog))
            height: 4
            radius: 2
            color: sc.accent
        }
    }
}
