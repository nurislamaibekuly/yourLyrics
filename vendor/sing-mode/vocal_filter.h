#pragma once

#import <AudioToolbox/AudioToolbox.h>

#include <algorithm>
#include <cmath>
#include <vector>

// Turns the singer or the music down in a stereo mix with Apple's AUSoundIsolation.
//
// The unit's mix control is documented from 0 (untouched) to 100 (voice only), but
// it accepts down to -100, which leaves everything except the voice. Everything is
// allocated in start(), so process() is safe on a realtime thread.
class VocalFilter {
public:
    ~VocalFilter() { stop(); }

    OSStatus start(double sampleRate, UInt32 maxFrames)
    {
        stop();
        const AudioComponentDescription wanted = {
            kAudioUnitType_Effect, kAudioUnitSubType_AUSoundIsolation,
            kAudioUnitManufacturer_Apple, 0, 0};
        const AudioComponent component = AudioComponentFindNext(nullptr, &wanted);
        if (component == nullptr)
            return kAudioUnitErr_FailedInitialization;
        OSStatus status = AudioComponentInstanceNew(component, &m_unit);
        if (status != noErr)
            return status;

        AudioStreamBasicDescription format = {};
        format.mSampleRate = sampleRate;
        format.mFormatID = kAudioFormatLinearPCM;
        format.mFormatFlags = static_cast<UInt32>(kAudioFormatFlagsNativeFloatPacked)
            | static_cast<UInt32>(kAudioFormatFlagIsNonInterleaved);
        format.mBytesPerPacket = format.mBytesPerFrame = sizeof(float);
        format.mFramesPerPacket = 1;
        format.mChannelsPerFrame = 2;
        format.mBitsPerChannel = 32;
        const AURenderCallbackStruct pull = {&VocalFilter::pullInput, this};
        m_maxFrames = maxFrames;
        const auto set = [&](AudioUnitPropertyID id, AudioUnitScope scope, const void *data, UInt32 size) {
            if (status == noErr)
                status = AudioUnitSetProperty(m_unit, id, scope, 0, data, size);
        };
        set(kAudioUnitProperty_StreamFormat, kAudioUnitScope_Input, &format, sizeof(format));
        set(kAudioUnitProperty_StreamFormat, kAudioUnitScope_Output, &format, sizeof(format));
        set(kAudioUnitProperty_MaximumFramesPerSlice, kAudioUnitScope_Global, &maxFrames, sizeof(maxFrames));
        set(kAudioUnitProperty_SetRenderCallback, kAudioUnitScope_Input, &pull, sizeof(pull));
        if (status == noErr) {
            // The better voice model needs macOS 15.
            AudioUnitParameterValue model = kAUSoundIsolationSoundType_Voice;
            if (@available(macOS 15.0, *))
                model = kAUSoundIsolationSoundType_HighQualityVoice;
            AudioUnitSetParameter(m_unit, kAUSoundIsolationParam_SoundToIsolate,
                                  kAudioUnitScope_Global, 0, model, 0);
            status = AudioUnitInitialize(m_unit);
        }
        if (status == noErr)
            status = setVocals(m_vocals);
        if (status != noErr) {
            stop();
            return status;
        }
        Float64 latency = 0.0;
        UInt32 size = sizeof(latency);
        AudioUnitGetProperty(m_unit, kAudioUnitProperty_Latency, kAudioUnitScope_Global, 0, &latency, &size);
        m_latency = latency;
        for (auto *buffer : {&m_in[0], &m_in[1], &m_out[0], &m_out[1]})
            buffer->assign(maxFrames, 0.0f);
        m_time = {};
        m_time.mFlags = kAudioTimeStampSampleTimeValid;
        return noErr;
    }

    void stop()
    {
        if (m_unit == nullptr)
            return;
        AudioUnitUninitialize(m_unit);
        AudioComponentInstanceDispose(m_unit);
        m_unit = nullptr;
    }

    // 1 leaves the song as recorded. Down to 0 the singer goes, up to 2 the music does.
    OSStatus setVocals(double level)
    {
        m_vocals = std::clamp(level, 0.0, 2.0);
        if (m_unit == nullptr)
            return noErr;
        return AudioUnitSetParameter(m_unit, kAUSoundIsolationParam_WetDryMixPercent,
                                     kAudioUnitScope_Global, 0,
                                     static_cast<AudioUnitParameterValue>(100.0 * (m_vocals - 1.0)), 0);
    }

    double latency() const { return m_latency; }
    float *input(int channel) { return m_in[channel].data(); }
    const float *output(int channel) const { return m_out[channel].data(); }

    // Fill input() with `frames` samples first; the result is in output().
    bool process(UInt32 frames)
    {
        if (m_unit == nullptr || frames > m_maxFrames)
            return false;
        struct {
            AudioBufferList list;
            AudioBuffer second;
        } out;
        out.list.mNumberBuffers = 2;
        out.list.mBuffers[0] = {1, frames * UInt32(sizeof(float)), m_out[0].data()};
        out.list.mBuffers[1] = {1, frames * UInt32(sizeof(float)), m_out[1].data()};
        AudioUnitRenderActionFlags flags = 0;
        const OSStatus status = AudioUnitRender(m_unit, &flags, &m_time, 0, frames, &out.list);
        m_time.mSampleTime += frames;
        if (status != noErr)
            return false;
        // The unit may hand back its own buffers instead of filling ours.
        for (int c = 0; c < 2; ++c) {
            const auto *data = static_cast<const float *>(out.list.mBuffers[c].mData);
            if (data != nullptr && data != m_out[c].data())
                std::copy_n(data, frames, m_out[c].data());
        }
        return true;
    }

private:
    static OSStatus pullInput(void *self, AudioUnitRenderActionFlags *, const AudioTimeStamp *,
                              UInt32, UInt32 frames, AudioBufferList *data)
    {
        const auto *filter = static_cast<const VocalFilter *>(self);
        if (frames > filter->m_maxFrames)
            return kAudioUnitErr_TooManyFramesToProcess;
        for (UInt32 c = 0; c < data->mNumberBuffers && c < 2; ++c) {
            if (data->mBuffers[c].mData == nullptr)
                data->mBuffers[c].mData = const_cast<float *>(filter->m_in[c].data());
            else
                std::copy_n(filter->m_in[c].data(), frames, static_cast<float *>(data->mBuffers[c].mData));
        }
        return noErr;
    }

    AudioUnit m_unit = nullptr;
    AudioTimeStamp m_time = {};
    std::vector<float> m_in[2];
    std::vector<float> m_out[2];
    UInt32 m_maxFrames = 0;
    double m_vocals = 0.0;
    double m_latency = 0.0;
};
