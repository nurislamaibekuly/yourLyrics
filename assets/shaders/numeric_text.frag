#version 440

layout(location = 0) in vec2 vSharpUv;
layout(location = 1) in vec2 vBlurUv;
layout(location = 2) in vec3 vParams; // x: opacity, y: blurMix (0..1), z: normY (0..1 in item height)

layout(location = 0) out vec4 fragColor;

layout(std140, binding = 0) uniform buf {
    mat4 qt_Matrix;
    float qt_Opacity;
    float plusLighter;
    vec2 pad0;
    vec4 color;
};

layout(binding = 1) uniform sampler2D atlasTex;

void main() {
    float sharpA = texture(atlasTex, vSharpUv).a;
    float blurA = texture(atlasTex, vBlurUv).a;
    float glyphA = mix(sharpA, blurA, clamp(vParams.y, 0.0, 1.0));

    // Vertical feather mask matching CSS:
    // linear-gradient(to bottom, transparent 0%, #000 22%, #000 78%, transparent 100%)
    float ny = vParams.z;
    float vMask = smoothstep(0.0, 0.22, ny) * smoothstep(1.0, 0.78, ny);

    float a = glyphA * clamp(vParams.x, 0.0, 1.0) * vMask * color.a * qt_Opacity;
    if (plusLighter > 0.5) {
        // Additive premultiplied blending matching plus_lighter.frag
        fragColor = vec4(color.rgb * a, 0.0);
    } else {
        fragColor = vec4(color.rgb * a, a);
    }
}
