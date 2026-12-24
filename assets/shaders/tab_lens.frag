#version 440

// Tab bar selection lens.
//
// The lifted lens bends two things independently, the way iOS 26's does:
//  - the backdrop (the page plus the bar's own glass) is pulled inward at the
//    rim along the outward normal, so the track and what is under it curve;
//  - the selected tab's icon and label bend and are magnified on a separate,
//    stronger map, so the letters visibly curve as the glass passes over them.
// A spectral pass then splits the colours along the edge: seven images with
// triangular responses, offset along the normal rotated 15 degrees, over a
// 14 pt band that fades towards the centre.

layout(location = 0) in vec2 qt_TexCoord0;
layout(location = 0) out vec4 fragColor;

layout(std140, binding = 0) uniform buf {
    mat4 qt_Matrix;
    float qt_Opacity;
    vec2 lensSize;     // lens size in px
    vec2 lensPos;      // lens top-left, in the tab bar's px
    vec2 sceneOrigin;  // scene top-left, in the tab bar's px
    vec2 sceneSize;    // scene size in px
    float lift;        // 0..1 how lifted (material mix)
    float expansion;   // 0..1 how grown
    float magnify;     // magnification of the selected content
};

layout(binding = 1) uniform sampler2D backdropTex;  // page + bar glass
layout(binding = 2) uniform sampler2D tabsTex;      // selected-colour tabs, premultiplied

float sdRoundedRect(vec2 coord, vec2 halfSize, float radius) {
    vec2 cornerCoord = abs(coord) - halfSize + vec2(radius);
    return length(max(cornerCoord, vec2(0.0))) + min(max(cornerCoord.x, cornerCoord.y), 0.0) - radius;
}

vec2 outwardNormal(vec2 coord, vec2 halfSize, float radius) {
    vec2 cornerCoord = abs(coord) - halfSize + vec2(radius);
    vec2 x = max(cornerCoord, vec2(0.0));
    float m = max(cornerCoord.x, cornerCoord.y);
    vec2 n;
    if (m < 0.0) {
        n = cornerCoord.x > cornerCoord.y ? vec2(1.0, 0.0) : vec2(0.0, 1.0);
    } else {
        n = x / max(length(x), 1e-5);
    }
    return n * vec2(coord.x < 0.0 ? -1.0 : 1.0, coord.y < 0.0 ? -1.0 : 1.0);
}

// 1 at the rim falling to 0 at `band` inside it, on a circular profile.
float lensProfile(float within, float band) {
    float t = clamp(within / max(band, 1e-4), 0.0, 1.0);
    return 1.0 - sqrt(t * (2.0 - t));
}

vec2 sceneUV(vec2 local) {
    return (lensPos + local - sceneOrigin) / sceneSize;
}

// The lens's image at local position q (px), premultiplied.
vec4 imageAt(vec2 q, vec2 halfSize, float radius) {
    vec2 c = q - halfSize;
    float sd = sdRoundedRect(c, halfSize, radius);
    vec2 ray = q;
    vec2 content = q;
    if (sd < 0.0) {
        vec2 n = outwardNormal(c, halfSize, radius);
        float within = -sd;
        float size = max(2.0 * radius, 1.0);
        // Backdrop: pulled inward at the rim, with a slight lift below the lens.
        float curve = lensProfile(within, min(0.1 * size, 20.0) * lift);
        float inner = min(60.0, 0.15 * size) * lift * curve;
        float below = 9.0 * expansion * lensProfile(within + inner, 36.0);
        ray = q + n * (below * lift - inner);
        // Selected content: its own, stronger bend, then magnified about the centre.
        float material = 0.2 * size * lift * lensProfile(within, 0.16 * size);
        float push = 17.5 * lift * lensProfile(within + material, 11.2);
        content = halfSize + (q - n * (material + push) - halfSize) / max(magnify, 1e-3);
    }
    vec4 back = texture(backdropTex, clamp(sceneUV(ray), vec2(0.0), vec2(1.0)));
    vec4 tabs = texture(tabsTex, clamp(sceneUV(content), vec2(0.0), vec2(1.0)));
    return tabs + back * (1.0 - tabs.a);
}

void main() {
    vec2 p = qt_TexCoord0 * lensSize;
    vec2 halfSize = lensSize * 0.5;
    float radius = min(halfSize.x, halfSize.y);
    vec2 c = p - halfSize;
    float sd = sdRoundedRect(c, halfSize, radius);
    float cover = smoothstep(0.75, -0.75, sd);
    if (cover <= 0.001) {
        fragColor = vec4(0.0);
        return;
    }

    vec4 base = imageAt(p, halfSize, radius);
    float depth = -sd;
    vec2 n = outwardNormal(c, halfSize, radius);

    // Spectral dispersion along the rim.
    const float band = 14.0;
    if (depth > 0.0 && depth < band && lift > 0.0) {
        vec2 axis = mat2(-0.258819, 0.965926, 0.965926, 0.258819) * n;
        vec2 stepLocal = axis * (2.0 * radius * lift / (19.0 * 3.0));
        vec3 sum = vec3(0.0, base.g * 3.0, 0.0);
        for (int i = 1; i <= 3; ++i) {
            float k = float(i);
            vec3 warm = imageAt(p + k * stepLocal, halfSize, radius).rgb;
            vec3 cool = imageAt(p - k * stepLocal, halfSize, radius).rgb;
            sum += vec3(k * warm.r, (3.0 - k) * (warm.g + cool.g), k * cool.b);
        }
        float falloff = depth / band;
        float weight = (1.0 - falloff) * smoothstep(0.0, 1.0, depth);
        base.rgb = mix(base.rgb, base.a * sum / vec3(6.0, 9.0, 6.0), weight * lift);
    }

    // A fine dark hairline at the very edge and a soft light catching the top rim.
    float hair = (1.0 - smoothstep(0.0, 1.2, depth)) * 0.38 * lift;
    base.rgb *= 1.0 - hair;
    float rim = (1.0 - smoothstep(0.0, 2.5, depth)) * max(-n.y, 0.0) * 0.20 * lift;
    base.rgb += vec3(rim) * base.a;

    fragColor = base * cover * qt_Opacity;
}
