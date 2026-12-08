#version 440

// Menu content seen through a morphing Liquid Glass droplet: the rendered
// menu rows are blurred and refracted toward the platter's rim, so while the
// droplet is still small and round the labels bend around its edge.

layout(location = 0) in vec2 qt_TexCoord0;
layout(location = 0) out vec4 fragColor;

layout(std140, binding = 0) uniform buf {
    mat4 qt_Matrix;
    float qt_Opacity;
    vec2 itemSize;      // layer size in logical px
    vec4 platterRect;   // x, y, w, h in layer-local logical px
    float platterRadius;
    float lens;         // 0..1 refraction strength
    float blurPx;       // blur radius in logical px
};

layout(binding = 1) uniform sampler2D source;

// Signed distance to a rounded rect (negative inside) and its outward normal.
vec3 roundedRectField(vec2 p) {
    vec2 halfSize = platterRect.zw * 0.5;
    vec2 q = p - (platterRect.xy + halfSize);
    float r = clamp(platterRadius, 0.0, min(halfSize.x, halfSize.y));
    vec2 d = abs(q) - halfSize + r;
    vec2 outside = max(d, vec2(0.0));
    float dist = length(outside) + min(max(d.x, d.y), 0.0) - r;
    vec2 n = length(outside) > 1e-4
        ? normalize(outside)
        : (d.x > d.y ? vec2(1.0, 0.0) : vec2(0.0, 1.0));
    return vec3(dist, n * sign(q + 1e-6));
}

vec4 sampleAt(vec2 p) {
    vec2 uv = p / max(itemSize, vec2(1.0));
    if (any(lessThan(uv, vec2(0.0))) || any(greaterThan(uv, vec2(1.0))))
        return vec4(0.0);
    return texture(source, uv);
}

void main() {
    vec2 p = qt_TexCoord0 * itemSize;
    vec3 field = roundedRectField(p);
    float inside = -field.x;

    // Rim refraction: within the lens band, pull content from further out
    // so it compresses and curves along the edge like a thick convex lens.
    float band = clamp(min(platterRect.z, platterRect.w) * 0.35, 10.0, 28.0);
    float rim = 1.0 - clamp(inside / band, 0.0, 1.0);
    float bend = lens * band * 0.85 * rim * rim;
    vec2 sp = p + field.yz * bend;

    vec4 c;
    if (blurPx > 0.05) {
        // 12-tap two-ring disc blur, Gaussian-ish weights
        float r = blurPx;
        c = sampleAt(sp) * 0.16;
        float wsum = 0.16;
        for (int i = 0; i < 6; ++i) {
            float a = float(i) * 1.0471976;
            vec2 o = vec2(cos(a), sin(a));
            c += sampleAt(sp + o * r * 0.5) * 0.10;
            c += sampleAt(sp + vec2(-o.y, o.x) * r) * 0.04;
            wsum += 0.14;
        }
        c /= wsum;
    } else {
        c = sampleAt(sp);
    }

    // Soften content right at the rim where the lens is strongest
    c *= mix(1.0, 1.0 - 0.45 * rim, lens);
    fragColor = c * qt_Opacity;
}
