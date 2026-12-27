// The first pass of the tvOS backdrop, ported from amlbg: four copies of the cover,
// each turning at its own pace, two of them also circling the middle.
#version 440
layout(location=0) in vec2 qt_TexCoord0;
layout(location=0) out vec4 fragColor;
layout(std140,binding=0) uniform buf {
    mat4 qt_Matrix; float qt_Opacity;
    float turn; float aspect; float bass; float mids; float crossfade;
};
layout(binding=1) uniform sampler2D artwork;
layout(binding=2) uniform sampler2D prevArtwork;

vec2 rotatePoint(vec2 p, float a) {
    float c = cos(a);
    float s = sin(a);
    return mat2(c, s, -s, c) * p;
}

void main() {
    const float size = 1.2;
    vec2 clip = qt_TexCoord0 * 2.0 - 1.0;
    clip.y = -clip.y;
    clip /= vec2(-1.0, 1.0) * (1.0 + 0.4 * bass);
    clip /= aspect >= 1.0 ? vec2(1.0, aspect) : vec2(1.0 / aspect, 1.0);
    vec3 result = vec3(0.0);
    for (int i = 0; i < 4; i++) {
        vec2 at = i == 0 ? vec2(0.0) : i == 1 ? vec2(0.875, -1.0) : i == 2 ? vec2(0.645, 0.73) : vec2(-1.25, -0.95);
        float period = i == 0 ? 60.0 : i == 1 ? -45.0 : -35.0;
        vec2 q = clip;
        if (i >= 2)
            q = rotatePoint(q, turn / 60.0);
        q = (q - at * size) / -size;
        q = rotatePoint(q, turn / period);
        if (any(greaterThan(abs(q), vec2(1.0))))
            continue;
        vec2 uv = q * 0.5 + 0.5;
        uv.y = 1.0 - uv.y;
        vec3 c = texture(artwork, uv).rgb;
        if (crossfade < 0.999)
            c = mix(texture(prevArtwork, uv).rgb, c, crossfade);
        c = mix(vec3(dot(c, vec3(0.3, 0.59, 0.11))), c, 2.5);
        c = mix(c, min(vec3(1.0), 1.0 / max(1.0 - c, vec3(0.005))), 0.15 * mids);
        result = mix(result, clamp(c, 0.0, 1.0), i >= 2 ? 0.75 : 1.0);
    }
    fragColor = vec4(result, 1.0);
}
