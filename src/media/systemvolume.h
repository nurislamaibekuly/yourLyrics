#pragma once

#include <QElapsedTimer>
#include <QObject>
#include <QTimer>

class VolumeDevice;

// The volume of the device sound currently plays through, as the system's own slider shows it.
class SystemVolume final : public QObject
{
    Q_OBJECT

public:
    explicit SystemVolume(QObject *parent = nullptr);
    ~SystemVolume() override;

    // Some outputs, such as most HDMI screens, have no volume of their own.
    bool available() const { return m_available; }
    // 0 while muted.
    double value() const { return m_value; }
    void set(double fraction);

    // What the device says now.
    void report(bool available, double value);

signals:
    void changed();

private:
    bool m_available = false;
    double m_value = 0.0;
    // The device answers a change with its own rounded value, which would fight a hand still moving.
    QElapsedTimer m_sinceSet;
    QTimer m_settle;
    VolumeDevice *m_device = nullptr;
};

// One system's way to the volume.
class VolumeDevice : public QObject
{
public:
    using QObject::QObject;
    // Finds out the volume and reports it, now or a little later.
    virtual void read() = 0;
    // Also unmutes, unless the volume is 0.
    virtual void set(double fraction) = 0;

    static VolumeDevice *create(SystemVolume *owner);
};
