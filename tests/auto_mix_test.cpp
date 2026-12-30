// c++ -std=c++20 -O2 tests/auto_mix_test.cpp -o /tmp/auto_mix_test && /tmp/auto_mix_test
#include "../vendor/sing-mode/auto_mix.h"

#include <cstdio>
#include <cstdlib>

namespace {
constexpr double kRate = 48000.0;
constexpr std::size_t kBlock = 512;
int failures = 0;
void check(bool ok, const char *what, double value)
{
    std::printf("%s %-52s %.3f\n", ok ? "ok  " : "FAIL", what, value);
    failures += !ok;
}
// Feeds tones and keeps what comes out.
struct Run {
    AutoMix mix;
    std::vector<float> out;
    double phase = 0;
    Run() { mix.start(kRate); }
    void play(double seconds, double hertz, float level = 0.4f)
    {
        float in[kBlock * 2], o[kBlock * 2];
        for (std::size_t b = 0; b < std::size_t(seconds * kRate / kBlock); ++b) {
            for (std::size_t i = 0; i < kBlock; ++i) {
                phase += 2.0 * 3.14159265358979 * hertz / kRate;
                in[i * 2] = in[i * 2 + 1] = level * float(std::sin(phase));
            }
            mix.process(in, o, kBlock);
            for (std::size_t i = 0; i < kBlock; ++i)
                out.push_back(o[i * 2]);
        }
    }
    double loudness(double from, double length) const
    {
        double sum = 0;
        const auto a = std::size_t(from * kRate), n = std::size_t(length * kRate);
        for (std::size_t i = a; i < a + n && i < out.size(); ++i)
            sum += out[i] * out[i];
        return std::sqrt(sum / double(n));
    }
    double pitch(double from, double length) const
    {
        int crossings = 0;
        const auto a = std::size_t(from * kRate), n = std::size_t(length * kRate);
        for (std::size_t i = a + 1; i < a + n; ++i)
            crossings += (out[i - 1] < 0) != (out[i] < 0);
        return crossings / 2.0 / length;
    }
    double biggestStep(double from) const
    {
        double step = 0;
        for (std::size_t i = std::size_t(from * kRate) + 1; i < out.size(); ++i)
            step = std::max(step, double(std::fabs(out[i] - out[i - 1])));
        return step;
    }
};
// A bass drum with a tick on every beat, in one ear, so that two songs can be told apart.
struct Drums {
    AutoMix mix;
    std::vector<float> out[2];
    Drums() { mix.start(kRate); }
    void play(double seconds, double bpm, int ear, double &at)
    {
        float in[kBlock * 2], o[kBlock * 2];
        for (std::size_t b = 0; b < std::size_t(seconds * kRate / kBlock); ++b) {
            for (std::size_t i = 0; i < kBlock; ++i, at += 1.0 / kRate) {
                const double beat = std::fmod(at, 60.0 / bpm);
                in[i * 2 + std::size_t(ear)] = 0.7f * float(std::exp(-beat * 25.0) * std::sin(2.0 * 3.14159265 * 70.0 * beat))
                    + 0.2f * float(std::exp(-beat * 600.0) * std::sin(2.0 * 3.14159265 * 4000.0 * beat))
                    + 0.05f * float(std::sin(2.0 * 3.14159265 * 330.0 * at));
                in[i * 2 + std::size_t(1 - ear)] = 0.0f;
            }
            mix.process(in, o, kBlock);
            for (std::size_t i = 0; i < kBlock; ++i) {
                out[0].push_back(o[i * 2]);
                out[1].push_back(o[i * 2 + 1]);
            }
        }
    }
    // Where the ticks are. The bass is left out of one of the songs in a blend.
    std::vector<double> hits(int ear, double from) const
    {
        std::vector<double> found;
        const std::vector<float> &x = out[ear];
        for (std::size_t i = std::size_t(from * kRate) + 1; i < x.size(); ++i) {
            const double at = double(i) / kRate;
            if (std::fabs(x[i] - x[i - 1]) > 0.02 && (found.empty() || at - found.back() > 0.2))
                found.push_back(at);
        }
        return found;
    }
};
}

