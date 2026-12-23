// Composition and progressive blur for extended animated artwork:
// vendor/progressive-blur (MIT, Jorge Toloza, 2024; license in that directory).
#version 440
layout(location=0) in vec2 qt_TexCoord0;
layout(location=0) out vec4 fragColor;
layout(std140,binding=0) uniform buf {
    mat4 qt_Matrix; float qt_Opacity;
    vec2 viewportSize; vec2 frameSize;
    float frameAspect; float wideMode; float compositionMix;
    float artLeft; float artSize; // the sharp square in wide mode
    float artTop;
    float widen;  // 0..1, from mirrored copies beside the square to the square itself, widened
    float soften; // 0..1, the whole picture going out of focus (wide mode)
};
layout(binding=1) uniform sampler2D frame;

vec2 compositionUV(vec2 p) {
    if (wideMode > 0.5) {
        // Mirrored copies, stretched 1.5x, carry on from each edge of the square.
        vec2 art = (p - vec2(artLeft, artTop)) / artSize;
        vec2 uv = mix(art, -art / 1.5, lessThan(art, vec2(0.0)));
        uv = mix(uv, 1.0 - (art - 1.0) / 1.5, greaterThan(art, vec2(1.0)));
        if (widen > 0.0) {
            // Like a wide lens: the middle keeps its shape and the outer parts stretch, more
            // and more, until the picture's own edges are the window's.
            float d = abs(art.x - 0.5);
            float reach = (art.x < 0.5 ? artLeft + artSize * 0.5 : viewportSize.x - artLeft - artSize * 0.5) / artSize;
            if (reach > 0.501) {
                const float still = 0.42; // only a strip at each side stretches, or faces and titles there would
                if (d > still) {
                    float grow = (reach - still) / (0.5 - still);
                    float last = min(0.4, grow * 0.99);
                    float power = max(1.0, (grow - last) / (1.0 - last));
                    float t = clamp((d - still) / (reach - still), 0.0, 1.0);
                    d = still + (0.5 - still) * (last * t + (1.0 - last) * (1.0 - pow(1.0 - t, power)));
                }
                uv.x = mix(uv.x, 0.5 + (art.x < 0.5 ? -d : d), widen);
            }
        }
        // Crop the decoded frame to a square for the wide composite.
        if (frameAspect > 1.0) uv.x = (uv.x - 0.5) / frameAspect + 0.5;
        else uv.y = (uv.y - 0.5) * frameAspect + 0.5;
        // The outermost pixels can be mixed with what is around the cover.
        return clamp(uv, 0.002, 0.998);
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
        float center = artLeft + artSize * 0.5;
        bool leftSide = p.x < center;
        float gap = max(0.0, (leftSide ? center : viewportSize.x - center) - artSize * 0.5);
        // Two parts: just inside the rim it climbs from nothing, slowly enough to leave text
        // there readable, to a blur that hides the fold, where the mirrored copy doubles
        // whatever sits on the edge. From there it grows on towards the window's edge.
        float room = clamp(gap / (artSize * 0.2), 0.0, 1.0);
        float inside = artSize * 0.085;
        float outside = max(1.0, min(gap, artSize * 0.34));
        float beyond = abs(p.x - center) - artSize * 0.5;
        float near = clamp((beyond + inside) / inside, 0.0, 1.0);
        float far = clamp(beyond / outside, 0.0, 1.0);
        float side = (0.16 * pow(near, 2.4) + 0.84 * (1.0 - pow(1.0 - far, 1.6))) * room;
        // Widened there is no fold to hide: the picture just melts away towards the window's edges.
        float reach = (leftSide ? center : viewportSize.x - center) / artSize;
        float edge = clamp((abs(p.x - center) / artSize - 0.4) / max(0.1, reach - 0.4), 0.0, 1.0);
        float light = 0.09 * viewportSize.y / (artSize * 0.22) * pow(edge, 1.3) * min(1.0, gap / (artSize * 0.1));
        side = mix(side, light, widen);
        // Below the square, only while it is shorter than the window.
        float below = clamp((viewportSize.y - artTop - artSize) / (artSize * 0.12), 0.0, 1.0);
        ramp = clamp((p.y - artTop - artSize * 0.85) / (artSize * 0.45), 0.0, 1.0) * below;
        // And above it, while it is on its way out of the normal cover's place.
        float above = clamp(artTop / (artSize * 0.12), 0.0, 1.0);
        ramp = max(ramp, clamp((artTop + artSize * 0.15 - p.y) / (artSize * 0.45), 0.0, 1.0) * above);
        ramp = max(side, ramp * ramp * (3.0 - 2.0 * ramp));
        ramp = max(ramp, soften * 0.45);
        radius = artSize * 0.22;
    } else {
        float artHeight = viewportSize.x / max(0.01, frameAspect);
        float start = min(viewportSize.y * 0.48, artHeight * 0.90);
        float end = max(start + 0.001, viewportSize.y * 0.80);
        float dx = (qt_TexCoord0.x - 0.5) * 2.0;
        ramp = clamp((p.y - start) / (end - start) + 0.22 * dx * dx, 0.0, 1.0);
        radius = viewportSize.x * 280.0 / 393.0;
    }
    float strength = ramp*ramp*ramp*(ramp*(ramp*6.0-15.0)+10.0);
    radius *= wideMode > 0.5 ? ramp : strength * strength;
    vec4 original = draw(p, 0.0);
    if (radius < 0.0001) { fragColor = mix(cover, original, compositionMix) * qt_Opacity; return; }
    float texelScale = frameSize.x / viewportSize.x;
    float maxLod = floor(log2(max(1.0, min(frameSize.x, frameSize.y))));
    float lod = clamp(log2(max(1.0, radius * texelScale * (wideMode > 0.5 ? mix(0.8, 0.35, widen) : 0.25))), 0.0, maxLod);
    vec4 blurred = vec4(0.0);
    float total = 0.0;
    for (int n = 0; n < 40; ++n) {
        float i = float(n);
        vec2 direction = vec2(cos(i*2.39996323), sin(i*2.39996323));
        // Rasterize wide half-strips at 0.8 horizontal / 0.5
        // vertical scale before stretching them back into the viewport.
        if (wideMode > 0.5) direction.y *= 1.6;
        // Fixed radii: random ones per pixel left visible grain.
        float r1 = pow((i + 0.25) / 40.0, 0.75);
        float r2 = pow((i + 0.75) / 40.0, 0.75);
        // Fading out towards the rim: an even disc turns every highlight into a blob.
        float w1 = wideMode > 0.5 ? exp(-3.0 * r1 * r1) : 1.0;
        float w2 = wideMode > 0.5 ? exp(-3.0 * r2 * r2) : 1.0;
        blurred += draw(p+direction*r1*radius,lod)*w1 + draw(p-direction*r2*radius,lod)*w2;
        total += w1 + w2;
    }
    blurred /= total;
    // Large soft gradients show steps in 8 bits; half a level of noise hides them.
    blurred.rgb += (fract(52.9829189 * fract(dot(gl_FragCoord.xy, vec2(0.06711056, 0.00583715)))) - 0.5) / 255.0;
    fragColor = mix(cover, mix(original, blurred, smoothstep(0.0,2.0,radius)), compositionMix) * qt_Opacity;
}
