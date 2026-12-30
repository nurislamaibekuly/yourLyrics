// The last step of the macOS 15 backdrop: the blurred covers through the warped grid,
// more colour, a quarter of black, and nothing darker than 7% or brighter than 97%.
// Shares its uniforms with amlbg_pinch.vert.
#version 440
layout(location=0) in vec2 qt_TexCoord0;
layout(location=0) out vec4 fragColor;
layout(std140,binding=0) uniform buf {
    mat4 qt_Matrix; float qt_Opacity;
    vec2 itemSize; float pinchMix; float warpMix;
    float contrast; float saturation;
};
layout(binding=1) uniform sampler2D blurred;

float noise(vec2 p) {
    return fract(52.9829189 * fract(dot(p, vec2(0.06711056, 0.00583715))));
}

void main() {
    vec3 c = texture(blurred, (qt_TexCoord0 - 0.5) * 0.8 + 0.5).rgb;
    float luma = dot(c, vec3(0.3, 0.59, 0.11));
    c = min(mix(vec3(luma), c, saturation), 0.995);
    c = clamp(c * 0.75 - 0.02, 0.07, 0.97);
    c += (noise(gl_FragCoord.xy) - 0.5) / 255.0;
    fragColor = vec4(c, 1.0) * qt_Opacity;
}
