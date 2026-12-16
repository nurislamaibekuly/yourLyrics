#version 440

// First-launch Hello screen Liquid Glass (port of HELLO_SOLARIUM_FS in
// src/renderer/ui/hello-screen.js on the legacy Electron app):
// the app icon's distance field melts into a droplet, which then writes the
// word "hello" as an analytic capsule-chain SDF while the camera pulls back.
// Afterwards the word un-writes from its start while the next greeting is
// written behind it (word A erasing, word B writing).
// The optics are the Solarium backdrop + highlight stages with the resolved
// Hello material (see HelloScreen.qml).

layout(location = 0) in vec2 qt_TexCoord0;
layout(location = 0) out vec4 fragColor;

layout(std140, binding = 0) uniform buf {
    mat4 qt_Matrix;
    float qt_Opacity;

    // Viewport (logical px, upper-left origin) and display scale
    vec2 resolution;
    float contentsScale;
    // Backdrop capture size in texels; texels per logical px
    vec2 sourceExtent;
    float texelsPerPt;
    float lastMip;
    // Live backdrop fade (backdrop composited over black)
    float backdropAlpha;

    // Hello geometry
    vec4 iconRect;
    vec4 helloRect;
    float scribbleP;
    float scribbleElapsed;
    float strokeRadius;
    vec2 dotCenter;
    float dotRadius;
    float morphT;
    float iconScale;
    float iconDilate;
    float showHello;
    vec2 camFocus;
    vec2 camCenter;
    float camScale;

    // Backdrop stage
    float innerRefractionAmount;
    float innerRefractionInvH;
    float outerRefractionAmount;
    float outerRefractionInvH;
    float refractionThresh0;
    float refractionThresh1;
    float refractionOpacity;
    float blurRadius;
    float blurFillBlurRadius;
    float blurFillLightenOpacity;
    float blurFillDarkenOpacity;
    float blurFillNormalOpacity;
    float aberrationAmount;
    float invAberrationHeight;
    vec4 faceCM0;
    vec4 faceCM1;
    vec4 faceCM2;
    vec2 kfDirection;
    float kfHeight;
    float kfSpread;
    float kfAmount;
    float kfEffectOffset;
    float kfColorBias;
    float shadowOffsetY;
    float shadowInvRadius;
    float shadowBlurRadius;
    float shadowOpacity;
    float shadowContribution;
    float shadowFaceOpacity;
    vec4 shadowCM;

    // Highlight stage
    vec2 hlKeyDirection;
    float hlKeyHeight;
    float hlFillHeight;
    float hlKeySpread;
    float hlFillSpread;
    float hlKeyAmount;
    float hlFillAmount;
    vec4 hlKeyColor;
    vec4 hlFillColor;
    float hlCurvature;
    float hlDiffuseKeyHeight;
    float hlDiffuseFillHeight;
    float hlDiffuseKeySpread;
    float hlDiffuseFillSpread;
    float hlDiffuseKeyAmount;
    float hlDiffuseFillAmount;
    float hlEffectiveGain;
    float hlGroupOpacity;

    // Greeting rewrite: rows of each word in curveTex, A's erased tail and
    // B's written head in scribble progress units, B's bounce clock.
    float wordA;
    float tailA;
    float wordB;
    float headB;
    float elapsedB;
    float showB;
};

layout(binding = 1) uniform sampler2D sourceTex;
layout(binding = 2) uniform sampler2D iconSdfTex;
layout(binding = 3) uniform sampler2D curveTex;

const int SEG_COUNT = 512;
const int CHUNK_SIZE = 16;
const int CHUNK_COUNT = 32;
const float SCRIBBLE_DUR = 3.55;
const float BOUNCE_SETTLE = 1.20;
const float HELLO_VB_W = 1230.94;
// Packing ranges, matching src/ui/helloimageprovider.cpp
const float POS_MIN = -0.25;
const float POS_SPAN = 1.5;
const float SDF_RANGE = 384.0;
const float SDF_SIZE = 512.0;
const int CURVE_ROWS = 7;

