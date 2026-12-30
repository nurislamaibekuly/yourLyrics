// Sing mode for one player's audio: takes the singer or the music out and plays the rest.
//
//     sing-mode <bundle-id> [vocals]
//     sing-mode --restore            put back a volume left turned down (see quiet_player.h)
//
// A CoreAudio process tap (macOS 14.2+) captures the player and silences its own
// output for as long as it is being read. The audio runs through VocalFilter and
// comes back out of the current output device. Because the tap and the device are
// private to this process, macOS gives the player its normal sound back the moment
// this helper stops, crashes, or is killed.
//
// Without the audio-capture permission macOS hands a tap nothing but zeros. So the
// helper first listens without silencing the player, and takes over only once it has
// really heard something.
//
// stdin:  a number per line, from 0 (no singer) over 1 (as recorded) to 2 (only
//         the singer), or an AutoMix command (auto_mix.h):
//             mix 0|1      pause 0|1      flush      next blend|through|cut <elapsed>
//         End of input means the app is gone, and the helper quits.
// stdout: one JSON object per line:
//     {"type":"status","state":"running","latency":0.143,"boost":1.0}
//     {"type":"status","state":"idle"}                       player not running
//     {"type":"status","state":"listening"}                  nothing heard yet
//     {"type":"status","state":"unheard"}                    playing, but only silence arrives
//     {"type":"status","state":"error","detail":"...","code":-50}

#import <AppKit/AppKit.h>
#import <CoreAudio/AudioHardwareTapping.h>
#import <CoreAudio/CATapDescription.h>
#import <CoreAudio/CoreAudio.h>
#import <Foundation/Foundation.h>

#include "auto_mix.h"
#include "quiet_player.h"
#include "vocal_filter.h"

#include <atomic>
#include <csignal>
#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <mutex>
#include <string>

namespace {

constexpr UInt32 kBufferFrames = 512;
constexpr UInt32 kMaxFrames = 4096;
constexpr double kPollSeconds = 0.5;
constexpr int kStalledPolls = 4;    // 2 s without audio callbacks
constexpr int kUnheardPolls = 10;  // 5 s of silence while the player is playing
constexpr int kMaxFailures = 3;     // then give the player its sound back for good
constexpr useconds_t kVolumeFadeMicros = 450000; // players fade to a new volume
constexpr UInt32 kLoudHoldFrames = 12000;
constexpr float kFadeStep = 1.0f / 2400.0f;

AudioObjectPropertyAddress address(AudioObjectPropertySelector selector,
                                   AudioObjectPropertyScope scope = kAudioObjectPropertyScopeGlobal)
{
    return {selector, scope, kAudioObjectPropertyElementMain};
}

template <typename T>
bool read(AudioObjectID object, const AudioObjectPropertyAddress &where, T &value)
{
    UInt32 size = sizeof(T);
    return AudioObjectGetPropertyData(object, &where, 0, nullptr, &size, &value) == noErr;
}

std::vector<AudioObjectID> readList(AudioObjectID object, const AudioObjectPropertyAddress &where)
{
    UInt32 size = 0;
    if (AudioObjectGetPropertyDataSize(object, &where, 0, nullptr, &size) != noErr)
        return {};
    std::vector<AudioObjectID> list(size / sizeof(AudioObjectID));
    if (AudioObjectGetPropertyData(object, &where, 0, nullptr, &size, list.data()) != noErr)
        return {};
    list.resize(size / sizeof(AudioObjectID));
    return list;
}

NSString *readString(AudioObjectID object, AudioObjectPropertySelector selector)
{
    CFStringRef value = nullptr;
    return read(object, address(selector), value) ? (__bridge_transfer NSString *)value : nil;
}

// Everything that forces a rebuild when it changes.
struct Setup {
    std::vector<AudioObjectID> players;
    std::string output;
    double rate = 0.0;
    bool operator==(const Setup &) const = default;
};

Setup currentSetup(NSString *bundleId)
{
    Setup setup;
    NSString *helperPrefix = [bundleId stringByAppendingString:@"."];
    // Some players make their sound in helper processes (com.app.helper).
    for (const AudioObjectID process : readList(kAudioObjectSystemObject,
                                                address(kAudioHardwarePropertyProcessObjectList))) {
        NSString *owner = readString(process, kAudioProcessPropertyBundleID);
        if ([owner isEqualToString:bundleId] || [owner hasPrefix:helperPrefix])
            setup.players.push_back(process);
    }
    std::sort(setup.players.begin(), setup.players.end());
    AudioObjectID device = kAudioObjectUnknown;
    if (read(kAudioObjectSystemObject, address(kAudioHardwarePropertyDefaultOutputDevice), device)) {
        if (NSString *uid = readString(device, kAudioDevicePropertyDeviceUID))
            setup.output = uid.UTF8String;
        read(device, address(kAudioDevicePropertyNominalSampleRate), setup.rate);
    }
    return setup;
}

class SingMode {
public:
    explicit SingMode(NSString *bundleId, double vocals) : m_bundleId(bundleId), m_quiet(bundleId)
    {
        setVocals(vocals);
    }

