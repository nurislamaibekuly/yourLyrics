#version 440
layout(location = 0) in vec2 qt_TexCoord0;
layout(location = 0) out vec4 fragColor;
layout(std140, binding = 0) uniform buf {
    mat4 qt_Matrix;
    float qt_Opacity;
    vec2 size;      // item size in px
    float time;     // seconds
    float change;   // 0 to 1 from the last cover to this one
    float open;     // 0 to 1 while the scene opens: the hills rise and the lights come up
    vec4 art;       // the cover in the player: left, top and size in px
};
layout(binding = 1) uniform sampler2D before;
layout(binding = 2) uniform sampler2D after;

float hash(vec2 p) {
    vec3 q = fract(vec3(p.xyx) * 0.1031);
    q += dot(q, q.yzx + 33.33);
    return fract((q.x + q.y) * q.z);
}
float noise(vec2 p) {
    vec2 i = floor(p);
    vec2 f = fract(p);
    f = f * f * (3.0 - 2.0 * f);
    return mix(mix(hash(i), hash(i + vec2(1.0, 0.0)), f.x),
               mix(hash(i + vec2(0.0, 1.0)), hash(i + vec2(1.0, 1.0)), f.x), f.y);
}
// A colour of the cover, bright enough to glow.
vec3 hue(vec2 at) {
    vec3 c = mix(textureLod(before, at, 6.0).rgb, textureLod(after, at, 6.0).rgb,
                 smoothstep(0.0, 1.0, change));
    float top = max(c.r, max(c.g, c.b));
    float low = min(c.r, min(c.g, c.b));
    vec3 vivid = (c - 0.75 * low) / max(top - 0.75 * low, 0.04);
    // A grey cover has no colour to give: use moonlight.
    return mix(vec3(0.45, 0.62, 1.0), vivid, smoothstep(0.03, 0.14, top - low));
}
float stars(vec2 p, float scale, float share, float radius) {
    vec2 g = p * scale;
    vec2 cell = floor(g);
    float seed = hash(cell);
    if (seed > share)
        return 0.0;
    vec2 at = vec2(hash(cell + 17.0), hash(cell + 43.0)) * 0.7 + 0.15;
    float d = length(fract(g) - at) / scale;
    float bright = 0.35 + 0.65 * hash(cell + 71.0);
    float twinkle = 0.78 + 0.22 * sin(time * (0.35 + 0.9 * hash(cell + 5.0)) + 40.0 * seed);
    float r = max(radius, 0.75 / size.y);
    return bright * twinkle * (exp(-d * d / (r * r)) + 0.10 * exp(-d / (r * 3.2)));
}
float ridge(float x, float seed) {
    return 0.55 * noise(vec2(x * 1.7, seed)) + 0.28 * noise(vec2(x * 4.1, seed + 9.0))
         + 0.12 * noise(vec2(x * 10.0, seed + 21.0)) + 0.05 * noise(vec2(x * 27.0, seed + 33.0));
}

void main() {
    float aspect = size.x / max(size.y, 1.0);
    vec2 uv = qt_TexCoord0;
    vec2 p = vec2((uv.x - 0.5) * aspect, uv.y);
    float up = 1.0 - uv.y;
    float low = (1.0 - open) * (1.0 - open);

    vec3 one = hue(vec2(0.28, 0.30));
    vec3 two = hue(vec2(0.72, 0.42));
    vec3 three = hue(vec2(0.46, 0.76));

    vec3 color = mix(vec3(0.030, 0.042, 0.090), vec3(0.006, 0.009, 0.026), smoothstep(0.1, 1.0, up));
    color += mix(one, three, 0.5) * 0.20 * exp(-pow(max(up - 0.16, 0.0) * 3.6, 1.4));

    // The sky turns slowly around a point above the window.
    float t = time * 0.0022;
    vec2 pole = p - vec2(0.18, -0.35 - 0.10 * (1.0 - open));
    vec2 sky = mat2(cos(t), sin(t), -sin(t), cos(t)) * pole;
    float haze = smoothstep(0.12, 0.5, up);
    float s = stars(sky, 30.0, 0.17, 0.0012) + 0.65 * stars(sky + 3.7, 56.0, 0.13, 0.0008)
            + 1.5 * stars(sky + 8.1, 11.0, 0.16, 0.0017);
    float band = exp(-pow((sky.y - 0.55 - 0.35 * sky.x) * 3.4, 2.0));
    s += 0.42 * band * stars(sky + 1.9, 100.0, 0.20, 0.0006);
    color += vec3(0.92, 0.95, 1.0) * s * haze;
    color += mix(two, vec3(0.6, 0.7, 1.0), 0.6) * 0.045 * band * (0.5 + noise(sky * 6.0)) * haze;

    // Two curtains of light in the cover's colours.
    for (int i = 0; i < 2; ++i) {
        float k = float(i);
        float x = p.x + 0.16 * sin(p.x * 1.6 + time * 0.050 + k * 2.1);
        float base = 0.36 + 0.13 * k + 0.10 * sin(x * (1.7 - 0.4 * k) + time * 0.037 + k * 3.0)
                   + 0.05 * sin(x * 3.9 - time * 0.052 + k);
        float h = up - base;
        float folds = 0.45 + 0.55 * noise(vec2(x * 7.0 + 0.8 * sin(time * 0.06 + x * 2.0), time * 0.09 + k * 11.0));
        folds *= 0.72 + 0.28 * noise(vec2(x * 34.0, time * 0.16 + k * 5.0));
        float glow = h > 0.0 ? exp(-h * (4.6 - 1.0 * k)) : exp(-h * h * 900.0);
        float where = smoothstep(0.05, 0.75, noise(vec2(x * 0.9 + k * 4.0, time * 0.024 + k * 7.0)));
        vec3 c = mix(k < 0.5 ? one : two, k < 0.5 ? two : three, clamp(h * 2.6, 0.0, 1.0));
        color += c * glow * folds * where * (0.50 - 0.16 * k) * smoothstep(0.35, 1.0, open);
    }

    // The cover gives off its colours as the sky opens around it.
    float away = length(uv * size - art.xy - 0.5 * art.z) / art.z;
    color += mix(one, two, smoothstep(0.0, 1.1, away)) * 1.5 * low * exp(-away * away * 1.3);

    // Hills, darker the closer they are.
    float farHill = -0.16 * low + 0.145 + 0.135 * ridge(p.x + 4.0, 2.0);
    float nearHill = -0.34 * low + 0.035 + 0.135 * ridge(p.x * 1.15 + 11.0, 5.0);
    float soft = 1.5 / size.y;
    color = mix(color, vec3(0.012, 0.017, 0.036) + one * 0.018, 1.0 - smoothstep(farHill - soft, farHill + soft, up));
    color = mix(color, vec3(0.003, 0.004, 0.010), 1.0 - smoothstep(nearHill - soft, nearHill + soft, up));

    color = 1.0 - exp(-color * 1.25);
    color += (hash(gl_FragCoord.xy) - 0.5) / 180.0;
    fragColor = vec4(clamp(color, 0.0, 1.0), 1.0) * qt_Opacity;
}
