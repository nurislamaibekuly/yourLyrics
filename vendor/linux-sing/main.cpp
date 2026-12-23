// Sing mode for Linux: yourLyricsSing <mpris name> [vocals 0..2]
//
// Moves the player into a hidden output, turns the singer down in what arrives there and
// plays the result where the player was playing before. Uses the PulseAudio client API,
// which PipeWire speaks too.
//
// New vocal levels arrive as lines on stdin; the end of stdin means quit. `--restore`
// removes hidden outputs left behind by a helper that was killed.

#include "../sing-mode/keeping_up.h"
#include "../sing-mode/spleeter_model.h"

#include <pulse/pulseaudio.h>

#include <sys/resource.h>
#include <unistd.h>

#include <algorithm>
#include <atomic>
#include <chrono>
#include <csignal>
#include <cstdint>
#include <cstdio>
#include <cstdlib>
#include <functional>
#include <iostream>
#include <map>
#include <mutex>
#include <string>
#include <thread>
#include <vector>

namespace {

using Clock = std::chrono::steady_clock;

constexpr int kRate = SpleeterStream::kRate;
constexpr int kStep = SpleeterStream::kStep;
constexpr int kMaxCushion = kRate * 3 / 10;
constexpr std::size_t kFrameBytes = 2 * sizeof(float);
const std::string kSinkPrefix = "yourlyrics_sing_";

std::atomic<bool> g_quit{false};
std::atomic<double> g_vocals{0.2};

void onSignal(int) { g_quit = true; }

void report(const char *state) { std::printf("{\"type\":\"status\",\"state\":\"%s\"}\n", state); }

constexpr const char *kTooSlow = "too_slow";

struct Failure {
    const char *step;
    int code;
};

std::string lower(std::string text)
{
    std::transform(text.begin(), text.end(), text.begin(), [](unsigned char c) { return char(std::tolower(c)); });
    return text;
}

struct Input {
    uint32_t index = PA_INVALID_INDEX;
    uint32_t sink = PA_INVALID_INDEX;
    bool corked = false;
    std::string pid, binary, name, id;
};

// The connection to the sound server. Its callbacks run on their own thread.
class Server {
public:
    Server()
    {
        m_loop = pa_threaded_mainloop_new();
        m_context = pa_context_new(pa_threaded_mainloop_get_api(m_loop), "yourLyrics Sing mode");
        pa_context_set_state_callback(m_context, [](pa_context *, void *self) {
            pa_threaded_mainloop_signal(static_cast<Server *>(self)->m_loop, 0);
        }, this);
        pa_threaded_mainloop_start(m_loop);
        Lock lock(*this);
        if (pa_context_connect(m_context, nullptr, PA_CONTEXT_NOAUTOSPAWN, nullptr) < 0)
            throw Failure{"connect", pa_context_errno(m_context)};
        for (;;) {
            const pa_context_state_t state = pa_context_get_state(m_context);
            if (state == PA_CONTEXT_READY)
                break;
            if (!PA_CONTEXT_IS_GOOD(state))
                throw Failure{"connect", pa_context_errno(m_context)};
            pa_threaded_mainloop_wait(m_loop);
        }
    }

    struct Lock {
        explicit Lock(Server &server) : loop(server.m_loop) { pa_threaded_mainloop_lock(loop); }
        ~Lock() { pa_threaded_mainloop_unlock(loop); }
        Lock(const Lock &) = delete;
        pa_threaded_mainloop *loop;
    };

    pa_context *context() const { return m_context; }
    pa_threaded_mainloop *loop() const { return m_loop; }
    bool alive() { Lock lock(*this); return PA_CONTEXT_IS_GOOD(pa_context_get_state(m_context)); }

    std::vector<Input> inputs()
    {
        std::vector<Input> found;
        m_onInput = [&](const pa_sink_input_info &info) {
            const auto text = [&](const char *key) {
                const char *value = pa_proplist_gets(info.proplist, key);
                return lower(value ? value : "");
            };
            std::string id = text("application.id");
            if (id.empty())
                id = text("pipewire.access.portal.app_id"); // Flatpak
            found.push_back({info.index, info.sink, info.corked != 0, text("application.process.id"),
                             text("application.process.binary"), text("application.name"), id});
        };
        Lock lock(*this);
        finish(pa_context_get_sink_input_info_list(m_context, [](pa_context *, const pa_sink_input_info *info,
                                                                int end, void *self) {
            auto *server = static_cast<Server *>(self);
            if (end == 0)
                server->m_onInput(*info);
            else
                pa_threaded_mainloop_signal(server->m_loop, 0);
        }, this));
        return found;
    }

