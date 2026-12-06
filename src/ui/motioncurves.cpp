#include "motioncurves.h"

#include <cmath>

namespace {

qreal solveCubicBezier(qreal x, double x1, double y1, double x2, double y2)
{
    if (x <= 0.0)
        return 0.0;
    if (x >= 1.0)
        return 1.0;

    const double cx = 3.0 * x1;
    const double bx = 3.0 * (x2 - x1) - cx;
    const double ax = 1.0 - cx - bx;

    const double cy = 3.0 * y1;
    const double by = 3.0 * (y2 - y1) - cy;
    const double ay = 1.0 - cy - by;

    auto sampleX = [ax, bx, cx](double u) { return ((ax * u + bx) * u + cx) * u; };
    auto sampleDX = [ax, bx, cx](double u) { return (3.0 * ax * u + 2.0 * bx) * u + cx; };
    auto sampleY = [ay, by, cy](double u) { return ((ay * u + by) * u + cy) * u; };

    double u = static_cast<double>(x);
    for (int i = 0; i < 6; ++i) {
        const double err = sampleX(u) - static_cast<double>(x);
        if (std::abs(err) < 1e-7)
            return sampleY(u);
        const double dx = sampleDX(u);
        if (std::abs(dx) < 1e-6)
            break;
        u -= err / dx;
        if (u < 0.0 || u > 1.0)
            break;
    }

    double lo = 0.0;
    double hi = 1.0;
    u = static_cast<double>(x);
    for (int i = 0; i < 20; ++i) {
        const double err = sampleX(u) - static_cast<double>(x);
        if (std::abs(err) < 1e-7)
            break;
        if (err < 0.0)
            lo = u;
        else
            hi = u;
        u = 0.5 * (lo + hi);
    }
    return sampleY(u);
}

// AeroUI PRESS_SPRING = { duration: 0.9, bounce: 0.6 } (motion.js)
qreal pressSpringEasing(qreal progress)
{
    if (progress <= 0.0)
        return 0.0;
    if (progress >= 1.0)
        return 1.0;

    constexpr double duration = 0.9;
    constexpr double zeta = 0.4;
    static const double omega = std::log(1000.0) / (zeta * duration);
    static const double decay = zeta * omega;
    static const double wd = omega * std::sqrt(1.0 - zeta * zeta);

    const double t = static_cast<double>(progress) * duration;
    const double disp = std::exp(-decay * t)
        * (std::cos(wd * t) + (decay / wd) * std::sin(wd * t));
    return 1.0 - disp;
}

// AeroUI ICON_SPRING: mass = 1, stiffness = 260, damping = 20 (player-button.js)
qreal iconSpringEasing(qreal progress)
{
    if (progress <= 0.0)
        return 0.0;
    if (progress >= 1.0)
        return 1.0;

    static const double omega = std::sqrt(260.0);
    static const double zeta = 20.0 / (2.0 * omega);
    static const double decay = zeta * omega;
    static const double damped = omega * std::sqrt(1.0 - zeta * zeta);
    static const double duration = std::log(500.0) / decay;

    const double t = static_cast<double>(progress) * duration;
    const double disp = std::exp(-decay * t)
        * (std::cos(damped * t) + (decay / damped) * std::sin(damped * t));
    return 1.0 - disp;
}

// Outgoing play/pause icon: cubic-bezier(0.4, 0, 1, 1)
qreal iconExitEasing(qreal progress)
{
    return solveCubicBezier(progress, 0.4, 0.0, 1.0, 1.0);
}

// Skip arrow handoff: cubic-bezier(0.4, 1.51, 0.4, 1)
qreal skipHandoffEasing(qreal progress)
{
    return solveCubicBezier(progress, 0.4, 1.51, 0.4, 1.0);
}

// Progress bar hover expansion: cubic-bezier(0.22, 1, 0.36, 1)
qreal progressExpandEasing(qreal progress)
{
    return solveCubicBezier(progress, 0.22, 1.0, 0.36, 1.0);
}

} // namespace

MotionCurves::MotionCurves(QObject *parent)
    : QObject(parent)
{
    m_pressSpring.setCustomType(&pressSpringEasing);
    m_iconSpring.setCustomType(&iconSpringEasing);
    m_iconExit.setCustomType(&iconExitEasing);
    m_skipHandoff.setCustomType(&skipHandoffEasing);
    m_progressExpand.setCustomType(&progressExpandEasing);
}

QEasingCurve MotionCurves::pressSpring() const { return m_pressSpring; }
int MotionCurves::pressSpringDuration() const { return 900; }

QEasingCurve MotionCurves::iconSpring() const { return m_iconSpring; }
int MotionCurves::iconSpringDuration() const { return 621; }

QEasingCurve MotionCurves::iconExit() const { return m_iconExit; }
int MotionCurves::iconExitDuration() const { return 130; }
int MotionCurves::iconEnterDelay() const { return 70; }

QEasingCurve MotionCurves::skipHandoff() const { return m_skipHandoff; }
QEasingCurve MotionCurves::progressExpand() const { return m_progressExpand; }
