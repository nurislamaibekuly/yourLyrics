// Immersive artwork opening up. At 0 the picture shows exactly where the cover beside the
// lyrics does, with the same soft fade to the right and bottom; from there the fade travels
// outwards in every direction until the picture fills the window. It opens the same way out
// of the normal cover, a card with four sides.
#version 440
layout(location = 0) in vec2 qt_TexCoord0;
layout(location = 0) out vec4 fragColor;
layout(std140, binding = 0) uniform buf {
    mat4 qt_Matrix;
    float qt_Opacity;
    vec2 size;      // window
    float artLeft;  // the cover's square
    float artSize;
    float artTop;
    float open;     // 0..1
    float begin;    // where the left and top sides are fully visible from, in cover sizes
};
layout(binding = 1) uniform sampler2D source;

// How far a point is outside the part of the cover that is fully visible (see artwork_mask).
float past(vec2 p) {
    vec2 art = (p - vec2(artLeft, artTop)) / max(1.0, artSize);
    float x = max((art.x - 0.55) / 0.45, (begin - art.x) / 0.45);
    float y = max((art.y - 0.5) / 0.5, (begin - art.y) / 0.45);
    return length(max(vec2(x, y), 0.0));
}

void main() {
    float d = past(qt_TexCoord0 * size);
    float furthest = max(max(past(vec2(0.0)), past(vec2(size.x, 0.0))),
                         max(past(vec2(0.0, size.y)), past(size)));
    float t = clamp((d - furthest * open) / (1.0 + 1.4 * open), 0.0, 1.0);
    fragColor = texture(source, qt_TexCoord0) * ((1.0 - t * t * (3.0 - 2.0 * t)) * qt_Opacity);
}
