#version 440
layout(location=0) in vec2 qt_TexCoord0;
layout(location=0) out vec4 fragColor;
layout(std140,binding=0) uniform buf {
    mat4 qt_Matrix; float qt_Opacity;
    vec2 itemSize; float pinchMix; float warpMix;
    float contrast; float saturation;
};
layout(binding=1) uniform sampler2D blurred;

float dither(vec2 position, float step) {
    uvec2 p = uvec2(position);
    uint h = p.x * 0x8da6b343u ^ p.y * 0xd8163841u;
    h ^= h >> 16;
    h *= 0x7feb352du;
    h ^= h >> 15;
    h *= 0x846ca68bu;
    h ^= h >> 16;
    float a = float(h & 0xffffu) / 65535.0;
    float b = float(h >> 16) / 65535.0;
    return (a + b - 1.0) * step;
}

void main() {
    vec3 c = texture(blurred, qt_TexCoord0).rgb;
    // Backdrop colour correction (saturation 2.4 is applied upstream):
    // scale and lift, fitted to a LyricsBlossom capture of the same artwork
    // (matches its brightness percentiles, mean colour and saturation).
    c = clamp(c * 0.85 + 0.09, 0.0, 1.0);

    c += dither(gl_FragCoord.xy, (1.5 / 255.0));
    fragColor = vec4(clamp(c, 0.0, 1.0), 1.0) * qt_Opacity;
}
