#version 440
layout(location = 0) in vec2 qt_TexCoord0;
layout(location = 0) out vec4 fragColor;
layout(std140, binding = 0) uniform buf {
    mat4 qt_Matrix;
    float qt_Opacity;
    vec2 size;    // item size in px, padding included
    float pad;    // clear space around the text for the glow
    float phase;  // band position: 0 is the text's left edge, 1 past its right
    float base;   // brightness of the text without the band
    float glow;   // glow radius in px
};
layout(binding = 1) uniform sampler2D source;

// Text with a band of white light sweeping across it and glowing around it.
float band(float x) {
    float text = size.x - pad * 2.0;
    float width = max(24.0, text * 0.9);
    float d = abs(x - pad - phase * (text + width)) / (width * 0.5);
    return clamp(1.0 - d, 0.0, 1.0);
}

void main() {
    vec2 p = qt_TexCoord0 * size;
    float letters = texture(source, qt_TexCoord0).a;
    float light = smoothstep(0.0, 0.85, band(p.x));

    float halo = 0.0;
    float total = 0.0;
    for (int i = 0; i < 24; ++i) {
        float r = sqrt((float(i) + 0.5) / 24.0);
        float a = float(i) * 2.39996323;
        float weight = exp(-2.0 * r * r);
        halo += texture(source, qt_TexCoord0 + vec2(cos(a), sin(a)) * r * glow * 2.0 / size).a * weight;
        total += weight;
    }
    float value = letters * mix(base, 1.0, light) + halo / total * light * 0.45;
    // Added to what is behind, like the other player text.
    fragColor = vec4(vec3(min(value, 1.0)) * qt_Opacity, 0.0);
}
