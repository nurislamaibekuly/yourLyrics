// Progressive blur for the sheet header (iOS-style scroll edge effect).
// Blends the sharp content and three uniformly blurred copies by height:
// heaviest at the top edge, sharp at the bottom. Composites over the sheet
// colour, adds a light tint under the title and clips the rounded corners.
#version 440
#extension GL_GOOGLE_include_directive : enable
layout(location = 0) in vec2 qt_TexCoord0;
layout(location = 0) out vec4 fragColor;
layout(std140, binding = 0) uniform buf {
    mat4 qt_Matrix;
    float qt_Opacity;
    vec4 bgColor;
    vec2 itemSize;
    float tint;
    float cornerRadius;
};
layout(binding = 1) uniform sampler2D level0; // sharp
layout(binding = 2) uniform sampler2D level1; // light blur
layout(binding = 3) uniform sampler2D level2; // medium blur
layout(binding = 4) uniform sampler2D level3; // heavy blur
#include "continuous_corner.glsl"

void main()
{
    vec2 uv = qt_TexCoord0;

    // 0 at the bottom edge, 1 through the top fifth.
    float amount = 1.0 - smoothstep(0.18, 1.0, uv.y);
    float level = amount * 3.0;
    vec4 a, b;
    float t;
    if (level < 1.0) {
        a = texture(level0, uv); b = texture(level1, uv); t = level;
    } else if (level < 2.0) {
        a = texture(level1, uv); b = texture(level2, uv); t = level - 1.0;
    } else {
        a = texture(level2, uv); b = texture(level3, uv); t = level - 2.0;
    }
    vec4 c = mix(a, b, t);

    vec3 rgb = c.rgb + bgColor.rgb * (1.0 - c.a);
    rgb = mix(rgb, bgColor.rgb, tint * (1.0 - smoothstep(0.0, 0.6, uv.y)));

    vec2 p = uv * itemSize;
    // The sheet goes on below this strip, so the curve has all the room it needs.
    float d = cornerDistance(vec2(min(p.x, itemSize.x - p.x), p.y), vec2(itemSize.x * 0.5, 10000.0), cornerRadius);
    float coverage = clamp(0.5 - d, 0.0, 1.0);

    // The bottom is already the sharp copy; fade the last few pixels anyway.
    float alpha = 1.0 - smoothstep(0.92, 1.0, uv.y);
    fragColor = vec4(rgb, 1.0) * coverage * alpha * qt_Opacity;
}
