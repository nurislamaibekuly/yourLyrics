#pragma once

#include <QAbstractAnimation>
#include <algorithm>
#include <cmath>

class SpringAnimation : public QAbstractAnimation {
    Q_OBJECT
    Q_PROPERTY(double target MEMBER m_target WRITE setTarget NOTIFY targetChanged)
    Q_PROPERTY(double value READ value NOTIFY moved)
    Q_PROPERTY(double velocity READ velocity NOTIFY moved)
    Q_PROPERTY(bool running READ running NOTIFY runningChanged)
    Q_PROPERTY(double damping MEMBER m_damping)
    Q_PROPERTY(double stiffness MEMBER m_stiffness)
    Q_PROPERTY(double threshold MEMBER m_threshold)

public:
    using QAbstractAnimation::QAbstractAnimation;

    int duration() const override { return -1; }
    double value() const { return m_value; }
    double velocity() const { return m_velocity; }
    bool running() const { return state() == Running; }

    void setTarget(double t) {
        if (t == m_target)
            return;
        m_target = t;
        emit targetChanged();
        if (state() != Running) {
            m_last = 0;
            start();
        }
    }

    Q_INVOKABLE void snap(double v) {
        stop();
        m_value = m_target = v;
        m_velocity = 0.0;
        emit targetChanged();
        emit moved();
    }

signals:
    void targetChanged();
    void moved();
    void runningChanged();

protected:
    void updateState(State newState, State oldState) override {
        QAbstractAnimation::updateState(newState, oldState);
        if ((newState == Running) != (oldState == Running))
            emit runningChanged();
    }

    void updateCurrentTime(int ms) override {
        double left = std::clamp(ms - m_last, 0, 64) / 1000.0;
        m_last = ms;
        if (left <= 0.0)
            return;

        const double c = 2.0 * m_damping * std::sqrt(m_stiffness);
        while (left > 0.0) {
            const double dt = std::min(left, 0.002);
            left -= dt;
            m_velocity += (-m_stiffness * (m_value - m_target) - c * m_velocity) * dt;
            m_value += m_velocity * dt;
        }
        const bool done = std::abs(m_value - m_target) < m_threshold
                       && std::abs(m_velocity) < m_threshold * 10.0;
        if (done) {
            m_value = m_target;
            m_velocity = 0.0;
            stop();
        }
        emit moved();
    }

private:
    double m_target = 0.0;
    double m_value = 0.0;
    double m_velocity = 0.0;
    double m_damping = 1.0;
    double m_stiffness = 1000.0;
    double m_threshold = 0.001;
    int m_last = 0;
};
