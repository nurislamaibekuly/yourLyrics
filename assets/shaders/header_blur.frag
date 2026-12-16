// One pass of a uniform separable Gaussian (run horizontally, then
// vertically). The sheet header blends several of these at different sigmas
// in header_blur_composite.frag, which keeps every level isotropic.
#version 440
layout(location = 0) in vec2 qt_TexCoord0;
layout(location = 0) out vec4 fragColor;
layout(std140, binding = 0) uniform buf {
    mat4 qt_Matrix;
    float qt_Opacity;
    vec2 step;   // one texel along the blur direction, in uv
    float sigma; // in texels
};
layout(binding = 1) uniform sampler2D source;

void main()
{
    vec2 uv = qt_TexCoord0;
    vec4 sum = texture(source, uv);
    if (sigma < 0.3) {
        fragColor = sum;
        return;
    }
    float inv2s2 = 0.5 / (sigma * sigma);
    int radius = int(min(ceil(sigma * 3.0), 48.0));
    float weightSum = 1.0;
    // Two texels per fetch via linear filtering.
    // OpenGL ES 2.0 only allows constant loop bounds.
    for (int i = 1; i <= 48; i += 2) {
        if (i > radius)
            break;
        float f1 = float(i);
        float f2 = f1 + 1.0;
        float w1 = exp(-f1 * f1 * inv2s2);
        float w2 = (i < radius) ? exp(-f2 * f2 * inv2s2) : 0.0;
        float w = w1 + w2;
        vec2 d = step * (f1 + w2 / w);
        sum += (texture(source, clamp(uv + d, 0.0, 1.0))
              + texture(source, clamp(uv - d, 0.0, 1.0))) * w;
        weightSum += 2.0 * w;
    }
    fragColor = sum / weightSum;
}
