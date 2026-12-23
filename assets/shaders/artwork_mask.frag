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
    float fadeStart;
};

layout(binding = 1) uniform sampler2D source;

void main() {
    vec2 uv = qt_TexCoord0;
    vec2 p = uv * size;
    vec2 halfSize = size * 0.5;
    float r = clamp(radius, 0.0, min(halfSize.x, halfSize.y));

    // Antialiased rounded-rectangle SDF
    vec2 q = abs(p - halfSize) - (halfSize - vec2(r));
    float d = length(max(q, 0.0)) + min(max(q.x, q.y), 0.0) - r;
    float cornerAlpha = 1.0 - smoothstep(-0.75, 0.75, d);

    // One fade that dissolves the art into the backdrop toward the bottom and right.
    // The two directions share a single distance, so the bottom-right corner rounds
    // off in a smooth arc instead of pinching where two separate fades multiply.
    float vy = clamp((uv.y - 0.50) / 0.50, 0.0, 1.0) * clamp(bleedProgress, 0.0, 1.0);
    float hx = clamp((uv.x - 0.55) / 0.45, 0.0, 1.0) * clamp(fadeX, 0.0, 1.0);
    // The left and top edges too, while the art is on its way between its places.
    hx = max(hx, clamp((0.30 - uv.x) / 0.30, 0.0, 1.0) * clamp(fadeStart, 0.0, 1.0));
    vy = max(vy, clamp((0.30 - uv.y) / 0.30, 0.0, 1.0) * clamp(fadeStart, 0.0, 1.0));
    float t = clamp(length(vec2(hx, vy)), 0.0, 1.0);
    float fade = 1.0 - t * t * (3.0 - 2.0 * t);

    vec4 tex = texture(source, uv);
    float alpha = cornerAlpha * fade * qt_Opacity;
    fragColor = tex * alpha;
}