    void setVocals(double level)
    {
        m_asRecorded.store(std::fabs(level - 1.0) < 0.0005);
        m_filter.setVocals(level);
    }

    // One line from the app.
    void command(const std::string &line)
    {
        char change[16] = {};
        double elapsed = 0.0;
        int on = 0;
        if (std::sscanf(line.c_str(), "mix %d", &on) == 1) {
            queue({Command::Mix, on != 0, {}, 0.0});
        } else if (std::sscanf(line.c_str(), "pause %d", &on) == 1) {
            queue({Command::Pause, on != 0, {}, 0.0});
        } else if (line == "flush") {
            queue({Command::Flush, false, {}, 0.0});
        } else if (std::sscanf(line.c_str(), "next %15s %lf", change, &elapsed) == 2) {
            const AutoMix::Change kind = std::strcmp(change, "blend") == 0 ? AutoMix::Change::Blend
                : std::strcmp(change, "through") == 0 ? AutoMix::Change::Through : AutoMix::Change::Cut;
            queue({Command::Next, false, kind, elapsed});
        } else {
            setVocals(std::atof(line.c_str()));
        }
    }

    // Called on the main queue a couple of times a second.
    void poll()
    {
        const Setup setup = currentSetup(m_bundleId);
        if (setup.players.empty() || setup.output.empty()) {
            teardown();
            m_quiet.restore();
            report("idle", "{\"type\":\"status\",\"state\":\"idle\"}");
            return;
        }
        if (m_proc != nullptr) {
            const std::uint64_t ticks = m_ticks.load(std::memory_order_relaxed);
            m_stalled = ticks == m_lastTicks ? m_stalled + 1 : 0;
            m_lastTicks = ticks;
            if (setup == m_setup && m_stalled < kStalledPolls && !m_broken.load(std::memory_order_relaxed)) {
                if (ticks > 0)
                    m_failures = 0;
                if (m_heard ? !m_quiet.needsUpdate() : !heardSomething()) {
                    // AutoMix moves the sound further behind, and the lyrics with it.
                    if (m_heard && (std::fabs(latency() - m_reportedLatency) > 0.05
                                    || m_mixStage.load() != m_reportedStage || m_takenOver.load() != m_reportedSongs))
                        reportRunning();
                    return;
                }
                m_heard = true;
            }
            if (m_stalled >= kStalledPolls || m_broken.load(std::memory_order_relaxed))
                fail("audio_stalled", noErr);
        }
        teardown();
        if (m_heard) {
            m_quiet.askPermission();
            if (m_quiet.turnDown())
                usleep(kVolumeFadeMicros);
        }
        const char *step = "";
        const OSStatus status = build(setup, step);
        if (status != noErr) {
            teardown();
            fail(step, status);
            return;
        }
        if (!m_heard) {
            report("listening", "{\"type\":\"status\",\"state\":\"listening\"}");
            return;
        }
        reportRunning();
    }

    void quit(int code)
    {
        teardown();
        m_quiet.restore();
        std::exit(code);
    }

