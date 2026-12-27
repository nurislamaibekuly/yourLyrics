#version 440
#extension GL_GOOGLE_include_directive : enable

layout(location = 0) in vec2 qt_TexCoord0;
layout(location = 0) out vec4 fragColor;

layout(std140, binding = 0) uniform buf {
    mat4 qt_Matrix;
    float qt_Opacity;
    vec2 size;
    vec2 boxSize;
    float radius;
    float blur;
    float spread;
    vec4 color;
};
#include "continuous_corner.glsl"

void main() {
    vec2 p = qt_TexCoord0 * size;
    vec2 halfBox = max(boxSize * 0.5 + vec2(spread), vec2(0.5));
    float d = roundedDistance(p - size * 0.5 + halfBox, halfBox * 2.0, radius + max(spread, 0.0));

    float halfBlur = max(blur * 0.6, 0.75);
    float t = clamp(0.5 - d / (halfBlur * 2.0), 0.0, 1.0);
    float a = t * t * (3.0 - 2.0 * t);

    fragColor = vec4(color.rgb * color.a, color.a) * (a * qt_Opacity);
}
