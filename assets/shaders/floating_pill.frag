#version 440
#extension GL_GOOGLE_include_directive : enable
// The capsule behind floating lyrics, over the system's blur where there is one: a thin
// colour, or the cover's colours melted together.
layout(location = 0) in vec2 qt_TexCoord0;
layout(location = 0) out vec4 fragColor;
layout(std140, binding = 0) uniform buf {
    mat4 qt_Matrix;
    float qt_Opacity;
    vec2 size;      // of the capsule
    float margin;   // room around it for the shadow
    float radius;
    float melt;     // 1 = the cover's colours
    float edge;     // light along the rim
    vec4 fill;      // not premultiplied
};
layout(binding = 1) uniform sampler2D art;
#include "continuous_corner.glsl"

vec3 melted(vec2 uv) {
    vec3 sum = vec3(0.0);
    float total = 0.0;
    for (int i = 0; i < 24; ++i) {
        float t = (float(i) + 0.5) / 24.0;
        float angle = float(i) * 2.39996323;
        float weight = exp(-1.5 * t);
        vec2 at = clamp(uv + vec2(cos(angle), sin(angle)) * sqrt(t) * 0.3, 0.04, 0.96);
        sum += texture(art, at).rgb * weight;
        total += weight;
    }
    vec3 c = sum / total;
    float grey = dot(c, vec3(0.2126, 0.7152, 0.0722));
    c = max(vec3(0.0), mix(vec3(grey), c, 1.6));
    // Deep enough for white words, whatever the cover.
    grey = dot(c, vec3(0.2126, 0.7152, 0.0722));
    return c * min(1.0, 0.27 / max(grey, 0.001)) + 0.03;
}

void main() {
    vec2 p = qt_TexCoord0 * (size + 2.0 * margin) - margin;
    float pixel = max(0.5 * (length(dFdx(p)) + length(dFdy(p))), 0.0001);
    float d = roundedDistance(p, size, radius, radius);
    float inside = clamp(0.5 - d / pixel, 0.0, 1.0);
    vec3 c = melt > 0.5 ? melted(p / size) : fill.rgb;
    float rim = clamp(1.0 - abs(d + 0.5) / max(pixel, 0.75), 0.0, 1.0);
    // Light catches the top of the rim most, and the bottom a little.
    float y = clamp(p.y / size.y, 0.0, 1.0);
    rim *= edge * (0.3 + 0.7 * pow(1.0 - y, 1.5) + 0.2 * pow(y, 4.0));
    float shade = 0.26 * exp(-pow(max(0.0, roundedDistance(p - vec2(0.0, margin * 0.16), size, radius, radius)) / (margin * 0.42), 2.0));
    float a = fill.a * inside;
    vec4 body = vec4(c * a, a);
    body = vec4(vec3(rim), rim) * inside + body * (1.0 - rim * inside);
    fragColor = (body + vec4(0.0, 0.0, 0.0, shade * (1.0 - inside))) * qt_Opacity;
}
