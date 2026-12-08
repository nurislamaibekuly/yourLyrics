#version 440

// Solarium Liquid Glass fragment shader (GLSL 440 / Metal):
// Continuous-corner SDF, smooth-union morph, dual-layer refraction,
// distance-dependent blur + broad blur-fill, chromatic aberration,
// face color grading, backdrop key/fill contrast, and vibrant rim highlights.

layout(location = 0) in vec2 qt_TexCoord0;
layout(location = 0) out vec4 fragColor;

layout(std140, binding = 0) uniform buf {
    mat4 qt_Matrix;
    float qt_Opacity;

    // Geometry & interaction (local logical px, upper-left origin)
    vec2 resolution;
    vec2 shapeOffset;
    vec2 shapeSize;
    float contentsScale;
    float cornerRadius;
    float cornerRoundness;
    vec2 touchPoint;
    float pressProgress;
    float pressGlow;
    vec2 pressStretch;
    float pressInflate;

    // Optional 2nd smooth-union SDF blob (used by MenuView liquid morph)
    vec2 auxOffset;
    vec2 auxSize;
    float auxRadius;
    float auxOpacity;
    float smoothK;

    // Backdrop sampling & refraction
    vec2 sourceExtent;
    float lastMip;
    float innerRefractionAmount;
    float innerRefractionInvH;
    float outerRefractionAmount;
    float outerRefractionInvH;
    float refractionThresh0;
    float refractionThresh1;
    float refractionOpacity;
    float hasOuterRefraction;

    // Distance-dependent blur + broad blur-fill
    float blurRadius;
    vec4 blurAlpha;
    vec4 blurDistance;
    float blurFillEnabled;
    float blurFillBlurRadius;
    float blurFillLightenOpacity;
    float blurFillDarkenOpacity;
    float blurFillNormalOpacity;

    // Chromatic aberration
    float hasAberration;
    float aberrationAmount;
    float invAberrationHeight;
    vec2 aberrationDirection;

    // Face color grading (3x4 affine + luma complement)
    vec4 faceCM0;
    vec4 faceCM1;
    vec4 faceCM2;
    float faceOpacity;
    float faceMaxLumaComplement;
    float preserveHue;

    // Backdrop key/fill edge contrast highlight
    vec2 kfDirection;
    float kfHeight;
    float kfSpread;
    float kfAmount;
    float kfEffectOffset;
    float kfColorBias;
    float wantsBiasCorrection;

    // Specular + diffuse rim highlight stage
    vec2 hlKeyDirection;
    vec2 hlFillDirection;
    float hlKeyHeight;
    float hlFillHeight;
    float hlKeySpread;
    float hlFillSpread;
    float hlKeyAmount;
    float hlFillAmount;
    vec4 hlKeyColor;
    vec4 hlFillColor;
    float hlCurvature;
    float hlEffectOffset;
    float hlDiffuseKeyHeight;
    float hlDiffuseFillHeight;
    float hlDiffuseKeySpread;
    float hlDiffuseFillSpread;
    float hlDiffuseKeyAmount;
    float hlDiffuseFillAmount;
    float hlHasDiffuse;
    float hlEffectiveGain;
    float hlGroupOpacity;
    float hlGroupBlend;
    vec4 hlGroupCM0;
    vec4 hlGroupCM1;
    vec4 hlGroupCM2;
    vec4 hlGroupCM3;
    vec4 hlGroupCM4;

    // Pre-blurred frost texture + extra capture margin around the quad (pt)
    float useFrost;
    vec2 captureExtra;
    // Opaque colour behind a backdrop item that doesn't paint its own
    // background (premultiplied; a = 0 means none).
    vec4 backdropFill;
};

layout(binding = 1) uniform sampler2D sourceTex;
layout(binding = 2) uniform sampler2D frostTex;

float saturate(float v) { return clamp(v, 0.0, 1.0); }
vec2 saturate(vec2 v) { return clamp(v, 0.0, 1.0); }
vec3 saturate(vec3 v) { return clamp(v, 0.0, 1.0); }

vec2 safeNormal(vec2 v) {
    float mag = dot(v, v);
    return mag > 1e-12 ? v * inversesqrt(mag) : vec2(1.0, 0.0);
}

