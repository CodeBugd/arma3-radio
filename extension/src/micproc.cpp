#include "micproc.h"

#include <algorithm>
#include <cmath>
#include <cstring>

extern "C" {
#include <rnnoise.h>
#include <speex/speex_echo.h>
#include <speex/speex_preprocess.h>
}

namespace dr {
namespace {

constexpr int kBlock = 480;           // 10 ms at 48 kHz: RNNoise's and our Speex block size
constexpr int kEchoTail = 48000 / 5;  // 200 ms of echo path (speaker -> room -> mic, plus buffering)

}  // namespace

MicProcessor::MicProcessor() {
    rnn_ = rnnoise_create(nullptr);
    std::lock_guard<std::mutex> lock(mu_);
    Rebuild();
}

MicProcessor::~MicProcessor() {
    if (rnn_) rnnoise_destroy(rnn_);
    if (pp_) speex_preprocess_state_destroy(pp_);
    if (aec_) speex_echo_state_destroy(aec_);
}

void MicProcessor::SetEchoCancellation(bool on) {
    std::lock_guard<std::mutex> lock(mu_);
    if (echo_ == on) return;
    echo_ = on;
    Rebuild();
}

void MicProcessor::SetAutoGain(bool on) {
    std::lock_guard<std::mutex> lock(mu_);
    if (agc_ == on) return;
    agc_ = on;
    Rebuild();
}

void MicProcessor::Rebuild() {
    if (pp_) { speex_preprocess_state_destroy(pp_); pp_ = nullptr; }
    if (aec_) { speex_echo_state_destroy(aec_); aec_ = nullptr; }
    play_.clear();
    if (echo_) {
        aec_ = speex_echo_state_init(kBlock, kEchoTail);
        int rate = 48000;
        speex_echo_ctl(aec_, SPEEX_ECHO_SET_SAMPLING_RATE, &rate);
    }
    if (echo_ || agc_) {
        pp_ = speex_preprocess_state_init(kBlock, 48000);
        int off = 0, on = 1;
        speex_preprocess_ctl(pp_, SPEEX_PREPROCESS_SET_DENOISE, &off);  // RNNoise does that, better
        speex_preprocess_ctl(pp_, SPEEX_PREPROCESS_SET_DEREVERB, &off);
        speex_preprocess_ctl(pp_, SPEEX_PREPROCESS_SET_AGC, agc_ ? &on : &off);
        if (agc_) {
            float level = 12000.0f;  // target speech level (int16 scale)
            int maxGain = 18;        // dB: quiet mics come up, background doesn't explode
            int incr = 6, decr = -30;
            speex_preprocess_ctl(pp_, SPEEX_PREPROCESS_SET_AGC_LEVEL, &level);
            speex_preprocess_ctl(pp_, SPEEX_PREPROCESS_SET_AGC_MAX_GAIN, &maxGain);
            speex_preprocess_ctl(pp_, SPEEX_PREPROCESS_SET_AGC_INCREMENT, &incr);
            speex_preprocess_ctl(pp_, SPEEX_PREPROCESS_SET_AGC_DECREMENT, &decr);
        }
        if (aec_) speex_preprocess_ctl(pp_, SPEEX_PREPROCESS_SET_ECHO_STATE, aec_);  // residual echo
    }
}

void MicProcessor::OnPlayback(const int16_t* stereo, size_t frames) {
    std::lock_guard<std::mutex> lock(mu_);
    if (!aec_) return;
    for (size_t i = 0; i < frames; ++i) {
        play_.push_back(int16_t((int(stereo[2 * i]) + stereo[2 * i + 1]) / 2));
        if (int(play_.size()) == kBlock) {
            speex_echo_playback(aec_, play_.data());
            play_.clear();
        }
    }
}

float MicProcessor::Process(int16_t* frame) {
    std::lock_guard<std::mutex> lock(mu_);
    float speech = 0.0f;
    int16_t clean[kBlock];
    float f[kBlock];
    for (int half = 0; half < 2; ++half) {
        int16_t* x = frame + half * kBlock;
        if (aec_) {
            speex_echo_capture(aec_, x, clean);
            std::memcpy(x, clean, sizeof clean);
        }
        if (rnn_) {
            for (int i = 0; i < kBlock; ++i) f[i] = x[i];  // RNNoise works on int16-scale floats
            const float p = rnnoise_process_frame(rnn_, f, f);
            speech = std::max(speech, p);
            if (noise_) {
                for (int i = 0; i < kBlock; ++i) x[i] = int16_t(std::clamp(std::lrint(f[i]), -32768L, 32767L));
            }
        }
        if (pp_) speex_preprocess_run(pp_, x);
    }
    return speech;
}

}  // namespace dr
