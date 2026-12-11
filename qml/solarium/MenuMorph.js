.pragma library
.import "SolariumSprings.js" as Springs

// Solarium 2-blob liquid-droplet MenuView morph state machine:
// spring timings, breakpoints, magnification pulse, and dual-blur curves.

function computeLensPeakScale(targetHeight) {
    const t = Springs.clamp((targetHeight - 215.0) / 305.0, 0.0, 1.0)
    return 1.65 - 0.45 * t
}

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
    const lensPeakScale = computeLensPeakScale(to.height)

    if (opening || !prevState) {
        return {
            elapsed: 0,
            opening: true,
            dirSign: dirSign,
            heightFactor: heightFactor,
            capsuleR: capsuleR,
            menuR: menuR,
            lensPeakScale: lensPeakScale,
            released: false,
            staged788: false,
            staged848: false,
            staged908: false,
            staged608: false,
            platterCX: Springs.makeAnalyticalSpring(fromCX, toCX, 0.35, 0.75),
            platterCY: Springs.makeAnalyticalSpring(fromCY, toCY, 0.35, 0.75),
            platterW: Springs.makeAnalyticalSpring(10, to.width, 0.35, 0.75),
            platterH: Springs.makeAnalyticalSpring(10, to.height, 0.35, 0.75),
            platterR: Springs.makeAnalyticalSpring(5, capsuleR, 0.35, 0.75),
            auxCX: Springs.makeAnalyticalSpring(fromCX, auxTargetCX, 0.35, 0.75),
            auxCY: Springs.makeAnalyticalSpring(fromCY, auxTargetCY, 0.35, 0.75),
            auxSize: Springs.makeAnalyticalSpring(minFromDim, auxTargetSize, 0.35, 0.75),
            auxArcY: Springs.makeAnalyticalSpring(0, 0, 0.35, 0.75),
            smoothK: Springs.makeAnalyticalSpring(0, 1, 0.07, 1.0),
            unionOpacity: Springs.makeAnalyticalSpring(1, 0, 0.35, 0.75),
            platterKickY: Springs.makeAnalyticalSpring(0, 1, 0.14, 1.0),
            progress: Springs.makeAnalyticalSpring(0, 1, 0.28, 1.0),
            // Content lens & magnification pulse: surge up during the first 84 ms,
            // then relax smoothly once the platter opens.
            lens: Springs.makeAnalyticalSpring(0, 1, 0.14, 1.0),
            contentScale: Springs.makeAnalyticalSpring(1.0, lensPeakScale, 0.315, 0.80),
            lensBlur: Springs.makeAnalyticalSpring(0.0, 4.0, 0.315, 0.80)
        }
    }

    const s = prevState
    s.elapsed = 0
    s.opening = false
    s.dirSign = dirSign
    s.heightFactor = heightFactor
    s.lensPeakScale = lensPeakScale
    s.released = true
    s.staged788 = false
    s.staged848 = false
    s.staged908 = false
    s.staged608 = false
    Springs.retargetAnalyticalSpring(s.platterCX, fromCX, 0.49, 0.80)
    Springs.retargetAnalyticalSpring(s.platterCY, fromCY, 0.49, 0.80)
    Springs.retargetAnalyticalSpring(s.platterW, 10, 0.49, 0.80)
    Springs.retargetAnalyticalSpring(s.platterH, 10, 0.49, 0.80)
    Springs.retargetAnalyticalSpring(s.platterR, capsuleR, 0.49, 0.80)
    Springs.retargetAnalyticalSpring(s.auxCX, fromCX, 0.49, 0.80)
    Springs.retargetAnalyticalSpring(s.auxCY, fromCY, 0.49, 0.80)
    Springs.retargetAnalyticalSpring(s.auxSize, minFromDim, 0.49, 0.80)
    Springs.retargetAnalyticalSpring(s.auxArcY, 1, 0.49, 0.80)
    Springs.retargetAnalyticalSpring(s.smoothK, 1, 0.07, 1.0)
    Springs.retargetAnalyticalSpring(s.unionOpacity, 1, 0.49, 0.80)
    Springs.retargetAnalyticalSpring(s.platterKickY, 1, 0.14, 1.0)
    Springs.retargetAnalyticalSpring(s.progress, 0, 0.28, 1.0)
    Springs.retargetAnalyticalSpring(s.lens, 1, 0.14, 1.0)
    Springs.retargetAnalyticalSpring(s.contentScale, lensPeakScale, 0.315, 0.80)
    Springs.retargetAnalyticalSpring(s.lensBlur, 4.0, 0.315, 0.80)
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
            Springs.retargetAnalyticalSpring(s.contentScale, 1.0, 0.21, 1.0)
            Springs.retargetAnalyticalSpring(s.lensBlur, 0.0, 0.21, 1.0)
        }
        if (!s.staged908 && s.elapsed >= 0.21) {
            s.staged908 = true
            Springs.retargetAnalyticalSpring(s.smoothK, 0, 0.42, 1.0)
        }
    } else {
        if (!s.staged788 && s.elapsed >= 0.07) {
            s.staged788 = true
            Springs.retargetAnalyticalSpring(s.platterKickY, 0, 0.49, 0.80)
        }
        if (!s.staged848 && s.elapsed >= 0.07) {
            s.staged848 = true
            Springs.retargetAnalyticalSpring(s.lens, 0, 0.28, 1.0)
            Springs.retargetAnalyticalSpring(s.contentScale, 1.0, 0.21, 1.0)
            Springs.retargetAnalyticalSpring(s.lensBlur, 0.0, 0.21, 1.0)
        }
        if (!s.staged908 && s.elapsed >= 0.07) {
            s.staged908 = true
            Springs.retargetAnalyticalSpring(s.smoothK, 0, 0.42, 1.0)
        }
        if (!s.staged608 && s.elapsed >= 0.105) {
            s.staged608 = true
            Springs.retargetAnalyticalSpring(s.auxArcY, 0, 0.49, 0.80)
        }
    }
}