// Continuous-corner squircle SDF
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
    vec2 gradient;
    if (gpLength > 0.0) {
        gradient = gp / gpLength;
    } else {
        gradient = cq.x > cq.y ? vec2(1.0, 0.0) : vec2(0.0, 1.0);
    }
    float dist = min(max(cq.x, cq.y), 0.0) + r0 * dn;
    vec2 signedGrad = gradient * vec2(q.x >= 0.0 ? 1.0 : -1.0,
                                      q.y >= 0.0 ? 1.0 : -1.0);
    return vec3(dist, signedGrad);
}

vec2 pressedSampleCoord(vec2 p) {
    if (pressInflate <= 0.0001 || (pressProgress <= 0.0005 && dot(pressStretch, pressStretch) <= 0.00001)) {
        return p;
    }
    vec2 center = shapeOffset + shapeSize * 0.5;
    vec2 local = p - center;
    local -= pressStretch * 5.0;
    float inflate = 1.0 + pressInflate * clamp(pressProgress, 0.0, 1.35);
    float ax = min(abs(pressStretch.x), 1.35);
    float ay = min(abs(pressStretch.y), 1.35);
    float sx = inflate * (1.0 + 0.065 * ax - 0.028 * ay);
    float sy = inflate * (1.0 + 0.065 * ay - 0.028 * ax);
    local /= vec2(max(0.85, sx), max(0.85, sy));
    return center + local;
}

vec3 rectField(vec2 sp, vec2 offset, vec2 size, float rad) {
    vec2 halfSize = size * 0.5;
    vec2 q = sp - offset - halfSize;
    float radius = clamp(rad, 0.0, min(halfSize.x, halfSize.y));
    if (radius <= 0.0001) {
        vec2 d = abs(q) - halfSize;
        vec2 outside = max(d, vec2(0.0));
        vec2 grad = length(outside) > 0.0001 ? safeNormal(outside)
                  : (d.x > d.y ? vec2(1.0, 0.0) : vec2(0.0, 1.0));
        vec2 sg = grad * vec2(q.x < 0.0 ? -1.0 : 1.0, q.y < 0.0 ? -1.0 : 1.0);
        return vec3(length(outside) + min(max(d.x, d.y), 0.0), sg);
    }
    vec2 fits = clamp((vec2(1.5286649465560913) - halfSize / radius) / 0.5286650061607361, 0.0, 1.0);
    float continuous = clamp((cornerRoundness - 2.0) * 0.5, 0.0, 1.0);
    return continuousCornerField(q, halfSize, radius, mix(vec2(1.0), fits, continuous));
}

vec4 glassField(vec2 p) {
    vec2 sp = pressedSampleCoord(p);
    vec3 f0 = rectField(sp, shapeOffset, shapeSize, cornerRadius);
    float dist = f0.x;
    vec2 grad = f0.yz;
    float membership = 1.0;

    float w = clamp(auxOpacity, 0.0, 1.0);
    if (w > 0.001 && min(auxSize.x, auxSize.y) > 0.5) {
        vec3 f1 = rectField(sp, auxOffset, auxSize, auxRadius);
        float k = max(smoothK, 0.0);
        float h = k > 0.0001 ? clamp(1.0 - abs(dist - f1.x) / k, 0.0, 1.0) : 0.0;
        float blend = dist <= f1.x ? 1.0 - 0.5 * h : 0.5 * h;
        float united = min(dist, f1.x) - 0.25 * k * h * h;
        vec2 normal = safeNormal(mix(f1.yz, grad, blend));
        dist = mix(dist, united, w);
        grad = safeNormal(mix(grad, normal, w));
        float support = max(membership, clamp(1.0 - f1.x / max(k, 1e-6), 0.0, 1.0));
        membership = mix(membership, support, w);
    }
    return vec4(dist, grad, membership);
}

// Backdrop stage helpers
float bg_lodForRadius(float radius) {
    float q = radius < 2.0 ? 1.0 + 0.5 * radius : radius;
    return max(0.0, log2(max(q, 1e-6)));
}

float bg_blurStopRamp(float value, float lower, float upper) {
    float span = upper - lower;
    if (abs(span) <= 1e-6) return value < upper ? 0.0 : 1.0;
    return saturate((value - lower) / span);
}

vec3 bg_blurStopWeights(float value) {
    return vec3(
        bg_blurStopRamp(value, blurDistance.x, blurDistance.y),
        bg_blurStopRamp(value, blurDistance.y, blurDistance.z),
        bg_blurStopRamp(value, blurDistance.z, blurDistance.w));
}

