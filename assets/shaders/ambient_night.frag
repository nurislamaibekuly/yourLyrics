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
// Peaks with sharp crests.
float ridge(float x, float seed) {
    float sum = 0.0;
    float weight = 0.55;
    float scale = 2.2;
    for (int i = 0; i < 4; ++i) {
        float n = 1.0 - abs(2.0 * noise(vec2(x * scale, seed + 9.0 * float(i))) - 1.0);
        sum += weight * n * n;
        weight *= 0.45;
        scale *= 2.3;
    }
    return sum;
}

// Everything above the water, `up` counted from the bottom of the window.
vec3 scene(vec2 p, float up, float shore, vec3 one, vec3 two) {
    vec3 color = mix(vec3(0.040, 0.085, 0.150), vec3(0.004, 0.007, 0.022), smoothstep(shore, 0.95, up));

    // The sky turns slowly around a point above the window.
    float t = time * 0.0022;
    vec2 pole = vec2(p.x, 1.0 - up) - vec2(0.18, -0.35);
    vec2 sky = mat2(cos(t), sin(t), -sin(t), cos(t)) * pole;
    float haze = smoothstep(shore, shore + 0.30, up);
    float s = 0.55 * stars(sky, 24.0, 0.10, 0.0011) + 1.4 * stars(sky + 8.1, 9.0, 0.11, 0.0018);
    float band = exp(-pow((sky.y - 0.55 - 0.35 * sky.x) * 3.4, 2.0));
    s += 0.35 * band * stars(sky + 1.9, 90.0, 0.16, 0.0006);
    color += vec3(0.90, 0.94, 1.0) * s * haze;

    // Curtains of light: a crisp lower hem, with rays climbing from it.
    for (int i = 0; i < 3; ++i) {
        float k = float(i);
        float x = p.x + 0.22 * sin(p.x * 1.3 + time * 0.045 + k * 2.4) + 0.07 * sin(p.x * 3.7 - time * 0.06 + k);
        float hem = shore + 0.20 + 0.13 * k + 0.09 * sin(x * (2.1 - 0.4 * k) + time * 0.034 + k * 2.7)
                  + 0.035 * sin(x * 5.3 - time * 0.049 + k * 1.3);
        float h = up - hem;
        float lit = smoothstep(0.20, 0.72, noise(vec2(x * 1.1 + k * 4.7, time * 0.022 + k * 7.0)));
        float rays = noise(vec2(x * 22.0 + 2.0 * noise(vec2(x * 3.0, time * 0.05)), time * 0.13 + k * 5.0));
        rays = 0.35 + 0.65 * rays * rays + 0.22 * noise(vec2(x * 75.0, time * 0.22 + k * 3.0));
        float body = smoothstep(-0.008, 0.012, h) * exp(-max(h, 0.0) * (7.5 - 1.2 * k));
        float rim = exp(-h * h * 2600.0);
        float spill = exp(-abs(h) * 9.0);
        vec3 c = mix(one, two, clamp(h * 4.0 + 0.30 * k, 0.0, 1.0));
        float strength = lit * (0.85 - 0.20 * k) * smoothstep(0.35, 1.0, open);
        strength *= 1.0 - 0.35 * exp(-pow((up - 0.54) * 6.0, 2.0) - p.x * p.x * 1.5);
        color += c * strength * (body * rays + 0.22 * rim * rays + 0.07 * spill);
    }

    // Mountains, with a valley in the middle, hazy far away and black close by.
    float side = 0.30 + 0.70 * smoothstep(0.05, 0.80, abs(p.x));
    float soft = 1.2 / size.y;
    float far = shore + (0.045 + 0.215 * ridge(p.x + 4.0, 2.0)) * side;
    float near = shore + (0.012 + 0.150 * ridge(p.x * 1.2 + 11.0, 5.0)) * smoothstep(0.02, 0.75, abs(p.x + 0.12));
    vec3 rock = vec3(0.016, 0.030, 0.058) + one * 0.035;
    rock += one * 0.11 * exp(-max(far - up, 0.0) * 55.0);
    color = mix(color, rock, 1.0 - smoothstep(far - soft, far + soft, up));
    color = mix(color, vec3(0.003, 0.005, 0.012), 1.0 - smoothstep(near - soft, near + soft, up));
    return color;
}

// A cover colour at full strength: no grey in it.
vec3 glowing(vec3 c) {
    float top = max(c.r, max(c.g, c.b));
    float low = min(c.r, min(c.g, c.b));
    return (c - 0.8 * low) / max(top - 0.8 * low, 0.001);
}

void main() {
    float aspect = size.x / max(size.y, 1.0);
    vec2 uv = qt_TexCoord0;
    vec2 p = vec2((uv.x - 0.5) * aspect, uv.y);
    float up = 1.0 - uv.y;
    float low = (1.0 - open) * (1.0 - open);

    vec3 one = glowing(hue(vec2(0.28, 0.30)));
    vec3 two = glowing(hue(vec2(0.46, 0.76)));
    // The land and the water rise into view as the scene opens.
    float shore = 0.215 - 0.36 * low;

    vec3 color;
    if (up >= shore) {
        color = scene(p, up, shore, one, two);
    } else {
        // Still water, broken by small ripples that grow toward the viewer.
        float depth = shore - up;
        float wave = noise(vec2(p.x * 9.0, depth * 190.0 - time * 0.55)) - 0.5;
        float bend = wave * (0.002 + 0.085 * depth);
        vec2 q = vec2(p.x + bend, p.y);
        float mirror = shore + depth * 1.15 + bend * 0.5;
        color = scene(q, mirror, shore, one, two) * (0.95 - 1.1 * depth);
        color += vec3(0.005, 0.016, 0.034);
        color *= 0.90 + 0.35 * wave;
    }

    // The cover gives off its colours as the sky opens around it.
    float away = length(uv * size - art.xy - 0.5 * art.z) / art.z;
    color += mix(one, two, smoothstep(0.0, 1.1, away)) * 1.5 * low * exp(-away * away * 1.3);

    vec2 edge = abs(uv - 0.5) * 2.0;
    color *= 1.0 - 0.30 * smoothstep(0.6, 1.3, length(edge));
    color = 1.0 - exp(-color * 1.35);
    color += (hash(gl_FragCoord.xy) - 0.5) / 180.0;
    fragColor = vec4(clamp(color, 0.0, 1.0), 1.0) * qt_Opacity;
}