float saturate(float v) { return clamp(v, 0.0, 1.0); }
vec2 saturate(vec2 v) { return clamp(v, 0.0, 1.0); }
vec3 saturate(vec3 v) { return clamp(v, 0.0, 1.0); }

// ---------------------------------------------------------------------------
// Packed data textures

float unpack16(vec4 t) {
    vec2 b = floor(t.rg * 255.0 + 0.5);
    return (b.x * 256.0 + b.y) / 65535.0;
}
// Row offset of the word being sampled (a multiple of CURVE_ROWS).
int g_wordRow = 0;

float curveValue(int x, int row) {
    return unpack16(texelFetch(curveTex, ivec2(x, row + g_wordRow), 0));
}
float curvePos(int x, int row) {
    return POS_MIN + curveValue(x, row) * POS_SPAN;
}
bool penUp(int i) {
    return texelFetch(curveTex, ivec2(i, g_wordRow), 0).b > 0.5;
}

// Vertex i of the stroke in screen px, with its post-birth settle applied.
// xy = position, z = radius scale.
vec3 helloVertex(int i, float swayAmp, float elapsed) {
    vec2 base = helloRect.xy + vec2(curvePos(i, 0), curvePos(i, 1)) * helloRect.zw;
    float birth = curveValue(i, 4) * SCRIBBLE_DUR;
    float age = elapsed - birth;
    if (age > 0.0 && age < BOUNCE_SETTLE) {
        vec2 dir = vec2(curveValue(i, 2), curveValue(i, 3)) * 2.0 - 1.0;
        float startRamp = min(1.0, float(i) / 12.0);
        // Fresh ink puffs up just behind the pen tip, then springs back to
        // its resting thickness with a small undershoot (iOS Hello).
        float pulse = exp(-age * 6.0) * sin(age * 10.0);
        float sway = startRamp * swayAmp * 0.2 * pulse;
        float rad = 1.0 + startRamp * 0.72 * pulse;
        return vec3(base + dir * sway, rad);
    }
    return vec3(base, 1.0);
}

float activeSegsAtProgress(float p) {
    if (p <= 0.0) return 0.0;
    if (p >= 1.0) return float(SEG_COUNT);
    int lo = 0;
    int hi = SEG_COUNT;
    for (int iter = 0; iter < 10; ++iter) {
        if (lo + 1 >= hi) break;
        int mid = (lo + hi) / 2;
        if (curveValue(mid, 5) <= p) lo = mid;
        else hi = mid;
    }
    float cLo = curveValue(lo, 5);
    float span = max(curveValue(hi, 5) - cLo, 1e-6);
    return float(lo) + (p - cLo) / span;
}

// Bilinear sample of the icon distance field: x = distance (SDF texels),
// yz = gradient direction.
vec3 iconSdfAt(vec2 uv) {
    vec2 tc = uv * SDF_SIZE - 0.5;
    vec2 f = fract(tc);
    ivec2 i0 = ivec2(floor(tc));
    vec3 acc = vec3(0.0);
    for (int k = 0; k < 4; ++k) {
        ivec2 o = ivec2(k & 1, k >> 1);
        ivec2 c = clamp(i0 + o, ivec2(0), ivec2(int(SDF_SIZE) - 1));
        vec4 t = texelFetch(iconSdfTex, c, 0);
        float d = unpack16(t) * (2.0 * SDF_RANGE) - SDF_RANGE;
        float a = floor(t.b * 255.0 + 0.5) / 256.0 * 6.28318531;
        float w = (o.x == 1 ? f.x : 1.0 - f.x) * (o.y == 1 ? f.y : 1.0 - f.y);
        acc += w * vec3(d, cos(a), sin(a));
    }
    return acc;
}

// ---------------------------------------------------------------------------
// Glass field

vec4 sminField(vec4 a, vec4 b, float k) {
    float h = clamp(0.5 + 0.5 * (b.r - a.r) / max(k, 0.001), 0.0, 1.0);
    float d = mix(b.r, a.r, h) - k * h * (1.0 - h);
    vec2 n = normalize(mix(b.gb, a.gb, h) + vec2(1e-5));
    return vec4(d, n, 1.0);
}

