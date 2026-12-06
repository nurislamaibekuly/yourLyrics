#version 440

layout(location = 0) in vec2 aPos;
layout(location = 1) in vec2 aSharpUv;
layout(location = 2) in vec2 aBlurUv;
layout(location = 3) in vec3 aParams; // x: opacity, y: blurMix (0..1), z: normY (0..1 in item height)

layout(location = 0) out vec2 vSharpUv;
layout(location = 1) out vec2 vBlurUv;
layout(location = 2) out vec3 vParams;

layout(std140, binding = 0) uniform buf {
    mat4 qt_Matrix;
    float qt_Opacity;
    float plusLighter;
    vec2 pad0;
    vec4 color;
};

void main() {
    vSharpUv = aSharpUv;
    vBlurUv = aBlurUv;
    vParams = aParams;
    gl_Position = qt_Matrix * vec4(aPos, 0.0, 1.0);
}