function step(s, geo, dt) {
    if (!s || !geo) return true
    const events = s.opening ? [0.07, 0.084, 0.21] : [0.07, 0.105]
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
        Springs.stepAnalyticalSpring(s.contentScale, slice)
        Springs.stepAnalyticalSpring(s.lensBlur, slice)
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
            && s.platterW.value <= Math.max(18, from.height * 0.65)
            && s.platterH.value <= Math.max(18, from.height * 0.65)
        return s.elapsed >= 0.32 && tucked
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
        && Springs.isAnalyticalSettled(s.contentScale, 0.002, 0.02)
        && Springs.isAnalyticalSettled(s.lensBlur, 0.02, 0.2)
}

function sampleVisual(s, geo, alignMode, isAbove) {
    const to = geo.to
    const from = geo.from
    const closing = !s.opening
    const progress = Springs.clamp(s.progress.value, 0, 1)

    const curW = Math.max(10, s.platterW.value)
    const curH = Math.max(10, s.platterH.value)
    const curCX = s.platterCX.value
    const kickScale = closing ? 36.0 : 80.0
    const arcScale = closing ? 12.0 : 40.0
    const curCY = s.platterCY.value - kickScale * s.platterKickY.value * s.dirSign * s.heightFactor
    const curR = Math.min(Math.max(0, s.platterR.value), curW * 0.5, curH * 0.5)

    const auxCX = s.auxCX.value
    const auxCY = s.auxCY.value + arcScale * s.auxArcY.value * s.dirSign * s.heightFactor
    const auxSize = Math.max(0, s.auxSize.value)
    const minFrom = Math.max(1, Math.min(from.width, from.height))
    const auxStart = 0.25 * minFrom
    const auxGrow = Springs.clamp((auxSize - auxStart) / Math.max(1, minFrom - auxStart), 0, 1)
    let auxW = auxSize
    let auxH = auxSize
    let auxR = auxSize * 0.5
    if (from.width > minFrom + 0.5) {
        auxW = Springs.lerp(auxSize, from.width, Math.pow(auxGrow, 1.15))
        auxR = Math.min(Springs.lerp(auxSize * 0.5, from.radius, auxGrow), auxW * 0.5, auxH * 0.5)
    }

    const platterX = curCX - curW * 0.5
    const platterY = curCY - curH * 0.5

    // Content rides centered inside the morphing glass droplet:
    // - Fades with progress (0..1)
    // - Zooms through the convex magnification pulse (1.0 -> 1.20..1.65 -> 1.0)
    // - Combines progress unblur (4*(1-progress)) with the transient lens defocus pulse (0 -> 4 -> 0)
    // - Refracts through the spherical lens proportional to max(min(platterW, platterH), auxW) / 250
    const progressBlur = 4.0 * (1.0 - progress)
    const transientBlur = Math.max(0.0, s.lensBlur.value)
    const contentBlur = Math.sqrt(progressBlur * progressBlur + transientBlur * transientBlur)
    const contentScale = Math.max(0.5, s.contentScale.value)
    const lens = Springs.clamp(s.lens.value, 0, 1)
    const unionWeight = Springs.clamp(s.unionOpacity.value, 0, 1)
    const glyph = Springs.clamp(unionWeight * (1.0 / 0.65), 0, 1)
    const lensExtent = Math.max(Math.min(curW, curH), auxW)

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
        unionWeight: unionWeight,
        smoothPx: (closing ? 22.0 : 20.0) * Springs.clamp(s.smoothK.value, 0, 1),
        contentAlpha: progress,
        contentScale: contentScale,
        contentBlur: contentBlur,
        lens: lens,
        lensExtent: lensExtent,
        glyph: glyph,
        // Center the full menu content on the live platter center so radial
        // lens magnification blooms symmetrically out of the droplet.
        contentOffsetX: (curCX - to.width * 0.5) - to.left,
        contentOffsetY: (curCY - to.height * 0.5) - to.top
    }
}
