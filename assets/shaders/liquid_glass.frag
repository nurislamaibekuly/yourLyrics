#version 440
layout(location = 0) in vec2 qt_TexCoord0;
layout(location = 0) out vec4 fragColor;

layout(std140, binding = 0) uniform buf {
    mat4 qt_Matrix;
    float qt_Opacity;
    vec2 size;
    vec2 invTexSize;
    vec2 shapeOffset;
    vec2 shapeSize;
    vec2 auxOffset;
    vec2 auxSize;
    vec4 extraRect;
    vec4 surface;
    vec4 surface2;
    vec4 tint;
    vec4 backdropFill;
    vec2 touch;
    float pad;
    float cornerRadius;
    float auxRadius;
    float auxOpacity;
    float smoothK;
    float blurPx;
    float blurMax;
    float useBlurTex;
    float refH;
    float refA;
    float depthEffect;
    float chroma;
    float saturation;
    float extraOn;
    float highlight;
    float ambient;
    float highlightWidth;
    float inner;
    float innerRadius;
    float press;
    float pressGlowRadius;
    float body;
};

layout(binding = 1) uniform sampler2D sharpTex;
layout(binding = 2) uniform sampler2D blurredTex;
layout(binding = 3) uniform sampler2D extraTex;

float sdRoundedRect(vec2 coord, vec2 halfSize, float radius) {
    vec2 cornerCoord = abs(coord) - (halfSize - vec2(radius));
    float outside = length(max(cornerCoord, 0.0)) - radius;
    float inside = min(max(cornerCoord.x, cornerCoord.y), 0.0);
    return outside + inside;
}

vec2 gradSdRoundedRect(vec2 coord, vec2 halfSize, float radius) {
    vec2 cornerCoord = abs(coord) - (halfSize - vec2(radius));
    if (cornerCoord.x > 0.0 || cornerCoord.y > 0.0) {
        vec2 m = max(cornerCoord, 0.0);
        float len = length(m);
        return sign(coord) * (len > 1e-5 ? m / len : vec2(0.0, 1.0));
    } else {
        float gradX = step(cornerCoord.y, cornerCoord.x);
        return sign(coord) * vec2(gradX, 1.0 - gradX);
    }
}

float smin(float a, float b, float k) {
    if (k <= 0.001) return min(a, b);
    float h = max(k - abs(a - b), 0.0) / k;
    return min(a, b) - h * h * k * 0.25;
}

vec4 sampleBackdrop(vec2 p, vec2 extraAA) {
    vec2 uv = clamp((p + pad) / max(size + vec2(2.0 * pad), vec2(1.0)), vec2(0.001), vec2(0.999));
    vec4 c = (useBlurTex > 0.5 && blurPx > 0.05) ? texture(blurredTex, uv) : texture(sharpTex, uv);

    if (backdropFill.a > 0.001) {
        c = c + backdropFill * (1.0 - c.a);
    }

    if (abs(saturation - 1.0) > 0.001) {
        float lum = dot(c.rgb, vec3(0.213, 0.715, 0.072));
        c.rgb = clamp(mix(vec3(lum), c.rgb, saturation), 0.0, 1.0);
    }

    if (extraOn > 0.5) {
        vec2 euv = (p - extraRect.xy) / max(extraRect.zw, vec2(0.001));
        vec2 edge = smoothstep(vec2(0.0), extraAA, euv)
                  * (1.0 - smoothstep(vec2(1.0) - extraAA, vec2(1.0), euv));
        float eMask = edge.x * edge.y;
        if (eMask > 0.001) {
            vec4 e = texture(extraTex, clamp(euv, vec2(0.0), vec2(1.0))) * eMask;
            c = e + c * (1.0 - e.a);
        }
    }
    return c;
}

