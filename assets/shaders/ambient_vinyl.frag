#version 440
layout(location = 0) in vec2 qt_TexCoord0;
layout(location = 0) out vec4 fragColor;
layout(std140, binding = 0) uniform buf {
    mat4 qt_Matrix;
    float qt_Opacity;
    vec2 size;      // item size in px
    float turn;     // radians
    float change;   // 0 to 1 from the last cover to this one
};
layout(binding = 1) uniform sampler2D before;
layout(binding = 2) uniform sampler2D after;

float hash(float n) {
    return fract(sin(n * 91.3458) * 47453.5453);
}
float ring(float x) {
    float i = floor(x);
    float f = fract(x);
    return mix(hash(i), hash(i + 1.0), f * f * (3.0 - 2.0 * f));
}
vec3 cover(vec2 p, float level) {
    return mix(textureLod(before, p, level).rgb, textureLod(after, p, level).rgb,
               smoothstep(0.0, 1.0, change));
}

void main() {
    // The record fills 92% of the item; the rest is for its shadow.
    vec2 p = (qt_TexCoord0 - 0.5) * 2.0 / 0.92;
    float r = length(p);
    float px = 2.0 / (0.92 * min(size.x, size.y));
    float angle = atan(p.y, p.x);
    vec3 tint = cover(vec2(0.5), 7.0);

    // Vinyl: bands of songs, each made of fine grooves.
    float bands = ring(r * 13.0 + 3.0);
    float fade = clamp(0.004 / px, 0.0, 1.0);
    float grooves = mix(0.5, ring(r * 170.0), fade);
    float gap = 0.0;
    for (int i = 0; i < 4; ++i) {
        float at = 0.505 + 0.112 * float(i) + 0.03 * hash(float(i) + 2.0);
        gap = max(gap, 1.0 - smoothstep(0.0015, 0.0045 + px, abs(r - at)));
    }
    vec3 color = vec3(0.020, 0.020, 0.023) + 0.014 * grooves + 0.010 * bands;

    // Light stays put while the record turns under it, spread by the grooves into two fans.
    float fan = pow(abs(cos(angle + 0.72)), 26.0) + 0.45 * pow(abs(cos(angle - 0.62)), 60.0);
    float slight = 0.88 + 0.12 * sin((angle - turn) * 3.0 + r * 9.0);
    float shine = fan * slight * (0.55 + 0.45 * grooves) * (0.6 + 0.4 * bands) * (1.0 - 0.75 * gap);
    color += shine * (vec3(0.20) + 0.42 * tint);
    color *= 1.0 - 0.45 * gap;

    // Outer lip.
    float lip = 1.0 - smoothstep(0.0, 0.008, abs(r - 0.990));
    color += lip * (0.05 + 0.20 * fan);

    // The cover as the label, turning.
    float labelR = 0.375;
    float c = cos(-turn);
    float s = sin(-turn);
    vec2 q = mat2(c, s, -s, c) * p / labelR;
    float onLabel = 1.0 - smoothstep(labelR - px, labelR + px, r);
    vec3 label = cover(clamp(q * 0.5 + 0.5, vec2(0.0), vec2(1.0)), max(0.0, log2(px * 512.0 / labelR) - 1.0));
    label *= 0.90 + 0.16 * fan;
    label *= 1.0 - 0.5 * smoothstep(0.93, 1.0, r / labelR);
    color = mix(color, label, onLabel);
    float edge = 1.0 - smoothstep(0.0, 0.004 + px, abs(r - labelR - 0.006));
    color = mix(color, vec3(0.012), 0.8 * edge);

    // Spindle.
    float hole = 1.0 - smoothstep(0.022 - px, 0.022 + px, r);
    float metal = 0.35 + 0.5 * clamp(0.5 - 14.0 * (p.x + p.y), 0.0, 1.0);
    float pin = 1.0 - smoothstep(0.016 - px, 0.016 + px, r);
    color = mix(color, vec3(0.01), hole);
    color = mix(color, vec3(metal), pin);

    float disc = 1.0 - smoothstep(1.0 - px, 1.0 + px, r);
    float shadow = 0.55 * (1.0 - smoothstep(0.90, 1.085, r));
    fragColor = vec4(color * disc, disc + shadow * (1.0 - disc)) * qt_Opacity;
}
