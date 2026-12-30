#version 440
// The elastic slider's track and fill, in one quad that never changes size.
layout(location = 0) in vec2 qt_TexCoord0;
layout(location = 0) out vec4 fragColor;
layout(std140, binding = 0) uniform buf {
    mat4 qt_Matrix;
    float qt_Opacity;
    vec2 size;        // the quad
    vec4 capsule;     // left, width, height, filled width
    vec4 trackColor;  // premultiplied, as Qt hands colours over
    vec4 fillColor;
    float trackAdds;  // 1: the track is plus-lighter
    float fillAdds;   // 1: so is the fill
    float pixel;      // one screen pixel, in item units
};

void main() {
    vec2 p = qt_TexCoord0 * size - vec2(capsule.x, size.y * 0.5);
    vec2 halfSize = vec2(capsule.y, capsule.z) * 0.5;
    float r = min(halfSize.x, halfSize.y);
    vec2 q = abs(p - vec2(halfSize.x, 0.0)) - halfSize + r;
    float d = length(max(q, 0.0)) + min(max(q.x, q.y), 0.0) - r;
    float inside = clamp(0.5 - d / pixel, 0.0, 1.0) * step(0.001, min(halfSize.x, halfSize.y));
    // The fill ends in a straight edge.
    float filled = inside * clamp(0.5 + (capsule.w - p.x) / pixel, 0.0, 1.0);

    vec4 t = trackColor * inside;
    vec4 f = fillColor * filled;
    vec4 c = vec4(f.rgb + t.rgb * (1.0 - f.a), f.a + t.a * (1.0 - f.a));
    if (trackAdds > 0.5)
        c = fillAdds > 0.5 ? vec4(t.rgb + f.rgb, 0.0) : vec4(f.rgb + t.rgb * (1.0 - f.a), f.a);
    fragColor = c * qt_Opacity;
}
