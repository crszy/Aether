#version 440
// VFX art for the VS menu, made to sit on anything: much of the art folder is a glow painted on black (or on a
// dark blob), so black becomes see-through and the light stays, like a screen blend. Art that already has
// transparency keeps it.
// Build: qsb --glsl "100es,120,150" --hlsl 50 --msl 12 -o vs_key.frag.qsb vs_key.frag
layout(location = 0) in vec2 qt_TexCoord0;
layout(location = 0) out vec4 fragColor;
layout(std140, binding = 0) uniform buf {
    mat4 qt_Matrix;
    float qt_Opacity;
    float gain;       // how hard the black is cut away (1 = by brightness)
};
layout(binding = 1) uniform sampler2D source;
void main() {
    vec4 c = texture(source, qt_TexCoord0);          // premultiplied
    vec3 rgb = c.a > 0.0 ? c.rgb / c.a : vec3(0.0);
    float m = max(rgb.r, max(rgb.g, rgb.b));
    float a = c.a * clamp(pow(m, 1.4) * gain, 0.0, 1.0);
    fragColor = vec4(rgb * a, a) * qt_Opacity;
}
