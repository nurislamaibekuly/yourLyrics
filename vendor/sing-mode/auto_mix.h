#pragma once

// AutoMix: plays the player a moment late, so that when it moves on to the next song
// nothing of that is heard yet and the two can be blended.
//
// Songs always play at their own speed, and no part of one is played twice. The old song's
// filter closes while it melts into a wash: its last seconds stretched into one held chord.
// The next song comes up through that, its filter opening, on the old song's beat if it has
// one. The wash takes the time a blend needs, since the player can't be asked for the next
// song any earlier; what it wins is kept, so that the next ending has longer to melt.
//
// Everything runs on the audio thread. The commands are applied between blocks.

#include <algorithm>
#include <cmath>
#include <cstddef>
#include <cstdint>
#include <vector>

class AutoMix {
public:
    enum class Change {
        Blend,   // the song ran out: mix into the next one
        Through, // the next track of an album: leave the join as it is
        Cut,     // somebody skipped: go straight there
    };

    static constexpr double kDelay = 1.5; // seconds behind the player, at least
    static constexpr double kHeld = 4.0;    // what blends work towards: time for an ending to melt
    static constexpr double kMelt = 3.0;    // the longest an ending does
    static constexpr double kWait = 0.9;    // how long the wash is alone, at most (and up to a beat)
    static constexpr double kRise = 2.6;    // the new song's way up
    static constexpr double kTail = 6.5;    // how long the wash stays under it

    void start(double rate)
    {
        m_rate = rate;
        m_size = std::size_t(rate * 24.0);
        m_ring.assign(m_size * 2, 0.0f);
        m_hop = std::max<std::int64_t>(1, frames(0.005));
        m_onset.assign(m_size / std::size_t(m_hop) + 2, 0.0f);
        m_onsetLow = m_onset;
        m_hopSum = m_hopLow = 0.0;
        m_lastSum = m_lastLow = 0.0;
        m_lowState = 0.0f;
        m_lowCoefficient = float(1.0 - std::exp(-2.0 * kPi * 150.0 / rate));
        m_write = 0;
        m_now = Reader{};
        m_paused = false;
        m_filling = true;
        m_volume = 0.0f;
        m_wash.start(rate);
        clearBlend();
        m_pending = false;
    }

    double delay() const { return m_rate > 0 ? double(m_write - m_now.at) / m_rate : 0.0; }
    // How far behind the player the song being shown is: the old one until the new one takes over.
    double songDelay() const
    {
        if (m_fading && !m_pending)
            return double(m_write - m_next.at) / m_rate;
        return std::max(0.0, double(m_write - m_now.at) / m_rate);
    }
    // The player is on the next song, which hasn't taken over here yet.
    bool songPending() const { return m_pending; }
    // From the moment the next song is taken on until the blend is over.
    bool blending() const { return m_planned || m_fading; }
    // Whether the next song came in on the old one's beat, and how long the last blend was.
    bool onBeat() const { return m_onBeat; }
    double blendLength() const { return double(m_fadeLength) / m_rate; }

    void setPaused(bool paused) { m_paused = paused; }

    // The player jumped: what is held here is no longer wanted.
    void flush() { jumpTo(m_write); }

    // The player has moved to another song, `elapsed` seconds ago.
    void nextSong(Change change, double elapsed)
    {
        if (m_fading) // a song this short is over before it was blended in
            finishBlend();
        clearBlend();
        const std::int64_t boundary = join(std::max(m_now.at, m_write - frames(std::max(0.0, elapsed))));
        m_pending = change == Change::Through;
        m_switchAt = boundary;
        if (change == Change::Through)
            return;
        if (change == Change::Cut) {
            jumpTo(boundary);
            return;
        }
        // Silence and the last of a fade-out are left out.
        const std::int64_t step = std::max<std::int64_t>(1, frames(0.05));
        m_end = boundary;
        while (m_end - step > m_now.at && loudness(m_end - step, step) < kFaded)
            m_end -= step;
        m_begin = boundary;
        m_planned = true;
        m_pending = true;
        m_switchAt = m_end;
    }

