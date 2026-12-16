// Port of src/renderer/vendor/amlbg/src/render/shaders.js BLUR_FS.
// Normalises by the in-bounds Gaussian weight sum in each separable pass, which
// is mathematically identical to dividing by accumulated alpha in PINCH_FS while
// keeping alpha = 1.0 everywhere so encoded HDR colours keep full precision at
// viewport corners.
#version 440
layout(location=0) in vec2 qt_TexCoord0;
layout(location=0) out vec4 fragColor;
layout(std140,binding=0) uniform buf {
    mat4 qt_Matrix; float qt_Opacity;
    float sigma; int radius; vec2 direction; vec2 texel;
};
layout(binding=1) uniform sampler2D sourceTexture;

void main() {
    float sigma2 = sigma * sigma;
    vec3 sum = texture(sourceTexture, qt_TexCoord0).rgb;
    float weightSum = 1.0;
    // OpenGL ES 2.0 only allows constant loop bounds.
    for (int i = 1; i <= 512; i += 2) {
        if (i > radius)
            break;
        float fi = float(i);
        float w1 = exp(-0.5 * fi * fi / sigma2);
        float w = w1;
        float offset = fi;
        if (i < radius) {
            float fi2 = fi + 1.0;
            float w2 = exp(-0.5 * fi2 * fi2 / sigma2);
            w += w2;
            offset += w2 / w;
        }
        vec2 delta = direction * texel * offset;
        vec2 uvA = qt_TexCoord0 + delta;
        vec2 uvB = qt_TexCoord0 - delta;
        if (all(greaterThanEqual(uvA, vec2(0.0))) && all(lessThanEqual(uvA, vec2(1.0)))) {
            sum += texture(sourceTexture, uvA).rgb * w;
            weightSum += w;
        }
        if (all(greaterThanEqual(uvB, vec2(0.0))) && all(lessThanEqual(uvB, vec2(1.0)))) {
            sum += texture(sourceTexture, uvB).rgb * w;
            weightSum += w;
        }
    }
    fragColor = vec4(sum / max(weightSum, 1e-5), 1.0);
}
