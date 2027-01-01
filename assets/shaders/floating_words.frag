#version 440
// Lyrics over other apps. The lyrics view only adds light, which can't be seen on a light
// capsule, so here that light becomes letters in a colour. They end where the capsule does.
layout(location = 0) in vec2 qt_TexCoord0;
layout(location = 0) out vec4 fragColor;
layout(std140, binding = 0) uniform buf {
    mat4 qt_Matrix;
    float qt_Opacity;
    float high; // of this view
    vec2 rows;  // top and bottom of the capsule
    float soft; // how far the letters fade before it ends
    vec4 ink;
};
layout(binding = 1) uniform sampler2D source;

void main() {
    vec4 c = texture(source, qt_TexCoord0);
    float y = qt_TexCoord0.y * high;
    float shown = smoothstep(rows.x, rows.x + soft, y) * (1.0 - smoothstep(rows.y - soft, rows.y, y));
    float words = clamp(max(max(c.r, c.g), max(c.b, c.a)), 0.0, 1.0);
    fragColor = vec4(ink.rgb, 1.0) * (pow(words, 0.86) * shown * qt_Opacity);
}
