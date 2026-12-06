#version 440
layout(location=0) in vec4 qt_Vertex;
layout(location=1) in vec2 qt_MultiTexCoord0;
layout(location=0) out vec2 qt_TexCoord0;
layout(std140,binding=0) uniform buf {
    mat4 qt_Matrix; float qt_Opacity;
    vec2 itemSize; float pinchMix; float warpMix;
    float contrast; float saturation;
    float scrimBrightness; float scrimSaturation;
    float colorGrade;
};
layout(binding=2) uniform sampler2D meshFrom;
layout(binding=3) uniform sampler2D meshTo;
vec2 decode(vec4 v) {
    vec3 bytes = round(v.rgb * 255.0);
    return (vec2(bytes.r, bytes.g) * 16.0 + vec2(floor(bytes.b / 16.0), mod(bytes.b, 16.0))) / 4095.0 * 8.0 - 4.0;
}
void main() {
    qt_TexCoord0 = qt_MultiTexCoord0;
    vec2 uv = qt_MultiTexCoord0;
    // Mesh data is in GL coordinates (bottom to top).
    vec2 gridUv = vec2(uv.x, 1.0 - uv.y);
    vec2 n = vec2(textureSize(meshFrom, 0));
    gridUv = (gridUv * (n - 1.0) + 0.5) / n;
    vec2 warped = mix(decode(texture(meshFrom, gridUv)), decode(texture(meshTo, gridUv)), warpMix);
    warped.y = -warped.y;
    vec2 base = (uv - 0.5) * (2.0 + 0.5 * (1.0 - pinchMix));
    vec2 p = (mix(base, warped, pinchMix) * 0.5 + 0.5) * itemSize;
    gl_Position = qt_Matrix * vec4(p, qt_Vertex.zw);
}