vec4 sampleIconField(vec2 p) {
    vec2 center = iconRect.xy + iconRect.zw * 0.5;
    float sc = max(iconScale, 0.04);
    vec2 scaledP = center + (p - center) / sc;
    vec2 local = scaledP - iconRect.xy;
    vec2 uv = clamp(local / max(iconRect.zw, vec2(1.0)), 0.001, 0.999);
    vec3 s = iconSdfAt(uv);
    float dCss = s.x * (iconRect.z / SDF_SIZE) * sc - iconDilate;
    vec2 over = max(max(-local, local - iconRect.zw), vec2(0.0));
    dCss += length(over) * sc;
    vec2 n = length(s.yz) > 1e-4 ? normalize(s.yz) : vec2(0.0, -1.0);
    return vec4(dCss, n, 1.0);
}

vec4 sampleDotField(vec2 p) {
    vec2 diff = p - dotCenter;
    float len = length(diff);
    vec2 n = len > 1e-4 ? diff / len : vec2(0.0, -1.0);
    return vec4(len - dotRadius, n, 1.0);
}

// One word's stroke between progress tailP and headP; the start dot shows
// while nothing is written yet only when startDot is set.
vec4 sampleAnalyticWord(vec2 screenP, float word, float tailP, float headP,
                        float elapsed, bool startDot) {
    g_wordRow = int(word + 0.5) * CURVE_ROWS;
    vec2 p = camFocus + (screenP - camCenter) / camScale;

    float maxR = strokeRadius * 1.5;
    float swayAmp = (15.5 / HELLO_VB_W) * helloRect.z;
    // Longer words (bonjour, merhaba) run past the "hello" box.
    float margin = maxR + 60.0 + 0.14 * helloRect.z;
    vec2 boxMin = helloRect.xy - vec2(margin);
    vec2 boxMax = helloRect.xy + helloRect.zw + vec2(margin);
    vec2 outVec = max(max(boxMin - p, p - boxMax), vec2(0.0));
    if (dot(outVec, outVec) > 0.0) {
        return vec4((length(outVec) + 52.0) * camScale, vec2(0.0, -1.0), 1.0);
    }

    float activeSegs = activeSegsAtProgress(headP);
    float tailSegs = activeSegsAtProgress(tailP);
    if (activeSegs <= 0.001 || tailSegs >= activeSegs - 0.001) {
        if (!startDot)
            return vec4(1e4, vec2(0.0, -1.0), 1.0);
        vec2 startP = helloVertex(0, swayAmp, elapsed).xy;
        vec2 diff = p - startP;
        float len = length(diff);
        return vec4((len - strokeRadius) * camScale, len > 1e-4 ? diff / len : vec2(0.0, -1.0), 1.0);
    }

    float minSignedD = 1e20;
    float bestDist = 1e20;
    vec2 bestV = vec2(0.0, -1.0);
    int totalActive = int(ceil(activeSegs));
    int firstSeg = int(floor(tailSegs));

    for (int c = 0; c < CHUNK_COUNT; ++c) {
        int baseIdx = c * CHUNK_SIZE;
        if (baseIdx >= totalActive) break;
        if (baseIdx + CHUNK_SIZE <= firstSeg) continue;
        vec4 bounds = vec4(curvePos(c * 4 + 0, 6), curvePos(c * 4 + 1, 6),
                           curvePos(c * 4 + 2, 6), curvePos(c * 4 + 3, 6));
        vec2 bMin = helloRect.xy + bounds.xy * helloRect.zw - vec2(swayAmp);
        vec2 bMax = helloRect.xy + bounds.zw * helloRect.zw + vec2(swayAmp);
        vec2 cOut = max(max(bMin - p, p - bMax), vec2(0.0));
        float cDist = length(cOut);
        if (cDist - maxR > min(minSignedD, 52.0)) continue;

        int startIdx = max(baseIdx, firstSeg);
        int endIdx = min(baseIdx + CHUNK_SIZE, totalActive);
        vec3 va = helloVertex(startIdx, swayAmp, elapsed);
        for (int i = startIdx; i < endIdx; ++i) {
            vec3 vb = helloVertex(i + 1, swayAmp, elapsed);
            if (penUp(i)) {
                va = vb;
                continue;
            }
            vec2 a = va.xy;
            vec2 b = vb.xy;
            float rA = va.z * strokeRadius;
            float rB = vb.z * strokeRadius;
            if (i == totalActive - 1) {
                float frac = clamp(activeSegs - float(i), 0.0, 1.0);
                b = mix(a, b, frac);
                rB = mix(rA, rB, frac);
            }
            if (i == firstSeg) {
                float frac = clamp(tailSegs - float(i), 0.0, 1.0);
                a = mix(a, b, frac);
                rA = mix(rA, rB, frac);
            }
            vec2 pa = p - a;
            vec2 ba = b - a;
            float denom = dot(ba, ba);
            float h = denom > 1e-6 ? clamp(dot(pa, ba) / denom, 0.0, 1.0) : 0.0;
            vec2 v = pa - ba * h;
            float dist = length(v);
            float signedD = dist - mix(rA, rB, h);
            if (signedD < minSignedD) {
                minSignedD = signedD;
                bestDist = dist;
                bestV = v;
            }
            va = vb;
        }
    }
    vec2 n = bestDist > 1e-4 ? bestV / bestDist : vec2(0.0, -1.0);
    return vec4(minSignedD * camScale, n, 1.0);
}

