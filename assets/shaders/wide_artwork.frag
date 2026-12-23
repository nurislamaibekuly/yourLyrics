// A little blur growing towards the left and right edges of the wide album picture.
// Everything between them is the picture, untouched, unless it is coming into focus.
#version 440
layout(location = 0) in vec2 qt_TexCoord0;
layout(location = 0) out vec4 fragColor;
layout(std140, binding = 0) uniform buf {
    mat4 qt_Matrix;
    float qt_Opacity;
    vec2 size;      // effect size in logical pixels
    vec2 pixels;    // source size in texels
    float reach;    // how far in the blur comes, as a part of the width
    float radius;   // blur radius at the very edge, logical pixels
    float soften;   // blur radius everywhere, logical pixels
};
layout(binding = 1) uniform sampler2D source;

const int TAPS = 40;

void main() {
    vec2 uv = qt_TexCoord0;
    float edge = min(uv.x, 1.0 - uv.x);
    float ramp = clamp(1.0 - edge / max(0.001, reach), 0.0, 1.0);
    float r = max(soften, radius * ramp * ramp * (3.0 - 2.0 * ramp));
    vec4 color = textureLod(source, uv, 0.0);
    if (r > 0.05) {
        float lod = max(0.0, log2(max(1.0, r * pixels.x / size.x * 0.3)));
        vec4 sum = vec4(0.0);
        float total = 0.0;
        for (int i = 0; i < TAPS; ++i) {
            float at = sqrt((float(i) + 0.5) / float(TAPS));
            float angle = float(i) * 2.39996323;
            float weight = exp(-2.5 * at * at);
            vec2 offset = vec2(cos(angle), sin(angle)) * at * r / size;
            sum += textureLod(source, clamp(uv + offset, 0.0, 1.0), lod) * weight;
            total += weight;
        }
        color = mix(color, sum / total, smoothstep(0.0, 1.5, r));
    }
    fragColor = color * qt_Opacity;
}
