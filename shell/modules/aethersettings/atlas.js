// Aether settings opening / closing motion, after the AtlasSplash card (splash.cpp v4): a circle springs open into
// a small card (morphing blob, the Aether mark, a title, status lines and a slim progress bar), then the card springs
// out into the whole settings window and the rail, header and pages land one after another. Closing runs it back:
// the window folds into a circle and the circle shrinks away. Every time is in seconds; the window and the preview on
// "This panel" both draw from these functions, so the preview is the real motion.
.pragma library

var CW = 320, CH = 388;   // the splash card at rest

function clamp01(x) { return x < 0 ? 0 : x > 1 ? 1 : x; }
function lerp(a, b, t) { return a + (b - a) * t; }
function easeOut(t) { t = clamp01(t); return 1 - Math.pow(1 - t, 3); }
// underdamped spring step response 0 -> 1 (splash.cpp's bE). bounce 1 = the splash (~20% overshoot); 0 = barely any
function bE(t, bounce) {
    if (t <= 0)
        return 0;
    var b = bounce === undefined ? 1 : bounce;
    var k = 6.8 / Math.max(0.35, b), w = 16;
    return 1 - Math.exp(-k * t) * (Math.cos(w * t) + (k / w) * Math.sin(w * t));
}

// when the splash card hands over to the window
function expandAt(o) { return o.splash ? Math.max(1.3, o.splashLen) : 0; }
// how long the open motion runs in all
function openLen(o) { return expandAt(o) + 1.3; }

// o: { splash, splashLen, bounce, W, H, R } -> where everything is at time ts
function openGeom(ts, o) {
    var b = o.bounce, tx = expandAt(o), g = { done: ts > openLen(o), cardA: 1, splashOp: 0, splashScale: 1,
        bodyOp: 0, bodyScale: 0.97, railOff: -28, headOff: -14, pageOff: 22, splashT: ts, step: 0 };
    if (o.splash && ts < tx) {
        var e = bE(ts - 0.10, b);
        g.w = lerp(56, CW, e);
        g.h = lerp(56, CH, e);
        g.r = Math.max(20, lerp(300, 20, clamp01(e)));
        g.cardA = easeOut((ts - 0.02) / 0.15);
        g.splashOp = 1;
        return g;
    }
    var u = ts - tx;
    var p = Math.max(easeOut(u / 0.45), Math.min(1, bE(u, b)));
    var fw = o.splash ? CW : 56, fh = o.splash ? CH : 56, fr = o.splash ? 20 : 300;
    g.w = lerp(fw, o.W, p);
    g.h = lerp(fh, o.H, p);
    g.r = lerp(fr, o.R, p);
    g.cardA = o.splash ? 1 : easeOut(u / 0.15);
    g.splashOp = o.splash ? 1 - easeOut(u / 0.22) : 0;
    g.splashScale = 1 - 0.08 * easeOut(u / 0.3);
    g.bodyOp = easeOut((u - 0.2) / 0.3);
    g.bodyScale = 0.97 + 0.03 * bE(u - 0.2, b);
    g.railOff = -(1 - bE(u - 0.22, b)) * 28;
    g.headOff = -(1 - bE(u - 0.28, b)) * 14;
    g.pageOff = (1 - bE(u - 0.34, b)) * 22;
    return g;
}

function closeGeom(tc, o) {
    var b = o.bounce;
    var m = Math.max(easeOut(tc / 0.4), Math.min(1, bE(tc, b)));
    var sh = easeOut((tc - 0.42) / 0.25);
    return { done: tc > 0.72, w: lerp(o.W, 56, m) * (1 - sh), h: lerp(o.H, 56, m) * (1 - sh), r: lerp(o.R, 300, m),
        cardA: 1 - sh, splashOp: 0, splashScale: 1, bodyOp: 1 - easeOut(tc / 0.12), bodyScale: 1 - 0.03 * easeOut(tc / 0.2),
        railOff: 0, headOff: 0, pageOff: 0 };
}

// the morphing blob: NS shapes as radius multipliers around NB points
var NB = 72, NS = 6, SH = [];
(function () {
    for (var s = 0; s < NS; s++)
        SH.push([]);
    for (var i = 0; i < NB; i++) {
        var a = i * 2 * Math.PI / NB, c = Math.abs(Math.cos(a)), sn = Math.abs(Math.sin(a));
        SH[0].push(1);                                                        // circle
        SH[1].push(Math.pow(Math.pow(c, 4) + Math.pow(sn, 4), -0.25) / 1.10); // squircle
        SH[2].push(1 + 0.075 * Math.cos(8 * a));                              // cookie
        SH[3].push(1 + 0.13 * Math.cos(6 * a));                               // flower
        SH[4].push((1 + 0.17 * Math.cos(3 * a)) * 0.97);                      // soft triangle
        SH[5].push(1 + 0.10 * Math.cos(5 * a));                               // soft pentagon
    }
})();

function blobPath(g, cx, cy, R, rot, a, b, f) {
    g.beginPath();
    for (var i = 0; i < NB; i++) {
        var th = i * 2 * Math.PI / NB, rr = Math.max(1, R * ((1 - f) * SH[a][i] + f * SH[b][i]));
        var x = cx + rr * Math.cos(th + rot), y = cy + rr * Math.sin(th + rot);
        if (i === 0)
            g.moveTo(x, y);
        else
            g.lineTo(x, y);
    }
    g.closePath();
}
