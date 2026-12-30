#include "systemvolume.h"

#include <algorithm>
#include <cmath>

namespace {
constexpr int kSettleMs = 350;
}

SystemVolume::SystemVolume(QObject *parent)
    : QObject(parent)
{
    m_settle.setSingleShot(true);
    m_settle.setInterval(kSettleMs);
    connect(&m_settle, &QTimer::timeout, this, [this]() {
        if (m_device)
            m_device->read();
    });
    m_device = VolumeDevice::create(this);
    if (m_device)
        m_device->read();
}

SystemVolume::~SystemVolume()
{
    delete m_device;
}

void SystemVolume::set(double fraction)
{
    if (!m_available)
        return;
    m_value = std::clamp(fraction, 0.0, 1.0);
    m_sinceSet.start();
    m_settle.start();
    m_device->set(m_value);
}

void SystemVolume::report(bool available, double value)
{
    if (available && m_available && m_sinceSet.isValid() && m_sinceSet.elapsed() < kSettleMs) {
        if (!m_settle.isActive())
            m_settle.start();
        return;
    }
    const double next = available ? std::clamp(value, 0.0, 1.0) : m_value;
    if (available == m_available && std::abs(next - m_value) < 0.0005)
        return;
    m_available = available;
    m_value = next;
    emit changed();
}
