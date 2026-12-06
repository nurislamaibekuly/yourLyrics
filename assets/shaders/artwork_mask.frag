#version 440

layout(location = 0) in vec2 qt_TexCoord0;
layout(location = 0) out vec4 fragColor;

layout(std140, binding = 0) uniform buf {
    mat4 qt_Matrix;
    float qt_Opacity;
    vec2 size;
    float radius;
    float bleedProgress;
    float fadeX;
};

layout(binding = 1) uniform sampler2D source;

const float PI = 3.14159265359;

void main() {
    vec2 uv = qt_TexCoord0;
    vec2 p = uv * size;
    vec2 halfSize = size * 0.5;
    float r = clamp(radius, 0.0, min(halfSize.x, halfSize.y));

    // Antialiased rounded-rectangle SDF
    vec2 q = abs(p - halfSize) - (halfSize - vec2(r));
    float d = length(max(q, 0.0)) + min(max(q.x, q.y), 0.0) - r;
    float cornerAlpha = 1.0 - smoothstep(-0.75, 0.75, d);

    // Cosine-eased bottom fade (0.46 -> 1.0, matching styles.css .is-bleed-artwork)
    float vy = clamp((uv.y - 0.46) / 0.54, 0.0, 1.0);
    float vFade = 0.5 + 0.5 * cos(vy * PI);
    float maskY = mix(1.0, vFade, clamp(bleedProgress, 0.0, 1.0));

    // Cosine-eased right fade (0.58 -> 1.0, disabled when lyrics are hidden)
    float hx = clamp((uv.x - 0.58) / 0.42, 0.0, 1.0);
    float hFade = 0.5 + 0.5 * cos(hx * PI);
    float maskX = mix(1.0, hFade, clamp(fadeX, 0.0, 1.0));

    vec4 tex = texture(source, uv);
    float alpha = cornerAlpha * maskY * maskX * qt_Opacity;
    fragColor = tex * alpha;
}
