#version 440
// Shows its source inside a rounded rectangle and fades it out around it.
layout(location = 0) in vec2 qt_TexCoord0;
layout(location = 0) out vec4 fragColor;
layout(std140, binding = 0) uniform buf {
    mat4 qt_Matrix;
    float qt_Opacity;
    vec2 size;
    float margin; // from the item's edge to the rectangle
    float radius;
    float full;   // still fully shown this far outside the rectangle
};
layout(binding = 1) uniform sampler2D source;
void main() {
    vec2 q = abs(qt_TexCoord0 * size - size * 0.5) - (size * 0.5 - margin) + radius;
    float d = length(max(q, vec2(0.0))) + min(max(q.x, q.y), 0.0) - radius;
    fragColor = texture(source, qt_TexCoord0) * (1.0 - smoothstep(full, margin, d)) * qt_Opacity;
}
