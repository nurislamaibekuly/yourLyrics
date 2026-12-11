// Variable-radius separable Gaussian for the sheet header's progressive blur.
// Sigma falls from sigmaMax at the top edge to zero at fadeEnd, and the strip
// fades out over the lower part so the sharp content below shows through.
// The final (vertical) pass composites over the sheet colour and clips the
// sheet's rounded top corners.
#version 440
layout(location=0) in vec2 qt_TexCoord0;
layout(location=0) out vec4 fragColor;
layout(std140,binding=0) uniform buf {
    mat4 qt_Matrix; float qt_Opacity;
    vec4 bgColor;
    vec2 direction; vec2 texel; vec2 itemSize;
    float sigmaMax; float fadeStart; float fadeEnd;
    float finalPass; float cornerRadius;
};
layout(binding=1) uniform sampler2D source;

vec4 blurAt(vec2 uv) {
    float sigma = sigmaMax * (1.0 - smoothstep(fadeStart, fadeEnd, uv.y));
    if (sigma < 0.3)
        return texture(source, uv);
    float sigma2 = sigma * sigma;
    int radius = int(min(ceil(sigma * 2.5), 24.0));
    vec4 sum = texture(source, uv);
    float weightSum = 1.0;
    for (int i = 1; i <= radius; i += 2) {
        float fi = float(i);
        float w = exp(-0.5 * fi * fi / sigma2);
        float offset = fi;
        if (i < radius) {
            float fi2 = fi + 1.0;
            float w2 = exp(-0.5 * fi2 * fi2 / sigma2);
            offset += w2 / (w + w2);
            w += w2;
        }
        vec2 delta = direction * texel * offset;
        sum += (texture(source, clamp(uv + delta, 0.0, 1.0)) + texture(source, clamp(uv - delta, 0.0, 1.0))) * w;
        weightSum += 2.0 * w;
    }
    return sum / weightSum;
}

void main() {
    vec4 c = blurAt(qt_TexCoord0);
    if (finalPass < 0.5) {
        fragColor = c * qt_Opacity;
        return;
    }
    // Premultiplied content over the opaque sheet colour.
    vec3 rgb = c.rgb + bgColor.rgb * (1.0 - c.a);

    // Rounded top corners of the sheet.
    vec2 p = qt_TexCoord0 * itemSize;
    float r = cornerRadius;
    float cov = 1.0;
    if (p.y < r) {
        float d = -1.0;
        if (p.x < r) d = length(p - vec2(r, r)) - r;
        else if (p.x > itemSize.x - r) d = length(p - vec2(itemSize.x - r, r)) - r;
        cov = clamp(0.5 - d, 0.0, 1.0);
    }
    // Fade the (half-resolution) strip out toward the bottom so the sharp
    // content underneath takes over before the blur reaches zero.
    float a = 1.0 - smoothstep(0.3, fadeEnd, qt_TexCoord0.y);
    fragColor = vec4(rgb, 1.0) * cov * a * qt_Opacity;
}