    void teardown()
    {
        if (m_proc != nullptr) {
            AudioDeviceStop(m_device, m_proc);
            AudioDeviceDestroyIOProcID(m_device, m_proc);
            m_proc = nullptr;
        }
        if (m_device != kAudioObjectUnknown) {
            AudioHardwareDestroyAggregateDevice(m_device);
            m_device = kAudioObjectUnknown;
        }
        if (m_tap != kAudioObjectUnknown) {
            if (@available(macOS 14.2, *))
                AudioHardwareDestroyProcessTap(m_tap);
            m_tap = kAudioObjectUnknown;
        }
        m_filter.stop();
    }

private:
    struct Command {
        enum Kind { Mix, Pause, Flush, Next } kind;
        bool on;
        AutoMix::Change change;
        double elapsed;
    };

    // Handed to the audio thread, which is the only one to touch AutoMix.
    void queue(const Command &command)
    {
        const std::lock_guard<std::mutex> lock(m_commandLock);
        m_commands.push_back(command);
    }

    void apply()
    {
        const std::unique_lock<std::mutex> lock(m_commandLock, std::try_to_lock);
        if (!lock.owns_lock())
            return;
        for (const Command &c : m_commands) {
            if (c.kind == Command::Mix) {
                if (c.on && !m_mixing)
                    m_mix.start(m_mixRate);
                m_mixing = c.on;
            } else if (c.kind == Command::Pause) {
                m_mix.setPaused(c.on);
            } else if (c.kind == Command::Flush) {
                m_mix.flush();
            } else {
                m_mix.nextSong(c.change, c.elapsed);
                ++m_songs;
            }
        }
        m_commands.clear();
    }

    double latency() const
    {
        return (m_bypassed.load() ? 0.0 : m_filter.latency()) + m_deviceLatency + m_mixDelay.load();
    }

    void reportRunning()
    {
        m_reportedLatency = latency();
        m_reportedStage = m_mixStage.load();
        m_reportedSongs = m_takenOver.load();
        char line[192];
        std::snprintf(line, sizeof(line),
                      "{\"type\":\"status\",\"state\":\"running\",\"latency\":%.4f,\"boost\":%.3f,\"mix\":\"%s\",\"songs\":%d}",
                      m_reportedLatency, double(m_quiet.boost()), m_reportedStage ? "mixing" : "", m_reportedSongs);
        report("", line);
    }

    // While listening: has any sound arrived yet?
    bool heardSomething()
    {
        if (m_sound.load(std::memory_order_relaxed))
            return true;
        bool playing = false;
        for (const AudioObjectID player : m_setup.players) {
            UInt32 running = 0;
            playing = playing || (read(player, address(kAudioProcessPropertyIsRunningOutput), running) && running);
        }
        m_unheard = playing ? m_unheard + 1 : 0;
        if (m_unheard >= kUnheardPolls) {
            m_unheard = 0;
            report("unheard", "{\"type\":\"status\",\"state\":\"unheard\"}");
            // A permission granted in the meantime only reaches a new tap.
            m_setup = {};
        }
        return false;
    }

    void report(const std::string &state, const char *line)
    {
        // Listening again after "unheard" is not news.
        if (!state.empty() && (state == m_reported || (state == "listening" && m_reported == "unheard")))
            return;
        m_reported = state;
        std::puts(line);
    }

    void fail(const char *detail, OSStatus code)
    {
        char line[192];
        std::snprintf(line, sizeof(line), "{\"type\":\"status\",\"state\":\"error\",\"detail\":\"%s\",\"code\":%d}",
                      detail, int(code));
        report("", line);
        if (++m_failures >= kMaxFailures) {
            quit(1);
        }
    }

