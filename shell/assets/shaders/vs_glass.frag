#version 440
// Liquid glass (the Apple kind): a thick clear slab over the live backdrop. Not acrylic, not a blur.
//  1 SDF       a rounded box's signed distance drives everything below
//  2 refract   the backdrop is sampled with an offset along the edge normal (the SDF gradient) that grows toward the
//              rim on a lens curve: the middle is untouched, the rim bends the picture hard, like a glass bead.
//              R, G and B bend by slightly different amounts (chromatic aberration)
//  3 blur      none by default; `frost` adds at most a 5-tap softening
//  4 rim       a thin specular edge, brightest where the normal faces the light (top-left), fading away from it
//  5 depth     a soft white glow inside the lit edge, a faint dark shade inside the opposite edge
//  6 tint      a few % of colour; the picture through it gets a touch more saturation and brightness
//  + reflect   the rim also reflects the scene: a mirrored, offset copy of the backdrop, weighted by Fresnel
// The backdrop is a texture the app renders itself (the settings window's own background video, via a
// ShaderEffectSource): it never captures the desktop behind the window.
// Build: qsb --glsl "100es,120,150" --hlsl 50 --msl 12 -o vs_glass.frag.qsb vs_glass.frag

layout(location = 0) in vec2 qt_TexCoord0;
layout(location = 0) out vec4 fragColor;

layout(std140, binding = 0) uniform buf {
    mat4 qt_Matrix;
    float qt_Opacity;
    vec2 size;        // the glass, px
    vec2 origin;      // its top-left in the backdrop, px
    vec2 srcSize;     // the backdrop, px
    float radius;     // corner radius, px
    float bezel;      // rim width: how far in from the edge the glass is curved, px
    float refraction; // how far the rim bends the picture, px
    float frost;      // 0..1, extra softening (0 = none)
    vec2 light;       // direction the light comes from, screen space (-x = left, -y = top)
    vec4 tint;        // colour + amount (0.05 .. 0.12 is glass; more is a panel)
    float reflection; // 0..1, the scene reflected in the rim
    float glow;       // 0..1, inner glow / inner shade strength
    float clear;      // 1: the window is see-through, only the rim is drawn (the real desktop shows in the middle)
};
layout(binding = 1) uniform sampler2D src;

float box(vec2 p, vec2 b, float r) {
    vec2 q = abs(p) - b + r;
    return min(max(q.x, q.y), 0.0) + length(max(q, 0.0)) - r;
}

vec3 tap(vec2 px) {
    vec2 uv = clamp(px / srcSize, vec2(0.001), vec2(0.999));
    vec3 c = texture(src, uv).rgb;
    if (frost <= 0.001)
        return c;
    vec2 o = (1.0 + frost * 4.0) / srcSize;
    return c * 0.4
        + (texture(src, clamp(uv + vec2(o.x, 0.0), 0.001, 0.999)).rgb + texture(src, clamp(uv - vec2(o.x, 0.0), 0.001, 0.999)).rgb
         + texture(src, clamp(uv + vec2(0.0, o.y), 0.001, 0.999)).rgb + texture(src, clamp(uv - vec2(0.0, o.y), 0.001, 0.999)).rgb) * 0.15;
}

vec3 saturate3(vec3 c, float k) {
    float l = dot(c, vec3(0.2126, 0.7152, 0.0722));
    return mix(vec3(l), c, k);
}

void main() {
    vec2 px = qt_TexCoord0 * size;
    vec2 h = size * 0.5;
    vec2 p = px - h;
    float r = min(radius, min(h.x, h.y));
    float d = box(p, h, r);                       // < 0 inside
    float alpha = clamp(0.5 - d, 0.0, 1.0);
    if (alpha <= 0.0) { fragColor = vec4(0.0); return; }

    // 2 the edge normal from the SDF gradient
    vec2 e = vec2(0.5, 0.0);
    vec2 n = vec2(box(p + e.xy, h, r) - box(p - e.xy, h, r), box(p + e.yx, h, r) - box(p - e.yx, h, r));
    n /= max(length(n), 1e-4);

    // s: 1 on the edge, 0 at the inner end of the rim. Lens height z = (1 - s^4)^(1/4) (a squircle bead); the
    // bend follows its slope, so it is ~0 in the middle and climbs steeply into the last pixels of the rim.
    float s = clamp(1.0 + d / max(bezel, 1.0), 0.0, 1.0);
    float slope = pow(s, 3.0) / pow(max(1.0 - pow(s, 4.0), 0.02), 0.75);
    float bend = refraction * clamp(slope, 0.0, 6.0) / 6.0;

    vec2 at = origin + px;
    vec2 k = -n * bend;                           // pull the picture in from outside the edge: it magnifies
    vec3 col = vec3(tap(at + k * 1.10).r, tap(at + k).g, tap(at + k * 0.90).b);

    // reflection: what is in front of the glass, mirrored, seen at grazing angles on the rim
    float fres = pow(s, 3.0);
    vec2 mir = vec2(at.x + n.x * (bezel * 2.0 + bend), srcSize.y - at.y - n.y * bezel * 3.0);
    vec3 refl = tap(mir);
    col = mix(col, refl * 1.15, clamp(reflection * fres * 0.6, 0.0, 1.0));

    // 6 the picture through glass is a little clearer and brighter, then a few % of tint
    col = saturate3(col, 1.18) * 1.06 + 0.012;
    col = mix(col, tint.rgb, tint.a);

    // 4 specular rim: thin and bright on the edge facing the light, fading round to the far side
    float hl = 0.0;
    vec2 L = normalize(light);
    float facing = dot(n, L);                     // 1 where the edge faces the light
    float lit = clamp(facing * 0.5 + 0.5, 0.0, 1.0);
    float edge = 1.0 - clamp(-d / 1.6, 0.0, 1.0); // the outermost ~1.5px
    float hair = 1.0 - clamp(abs(-d - 2.5) / 1.2, 0.0, 1.0); // a second, finer line just inside it
    hl += edge * (0.10 + 0.85 * pow(lit, 3.0));
    hl += hair * 0.25 * pow(lit, 6.0);
    hl += pow(max(facing, 0.0), 8.0) * pow(s, 2.2) * 0.45;      // the wide glint on that corner

    // 5 depth: white glow inside the lit edge, a faint dark shade inside the opposite one
    hl += glow * 0.22 * pow(s, 2.2) * pow(lit, 2.0);
    col *= 1.0 - glow * 0.35 * pow(s, 1.6) * pow(1.0 - lit, 2.0);
    // the light passing through the slab catches the far edge from inside
    hl += pow(max(-facing, 0.0), 10.0) * pow(s, 3.0) * 0.22;

    // see-through: the middle is only a few % of tint over the real desktop; the rim fades in to the bent picture
    float w = smoothstep(0.0, 0.55, s);
    float A = mix(1.0, max(w, tint.a * 1.6), clear);
    vec3 rgb = mix(mix(tint.rgb, col, w), col, 1.0 - clear) * A;
    vec4 o = vec4(rgb, A);
    o += vec4(vec3(hl), hl * clear);
    fragColor = clamp(o, 0.0, 1.0) * alpha * qt_Opacity;
}
