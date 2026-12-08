.pragma library
.import "SolariumSprings.js" as Springs

// Solarium 2-blob liquid-droplet MenuView morph state machine
// ported from src/renderer/solarium/menuview.js.

function init(geo, prevState, opening) {
    const from = geo.from
    const to = geo.to
    const fromCX = from.left + from.width * 0.5
    const fromCY = from.top + from.height * 0.5
    const toCX = to.left + to.width * 0.5
    const toCY = to.top + to.height * 0.5
    const minFromDim = Math.min(from.width, from.height)
    const auxInset = 0.125 * minFromDim
    const auxAxis = function (fc, tc, lo, hi) {
        const p = fc + 0.25 * (tc - fc)
        const a = lo + auxInset
        const b = hi - auxInset
        return a > b ? tc : Springs.clamp(p, a, b)
    }
    const auxTargetCX = auxAxis(fromCX, toCX, to.left, to.left + to.width)
    const auxTargetCY = auxAxis(fromCY, toCY, to.top, to.top + to.height)
    const auxTargetSize = 0.25 * minFromDim
    const capsuleR = 0.5 * Math.min(to.width, to.height)
    const menuR = Math.min(to.radius, capsuleR)
    const dirSign = to.height > 0
        ? Springs.clamp(2.0 * ((fromCY - to.top) / to.height) - 1.0, -1.0, 1.0)
        : 0.0
    const heightFactor = Springs.clamp((to.height - 60.0) / 140.0, 0.5, 1.0)

    if (opening || !prevState) {
        return {
            elapsed: 0,
            opening: true,
            dirSign: dirSign,
            heightFactor: heightFactor,
            capsuleR: capsuleR,
            menuR: menuR,
            contentAlphaMax: 0,
            released: false,
            staged788: false,
            staged848: false,
            staged908: false,
            staged608: false,
            platterCX: Springs.makeAnalyticalSpring(fromCX, toCX, 0.36, 0.62),
            platterCY: Springs.makeAnalyticalSpring(fromCY, toCY, 0.36, 0.62),
            platterW: Springs.makeAnalyticalSpring(10, to.width, 0.36, 0.62),
            platterH: Springs.makeAnalyticalSpring(10, to.height, 0.36, 0.62),
            platterR: Springs.makeAnalyticalSpring(5, capsuleR, 0.36, 0.62),
            auxCX: Springs.makeAnalyticalSpring(fromCX, auxTargetCX, 0.36, 0.62),
            auxCY: Springs.makeAnalyticalSpring(fromCY, auxTargetCY, 0.36, 0.62),
            auxSize: Springs.makeAnalyticalSpring(from.width, auxTargetSize, 0.36, 0.62),
            auxArcY: Springs.makeAnalyticalSpring(0, 0, 0.36, 0.62),
            smoothK: Springs.makeAnalyticalSpring(0, 1, 0.07, 1.0),
            unionOpacity: Springs.makeAnalyticalSpring(1, 0, 0.36, 0.62),
            platterKickY: Springs.makeAnalyticalSpring(0, 1, 0.14, 0.72),
            progress: Springs.makeAnalyticalSpring(0, 1, 0.28, 1.0),
            // Content lens: snaps toward full strength, then relaxes once the
            // platter is released (retargeted at the 0.084 s stage).
            lens: Springs.makeAnalyticalSpring(0, 1, 0.14, 1.0)
        }
    }

    const s = prevState
    s.elapsed = 0
    s.opening = false
    s.released = true
    s.staged788 = false
    s.staged848 = false
    s.staged908 = false
    s.staged608 = false
    Springs.retargetAnalyticalSpring(s.platterCX, fromCX, 0.36, 0.76)
    Springs.retargetAnalyticalSpring(s.platterCY, fromCY, 0.36, 0.76)
    Springs.retargetAnalyticalSpring(s.platterW, 10, 0.32, 0.80)
    Springs.retargetAnalyticalSpring(s.platterH, 10, 0.32, 0.80)
    Springs.retargetAnalyticalSpring(s.platterR, capsuleR, 0.18, 0.92)
    Springs.retargetAnalyticalSpring(s.auxCX, fromCX, 0.34, 0.86)
    Springs.retargetAnalyticalSpring(s.auxCY, fromCY, 0.34, 0.86)
    Springs.retargetAnalyticalSpring(s.auxSize, minFromDim, 0.32, 0.86)
    Springs.retargetAnalyticalSpring(s.auxArcY, 1, 0.28, 0.85)
    Springs.retargetAnalyticalSpring(s.smoothK, 1, 0.035, 1.0)
    Springs.retargetAnalyticalSpring(s.unionOpacity, 1, 0.14, 0.95)
    Springs.retargetAnalyticalSpring(s.platterKickY, 1, 0.12, 1.0)
    Springs.retargetAnalyticalSpring(s.progress, 0, 0.28, 1.0)
    Springs.retargetAnalyticalSpring(s.lens, 1, 0.16, 0.8)
    return s
}

