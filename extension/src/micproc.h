// Cleans up the microphone before it's sent, 20 ms at a time (48 kHz mono):
//   1. echo cancellation (SpeexDSP): removes other players' voices that our speakers play into the mic
//      (only matters for open speakers; off by default)
//   2. noise suppression (RNNoise): removes fans, keyboards, hum. RNNoise also says how likely each
//      frame is speech, which drives automatic voice activation even when suppression is off.
//   3. automatic gain (SpeexDSP): evens out quiet and loud mics
#pragma once

#include <cstdint>
#include <mutex>
#include <vector>

struct DenoiseState;
struct SpeexEchoState_;
struct SpeexPreprocessState_;

namespace dr {

class MicProcessor {
public:
    MicProcessor();
    ~MicProcessor();
    MicProcessor(const MicProcessor&) = delete;
    MicProcessor& operator=(const MicProcessor&) = delete;

    void SetNoiseSuppression(bool on) { noise_ = on; }
    void SetEchoCancellation(bool on);
    void SetAutoGain(bool on);

    // What we're playing to the speakers (render thread), 48 kHz stereo. Echo cancellation's reference.
    void OnPlayback(const int16_t* stereo, size_t frames);

    // One 20 ms frame (960 samples), processed in place (capture thread). Returns the speech probability
    // 0..1 (the higher of its two 10 ms halves).
    float Process(int16_t* frame);

private:
    std::mutex mu_;
    bool noise_ = true;
    bool echo_ = false;
    bool agc_ = true;
    DenoiseState* rnn_ = nullptr;
    SpeexEchoState_* aec_ = nullptr;
    SpeexPreprocessState_* pp_ = nullptr;  // AGC + residual echo suppression
    std::vector<int16_t> play_;            // mono far-end samples waiting to fill a 10 ms block
    void Rebuild();                        // (re)create the Speex states for the current options; mu_ held
};

}  // namespace dr
