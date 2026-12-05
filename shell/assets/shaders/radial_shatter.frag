#version 440
// Aether radial menu - "break the screen" opening (AGPL-3.0-or-later, part of the Aether shell).
// A still of the screen cracks from the cursor, then breaks into glass shards that fall back into depth and drift
// outward, opening a rift onto a swirling void where the radial menu sits. progress runs 0 -> 1 to open and
// 1 -> 0 to close (the shards fly back and snap together).
//   0.00-0.22  impact: shockwave ring + colour split, cracks race out from the cursor
//   0.18-1.00  shards: each Voronoi cell recedes (depth), turns and drifts outward; the cells around the cursor
//              are blown away to open the rift
// Build: qsb --glsl "100es,120,150" --hlsl 50 --msl 12 -o radial_shatter.frag.qsb radial_shatter.frag

layout(location = 0) in vec2 qt_TexCoord0;
layout(location = 0) out vec4 fragColor;

layout(std140, binding = 0) uniform buf {
    mat4 qt_Matrix;
    float qt_Opacity;
    vec2 size;       // the screen in px
    vec2 cursor;     // where it breaks, px
    float progress;  // 0 whole .. 1 fully broken
    float time;      // seconds, for the void's motion
    float cell;      // shard size, px
    float hole;      // radius of the rift, px
    vec4 accent;     // crack glow + rift colour
    vec4 accent2;    // second void colour
};
layout(binding = 1) uniform sampler2D source;

float hash1(vec2 p) { return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453); }
vec2 hash2(vec2 p) {
    return fract(sin(vec2(dot(p, vec2(127.1, 311.7)), dot(p, vec2(269.5, 183.3)))) * 43758.5453);
}
float noise(vec2 p) {
    vec2 i = floor(p), f = fract(p);
    vec2 u = f * f * (3.0 - 2.0 * f);
    return mix(mix(hash1(i), hash1(i + vec2(1, 0)), u.x), mix(hash1(i + vec2(0, 1)), hash1(i + vec2(1, 1)), u.x), u.y);
}
float fbm(vec2 p) {
    float v = 0.0, a = 0.5;
    for (int i = 0; i < 4; i++) { v += a * noise(p); p = p * 2.03 + 17.0; a *= 0.5; }
    return v;
}

// the seed (centre) of grid cell g, px
vec2 seedOf(vec2 g) { return (g + 0.5 + (hash2(g) - 0.5) * 0.8) * cell; }

// nearest seed's cell for a point (original, unbroken screen) and the distance to the nearest crack
vec2 nearestCell(vec2 p, out float edge) {
    vec2 base = floor(p / cell);
    float d1 = 1e9; vec2 best = base; vec2 bestSeed = vec2(0);
    for (int y = -1; y <= 1; y++) for (int x = -1; x <= 1; x++) {
        vec2 g = base + vec2(x, y);
        vec2 s = seedOf(g);
        float d = dot(p - s, p - s);
        if (d < d1) { d1 = d; best = g; bestSeed = s; }
    }
    // distance to the bisector with every other neighbour = distance to the crack
    edge = 1e9;
    for (int y = -1; y <= 1; y++) for (int x = -1; x <= 1; x++) {
        vec2 g = base + vec2(x, y);
        if (g == best) continue;
        vec2 s = seedOf(g);
        vec2 mid = 0.5 * (s + bestSeed);
        vec2 n = normalize(s - bestSeed);
        edge = min(edge, dot(mid - p, n));
    }
    return best;
}

// how one shard moves: scale about the cursor (depth), turn about its seed, drift outward
struct Shard { float s; float rot; vec2 off; float fade; };
Shard shardOf(vec2 g, float e) {
    vec2 q = seedOf(g);
    vec2 d = q - cursor;
    float r = length(d);
    vec2 dir = r > 0.001 ? d / r : vec2(0.0, -1.0);
    float z = 0.15 + 0.85 * hash1(g + 3.1);
    float blast = smoothstep(hole * 1.35, hole * 0.35, r);   // the cells over the rift are blown away
    Shard sh;
    sh.s = 1.0 - e * (0.06 + 0.30 * z + 0.55 * blast);
    sh.rot = e * (hash1(g + 7.7) - 0.5) * (0.35 + 1.6 * blast);
    sh.off = dir * e * (18.0 + 90.0 * z + 420.0 * blast) + vec2(0.0, e * e * 60.0 * blast);
    sh.fade = 1.0 - smoothstep(0.35, 1.0, e * blast);
    return sh;
}

vec2 rot2(vec2 v, float a) { float c = cos(a), s = sin(a); return vec2(c * v.x - s * v.y, s * v.x + c * v.y); }

