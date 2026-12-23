#pragma once

#include "spleeter_stream.h"

#include <onnxruntime_cxx_api.h>

#include <array>
#include <cstdio>
#include <filesystem>
#include <future>
#include <memory>
#if defined(__x86_64__) || defined(_M_X64)
#include <immintrin.h>
#endif

// Quiet passages are full of numbers too small to matter, which are very slow to
// calculate with on x86 unless they count as zero. Applies to the calling thread.
inline void ignoreTinyNumbers()
{
#if defined(__x86_64__) || defined(_M_X64)
    _mm_setcsr(_mm_getcsr() | 0x8040);
#endif
}

// Loads the two halves of Spleeter from the folder yourLyrics downloaded them to (src/media/singmodel.cpp).
// Throws Ort::Exception if that fails.
inline SpleeterStream::Model loadSpleeter(const std::filesystem::path &folder)
{
    struct Nets {
        Ort::Env env{ORT_LOGGING_LEVEL_ERROR, "sing"};
        std::unique_ptr<Ort::Session> vocals, music;
    };
    auto nets = std::make_shared<Nets>();
    Ort::SessionOptions options;
    options.SetIntraOpNumThreads(1); // the halves run side by side instead, which gains far more
    options.SetGraphOptimizationLevel(ORT_ENABLE_ALL);
    options.AddConfigEntry("session.set_denormal_as_zero", "1");
    nets->vocals = std::make_unique<Ort::Session>(nets->env, (folder / "vocals.onnx").c_str(), options);
    nets->music = std::make_unique<Ort::Session>(nets->env, (folder / "music.onnx").c_str(), options);
    return [nets](const float *mix, float *vocals, float *music) {
        try {
            const std::array<int64_t, 4> shape = {2, 1, SpleeterStream::kFrames, SpleeterStream::kBins};
            constexpr std::size_t size = std::size_t(2) * SpleeterStream::kFrames * SpleeterStream::kBins;
            const auto memory = Ort::MemoryInfo::CreateCpu(OrtArenaAllocator, OrtMemTypeDefault);
            const Ort::Value input = Ort::Value::CreateTensor<float>(memory, const_cast<float *>(mix), size,
                                                                     shape.data(), shape.size());
            const char *in = "x";
            const char *out = "y";
            Ort::Value first = Ort::Value::CreateTensor<float>(memory, vocals, size, shape.data(), shape.size());
            Ort::Value second = Ort::Value::CreateTensor<float>(memory, music, size, shape.data(), shape.size());
            auto other = std::async(std::launch::async, [&] {
                ignoreTinyNumbers();
                nets->vocals->Run(Ort::RunOptions{nullptr}, &in, &input, 1, &out, &first, 1);
            });
            ignoreTinyNumbers();
            nets->music->Run(Ort::RunOptions{nullptr}, &in, &input, 1, &out, &second, 1);
            other.get();
            return true;
        } catch (const Ort::Exception &error) {
            std::fprintf(stderr, "[sing-mode] model: %s\n", error.what());
            return false;
        }
    };
}