vec4 bg_sampleSourceLOD(vec2 pTexels, float lod) {
    vec2 uv = clamp(pTexels / max(sourceExtent, vec2(1.0)), vec2(0.001), vec2(0.999));
    return textureLod(sourceTex, uv, clamp(lod, 0.0, lastMip));
}

vec4 bg_sampleDiamond(vec2 pTexels, float radius) {
    float lod = bg_lodForRadius(radius);
    // Offset by half a texel *of the sampled mip* so the 4 taps form a tent
    // filter instead of collapsing into one blocky bilinear lookup.
    vec2 d = vec2(0.5 * exp2(lod));
    return 0.25 * (bg_sampleSourceLOD(pTexels + vec2( d.x,  d.y), lod) +
                   bg_sampleSourceLOD(pTexels + vec2( d.x, -d.y), lod) +
                   bg_sampleSourceLOD(pTexels + vec2(-d.x,  d.y), lod) +
                   bg_sampleSourceLOD(pTexels + vec2(-d.x, -d.y), lod));
}

// Smooth disc blur: 16 golden-angle taps + centre, Gaussian-weighted, read
// from a mip ~2.4x finer than the radius so neighbouring taps overlap and
// box-filtered mip blocks never show.
vec4 bg_blur(vec2 pTexels, float radius) {
    if (radius < 1.0) return bg_sampleSourceLOD(pTexels, 0.0);
    float lod = max(0.0, log2(radius) - 1.5);
    const int TAPS = 16;
    const float GOLDEN = 2.39996323;
    // Per-pixel rotation (interleaved gradient noise) turns residual mip
    // block structure into fine, invisible grain.
    float spin = 6.2831853 * fract(52.9829189 * fract(dot(gl_FragCoord.xy, vec2(0.06711056, 0.00583715))));
    vec4 acc = bg_sampleSourceLOD(pTexels, lod);
    float wsum = 1.0;
    for (int i = 0; i < TAPS; ++i) {
        float f = (float(i) + 0.5) / float(TAPS);
        float r = sqrt(f);
        float a = float(i) * GOLDEN + spin;
        float w = exp(-2.0 * f);
        acc += w * bg_sampleSourceLOD(pTexels + vec2(cos(a), sin(a)) * (r * radius), lod);
        wsum += w;
    }
    return acc / wsum;
}

vec4 bg_sampleFrost(vec2 pTexels) {
    vec2 uv = clamp(pTexels / max(sourceExtent, vec2(1.0)), vec2(0.001), vec2(0.999));
    return texture(frostTex, uv);
}

vec4 bg_sampleAtRadius(vec2 pTexels, float radius) {
    return useFrost != 0.0 ? bg_sampleFrost(pTexels) : bg_blur(pTexels, radius);
}


vec3 bg_straight(vec4 pma) {
    // Transparent backdrop texels show what is really behind the item,
    // instead of being un-premultiplied into a smeared, over-bright colour.
    if (backdropFill.a > 0.001)
        return pma.rgb + backdropFill.rgb * (1.0 - pma.a);
    vec3 rgb = pma.rgb;
    rgb.x = abs(rgb.x) < 1e-6 ? 0.0 : rgb.x;
    rgb.y = abs(rgb.y) < 1e-6 ? 0.0 : rgb.y;
    rgb.z = abs(rgb.z) < 1e-6 ? 0.0 : rgb.z;
    return rgb / max(pma.a, 1e-6);
}

// Chromatic split on the frost texture: 3 taps along the refraction delta.
vec4 bg_aberrateFrost(vec2 center, vec2 delta) {
    vec4 r = bg_sampleFrost(center + delta);
    vec4 g = bg_sampleFrost(center);
    vec4 b = bg_sampleFrost(center - delta);
    float a = (r.a + g.a + b.a) / 3.0;
    vec3 c = vec3(bg_straight(r).r, bg_straight(g).g, bg_straight(b).b);
    return vec4(c * a, a);
}

vec3 bg_faceAffine(vec3 c) {
    return vec3(
        dot(c, faceCM0.xyz) + faceCM0.w,
        dot(c, faceCM1.xyz) + faceCM1.w,
        dot(c, faceCM2.xyz) + faceCM2.w);
}

vec2 bg_displacedGradient(vec2 g, vec2 texelsPerPt) {
    return g * texelsPerPt;
}

