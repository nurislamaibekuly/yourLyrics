#version 440

// Menu content seen through a morphing Liquid Glass droplet:
// Uses Apple's continuous-corner squircle SDF and spherical quarter-circle
// convex lens refraction:
//   effectiveLens = lens * clamp(lensExtent / 250.0, 0.0, 1.0)
//   refractH      = 75.0 * effectiveLens
//   curve         = 1.0 - sqrt(h * (2.0 - h))
//   samplePos     = p - outwardNormal * (refractH * curve)
// Plus antialiased squircle masking and smooth 16-tap golden-angle disc blur.

layout(location = 0) in vec2 qt_TexCoord0;
layout(location = 0) out vec4 fragColor;

layout(std140, binding = 0) uniform buf {
    mat4 qt_Matrix;
    float qt_Opacity;
    vec2 itemSize;      // lensHost layer size in logical px
    vec4 platterRect;   // x, y, w, h in layer-local logical px
    float platterRadius;
    float lens;         // 0..1 lens spring value
    float blurPx;       // combined blur radius in logical px
    float lensExtent;   // max(min(platterW, platterH), auxW) in logical px
};

layout(binding = 1) uniform sampler2D source;

float saturate(float v) { return clamp(v, 0.0, 1.0); }

vec2 safeNormal(vec2 v) {
    float mag = dot(v, v);
    return mag > 1e-12 ? v * inversesqrt(mag) : vec2(1.0, 0.0);
}

// Continuous-corner squircle SDF (matches solarium_glass.frag)
vec3 continuousCornerField(vec2 q, vec2 shapeHalfExtent, float equalCornerRadius,
                           vec2 continuousCorner) {
    vec2 a = abs(q);
    const float K = 1.5286649465560913;
    const float C1 = 0.9260540008544922;
    const float C2 = 3.1560099124908447;
    const float C3 = -3.6412200927734375;
    const float C4 = 1.268030047416687;
    const float C5 = 0.2685309946537018;
    const float C6 = -0.5286650061607361;
    const float C7 = 0.6541655659675598;
    const float C8 = 0.3458344340324402;

    float rho = abs(equalCornerRadius);
    float r0 = rho * K;
    float rc = mix(r0, rho, max(continuousCorner.x, continuousCorner.y));
    vec2 d = a - shapeHalfExtent;
    vec2 cq = d + rc;

    vec2 uv = abs(max(vec2(0.0), (d + r0) / r0));
    float uvLength = length(uv);
    float maximum = max(uv.x, uv.y);
    float minimum = min(uv.x, uv.y);
    float t = maximum == 0.0 ? 0.0 : saturate(minimum / maximum);
    float poly = C2 - C1 * t;
    poly = poly * t + C3;
    poly = poly * t + C4;
    poly = poly * t + C5;
    float denom = 1.0 - t * t * saturate(uvLength) * poly;
    float d0 = uvLength + 1.0 - 1.0 / denom;

    vec2 v = max(vec2(0.0), K * uv + C6);
    float d1 = C7 * length(v) + C8;
    float dx = mix(d0, d1, continuousCorner.x);
    float dy = mix(d0, d1, continuousCorner.y);
    float direction = uv.y > uv.x ? 1.0 : -1.0;
    float alpha = saturate(0.5 - direction + direction * t);
    float dn = mix(dx, dy, alpha) - 1.0;

    vec2 gp = max(vec2(0.0), cq);
    float gpLength = length(gp);
    vec2 gradient = gpLength > 0.0
        ? (gp / gpLength)
        : (cq.x > cq.y ? vec2(1.0, 0.0) : vec2(0.0, 1.0));

    float dist = min(max(cq.x, cq.y), 0.0) + r0 * dn;
    vec2 signedGrad = gradient * vec2(q.x >= 0.0 ? 1.0 : -1.0,
                                      q.y >= 0.0 ? 1.0 : -1.0);
    return vec3(dist, signedGrad);
}

vec3 platterField(vec2 p) {
    vec2 halfSize = max(platterRect.zw * 0.5, vec2(0.5));
    vec2 q = p - (platterRect.xy + halfSize);
    float radius = clamp(platterRadius, 0.0, min(halfSize.x, halfSize.y));
    if (radius <= 0.0001) {
        vec2 d = abs(q) - halfSize;
        vec2 outside = max(d, vec2(0.0));
        vec2 grad = length(outside) > 1e-4
            ? safeNormal(outside)
            : (d.x > d.y ? vec2(1.0, 0.0) : vec2(0.0, 1.0));
        vec2 sg = grad * vec2(q.x < 0.0 ? -1.0 : 1.0, q.y < 0.0 ? -1.0 : 1.0);
        return vec3(length(outside) + min(max(d.x, d.y), 0.0), sg);
    }
    vec2 fits = clamp((vec2(1.5286649465560913) - halfSize / radius) / 0.5286650061607361, 0.0, 1.0);
    return continuousCornerField(q, halfSize, radius, fits);
}

vec4 sampleAt(vec2 p) {
    vec2 uv = p / max(itemSize, vec2(1.0));
    if (any(lessThan(uv, vec2(0.0))) || any(greaterThan(uv, vec2(1.0))))
        return vec4(0.0);
    return texture(source, uv);
}

void main() {
    vec2 p = qt_TexCoord0 * itemSize;
    vec3 field = platterField(p);
    float dist = field.x;
    vec2 grad = field.yz;

    // Antialiased continuous-corner squircle mask matching the glass platter
    float coverage = saturate(0.5 - dist);
    if (coverage <= 0.0) {
        fragColor = vec4(0.0);
        return;
    }

    // Spherical convex lens refraction: pulls samples inward from the center
    // along the SDF normal so content magnifies and wraps around the glass rim.
    float sizeFactor = saturate(lensExtent / 250.0);
    float effectiveLens = saturate(lens) * sizeFactor;
    vec2 sp = p;
    if (effectiveLens > 1e-4) {
        float refractH = 75.0 * effectiveLens;
        float inside = max(-dist, 0.0);
        float h = saturate(inside / refractH);
        float curve = 1.0 - saturate(sqrt(max(0.0, h * (2.0 - h))));
        sp = p - grad * (refractH * curve);
    }

    vec4 c;
    if (blurPx > 0.05) {
        // 16-tap golden-angle Gaussian disc blur with per-pixel IGN spin
        const int TAPS = 16;
        const float GOLDEN = 2.39996323;
        float spin = 6.2831853 * fract(52.9829189 * fract(dot(gl_FragCoord.xy, vec2(0.06711056, 0.00583715))));
        c = sampleAt(sp);
        float wsum = 1.0;
        for (int i = 0; i < TAPS; ++i) {
            float f = (float(i) + 0.5) / float(TAPS);
            float r = sqrt(f) * blurPx;
            float a = float(i) * GOLDEN + spin;
            float w = exp(-2.0 * f);
            c += w * sampleAt(sp + vec2(cos(a), sin(a)) * r);
            wsum += w;
        }
        c /= wsum;
    } else {
        c = sampleAt(sp);
    }

    fragColor = c * (coverage * qt_Opacity);
}
