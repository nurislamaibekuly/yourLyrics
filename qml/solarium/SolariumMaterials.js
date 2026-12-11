.pragma library

// Exact optical presets ported from src/renderer/solarium/menu-material.js,
// liquid-glass.js, and glass-optics.js.

const FACE_DARK = [
    Qt.vector4d(1.3095703125, -0.303955078125, -0.03057861328125, 0.125),
    Qt.vector4d(-0.09033203125, 1.095703125, -0.0307159423828125, 0.125),
    Qt.vector4d(-0.0904541015625, -0.303955078125, 1.369140625, 0.125)
]

const FACE_LIGHT = [
    Qt.vector4d(0.86328125, -0.326171875, -0.0328369140625, 0.52001953125),
    Qt.vector4d(-0.096923828125, 0.6337890625, -0.032958984375, 0.52001953125),
    Qt.vector4d(-0.09698486328125, -0.326171875, 0.92724609375, 0.52001953125)
]

const RIM_MATRIX = [
    Qt.vector4d(1.1201999187469482, -0.056299999356269836, -0.056299999356269836, 0),
    Qt.vector4d(-0.18940000236034393, 0.9870999455451965, -0.18930000066757202, 0),
    Qt.vector4d(-0.01899999938905239, -0.019099999219179153, 1.1574000120162964, 0),
    Qt.vector4d(0, 0, 0, 1),
    Qt.vector4d(0.14710000157356262, 0.14710000157356262, 0.14710000157356262, 0)
]

const IDENTITY_CM3 = [
    Qt.vector4d(1, 0, 0, 0),
    Qt.vector4d(0, 1, 0, 0),
    Qt.vector4d(0, 0, 1, 0)
]

const IDENTITY_CM5 = [
    Qt.vector4d(1, 0, 0, 0),
    Qt.vector4d(0, 1, 0, 0),
    Qt.vector4d(0, 0, 1, 0),
    Qt.vector4d(0, 0, 0, 1),
    Qt.vector4d(0, 0, 0, 0)
]

function buildTintMatrix(tint, saturation, brightness) {
    const a = Math.max(0, Math.min(1, tint[3]))
    const luma = [0.2126, 0.7152, 0.0722]
    const rows = []
    for (let r = 0; r < 3; ++r) {
        const c0 = ((1 - saturation) * luma[0] + (r === 0 ? saturation : 0)) * brightness * (1 - a)
        const c1 = ((1 - saturation) * luma[1] + (r === 1 ? saturation : 0)) * brightness * (1 - a)
        const c2 = ((1 - saturation) * luma[2] + (r === 2 ? saturation : 0)) * brightness * (1 - a)
        rows.push(Qt.vector4d(c0, c1, c2, tint[r] * a))
    }
    return rows
}

function _clamp01(v) {
    return (v !== undefined && isFinite(v)) ? Math.max(0.0, Math.min(1.0, v)) : 0.5
}

function _lerp(a, b, t) {
    return a + (b - a) * t
}

function _blendFaceRows(rows, tintRgb, amount) {
    if (amount <= 0.0001) return rows
    const inv = 1.0 - amount
    return [
        Qt.vector4d(rows[0].x * inv, rows[0].y * inv, rows[0].z * inv, rows[0].w * inv + tintRgb[0] * amount),
        Qt.vector4d(rows[1].x * inv, rows[1].y * inv, rows[1].z * inv, rows[1].w * inv + tintRgb[1] * amount),
        Qt.vector4d(rows[2].x * inv, rows[2].y * inv, rows[2].z * inv, rows[2].w * inv + tintRgb[2] * amount)
    ]
}

function _lerpRows(a, b, t) {
    return [
        Qt.vector4d(_lerp(a[0].x, b[0].x, t), _lerp(a[0].y, b[0].y, t), _lerp(a[0].z, b[0].z, t), _lerp(a[0].w, b[0].w, t)),
        Qt.vector4d(_lerp(a[1].x, b[1].x, t), _lerp(a[1].y, b[1].y, t), _lerp(a[1].z, b[1].z, t), _lerp(a[1].w, b[1].w, t)),
        Qt.vector4d(_lerp(a[2].x, b[2].x, t), _lerp(a[2].y, b[2].y, t), _lerp(a[2].z, b[2].z, t), _lerp(a[2].w, b[2].w, t))
    ]
}

