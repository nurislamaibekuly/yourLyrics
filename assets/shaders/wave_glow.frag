#version 440
layout(location = 0) in vec2 qt_TexCoord0;
layout(location = 0) out vec4 fragColor;
layout(std140, binding = 0) uniform buf {
    mat4 qt_Matrix;
    float qt_Opacity;
    vec2 size;      // item size in px
    vec2 origin;    // where the wave starts, in px
    float corner;   // window corner radius in px
    float time;     // seconds since the start
    float travel;   // seconds the wave needs to cross the window
    float rim;      // strength of the light left around the edge
    float beat;     // loudness of the music, 0 to 1
    float bend;     // 1 while the source is the scene, blurred and pushed where the light passes
};
layout(binding = 1) uniform sampler2D source;

float hash(vec2 p) {
    return fract(sin(dot(p, vec2(12.9898, 78.233))) * 43758.5453);
}

// Smooth, slow variation from a few sines, so nothing looks mechanical.
float drift(vec2 p, float t) {
    return 0.5 + 0.25 * sin(p.x * 3.1 + t * 0.9 + sin(p.y * 2.3 - t * 0.6) * 1.4)
               + 0.25 * sin(p.y * 2.7 - t * 0.7 + sin(p.x * 1.9 + t * 0.5) * 1.6);
}

// Colours sit at fixed places around the window, yellow on the side of the button,
// and turn slowly. Towards the middle they melt into one another.
// `cooled` turns the yellows pink: dimmed yellow would be brown.
vec3 around(vec2 n, float turned, float cooled) {
    vec3 colors[6] = vec3[6](
        mix(vec3(1.00, 0.70, 0.10), vec3(1.00, 0.24, 0.46), cooled),
        mix(vec3(1.00, 0.44, 0.22), vec3(1.00, 0.24, 0.56), cooled), vec3(0.98, 0.34, 0.74),
        vec3(0.42, 0.44, 1.00), vec3(0.72, 0.36, 1.00), vec3(1.00, 0.24, 0.42));
    vec3 sum = vec3(0.0);
    float total = 0.0;
    for (int i = 0; i < 6; ++i) {
        float a = turned + float(i) * 1.04719755;
        float w = exp(3.6 * dot(n, vec2(cos(a), sin(a))));
        sum += colors[i] * w;
        total += w;
    }
    return sum / total;
}

float edgeDistance(vec2 p) {
    float r = min(corner, 0.5 * min(size.x, size.y));
    vec2 q = abs(p - 0.5 * size) - 0.5 * size + r;
    return r - length(max(q, 0.0)) - min(max(q.x, q.y), 0.0);
}

void main() {
    vec2 p = qt_TexCoord0 * size;
    vec2 away = p - origin;
    float dist = length(away);
    float reach = length(max(origin, size - origin));
    float span = clamp(dist / reach, 0.0, 1.0);

    // Time since the light came by here. It starts fast and slows down.
    float uneven = (drift(p / reach * 2.4, time * 2.0) - 0.5) * 0.20 * smoothstep(0.0, 0.4, span);
    float arrival = travel * (1.0 - sqrt(max(0.0, 1.0 - max(span + uneven, 0.0) * 0.90)));
    float age = time - arrival;
    float passed = max(age, 0.0);
    float soft = smoothstep(0.0, 0.08 + 0.09 * span, age);

    vec2 middle = 0.5 * size;
    vec2 n = (p - middle) / middle;
    n /= sqrt(dot(n, n) + 0.22);
    vec2 start = (origin - middle) / middle;
    float turned = atan(start.y, start.x) + time * 0.95 + (drift(n * 1.4, time) - 0.5) * 0.9;
    vec3 color = around(n, turned, 0.0);

    // A pale tint that fades from the middle, whitest where the light arrives,
    // and a strong burst of colour next to the button.
    vec3 inner = around(n, turned, smoothstep(0.02, 0.34, passed + 0.55 * span));
    vec3 pale = mix(inner, vec3(1.0), 0.12);
    vec3 light = pale * soft * (0.62 * exp(-passed * 4.6) + 0.34 * exp(-passed * 11.0));
    light += inner * soft * 1.7 * exp(-span * span * 22.0) * exp(-passed * 4.8);

    // What stays: colour hugging the edge, with no hard line.
    float edge = max(edgeDistance(p), 0.0);
    float unit = clamp(min(size.x, size.y) / 580.0, 0.7, 1.5);
    float wide = unit * (0.75 + 0.6 * drift(n * 2.2, time * 1.4)) * (1.0 + 0.7 * beat);
    float lit = rim * smoothstep(0.0, 0.26, age);
    // The wide part adds up the four sides, which keeps the corners free of creases.
    vec2 inset = min(p, size - p);
    vec2 side = exp(-inset / (30.0 * wide));
    float spill = side.x + side.y - side.x * side.y;
    light += lit * (0.85 + 0.35 * beat) * (color * (0.80 * spill + 1.10 * exp(-edge / (7.0 * wide)))
                                          + vec3(0.16) * exp(-edge / (2.6 * unit)));

    // Soft shoulder instead of clipping to flat colour, and no banding.
    light = 1.0 - exp(-light * 1.35);
    light = clamp(mix(vec3(dot(light, vec3(0.30, 0.50, 0.20))), light, 1.45), 0.0, 1.0);
    light = max(light + (hash(gl_FragCoord.xy) - 0.5) / 255.0 * step(0.002, light), 0.0);
    float cover = max(light.r, max(light.g, light.b)) * 0.88;

    // The light shoves the scene away from the button and lets it glide back once,
    // without swinging. It arrives later further out, so lines squeeze and curve as
    // it crosses them. The scene is out of focus meanwhile, and red goes furthest.
    vec4 scene = vec4(0.0);
    if (bend > 0.5) {
        // Fastest right after the shove, then slower and slower until it is home.
        float back = 1.0 - clamp((age - 0.04) / 0.56, 0.0, 1.0);
        float shove = smoothstep(0.0, 0.11, age) * back * back * back;
        float blur = smoothstep(0.0, 0.08, age) * (1.0 - smoothstep(0.08, 0.34, age));
        if (shove + blur < 0.002) {
            scene = textureLod(source, qt_TexCoord0, 0.0);
        } else {
            vec2 dir = away / max(dist, 1.0);
            float push = 12.0 * unit * shove * smoothstep(0.0, 110.0 * unit, dist)
                * (0.70 + 0.60 * drift(p / reach * 2.2, 0.0));
            vec2 from = p - dir * push;
            vec2 split = dir * push * (0.03 + 0.13 * blur);
            float radius = 5.5 * unit * blur;
            float spin = hash(gl_FragCoord.xy) * 0.7;
            float total = 0.0;
            for (int i = 0; i < 20; ++i) {
                float a = float(i) * 2.39996323 + spin;
                float r = (float(i) + 0.5) / 20.0;
                vec2 at = from + vec2(cos(a), sin(a)) * sqrt(r) * radius;
                float w = 1.15 - r;
                vec4 c = textureLod(source, clamp(at / size, vec2(0.0), vec2(1.0)), 0.0);
                c.r = textureLod(source, clamp((at - split) / size, vec2(0.0), vec2(1.0)), 0.0).r;
                c.b = textureLod(source, clamp((at + split) / size, vec2(0.0), vec2(1.0)), 0.0).b;
                scene += w * c;
                total += w;
            }
            scene /= total;
        }
    }
    fragColor = (vec4(light, cover) + scene * (1.0 - cover)) * qt_Opacity;
}