    std::map<uint32_t, std::string> sinks()
    {
        std::map<uint32_t, std::string> found;
        m_onSink = [&](const pa_sink_info &info) { found[info.index] = info.name; };
        Lock lock(*this);
        finish(pa_context_get_sink_info_list(m_context, [](pa_context *, const pa_sink_info *info, int end, void *self) {
            auto *server = static_cast<Server *>(self);
            if (end == 0)
                server->m_onSink(*info);
            else
                pa_threaded_mainloop_signal(server->m_loop, 0);
        }, this));
        return found;
    }

    std::string defaultSink()
    {
        Lock lock(*this);
        m_text.clear();
        finish(pa_context_get_server_info(m_context, [](pa_context *, const pa_server_info *info, void *self) {
            auto *server = static_cast<Server *>(self);
            if (info && info->default_sink_name)
                server->m_text = info->default_sink_name;
            pa_threaded_mainloop_signal(server->m_loop, 0);
        }, this));
        return m_text;
    }

    // Our hidden outputs as {module, sink name}.
    std::vector<std::pair<uint32_t, std::string>> hiddenSinks()
    {
        std::vector<std::pair<uint32_t, std::string>> found;
        m_onModule = [&](const pa_module_info &info) {
            const std::string argument = info.argument ? info.argument : "";
            const std::size_t at = argument.find("sink_name=" + kSinkPrefix);
            if (at == std::string::npos)
                return;
            const std::size_t from = at + std::string("sink_name=").size();
            found.emplace_back(info.index, argument.substr(from, argument.find(' ', from) - from));
        };
        Lock lock(*this);
        finish(pa_context_get_module_info_list(m_context, [](pa_context *, const pa_module_info *info, int end, void *self) {
            auto *server = static_cast<Server *>(self);
            if (end == 0)
                server->m_onModule(*info);
            else
                pa_threaded_mainloop_signal(server->m_loop, 0);
        }, this));
        return found;
    }

    uint32_t load(const std::string &module, const std::string &arguments)
    {
        Lock lock(*this);
        m_index = PA_INVALID_INDEX;
        finish(pa_context_load_module(m_context, module.c_str(), arguments.c_str(),
                                      [](pa_context *, uint32_t index, void *self) {
            auto *server = static_cast<Server *>(self);
            server->m_index = index;
            pa_threaded_mainloop_signal(server->m_loop, 0);
        }, this));
        return m_index;
    }

    void unload(uint32_t module)
    {
        Lock lock(*this);
        finish(pa_context_unload_module(m_context, module, done, this));
    }

    bool move(uint32_t input, const std::string &sink)
    {
        Lock lock(*this);
        m_ok = false;
        finish(pa_context_move_sink_input_by_name(m_context, input, sink.c_str(), done, this));
        return m_ok;
    }

private:
    static void done(pa_context *, int success, void *self)
    {
        auto *server = static_cast<Server *>(self);
        server->m_ok = success != 0;
        pa_threaded_mainloop_signal(server->m_loop, 0);
    }

    // Waits for an answer; the lock must be held.
    void finish(pa_operation *operation)
    {
        if (!operation)
            return;
        while (pa_operation_get_state(operation) == PA_OPERATION_RUNNING
               && PA_CONTEXT_IS_GOOD(pa_context_get_state(m_context)))
            pa_threaded_mainloop_wait(m_loop);
        pa_operation_unref(operation);
    }