function applyBreakpoints(s, geo) {
    const to = geo.to
    if (s.opening) {
        if (!s.released && s.elapsed >= 0.07) {
            s.released = true
            Springs.retargetAnalyticalSpring(s.platterCX, to.left + to.width * 0.5, 0.35, 0.75)
            Springs.retargetAnalyticalSpring(s.platterCY, to.top + to.height * 0.5, 0.35, 0.75)
            Springs.retargetAnalyticalSpring(s.platterW, to.width, 0.35, 0.75)
            Springs.retargetAnalyticalSpring(s.platterH, to.height, 0.35, 0.75)
            Springs.retargetAnalyticalSpring(s.platterR, s.menuR, 0.35, 0.75)
        }
        if (!s.staged788 && s.elapsed >= 0.07) {
            s.staged788 = true
            Springs.retargetAnalyticalSpring(s.platterKickY, 0, 0.35, 0.75)
        }
        if (!s.staged848 && s.elapsed >= 0.084) {
            s.staged848 = true
            Springs.retargetAnalyticalSpring(s.lens, 0, 0.42, 1.0)
        }
        if (!s.staged908 && s.elapsed >= 0.21) {
            s.staged908 = true
            Springs.retargetAnalyticalSpring(s.smoothK, 0, 0.42, 1.0)
        }
    } else {
        if (!s.staged788 && s.elapsed >= 0.065) {
            s.staged788 = true
            Springs.retargetAnalyticalSpring(s.platterKickY, 0, 0.30, 0.84)
        }
        if (!s.staged848 && s.elapsed >= 0.065) {
            s.staged848 = true
            Springs.retargetAnalyticalSpring(s.lens, 0, 0.28, 1.0)
        }
        if (!s.staged608 && s.elapsed >= 0.095) {
            s.staged608 = true
            Springs.retargetAnalyticalSpring(s.auxArcY, 0, 0.26, 0.90)
        }
        if (!s.staged908 && s.elapsed >= 0.17) {
            s.staged908 = true
            Springs.retargetAnalyticalSpring(s.smoothK, 0, 0.24, 1.0)
        }
    }
}

function step(s, geo, dt) {
    if (!s || !geo) return true
    const events = s.opening ? [0.07, 0.084, 0.21] : [0.065, 0.095, 0.17]
    const targetT = s.elapsed + Math.max(0, dt)
    const stepAll = function (slice) {
        if (slice <= 0) return
        Springs.stepAnalyticalSpring(s.platterCX, slice)
        Springs.stepAnalyticalSpring(s.platterCY, slice)
        Springs.stepAnalyticalSpring(s.platterW, slice)
        Springs.stepAnalyticalSpring(s.platterH, slice)
        Springs.stepAnalyticalSpring(s.platterR, slice)
        Springs.stepAnalyticalSpring(s.auxCX, slice)
        Springs.stepAnalyticalSpring(s.auxCY, slice)
        Springs.stepAnalyticalSpring(s.auxSize, slice)
        Springs.stepAnalyticalSpring(s.auxArcY, slice)
        Springs.stepAnalyticalSpring(s.smoothK, slice)
        Springs.stepAnalyticalSpring(s.unionOpacity, slice)
        Springs.stepAnalyticalSpring(s.platterKickY, slice)
        Springs.stepAnalyticalSpring(s.progress, slice)
        Springs.stepAnalyticalSpring(s.lens, slice)
    }

    for (let i = 0; i < events.length; ++i) {
        const bp = events[i]
        if (bp > s.elapsed && bp <= targetT) {
            stepAll(bp - s.elapsed)
            s.elapsed = bp
            applyBreakpoints(s, geo)
        }
    }
    if (targetT > s.elapsed) {
        stepAll(targetT - s.elapsed)
        s.elapsed = targetT
        applyBreakpoints(s, geo)
    }

    const stagesDone = s.staged788 && s.staged848 && s.staged908
        && (s.opening || s.staged608) && s.released
    if (!stagesDone) return false

    if (!s.opening) {
        const from = geo.from
        const fromCX = from.left + from.width * 0.5
        const fromCY = from.top + from.height * 0.5
        const tucked = Math.abs(s.platterCX.value - fromCX) < 3.5
            && Math.abs(s.platterCY.value - fromCY) < 3.5
            && s.platterW.value <= Math.max(18, from.height * 0.6)
            && s.platterH.value <= Math.max(18, from.height * 0.6)
        return s.elapsed >= 0.28 && tucked
            && Springs.isAnalyticalSettled(s.auxCX, 0.6, 6)
            && Springs.isAnalyticalSettled(s.auxCY, 0.6, 6)
            && Springs.isAnalyticalSettled(s.auxSize, 0.6, 6)
    }

    return Springs.isAnalyticalSettled(s.platterCX, 0.35, 3)
        && Springs.isAnalyticalSettled(s.platterCY, 0.35, 3)
        && Springs.isAnalyticalSettled(s.platterW, 0.35, 3)
        && Springs.isAnalyticalSettled(s.platterH, 0.35, 3)
        && Springs.isAnalyticalSettled(s.platterR, 0.35, 3)
        && Springs.isAnalyticalSettled(s.unionOpacity, 0.01, 0.05)
        && Springs.isAnalyticalSettled(s.smoothK, 0.008, 0.04)
        && Springs.isAnalyticalSettled(s.progress, 0.002, 0.02)
        && Springs.isAnalyticalSettled(s.lens, 0.004, 0.05)
}

