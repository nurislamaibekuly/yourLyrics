#version 440

layout(location = 0) in vec2 qt_TexCoord0;
layout(location = 0) out vec4 fragColor;

layout(std140, binding = 0) uniform buf {
    mat4 qt_Matrix;
    float qt_Opacity;
    float discRadius;
    float tint;
};

layout(binding = 1) uniform sampler2D glyph;

void main()
{
    vec2 p = qt_TexCoord0 * 2.0 - 1.0;
    float dist = length(p);
    float disc = 1.0 - smoothstep(discRadius - 0.012, discRadius, dist);
    float hole = texture(glyph, qt_TexCoord0).a;
    float alpha = disc * (1.0 - hole) * tint;
    fragColor = vec4(vec3(alpha), alpha) * qt_Opacity;
}
