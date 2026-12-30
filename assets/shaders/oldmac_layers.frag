// Apple Music on macOS 15, full screen: three copies of the cover at full size, one in the
// middle and two off to the left, each turning about its own corner and about the window.
#version 440
layout(location=0) in vec2 qt_TexCoord0;
layout(location=0) out vec4 fragColor;
layout(std140,binding=0) uniform buf {
    mat4 qt_Matrix; float qt_Opacity;
    float time; float aspect; float crossfade; float swell; float saturation;
};
layout(binding=1) uniform sampler2D artwork;
layout(binding=2) uniform sampler2D prevArtwork;

vec2 turned(vec2 p, float a) {
    float c = cos(a);
    float s = sin(a);
    return vec2(c * p.x + s * p.y, c * p.y - s * p.x);
}

void main() {
    vec2 p = qt_TexCoord0 * 2.0 - 1.0;
    p.y = -p.y;
    p /= (aspect >= 1.0 ? vec2(1.0, aspect) : vec2(1.0 / aspect, 1.0)) * max(swell, 0.01);
    vec3 c = vec3(0.0);
    for (int i = 0; i < 3; i++) {
        float a = time * 6.2831853 / (i == 0 ? 60.0 : i == 1 ? 45.0 : 35.0);
        vec2 at = i == 0 ? vec2(0.0) : i == 1 ? vec2(-0.5, 0.7) : vec2(-0.95, -0.7);
        vec2 uv = turned(turned(p, a) - at, a) * 0.5 + 0.5;
        uv.y = 1.0 - uv.y;
        if (all(greaterThanEqual(uv, vec2(0.0))) && all(lessThanEqual(uv, vec2(1.0))))
            c = mix(texture(prevArtwork, uv).rgb, texture(artwork, uv).rgb, crossfade);
    }
    float luma = dot(c, vec3(0.3, 0.59, 0.11));
    fragColor = vec4(clamp(mix(vec3(luma), c, saturation), 0.0, 1.0), 1.0);
}
