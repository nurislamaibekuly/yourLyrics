// Progressive blur for the mini player artwork and lyrics: sharp at the top, handing over
// to three increasingly blurred copies (header_blur.frag passes) towards the
// bottom. `strength` fades the whole effect away with the controls.
#version 440
layout(location = 0) in vec2 qt_TexCoord0;
layout(location = 0) out vec4 fragColor;
layout(std140, binding = 0) uniform buf {
    mat4 qt_Matrix;
    float qt_Opacity;
    float strength;
    float rampStart; // uv.y where the blur begins
    float rampEnd;   // uv.y where it is strongest
    float dim;       // darkening at dimEnd
    float dimEnd;
};
layout(binding = 1) uniform sampler2D level0; // sharp
layout(binding = 2) uniform sampler2D level1; // light blur
layout(binding = 3) uniform sampler2D level2; // medium blur
layout(binding = 4) uniform sampler2D level3; // heavy blur

void main()
{
    vec2 uv = qt_TexCoord0;
    float level = smoothstep(rampStart, rampEnd, uv.y) * 3.0 * strength;
    vec4 c;
    if (level < 1.0)
        c = mix(texture(level0, uv), texture(level1, uv), level);
    else if (level < 2.0)
        c = mix(texture(level1, uv), texture(level2, uv), level - 1.0);
    else
        c = mix(texture(level2, uv), texture(level3, uv), level - 2.0);
    c.rgb *= 1.0 - dim * strength * smoothstep(rampStart + 0.03, dimEnd, uv.y);
    fragColor = c * qt_Opacity;
}
