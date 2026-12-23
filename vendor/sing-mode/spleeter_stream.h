#pragma once

#include <algorithm>
#include <array>
#include <cmath>
#include <complex>
#include <functional>
#include <vector>

// Turns the singer or the music down in 44.1 kHz stereo as it plays, with Deezer's Spleeter
// (2 stems). Spleeter expects whole songs; here it sees a sliding 1.5-second window
// that ends at the newest sample, and only the part kDelay samples back is played.
class SpleeterStream {
public:
    static constexpr int kRate = 44100;
    static constexpr int kFft = 4096;
    static constexpr int kStride = 1024;
    static constexpr int kFrames = 64;            // spectra in the window
    static constexpr int kBins = 1024;            // bins the model looks at (to 11 kHz)
    static constexpr int kStep = 4 * kStride;     // new samples per process() call
    static constexpr int kDelay = kFft + kStep;   // from newest input to oldest output

    // Reads magnitudes and writes vocal and music magnitudes, each [2][kFrames][kBins].
    using Model = std::function<bool(const float *mix, float *vocals, float *music)>;

    explicit SpleeterStream(Model model)
        : m_model(std::move(model))
        , m_mix(kModelSize), m_voice(kModelSize), m_music(kModelSize)
        , m_twiddle(kFft / 2), m_window(kFft)
    {
        for (int i = 0; i < kFft / 2; ++i)
            m_twiddle[i] = std::polar(1.0f, float(-2.0 * kPi * i / kFft));
        for (int i = 0; i < kFft; ++i)
            m_window[i] = float(0.5 - 0.5 * std::cos(2.0 * kPi * i / kFft));
        for (auto &history : m_history)
            history.assign(kFft + kStep, 0.0f);
        for (auto &spectra : m_spectra)
            spectra.assign(kKept, std::vector<Bin>(kFft / 2 + 1));
    }

    // 1 leaves the song as recorded. Down to 0 the singer goes, up to 2 the music does.
    void setVocals(double level) { m_vocals = float(std::clamp(level, 0.0, 2.0)); }

    // Takes kStep samples per channel and gives back the kStep that are due.
    // False if the model failed; the output is then the untouched song.
    bool process(const float *const in[2], float *const out[2])
    {
        for (int c = 0; c < 2; ++c) {
            std::vector<float> &history = m_history[c];
            std::copy(history.begin() + kStep, history.end(), history.begin());
            std::copy_n(in[c], kStep, history.end() - kStep);
            // Four new spectra come in, the four oldest drop out.
            float *mix = m_mix.data() + c * kFrames * kBins;
            std::copy(mix + 4 * kBins, mix + kFrames * kBins, mix);
            std::rotate(m_spectra[c].begin(), m_spectra[c].begin() + 4, m_spectra[c].end());
            for (int f = 0; f < 4; ++f) {
                std::vector<Bin> &spectrum = m_spectra[c][kKept - 4 + f];
                forward(history.data() + (f + 1) * kStride, spectrum.data());
                for (int b = 0; b < kBins; ++b)
                    mix[(kFrames - 4 + f) * kBins + b] = std::abs(spectrum[b]);
            }
        }
        const bool ok = m_model(m_mix.data(), m_voice.data(), m_music.data());

        // Output samples lie kFft..kFft+kStep behind the newest one, which these
        // kUsed spectra cover completely.
        for (int c = 0; c < 2; ++c) {
            std::array<float, (kUsed + 3) * kStride> sum{};
            for (int u = 0; u < kUsed; ++u) {
                const int frame = kFrames - 1 - kUsed + u;
                const std::vector<Bin> &spectrum = m_spectra[c][kKept - 1 - kUsed + u];
                const float *voice = m_voice.data() + (c * kFrames + frame) * kBins;
                const float *music = m_music.data() + (c * kFrames + frame) * kBins;
                float high = 0.0f;
                for (int b = 0; b < kBins; ++b) {
                    const float v = voice[b] * voice[b];
                    const float m = music[b] * music[b];
                    // How much of this bin is music, and how much of each part stays.
                    const float share = (m + 5e-11f) / (v + m + 1e-10f);
                    m_gain[b] = ok ? std::min(m_vocals, 1.0f) * (1.0f - share)
                            + std::min(2.0f - m_vocals, 1.0f) * share : 1.0f;
                    if (b >= kBins - 64)
                        high += m_gain[b] / 64.0f;
                }
                // Above what the model hears, carry on with its topmost judgement.
                std::fill(m_gain.begin() + kBins, m_gain.end(), high);
                inverse(spectrum.data());
                for (int i = 0; i < kFft; ++i)
                    sum[u * kStride + i] += m_time[i].real() * m_window[i];
            }
            // Four overlapping squared Hann windows add up to 1.5.
            for (int i = 0; i < kStep; ++i)
                out[c][i] = sum[3 * kStride + i] / 1.5f;
        }
        return ok;
    }

private:
    using Bin = std::complex<float>;
    static constexpr double kPi = 3.14159265358979323846;
    static constexpr std::size_t kModelSize = std::size_t(2) * kFrames * kBins;
    static constexpr int kUsed = 7;
    static constexpr int kKept = 12;

    void transform()
    {
        for (int i = 1, j = 0; i < kFft; ++i) {
            int bit = kFft >> 1;
            for (; j & bit; bit >>= 1)
                j ^= bit;
            j ^= bit;
            if (i < j)
                std::swap(m_time[i], m_time[j]);
        }
        for (int length = 2; length <= kFft; length <<= 1) {
            const int half = length / 2;
            const int stride = kFft / length;
            for (int start = 0; start < kFft; start += length) {
                for (int k = 0; k < half; ++k) {
                    const Bin a = m_time[start + k];
                    const Bin w = m_twiddle[k * stride];
                    const Bin x = m_time[start + k + half];
                    const Bin b(x.real() * w.real() - x.imag() * w.imag(),
                                x.real() * w.imag() + x.imag() * w.real());
                    m_time[start + k] = a + b;
                    m_time[start + k + half] = a - b;
                }
            }
        }
    }

    void forward(const float *samples, Bin *spectrum)
    {
        for (int i = 0; i < kFft; ++i)
            m_time[i] = samples[i] * m_window[i];
        transform();
        std::copy_n(m_time.begin(), kFft / 2 + 1, spectrum);
    }

    // Gained spectrum back to samples; conjugation turns the forward transform around.
    void inverse(const Bin *spectrum)
    {
        for (int b = 0; b <= kFft / 2; ++b) {
            const Bin value = spectrum[b] * m_gain[b] / float(kFft);
            m_time[b] = std::conj(value);
            if (b > 0 && b < kFft / 2)
                m_time[kFft - b] = value;
        }
        transform();
    }

    Model m_model;
    std::vector<float> m_mix, m_voice, m_music;
    std::vector<Bin> m_twiddle;
    std::vector<float> m_window;
    std::vector<float> m_history[2];
    std::vector<std::vector<Bin>> m_spectra[2];
    std::array<Bin, kFft> m_time;
    std::array<float, kFft / 2 + 1> m_gain;
    float m_vocals = 0.2f;
};