    pa_threaded_mainloop *m_loop = nullptr;
    pa_context *m_context = nullptr;
    std::function<void(const pa_sink_input_info &)> m_onInput;
    std::function<void(const pa_sink_info &)> m_onSink;
    std::function<void(const pa_module_info &)> m_onModule;
    std::string m_text;
    uint32_t m_index = PA_INVALID_INDEX;
    bool m_ok = false;
};

// Puts everything playing into a hidden output back on the normal one and removes it.
void removeHidden(Server &server, uint32_t module, const std::string &name, const std::string &backTo)
{
    const auto sinks = server.sinks();
    for (const Input &input : server.inputs()) {
        const auto sink = sinks.find(input.sink);
        if (sink != sinks.end() && sink->second == name && !backTo.empty())
            server.move(input.index, backTo);
    }
    server.unload(module);
}

void restoreLeftovers(Server &server)
{
    for (const auto &[module, name] : server.hiddenSinks()) {
        const int pid = std::atoi(name.c_str() + kSinkPrefix.size());
        if (pid > 0 && kill(pid, 0) == 0)
            continue; // still in use
        const std::string normal = server.defaultSink();
        removeHidden(server, module, name, normal == name ? std::string() : normal);
    }
}

// The player's streams. MPRIS names look like "spotify", "firefox.instance_1_84" or
// "org.gnome.Music"; browsers can have several streams, which all belong to the song.
std::vector<Input> playerStreams(const std::vector<Input> &inputs, const std::string &source)
{
    std::vector<std::string> words;
    for (std::size_t at = 0; at < source.size();) {
        const std::size_t end = std::min(source.find('.', at), source.size());
        const std::string word = source.substr(at, end - at);
        at = end + 1;
        if (word.size() > 2 && word.rfind("instance", 0) != 0 && word != "org" && word != "com" && word != "net")
            words.push_back(word);
    }
    const std::string self = std::to_string(getpid());
    std::vector<Input> named, playing;
    for (const Input &input : inputs) {
        if (input.pid == self || input.binary.rfind("yourlyrics", 0) == 0 || input.name.rfind("yourlyrics", 0) == 0)
            continue;
        const bool match = std::any_of(words.begin(), words.end(), [&](const std::string &word) {
            return input.binary.find(word) != std::string::npos || input.name.find(word) != std::string::npos
                || input.id.find(word) != std::string::npos
                || (input.binary.size() > 2 && word.find(input.binary) != std::string::npos);
        });
        if (match)
            named.push_back(input);
        else if (!input.corked)
            playing.push_back(input);
    }
    if (!named.empty())
        return named;
    // Nothing goes by that name: only safe to guess when a single app is playing.
    if (playing.size() == 1)
        return playing;
    return {};
}

class Stream {
public:
    Stream(Server &server, const char *name) : m_server(server)
    {
        const pa_sample_spec format = {PA_SAMPLE_FLOAT32LE, kRate, 2};
        Server::Lock lock(server);
        m_stream = pa_stream_new(server.context(), name, &format, nullptr);
        if (!m_stream)
            throw Failure{"stream", pa_context_errno(server.context())};
        pa_stream_set_state_callback(m_stream, [](pa_stream *, void *loop) {
            pa_threaded_mainloop_signal(static_cast<pa_threaded_mainloop *>(loop), 0);
        }, server.loop());
    }
    ~Stream()
    {
        Server::Lock lock(m_server);
        pa_stream_set_state_callback(m_stream, nullptr, nullptr);
        pa_stream_set_read_callback(m_stream, nullptr, nullptr);
        pa_stream_disconnect(m_stream);
        pa_stream_unref(m_stream);
    }
    Stream(const Stream &) = delete;

    pa_stream *get() const { return m_stream; }

    // The lock must be held.
    void waitReady(const char *step)
    {
        for (;;) {
            const pa_stream_state_t state = pa_stream_get_state(m_stream);
            if (state == PA_STREAM_READY)
                return;
            if (!PA_STREAM_IS_GOOD(state))
                throw Failure{step, pa_context_errno(m_server.context())};
            pa_threaded_mainloop_wait(m_server.loop());
        }
    }
    bool ready() const { return pa_stream_get_state(m_stream) == PA_STREAM_READY; }

private:
    Server &m_server;
    pa_stream *m_stream = nullptr;
};

// Everything that reaches the hidden output, collected on the server's thread.
class Collector {
public:
    Collector(Server &server, const std::string &sink) : m_server(server), m_stream(server, "Song")
    {
        pa_buffer_attr buffer;
        buffer.maxlength = uint32_t(-1);
        buffer.tlength = buffer.prebuf = buffer.minreq = uint32_t(-1);
        buffer.fragsize = uint32_t(kRate / 50 * kFrameBytes);
        Server::Lock lock(server);
        pa_stream_set_read_callback(m_stream.get(), [](pa_stream *, std::size_t, void *self) {
            static_cast<Collector *>(self)->read();
        }, this);
        if (pa_stream_connect_record(m_stream.get(), (sink + ".monitor").c_str(), &buffer,
                                     pa_stream_flags_t(PA_STREAM_ADJUST_LATENCY | PA_STREAM_DONT_MOVE)) < 0)
            throw Failure{"capture", pa_context_errno(server.context())};
        m_stream.waitReady("capture");
    }