vec4 sampleAnalyticHello(vec2 p) {
    vec4 a = sampleAnalyticWord(p, wordA, tailA, scribbleP, scribbleElapsed, tailA <= 0.0);
    if (showB < 0.5) return a;
    vec4 b = sampleAnalyticWord(p, wordB, 0.0, headB, elapsedB, false);
    return b.r < a.r ? b : a;
}

vec4 glassField(vec2 p) {
    if (showHello > 0.5) {
        return sampleAnalyticHello(p);
    }
    vec4 iconF = sampleIconField(p);
    if (morphT <= 0.0005) return iconF;
    vec4 dotF = sampleDotField(p);
    if (morphT >= 0.9995) return dotF;
    float swallow = smoothstep(0.62, 0.96, morphT);
    iconF.r += swallow * 90.0;
    float k = 28.0 * sin(3.14159265 * morphT);
    return sminField(iconF, dotF, k);
}

// ---------------------------------------------------------------------------
// Backdrop stage (Solarium)

// The live backdrop, faded in over black exactly like the visible one.
vec4 bg_sampleSourceLOD(vec2 pTexels, float lod) {
    vec2 uv = clamp(pTexels / max(sourceExtent, vec2(1.0)), vec2(0.0), vec2(1.0));
    vec4 s = textureLod(sourceTex, uv, clamp(lod, 0.0, lastMip));
    return vec4(s.rgb * backdropAlpha, 1.0);
}

float bg_lodForRadius(float radius) {
    float q = radius < 2.0 ? 1.0 + 0.5 * radius : radius;
    return max(0.0, log2(max(q, 1e-6)));
}

vec4 bg_sampleAtRadius(vec2 p, float radius) {
    return bg_sampleSourceLOD(p, bg_lodForRadius(radius));
}

vec4 bg_sampleDiamond(vec2 p, float radius) {
    float lod = bg_lodForRadius(radius);
    vec2 d = vec2(0.25 * lod);
    return 0.25 * (bg_sampleSourceLOD(p + vec2( d.x,  d.y), lod) +
                   bg_sampleSourceLOD(p + vec2( d.x, -d.y), lod) +
                   bg_sampleSourceLOD(p + vec2(-d.x,  d.y), lod) +
                   bg_sampleSourceLOD(p + vec2(-d.x, -d.y), lod));
}