    // Interleaved stereo in and out, `count` frames.
    void process(const float *in, float *out, std::size_t count)
    {
        bool sound = false;
        for (std::size_t i = 0; i < count * 2 && !sound; ++i)
            sound = std::fabs(in[i]) > kSilence;
        // A pause is told late and ends early: keep sound, drop only the silence.
        if (!m_paused || sound) {
            for (std::size_t i = 0; i < count; ++i)
                take(in[i * 2], in[i * 2 + 1]);
            // Never let the writer run over what is still to be played.
            m_now.at = std::max(m_now.at, m_write - std::int64_t(m_size) + frames(1.0));
        }
        const float step = float(1.0 / (0.02 * m_rate));
        if (delay() >= kDelay)
            m_filling = false;
        for (std::size_t i = 0; i < count; ++i) {
            const bool held = m_paused || m_filling || m_now.at >= m_write;
            m_volume = std::clamp(m_volume + (held ? -step : step), 0.0f, 1.0f);
            float sample[2] = {};
            if ((!held || m_volume > 0.0f) && m_now.at < m_write)
                next(sample);
            if (m_pending && !m_planned && m_now.at >= m_switchAt)
                m_pending = false;
            out[i * 2] = sample[0] * m_volume;
            out[i * 2 + 1] = sample[1] * m_volume;
        }
    }

private:
    static constexpr double kPi = 3.14159265358979;
    static constexpr float kSilence = 0.003f; // about -50 dB
    static constexpr float kFaded = 0.018f;   // about -35 dB

    // A place in the ring, moving on.
    struct Reader {
        std::int64_t at = 0;
        std::int64_t floor = 0; // where its song starts
    };

    // The beat: `first` is a frame it falls on, `period` its length in frames.
    struct Beat {
        bool found = false;
        double first = 0.0, period = 0.0;
    };

    // A second-order high or low pass.
    struct Filter {
        float b0 = 1, b1 = 0, b2 = 0, a1 = 0, a2 = 0;
        float z[2][2] = {};
        void reset() { z[0][0] = z[0][1] = z[1][0] = z[1][1] = 0; }
        void set(double hertz, double rate, bool low = false)
        {
            const double w = 2.0 * kPi * std::min(hertz, rate * 0.45) / rate;
            const double c = std::cos(w), alpha = std::sin(w) / 1.414;
            const double a0 = 1.0 + alpha;
            b0 = float((low ? 1.0 - c : 1.0 + c) / 2.0 / a0);
            b1 = low ? 2.0f * b0 : -2.0f * b0;
            b2 = b0;
            a1 = float(-2.0 * c / a0);
            a2 = float((1.0 - alpha) / a0);
        }
        float run(float x, int channel)
        {
            const float y = b0 * x + z[channel][0];
            z[channel][0] = b1 * x - a1 * y + z[channel][1];
            z[channel][1] = b2 * x - a2 * y;
            return y;
        }
    };

    // Holds a sound: takes long looks at a place that hardly moves, keeps what is a note in
    // them, and lets every note swing on from where it was in the look before.
    struct Wash {
        std::size_t size = 0, at = 0;
        std::vector<float> window, re, im, power, phase, out[2], cosine, sine;
        bool going = false;

        void start(double rate)
        {
            for (size = 4096; double(size) < 0.25 * rate; size *= 2) { }
            window.resize(size);
            cosine.resize(size / 2);
            sine.resize(size / 2);
            for (std::size_t i = 0; i < size; ++i)
                window[i] = float(0.5 - 0.5 * std::cos(2.0 * kPi * double(i) / double(size)));
            for (std::size_t i = 0; i < size / 2; ++i) {
                cosine[i] = float(std::cos(2.0 * kPi * double(i) / double(size)));
                sine[i] = float(-std::sin(2.0 * kPi * double(i) / double(size)));
            }
            re.assign(size, 0.0f);
            im = re;
            power.assign(size / 2 + 2, 0.0f);
            phase = power;
            going = false;
            out[0] = out[1] = re;
            at = 0;
        }
        std::size_t hop() const { return size / 4; }

