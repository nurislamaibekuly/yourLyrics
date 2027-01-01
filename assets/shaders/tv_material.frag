// The dark material behind the TV screens: the blurred player with its colours kept rich,
// bright covers held down so white text stays readable, and a little noise so that the long,
// smooth gradients don't show bands.
#version 440
layout(location = 0) in vec2 qt_TexCoord0;
layout(location = 0) out vec4 fragColor;
layout(std140, binding = 0) uniform buf {
    mat4 qt_Matrix;
    float qt_Opacity;
    float strength; // 0 the player as it is, 1 all material
};
layout(binding = 1) uniform sampler2D source;
layout(binding = 2) uniform sampler2D blurred;

float noise(vec2 p)
{
    return fract(52.9829189 * fract(dot(p, vec2(0.06711056, 0.00583715))));
}

void main()
{
    vec3 soft = texture(blurred, qt_TexCoord0).rgb;
    float light = dot(soft, vec3(0.2126, 0.7152, 0.0722));
    vec3 rich = max(vec3(0.0), mix(vec3(light), soft, 1.45));
    // Dark covers keep most of their light, white ones lose most of it.
    rich *= 0.62 / (1.0 + 1.25 * light);
    vec3 dark = mix(soft, rich + 0.018, strength);
    // The small copy is already soft, so the blur grows out of the sharp picture.
    vec3 c = mix(texture(source, qt_TexCoord0).rgb, dark, smoothstep(0.0, 0.3, strength));
    c += (noise(gl_FragCoord.xy) - 0.5) / 255.0 * 1.5 * strength;
    fragColor = vec4(c, 1.0) * qt_Opacity;
}