// Smooth disc blur for the broad fill (box-filtered mips would show blocks).
vec4 bg_blur(vec2 pTexels, float radius) {
    if (radius < 1.0) return bg_sampleSourceLOD(pTexels, 0.0);
    float lod = max(0.0, log2(radius) - 1.5);
    const int TAPS = 16;
    const float GOLDEN = 2.39996323;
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

vec3 bg_straight(vec4 pma) {
    vec3 rgb = pma.rgb;
    rgb.x = abs(rgb.x) < 1e-6 ? 0.0 : rgb.x;
    rgb.y = abs(rgb.y) < 1e-6 ? 0.0 : rgb.y;
    rgb.z = abs(rgb.z) < 1e-6 ? 0.0 : rgb.z;
    return rgb / max(pma.a, 1e-6);
}

vec3 bg_faceAffine(vec3 c) {
    return vec3(dot(c, faceCM0.xyz) + faceCM0.w,
                dot(c, faceCM1.xyz) + faceCM1.w,
                dot(c, faceCM2.xyz) + faceCM2.w);
}

vec2 bg_displacedGradient(vec2 g) {
    return g * texelsPerPt;
}

// Chromatic aberration along +y, as resolved for the Hello material.
vec2 bg_aberrationGradient(vec2 g) {
    vec2 extent = resolution;
    return vec2(g.x / max(extent.y, 1.0), -g.y / max(extent.x, 1.0)) * sourceExtent;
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

float bg_cdfCurve(float t) {
    float x = saturate(0.25 * t + 0.5);
    float z = 4.0 * x - 2.0;
    return (((0.002954483 * z * z - 0.034454346) * z * z
            + 0.16821289) * z * z - 0.560546875) * z + 0.5;
}

vec4 bg_sourceOver(vec4 src, vec4 dst) {
    return src + dst * (1.0 - src.a);
}

vec4 bg_main(vec2 p, vec4 field) {
    vec2 backdropP = p * texelsPerPt;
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

    // Soft drop shadow below the glass
    vec4 result = vec4(0.0);
    // The shadow needs a second field evaluation; skip pixels it can't reach.
    float shadowReach = abs(shadowOffsetY) + 4.0 / max(shadowInvRadius, 1e-4);
    if (coverage < 1.0 && shadowOpacity > 0.0 && dist < shadowReach) {
        vec4 sf = glassField(p + vec2(0.0, shadowOffsetY));
        float shadowCoverage = shadowOpacity * sf.a * bg_cdfCurve(sf.r * shadowInvRadius);
        if (shadowCoverage > 1e-5) {
            vec3 sc = bg_straight(bg_sampleAtRadius(backdropP, shadowBlurRadius));
            vec3 shadowRGB = sc * shadowCM.rgb * shadowContribution;
            float shadowA = mix(shadowFaceOpacity, 1.0, shadowContribution);
            result = vec4(shadowRGB, shadowA) * shadowCoverage;
        }
    }

    if (coverage > 0.0) {
        float inner = bg_refractionCurve(dist, innerRefractionAmount, innerRefractionInvH);
        vec2 faceP = backdropP + bg_displacedGradient(gradient) * inner;
        float radius = blurRadius;

        vec4 facePMA;
        if (aberrationAmount != 0.0) {
            float aberr = bg_refractionCurve(dist, aberrationAmount, invAberrationHeight);
            vec2 delta = bg_aberrationGradient(gradient) * aberr;
            facePMA = bg_aberrate(faceP, delta, radius);
        } else {
            facePMA = bg_sampleAtRadius(faceP, radius);
        }
        vec3 face = bg_straight(facePMA);
        float faceA = 1.0;

        vec3 broad = bg_straight(bg_blur(backdropP, blurFillBlurRadius));
        vec3 base = blurFillDarkenOpacity * min(face, broad)
                  + blurFillLightenOpacity * max(face, broad)
                  + (1.0 - blurFillDarkenOpacity - blurFillLightenOpacity) * face;
        face = mix(base, broad, blurFillNormalOpacity);

        if (refractionOpacity > 0.0) {
            float outer = bg_refractionCurve(dist, outerRefractionAmount, outerRefractionInvH);
            vec2 outerP = backdropP + bg_displacedGradient(gradient) * outer;
            vec4 outerPMA = bg_sampleAtRadius(outerP, blurRadius);
            float t = saturate((dist - refractionThresh0) /
                               (refractionThresh1 - refractionThresh0));
            float outerMix = t * refractionOpacity;
            face = mix(face, bg_straight(outerPMA), outerMix);
            faceA = mix(faceA, outerPMA.a, outerMix);
        }

        face = bg_faceAffine(face);
        result = mix(result, vec4(face, faceA), coverage);
    }

    if (highlight > 1e-6) {
        float alphaComplement = 1.0 - result.a;
        vec3 backdropOriginal = vec3(0.0);
        vec3 highlightRGB = result.rgb;
        if (result.a < 1.0) {
            backdropOriginal = bg_straight(bg_sampleSourceLOD(backdropP, 0.0));
            vec3 transformed = bg_faceAffine(backdropOriginal);
            transformed = kfColorBias < 0.0
                ? min(transformed, backdropOriginal)
                : max(transformed, backdropOriginal);
            vec3 fill = mix(backdropOriginal, transformed, highlight);
            highlightRGB += alphaComplement * fill;
        }
        float bias = kfColorBias * highlight;
        highlightRGB *= 1.0 + bias * (3.0 - 2.0 * highlightRGB);
        result.rgb = highlightRGB - (1.0 - result.a) * backdropOriginal;
    }

    // SDR clamp, preserving hue
    vec3 c = result.rgb / max(result.a, 1e-6);
    float peak = max(c.r, max(c.g, c.b));
    if (peak > 1.0) c *= 1.0 / peak;
    result.rgb = c * result.a;
    return result;
}

// ---------------------------------------------------------------------------
// Highlight stage (Solarium)

float hl_nativeEpsilon() { return 0.000100016594; }
float hl_safeDenominator(float v) { return max(v, hl_nativeEpsilon()); }
float hl_correctedWeight(float lobe, float amount) {
    return lobe / hl_safeDenominator(1.0 + (1.0 - lobe) * amount);
}

float hl_lobe(float x, float fw, vec2 normal, vec2 direction,
              float height, float spread, float curve, bool curvedProfile) {
    float radial = saturate(x / height);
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
    float x = -field.r / gradientLength;
    float fw = max((abs(normal.x) + abs(normal.y)) / max(contentsScale, 0.5), hl_nativeEpsilon());

    vec2 fillDirection = -hlKeyDirection;
    float key = hl_lobe(x, fw, normal, hlKeyDirection,
                        hlKeyHeight, hlKeySpread, hlCurvature, true);
    float fill = hl_lobe(x, fw, normal, fillDirection,
                         hlFillHeight, hlFillSpread, hlCurvature, true);
    float diffuseKey = hl_lobe(x, fw, normal, hlKeyDirection,
                               hlDiffuseKeyHeight, hlDiffuseKeySpread, 1.0, false);
    float diffuseFill = hl_lobe(x, fw, normal, fillDirection,
                                hlDiffuseFillHeight, hlDiffuseFillSpread, 1.0, false);

    if (key + fill + diffuseKey + diffuseFill < hl_nativeEpsilon()) {
        return vec4(0.0);
    }
    float keyWeight = hl_correctedWeight(key, hlKeyAmount)
                    + hl_correctedWeight(diffuseKey, hlDiffuseKeyAmount);
    float fillWeight = hl_correctedWeight(fill, hlFillAmount)
                     + hl_correctedWeight(diffuseFill, hlDiffuseFillAmount);
    vec4 res = hlKeyColor * keyWeight + hlFillColor * fillWeight;
    res *= field.a;
    return vec4(res.rgb * hlEffectiveGain, res.a) * hlGroupOpacity;
}

void main() {
    vec2 p = qt_TexCoord0 * resolution;
    vec4 field = glassField(p);
    vec4 face = bg_main(p, field);
    if (hlGroupOpacity > 0.0) face = bg_sourceOver(hl_main(field), face);
    fragColor = face * qt_Opacity;
}
