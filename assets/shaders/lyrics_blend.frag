#version 440

layout(location = 0) in vec2 qt_TexCoord0;
layout(location = 0) out vec4 fragColor;

layout(std140, binding = 0) uniform buf {
    mat4 qt_Matrix;
    float qt_Opacity;
    vec4 maskStops;   // x: topSolid, y: midBottom, z: controlsFade, w: fullFadeStart
    float viewHeight; // unpadded LyricsColumn height
    float padY;       // vertical bleed padding (12px)
    float maskOpen;   // 0 = controls visible, 1 = iOS idle full-height lyrics
    float leave;      // 0..1 while a wave from the cover washes the old song's lines away
    float arrive;     // 0..1 while one brings the new lines in; 1 at rest
    float seed;       // a different wave every time
    vec2 em;          // one font size in uv
    float emPixels;   // and in texture pixels
};

layout(binding = 1) uniform sampler2D source;

// Linear ramps show a visible edge where they start and end. This one has zero slope
// and zero curvature at both ends (smootherstep), so no edge can be seen.
float ease(float t) {
    t = clamp(t, 0.0, 1.0);
    return t * t * t * (t * (t * 6.0 - 15.0) + 10.0);
}

float hash(vec2 p) {
    vec3 q = fract(vec3(p.xyx) * 0.1031);
    q += dot(q, q.yzx + 33.33);
    return fract((q.x + q.y) * q.z);
}

float noise(vec2 p) {
    vec2 i = floor(p);
    vec2 f = fract(p);
    f = f * f * f * (f * (f * 6.0 - 15.0) + 10.0);
    return mix(mix(hash(i), hash(i + vec2(1.0, 0.0)), f.x),
               mix(hash(i + vec2(0.0, 1.0)), hash(i + vec2(1.0, 1.0)), f.x), f.y);
}

const int TAPS = 16;
const float GOLDEN_ANGLE = 2.39996323;

// The lines while the wave crosses them: dragged along and out of focus behind it when
// leaving, flowing into place and lighting up under its crest when arriving.
vec4 washed(vec2 uv) {
    bool leaving = leave > 0.0;
    float wave = leaving ? leave : arrive;
    vec2 at = uv / em;
    float n = noise(at * vec2(0.10, 0.22) + seed) * 0.65 + noise(at * vec2(0.27, 0.5) - seed) * 0.35;
    const float soft = 0.5;
    float reach = uv.x * 0.62 + n * 0.38;
    float passed = smoothstep(reach, reach + soft, wave * (1.0 + soft));
    float shown = leaving ? 1.0 - passed : passed;
    float off = 1.0 - shown;

    vec2 sway = vec2(noise(at * 0.35 + 11.0 + seed), noise(at * 0.35 + 23.0 - seed)) - 0.5;
    vec2 drag = leaving ? vec2(1.5, 0.55) : vec2(-1.7, -0.35);
    vec2 from = uv - (drag * off * off + sway * 1.3 * off) * em;

    // Each tap reads a mip level about as coarse as the gap between taps, so no dots show.
    float radius = 0.08 + 0.40 * off;
    float level = max(0.0, log2(max(1.0, radius * emPixels * 0.5)));
    vec4 soften = vec4(0.0);
    float total = 0.0;
    for (int i = 0; i < TAPS; ++i) {
        float r = sqrt((float(i) + 0.5) / float(TAPS));
        float weight = exp(-1.6 * r * r);
        float a = float(i) * GOLDEN_ANGLE;
        soften += texture(source, from + vec2(cos(a), sin(a)) * r * radius * em, level) * weight;
        total += weight;
    }
    soften /= total;
    float crest = 4.0 * shown * off * (leaving ? 0.35 : 1.0);
    vec4 c = mix(texture(source, from), soften, smoothstep(0.0, 0.35, off));
    // Nothing is drawn left of this view, so fade there instead of cutting letters off.
    float inside = mix(1.0, smoothstep(0.0, em.x * 1.3, uv.x), smoothstep(0.0, 0.25, off));
    return (c * shown * (1.0 + 1.5 * crest) + soften * crest * 0.55) * inside;
}

void main() {
    float viewY = qt_TexCoord0.y * (viewHeight + padY * 2.0) - padY;
    float topSolid = max(maskStops.x, 1.0);

    float mask = 1.0;
    if (viewY <= 0.0) {
        mask = 0.0;
    } else if (viewY < topSolid) {
        mask = ease(viewY / topSolid);
    } else if (viewY <= maskStops.y) {
        mask = 1.0;
    } else if (viewY <= maskStops.z) {
        float span = max(maskStops.z - maskStops.y, 1.0);
        mask = mix(1.0, maskOpen, ease((viewY - maskStops.y) / span));
    } else if (viewY <= maskStops.w) {
        mask = maskOpen;
    } else {
        float tail = max(viewHeight - maskStops.w, 1.0);
        mask = maskOpen * ease((viewHeight - viewY) / tail);
    }

    vec4 c = leave > 0.0 || arrive < 1.0 ? washed(qt_TexCoord0) : texture(source, qt_TexCoord0);
    fragColor = vec4(c.rgb * mask * qt_Opacity, 0.0);
}
