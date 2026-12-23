// Sing mode for one player's audio on Windows: takes the singer out and plays the rest.
//
//     yourLyricsSing.exe <media source> [vocals]
//     yourLyricsSing.exe --restore
//
// Windows can capture a single app (process loopback, Windows 10 2004+) but not hide
// it, and an app that is muted is captured as silence. So the player is turned down to
// kDucked in the volume mixer, far below hearing, and the capture, which stays in
// floating point, is turned back up by the same amount. The player's own volume is
// written to a file first and put back on exit; --restore does it after a crash.
//
// stdin and stdout work like vendor/sing-mode/main.mm.

#define NOMINMAX
#include <windows.h>
#include <appmodel.h>
#include <audioclient.h>
#include <audioclientactivationparams.h>
#include <audiopolicy.h>
#include <avrt.h>
#include <endpointvolume.h>
#include <mmdeviceapi.h>
#include <shlobj.h>
#include <timeapi.h>
#include <wrl/client.h>
#include <wrl/implements.h>

#include "../sing-mode/keeping_up.h"
#include "../sing-mode/spleeter_model.h"

#include <atomic>
#include <chrono>
#include <cstdio>
#include <filesystem>
#include <fstream>
#include <iostream>
#include <memory>
#include <mutex>
#include <string>
#include <thread>

using Microsoft::WRL::ComPtr;
namespace fs = std::filesystem;
using Clock = std::chrono::steady_clock;

