#version 440
// Dimmed text that takes on the colours behind it: white adds its light to them
// (plus-lighter), black darkens them, and the tones between do some of both.
layout(location = 0) in vec2 qt_TexCoord0;
layout(location = 0) out vec4 fragColor;
layout(std140, binding = 0) uniform buf {
    mat4 qt_Matrix;
    float qt_Opacity;
};
layout(binding = 1) uniform sampler2D source;
void main() {
    vec4 c = texture(source, qt_TexCoord0);
    float light = max(c.r, max(c.g, c.b));
    fragColor = vec4(c.rgb, max(c.a - light, 0.0)) * qt_Opacity;
}