    OSStatus build(const Setup &setup, const char *&step)
    {
        if (@available(macOS 14.2, *)) {
            step = "filter";
            OSStatus status = m_filter.start(setup.rate, kMaxFrames);
            if (status != noErr)
                return status;

            step = "tap";
            NSMutableArray<NSNumber *> *players = [NSMutableArray array];
            for (const AudioObjectID player : setup.players)
                [players addObject:@(player)];
            CATapDescription *tap = [[CATapDescription alloc] initStereoMixdownOfProcesses:players];
            tap.name = @"yourLyricsSingMode";
            // The player goes quiet only while this helper is actually reading it.
            tap.muteBehavior = m_heard ? CATapMutedWhenTapped : CATapUnmuted;
            tap.privateTap = YES;
            status = AudioHardwareCreateProcessTap(tap, &m_tap);
            if (status != noErr)
                return status;

            step = "device";
            NSString *output = @(setup.output.c_str());
            NSDictionary *description = @{
                @kAudioAggregateDeviceNameKey : @"yourLyrics Sing Mode",
                @kAudioAggregateDeviceUIDKey :
                    [NSString stringWithFormat:@"com.yourlyrics.sing.%d.%d", getpid(), ++m_builds],
                @kAudioAggregateDeviceMainSubDeviceKey : output,
                @kAudioAggregateDeviceSubDeviceListKey : @[ @{@kAudioSubDeviceUIDKey : output} ],
                @kAudioAggregateDeviceTapListKey : @[ @{
                    @kAudioSubTapUIDKey : tap.UUID.UUIDString,
                    @kAudioSubTapDriftCompensationKey : @YES,
                } ],
                @kAudioAggregateDeviceIsPrivateKey : @YES,
                @kAudioAggregateDeviceIsStackedKey : @NO,
            };
            status = AudioHardwareCreateAggregateDevice((__bridge CFDictionaryRef)description, &m_device);
            if (status != noErr)
                return status;

            const UInt32 frames = kBufferFrames;
            const auto bufferSize = address(kAudioDevicePropertyBufferFrameSize);
            AudioObjectSetPropertyData(m_device, &bufferSize, 0, nullptr, sizeof(frames), &frames);
            UInt32 actual = kBufferFrames;
            read(m_device, bufferSize, actual);
            m_deviceLatency = 2.0 * actual / setup.rate;
            // What AutoMix holds survives a rebuild, as long as it still fits.
            if (setup.rate != m_mixRate) {
                m_mixRate = setup.rate;
                m_mix.start(setup.rate);
            }

            step = "callback";
            AudioDeviceIOProcID proc = nullptr;
            status = AudioDeviceCreateIOProcID(m_device, &SingMode::render, this, &proc);
            if (status != noErr)
                return status;
            m_proc = proc;
            readOnlyTheTap();

            m_ticks = 0;
            m_lastTicks = 0;
            m_stalled = 0;
            m_broken = false;
            m_sound = false;
            m_silent = !m_heard;
            m_gain = 0.0f;
            m_boost = m_boostNow = m_quiet.boost();
            m_loudestQuiet = m_quiet.loudestQuiet();
            m_loudFrames = 0;
            m_setup = setup;
            step = "start";
            return AudioDeviceStart(m_device, m_proc);
        }
        step = "needs_macos_14_2";
        return kAudioHardwareUnsupportedOperationError;
    }

    // A headset's own microphone would come along as an input. Leave it switched off.
    void readOnlyTheTap()
    {
        const auto where = address(kAudioDevicePropertyIOProcStreamUsage, kAudioObjectPropertyScopeInput);
        UInt32 size = 0;
        if (AudioObjectGetPropertyDataSize(m_device, &where, 0, nullptr, &size) != noErr
            || size < sizeof(AudioHardwareIOProcStreamUsage))
            return;
        std::vector<std::uint8_t> storage(size);
        auto *usage = reinterpret_cast<AudioHardwareIOProcStreamUsage *>(storage.data());
        usage->mIOProc = reinterpret_cast<void *>(m_proc);
        if (AudioObjectGetPropertyData(m_device, &where, 0, nullptr, &size, usage) != noErr)
            return;
        for (UInt32 i = 0; i < usage->mNumberStreams; ++i)
            usage->mStreamIsOn[i] = i + 1 == usage->mNumberStreams;
        AudioObjectSetPropertyData(m_device, &where, 0, nullptr, size, usage);
    }

    static OSStatus render(AudioObjectID, const AudioTimeStamp *, const AudioBufferList *input,
                           const AudioTimeStamp *, AudioBufferList *output, const AudioTimeStamp *, void *self)
    {
        static_cast<SingMode *>(self)->renderBlock(input, output);
        return noErr;
    }

