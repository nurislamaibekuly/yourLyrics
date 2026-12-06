// Composition and progressive blur for extended animated artwork:
// vendor/progressive-blur (MIT, Jorge Toloza, 2024; license in that directory).
#version 440
layout(location=0) in vec2 qt_TexCoord0;
layout(location=0) out vec4 fragColor;
layout(std140,binding=0) uniform buf {
    mat4 qt_Matrix; float qt_Opacity;
    vec2 viewportSize; vec2 frameSize;
    float frameAspect; float wideMode; float compositionMix;
};
layout(binding=1) uniform sampler2D frame;

float rand(vec2 co) {
    return fract(sin(dot(co,vec2(12.9898,78.233))) * 43758.5453);
}
vec2 compositionUV(vec2 p) {
    if (wideMode > 0.5) {
        float side = min(viewportSize.x, viewportSize.y);
        float gap = (viewportSize.x - side) * 0.5;
        float x = (p.x - gap) / side;
        if (p.x < gap) x = (gap - p.x) / (side * 1.5);
        else if (p.x > gap + side) x = 1.0 - (p.x - gap - side) / (side * 1.5);
        vec2 uv = vec2(x, p.y / viewportSize.y);
        // Crop the decoded frame to a square for the wide composite.
        if (frameAspect > 1.0) uv.x = (uv.x - 0.5) / frameAspect + 0.5;
        else uv.y = (uv.y - 0.5) * frameAspect + 0.5;
        return clamp(uv, 0.0, 1.0);
    }
    float artHeight = viewportSize.x / max(0.01, frameAspect);
    float y = p.y / artHeight;
    if (y > 1.0) y = 1.0 - (y - 1.0) / 1.5;
    return clamp(vec2(p.x / viewportSize.x, y), 0.0, 1.0);
}
vec4 draw(vec2 p, float lod) {
    return textureLod(frame, compositionUV(p), lod);
}
void main() {
    vec2 p = qt_TexCoord0 * viewportSize;
    vec2 coverUV = qt_TexCoord0;
    float aspectRatio = (viewportSize.x / viewportSize.y) / max(0.01, frameAspect);
    if (aspectRatio > 1.0) coverUV.y = (coverUV.y - 0.5) / aspectRatio + 0.5;
    else coverUV.x = (coverUV.x - 0.5) * aspectRatio + 0.5;
    vec4 cover = textureLod(frame, coverUV, 0.0);
    float ramp;
    float radius;
    if (wideMode > 0.5) {
        float halfW = viewportSize.x * 0.5;
        float gap = (viewportSize.x - min(viewportSize.x, viewportSize.y)) * 0.5;
        float position = abs(p.x - halfW) / halfW;
        float start = 0.5 - gap / halfW;
        ramp = clamp((position - start) / (1.5 - start), 0.0, 1.0);
        radius = halfW * 0.15;
    } else {
        float artHeight = viewportSize.x / max(0.01, frameAspect);
        float start = min(viewportSize.y * 0.48, artHeight * 0.90);
        float end = max(start + 0.001, viewportSize.y * 0.80);
        float dx = (qt_TexCoord0.x - 0.5) * 2.0;
        ramp = clamp((p.y - start) / (end - start) + 0.22 * dx * dx, 0.0, 1.0);
        radius = viewportSize.x * 280.0 / 393.0;
    }
    float strength = ramp*ramp*ramp*(ramp*(ramp*6.0-15.0)+10.0);
    radius *= wideMode > 0.5 ? strength : strength * strength;
    vec4 original = draw(p, 0.0);
    if (radius < 0.0001) { fragColor = mix(cover, original, compositionMix) * qt_Opacity; return; }
    float texelScale = frameSize.x / viewportSize.x;
    float maxLod = floor(log2(max(1.0, min(frameSize.x, frameSize.y))));
    float lod = clamp(log2(max(1.0, radius * texelScale * 0.25)), 0.0, maxLod);
    vec4 blurred = vec4(0.0);
    for (int n = 0; n < 40; ++n) {
        float i = float(n);
        vec2 direction = vec2(cos(i*2.39996323), sin(i*2.39996323));
        // Rasterize wide half-strips at 0.8 horizontal / 0.5
        // vertical scale before stretching them back into the viewport.
        if (wideMode > 0.5) direction.y *= 1.6;
        float r1 = pow(rand(vec2(i,qt_TexCoord0.x+qt_TexCoord0.y)),1.35);
        float r2 = pow(rand(vec2(i+2.0,qt_TexCoord0.x+qt_TexCoord0.y+24.0)),1.35);
        blurred += (draw(p+direction*r1*radius,lod)+draw(p+direction*r2*radius,lod))*0.5;
    }
    fragColor = mix(cover, mix(original, blurred/40.0, smoothstep(0.0,2.0,radius)), compositionMix) * qt_Opacity;
}