        void transform()
        {
            for (std::size_t i = 1, j = 0; i < size; ++i) {
                std::size_t bit = size >> 1;
                for (; j & bit; bit >>= 1)
                    j ^= bit;
                j ^= bit;
                if (i < j) {
                    std::swap(re[i], re[j]);
                    std::swap(im[i], im[j]);
                }
            }
            for (std::size_t half = 1; half < size; half *= 2) {
                const std::size_t stride = size / (half * 2);
                for (std::size_t from = 0; from < size; from += half * 2) {
                    for (std::size_t k = 0; k < half; ++k) {
                        const float c = cosine[k * stride], s = sine[k * stride];
                        const std::size_t a = from + k, b = a + half;
                        const float x = re[b] * c - im[b] * s, y = re[b] * s + im[b] * c;
                        re[b] = re[a] - x;
                        im[b] = im[a] - y;
                        re[a] += x;
                        im[a] += y;
                    }
                }
            }
        }

        // Turns what is in re (left) and im (right) into the next stretch of the wash, between
        // two frequencies. It is heard from the next frame on; the first one swings along with
        // the song itself, which is `ahead` frames further.
        void add(double ahead, double lowest, double highest, double rate)
        {
            for (std::size_t i = 0; i < size; ++i) {
                re[i] *= window[i];
                im[i] *= window[i];
            }
            transform();
            const std::size_t half = size / 2;
            for (std::size_t k = 1; k < half; ++k) {
                const std::size_t m = size - k;
                power[k] = re[k] * re[k] + im[k] * im[k] + re[m] * re[m] + im[m] * im[m];
            }
            // A note stands out from what is around it; drums and breath don't.
            constexpr std::size_t kAround = 24;
            double around = 0, all = 1e-12, kept = 1e-12;
            for (std::size_t k = 1; k <= kAround; ++k)
                around += power[k];
            re[0] = im[0] = re[half] = im[half] = 0.0f;
            power[0] = power[half] = 0.0f;
            // Each peak takes what is around it, up to the lowest point before the next one, along.
            std::size_t until = 0;
            float c = 1.0f, s = 0.0f, now = 0.0f;
            for (std::size_t k = 1; k < half; ++k) {
                const std::size_t m = size - k;
                if (k > until) {
                    std::size_t top = k;
                    while (top + 1 < half && power[top + 1] >= power[top])
                        ++top;
                    until = top;
                    while (until + 1 < half && power[until + 1] < power[until])
                        ++until;
                    const std::size_t t = size - top;
                    const float x = re[top] + re[t] + im[top] + im[t]; // left and right together
                    const float y = im[top] - im[t] - re[top] + re[t];
                    const float measured = std::atan2(y, x);
                    now = measured;
                    if (top > 1 && top + 1 < half) {
                        const double a = std::log(power[top - 1] + 1e-20), b = std::log(power[top] + 1e-20);
                        const double d = std::log(power[top + 1] + 1e-20), bend = a - 2.0 * b + d;
                        const double exact = double(top) + (bend < -1e-9 ? std::clamp(0.5 * (a - d) / bend, -0.5, 0.5) : 0.0);
                        const double from = going ? double(phase[top]) : double(measured);
                        const double on = going ? double(hop()) : ahead;
                        now = float(std::remainder(from + 2.0 * kPi * exact * on / double(size), 2.0 * kPi));
                    }
                    c = std::cos(now - measured);
                    s = std::sin(now - measured);
                }
                if (k + kAround < half)
                    around += power[k + kAround];
                if (k > kAround + 1)
                    around -= power[k - kAround - 1];
                const double mean = std::max(around, 0.0) / double(2 * kAround + 1) + 1e-12;
                const double hertz = double(k) * rate / double(size);
                const double low = hertz / lowest, high = hertz / highest;
                const double band = low * low / (1.0 + low * low) / (1.0 + high * high);
                const double note = double(power[k]) / (double(power[k]) + 1.5 * mean);
                const float gain = float(band * note);
                all += double(power[k]) * band * band;
                kept += double(power[k]) * double(gain) * double(gain);
                phase[k] = now;
                const float a = re[k] * gain, b = im[k] * gain, d = re[m] * gain, e = im[m] * gain;
                // Turned the opposite way at the mirrored place, both ears stay apart.
                re[k] = a * c - b * s;
                im[k] = a * s + b * c;
                re[m] = d * c + e * s;
                im[m] = e * c - d * s;
            }
            going = true;
            // Backwards: the same transform with the two swapped.
            std::swap(re, im);
            transform();
            std::swap(re, im);
            const float level = float(std::min(2.5, std::sqrt(all / kept)) / (1.5 * double(size)));
            for (std::size_t i = 0; i < size; ++i) {
                const std::size_t to = (at + i) % size;
                out[0][to] += re[i] * window[i] * level;
                out[1][to] += im[i] * window[i] * level;
            }
        }
        void reset()
        {
            std::fill(out[0].begin(), out[0].end(), 0.0f);
            std::fill(out[1].begin(), out[1].end(), 0.0f);
            at = 0;
            going = false;
        }
        void read(float *sample)
        {
            for (int c = 0; c < 2; ++c) {
                sample[c] = out[c][at];
                out[c][at] = 0.0f;
            }
            at = at + 1 < size ? at + 1 : 0;
        }
    };