namespace {

constexpr float kDucked = 0.0001f; // -80 dB
constexpr int kRate = SpleeterStream::kRate;
constexpr int kStep = SpleeterStream::kStep;
constexpr REFERENCE_TIME kBuffer = 6000000; // 0.6 s, so playback outlasts a slow step
constexpr int kMaxCushion = kRate * 3 / 10;

std::atomic<bool> g_quit{false};
std::atomic<double> g_vocals{0.2};

void report(const char *state) { std::printf("{\"type\":\"status\",\"state\":\"%s\"}\n", state); }

constexpr const char *kTooSlow = "too_slow";

struct Failure {
    const char *step;
    HRESULT code;
};
void need(HRESULT code, const char *step)
{
    if (FAILED(code))
        throw Failure{step, code};
}

std::wstring lower(std::wstring text)
{
    for (wchar_t &c : text)
        c = wchar_t(towlower(c));
    return text;
}

WAVEFORMATEX format()
{
    WAVEFORMATEX f = {};
    f.wFormatTag = WAVE_FORMAT_IEEE_FLOAT;
    f.nChannels = 2;
    f.nSamplesPerSec = kRate;
    f.wBitsPerSample = 32;
    f.nBlockAlign = 8;
    f.nAvgBytesPerSec = kRate * 8;
    return f;
}

ComPtr<IMMDevice> speakers()
{
    ComPtr<IMMDeviceEnumerator> devices;
    ComPtr<IMMDevice> device;
    need(CoCreateInstance(__uuidof(MMDeviceEnumerator), nullptr, CLSCTX_ALL, IID_PPV_ARGS(&devices)), "devices");
    devices->GetDefaultAudioEndpoint(eRender, eConsole, &device);
    return device;
}

std::wstring deviceId(IMMDevice *device)
{
    LPWSTR id = nullptr;
    std::wstring result;
    if (device && SUCCEEDED(device->GetId(&id)) && id) {
        result = id;
        CoTaskMemFree(id);
    }
    return result;
}

// One app in the volume mixer.
struct Player {
    DWORD pid = 0;
    std::wstring exe; // lower case, without folder
    ComPtr<ISimpleAudioVolume> volume;
};

template <typename Visit> void eachSession(IMMDevice *device, Visit visit)
{
    ComPtr<IAudioSessionManager2> manager;
    ComPtr<IAudioSessionEnumerator> sessions;
    if (!device || FAILED(device->Activate(__uuidof(IAudioSessionManager2), CLSCTX_ALL, nullptr,
                                           reinterpret_cast<void **>(manager.GetAddressOf())))
        || FAILED(manager->GetSessionEnumerator(&sessions)))
        return;
    int count = 0;
    sessions->GetCount(&count);
    for (int i = 0; i < count; ++i) {
        ComPtr<IAudioSessionControl> control;
        ComPtr<IAudioSessionControl2> details;
        Player player;
        AudioSessionState state = AudioSessionStateExpired;
        if (FAILED(sessions->GetSession(i, &control)) || FAILED(control.As(&details))
            || details->IsSystemSoundsSession() == S_OK || FAILED(details->GetProcessId(&player.pid))
            || player.pid == 0 || player.pid == GetCurrentProcessId() || FAILED(control->GetState(&state))
            || state == AudioSessionStateExpired || FAILED(control.As(&player.volume)))
            continue;
        const HANDLE process = OpenProcess(PROCESS_QUERY_LIMITED_INFORMATION, FALSE, player.pid);
        if (!process)
            continue;
        wchar_t path[MAX_PATH] = L"";
        DWORD length = MAX_PATH;
        QueryFullProcessImageNameW(process, 0, path, &length);
        player.exe = lower(fs::path(path).filename().wstring());
        wchar_t app[256] = L"";
        UINT32 appLength = 256;
        const bool packaged = GetApplicationUserModelId(process, &appLength, app) == ERROR_SUCCESS;
        CloseHandle(process);
        float peak = 0.0f;
        ComPtr<IAudioMeterInformation> meter;
        if (state == AudioSessionStateActive && SUCCEEDED(control.As(&meter)))
            meter->GetPeakValue(&peak);
        visit(player, packaged ? lower(app) : std::wstring(), state == AudioSessionStateActive, peak);
    }
}

// The session behind a media source ("Spotify.exe", a store app id, "Chrome", ...).
Player findPlayer(IMMDevice *device, const std::wstring &source)
{
    Player best;
    double bestScore = 0.0;
    eachSession(device, [&](const Player &player, const std::wstring &app, bool active, float peak) {
        const std::wstring name = fs::path(player.exe).stem().wstring();
        if (name == L"yourlyrics")
            return;
        double score = 0.0;
        if (!app.empty() && app == source)
            score = 100.0;
        else if (name.size() > 2 && source.find(name) != std::wstring::npos)
            score = 50.0;
        else if (active && peak > 0.0f)
            score = 1.0; // some browsers report an id that names nothing
        if (score > 0.0)
            score += (active ? 5.0 : 0.0) + peak;
        if (score > bestScore) {
            bestScore = score;
            best = player;
        }
    });
    return best;
}

fs::path restoreFile()
{
    PWSTR folder = nullptr;
    fs::path path;
    if (SUCCEEDED(SHGetKnownFolderPath(FOLDERID_LocalAppData, 0, nullptr, &folder)))
        path = fs::path(folder) / L"yourLyrics" / L"sing-restore.txt";
    CoTaskMemFree(folder);
    return path;
}

void rememberVolume(const std::wstring &exe, float volume)
{
    const fs::path path = restoreFile();
    std::error_code ignored;
    fs::create_directories(path.parent_path(), ignored);
    std::wofstream(path, std::ios::trunc) << volume << L' ' << exe;
}

// Puts back what an earlier run left turned down.
void restoreLeftovers()
{
    const fs::path path = restoreFile();
    float volume = 0.0f;
    std::wstring exe;
    {
        std::wifstream file(path);
        if (!(file >> volume) || !std::getline(file >> std::ws, exe))
            return;
    }
    const auto device = speakers();
    bool found = false;
    eachSession(device.Get(), [&](const Player &player, const std::wstring &, bool, float) {
        float now = 1.0f;
        if (player.exe != exe || FAILED(player.volume->GetMasterVolume(&now)))
            return;
        found = true;
        if (now <= kDucked * 1.5f)
            player.volume->SetMasterVolume(volume, nullptr);
    });
    // A player that isn't running keeps its low volume in Windows, so keep the note.
    std::error_code ignored;
    if (found)
        fs::remove(path, ignored);
}

// Holds the player down and knows how much to turn the capture back up.
class Ducking {
public:
    explicit Ducking(const Player &player) : m_player(player)
    {
        float now = 1.0f;
        need(m_player.volume->GetMasterVolume(&now), "player_volume");
        m_volume = now;
        apply();
    }
    ~Ducking()
    {
        m_player.volume->SetMasterVolume(m_volume, nullptr);
        std::error_code ignored;
        fs::remove(restoreFile(), ignored);
    }
    // Follows the player's own volume slider, which moves the same control.
    void follow()
    {
        float now = kDucked;
        if (SUCCEEDED(m_player.volume->GetMasterVolume(&now)) && std::abs(now - kDucked) > kDucked * 0.5f) {
            m_volume = now;
            apply();
        }
    }
    float gain() const { return m_volume.load() / kDucked; }

private:
    void apply()
    {
        rememberVolume(m_player.exe, m_volume);
        need(m_player.volume->SetMasterVolume(kDucked, nullptr), "player_volume");
    }
    Player m_player;
    std::atomic<float> m_volume{1.0f};
};

struct Activated : Microsoft::WRL::RuntimeClass<Microsoft::WRL::RuntimeClassFlags<Microsoft::WRL::ClassicCom>,
                                                Microsoft::WRL::FtmBase,
                                                IActivateAudioInterfaceCompletionHandler> {
    HANDLE ready = CreateEventW(nullptr, FALSE, FALSE, nullptr);
    ~Activated() override { CloseHandle(ready); }
    STDMETHOD(ActivateCompleted)(IActivateAudioInterfaceAsyncOperation *) override
    {
        SetEvent(ready);
        return S_OK;
    }
};

ComPtr<IAudioClient> captureOf(DWORD pid)
{
    AUDIOCLIENT_ACTIVATION_PARAMS parameters = {};
    parameters.ActivationType = AUDIOCLIENT_ACTIVATION_TYPE_PROCESS_LOOPBACK;
    parameters.ProcessLoopbackParams.TargetProcessId = pid;
    parameters.ProcessLoopbackParams.ProcessLoopbackMode = PROCESS_LOOPBACK_MODE_INCLUDE_TARGET_PROCESS_TREE;
    PROPVARIANT value = {};
    value.vt = VT_BLOB;
    value.blob.cbSize = sizeof(parameters);
    value.blob.pBlobData = reinterpret_cast<BYTE *>(&parameters);
    auto handler = Microsoft::WRL::Make<Activated>();
    ComPtr<IActivateAudioInterfaceAsyncOperation> operation;
    need(ActivateAudioInterfaceAsync(VIRTUAL_AUDIO_DEVICE_PROCESS_LOOPBACK, __uuidof(IAudioClient), &value,
                                     handler.Get(), &operation), "capture_needs_windows_10_2004");
    if (WaitForSingleObject(handler->ready, 5000) != WAIT_OBJECT_0)
        throw Failure{"capture_timeout", E_FAIL};
    HRESULT result = E_FAIL;
    ComPtr<IUnknown> unknown;
    ComPtr<IAudioClient> client;
    need(operation->GetActivateResult(&result, &unknown), "capture");
    need(result, "capture");
    need(unknown.As(&client), "capture");
    const WAVEFORMATEX f = format();
    need(client->Initialize(AUDCLNT_SHAREMODE_SHARED,
                            AUDCLNT_STREAMFLAGS_LOOPBACK | AUDCLNT_STREAMFLAGS_AUTOCONVERTPCM
                                | AUDCLNT_STREAMFLAGS_SRC_DEFAULT_QUALITY,
                            kBuffer, 0, &f, nullptr), "capture_format");
    return client;
}

// Collects the player's sound on its own thread. Process loopback holds only a few
// hundredths of a second whatever is asked for, less than one step of the model takes.
class Collector {
public:
    Collector(ComPtr<IAudioClient> client, const Ducking &ducking) : m_client(std::move(client)), m_ducking(ducking)
    {
        need(m_client->GetService(IID_PPV_ARGS(&m_input)), "capture");
        need(m_client->Start(), "capture_start");
        m_thread = std::thread([this] { run(); });
    }
    ~Collector()
    {
        m_stop = true;
        m_thread.join();
        m_client->Stop();
    }
    bool lost() const { return m_lost; }
    // For the timing report: how much has arrived, and how often some went missing.
    long long arrived() const { return m_arrived; }
    int holes() const { return m_holes; }
    // Whether the last take() had to leave something out.
    bool skipped() const { return m_skipped; }
    // Moves out one step of audio if that much has arrived.
    bool take(std::vector<float> (&block)[2])
    {
        const std::lock_guard lock(m_mutex);
        if (int(m_pending[0].size()) < kStep)
            return false;
        // Hopelessly behind (the PC was asleep or busy): skip to the present.
        const std::size_t extra = m_pending[0].size() > std::size_t(kRate) ? m_pending[0].size() - kStep : 0;
        m_skipped = extra > 0;
        for (int c = 0; c < 2; ++c) {
            const auto from = m_pending[c].begin() + extra;
            std::copy_n(from, kStep, block[c].begin());
            m_pending[c].erase(m_pending[c].begin(), from + kStep);
        }
        return true;
    }

private:
    void run()
    {
        CoInitializeEx(nullptr, COINIT_MULTITHREADED);
        DWORD task = 0;
        AvSetMmThreadCharacteristicsW(L"Pro Audio", &task);
        while (!m_stop) {
            UINT32 packet = 0;
            HRESULT status = m_input->GetNextPacketSize(&packet);
            while (SUCCEEDED(status) && packet > 0) {
                BYTE *data = nullptr;
                UINT32 frames = 0;
                DWORD flags = 0;
                status = m_input->GetBuffer(&data, &frames, &flags, nullptr, nullptr);
                if (FAILED(status))
                    break;
                const auto *samples = reinterpret_cast<const float *>(data);
                const bool silent = (flags & AUDCLNT_BUFFERFLAGS_SILENT) != 0;
                const float gain = m_ducking.gain();
                m_arrived += frames;
                if (flags & AUDCLNT_BUFFERFLAGS_DATA_DISCONTINUITY)
                    ++m_holes;
                {
                    const std::lock_guard lock(m_mutex);
                    for (UINT32 i = 0; i < frames; ++i) {
                        for (int c = 0; c < 2; ++c) {
                            // Clamped: sound from just before the volume went down would be far too loud.
                            m_pending[c].push_back(silent ? 0.0f
                                                          : std::clamp(samples[i * 2 + c] * gain, -1.0f, 1.0f));
                        }
                    }
                }
                m_input->ReleaseBuffer(frames);
                status = m_input->GetNextPacketSize(&packet);
            }
            if (FAILED(status)) {
                m_lost = true;
                break;
            }
            Sleep(3);
        }
        CoUninitialize();
    }