void main() {
    vec2 p = qt_TexCoord0 * size;
    vec2 pixSize = max(fwidth(p), vec2(0.35));
    vec2 baseExtraAA = max(pixSize / max(extraRect.zw, vec2(1.0)), vec2(1e-4));

    vec2 h = shapeSize * 0.5;
    vec2 q = (p - shapeOffset) - h;
    float maxR = min(h.x, h.y);
    float r = cornerRadius < 0.0 ? maxR : min(cornerRadius, maxR);
    float sd = sdRoundedRect(q, h, r);

    float gr = min(r * 1.5, maxR);
    vec2 baseGrad = gradSdRoundedRect(q, h, gr);

    if (auxOpacity > 0.001 && auxSize.x > 0.5 && auxSize.y > 0.5) {
        vec2 ah = auxSize * 0.5;
        vec2 aq = (p - auxOffset) - ah;
        float aMaxR = min(ah.x, ah.y);
        float ar = min(auxRadius, aMaxR);
        float sdAux = sdRoundedRect(aq, ah, ar);
        float sdU = smin(sd, sdAux, smoothK);
        if (sdAux < sd) {
            vec2 ag = gradSdRoundedRect(aq, ah, min(ar * 1.5, aMaxR));
            baseGrad = normalize(mix(baseGrad, ag, auxOpacity) + 1e-5);
        }
        sd = mix(sd, sdU, auxOpacity);
    }

    float aa = max(fwidth(sd), 0.35);
    float cover = clamp(0.5 - sd / aa, 0.0, 1.0);
    if (cover <= 0.001) {
        fragColor = vec4(0.0);
        return;
    }

    vec2 n = depthEffect > 0.5
        ? normalize(baseGrad + normalize(q + 1e-5))
        : baseGrad;

    vec4 c;
    if (refH > 0.01 && refA > 0.01 && -sd < refH) {
        float x = 1.0 + min(sd, 0.0) / refH;
        float circle = 1.0 - sqrt(max(1.0 - x * x, 0.0));
        vec2 d = -circle * refA * n;
        vec2 rp = p + d;
        vec2 refrExtraAA = baseExtraAA * (1.2 + circle * 1.8);
        if (chroma > 0.5) {
            vec2 s = d * ((q.x * q.y) / max(h.x * h.y, 1.0));
            vec4 r0 = sampleBackdrop(rp + s, refrExtraAA);
            vec4 o  = sampleBackdrop(rp + s * (2.0 / 3.0), refrExtraAA);
            vec4 y  = sampleBackdrop(rp + s * (1.0 / 3.0), refrExtraAA);
            vec4 g  = sampleBackdrop(rp, refrExtraAA);
            vec4 cy = sampleBackdrop(rp - s * (1.0 / 3.0), refrExtraAA);
            vec4 bl = sampleBackdrop(rp - s * (2.0 / 3.0), refrExtraAA);
            vec4 pu = sampleBackdrop(rp - s, refrExtraAA);
            c = vec4(
                (r0.r + o.r + y.r) / 3.5 + pu.r / 7.0,
                o.g / 7.0 + (y.g + g.g + cy.g) / 3.5,
                (cy.b + bl.b + pu.b) / 3.0,
                (r0.a + o.a + y.a + g.a + cy.a + bl.a + pu.a) / 7.0
            );
        } else {
            c = sampleBackdrop(rp, refrExtraAA);
        }
    } else {
        c = sampleBackdrop(p, baseExtraAA);
    }

    if (tint.a > 0.001 && body > 0.001) {
        vec3 tRgb = tint.rgb / tint.a;
        float lum = dot(c.rgb, vec3(0.213, 0.715, 0.072));
        float tintLum = dot(tRgb, vec3(0.213, 0.715, 0.072));
        vec3 hue = clamp(tRgb + (lum - tintLum), 0.0, 1.0);
        c.rgb = mix(c.rgb, mix(hue, tRgb, 0.75), tint.a * body);
    }

    if (surface.a > 0.001 && body > 0.001) {
        vec4 s = surface * body;
        c.rgb = s.rgb + c.rgb * (1.0 - s.a);
    }
    if (surface2.a > 0.001 && body > 0.001) {
        vec4 s2 = surface2 * body;
        c.rgb = s2.rgb + c.rgb * (1.0 - s2.a);
    }

    if (press > 0.001) {
        float rad = pressGlowRadius > 0.5 ? pressGlowRadius : min(shapeSize.x, shapeSize.y) * 1.5;
        float glow = smoothstep(rad, rad * 0.35, distance(p, touch));
        c.rgb += press * (0.08 + 0.16 * glow);
    }

    if (inner > 0.001 && innerRadius > 0.05) {
        float shiftedSd = sdRoundedRect(q - vec2(0.0, innerRadius), h, r);
        float innerMask = smoothstep(-innerRadius, innerRadius, shiftedSd);
        c.rgb *= 1.0 - 0.15 * inner * innerMask;
    }

    if (highlight > 0.001) {
        float dAng = dot(baseGrad, vec2(0.70710678));
        float rimW = max(highlightWidth, 0.25);
        float stroke = 1.0 - smoothstep(rimW * 0.5, rimW * 1.5, -sd);
        float intensity = stroke * abs(dAng) * highlight;
        if (ambient > 0.5) {
            c.rgb = mix(c.rgb, vec3(step(0.0, dAng)), intensity * 0.38);
        } else {
            c.rgb += intensity * 0.5;
        }
    }

    fragColor = vec4(clamp(c.rgb, 0.0, 1.0), 1.0) * (cover * qt_Opacity);
}