    static double ramp(double from, double to, double x) { return std::clamp((x - from) / (to - from), 0.0, 1.0); }
    static double smooth(double x) { return x * x * (3.0 - 2.0 * x); }
    std::int64_t frames(double seconds) const { return std::int64_t(seconds * m_rate); }
    std::int64_t oldest() const { return std::max<std::int64_t>(0, m_write - std::int64_t(m_size) + 1); }
    std::size_t slot(std::int64_t frame) const
    {
        const std::int64_t size = std::int64_t(m_size);
        return std::size_t(((frame % size) + size) % size) * 2;
    }
    float mono(std::int64_t frame) const
    {
        const std::size_t at = slot(frame);
        return m_ring[at] + m_ring[at + 1];
    }
    float loudness(std::int64_t from, std::int64_t count) const
    {
        double sum = 0;
        for (std::int64_t i = from; i < from + count; ++i) {
            const std::size_t at = slot(i);
            sum += m_ring[at] * m_ring[at] + m_ring[at + 1] * m_ring[at + 1];
        }
        return float(std::sqrt(sum / double(std::max<std::int64_t>(1, count) * 2)));
    }

    // Keeps a frame, and every 5 ms how much louder the music (and its bass) just got.
    void take(float left, float right)
    {
        const std::size_t at = slot(m_write);
        m_ring[at] = left;
        m_ring[at + 1] = right;
        const float both = (left + right) * 0.5f;
        m_lowState += (both - m_lowState) * m_lowCoefficient;
        m_hopSum += both * both;
        m_hopLow += m_lowState * m_lowState;
        if (++m_write % m_hop != 0)
            return;
        const double sum = std::log(m_hopSum / double(m_hop) + 1e-5);
        const double low = std::log(m_hopLow / double(m_hop) + 1e-5);
        const std::size_t hop = std::size_t(m_write / m_hop - 1) % m_onset.size();
        const double rise = std::max(0.0, low - m_lastLow);
        m_onset[hop] = float(std::min(4.0, std::max(0.0, sum - m_lastSum) + rise));
        m_onsetLow[hop] = float(std::min(3.0, rise));
        // Falls slowly, so that a tone's own ripple doesn't count as getting louder.
        m_lastSum = std::max(sum, m_lastSum - 0.12);
        m_lastLow = std::max(low, m_lastLow - 0.12);
        m_hopSum = m_hopLow = 0.0;
    }

    // The app only knows about when the song changed. A gap close by is the real join.
    std::int64_t join(std::int64_t guess) const
    {
        const std::int64_t step = std::max<std::int64_t>(1, frames(0.02));
        const std::int64_t reach = frames(1.0);
        std::int64_t best = guess;
        std::int64_t nearest = reach + 1;
        for (std::int64_t at = std::max(m_now.at, guess - reach); at + step <= std::min(m_write, guess + reach); at += step) {
            if (loudness(at, step) >= kSilence * 0.5f)
                continue;
            const std::int64_t middle = at + step / 2;
            if (std::abs(middle - guess) < nearest) {
                nearest = std::abs(middle - guess);
                best = middle;
            }
        }
        return best;
    }

