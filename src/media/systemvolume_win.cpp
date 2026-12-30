#include "systemvolume.h"

#include <windows.h>
#include <mmdeviceapi.h>
#include <endpointvolume.h>
#include <wrl/client.h>

#include <string>

using Microsoft::WRL::ComPtr;

namespace {

// Asked for on a timer: that also covers a new default device, unplugging and waking from sleep.
constexpr int kPollMs = 500;

// Qt has already set up COM on this thread.
class WindowsVolume final : public VolumeDevice
{
public:
    explicit WindowsVolume(SystemVolume *owner)
        : m_owner(owner)
    {
        connect(&m_poll, &QTimer::timeout, this, [this]() { read(); });
        m_poll.start(kPollMs);
    }

    void read() override
    {
        float level = 0.0f;
        BOOL muted = FALSE;
        if (!follow() || FAILED(m_volume->GetMasterVolumeLevelScalar(&level)) || FAILED(m_volume->GetMute(&muted))) {
            m_volume.Reset();
            m_id.clear();
            m_owner->report(false, 0.0);
            return;
        }
        m_owner->report(true, muted ? 0.0 : double(level));
    }

    void set(double fraction) override
    {
        if (!m_volume)
            return;
        m_volume->SetMasterVolumeLevelScalar(float(fraction), nullptr);
        BOOL muted = FALSE;
        if (fraction > 0.0 && SUCCEEDED(m_volume->GetMute(&muted)) && muted)
            m_volume->SetMute(FALSE, nullptr);
    }

private:
    // Keeps to the device that is the default now.
    bool follow()
    {
        if (!m_enumerator
            && FAILED(CoCreateInstance(__uuidof(MMDeviceEnumerator), nullptr, CLSCTX_ALL, IID_PPV_ARGS(&m_enumerator))))
            return false;
        ComPtr<IMMDevice> device;
        if (FAILED(m_enumerator->GetDefaultAudioEndpoint(eRender, eConsole, &device)))
            return false;
        LPWSTR raw = nullptr;
        if (FAILED(device->GetId(&raw)) || !raw)
            return false;
        const std::wstring id(raw);
        CoTaskMemFree(raw);
        if (m_volume && id == m_id)
            return true;
        m_volume.Reset();
        if (FAILED(device->Activate(__uuidof(IAudioEndpointVolume), CLSCTX_ALL, nullptr,
                                    reinterpret_cast<void **>(m_volume.GetAddressOf()))))
            return false;
        m_id = id;
        return true;
    }

    SystemVolume *m_owner;
    ComPtr<IMMDeviceEnumerator> m_enumerator;
    ComPtr<IAudioEndpointVolume> m_volume;
    std::wstring m_id;
    QTimer m_poll;
};

} // namespace

VolumeDevice *VolumeDevice::create(SystemVolume *owner)
{
    return new WindowsVolume(owner);
}
