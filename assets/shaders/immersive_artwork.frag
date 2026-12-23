// Progressive (variable-radius) blur for the immersive artwork. The blur
// radius grows smoothly from the top-left toward the bottom and right, where
// the artwork fades into the backdrop. Mip levels keep the blur continuous,
// so there are no visible steps between blur strengths.
#version 440
layout(location = 0) in vec2 qt_TexCoord0;
layout(location = 0) out vec4 fragColor;
layout(std140, binding = 0) uniform buf {
    mat4 qt_Matrix;
    float qt_Opacity;
    vec2 size;        // effect size in logical pixels
    vec2 texel;       // one source texel in uv
    float strength;   // 0 = sharp, 1 = full effect
    float radiusMin;  // blur radius at the sharp end, logical pixels
    float radiusMax;  // blur radius at the blurred end, logical pixels
    float rampStart;  // uv.y where the bottom blur begins
    float rampEnd;    // uv.y where it is strongest
    float rampStartX; // uv.x where the right blur begins
    float rampEndX;   // uv.x where it is strongest
    float rampX;      // 0 disables the horizontal ramp
    float dim;        // darkening added along the ramp
};
layout(binding = 1) uniform sampler2D source;

const int TAPS = 32;
const float GOLDEN_ANGLE = 2.39996323;

void main() {
    vec2 uv = qt_TexCoord0;
    float rampY = smoothstep(rampStart, rampEnd, uv.y);
    float rampH = (rampX > 0.0 && rampEndX > rampStartX)
        ? smoothstep(rampStartX, rampEndX, uv.x) * rampX : 0.0;
    float ramp = max(rampY, rampH);
    ramp = ramp * ramp * (3.0 - 2.0 * ramp);
    float radius = mix(radiusMin, radiusMax, ramp) * strength;
    vec4 color = texture(source, uv);
    if (radius > 0.05) {
        float texelsPerPixel = (1.0 / texel.x) / size.x;
        float maxLod = floor(log2(max(1.0, min(1.0 / texel.x, 1.0 / texel.y))));
        float lod = clamp(log2(max(1.0, radius * texelsPerPixel * 0.5)), 0.0, maxLod);
        vec2 px = 1.0 / size;
        vec4 sum = vec4(0.0);
        for (int i = 0; i < TAPS; ++i) {
            float fi = float(i);
            float angle = fi * GOLDEN_ANGLE;
            float dist = sqrt((fi + 0.5) / float(TAPS)) * radius;
            vec2 offset = vec2(cos(angle), sin(angle)) * dist * px;
            sum += textureLod(source, clamp(uv + offset, 0.0, 1.0), lod);
        }
        color = mix(color, sum / float(TAPS), smoothstep(0.0, 2.0, radius));
    }
    color.rgb *= 1.0 - dim * ramp * strength;
    fragColor = color * qt_Opacity;
}