    void clearBlend()
    {
        m_planned = false;
        m_fading = false;
        m_fadeAt = 0;
    }
    void jumpTo(std::int64_t frame)
    {
        clearBlend();
        m_pending = false;
        m_now = Reader{};
        m_now.at = m_now.floor = std::clamp(frame, oldest(), m_write);
        m_filling = true;
        m_volume = 0.0f; // fade in, so the jump doesn't click
    }
    void finishBlend()
    {
        m_now = m_next;
        m_now.at = std::clamp(m_now.at, oldest(), m_write);
        clearBlend();
    }

    // The beat between two frames: the evenly spaced marks that hit the most onsets.
    Beat findBeat(std::int64_t from, std::int64_t to) const
    {
        Beat beat;
        const std::int64_t first = std::max(from, oldest() + m_hop) / m_hop + 1;
        const std::int64_t count = to / m_hop - first;
        if (count < 400) // two seconds
            return beat;
        const std::size_t size = m_onset.size();
        const auto onset = [&](std::int64_t i) { return i >= 0 && i < count ? m_onset[std::size_t(first + i) % size] : 0.0f; };
        double mean = 0;
        for (std::int64_t i = 0; i < count; ++i)
            mean += onset(i);
        mean /= double(count);
        if (mean < 1e-4)
            return beat;
        double best = 0, bestHit = 0;
        const auto attempt = [&](double period, double phase, double wide) {
            double sum = 0;
            int marks = 0;
            for (double at = phase; at < double(count); at += period, ++marks) {
                const std::int64_t i = std::int64_t(at + 0.5);
                sum += std::max(onset(i), float(wide) * std::max(onset(i - 1), onset(i + 1)));
            }
            if (marks < 3)
                return;
            const double hit = sum / marks;
            // Slightly in favour of about 115, where most of these are felt, and of more marks.
            const double off = std::log2(200.0 * 60.0 / period / 115.0);
            const double score = hit * (1.0 - 0.25 * off * off) * (1.0 - 0.3 / marks);
            if (score > best) {
                best = score;
                bestHit = hit;
                beat.first = phase;
                beat.period = period;
            }
        };
        // 75 to 165 beats a minute; the rest is a half or a double of one of these.
        const double coarse = 1.0 + 1.0 / double(count);
        for (double period = 200.0 * 60.0 / 165.0; period <= 160.0; period *= coarse)
            for (double phase = 0; phase < period; phase += 2.0)
                attempt(period, phase, 1.0);
        if (best <= 0)
            return beat;
        const double nearPeriod = beat.period, nearPhase = beat.first;
        best = 0;
        for (int i = -8; i <= 8; ++i)
            for (double phase = std::max(0.0, nearPhase - 3.0); phase <= nearPhase + 3.0; phase += 0.5)
                attempt(nearPeriod * (1.0 + i * (coarse - 1.0) / 8.0), phase, 0.7);
        beat.found = bestHit > 5.0 * mean && bestHit > 0.35;
        // At half speed both the kick and the snare fit. The kick is the beat.
        const auto low = [&](double phase) {
            double sum = 0;
            int marks = 0;
            for (double at = phase; at < double(count) - 2.0; at += beat.period, ++marks) {
                float hit = 0;
                for (std::int64_t i = std::int64_t(at) - 2; i <= std::int64_t(at) + 2; ++i)
                    hit = std::max(hit, i >= 0 ? m_onsetLow[std::size_t(first + i) % size] : 0.0f);
                sum += hit;
            }
            return sum / std::max(1, marks);
        };
        const double other = std::fmod(beat.first + beat.period / 2.0, beat.period);
        if (low(other) > 1.5 * low(beat.first) + 0.1)
            beat.first = other;
        beat.first = (beat.first + double(first) + 0.5) * double(m_hop);
        beat.period *= double(m_hop);
        return beat;
    }

