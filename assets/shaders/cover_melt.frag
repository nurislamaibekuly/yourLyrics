// One cover melting into the next: the new one flows down over the old one behind a soft,
// uneven edge, while the old one is pulled down with it and goes out of focus.
#version 440
layout(location = 0) in vec2 qt_TexCoord0;
layout(location = 0) out vec4 fragColor;
layout(std140, binding = 0) uniform buf {
    mat4 qt_Matrix;
    float qt_Opacity;
    float progress;  // 0 = old cover, 1 = new cover
    float seed;      // a different edge every time
    vec2 fromCrop;   // the part of each picture that fills the square
    vec2 toCrop;
};
layout(binding = 1) uniform sampler2D from;
layout(binding = 2) uniform sampler2D to;

const int TAPS = 14;
const float GOLDEN_ANGLE = 2.39996323;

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

vec4 softly(sampler2D picture, vec2 uv, vec2 crop, float radius) {
    vec4 sum = vec4(0.0);
    for (int i = 0; i < TAPS; ++i) {
        float r = sqrt((float(i) + 0.5) / float(TAPS)) * radius;
        float a = float(i) * GOLDEN_ANGLE;
        vec2 at = clamp(uv + vec2(cos(a), sin(a)) * r, 0.0, 1.0);
        sum += texture(picture, (at - 0.5) * crop + 0.5);
    }
    return sum / float(TAPS);
}

void main() {
    vec2 uv = qt_TexCoord0;
    vec2 at = uv * vec2(3.2, 1.7) + vec2(seed, seed * 1.7);
    float n = noise(at) * 0.68 + noise(at * 2.3 + 7.0) * 0.32;
    float run = noise(vec2(uv.x * 4.5 + seed * 3.0, 1.5));

    // When the edge reaches this spot, 0..1, and how far it has got past it.
    const float soft = 0.42;
    float arrival = uv.y * 0.58 + n * 0.42;
    float mixed = smoothstep(arrival, arrival + soft, progress * (1.0 + soft));

    // Both ends of these are zero, so the picture is exactly the cover before and after.
    float gone = progress * progress;
    float left = (1.0 - progress) * (1.0 - progress);
    vec2 bend = (vec2(n, noise(at + 19.0)) - 0.5) * 0.10;
    vec2 fromUv = uv + bend * gone - vec2(0.0, gone * (0.10 + 0.24 * run));
    vec2 toUv = (uv - 0.5) * (1.0 - 0.07 * left) + 0.5 - bend * left - vec2(0.0, left * 0.08 * run);

    vec4 a = softly(from, fromUv, fromCrop, 0.030 * gone);
    vec4 b = softly(to, toUv, toCrop, 0.030 * left);
    vec4 c = mix(a, b, mixed);
    // A little light along the edge as it passes.
    c.rgb += c.rgb * mixed * (1.0 - mixed) * 0.55;
    fragColor = vec4(min(c.rgb, vec3(c.a)), c.a) * qt_Opacity;
}