vec2 bg_directionalGradient(vec2 g, vec2 dir) {
    vec2 captureRes = resolution + 2.0 * captureExtra;
    vec2 a = vec2(1.0 / max(captureRes.x, 1.0), 0.0);
    vec2 b = vec2(0.0, 1.0 / max(captureRes.y, 1.0));
    vec2 ra = vec2(dot(a, dir), dir.x * a.y - dir.y * a.x);
    vec2 rb = vec2(dot(b, dir), dir.x * b.y - dir.y * b.x);
    vec2 v = vec2(dot(ra, g), dot(rb, g));
    return v.yx * sourceExtent;
}

float bg_refractionCurve(float dist, float amount, float invH) {
    float h = saturate((-dist) * invH);
    return amount * (1.0 - saturate(sqrt(h * (2.0 - h))));
}

vec4 bg_aberrate(vec2 center, vec2 delta, float radius) {
    vec4 acc = vec4(0.0);
    float alpha = 0.0;
    vec4 s = bg_sampleDiamond(center + delta, radius);
    vec3 c = bg_straight(s); acc.r += c.r; alpha += s.a;
    s = bg_sampleDiamond(center + delta * (2.0 / 3.0), radius); c = bg_straight(s);
    acc.r += c.r * (2.0 / 3.0); acc.g += c.g * (1.0 / 3.0); alpha += s.a;
    s = bg_sampleDiamond(center + delta * (1.0 / 3.0), radius); c = bg_straight(s);
    acc.r += c.r * (1.0 / 3.0); acc.g += c.g * (2.0 / 3.0); alpha += s.a;
    s = bg_sampleDiamond(center, radius); c = bg_straight(s);
    acc.g += c.g; alpha += s.a;
    s = bg_sampleDiamond(center - delta * (1.0 / 3.0), radius); c = bg_straight(s);
    acc.g += c.g * (2.0 / 3.0); acc.b += c.b * (1.0 / 3.0); alpha += s.a;
    s = bg_sampleDiamond(center - delta * (2.0 / 3.0), radius); c = bg_straight(s);
    acc.g += c.g * (1.0 / 3.0); acc.b += c.b * (2.0 / 3.0); alpha += s.a;
    s = bg_sampleDiamond(center - delta, radius); c = bg_straight(s);
    acc.b += c.b; alpha += s.a;
    float a = alpha / 7.0;
    return vec4(acc.rgb * vec3(0.5, 1.0 / 3.0, 0.5) * a, a);
}

vec4 bg_sourceOver(vec4 src, vec4 dst) {
    return src + dst * (1.0 - src.a);
}

vec3 bg_lumaComplement(vec3 rgb) {
    if (faceMaxLumaComplement <= 0.0) return rgb;
    float l = dot(rgb, vec3(0.2126, 0.7152, 0.0722));
    float a = saturate(1.0 - l * faceMaxLumaComplement);
    return mix(vec3(a * l), a * rgb, vec3(1.0 + 0.3 * (1.0 - a)));
}

// Highlight stage helpers
float hl_nativeEpsilon() { return 0.000100016594; }
float hl_safeDenominator(float v) { return max(v, hl_nativeEpsilon()); }
float hl_correctedWeight(float lobe, float amount) {
    return lobe / hl_safeDenominator(1.0 + (1.0 - lobe) * amount);
}

float hl_lobe(float x, float fw, vec2 normal, vec2 direction,
              float height, float spread, float curve, bool curvedProfile) {
    float radial = saturate(x / max(height, hl_nativeEpsilon()));
    float profile = curvedProfile
        ? mix(radial < 1.0 ? 1.0 : 0.0, 1.0 - radial, curve)
        : 1.0 - radial;
    float band = saturate(x / fw + 0.5)
               * profile
               * saturate((height - x) / fw + 0.5);
    float angular = saturate(
        (dot(direction, normal) - spread) /
        max(1.0 - spread, hl_nativeEpsilon()));
    return x < -5.0 ? 0.0 : band * angular;
}