int main()
{
    Run r;
    r.play(2, 440);
    check(r.loudness(AutoMix::kDelay + 0.1, 0.3) > 0.25, "music a moment after switching on", r.loudness(1.6, 0.3));
    const double start = r.mix.delay();
    r.play(120, 440);
    check(std::fabs(r.mix.delay() - start) < 0.001, "a song plays at its own speed", r.mix.delay() - start);
    check(r.biggestStep(2) < 0.05, "and no clicks", r.biggestStep(2));

    // Song A ends, B (a different pitch, no beat) starts; the app notices 0.5 s later.
    const double boundary = double(r.out.size()) / kRate;
    r.play(0.5, 880);
    r.mix.nextSong(AutoMix::Change::Blend, 0.5);
    check(r.mix.blending() && r.mix.songPending(), "it says it is mixing, with the old song shown", r.mix.songDelay());
    r.play(12, 880);
    check(!r.mix.songPending() && !r.mix.blending(), "and stops saying so", r.mix.blending());
    check(std::fabs(r.pitch(boundary, 0.8) - 440) < 3, "the old song plays on after the player moved", r.pitch(boundary, 0.8));
    check(std::fabs(r.pitch(boundary + 9.5, 2) - 880) < 6, "the new song takes over", r.pitch(boundary + 9.5, 2));
    double quietest = 1;
    for (double at = boundary; at < boundary + 8; at += 0.1)
        quietest = std::min(quietest, r.loudness(at, 0.1));
    check(quietest > 0.08, "no hole in the blend", quietest);

    // A tone that only ever rises: whatever is played twice would make it fall.
    Run once;
    double hertz = 300;
    for (int i = 0; i < 2000; ++i, hertz += 0.3)
        once.play(0.0107, hertz);
    const double top = double(once.out.size()) / kRate;
    once.play(0.5, 3000, 0.0f);
    once.mix.nextSong(AutoMix::Change::Blend, 0.5);
    once.play(12, 3000, 0.0f);
    double fell = 0, highest = 0;
    for (double from = top - 3; from < top + AutoMix::kDelay - 0.5; from += 0.1) {
        const double heard = once.pitch(from, 0.1);
        fell = std::max(fell, highest - heard);
        highest = std::max(highest, heard);
    }
    check(fell < 15 && highest > 850, "nothing is heard twice", fell);
    const double ends = top + AutoMix::kDelay;
    const double full = once.loudness(top - 3, 1);
    double softest = 9, loudest = 0;
    for (double from = ends - 0.5; from < ends + 1.0; from += 0.25) {
        softest = std::min(softest, once.loudness(from, 0.25) / full);
        loudest = std::max(loudest, once.loudness(from, 0.25) / full);
    }
    check(softest > 0.4 && loudest < 1.5, "the old song is held past its end", softest);
    check(once.loudness(ends + 9, 0.5) < 0.003, "and is gone when the blend is over", once.loudness(ends + 9, 0.5));
    check(r.biggestStep(boundary) < 0.15, "no clicks in the blend", r.biggestStep(boundary));

    // A song with a beat, then one like it, one that differs, and one like that.
    Drums d;
    double at = 0;
    double before = 120;
    d.play(40.3, before, 0, at);
    int ear = 0;
    for (const double bpm : {124.0, 121.0, 90.0, 92.0}) {
        ear = 1 - ear;
        const double end = double(d.out[0].size()) / kRate;
        double next = 0;
        d.play(0.5, bpm, ear, next);
        d.mix.nextSong(AutoMix::Change::Blend, 0.5);
        double shown = d.mix.songDelay(), nudged = 0;
        bool pending = true;
        double enters = 0;
        for (int i = 0; i < 1600; ++i) { // 17 s
            d.play(kBlock / kRate * 1.01, bpm, ear, next);
            if (d.mix.songPending() == pending)
                nudged = std::max(nudged, std::fabs(d.mix.songDelay() - shown));
            if (pending && !d.mix.songPending())
                enters = double(d.out[0].size()) / kRate;
            pending = d.mix.songPending();
            shown = d.mix.songDelay();
        }
        check(d.mix.onBeat(), "a song with drums hands over on its beat", d.mix.blendLength());
        // The old song's beat, from hits well before its end; the new one starts on a beat.
        const std::vector<double> old = d.hits(1 - ear, end - 6);
        double off = 1;
        if (old.size() > 3) {
            const double period = 60.0 / before;
            const double beats = (enters - double(kBlock) / 2.0 / kRate - old[1]) / period;
            off = std::fabs(beats - std::round(beats)) * period;
        }
        check(off < 0.03, "the next one comes in on it", off);
        check(!pending && nudged < 0.001, "the lyrics are never nudged", nudged);
        check(d.mix.delay() > AutoMix::kDelay - 0.05 && d.mix.delay() < 9, "enough is held for the next blend", d.mix.delay());
        const double held = d.mix.delay();
        d.play(20.1, bpm, ear, next);
        check(std::fabs(d.mix.delay() - held) < 0.001, "and the new song keeps its own speed", d.mix.delay() - held);
        before = bpm;
    }

    Run s;
    s.play(30, 440);
    s.play(0.3, 880);
    s.mix.nextSong(AutoMix::Change::Cut, 0.3);
    const double skip = double(s.out.size()) / kRate;
    s.play(3, 880);
    check(std::fabs(s.pitch(skip + 1.3, 0.5) - 880) < 6, "a skip goes straight there", s.pitch(skip + 1.3, 0.5));
    check(s.mix.delay() > AutoMix::kDelay - 0.05, "and holds enough again", s.mix.delay());

    Run p;
    p.play(30, 440);
    p.mix.setPaused(true);
    const double kept = p.mix.delay();
    const double pause = double(p.out.size()) / kRate;
    p.play(3, 440, 0.0f);
    check(p.loudness(pause + 0.1, 2) < 1e-4, "silent when paused", p.loudness(pause + 0.1, 2));
    check(std::fabs(p.mix.delay() - kept) < 0.05, "nothing is lost over a pause", p.mix.delay() - kept);

    // An album's tracks join as they are, and the name changes at the join.
    Run a;
    a.play(30, 440);
    a.mix.nextSong(AutoMix::Change::Through, 0.0);
    a.play(1, 880);
    check(a.mix.songPending(), "an album track waits to be heard", a.mix.songPending());
    a.play(1, 880);
    check(!a.mix.songPending(), "and is then shown", a.mix.songPending());

    // A song that fades out keeps what the next blend needs.
    Run q;
    q.play(30, 440);
    for (int i = 0; i < 100; ++i)
        q.play(0.05, 440, 0.4f * float(100 - i) / 100.0f);
    q.play(1, 440, 0.0f);
    q.mix.nextSong(AutoMix::Change::Blend, 0.0);
    q.play(12, 880);
    check(!q.mix.blending() && q.mix.delay() > AutoMix::kDelay - 0.05, "a fade-out leaves enough for the next blend", q.mix.delay());
    return failures ? EXIT_FAILURE : EXIT_SUCCESS;
}
