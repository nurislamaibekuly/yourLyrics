#version 440
// The bars that show a song playing, drawn as one quad. `phase` runs on the render thread.
layout(location = 0) in vec2 qt_TexCoord0;
layout(location = 0) out vec4 fragColor;
layout(std140, binding = 0) uniform buf {
    mat4 qt_Matrix;
    float qt_Opacity;
    float phase;    // seconds
    float moving;   // 0 paused, 1 playing
    float real;     // 0 made-up motion, 1 the levels below
    vec2 size;
    float barWidth;
    float gap;
    float radius;
    float rest;     // height of a paused bar, 0..1
    float fromBase; // 0 grows from the middle, 1 from the bottom
    float falloff;  // how much the made-up motion shrinks towards the last bar
    vec3 low;       // real levels, bass first
    vec3 high;
    vec4 color;
};

float swing(float lo, float hi, float period, float offset) {
    return mix(lo, hi, 0.5 - 0.5 * cos(3.14159265 * (phase + offset) / period));
}

void main() {
    vec2 p = qt_TexCoord0 * size;
    float pitch = barWidth + gap;
    float i = floor((p.x + gap * 0.5) / pitch);

    float made;
    float heard;
    if (i < 0.5)      { made = swing(0.25, 0.80, 0.85, 0.20); heard = low.x; }
    else if (i < 1.5) { made = swing(0.45, 1.00, 0.65, 0.50); heard = low.y; }
    else if (i < 2.5) { made = swing(0.30, 0.90, 0.95, 0.70); heard = low.z; }
    else if (i < 3.5) { made = swing(0.60, 1.00, 0.75, 0.30); heard = high.x; }
    else if (i < 4.5) { made = swing(0.20, 0.85, 0.65, 0.10); heard = high.y; }
    else              { made = swing(0.10, 0.70, 0.85, 0.60); heard = high.z; }
    made *= 1.0 - falloff * i / 5.0;

    float level = mix(rest, max(rest, mix(made, heard, real)), moving);
    float h = max(level * size.y, min(barWidth, size.y));
    vec2 centre = vec2(i * pitch + barWidth * 0.5, mix(size.y * 0.5, size.y - h * 0.5, fromBase));
    float r = min(radius, min(barWidth, h) * 0.5);
    vec2 q = abs(p - centre) - vec2(barWidth, h) * 0.5 + r;
    float d = length(max(q, vec2(0.0))) + min(max(q.x, q.y), 0.0) - r;
    float w = max(fwidth(p.x), 0.0001);
    float a = clamp(0.5 - d / w, 0.0, 1.0) * color.a * qt_Opacity;
    fragColor = vec4(color.rgb * a, a);
}