vec4 hl_main(vec4 field) {
    float gradientLength = length(field.gb);
    if (field.a == 0.0 || gradientLength <= 1e-12) return vec4(0.0);
    vec2 normal = field.gb / gradientLength;
    float x = -(field.r + hlEffectOffset) / gradientLength;
    float fw = max((abs(normal.x) + abs(normal.y)) / max(contentsScale, 0.5), hl_nativeEpsilon());

    vec2 resolvedFillDirection = hlHasDiffuse != 0.0 ? -hlKeyDirection : hlFillDirection;
    float key = hl_lobe(x, fw, normal, hlKeyDirection,
                        hlKeyHeight, hlKeySpread, hlCurvature, true);
    float fill = hl_lobe(x, fw, normal, resolvedFillDirection,
                         hlFillHeight, hlFillSpread, hlCurvature, true);
    float diffuseKey = 0.0;
    float diffuseFill = 0.0;
    if (hlHasDiffuse != 0.0) {
        diffuseKey = hl_lobe(x, fw, normal, hlKeyDirection,
                             hlDiffuseKeyHeight, hlDiffuseKeySpread, 1.0, false);
        diffuseFill = hl_lobe(x, fw, normal, resolvedFillDirection,
                              hlDiffuseFillHeight, hlDiffuseFillSpread, 1.0, false);
    }

    if (key + fill + diffuseKey + diffuseFill < hl_nativeEpsilon()) {
        return vec4(0.0);
    }
    float keyWeight = hl_correctedWeight(key, hlKeyAmount);
    float fillWeight = hl_correctedWeight(fill, hlFillAmount);
    if (hlHasDiffuse != 0.0) {
        keyWeight += hl_correctedWeight(diffuseKey, hlDiffuseKeyAmount);
        fillWeight += hl_correctedWeight(diffuseFill, hlDiffuseFillAmount);
    }
    vec4 res = hlKeyColor * keyWeight + hlFillColor * fillWeight;
    res *= field.a;
    return vec4(res.rgb * hlEffectiveGain, res.a) * hlGroupOpacity;
}

vec4 hl_composite(vec4 reflection, vec4 destination) {
    if (hlGroupBlend == 0.0) return bg_sourceOver(reflection, destination);
    vec4 inputColor = vec4(destination.rgb / max(destination.a, 1e-6), destination.a);
    vec4 transformed = inputColor.r * hlGroupCM0
                     + inputColor.g * hlGroupCM1
                     + inputColor.b * hlGroupCM2
                     + inputColor.a * hlGroupCM3
                     + hlGroupCM4;
    float alpha = saturate(transformed.a) * saturate(reflection.a);
    return vec4(transformed.rgb * alpha, alpha) + destination * (1.0 - alpha);
}