    ComPtr<IAudioClient> m_client;
    ComPtr<IAudioCaptureClient> m_input;
    const Ducking &m_ducking;
    std::mutex m_mutex;
    std::vector<float> m_pending[2];
    bool m_skipped = false;
    std::atomic<bool> m_stop{false};
    std::atomic<bool> m_lost{false};
    std::atomic<long long> m_arrived{0};
    std::atomic<int> m_holes{0};
    std::thread m_thread;
};

// Keeps an eye on the player and the speakers on its own thread: on a busy PC Windows can
// take most of a second to answer, far longer than the sound can wait.
class Watcher {
public:
    Watcher(Ducking &ducking, std::wstring speakersId, std::wstring source, DWORD pid)
        : m_ducking(ducking), m_speakers(std::move(speakersId)), m_source(std::move(source)), m_pid(pid)
    {
        m_thread = std::thread([this] { run(); });
    }
    ~Watcher()
    {
        m_stop = true;
        m_thread.join();
    }
    bool changed() const { return m_changed; }

private:
    void run()
    {
        CoInitializeEx(nullptr, COINIT_MULTITHREADED);
        while (!m_stop && !m_changed) {
            try {
                m_ducking.follow();
                const auto current = speakers();
                if (deviceId(current.Get()) != m_speakers || findPlayer(current.Get(), m_source).pid != m_pid)
                    m_changed = true;
            } catch (const Failure &) {
                m_changed = true; // starting over finds out what is wrong
            }
            for (int i = 0; i < 10 && !m_stop; ++i)
                Sleep(20);
        }
        CoUninitialize();
    }

