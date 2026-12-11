#version 440
layout(location = 0) in vec2 qt_TexCoord0;
layout(location = 0) out vec4 fragColor;
layout(std140, binding = 0) uniform buf {
    mat4 qt_Matrix;
    float qt_Opacity;
    float fadeL;   // left fade length, fraction of the width
    float fadeR;   // right fade length, fraction of the width
};
layout(binding = 1) uniform sampler2D source;

// Linear alpha ramp at both horizontal edges.
void main() {
    float x = qt_TexCoord0.x;
    float a = 1.0;
    if (fadeL > 0.0) a *= clamp(x / fadeL, 0.0, 1.0);
    if (fadeR > 0.0) a *= clamp((1.0 - x) / fadeR, 0.0, 1.0);
    fragColor = texture(source, qt_TexCoord0) * (a * qt_Opacity);
}
