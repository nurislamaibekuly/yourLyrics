// Separable Gaussian with bilinear pairs. The radius and coverage fall toward the bottom.
#version 440
layout(location = 0) in vec2 qt_TexCoord0;
layout(location = 0) out vec4 fragColor;
layout(std140, binding = 0) uniform buf {
    mat4 qt_Matrix;
    float qt_Opacity;
    vec4 bgColor;
    vec2 itemSize;
    vec2 sampleStep;
    float cornerRadius;
    float effectOpacity;
    float finalPass;
};
layout(binding = 1) uniform sampler2D source;
layout(binding = 2) uniform sampler2D sharpSource;

void main()
{
    vec2 uv = qt_TexCoord0;
    float strength = (1.0 - smoothstep(0.32, 1.0, uv.y))
        * smoothstep(0.0, 0.32, effectOpacity);
    float sigma = mix(0.10, 2.2, strength);
    float sigma2 = sigma * sigma;
    vec4 content = texture(source, uv);
    float weightSum = 1.0;
    for (int i = 1; i <= 6; ++i) {
        float distance = float(i);
        float weight = exp(-0.5 * distance * distance / sigma2);
        vec2 offset = sampleStep * distance;
        content += (texture(source, uv - offset) + texture(source, uv + offset)) * weight;
        weightSum += 2.0 * weight;
    }
    content /= weightSum;
    if (finalPass < 0.5) {
        fragColor = content * qt_Opacity;
        return;
    }

    // Compositing a blurred native strip into the opaque sheet surface keeps
    // scrolling text readable only by blur, never by transparency or black.
    float blurMix = smoothstep(0.01, 0.13, strength);
    content = mix(texture(sharpSource, uv), content, blurMix);
    vec3 composite = content.rgb + bgColor.rgb * (1.0 - content.a);

    vec2 p = uv * itemSize;
    float r = min(cornerRadius, itemSize.x * 0.5);
    float coverage = 1.0;
    if (p.y < r) {
        vec2 nearest = vec2(clamp(p.x, r, itemSize.x - r), r);
        float signedDistance = length(p - nearest) - r;
        coverage = 1.0 - smoothstep(-0.5, 0.5, signedDistance);
    }

    float onset = smoothstep(0.0, 0.16, effectOpacity);
    fragColor = vec4(composite, 1.0) * coverage * onset * qt_Opacity;
}
