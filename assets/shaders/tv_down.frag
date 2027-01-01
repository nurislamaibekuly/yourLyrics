// Makes the player small before TvBlur blurs it. Sixteen taps cover everything between two
// small pixels, so thin text and edges don't flicker as the backdrop moves.
#version 440
layout(location = 0) in vec2 qt_TexCoord0;
layout(location = 0) out vec4 fragColor;
layout(std140, binding = 0) uniform buf {
    mat4 qt_Matrix;
    float qt_Opacity;
    vec2 cell; // one small pixel, in uv
};
layout(binding = 1) uniform sampler2D source;

void main()
{
    vec4 sum = vec4(0.0);
    for (int y = 0; y < 4; ++y)
        for (int x = 0; x < 4; ++x)
            sum += texture(source, clamp(qt_TexCoord0 + cell * (vec2(float(x), float(y)) * 0.25 - 0.375), 0.0, 1.0));
    fragColor = sum / 16.0;
}