    bool lost() { Server::Lock lock(m_server); return !m_stream.ready(); }

    // Whether the last take() had to leave something out.
    bool skipped() const { return m_skipped; }
    bool take(std::vector<float> (&block)[2])
    {
        const std::lock_guard lock(m_mutex);
        if (int(m_pending[0].size()) < kStep)
            return false;
        // Hopelessly behind (the PC was asleep or busy): skip to the present.
        const std::size_t extra = m_pending[0].size() > std::size_t(kRate) ? m_pending[0].size() - kStep : 0;
        m_skipped = extra > 0;
        for (int c = 0; c < 2; ++c) {
            const auto from = m_pending[c].begin() + std::ptrdiff_t(extra);
            std::copy_n(from, kStep, block[c].begin());
            m_pending[c].erase(m_pending[c].begin(), from + kStep);
        }
        return true;
    }

private:
    void read()
    {
        const void *data = nullptr;
        std::size_t bytes = 0;
        while (pa_stream_readable_size(m_stream.get()) > 0) {
            if (pa_stream_peek(m_stream.get(), &data, &bytes) < 0 || bytes == 0)
                return;
            const auto *samples = static_cast<const float *>(data);
            {
                const std::lock_guard lock(m_mutex);
                for (std::size_t i = 0; i < bytes / kFrameBytes; ++i)
                    for (int c = 0; c < 2; ++c)
                        m_pending[c].push_back(samples ? samples[i * 2 + c] : 0.0f); // null: a hole
            }
            pa_stream_drop(m_stream.get());
        }
    }

    Server &m_server;
    std::mutex m_mutex;
    std::vector<float> m_pending[2];
    bool m_skipped = false;
    Stream m_stream; // last: stops the callbacks before the rest goes away
};

class Speakers {
public:
    Speakers(Server &server, const std::string &sink) : m_server(server), m_stream(server, "Song without vocals")
    {
        pa_buffer_attr buffer;
        buffer.maxlength = uint32_t(kRate * kFrameBytes);
        buffer.tlength = uint32_t(kRate * 6 / 10 * kFrameBytes);
        buffer.prebuf = 0;
        buffer.minreq = buffer.fragsize = uint32_t(-1);
        Server::Lock lock(server);
        // No name follows the default output when that changes.
        if (pa_stream_connect_playback(m_stream.get(), sink.empty() ? nullptr : sink.c_str(), &buffer,
                                       PA_STREAM_NOFLAGS, nullptr, nullptr) < 0)
            throw Failure{"playback", pa_context_errno(server.context())};
        m_stream.waitReady("playback");
        m_target = pa_stream_get_buffer_attr(m_stream.get())->tlength;
    }

    // Frames waiting to be played.
    int queued()
    {
        Server::Lock lock(m_server);
        if (!m_stream.ready())
            throw Failure{"playback_lost", pa_context_errno(m_server.context())};
        const std::size_t room = pa_stream_writable_size(m_stream.get());
        return room >= m_target ? 0 : int((m_target - room) / kFrameBytes);
    }

