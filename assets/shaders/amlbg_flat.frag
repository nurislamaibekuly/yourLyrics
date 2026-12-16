#version 440
// Backdrop for OpenGL ES 2.0 hardware, which can't run the warped mesh: the
// same colour correction on the unwarped blurred artwork.
layout(location=0) in vec2 qt_TexCoord0;
layout(location=0) out vec4 fragColor;
layout(std140,binding=0) uniform buf {
    mat4 qt_Matrix; float qt_Opacity;
};
layout(binding=1) uniform sampler2D blurred;

void main() {
    vec3 c = texture(blurred, qt_TexCoord0).rgb;
    c = clamp(c * 0.85 + 0.09, 0.0, 1.0);
    fragColor = vec4(c, 1.0) * qt_Opacity;
}