    // The end is near: when does the next song come in?
    void plan()
    {
        // What is held beyond the usual, if the next song came in right at the end.
        std::int64_t spare = m_write - m_now.at - (m_begin - m_end) - frames(kDelay);
        const std::int64_t step = std::max<std::int64_t>(1, frames(0.02));
        while (spare >= step && loudness(m_begin, step) < kSilence) {
            m_begin += step;
            spare -= step;
        }
        if (spare < 0) { // no time to leave out the quiet end after all
            const std::int64_t end = std::min(m_begin, m_end - spare);
            spare += end - m_end;
            m_end = end;
        }
        // Drums that go on to the end give the next song its cue; an ending that rings out doesn't.
        const Beat beat = findBeat(m_end - frames(8.0), m_end);
        const std::int64_t bar = std::int64_t(4.0 * beat.period);
        m_onBeat = beat.found && m_end - m_now.at > frames(0.05)
            && loudness(m_end - bar / 2, bar / 2) > 0.5f * loudness(m_end - 2 * bar, bar);
        // Where it comes in, from the old song's end: sooner when more than enough is held, later
        // when it is less. A quiet ending leaves no wash to wait in.
        double offset = double(frames(kHeld - kDelay) - spare);
        const double wash = loudness(m_end - frames(0.8), frames(0.8)) / (loudness(m_end - frames(8.0), frames(6.0)) + 1e-6);
        offset = std::clamp(offset, -double(frames(kMelt)), double(frames(kWait)) * ramp(0.1, 0.6, wash));
        if (m_onBeat) {
            const double first = -std::fmod(double(m_end) - beat.first, beat.period);
            offset = first + std::round((offset - first) / beat.period) * beat.period;
            while (offset < -double(std::max<std::int64_t>(0, spare)))
                offset += beat.period;
        }
        offset = std::max(offset, -double(std::max<std::int64_t>(0, spare)));
        m_enter = std::max(m_now.at, m_end + std::int64_t(offset));
        m_switchAt = m_enter; // the old song's name and lyrics stay until then
        m_meltFrom = std::max(m_now.at, m_end - frames(kMelt));
        m_straight = m_end - m_now.at < frames(0.05) && m_begin - m_end < frames(0.05);
        if (m_straight)
            m_enter = m_now.at;
        m_next = Reader{m_begin, m_begin};
        m_fadeLength = m_enter + frames(kTail) - m_meltFrom;
        m_planned = false;
        m_fading = true;
        m_fadeAt = 0;
        m_oldLow.reset();
        m_newLow.reset();
        m_newHigh.reset();
        m_newHigh.set(220.0, m_rate);
        m_wash.reset();
    }

    // The wash's next look at the old song.
    void look()
    {
        const std::int64_t size = std::int64_t(m_wash.size);
        const double x = std::clamp(double(m_fadeAt) / double(m_fadeLength), 0.0, 1.0);
        // It slows down to a stop just before the end.
        const double last = double(m_end - size / 2);
        const double first = std::min(last, double(m_meltFrom));
        const std::int64_t from = std::int64_t(first + (last - first) * (1.0 - (1.0 - x) * (1.0 - x)))
            - size / 2;
        const std::int64_t start = std::max(oldest(), m_now.floor);
        for (std::int64_t i = 0; i < size; ++i) {
            const bool there = from + i >= start && from + i < m_end;
            const std::size_t at = there ? slot(from + i) : 0;
            m_wash.re[std::size_t(i)] = there ? m_ring[at] : 0.0f;
            m_wash.im[std::size_t(i)] = there ? m_ring[at + 1] : 0.0f;
        }
        const double leaving = ramp(double(m_enter - m_meltFrom), double(m_fadeLength), double(m_fadeAt));
        const double highest = 7000.0 * std::pow(0.09, leaving);
        m_wash.add(double(m_now.at - 1 - from), 150.0 + 150.0 * leaving, highest, m_rate);
    }

    // One frame of output, moving on.
    void next(float *sample)
    {
        if (m_planned && m_now.at >= m_end - frames(kMelt))
            plan();
        if (m_fading && m_now.at >= m_meltFrom)
            blend(sample);
        else
            read(m_now, sample);
    }