    void renderBlock(const AudioBufferList *input, AudioBufferList *output)
    {
        m_ticks.fetch_add(1, std::memory_order_relaxed);
        for (UInt32 b = 0; b < output->mNumberBuffers; ++b) {
            if (output->mBuffers[b].mData != nullptr)
                std::memset(output->mBuffers[b].mData, 0, output->mBuffers[b].mDataByteSize);
        }
        if (input->mNumberBuffers == 0 || output->mNumberBuffers == 0)
            return;

        // The tap's stream comes after any streams of the output device.
        const AudioBuffer &last = input->mBuffers[input->mNumberBuffers - 1];
        const UInt32 channels = std::max<UInt32>(1, last.mNumberChannels);
        const UInt32 frames = last.mDataByteSize / (channels * sizeof(float));
        const auto *samples = static_cast<const float *>(last.mData);
        if (samples == nullptr || frames == 0)
            return;
        if (frames > kMaxFrames) {
            m_broken.store(true, std::memory_order_relaxed);
            return;
        }
        if (m_silent) {
            // The player is still audible itself, so only listen.
            for (UInt32 i = 0; i < frames * channels; ++i) {
                if (samples[i] != 0.0f) {
                    m_sound.store(true, std::memory_order_relaxed);
                    break;
                }
            }
            return;
        }
        // The player's slider was moved up: play it as it is until poll() has caught up.
        if (m_boost > 1.0f) {
            float peak = 0.0f;
            for (UInt32 i = 0; i < frames * channels; ++i)
                peak = std::max(peak, std::fabs(samples[i]));
            if (peak > m_loudestQuiet)
                m_loudFrames = kLoudHoldFrames;
            else
                m_loudFrames -= std::min(m_loudFrames, frames);
        }
        const float boost = m_loudFrames > 0 ? 1.0f : m_boost;
        m_boostNow = std::min(m_boostNow, boost);
        const float step = (boost - m_boostNow) / float(frames);
        apply();
        // With only AutoMix on there is no singer to take out.
        const bool bypass = m_mixing && m_asRecorded.load();
        m_bypassed.store(bypass);
        for (UInt32 i = 0; i < frames; ++i) {
            m_boostNow += step;
            m_block[i * 2] = samples[i * channels] * m_boostNow;
            m_block[i * 2 + 1] = samples[i * channels + (channels > 1 ? 1 : 0)] * m_boostNow;
        }
        m_boostNow = boost;
        if (!bypass) {
            for (UInt32 i = 0; i < frames; ++i) {
                m_filter.input(0)[i] = m_block[i * 2];
                m_filter.input(1)[i] = m_block[i * 2 + 1];
            }
            if (!m_filter.process(frames)) {
                m_broken.store(true, std::memory_order_relaxed);
                return;
            }
            for (UInt32 i = 0; i < frames; ++i) {
                m_block[i * 2] = m_filter.output(0)[i];
                m_block[i * 2 + 1] = m_filter.output(1)[i];
            }
        }
        const float *sound = m_block;
        if (m_mixing) {
            m_mix.process(m_block, m_mixed, frames);
            sound = m_mixed;
        }
        m_mixDelay.store(m_mixing ? m_mix.songDelay() : 0.0);
        // How many of the app's song changes can be heard by now.
        if (!m_mixing || !m_mix.songPending())
            m_takenOver.store(m_songs);
        m_mixStage.store(m_mixing && m_mix.blending() ? 1 : 0);

        // Front left and right, whether they share a buffer or not.
        int channel = 0;
        for (UInt32 b = 0; b < output->mNumberBuffers && channel < 2; ++b) {
            AudioBuffer &buffer = output->mBuffers[b];
            const UInt32 width = std::max<UInt32>(1, buffer.mNumberChannels);
            auto *out = static_cast<float *>(buffer.mData);
            const UInt32 count = std::min(frames, UInt32(buffer.mDataByteSize / (width * sizeof(float))));
            for (UInt32 c = 0; c < width && channel < 2; ++c, ++channel) {
                float gain = m_gain;
                for (UInt32 i = 0; out != nullptr && i < count; ++i) {
                    gain = std::min(1.0f, gain + kFadeStep);
                    out[i * width + c] = sound[i * 2 + channel] * gain;
                }
            }
        }
        m_gain = std::min(1.0f, m_gain + kFadeStep * float(frames));
    }

