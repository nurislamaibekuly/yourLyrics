#version 440

layout(location = 0) in vec2 qt_TexCoord0;
layout(location = 0) out vec4 fragColor;

layout(std140, binding = 0) uniform buf {
    mat4 qt_Matrix;
    float qt_Opacity;
    vec2 size;
    float radius;
    float fadePx;
    float dpr;
};

layout(binding = 1) uniform sampler2D source;

void main() {
    vec2 s = max(size, vec2(1.0));
    vec2 p = qt_TexCoord0 * s;
    vec2 halfSize = s * 0.5;
    float r = clamp(radius, 0.0, min(halfSize.x, halfSize.y));

    vec2 q = abs(p - halfSize) - (halfSize - vec2(r));
    float d = length(max(q, 0.0)) + min(max(q.x, q.y), 0.0) - r;
    float aa = 0.65 / max(dpr, 1.0);
    float cornerAlpha = 1.0 - smoothstep(-aa, aa, d);

    float f = max(fadePx, 0.001);
    float topFade = clamp(p.y / f, 0.0, 1.0);
    float botFade = clamp((s.y - p.y) / f, 0.0, 1.0);
    float edgeFade = topFade * botFade;

    vec4 c = texture(source, qt_TexCoord0);
    fragColor = c * (cornerAlpha * edgeFade * qt_Opacity);
}
