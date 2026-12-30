// The progress bar of Music on macOS 15: plain see-through white, brighter up to the knob.
#version 440
layout(location = 0) in vec2 qt_TexCoord0;
layout(location = 0) out vec4 fragColor;
layout(std140, binding = 0) uniform buf {
    mat4 qt_Matrix;
    float qt_Opacity;
    vec2 size;
    float barHeight;
    float progress;
    float trackAlpha;
    float fillAlpha;
};
void main() {
    vec2 p = qt_TexCoord0 * size;
    vec2 pixel = max(fwidth(p), vec2(0.001));
    float r = barHeight * 0.5;
    vec2 c = vec2(clamp(p.x, r, max(r, size.x - r)), size.y * 0.5);
    float pill = clamp(0.5 - (length(p - c) - r) / pixel.y, 0.0, 1.0);
    float fill = clamp(0.5 - (p.x - clamp(progress, 0.0, 1.0) * size.x) / pixel.x, 0.0, 1.0);
    fragColor = vec4(mix(trackAlpha, fillAlpha, fill) * pill * qt_Opacity);
}
