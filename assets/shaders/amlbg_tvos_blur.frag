// One direction of the tvOS backdrop's blur. Past the edge counts as black, which is
// what darkens the rim the way the Music app does.
#version 440
layout(location=0) in vec2 qt_TexCoord0;
layout(location=0) out vec4 fragColor;
layout(std140,binding=0) uniform buf {
    mat4 qt_Matrix; float qt_Opacity;
    float sigma; vec2 stepSize;
};
layout(binding=1) uniform sampler2D sourceTexture;

void main() {
    vec3 sum = texture(sourceTexture, qt_TexCoord0).rgb;
    float total = 1.0;
    // Two pixels per read. OpenGL ES 2.0 only allows constant loop bounds.
    for (int i = 0; i < 40; i++) {
        float a = float(i) * 2.0 + 1.0;
        float wa = exp(-0.5 * a * a / (sigma * sigma));
        float wb = exp(-0.5 * (a + 1.0) * (a + 1.0) / (sigma * sigma));
        float weight = wa + wb;
        vec2 away = stepSize * (a + wb / max(weight, 1e-6));
        vec2 up = qt_TexCoord0 + away;
        vec2 down = qt_TexCoord0 - away;
        if (all(greaterThanEqual(up, vec2(0.0))) && all(lessThanEqual(up, vec2(1.0))))
            sum += texture(sourceTexture, up).rgb * weight;
        if (all(greaterThanEqual(down, vec2(0.0))) && all(lessThanEqual(down, vec2(1.0))))
            sum += texture(sourceTexture, down).rgb * weight;
        total += 2.0 * weight;
    }
    fragColor = vec4(sum / total, 1.0);
}
