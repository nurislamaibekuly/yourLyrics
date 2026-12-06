#pragma once

#include <QEasingCurve>
#include <QObject>

// Stateless, render-thread-safe easing curves for spring and cubic-bezier
// timing functions. Using QEasingCurve::Custom avoids Qt's BezierSpline QList
// detach race on QSGRenderThread.
class MotionCurves : public QObject
{
    Q_OBJECT
    Q_PROPERTY(QEasingCurve pressSpring READ pressSpring CONSTANT)
    Q_PROPERTY(int pressSpringDuration READ pressSpringDuration CONSTANT)
    Q_PROPERTY(QEasingCurve iconSpring READ iconSpring CONSTANT)
    Q_PROPERTY(int iconSpringDuration READ iconSpringDuration CONSTANT)
    Q_PROPERTY(QEasingCurve iconExit READ iconExit CONSTANT)
    Q_PROPERTY(int iconExitDuration READ iconExitDuration CONSTANT)
    Q_PROPERTY(int iconEnterDelay READ iconEnterDelay CONSTANT)
    Q_PROPERTY(QEasingCurve skipHandoff READ skipHandoff CONSTANT)
    Q_PROPERTY(QEasingCurve progressExpand READ progressExpand CONSTANT)

public:
    explicit MotionCurves(QObject *parent = nullptr);

    QEasingCurve pressSpring() const;
    int pressSpringDuration() const;

    QEasingCurve iconSpring() const;
    int iconSpringDuration() const;

    QEasingCurve iconExit() const;
    int iconExitDuration() const;
    int iconEnterDelay() const;

    QEasingCurve skipHandoff() const;
    QEasingCurve progressExpand() const;

private:
    QEasingCurve m_pressSpring;
    QEasingCurve m_iconSpring;
    QEasingCurve m_iconExit;
    QEasingCurve m_skipHandoff;
    QEasingCurve m_progressExpand;
};