void main() {
    vec2 p = qt_TexCoord0 * resolution;
    vec2 captureRes = resolution + 2.0 * captureExtra;
    vec2 texelsPerPt = sourceExtent / max(captureRes, vec2(1.0));
    vec2 backdropP = (p + captureExtra) * texelsPerPt;

    vec4 field = glassField(p);
    float dist = field.r;
    vec2 gradient = field.gb;
    float fw = max((abs(gradient.x) + abs(gradient.y)) / max(contentsScale, 0.5), 1e-4);
    float coverage = saturate(0.5 - dist / fw) * field.a;

    // Backdrop key/fill edge contrast highlight
    float highlight = 0.0;
    if (kfHeight > 0.0) {
        float x = dist + kfEffectOffset;
        float halfAA = 0.5 * fw;
        bool excluded = x >= halfAA || (kfHeight + halfAA <= -x);
        if (!excluded && field.a != 0.0) {
            float invH = 1.0 / kfHeight;
            float invAA = 1.0 / fw;
            float v = 1.0 - saturate(-x * invH);
            float edgeGain = mix(v != 0.0 ? 1.0 : 0.0, v, 0.75);
            float edgeMask = saturate((x + kfHeight) * invAA + 0.5);
            float spatial = edgeGain * field.a * edgeMask * saturate(0.5 - x * invAA);
            float spreadDenom = max(1.0 - kfSpread, 1e-6);
            float directional = dot(kfDirection, gradient);
            vec2 lobes = saturate((vec2(directional, -directional) - kfSpread) / spreadDenom);
            lobes *= spatial;
            lobes /= max(vec2(1e-6), 1.0 + kfAmount * (1.0 - lobes));
            highlight = lobes.x + lobes.y;
        }
    }

    vec4 result = vec4(0.0);
    if (coverage > 0.0) {
        float inner = bg_refractionCurve(dist, innerRefractionAmount, innerRefractionInvH);
        vec2 faceP = backdropP + bg_displacedGradient(gradient, texelsPerPt) * inner;
        float adjustedDist = dist + inner;
        vec3 w = bg_blurStopWeights(adjustedDist);
        float radius = (blurAlpha.x - dot(blurAlpha.yzw, w)) * blurRadius;

        vec4 facePMA;
        if (hasAberration != 0.0 && aberrationAmount != 0.0) {
            float aberr = bg_refractionCurve(dist, aberrationAmount, invAberrationHeight);
            vec2 delta = bg_directionalGradient(gradient, aberrationDirection) * aberr;
            facePMA = useFrost != 0.0 ? bg_aberrateFrost(faceP, delta)
                                      : bg_aberrate(faceP, delta, radius);
        } else {
            facePMA = bg_sampleAtRadius(faceP, radius);
        }
        vec3 face = bg_straight(facePMA);
        float faceA = 1.0;

        if (blurFillEnabled != 0.0) {
            vec3 broad = bg_straight(useFrost != 0.0 ? bg_sampleFrost(backdropP)
                                                     : bg_blur(backdropP, blurFillBlurRadius));
            vec3 base = blurFillDarkenOpacity * min(face, broad)
                      + blurFillLightenOpacity * max(face, broad)
                      + (1.0 - blurFillDarkenOpacity - blurFillLightenOpacity) * face;
            face = mix(base, broad, blurFillNormalOpacity);
        }

        float outerT = saturate((dist - refractionThresh0) /
                                max(refractionThresh1 - refractionThresh0, 1e-6));
        float outerMix = outerT * refractionOpacity;
        if (hasOuterRefraction != 0.0 && outerMix > 0.0) {
            float outer = bg_refractionCurve(dist, outerRefractionAmount, outerRefractionInvH);
            float outerDist = dist + outer;
            vec3 ow = bg_blurStopWeights(outerDist);
            float outerRadius = (blurAlpha.x - dot(blurAlpha.yzw, ow)) * blurRadius;
            vec2 outerP = backdropP + bg_displacedGradient(gradient, texelsPerPt) * outer;
            vec4 outerPMA = bg_sampleAtRadius(outerP, outerRadius);
            face = mix(face, bg_straight(outerPMA), outerMix);
            faceA = mix(faceA, outerPMA.a, outerMix);
        }

        face = bg_lumaComplement(face);
        face = mix(face, bg_faceAffine(face), faceOpacity);

        result = vec4(face, faceA) * coverage;
    }

    if (highlight > 1e-6) {
        float alphaComplement = 1.0 - result.a;
        vec3 backdropOriginal = vec3(0.0);
        vec3 highlightRGB = result.rgb;
        if (result.a < 1.0) {
            backdropOriginal = bg_straight(bg_sampleSourceLOD(backdropP, 0.0));
            vec3 transformed = bg_faceAffine(bg_lumaComplement(backdropOriginal));
            if (wantsBiasCorrection != 0.0) {
                transformed = kfColorBias < 0.0
                    ? min(transformed, backdropOriginal)
                    : max(transformed, backdropOriginal);
            }
            vec3 fill = mix(backdropOriginal, transformed, faceOpacity * highlight);
            highlightRGB += alphaComplement * fill;
        }
        float bias = kfColorBias * highlight;
        highlightRGB *= 1.0 + bias * (3.0 - 2.0 * highlightRGB);
        result.rgb = highlightRGB - (1.0 - result.a) * backdropOriginal;
    }

    // SDR output clamp
    if (result.a > 1e-6) {
        vec3 c = result.rgb / result.a;
        if (preserveHue != 0.0) {
            float peak = max(c.r, max(c.g, c.b));
            if (peak > 1.0) c *= 1.0 / peak;
        } else {
            c = clamp(c, vec3(0.0), vec3(1.0));
        }
        result.rgb = c * result.a;
    }

    // Specular + diffuse rim highlight stage
    if (hlGroupOpacity > 0.0) {
        result = hl_composite(hl_main(field), result);
    }

    // Interactive touch press-light glow
    float press = clamp(pressProgress, 0.0, 1.0);
    if (press > 0.0001 && pressGlow > 0.0) {
        float rad = clamp(min(shapeSize.x, shapeSize.y) * 0.8, 24.0, 140.0);
        vec2 delta = (p - touchPoint) / rad;
        float glow = exp(-2.0 * dot(delta, delta)) * press * pressGlow * coverage;
        result.rgb = mix(result.rgb, vec3(result.a), clamp(glow, 0.0, 1.0));
    }

    fragColor = result * qt_Opacity;
}