    // `afresh` when nothing was queued: the server has then played on past the end of the
    // last sound, and anything simply added there would already be too late to hear.
    void play(const std::vector<float> &samples, bool afresh)
    {
        Server::Lock lock(m_server);
        pa_stream_write(m_stream.get(), samples.data(), samples.size() * sizeof(float), nullptr, 0,
                        afresh ? PA_SEEK_RELATIVE_ON_READ : PA_SEEK_RELATIVE);
    }

private:
    Server &m_server;
    Stream m_stream;
    std::size_t m_target = 0;
};

// The hidden output, and the player's streams while they are in it.
class Hideout {
public:
    explicit Hideout(Server &server) : m_server(server), m_name(kSinkPrefix + std::to_string(getpid()))
    {
        m_module = server.load("module-null-sink", "sink_name=" + m_name + " rate=44100 channels=2 "
            "sink_properties=device.description=yourLyrics-Sing-mode");
        if (m_module == PA_INVALID_INDEX)
            throw Failure{"hidden_output", pa_context_errno(server.context())};
    }
    ~Hideout() { removeHidden(m_server, m_module, m_name, m_home); }
    Hideout(const Hideout &) = delete;

    const std::string &name() const { return m_name; }
    void setHome(const std::string &sink) { m_home = sink; }

    // Brings in streams that are not here yet. False if the player has none left.
    bool gather(const std::string &source)
    {
        const auto sinks = m_server.sinks();
        const std::vector<Input> streams = playerStreams(m_server.inputs(), source);
        for (const Input &stream : streams) {
            const auto sink = sinks.find(stream.sink);
            if (sink != sinks.end() && sink->second == m_name)
                continue;
            if (!m_server.move(stream.index, m_name))
                throw Failure{"move_player", pa_context_errno(m_server.context())};
        }
        return !streams.empty();
    }

private:
    Server &m_server;
    std::string m_name;
    std::string m_home;
    uint32_t m_module = PA_INVALID_INDEX;
};

// With YOURLYRICS_SING_TIMING set, says how long the steps take (one is due every 93 ms).
struct Timing {
    const bool wanted = std::getenv("YOURLYRICS_SING_TIMING") != nullptr;
    int count = 0;
    double sum = 0.0, worst = 0.0;
    void add(double ms)
    {
        if (!wanted)
            return;
        sum += ms;
        worst = std::max(worst, ms);
        if (++count == 40) {
            std::fprintf(stderr, "[sing-mode] step: average %.0f ms, worst %.0f ms\n", sum / count, worst);
            count = 0;
            sum = worst = 0.0;
        }
    }
};

// Runs until the player's last stream is gone.
void sing(Server &server, const SpleeterStream::Model &model, const std::string &source, const std::string &home,
          int &cushion)
{
    auto stream = std::make_unique<SpleeterStream>(model);
    Hideout hideout(server);
    const std::string normal = server.defaultSink();
    hideout.setHome(home.empty() ? normal : home);
    Speakers speakers(server, home == normal ? std::string() : home);
    Collector collector(server, hideout.name());
    if (!hideout.gather(source))
        return;

    const auto announce = [&] {
        std::printf("{\"type\":\"status\",\"state\":\"running\",\"latency\":%.4f}\n",
                    double(SpleeterStream::kDelay + cushion) / kRate);
    };
    announce();

    std::vector<float> block[2] = {std::vector<float>(kStep), std::vector<float>(kStep)};
    std::vector<float> ready[2] = {std::vector<float>(kStep), std::vector<float>(kStep)};
    auto lastCheck = Clock::now();
    auto lastSound = Clock::time_point{};
    int silentSteps = 0;
    Timing timing;
    KeepingUp keepingUp;
    while (!g_quit) {
        if (collector.lost())
            throw Failure{"capture_lost", 0};
        const bool worked = collector.take(block);
        if (worked && collector.skipped() && !keepingUp.skipped())
            throw Failure{kTooSlow, 0};
        if (worked) {
            const auto silent = [](const std::vector<float> &channel) {
                return std::all_of(channel.begin(), channel.end(), [](float v) { return v == 0.0f; });
            };
            silentSteps = silent(block[0]) && silent(block[1]) ? silentSteps + 1 : 0;
        }
        // A paused player keeps sending silence. Once it fills the whole window there is nothing to work out.
        if (worked && silentSteps <= SpleeterStream::kFrames / 4 + 4) {
            stream->setVocals(g_vocals);
            const float *const in[2] = {block[0].data(), block[1].data()};
            float *const out[2] = {ready[0].data(), ready[1].data()};
            const auto began = Clock::now();
            if (!stream->process(in, out))
                throw Failure{"model", 0};
            timing.add(std::chrono::duration<double, std::milli>(Clock::now() - began).count());

            int lead = 0;
            const int queued = speakers.queued();
            if (queued == 0) {
                // Ran dry: after a pause that is normal, mid-song this PC needs more slack.
                if (Clock::now() - lastSound < std::chrono::milliseconds(400)) {
                    if (cushion < kMaxCushion) {
                        cushion = std::min(kMaxCushion, cushion + kRate / 25);
                        announce();
                    } else if (!keepingUp.ranDry()) {
                        throw Failure{kTooSlow, 0};
                    }
                }
                lead = cushion;
            }
            std::vector<float> samples(std::size_t(lead + kStep) * 2, 0.0f);
            for (int i = 0; i < kStep; ++i) {
                samples[std::size_t(lead + i) * 2] = ready[0][i];
                samples[std::size_t(lead + i) * 2 + 1] = ready[1][i];
            }
            speakers.play(samples, queued == 0);
            lastSound = Clock::now();
        }

        if (Clock::now() - lastCheck >= std::chrono::milliseconds(200)) {
            lastCheck = Clock::now();
            if (!hideout.gather(source))
                return;
        }
        if (!worked)
            std::this_thread::sleep_for(std::chrono::milliseconds(3));
    }
}

} // namespace

