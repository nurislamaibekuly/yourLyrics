// The tvOS backdrop's fixed warp: one of three meshes, without any movement.
#version 440
layout(location=0) in vec4 qt_Vertex;
layout(location=1) in vec2 qt_MultiTexCoord0;
layout(location=0) out vec2 qt_TexCoord0;
layout(std140,binding=0) uniform buf {
    mat4 qt_Matrix; float qt_Opacity;
    vec2 itemSize; float frame; float shading;
};
layout(binding=2) uniform sampler2D meshTo;

vec2 decode(vec4 v) {
    vec3 bytes = floor(v.rgb * 255.0 + 0.5);
    return (vec2(bytes.r, bytes.g) * 16.0 + vec2(floor(bytes.b / 16.0), mod(bytes.b, 16.0))) / 4095.0 * 8.0 - 4.0;
}

void main() {
    vec2 uv = qt_MultiTexCoord0;
    qt_TexCoord0 = uv;
    // Mesh data is in GL coordinates (bottom to top).
    vec2 n = vec2(textureSize(meshTo, 0));
    vec2 warped = decode(texture(meshTo, (vec2(uv.x, 1.0 - uv.y) * (n - 1.0) + 0.5) / n));
    warped.y = -warped.y;
    gl_Position = qt_Matrix * vec4((warped * 0.5 + 0.5) * itemSize, qt_Vertex.zw);
}