    Ducking &m_ducking;
    const std::wstring m_speakers;
    const std::wstring m_source;
    const DWORD m_pid;
    std::atomic<bool> m_stop{false};
    std::atomic<bool> m_changed{false};
    std::thread m_thread;
};

// With YOURLYRICS_SING_TIMING set, prints how long the steps take (one is due every 93 ms).
struct Timing {
    const bool wanted = GetEnvironmentVariableW(L"YOURLYRICS_SING_TIMING", nullptr, 0) > 0;
    int count = 0;
    double sum = 0.0, worst = 0.0;
    int dry = 0;
    Clock::time_point since = Clock::now();
    long long arrived = 0;
    void add(double ms, const Collector &collector)
    {
        if (!wanted)
            return;
        sum += ms;
        worst = std::max(worst, ms);
        if (++count == 40) {
            const double took = std::chrono::duration<double>(Clock::now() - since).count();
            std::fprintf(stderr, "[sing-mode] step: average %.0f ms, worst %.0f ms; %.0f%% of real time, "
                                 "ran dry %d times, %.0f%% of the sound arrived, %d holes so far\n",
                         sum / count, worst, 100.0 * count * kStep / kRate / took, dry,
                         100.0 * double(collector.arrived() - arrived) / kRate / took, collector.holes());
            arrived = collector.arrived();
            count = dry = 0;
            sum = worst = 0.0;
            since = Clock::now();
        }
    }
};

void sing(const SpleeterStream::Model &model, IMMDevice *device, const Player &player, const std::wstring &source,
          int &cushion)
{
    auto stream = std::make_unique<SpleeterStream>(model);
    const auto capture = captureOf(player.pid);

    ComPtr<IAudioClient> playback;
    ComPtr<IAudioRenderClient> output;
    need(device->Activate(__uuidof(IAudioClient), CLSCTX_ALL, nullptr,
                          reinterpret_cast<void **>(playback.GetAddressOf())), "playback");
    const WAVEFORMATEX f = format();
    need(playback->Initialize(AUDCLNT_SHAREMODE_SHARED,
                              AUDCLNT_STREAMFLAGS_AUTOCONVERTPCM | AUDCLNT_STREAMFLAGS_SRC_DEFAULT_QUALITY,
                              kBuffer, 0, &f, nullptr), "playback");
    need(playback->GetService(IID_PPV_ARGS(&output)), "playback");
    UINT32 room = 0;
    need(playback->GetBufferSize(&room), "playback");
    need(playback->Start(), "playback_start");
    Ducking ducking(player);
    Collector collector(capture, ducking);
    Watcher watcher(ducking, deviceId(device), source, player.pid);

    const auto announce = [&] {
        const double latency = double(SpleeterStream::kDelay + cushion) / kRate;
        std::printf("{\"type\":\"status\",\"state\":\"running\",\"latency\":%.4f}\n", latency);
    };
    announce();

    std::vector<float> block[2] = {std::vector<float>(kStep), std::vector<float>(kStep)};
    std::vector<float> ready[2] = {std::vector<float>(kStep), std::vector<float>(kStep)};
    ULONGLONG lastSound = 0;
    Timing timing;
    KeepingUp keepingUp;
    while (!g_quit) {
        if (collector.lost())
            throw Failure{"capture_lost", E_FAIL};
        const bool worked = collector.take(block);
        if (worked && collector.skipped() && !keepingUp.skipped())
            throw Failure{kTooSlow, E_FAIL};
        if (worked) {
            stream->setVocals(g_vocals);
            const float *const in[2] = {block[0].data(), block[1].data()};
            float *const out[2] = {ready[0].data(), ready[1].data()};
            const auto began = std::chrono::steady_clock::now();
            if (!stream->process(in, out))
                throw Failure{"model", E_FAIL};
            timing.add(std::chrono::duration<double, std::milli>(std::chrono::steady_clock::now() - began).count(), collector);

            UINT32 queued = 0;
            need(playback->GetCurrentPadding(&queued), "playback_lost");
            UINT32 lead = 0;
            if (queued == 0) {
                ++timing.dry;
                // Ran dry: after a pause that is normal, mid-song this PC needs more slack.
                const ULONGLONG now = GetTickCount64();
                if (lastSound != 0 && now - lastSound < 400) {
                    if (cushion < kMaxCushion) {
                        cushion = std::min(kMaxCushion, cushion + kRate / 25);
                        announce();
                    } else if (!keepingUp.ranDry()) {
                        throw Failure{kTooSlow, E_FAIL};
                    }
                }
                lead = UINT32(cushion);
            }
            const UINT32 total = std::min(lead + UINT32(kStep), room - queued);
            BYTE *data = nullptr;
            if (total > lead && SUCCEEDED(output->GetBuffer(total, &data))) {
                auto *samples = reinterpret_cast<float *>(data);
                std::fill_n(samples, std::size_t(lead) * 2, 0.0f);
                for (UINT32 i = lead; i < total; ++i) {
                    samples[i * 2] = ready[0][i - lead];
                    samples[i * 2 + 1] = ready[1][i - lead];
                }
                output->ReleaseBuffer(total, 0);
            }
            lastSound = GetTickCount64();
        }

        if (watcher.changed()) {
            if (timing.wanted)
                std::fprintf(stderr, "[sing-mode] the player or the speakers changed\n");
            return;
        }
        if (!worked)
            Sleep(3);
    }
}

} // namespace

