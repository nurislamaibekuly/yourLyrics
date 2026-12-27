#version 440
#extension GL_GOOGLE_include_directive : enable
// A filled or outlined rectangle with continuous corners.
layout(location = 0) in vec2 qt_TexCoord0;
layout(location = 0) out vec4 fragColor;
layout(std140, binding = 0) uniform buf {
    mat4 qt_Matrix;
    float qt_Opacity;
    vec2 size;
    vec4 corners;    // top left, top right, bottom left, bottom right
    float margin;    // room around the rectangle for its soft edge
    float outline;
    vec4 outlineColor;
    vec4 stops;      // where the four colours sit, from top to bottom
    vec4 color0;
    vec4 color1;
    vec4 color2;
    vec4 color3;
};
#include "continuous_corner.glsl"

void main() {
    vec2 p = qt_TexCoord0 * (size + 2.0 * margin) - margin;
    float pixel = max(0.5 * (length(dFdx(p)) + length(dFdy(p))), 0.0001);
    bool left = p.x < size.x * 0.5;
    float d = roundedDistance(p, size, left ? corners.x : corners.y, left ? corners.z : corners.w);

    float y = p.y / max(size.y, 0.0001);
    vec4 fill = mix(color0, color1, clamp((y - stops.x) / max(stops.y - stops.x, 0.0001), 0.0, 1.0));
    fill = mix(fill, color2, clamp((y - stops.y) / max(stops.z - stops.y, 0.0001), 0.0, 1.0));
    fill = mix(fill, color3, clamp((y - stops.z) / max(stops.w - stops.z, 0.0001), 0.0, 1.0));

    if (outline > 0.0) {
        float line = clamp(0.5 + (d + outline) / pixel, 0.0, 1.0);
        fill = mix(fill, outlineColor + fill * (1.0 - outlineColor.a), line);
    }
    fragColor = fill * (clamp(0.5 - d / pixel, 0.0, 1.0) * qt_Opacity);
}