// Broad Gaussian blurFill radius (points) applied once to the whole capture.
// Refracted face sampling always reads crisp sourceTex with size-ramped blurRadius.
function frostRadius(preset, glassAppearance) {
    if (preset === "regular") return 16.0
    if (preset === "alert") return 14.0
    return 0.0
}

function resolve(preset, isDark, width, height, sourceWidth, sourceHeight, tintOverride, glassAppearance, controlWidth, controlHeight) {
    const w = Math.max(1, width)
    const h = Math.max(1, height)
    const sw = Math.max(1, sourceWidth)
    const sh = Math.max(1, sourceHeight)
    const texelsPerPoint = Math.sqrt((sw * sh) / (w * h))
    const appearance = _clamp01(glassAppearance)
    const cw = (controlWidth !== undefined && controlWidth > 0) ? controlWidth : w
    const ch = (controlHeight !== undefined && controlHeight > 0) ? controlHeight : h
    const minDim = Math.min(cw, ch)

    if (preset === "thumb") {
        const tint = tintOverride || [0.9, 0.95, 1.0, 0.035]
        const cm = buildTintMatrix(tint, 1.0, 1.0)
        return {
            cornerRoundness: 2.0,
            pressGlow: 0.0,
            innerRefractionAmount: -9.0 * 0.55,
            innerRefractionInvH: 1.0 / 9.0,
            outerRefractionAmount: 8.0,
            outerRefractionInvH: 1.0 / 10.0,
            refractionThresh0: -1.0,
            refractionThresh1: 0.0,
            refractionOpacity: 0.45,
            hasOuterRefraction: 1.0,
            blurRadius: 0.0,
            blurAlpha: Qt.vector4d(1, 0, 0, 0),
            blurDistance: Qt.vector4d(-9, 0, 0, 0),
            blurFillEnabled: 0.0,
            blurFillBlurRadius: 0.0,
            blurFillLightenOpacity: 0.0,
            blurFillDarkenOpacity: 0.0,
            blurFillNormalOpacity: 0.0,
            hasAberration: 1.0,
            aberrationAmount: 0.5,
            invAberrationHeight: 1.0 / 9.0,
            aberrationDirection: Qt.vector2d(0, 1),
            faceCM0: cm[0],
            faceCM1: cm[1],
            faceCM2: cm[2],
            faceOpacity: 1.0,
            faceMaxLumaComplement: 0.0,
            preserveHue: 1.0,
            kfDirection: Qt.vector2d(-Math.SQRT1_2, -Math.SQRT1_2),
            kfHeight: 0.0,
            kfSpread: 0.0,
            kfAmount: 0.0,
            kfEffectOffset: 0.0,
            kfColorBias: 0.0,
            wantsBiasCorrection: 0.0,
            hlKeyDirection: Qt.vector2d(-Math.SQRT1_2, -Math.SQRT1_2),
            hlFillDirection: Qt.vector2d(Math.SQRT1_2, Math.SQRT1_2),
            hlKeyHeight: 1.25,
            hlFillHeight: 1.0,
            hlKeySpread: 0.85,
            hlFillSpread: 0.85,
            hlKeyAmount: 0.6,
            hlFillAmount: 2.0,
            hlKeyColor: Qt.vector4d(1, 1, 1, 1),
            hlFillColor: Qt.vector4d(0.2, 0.2, 0.2, 0.2),
            hlCurvature: 0.75,
            hlEffectOffset: 0.0,
            hlDiffuseKeyHeight: 1.0,
            hlDiffuseFillHeight: 1.0,
            hlDiffuseKeySpread: 0.0,
            hlDiffuseFillSpread: 0.0,
            hlDiffuseKeyAmount: 1.0,
            hlDiffuseFillAmount: 1.0,
            hlHasDiffuse: 0.0,
            hlEffectiveGain: 1.0,
            hlGroupOpacity: 0.26,
            hlGroupBlend: 0.0,
            hlGroupCM0: IDENTITY_CM5[0],
            hlGroupCM1: IDENTITY_CM5[1],
            hlGroupCM2: IDENTITY_CM5[2],
            hlGroupCM3: IDENTITY_CM5[3],
            hlGroupCM4: IDENTITY_CM5[4]
        }
    }

    if (preset === "alert") {
        const tint = tintOverride || (isDark
            ? [0.11, 0.11, 0.13, 0.56]
            : [0.96, 0.97, 0.99, 0.62])
        const face = buildTintMatrix(tint, isDark ? 1.18 : 1.0, isDark ? 1.04 : 1.0)
        return {
            cornerRoundness: 4.0,
            pressGlow: 0.25,
            innerRefractionAmount: -14.0,
            innerRefractionInvH: 1.0 / 12.0,
            outerRefractionAmount: 14.0,
            outerRefractionInvH: 1.0 / 14.0,
            refractionThresh0: -1.0,
            refractionThresh1: 0.0,
            refractionOpacity: 0.58,
            hasOuterRefraction: 1.0,
            blurRadius: 0.0,
            blurAlpha: Qt.vector4d(1, 0.5, 0, -0.5),
            blurDistance: Qt.vector4d(-20, -1, 0, 0),
            blurFillEnabled: 1.0,
            blurFillBlurRadius: 5.5 * texelsPerPoint,
            blurFillLightenOpacity: isDark ? 0.0 : 0.72,
            blurFillDarkenOpacity: isDark ? 0.72 : 0.0,
            blurFillNormalOpacity: 0.5,
            hasAberration: 1.0,
            aberrationAmount: 0.35,
            invAberrationHeight: 1.0 / 12.0,
            aberrationDirection: Qt.vector2d(0, 1),
            faceCM0: face[0],
            faceCM1: face[1],
            faceCM2: face[2],
            faceOpacity: 1.0,
            faceMaxLumaComplement: 0.0,
            preserveHue: 0.0,
            kfDirection: Qt.vector2d(1, 0),
            kfHeight: 2.0,
            kfSpread: isDark ? 0.24 : -0.24,
            kfAmount: 0.45,
            kfEffectOffset: -2.0,
            kfColorBias: -0.2,
            wantsBiasCorrection: 1.0,
            hlKeyDirection: Qt.vector2d(0, -1),
            hlFillDirection: Qt.vector2d(0, 1),
            hlKeyHeight: 1.0,
            hlFillHeight: 1.0,
            hlKeySpread: 0.17364822328090668,
            hlFillSpread: 0.17364822328090668,
            hlKeyAmount: 0.0,
            hlFillAmount: 0.0,
            hlKeyColor: Qt.vector4d(1, 1, 1, 1),
            hlFillColor: Qt.vector4d(1, 1, 1, 1),
            hlCurvature: 0.75,
            hlEffectOffset: 0.0,
            hlDiffuseKeyHeight: 8.0,
            hlDiffuseFillHeight: 8.0,
            hlDiffuseKeySpread: 0.6156615614891052,
            hlDiffuseFillSpread: 0.6156615614891052,
            hlDiffuseKeyAmount: 9.5,
            hlDiffuseFillAmount: 9.5,
            hlHasDiffuse: 1.0,
            hlEffectiveGain: 1.15,
            hlGroupOpacity: isDark ? 0.85 : 0.95,
            hlGroupBlend: 1.0,
            hlGroupCM0: RIM_MATRIX[0],
            hlGroupCM1: RIM_MATRIX[1],
            hlGroupCM2: RIM_MATRIX[2],
            hlGroupCM3: RIM_MATRIX[3],
            hlGroupCM4: RIM_MATRIX[4]
        }
    }

    if (preset === "clear") {
        const tint = tintOverride || (isDark
            ? [0, 0.04958364581, 0.09951775161, 0.36]
            : [0.9023525731, 0.9509486998, 1, 0.38])
        const cm = buildTintMatrix(tint, 1.0, 1.0)
        return {
            cornerRoundness: 4.0,
            pressGlow: 0.3,
            innerRefractionAmount: -8.0 * 0.48,
            innerRefractionInvH: 1.0 / 8.0,
            outerRefractionAmount: 10.0,
            outerRefractionInvH: 1.0 / 12.0,
            refractionThresh0: -1.0,
            refractionThresh1: 0.0,
            refractionOpacity: 0.55,
            hasOuterRefraction: 1.0,
            blurRadius: 0.6 * texelsPerPoint,
            blurAlpha: Qt.vector4d(1, 0, 0, 0),
            blurDistance: Qt.vector4d(-8, 0, 0, 0),
            blurFillEnabled: 0.0,
            blurFillBlurRadius: 0.0,
            blurFillLightenOpacity: 0.0,
            blurFillDarkenOpacity: 0.0,
            blurFillNormalOpacity: 0.0,
            hasAberration: 1.0,
            aberrationAmount: 0.45,
            invAberrationHeight: 1.0 / 8.0,
            aberrationDirection: Qt.vector2d(0, 1),
            faceCM0: cm[0],
            faceCM1: cm[1],
            faceCM2: cm[2],
            faceOpacity: 1.0,
            faceMaxLumaComplement: 0.0,
            preserveHue: 1.0,
            kfDirection: Qt.vector2d(Math.SQRT1_2, -Math.SQRT1_2),
            kfHeight: 1.5,
            kfSpread: 0.2,
            kfAmount: 0.35,
            kfEffectOffset: -1.5,
            kfColorBias: -0.2,
            wantsBiasCorrection: 1.0,
            hlKeyDirection: Qt.vector2d(Math.SQRT1_2, -Math.SQRT1_2),
            hlFillDirection: Qt.vector2d(-Math.SQRT1_2, Math.SQRT1_2),
            hlKeyHeight: 1.4,
            hlFillHeight: 1.4,
            hlKeySpread: 0.18,
            hlFillSpread: 0.18,
            hlKeyAmount: 0.35,
            hlFillAmount: 0.35,
            hlKeyColor: Qt.vector4d(1, 1, 1, 1),
            hlFillColor: Qt.vector4d(0.9, 0.9, 0.9, 0.9),
            hlCurvature: 0.75,
            hlEffectOffset: 0.0,
            hlDiffuseKeyHeight: 6.0,
            hlDiffuseFillHeight: 6.0,
            hlDiffuseKeySpread: 0.6,
            hlDiffuseFillSpread: 0.6,
            hlDiffuseKeyAmount: 6.0,
            hlDiffuseFillAmount: 6.0,
            hlHasDiffuse: 1.0,
            hlEffectiveGain: 1.15,
            hlGroupOpacity: 0.22,
            hlGroupBlend: 1.0,
            hlGroupCM0: RIM_MATRIX[0],
            hlGroupCM1: RIM_MATRIX[1],
            hlGroupCM2: RIM_MATRIX[2],
            hlGroupCM3: RIM_MATRIX[3],
            hlGroupCM4: RIM_MATRIX[4]
        }
    }

    // Default: "regular" — iOS 27 dual-layer Liquid Glass optical recipe:
    // Sharp refracted backdrop (blurRadius = 4 * sizeRamp, 0pt for <= 64pt controls)
    // blended with 16pt broad Gaussian blurFill modulated by glassAppearance (0 Clear / 0.5 Medium / 1 Tinted).
    const sizeRamp = Math.max(0.0, Math.min(1.0, (minDim - 64.0) / 96.0))
    const baseFace = tintOverride ? buildTintMatrix(tintOverride, 1.0, 1.0)
                   : (isDark ? FACE_DARK : FACE_LIGHT)

    let face = baseFace
    let faceOp = 1.0
    let bfLighten = isDark ? 0.0 : 0.90
    let bfDarken = isDark ? 0.90 : 0.0
    let bfNormal = 0.50

    if (appearance < 0.4997) {
        const u = Math.max(0.0, Math.min(1.0, appearance * 2.0))
        const bfScale = 0.75 + 0.25 * u
        bfLighten *= bfScale
        bfDarken *= bfScale
        bfNormal = (1.0 - u) * 0.25 + u * 0.50
        faceOp = _lerp(0.72, 1.0, u)
    } else if (appearance > 0.5003) {
        const v = Math.max(0.0, Math.min(1.0, (appearance - 0.5) * 2.0))
        const inv = 1.0 - v
        bfLighten = inv * bfLighten + v * 0.90
        bfDarken = inv * bfDarken + v * 0.90
        bfNormal = inv * bfNormal + v * 1.0
        const targetRgb = isDark ? [0.125, 0.125, 0.125] : [1.0, 1.0, 1.0]
        face = _blendFaceRows(baseFace, targetRgb, 0.50 * v)
    }

    const innerH = Math.max(4.0, Math.min(0.25 * minDim, 20.0))
    const innerRefract = Math.max(-0.5 * minDim, -60.0)
    const outerH = Math.max(4.0, Math.min(0.20 * minDim, 16.0))
    const outerRefract = Math.min(0.25 * minDim, 16.0)
    const faceBlurPx = 4.0 * sizeRamp * texelsPerPoint
    const maxLumaComp = isDark ? (0.6 - 0.2 * sizeRamp) : 0.0
    const diffRimH = 8.0 * sizeRamp

    return {
        cornerRoundness: 4.0,
        pressGlow: 0.3,
        innerRefractionAmount: innerRefract,
        innerRefractionInvH: 1.0 / innerH,
        outerRefractionAmount: outerRefract,
        outerRefractionInvH: 1.0 / outerH,
        refractionThresh0: -1.0,
        refractionThresh1: 0.0,
        refractionOpacity: 0.6,
        hasOuterRefraction: 1.0,
        blurRadius: faceBlurPx,
        blurAlpha: Qt.vector4d(1, 0.5, 0, -0.5),
        blurDistance: Qt.vector4d(-0.5 * minDim, -1, 0, 0),
        blurFillEnabled: 1.0,
        blurFillBlurRadius: 16.0 * texelsPerPoint,
        blurFillLightenOpacity: bfLighten,
        blurFillDarkenOpacity: bfDarken,
        blurFillNormalOpacity: bfNormal,
        hasAberration: 0.0,
        aberrationAmount: 0.0,
        invAberrationHeight: 1.0 / innerH,
        aberrationDirection: Qt.vector2d(0, 1),
        faceCM0: face[0],
        faceCM1: face[1],
        faceCM2: face[2],
        faceOpacity: faceOp,
        faceMaxLumaComplement: maxLumaComp,
        preserveHue: 0.0,
        kfDirection: Qt.vector2d(1, 0),
        kfHeight: 2.0,
        kfSpread: isDark ? 0.2587890625 : -0.275634765625,
        kfAmount: 0.40,
        kfEffectOffset: -2.0,
        kfColorBias: -0.25,
        wantsBiasCorrection: 1.0,
        hlKeyDirection: Qt.vector2d(0, -1),
        hlFillDirection: Qt.vector2d(0, 1),
        hlKeyHeight: 1.0,
        hlFillHeight: 1.0,
        hlKeySpread: 0.17364822328090668,
        hlFillSpread: 0.17364822328090668,
        hlKeyAmount: 0.0,
        hlFillAmount: 0.0,
        hlKeyColor: Qt.vector4d(1, 1, 1, 1),
        hlFillColor: Qt.vector4d(1, 1, 1, 1),
        hlCurvature: 0.75,
        hlEffectOffset: 0.0,
        hlDiffuseKeyHeight: diffRimH,
        hlDiffuseFillHeight: diffRimH,
        hlDiffuseKeySpread: 0.6156615614891052,
        hlDiffuseFillSpread: 0.6156615614891052,
        hlDiffuseKeyAmount: 11.333333015441895,
        hlDiffuseFillAmount: 11.333333015441895,
        hlHasDiffuse: sizeRamp > 0.01 ? 1.0 : 0.0,
        hlEffectiveGain: 1.2000000476837158,
        hlGroupOpacity: 1.0,
        hlGroupBlend: 1.0,
        hlGroupCM0: RIM_MATRIX[0],
        hlGroupCM1: RIM_MATRIX[1],
        hlGroupCM2: RIM_MATRIX[2],
        hlGroupCM3: RIM_MATRIX[3],
        hlGroupCM4: RIM_MATRIX[4]
    }
}
