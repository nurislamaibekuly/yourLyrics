.pragma library
.import "SolariumSprings.js" as Springs

// The popover of the music app picker. The panel, with everything on it, scales up out of a
// point just past its button, sharpening on the way. It closes where it is: the content blurs
// away, the glass clears and its edge widens a little as it goes.

const kStart = 0.2     // size it appears at
const kResponse = 0.5
const kDamping = 0.78
const kReach = 0.2     // how far past the button that point lies
const kSpread = 0.08   // growth while closing

function lerp(a, b, t) { return a + (b - a) * t }

function ramp(t, from, to) {
    const x = Springs.clamp((t - from) / (to - from), 0, 1)
    return x * x * (3 - 2 * x)
}

function toRect(r) { return { x: r.left, y: r.top, w: r.width, h: r.height } }

function open(geo) {
    const to = toRect(geo.to)
    const bx = geo.from.left + geo.from.width / 2
    const by = geo.from.top + geo.from.height / 2
    return {
        opening: true,
        elapsed: 0,
        from: to, to: to,
        resize: Springs.makeAnalyticalSpring(1, 1, 0.35, 0.86),
        size: Springs.makeAnalyticalSpring(kStart, 1, kResponse, kDamping),
        pointX: bx + (bx - to.x - to.w / 2) * kReach,
        pointY: by + (by - to.y - to.h / 2) * kReach,
        radius: geo.to.radius,
        age: 0
    }
}

// A panel that is already there, for a menu that turns into a popover.
function shown(rect, radius) {
    const to = { x: rect.x, y: rect.y, w: rect.width, h: rect.height }
    return {
        opening: true,
        elapsed: 0,
        from: to, to: to,
        resize: Springs.makeAnalyticalSpring(1, 1, 0.35, 0.86),
        size: Springs.makeAnalyticalSpring(1, 1, kResponse, kDamping),
        pointX: 0, pointY: 0,
        radius: radius,
        age: 0,
        converted: true
    }
}

function base(s) {
    const u = s.resize.value
    return { x: lerp(s.from.x, s.to.x, u), y: lerp(s.from.y, s.to.y, u),
             w: lerp(s.from.w, s.to.w, u), h: lerp(s.from.h, s.to.h, u) }
}

function resize(s, geo) {
    s.from = base(s)
    s.to = toRect(geo.to)
    s.radius = geo.to.radius
    s.resize = Springs.makeAnalyticalSpring(0, 1, 0.35, 0.86)
    return s
}

function close(s) {
    const v = sample(s)
    s.opening = false
    s.elapsed = 0
    s.last = v
}

function step(s, dt) {
    if (!s) return true
    s.elapsed += dt
    s.age += dt
    if (!s.opening)
        return s.elapsed >= 0.38
    Springs.stepAnalyticalSpring(s.size, dt)
    Springs.stepAnalyticalSpring(s.resize, dt)
    return s.age > 0.3
        && Springs.isAnalyticalSettled(s.size, 0.0008, 0.01)
        && Springs.isAnalyticalSettled(s.resize, 0.002, 0.02)
}

function visual(x, y, w, h, radius, scale, alpha, blur, glass, haze) {
    return {
        progress: alpha,
        platterX: x, platterY: y, platterW: w, platterH: h, platterR: radius,
        auxX: x + w / 2, auxY: y + h / 2, auxW: 0, auxH: 0, auxR: 0,
        unionWeight: 0, smoothPx: 0,
        contentAlpha: alpha, contentScale: scale, contentBlur: blur,
        lens: 0, lensExtent: Math.max(w, h),
        glyph: 1, glass: glass, body: 1, haze: haze,
        centerX: x + w / 2, centerY: y + h / 2,
        contentOffsetX: 0, contentOffsetY: 0
    }
}

function sample(s) {
    let v
    if (s.opening) {
        const b = base(s)
        const k = s.size.value
        v = visual(lerp(s.pointX, b.x, k), lerp(s.pointY, b.y, k), b.w * k, b.h * k,
                   s.radius * Math.pow(Math.min(k, 1), 0.8), k,
                   s.converted ? 1 : ramp(s.age, 0, 0.09), 7 * Math.max(0, 1 - k),
                   s.converted ? 1 : ramp(s.age, -0.04, 0.09), ramp(s.age, 0.02, 0.24))
    } else {
        const a = s.last
        const t = s.elapsed / 0.051
        const grow = 1 + kSpread * (1 - (1 + t) * Math.exp(-t))
        const w = a.platterW * grow
        const h = a.platterH * grow
        v = visual(a.centerX - w / 2, a.centerY - h / 2, w, h, a.platterR * grow,
                   a.contentScale * grow, a.contentAlpha * (1 - ramp(s.elapsed, 0.02, 0.19)),
                   a.contentBlur + 9 * ramp(s.elapsed, 0, 0.13),
                   a.glass * (1 - 0.45 * ramp(s.elapsed, 0.02, 0.17) - 0.55 * ramp(s.elapsed, 0.16, 0.37)),
                   a.haze * (1 - ramp(s.elapsed, 0.01, 0.14)))
        v.body = a.body * (1 - ramp(s.elapsed, 0.02, 0.21))
    }
    // The rows are laid out at the panel's final place and size.
    v.contentOffsetX = v.centerX - s.to.x - s.to.w / 2
    v.contentOffsetY = v.centerY - s.to.y - s.to.h / 2
    return v
}