int wmain(int argc, wchar_t **argv)
{
    setvbuf(stdout, nullptr, _IONBF, 0);
    if (argc < 2)
        return 2;
    if (FAILED(CoInitializeEx(nullptr, COINIT_MULTITHREADED)))
        return 1;
    try {
        restoreLeftovers();
        if (std::wstring(argv[1]) == L"--restore")
            return 0;
        const std::wstring source = lower(argv[1]);
        timeBeginPeriod(1); // or every short wait takes 15 ms
        if (argc > 2)
            g_vocals = _wtof(argv[2]);
        std::thread([] {
            for (std::string line; std::getline(std::cin, line);)
                g_vocals = std::atof(line.c_str());
            g_quit = true;
        }).detach();

        // Covers the model's own threads too: drawing a busy window must not starve the sound.
        SetPriorityClass(GetCurrentProcess(), ABOVE_NORMAL_PRIORITY_CLASS);
        if (argc < 4)
            throw Failure{"model", E_INVALIDARG};
        const SpleeterStream::Model model = loadSpleeter(fs::path(argv[3]));
        ignoreTinyNumbers();
        // Not registered as an audio thread: Windows limits those to about 80% of the time,
        // together with its own sound engine, and this much calculating would use that up.
        int cushion = kRate * 7 / 100;
        int failures = 0;
        bool idle = false;
        while (!g_quit) {
            try {
                const auto device = speakers();
                const Player player = findPlayer(device.Get(), source);
                if (player.pid == 0) {
                    if (!idle)
                        report("idle");
                    idle = true;
                    Sleep(300);
                    continue;
                }
                idle = false;
                const ULONGLONG began = GetTickCount64();
                sing(model, device.Get(), player, source, cushion);
                failures = 0;
                if (GetTickCount64() - began < 300)
                    Sleep(200);
            } catch (const Failure &failure) {
                std::printf("{\"type\":\"status\",\"state\":\"error\",\"detail\":\"%s\",\"code\":%ld}\n",
                            failure.step, long(failure.code));
                if (failure.step == kTooSlow || ++failures >= 3)
                    return 1;
                Sleep(300);
            }
        }
    } catch (const Ort::Exception &error) {
        std::fprintf(stderr, "[sing-mode] %s\n", error.what());
        std::printf("{\"type\":\"status\",\"state\":\"error\",\"detail\":\"model\",\"code\":0}\n");
        return 1;
    } catch (const Failure &failure) {
        std::printf("{\"type\":\"status\",\"state\":\"error\",\"detail\":\"%s\",\"code\":%ld}\n",
                    failure.step, long(failure.code));
        return 1;
    }
    std::fflush(stdout);
    // The input thread may still be waiting; nothing is left to clean up.
    ExitProcess(0);
}
