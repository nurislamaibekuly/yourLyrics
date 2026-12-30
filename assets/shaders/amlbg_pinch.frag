#version 440
layout(location=0) in vec2 qt_TexCoord0;
layout(location=0) out vec4 fragColor;
layout(std140,binding=0) uniform buf {
    mat4 qt_Matrix; float qt_Opacity;
    vec2 itemSize; float pinchMix; float warpMix;
    float contrast; float saturation;
};
layout(binding=1) uniform sampler2D blurred;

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

// Apple Music's last step on iPhone, iPad and Mac: a tenth of white, then a colour table
// that takes strong reds and blues down and leaves the rest alone. This formula follows
// that table to about 0.6% on average.
float gradeWindow(float hue, float centre, float reach) {
    float d = abs(hue - centre);
    d = min(d, 360.0 - d);
    return d < reach ? 0.5 + 0.5 * cos(3.14159265 * d / reach) : 0.0;
}

vec3 grade(vec3 c) {
    c = clamp(c * 0.9 + 0.1, 0.0, 1.0);
    c = clamp((c * 32.0 - 0.5) / 31.0, 0.0, 1.0); // the table's outer half steps
    float top = max(c.r, max(c.g, c.b));
    float low = min(c.r, min(c.g, c.b));
    float chroma = top - low;
    if (chroma < 0.0001)
        return c;
    float hue = top == c.r ? (c.g - c.b) / chroma
        : top == c.g ? (c.b - c.r) / chroma + 2.0
        : (c.r - c.g) / chroma + 4.0;
    hue = (hue < 0.0 ? hue + 6.0 : hue) * 60.0;
    float s = chroma / top;
    float red = gradeWindow(hue, 0.0, 56.0);
    float blue = gradeWindow(hue, 241.0, 57.0);
    float value = top * (1.0 - s * (0.336 * red + 0.312 * blue));
    float sat = s * (1.0 - (1.0 - 0.828 * s) * (0.473 * red + 0.397 * blue));
    return value * (1.0 - sat * (1.0 - (c - low) / chroma));
}

void main() {
    vec3 c = texture(blurred, qt_TexCoord0).rgb;
    c = grade(c);
    c += dither(gl_FragCoord.xy, (1.5 / 255.0));
    fragColor = vec4(clamp(c, 0.0, 1.0), 1.0) * qt_Opacity;
}
