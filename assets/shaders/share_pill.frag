#version 440

layout(location = 0) in vec2 qt_TexCoord0;
layout(location = 0) out vec4 fragColor;

layout(std140, binding = 0) uniform buf {
    mat4 qt_Matrix;
    float qt_Opacity;
    vec4 pillRect;        // xy: pill top-left in window coords, zw: pill size (logical px)
    vec4 bgRect;          // xy: backdrop top-left in window coords, zw: backdrop size (logical px)
    vec4 unselectedColor; // straight RGBA fill for unselected pill
    float topRadius;      // logical px (20 outer / 7 joined top)
    float bottomRadius;   // logical px (20 outer / 7 joined bottom)
    float maskAlpha;      // 0 = unselectedColor, 1 = screen-mapped live backdrop
    float rowAlpha;       // per-row entrance cascade alpha clamp(3 - 1.5*sp, 0..1)
    float hasBackdrop;    // 1.0 when backdropTex is valid, 0.0 fallback #5e5e66
    float dpr;            // devicePixelRatio for crisp sub-pixel AA
};

layout(binding = 1) uniform sampler2D backdropTex;

void main() {
    vec2 size = max(pillRect.zw, vec2(1.0));
    vec2 p = qt_TexCoord0 * size;
    vec2 halfSize = size * 0.5;
    vec2 rel = p - halfSize;

    // Independent top & bottom corner radii matching LyricsBlossom ShareOverlay
    // (20 px outer corners, 7 px inner joined corners).
    float maxR = min(halfSize.x, halfSize.y);
    float r = rel.y < 0.0 ? clamp(topRadius, 0.0, maxR) : clamp(bottomRadius, 0.0, maxR);

    vec2 q = abs(rel) - (halfSize - vec2(r));
    float d = length(max(q, 0.0)) + min(max(q.x, q.y), 0.0) - r;
    float aa = 0.65 / max(dpr, 1.0);
    float sdfAlpha = 1.0 - smoothstep(-aa, aa, d);

    if (sdfAlpha <= 0.0005 || rowAlpha <= 0.0005) {
        fragColor = vec4(0.0);
        return;
    }

    float m = clamp(maskAlpha, 0.0, 1.0);
    vec3 outRgb = unselectedColor.rgb;
    float outA = unselectedColor.a;

    if (m > 0.001) {
        vec3 bgRgb = vec3(0.3686, 0.3686, 0.4); // #5e5e66 fallback
        if (hasBackdrop > 0.5 && bgRect.z > 0.5 && bgRect.w > 0.5) {
            vec2 screenPos = pillRect.xy + p;
            vec2 bgUv = clamp((screenPos - bgRect.xy) / bgRect.zw, vec2(0.0), vec2(1.0));
            vec4 tex = texture(backdropTex, bgUv);
            bgRgb = tex.a > 0.001 ? (tex.rgb / tex.a) : tex.rgb;
        }
        // Subtle 0.85px inner glass rim highlight so selected backdrop pills stay
        // crisp and legible even against dark/moody album art.
        float innerEdge = smoothstep(-1.15, -0.15, d) * (1.0 - smoothstep(-0.15, 0.35, d));
        float topBias = mix(0.16, 0.07, clamp(qt_TexCoord0.y, 0.0, 1.0));
        bgRgb = mix(bgRgb, vec3(1.0), innerEdge * topBias);

        outRgb = mix(unselectedColor.rgb, bgRgb, m);
        outA = mix(unselectedColor.a, 1.0, m);
    }

    float finalA = outA * rowAlpha * sdfAlpha * qt_Opacity;
    fragColor = vec4(outRgb * finalA, finalA);
}
