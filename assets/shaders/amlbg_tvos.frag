// The colours of the tvOS backdrop, ported from amlbg.
#version 440
layout(location=0) in vec2 qt_TexCoord0;
layout(location=0) out vec4 fragColor;
layout(std140,binding=0) uniform buf {
    mat4 qt_Matrix; float qt_Opacity;
    vec2 itemSize; float frame; float shading;
};
layout(binding=1) uniform sampler2D blurred;

float hash(vec3 p) {
    p = fract(p * 0.1031);
    p += dot(p, p.zyx + 31.32);
    return fract((p.x + p.y) * p.z);
}

void main() {
    // The middle of the picture, upside down, as in the app.
    vec2 uv = (vec2(qt_TexCoord0.x, 1.0 - qt_TexCoord0.y) - 0.5) * 0.8 + 0.5;
    vec3 c = texture(blurred, uv).rgb;
    c = min(mix(vec3(dot(c, vec3(0.3, 0.59, 0.11))), c, 2.0), vec3(0.995));
    c = mix(c, vec3(0.0), 0.4);
    c = mix(c, vec3(1.0), 0.05);
    c = clamp(c, 0.07, 0.97);
    vec3 at = vec3(gl_FragCoord.xy, frame);
    float grain = (hash(at) * 8.0 + hash(at + 17.3) * 4.0 + hash(at + 41.7) * 2.0 + hash(at + 73.1)) / 15.0;
    c = mix(c, vec3(1.0), grain * 0.02);
    // Darker behind the controls.
    c *= 1.0 - shading * 0.5 * clamp((qt_TexCoord0.y - 0.355556) / 0.540741, 0.0, 1.0);
    fragColor = vec4(c, 1.0) * qt_Opacity;
}