    NSString *m_bundleId;
    QuietPlayer m_quiet;
    VocalFilter m_filter;
    AutoMix m_mix; // the audio thread's, like the next four
    bool m_mixing = false;
    double m_mixRate = 0.0;
    float m_block[kMaxFrames * 2] = {};
    float m_mixed[kMaxFrames * 2] = {};
    std::mutex m_commandLock;
    std::vector<Command> m_commands;
    std::atomic<bool> m_asRecorded{false};
    std::atomic<bool> m_bypassed{false};
    std::atomic<double> m_mixDelay{0.0};
    double m_reportedLatency = 0.0;
    std::atomic<int> m_mixStage{0};
    int m_reportedStage = 0;
    int m_songs = 0; // the audio thread's
    std::atomic<int> m_takenOver{0};
    int m_reportedSongs = 0;
    Setup m_setup;
    AudioObjectID m_tap = kAudioObjectUnknown;
    AudioObjectID m_device = kAudioObjectUnknown;
    AudioDeviceIOProcID m_proc = nullptr;
    double m_deviceLatency = 0.0;
    float m_gain = 0.0f;
    float m_boost = 1.0f; // these four only change while the callback is stopped, or in it
    float m_boostNow = 1.0f;
    float m_loudestQuiet = 1.0f;
    UInt32 m_loudFrames = 0;
    std::atomic<std::uint64_t> m_ticks{0};
    std::atomic<bool> m_broken{false};
    std::atomic<bool> m_sound{false};
    bool m_silent = false; // set only while the callback is stopped
    bool m_heard = false;  // sound has arrived, so the permission is there
    int m_unheard = 0;
    std::uint64_t m_lastTicks = 0;
    int m_stalled = 0;
    int m_failures = 0;
    int m_builds = 0;
    std::string m_reported;
};

} // namespace

int main(int argc, const char *argv[])
{
    @autoreleasepool {
        if (argc < 2 || argv[1][0] == '\0') {
            std::fprintf(stderr, "usage: %s <bundle-id> [vocals]\n", argv[0]);
            return 2;
        }
        if (std::strcmp(argv[1], "--restore") == 0) {
            QuietPlayer::restoreLeftovers();
            return 0;
        }
        setvbuf(stdout, nullptr, _IOLBF, 0);
        std::signal(SIGPIPE, SIG_IGN);
        static SingMode sing(@(argv[1]), argc > 2 ? std::atof(argv[2]) : 0.0);
        const auto quit = ^{
            sing.quit(0);
        };

        static std::string pending;
        dispatch_source_t commands = dispatch_source_create(
            DISPATCH_SOURCE_TYPE_READ, STDIN_FILENO, 0, dispatch_get_main_queue());
        dispatch_source_set_event_handler(commands, ^{
            char chunk[256];
            const ssize_t count = ::read(STDIN_FILENO, chunk, sizeof(chunk));
            if (count <= 0) {
                quit();
                return;
            }
            pending.append(chunk, std::size_t(count));
            for (std::size_t end; (end = pending.find('\n')) != std::string::npos; pending.erase(0, end + 1))
                sing.command(pending.substr(0, end));
        });
        dispatch_resume(commands);

        static dispatch_source_t signals[2];
        const int caught[2] = {SIGTERM, SIGINT};
        for (int i = 0; i < 2; ++i) {
            std::signal(caught[i], SIG_IGN);
            signals[i] = dispatch_source_create(DISPATCH_SOURCE_TYPE_SIGNAL, uintptr_t(caught[i]), 0,
                                                dispatch_get_main_queue());
            dispatch_source_set_event_handler(signals[i], quit);
            dispatch_resume(signals[i]);
        }

        dispatch_source_t timer = dispatch_source_create(DISPATCH_SOURCE_TYPE_TIMER, 0, 0,
                                                         dispatch_get_main_queue());
        dispatch_source_set_timer(timer, DISPATCH_TIME_NOW, uint64_t(kPollSeconds * NSEC_PER_SEC),
                                  uint64_t(0.1 * NSEC_PER_SEC));
        dispatch_source_set_event_handler(timer, ^{
            @autoreleasepool {
                sing.poll();
            }
        });
        dispatch_resume(timer);
        dispatch_main();
    }
}