    void read(Reader &r, float *sample)
    {
        const bool there = r.at >= std::max(r.floor, oldest()) && r.at < m_write;
        const std::size_t at = there ? slot(r.at) : 0;
        sample[0] = there ? m_ring[at] : 0.0f;
        sample[1] = there ? m_ring[at + 1] : 0.0f;
        ++r.at;
    }

    // The old song's filter closes and the wash takes its place; the new song comes up through
    // it with its own opening. Should both be playing, only the old one has its bass.
    void blend(float *sample)
    {
        const std::int64_t now = m_now.at;
        float old[2] = {}, coming[2] = {}, held[2] = {};
        read(m_now, old);
        if (now >= m_enter) {
            read(m_next, coming);
            m_pending = false;
        }
        if (m_fadeAt % std::int64_t(m_wash.hop()) == 0)
            look();
        m_wash.read(held);
        const double gone = ramp(double(m_meltFrom), double(std::max(m_end, m_meltFrom + 1)), double(now));
        const double up = ramp(0.0, kRise * m_rate, double(now - m_enter));
        const double leaving = ramp(0.0, kTail * m_rate, double(now - m_enter));
        // What follows the end in the ring is the new song: that is never let through here.
        const double rest = smooth(ramp(0.0, 0.03 * m_rate, double(m_end - now)));
        const float dry = float(rest * std::cos(kPi / 2.0 * std::pow(gone, 1.2)));
        const float wash = float(std::sin(kPi / 2.0 * smooth(gone)) * std::cos(kPi / 2.0 * std::pow(leaving, 0.7)));
        // A song that is already playing (told too late) carries straight on.
        const float fresh = m_straight ? 1.0f : float(std::sin(kPi / 2.0 * up));
        const float open = m_straight ? 1.0f : float(smooth(ramp(0.7, 1.0, up)));
        const float bass = float(m_enter < m_end ? smooth(ramp(double(m_end) - 0.1 * m_rate, double(m_end), double(now))) : 1.0);
        if (m_fadeAt % 64 == 0) {
            m_oldLow.set(20000.0 * std::pow(0.02, gone * gone), m_rate, true);
            m_newLow.set(1200.0 * std::pow(16.0, up), m_rate, true);
        }
        for (int c = 0; c < 2; ++c) {
            const float shut = m_oldLow.run(old[c], c);
            const float dull = m_newLow.run(coming[c], c);
            const float opened = dull + (coming[c] - dull) * open;
            const float light = m_newHigh.run(opened, c);
            const float past = old[c] + (shut - old[c]) * float(ramp(0.0, 0.1, gone));
            const float sum = past * dry + held[c] * wash + (light + (opened - light) * bass) * fresh;
            // Two loud songs together are rounded off rather than clipped.
            const float over = std::fabs(sum) - 0.85f;
            sample[c] = over <= 0 ? sum : std::copysign(0.85f + 0.15f * std::tanh(over / 0.15f), sum);
        }
        if (++m_fadeAt >= m_fadeLength)
            finishBlend();
    }

    double m_rate = 0.0;
    std::size_t m_size = 0;
    std::vector<float> m_ring;
    std::int64_t m_write = 0;
    Reader m_now, m_next;
    bool m_paused = false;
    bool m_filling = true; // waiting to be far enough behind the player
    bool m_pending = false;
    std::int64_t m_switchAt = 0;
    float m_volume = 0.0f;

    std::int64_t m_hop = 1;
    std::vector<float> m_onset, m_onsetLow;
    double m_hopSum = 0.0, m_hopLow = 0.0, m_lastSum = 0.0, m_lastLow = 0.0;
    float m_lowState = 0.0f, m_lowCoefficient = 0.0f;

    bool m_planned = false, m_fading = false, m_onBeat = false;
    std::int64_t m_begin = 0, m_end = 0;
    // On the old song's clock: where it starts to melt and where the new one comes in.
    std::int64_t m_meltFrom = 0, m_enter = 0;
    std::int64_t m_fadeLength = 0, m_fadeAt = 0;
    bool m_straight = false;
    Filter m_oldLow, m_newLow, m_newHigh;
    Wash m_wash;
};