function sampleVisual(s, geo, alignMode, isAbove) {
    const to = geo.to
    const from = geo.from
    const closing = !s.opening
    const progress = Springs.clamp(s.progress.value, 0, 1)

    const curW = closing ? Math.max(10, s.platterW.value) : Springs.clamp(s.platterW.value, 10, to.width)
    const curH = Math.max(10, s.platterH.value)
    const curCX = s.platterCX.value
    const kickScale = closing ? 36.0 : 80.0
    const arcScale = closing ? 12.0 : 40.0
    const curCY = s.platterCY.value - kickScale * s.platterKickY.value * s.dirSign * s.heightFactor
    const curR = Math.min(Math.max(0, s.platterR.value), curW * 0.5, curH * 0.5)

    const auxCX = s.auxCX.value
    const auxCY = s.auxCY.value + arcScale * s.auxArcY.value * s.dirSign * s.heightFactor
    const auxSize = Math.max(0, s.auxSize.value)
    let auxW = auxSize
    let auxH = auxSize
    let auxR = auxSize * 0.5
    if (closing) {
        const minFrom = Math.max(1, Math.min(from.width, from.height))
        const auxStart = 0.25 * minFrom
        const auxGrow = Springs.clamp((auxSize - auxStart) / Math.max(1, minFrom - auxStart), 0, 1)
        auxW = Springs.lerp(auxSize, from.width, Math.pow(auxGrow, 1.15))
        auxH = auxSize
        auxR = Math.min(Springs.lerp(auxSize * 0.5, from.radius, auxGrow), auxW * 0.5, auxH * 0.5)
    }

    const platterX = curCX - curW * 0.5
    const platterY = curCY - curH * 0.5

    // Content rides inside the glass: it fades with progress, is blurred by
    // up to 4 px while the droplet is small, and is refracted by the lens.
    const cAlpha = progress
    const contentBlur = 4.0 * (1.0 - progress)
    const lens = Springs.clamp(s.lens.value, 0, 1)
    // Trigger glyph stays visible until the platter has grown past ~40% of
    // its final width, then fades out (and back in while shrinking).
    const glyph = Springs.clamp((to.width - curW) / Math.max(1, 0.61 * to.width), 0, 1)

    return {
        closing: closing,
        progress: progress,
        platterX: platterX,
        platterY: platterY,
        platterW: curW,
        platterH: curH,
        platterR: curR,
        auxX: auxCX - auxW * 0.5,
        auxY: auxCY - auxH * 0.5,
        auxW: auxW,
        auxH: auxH,
        auxR: auxR,
        unionWeight: Springs.clamp(s.unionOpacity.value, 0, 1),
        smoothPx: (closing ? 22.0 : 20.0) * Springs.clamp(s.smoothK.value, 0, 1),
        contentAlpha: cAlpha,
        contentScale: 1.0,
        contentBlur: contentBlur,
        lens: lens,
        glyph: glyph,
        // Rows stay anchored to the droplet's leading edge, so a narrow
        // droplet clips them on the trailing side as it grows.
        contentOffsetX: platterX - to.left,
        contentOffsetY: (platterY - to.top) + (isAbove ? (curH - to.height) : 0)
    }
}
