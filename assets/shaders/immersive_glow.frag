// The immersive artwork's own colours, heavily blurred and carried well past its
// edges, so the sharp art on top dissolves into itself instead of ending in a box.
#version 440
layout(location = 0) in vec2 qt_TexCoord0;
layout(location = 0) out vec4 fragColor;
layout(std140, binding = 0) uniform buf {
    mat4 qt_Matrix;
    float qt_Opacity;
    vec2 extent;     // size of this effect, in artwork sizes
    float levels;    // log2 of the artwork snapshot's size
    float boxed;     // 1 while the art is a card with all four sides showing
};
layout(binding = 1) uniform sampler2D source;

const int TAPS = 40;
const float GOLDEN_ANGLE = 2.39996323;

// Mirror outside the art, so its colours carry on from the edge.
vec2 mirrored(vec2 a) { return 1.0 - abs(1.0 - abs(a)); }

void main() {
    vec2 art = qt_TexCoord0 * extent;
    vec2 past = clamp((art - 0.45) / (extent - 0.45), 0.0, 1.0);
    float d = clamp(length(past), 0.0, 1.0);
    float fade = 1.0 - d * d * (3.0 - 2.0 * d);
    // Nothing of it ends in a line at the left and top until they are the window's own edges.
    vec2 begin = clamp(art / max(0.0001, 0.5 * boxed), 0.0, 1.0);
    begin = begin * begin * (3.0 - 2.0 * begin);
    fade *= mix(1.0, begin.x * begin.y, clamp(boxed * 8.0, 0.0, 1.0));

    float radius = mix(0.12, 0.34, d);
    float lod = max(0.0, levels + log2(radius * 0.30));
    vec3 sum = vec3(0.0);
    float total = 0.0;
    for (int i = 0; i < TAPS; ++i) {
        float r = sqrt((float(i) + 0.5) / float(TAPS));
        float angle = float(i) * GOLDEN_ANGLE;
        float weight = exp(-2.0 * r * r);
        sum += textureLod(source, mirrored(art + vec2(cos(angle), sin(angle)) * r * radius), lod).rgb * weight;
        total += weight;
    }
    // Darker toward the bottom, where the title and controls sit.
    vec3 color = sum / total * mix(1.0, 0.68, smoothstep(0.7, 1.1, art.y));
    // Fine noise hides banding in the long, slow gradient.
    float noise = fract(52.9829189 * fract(dot(gl_FragCoord.xy, vec2(0.06711056, 0.00583715)))) - 0.5;
    fragColor = vec4(clamp(color + noise / 255.0, 0.0, 1.0), 1.0) * fade * qt_Opacity;
}
