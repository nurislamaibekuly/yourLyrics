.pragma library

// Shared spring physics, UIKit CASpringAnimation frequencies, AnalyticalSpring,
// and rubber-band helpers ported from src/renderer/solarium/spring.js & menuview.js.

var UIKIT_FREQ_06 = 11.0334553193819
var UIKIT_FREQ_07 = 9.83964652115601
var UIKIT_FREQ_08 = 8.99429663751452
var UIKIT_FREQ_10 = 9.23341372440328

function clamp(v, lo, hi) {
    return Math.min(Math.max(v, lo), hi)
}

function lerp(a, b, t) {
    return a + (b - a) * t
}

function uikitFrequencyForDamping(damping) {
    if (Math.abs(damping - 0.6) < 0.05) return UIKIT_FREQ_06
    if (Math.abs(damping - 0.7) < 0.05) return UIKIT_FREQ_07
    if (Math.abs(damping - 0.8) < 0.05) return UIKIT_FREQ_08
    return UIKIT_FREQ_10
}

// 4-substep damped harmonic oscillator with explicit angular frequency omega.
function stepSpringOmega(value, velocity, target, omega, damping, dt, posEps, velEps) {
    const k = omega * omega
    const c = 2.0 * damping * omega
    const h = Math.min(dt, 0.05) / 4.0
    let x = value
    let v = velocity
    for (let i = 0; i < 4; ++i) {
        v += (-k * (x - target) - c * v) * h
        x += v * h
    }
    if (Math.abs(x - target) < posEps && Math.abs(v) < velEps) {
        return { value: target, velocity: 0.0, settled: true }
    }
    return { value: x, velocity: v, settled: false }
}

// UIKit UIView.animate(withDuration:usingSpringWithDamping:) step helper.
function stepUikitSpring(value, velocity, target, duration, damping, dt, posEps, velEps) {
    const omega = uikitFrequencyForDamping(damping) / Math.max(duration, 0.001)
    return stepSpringOmega(value, velocity, target, omega, damping, dt, posEps, velEps)
}

// SwiftUI response/dampingRatio step helper (omega = 2*pi / response).
function stepResponseSpring(value, velocity, target, response, damping, dt, posEps, velEps) {
    const omega = (2.0 * Math.PI) / Math.max(response, 0.001)
    return stepSpringOmega(value, velocity, target, omega, damping, dt, posEps, velEps)
}

// Square-root rubber-band clamping past [minVal, maxVal] (slider.js & switch.js).
function clampWithRubberBand(val, minVal, maxVal) {
    if (val < minVal)
        return minVal - Math.sqrt(minVal - val)
    if (val > maxVal)
        return maxVal + Math.sqrt(val - maxVal)
    return val
}

// Hyperbolic rubber-band pull for LiquidGlassView stretch (glass-view.js).
function rubberBandPull(delta, limit) {
    return Math.abs(delta) < 0.001 ? 0.0 : delta / (Math.abs(delta) + limit)
}

// Closed-form AnalyticalSpring ported from src/renderer/solarium/menuview.js.
function makeAnalyticalSpring(val, tgt, resp, zeta) {
    const s = {
        value: val,
        velocity: 0,
        target: tgt,
        response: resp,
        zeta: zeta,
        stiffness: 0,
        damping: 0,
        elapsed: 0,
        x0: val,
        v0: 0
    }
    configureAnalyticalSpring(s, resp, zeta)
    return s
}

function configureAnalyticalSpring(s, resp, zeta) {
    s.response = Math.max(resp, 0.001)
    s.zeta = clamp(zeta, 0, 2)
    const omega = (2.0 * Math.PI) / s.response
    s.stiffness = omega * omega
    s.damping = 2.0 * s.zeta * omega
    s.elapsed = 0
    s.x0 = s.value
    s.v0 = s.velocity
}

function retargetAnalyticalSpring(s, tgt, resp, zeta) {
    s.target = tgt
    configureAnalyticalSpring(s, resp, zeta)
}

function stepAnalyticalSpring(s, dt) {
    if (dt <= 0) return
    s.elapsed += dt
    const t = s.elapsed
    const dx0 = s.x0 - s.target
    if (s.zeta < 1.0 - 1e-6) {
        const gamma = s.damping * 0.5
        const wd = 0.5 * Math.sqrt(Math.max(0, 4.0 * s.stiffness - s.damping * s.damping))
        const a = dx0
        const b = wd > 1e-6 ? (s.v0 + gamma * dx0) / wd : 0
        const decay = Math.exp(-gamma * t)
        const cs = Math.cos(wd * t)
        const sn = Math.sin(wd * t)
        s.value = s.target + decay * (a * cs + b * sn)
        s.velocity = decay * ((b * wd - gamma * a) * cs - (a * wd + gamma * b) * sn)
    } else {
        const w0 = Math.sqrt(s.stiffness)
        const decay = Math.exp(-w0 * t)
        const a = dx0
        const b = s.v0 + w0 * dx0
        s.value = s.target + decay * (a + b * t)
        s.velocity = decay * (b - w0 * (a + b * t))
    }
}

function isAnalyticalSettled(s, posEps, velEps) {
    return Math.abs(s.target - s.value) <= posEps && Math.abs(s.velocity) <= velEps
}

// Non-LiquidGlass iOS 18 menu spring + close ease (src/renderer/ui/menuview.js).
function evalStandardSpring(t, response, damping) {
    const w = (2.0 * Math.PI) / Math.max(0.05, response)
    if (damping < 1.0) {
        const wd = w * Math.sqrt(1.0 - damping * damping)
        return 1.0 - Math.exp(-damping * w * t)
            * (Math.cos(wd * t) + (damping * w / wd) * Math.sin(wd * t))
    }
    return 1.0 - Math.exp(-w * t) * (1.0 + w * t)
}

function evalCloseEase(p) {
    const x = clamp(p, 0.0, 1.0)
    let lo = 0.0
    let hi = 1.0
    for (let i = 0; i < 16; ++i) {
        const m = 0.5 * (lo + hi)
        const om = 1.0 - m
        const bx = 3.0 * om * om * m * 0.2 + 3.0 * om * m * m * 0.2 + m * m * m
        if (bx < x) lo = m
        else hi = m
    }
    const t = 0.5 * (lo + hi)
    const om = 1.0 - t
    return 3.0 * om * om * t * 0.8 + 3.0 * om * t * t * 1.0 + t * t * t
}