vec3 voidColour(vec2 p, float open) {
    vec2 v = (p - cursor) / size.y;
    float r = length(v) + 1e-4;
    float a = atan(v.y, v.x);
    // a tunnel: noise in (angle, log radius) that streams inward
    float tunnel = fbm(vec2(a * 2.2 + time * 0.15, log(r) * 2.6 - time * 0.9));
    float swirl = fbm(vec2(a * 3.0 - time * 0.25 + r * 4.0, r * 6.0 - time * 0.4));
    vec3 col = mix(accent2.rgb, accent.rgb, smoothstep(0.25, 0.85, tunnel));
    col *= 0.25 + 1.1 * swirl * swirl;
    // light streaks flying out of the rift
    float bins = 90.0;
    float id = floor((a + 3.14159) / 6.28318 * bins);
    float lane = fract((a + 3.14159) / 6.28318 * bins) - 0.5;
    float star = step(0.82, hash1(vec2(id, 1.0)));
    float pos = fract(log(r) * 0.9 - time * (0.6 + hash1(vec2(id, 2.0))) + hash1(vec2(id, 3.0)));
    float streak = star * smoothstep(0.12, 0.0, abs(lane)) * smoothstep(0.0, 0.08, pos) * smoothstep(0.35, 0.08, pos);
    col += vec3(streak) * 0.9 * mix(vec3(1.0), accent.rgb, 0.4);
    // the hot core of the rift
    float core = exp(-r * 9.0);
    col += accent.rgb * core * 1.6 + vec3(core * core) * 0.8;
    col *= 0.15 + 0.85 * open;
    return col * smoothstep(1.6, 0.0, r);
}

void main() {
    vec2 P = qt_TexCoord0 * size;
    float p = clamp(progress, 0.0, 1.0);
    float maxR = length(size);
    vec2 toC = P - cursor;
    float rC = length(toC);

    // impact: the shockwave ring bends and splits the picture as it passes
    float ringR = smoothstep(0.0, 0.5, p) * maxR * 0.9;
    float ring = exp(-pow((rC - ringR) / 70.0, 2.0)) * (1.0 - smoothstep(0.25, 0.55, p));
    vec2 rdir = rC > 0.001 ? toC / rC : vec2(0.0);

    float e = smoothstep(0.18, 1.0, p);
    e = 1.0 - pow(1.0 - e, 3.0);   // ease out

    // find the front-most shard covering this pixel
    float approxS = 1.0 - e * 0.3;
    vec2 approx = cursor + (P - cursor) / approxS;
    vec2 base = floor(approx / cell);
    float bestS = -1.0; vec2 bestP0 = P; float bestEdge = 1e9; float bestFade = 1.0; float bestRot = 0.0;
    int reach = e > 0.001 ? 2 : 0;
    for (int y = -2; y <= 2; y++) for (int x = -2; x <= 2; x++) {
        if (abs(x) > reach || abs(y) > reach) continue;
        vec2 g = base + vec2(x, y);
        Shard sh = shardOf(g, e);
        if (sh.s <= bestS || sh.fade <= 0.0) continue;
        vec2 q = seedOf(g);
        vec2 p0 = rot2((P - sh.off - cursor) / sh.s + cursor - q, -sh.rot) + q;
        float edge;
        vec2 owner = nearestCell(p0, edge);
        if (owner != g) continue;
        bestS = sh.s; bestP0 = p0; bestEdge = edge; bestFade = sh.fade; bestRot = sh.rot;
    }

    vec3 behind = voidColour(P, e);
    if (bestS < 0.0) { fragColor = vec4(behind, 1.0) * qt_Opacity; return; }

    // the shard's picture, split into colour channels by the shockwave and by how far it has moved
    vec2 uv = bestP0 / size;
    float split = (ring * 14.0 + e * 5.0 * (1.0 - bestS) * 4.0) / size.x;
    vec2 sd = rdir * split - rdir * ring * 18.0 / size.x;
    vec3 pic;
    pic.r = texture(source, uv + sd).r;
    pic.g = texture(source, uv - rdir * ring * 18.0 / size.x).g;
    pic.b = texture(source, uv - sd - rdir * ring * 36.0 / size.x).b;

    // depth: farther shards are darker and bluer, tilted ones catch light on one side
    float depth = 1.0 - bestS;
    float tilt = 0.5 + 0.5 * sin(bestRot * 4.0 + bestP0.x * 0.002);
    pic *= 1.0 - depth * 0.9;
    pic = mix(pic, pic * vec3(0.7, 0.8, 1.15), depth);
    pic += accent.rgb * pow(tilt, 6.0) * e * 0.35;

    // the cracks: thin bright lines that race out from the cursor, glowing in the accent colour
    float crackReach = smoothstep(0.0, 0.22, p) * maxR;
    float crackOn = smoothstep(crackReach, crackReach - 120.0, length(bestP0 - cursor));
    float line = smoothstep(2.2, 0.0, bestEdge) * crackOn;
    float glow = smoothstep(14.0, 0.0, bestEdge) * crackOn * (0.4 + 0.6 * e);
    pic = mix(pic, vec3(1.0), line * 0.85);
    pic += accent.rgb * glow * 0.9;
    // a lit bevel along each shard's edge once it has come apart
    pic += vec3(smoothstep(5.0, 0.0, bestEdge) * e * 0.5);

    // white flash of the impact
    pic += vec3(ring * 0.35);

    vec3 col = mix(behind, pic, bestFade);
    fragColor = vec4(col, 1.0) * qt_Opacity;
}
