#include "lyrics/lyricssprings.h"

namespace LyricsSprings {

double easeOutExpo(double v)
{
    const double t = clamp01(v);
    return t >= 1.0 ? 1.0 : 1.0 - std::pow(2.0, -10.0 * t);
}

double easeInOutBack(double v)
{
    const double t = clamp01(v);
    constexpr double c1 = 1.70158;
    constexpr double c2 = c1 * 1.525;
    return t < 0.5
        ? (std::pow(2.0 * t, 2.0) * ((c2 + 1.0) * 2.0 * t - c2)) / 2.0
        : (std::pow(2.0 * t - 2.0, 2.0) * ((c2 + 1.0) * (t * 2.0 - 2.0) + c2) + 2.0) / 2.0;
}

static double bezier(double x, double x1, double y1, double x2, double y2)
{
    if (x <= 0.0 || x >= 1.0)
        return clamp01(x);
    double low = 0.0, high = 1.0;
    for (int i = 0; i < 20; ++i) {
        const double t = (low + high) * 0.5, u = 1.0 - t;
        const double at = 3.0 * u * u * t * x1 + 3.0 * u * t * t * x2 + t * t * t;
        (at < x ? low : high) = t;
    }
    const double t = (low + high) * 0.5, u = 1.0 - t;
    return 3.0 * u * u * t * y1 + 3.0 * u * t * t * y2 + t * t * t;
}

// A spring without mass stands for tvOS's selection curve (0.17, 0, 0.83, 1) over 0.28 s.
static double selectionCurve(double x)
{
    return bezier(x, 0.17, 0.0, 0.83, 1.0);
}

double oldMacCurve(double x, double duration)
{
    return duration < 0.25 ? bezier(x, 0.42, 0.0, 0.58, 1.0) : bezier(x, 0.31, 0.07, 0.0, 1.0);
}

// Each line below the current one opens its gap a little and closes it again: a line starts
// 0.07 s after the one above and runs ahead of itself by half as much. The gaps add up.
static double oldMacTrail(double t, double duration, int lines)
{
    double sum = 0.0;
    double ahead = 0.03;
    for (int i = 1; i <= lines; ++i, ahead *= 0.5) {
        const double x = (t - 0.07 * i) / duration;
        if (x > 0.0 && x < 1.0)
            sum += oldMacCurve(x + ahead, duration) - oldMacCurve(x, duration);
    }
    return sum;
}

void SpringValue::resetSolver()
{
    if (mass <= 0.0) {
        delta = target - value;
        elapsed = 0.0;
        underdamped = false;
        return;
    }
    const double d = target - value;
    const double vel = velocity;
    const double ratio = damping / (2.0 * std::sqrt(stiffness * mass));

    delta = d;
    elapsed = 0.0;

    if (ratio >= 1.0) {
        underdamped = false;
        omega = -std::sqrt(stiffness / mass);
        leftover = -omega * d - vel;
        return;
    }

    const double freq = std::sqrt(4.0 * mass * stiffness - damping * damping);
    underdamped = true;
    frequency = freq / (2.0 * mass);
    decay = -damping / (2.0 * mass);
    leftover = (damping * d - 2.0 * mass * vel) / freq;
}

void SpringValue::configure(const SpringParams &params)
{
    if (params.stiffness == stiffness && params.damping == damping && params.mass == mass)
        return;
    stiffness = params.stiffness;
    damping = params.damping;
    mass = params.mass;
    resetSolver();
}

void SpringValue::jump(double v)
{
    value = v;
    target = v;
    velocity = 0.0;
    hasQueued = false;
    queuedDelay = 0.0;
    resetSolver();
}

void SpringValue::shiftBy(double d)
{
    value += d;
    target += d;
    if (hasQueued)
        queuedTarget += d;
    if (mass > 0.0) // a curve goes on from where it was
        resetSolver();
}

void SpringValue::moveTo(double v, double delay)
{
    if (delay > 0.0) {
        hasQueued = true;
        queuedTarget = v;
        queuedDelay = delay;
        return;
    }
    hasQueued = false;
    queuedDelay = 0.0;
    if (std::abs(target - v) < 0.001)
        return;
    target = v;
    resetSolver();
}

void SpringValue::retarget(double v)
{
    if (hasQueued) {
        queuedTarget = v;
        return;
    }
    if (std::abs(target - v) < 0.001)
        return;
    target = v;
    resetSolver();
}

void SpringValue::advance(double dt)
{
    elapsed += dt;
    const double t = elapsed;
    if (mass < 0.0) {
        const double duration = std::max(0.001, stiffness);
        const double trail = delta < 0.0 ? oldMacTrail(t, duration, static_cast<int>(damping)) : 0.0;
        value = target - delta * (1.0 - oldMacCurve(t / duration, duration) + trail);
        velocity = t < duration + 0.07 * damping ? 1.0 : 0.0;
        if (velocity == 0.0)
            value = target;
        return;
    }
    if (mass <= 0.0) {
        const double x = clamp01(t / 0.28);
        value = target - delta * (1.0 - (x < 1.0 ? selectionCurve(x) : 1.0));
        velocity = x < 1.0 ? 1.0 : 0.0;
        return;
    }
    if (!underdamped) {
        const double env = std::exp(omega * t);
        value = target - (delta + t * leftover) * env;
        velocity = -env * (leftover + omega * (delta + t * leftover));
        return;
    }
    const double env = std::exp(decay * t);
    const double angle = frequency * t;
    const double c = std::cos(angle);
    const double s = std::sin(angle);
    value = target - env * (delta * c + leftover * s);
    velocity = -env * (
        (decay * delta + frequency * leftover) * c +
        (decay * leftover - frequency * delta) * s
    );
}

bool SpringValue::isActive() const
{
    return hasQueued || value != target || velocity != 0.0;
}

bool SpringValue::update(double dt)
{
    if (!isActive())
        return false;

    // A curve keeps to the clock, so a late frame lands where it should have been.
    double step = std::min(std::max(dt, 0.0), mass < 0.0 ? 0.25 : kMaxFrameDelta);
    if (step <= 0.0)
        return true;

    if (hasQueued) {
        const double waiting = std::min(step, queuedDelay);
        if (waiting > 0.0) {
            advance(waiting);
            queuedDelay -= waiting;
            step -= waiting;
        }
        if (queuedDelay <= 0.0) {
            const double nextTarget = queuedTarget;
            hasQueued = false;
            queuedDelay = 0.0;
            if (std::abs(target - nextTarget) >= 0.001) {
                target = nextTarget;
                resetSolver();
            }
            if (step > 0.0)
                advance(step);
        }
    } else {
        advance(step);
    }

    if (pointerMode) {
        const double drag = underdamped ? (damping / mass) : (-2.0 * omega);
        const double accel = (target - value) * stiffness / mass - drag * velocity;
        if (!hasQueued
            && std::abs(target - value) < 0.01
            && std::abs(velocity) < 0.01
            && std::abs(accel) < 0.01) {
            jump(target);
            return false;
        }
        return true;
    }

    if (!hasQueued
        && std::abs(target - value) < precision
        && std::abs(velocity) < precision) {
        value = target;
        velocity = 0.0;
        return false;
    }
    return true;
}

void BlurValue::jump(double v)
{
    value = v;
    from = v;
    target = v;
    elapsed = duration;
}

void BlurValue::moveTo(double v)
{
    if (std::abs(target - v) <= 0.01)
        return;
    from = value;
    target = v;
    elapsed = 0.0;
}

bool BlurValue::isActive() const
{
    return value != target;
}

bool BlurValue::update(double dt)
{
    if (value == target)
        return false;
    elapsed += std::min(std::max(dt, 0.0), kMaxFrameDelta);
    if (elapsed >= duration) {
        value = target;
        return false;
    }
    const double progress = elapsed / duration;
    double lo = 0.0;
    double hi = 1.0;
    for (int i = 0; i < 24; ++i) {
        const double t = 0.5 * (lo + hi);
        const double omt = 1.0 - t;
        const double x = 3.0 * omt * omt * t * 0.33 + 3.0 * omt * t * t * 0.2 + t * t * t;
        if (x < progress)
            lo = t;
        else
            hi = t;
    }
    const double t = 0.5 * (lo + hi);
    const double omt = 1.0 - t;
    const double eased = 3.0 * omt * t * t * 0.1 + t * t * t;
    value = from + (target - from) * eased;
    return true;
}

SpringParams lineSpringParams(double intervalMs)
{
    const double gapMs = std::isfinite(intervalMs) ? intervalMs : 0.0;
    const double blend = clamp01((gapMs - kSnapGapMs) / (kLongGapMs - kSnapGapMs));
    const double response = 0.48 + 0.27 * blend;
    const double omega = (2.0 * M_PI) / response;
    const double stiffness = omega * omega;
    const double damping = omega * (1.8 - 0.24 * blend);
    return {stiffness, damping, 1.0};
}

double lineSpringSettleTime(double intervalMs)
{
    const auto p = lineSpringParams(intervalMs);
    const double omega = std::sqrt(p.stiffness / p.mass);
    const double zeta = p.damping / (2.0 * p.mass * omega);
    return std::log(1000.0 + 1000.0 * zeta / std::sqrt(std::max(1e-6, 1.0 - zeta * zeta)))
        / (zeta * omega);
}

SpringParams fitSpringParams(const SpringParams &params, double duration)
{
    const double zeta = std::clamp(params.damping / (2.0 * std::sqrt(params.stiffness * params.mass)), 0.1, 0.999);
    const double omega = std::log(1000.0 * zeta / std::sqrt(1.0 - zeta * zeta))
        / (zeta * std::max(0.05, duration));
    return {params.mass * omega * omega, 2.0 * zeta * omega * params.mass, params.mass};
}

} // namespace LyricsSprings
