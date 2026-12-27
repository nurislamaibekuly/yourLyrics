#version 440
layout(location = 0) in vec2 qt_TexCoord0;
layout(location = 0) out vec4 fragColor;
layout(std140, binding = 0) uniform buf {
    mat4 qt_Matrix;
    float qt_Opacity;
    vec2 size;      // item size in px
    float time;     // seconds
    float change;   // 0 to 1 from the last cover to this one
    float upright;  // 1 in a tall window, where the words sit below instead of beside
    vec4 art;       // the cover in the player: left, top and size in px
    float open;     // 0 = drawn right over that cover, 1 = filling the window
};
layout(binding = 1) uniform sampler2D before;
layout(binding = 2) uniform sampler2D after;

float hash(vec2 p) {
    return fract(sin(dot(p, vec2(12.9898, 78.233))) * 43758.5453);
}

void main() {
    // Fill the window with the square cover, a little larger so it has room to wander.
    float aspect = size.x / max(size.y, 1.0);
    vec2 fit = aspect > 1.0 ? vec2(1.0, 1.0 / aspect) : vec2(aspect, 1.0);
    vec2 span = fit * 0.86;
    vec2 room = 0.5 * (vec2(1.0) - span);
    vec2 roam = vec2(sin(time * 0.041), sin(time * 0.029 + 1.3)) * 0.92;
    vec2 at = vec2(0.5) + (qt_TexCoord0 - 0.5) * span + roam * room;
    at = mix((qt_TexCoord0 * size - art.xy) / art.z, at, open);

    // Sharp where the picture is looked at, melting away behind the words.
    float toWords = mix(1.0 - qt_TexCoord0.x, qt_TexCoord0.y, upright);
    float melt = smoothstep(0.22, 0.86, toWords) * smoothstep(0.25, 1.0, open);
    // Past the edges of the cover, on its way out, there is only colour.
    vec2 beyond = max(abs(at - 0.5) - 0.5, 0.0);
    float outside = smoothstep(0.0, 0.16, length(beyond));
    float radius = 0.004 * open + max(0.13 * melt * melt, 0.34 * outside);
    float level = 6.0 * max(melt, outside);
    float spin = hash(gl_FragCoord.xy) * 6.2831853;
    vec3 sum = vec3(0.0);
    float total = 0.0;
    float mixing = smoothstep(0.0, 1.0, change);
    for (int i = 0; i < 18; ++i) {
        float a = float(i) * 2.39996323 + spin;
        float r = sqrt((float(i) + 0.5) / 18.0);
        // Mirrored at the edges.
        vec2 p = 1.0 - abs(1.0 - mod(at + vec2(cos(a), sin(a)) * r * radius, 2.0));
        float w = 1.2 - r;
        sum += w * mix(textureLod(before, p, level).rgb, textureLod(after, p, level).rgb, mixing);
        total += w;
    }
    vec3 color = sum / total;

    float light = dot(color, vec3(0.299, 0.587, 0.114));
    color = mix(vec3(light), color, 1.0 + 0.35 * melt);
    // White words stay readable on a pale cover too.
    color *= mix(mix(1.0, 0.94, open), 0.40 / (0.75 + 0.6 * light), melt);
    vec2 side = abs(qt_TexCoord0 - 0.5) * 2.0;
    color *= 1.0 - 0.28 * open * smoothstep(0.55, 1.25, length(side));
    color += (hash(gl_FragCoord.xy + 7.0) - 0.5) / 200.0;
    fragColor = vec4(clamp(color, 0.0, 1.0), 1.0) * qt_Opacity;
}