int main(int argc, char **argv)
{
    setvbuf(stdout, nullptr, _IONBF, 0);
    if (argc < 2)
        return 2;
    std::signal(SIGTERM, onSignal);
    std::signal(SIGINT, onSignal);
    std::signal(SIGHUP, onSignal);
    std::signal(SIGPIPE, SIG_IGN);
    try {
        auto server = std::make_unique<Server>();
        restoreLeftovers(*server);
        if (std::string(argv[1]) == "--restore")
            _exit(0);
        const std::string source = lower(argv[1]);
        if (argc > 2)
            g_vocals = std::atof(argv[2]);
        std::thread([] {
            for (std::string line; std::getline(std::cin, line);)
                g_vocals = std::atof(line.c_str());
            g_quit = true;
        }).detach();

        // Drawing a busy window must not starve the sound. Often not allowed, then it stays as it is.
        (void)setpriority(PRIO_PROCESS, 0, -5);
        if (argc < 4)
            throw Failure{"model", 0};
        const SpleeterStream::Model model = loadSpleeter(argv[3]);
        ignoreTinyNumbers();
        int cushion = kRate * 7 / 100;
        int failures = 0;
        bool idle = false;
        while (!g_quit) {
            try {
                if (!server->alive())
                    server = std::make_unique<Server>();
                const std::vector<Input> streams = playerStreams(server->inputs(), source);
                if (streams.empty()) {
                    if (!idle)
                        report("idle");
                    idle = true;
                    std::this_thread::sleep_for(std::chrono::milliseconds(300));
                    continue;
                }
                idle = false;
                const auto sinks = server->sinks();
                const auto home = sinks.find(streams.front().sink);
                const auto began = Clock::now();
                sing(*server, model, source, home == sinks.end() ? std::string() : home->second, cushion);
                failures = 0;
                if (Clock::now() - began < std::chrono::milliseconds(300))
                    std::this_thread::sleep_for(std::chrono::milliseconds(200));
            } catch (const Failure &failure) {
                std::printf("{\"type\":\"status\",\"state\":\"error\",\"detail\":\"%s\",\"code\":%d}\n",
                            failure.step, failure.code);
                if (failure.step == kTooSlow || ++failures >= 3)
                    _exit(1);
                std::this_thread::sleep_for(std::chrono::milliseconds(300));
            }
        }
    } catch (const Ort::Exception &error) {
        std::fprintf(stderr, "[sing-mode] %s\n", error.what());
        std::printf("{\"type\":\"status\",\"state\":\"error\",\"detail\":\"model\",\"code\":0}\n");
        _exit(1);
    } catch (const Failure &failure) {
        std::printf("{\"type\":\"status\",\"state\":\"error\",\"detail\":\"%s\",\"code\":%d}\n", failure.step, failure.code);
        _exit(1);
    }
    // The input thread may still be waiting; nothing is left to clean up.
    _exit(0);
}
