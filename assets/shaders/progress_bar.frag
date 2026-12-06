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
    float r = barHeight * 0.5;
    vec2 c = vec2(clamp(p.x, r, max(r, size.x - r)), size.y * 0.5);
    float d = length(p - c) - r;
    float pillAlpha = 1.0 - smoothstep(-0.6, 0.6, d);
    float fillX = clamp(progress, 0.0, 1.0) * size.x;
    float fillMask = 1.0 - smoothstep(fillX - 0.6, fillX + 0.6, p.x);
    float alpha = trackAlpha + fillAlpha * fillMask;
    fragColor = vec4(vec3(alpha * pillAlpha * qt_Opacity), 0.0);
}
