#version 440
layout(location=0) in vec2 qt_TexCoord0;
layout(location=0) out vec4 fragColor;
layout(std140,binding=0) uniform buf {
    mat4 qt_Matrix; float qt_Opacity;
    vec2 itemSize; float pinchMix; float warpMix;
    float contrast; float saturation;
    float scrimBrightness; float scrimSaturation;
    float colorGrade;
};
layout(binding=1) uniform sampler2D blurred;

float gradeWindow(float h, float centre, float halfWidth) {
    float d = abs(h - centre);
    d = mod(d, 360.0);
    d = min(d, 360.0 - d);
    return d < halfWidth ? 0.5 * (1.0 + cos(3.141592653589793 * d / halfWidth)) : 0.0;
}

vec3 grade(vec3 c) {
    float mx = max(c.r, max(c.g, c.b));
    float mn = min(c.r, min(c.g, c.b));
    float chroma = mx - mn;
    if (chroma < 1e-4 || mx < 1e-4) return c;
    float s = chroma / mx;
    float h;
    if (mx == c.r) h = mod((c.g - c.b) / chroma + 6.0, 6.0);
    else if (mx == c.g) h = (c.b - c.r) / chroma + 2.0;
    else h = (c.r - c.g) / chroma + 4.0;
    h *= 60.0;
    float wr = gradeWindow(h, 0.0, 56.0);
    float wb = gradeWindow(h, 241.0, 57.0);
    float value = mx * (1.0 - s * (0.336 * wr + 0.312 * wb));
    float sat = s * (1.0 - (1.0 - 0.828 * s) * (0.473 * wr + 0.397 * wb));
    vec3 t = (c - mn) / chroma;
    return value * (1.0 - sat * (1.0 - t));
}

float dither(vec2 position, float step) {
    uvec2 p = uvec2(position);
    uint h = p.x * 0x8da6b343u ^ p.y * 0xd8163841u;
    h ^= h >> 16;
    h *= 0x7feb352du;
    h ^= h >> 15;
    h *= 0x846ca68bu;
    h ^= h >> 16;
    float a = float(h & 0xffffu) / 65535.0;
    float b = float(h >> 16) / 65535.0;
    return (a + b - 1.0) * step;
}

void main() {
    vec3 c = texture(blurred, qt_TexCoord0).rgb;
    c = mix(c, vec3(1.0), 0.1);
    if (colorGrade > 0.5) c = grade(c);
    c = clamp(c, 0.0, 1.0);

    // Apply backdrop lyric scrim brightness & saturation grading:
    // brightness(1.05) saturate(1.45) when lyrics are visible on screen.
    // CSS brightness() clamps to [0, 1] before saturate() runs.
    c = clamp(c * scrimBrightness, 0.0, 1.0);
    float l = dot(c, vec3(0.2126, 0.7152, 0.0722));
    c = mix(vec3(l), c, scrimSaturation);

    c += dither(gl_FragCoord.xy, (1.5 / 255.0));
    fragColor = vec4(clamp(c, 0.0, 1.0), 1.0) * qt_Opacity;
}
