#version 440
layout(location=0) in vec2 qt_TexCoord0;
layout(location=0) out vec4 fragColor;
layout(std140,binding=0) uniform buf {
    mat4 qt_Matrix; float qt_Opacity;
    float time; float aspect; float spectrumScale; float crossfade;
    float contrast; float saturation;
};
layout(binding=1) uniform sampler2D artwork;
layout(binding=2) uniform sampler2D prevArtwork;

// Grade each rotated instance before blurring, preserving signed
// HDR saturation in half-float targets through both Gaussian passes.
vec2 rotatePoint(vec2 p, float a) {
    float c = cos(a);
    float s = sin(a);
    return mat2(c, s, -s, c) * p;
}

void main() {
    vec2 p = qt_TexCoord0 * 2.0 - 1.0;
    p.y = -p.y;
    p /= (aspect >= 1.0 ? vec2(1.0, aspect) : vec2(1.0 / aspect, 1.0)) * max(spectrumScale, 0.01);
    vec3 c = vec3(0.0);
    for (int i = 0; i < 3; i++) {
        vec2 q = p;
        if (i == 2) q = rotatePoint(q, -time * 6.2831853 / 120.0);
        q = (q - (i == 1 ? vec2(-0.25, 0.15) : i == 2 ? vec2(0.7, 0.7) : vec2(0.0))) / (i == 0 ? 1.4 : 0.7);
        q = rotatePoint(q, -time * 6.2831853 / (i == 0 ? 120.0 : i == 1 ? 70.0 : 90.0));
        vec2 uv = q * 0.5 + 0.5;
        uv.y = 1.0 - uv.y;
        if (all(greaterThanEqual(uv, vec2(0.0))) && all(lessThanEqual(uv, vec2(1.0)))) {
            vec3 curr = texture(artwork, uv).rgb;
            vec3 blended = crossfade >= 0.999 ? curr : mix(texture(prevArtwork, uv).rgb, curr, crossfade);
            c = blended * (0.5 - float(i) * 0.0075);
            c = (c - 0.5) * contrast + 0.5;
            float luma = dot(c, vec3(0.2126, 0.7152, 0.0722));
            c = mix(vec3(luma), c, saturation);
        }
    }
    fragColor = vec4(c, 1.0);
}
