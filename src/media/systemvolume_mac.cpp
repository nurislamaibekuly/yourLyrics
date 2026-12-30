#include "systemvolume.h"

#include <AudioToolbox/AudioToolbox.h>
#include <CoreAudio/CoreAudio.h>

namespace {

constexpr AudioObjectPropertyAddress kDefaultOutput{
    kAudioHardwarePropertyDefaultOutputDevice, kAudioObjectPropertyScopeGlobal, kAudioObjectPropertyElementMain};
constexpr AudioObjectPropertyAddress kVolume{
    kAudioHardwareServiceDeviceProperty_VirtualMainVolume, kAudioDevicePropertyScopeOutput, kAudioObjectPropertyElementMain};
constexpr AudioObjectPropertyAddress kMute{
    kAudioDevicePropertyMute, kAudioDevicePropertyScopeOutput, kAudioObjectPropertyElementMain};

bool settable(AudioObjectID device, const AudioObjectPropertyAddress &address)
{
    Boolean yes = false;
    return AudioObjectHasProperty(device, &address)
        && AudioObjectIsPropertySettable(device, &address, &yes) == noErr && yes;
}

class MacVolume final : public VolumeDevice
{
public:
    explicit MacVolume(SystemVolume *owner)
        : m_owner(owner)
    {
        AudioObjectAddPropertyListener(kAudioObjectSystemObject, &kDefaultOutput, onDevice, this);
        follow();
    }

    ~MacVolume() override
    {
        AudioObjectRemovePropertyListener(kAudioObjectSystemObject, &kDefaultOutput, onDevice, this);
        release();
    }

    void read() override
    {
        if (m_device == kAudioObjectUnknown) {
            m_owner->report(false, 0.0);
            return;
        }
        Float32 level = 0;
        UInt32 size = sizeof(level);
        if (AudioObjectGetPropertyData(m_device, &kVolume, 0, nullptr, &size, &level) == noErr)
            m_owner->report(true, muted() ? 0.0 : double(level));
    }

    void set(double fraction) override
    {
        const Float32 level = Float32(fraction);
        AudioObjectSetPropertyData(m_device, &kVolume, 0, nullptr, sizeof(level), &level);
        if (fraction > 0.0 && muted() && settable(m_device, kMute)) {
            const UInt32 off = 0;
            AudioObjectSetPropertyData(m_device, &kMute, 0, nullptr, sizeof(off), &off);
        }
    }

private:
    // These arrive on one of Core Audio's own threads.
    static OSStatus onDevice(AudioObjectID, UInt32, const AudioObjectPropertyAddress *, void *context)
    {
        auto *self = static_cast<MacVolume *>(context);
        QMetaObject::invokeMethod(self, [self]() {
            self->follow();
            self->read();
        }, Qt::QueuedConnection);
        return noErr;
    }

    static OSStatus onLevel(AudioObjectID, UInt32, const AudioObjectPropertyAddress *, void *context)
    {
        auto *self = static_cast<MacVolume *>(context);
        QMetaObject::invokeMethod(self, [self]() { self->read(); }, Qt::QueuedConnection);
        return noErr;
    }

    bool muted() const
    {
        UInt32 on = 0;
        UInt32 size = sizeof(on);
        return AudioObjectHasProperty(m_device, &kMute)
            && AudioObjectGetPropertyData(m_device, &kMute, 0, nullptr, &size, &on) == noErr && on;
    }

    void follow()
    {
        release();
        AudioObjectID device = kAudioObjectUnknown;
        UInt32 size = sizeof(device);
        if (AudioObjectGetPropertyData(kAudioObjectSystemObject, &kDefaultOutput, 0, nullptr, &size, &device) != noErr
            || device == kAudioObjectUnknown || !settable(device, kVolume))
            return;
        m_device = device;
        AudioObjectAddPropertyListener(device, &kVolume, onLevel, this);
        AudioObjectAddPropertyListener(device, &kMute, onLevel, this);
    }

    void release()
    {
        if (m_device == kAudioObjectUnknown)
            return;
        AudioObjectRemovePropertyListener(m_device, &kVolume, onLevel, this);
        AudioObjectRemovePropertyListener(m_device, &kMute, onLevel, this);
        m_device = kAudioObjectUnknown;
    }

    SystemVolume *m_owner;
    AudioObjectID m_device = kAudioObjectUnknown;
};

} // namespace

VolumeDevice *VolumeDevice::create(SystemVolume *owner)
{
    return new MacVolume(owner);
}
