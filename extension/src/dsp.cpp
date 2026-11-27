#include "dsp.h"

#include <algorithm>
#include <cmath>
#include <cstdlib>
#include <cstring>

namespace dr {
namespace {

constexpr float kPi = 3.14159265358979f;
constexpr float kSilent = 0.0005f;
constexpr float kRadioLowCut = 300.0f;    // Hz
constexpr float kRadioHighCut = 3200.0f;  // Hz

float Clamp(float v, float lo, float hi) { return std::min(hi, std::max(lo, v)); }

void DesignHighPass(float rate, float freq, float& b0, float& b1, float& b2, float& a1, float& a2) {
    const float w0 = 2.0f * kPi * freq / rate;
    const float alpha = std::sin(w0) / (2.0f * 0.7071f);
    const float c = std::cos(w0);
    const float a0 = 1.0f + alpha;
    b0 = ((1.0f + c) / 2.0f) / a0;
    b1 = (-(1.0f + c)) / a0;
    b2 = ((1.0f + c) / 2.0f) / a0;
    a1 = (-2.0f * c) / a0;
    a2 = (1.0f - alpha) / a0;
}

void DesignLowPass(float rate, float freq, float& b0, float& b1, float& b2, float& a1, float& a2) {
    const float w0 = 2.0f * kPi * freq / rate;
    const float alpha = std::sin(w0) / (2.0f * 0.7071f);
    const float c = std::cos(w0);
    const float a0 = 1.0f + alpha;
    b0 = ((1.0f - c) / 2.0f) / a0;
    b1 = (1.0f - c) / a0;
    b2 = ((1.0f - c) / 2.0f) / a0;
    a1 = (-2.0f * c) / a0;
    a2 = (1.0f - alpha) / a0;
}

bool ParseFloat(const std::string& s, float& out) {
    if (s.empty()) return false;
    char* end = nullptr;
    const double v = std::strtod(s.c_str(), &end);
    if (end == s.c_str() || *end != '\0' || !std::isfinite(v)) return false;
    out = static_cast<float>(v);
    return true;
}

}  // namespace

bool ParseSpeaker(const std::string& entry, uint64_t& userId, SpeakerParams& out) {
    std::vector<std::string> parts;
    size_t start = 0;
    while (true) {
        const size_t bar = entry.find('|', start);
        parts.push_back(entry.substr(start, bar == std::string::npos ? std::string::npos : bar - start));
        if (bar == std::string::npos) break;
        start = bar + 1;
    }
    if (parts.size() < 5 || parts.size() > 7 || parts[0].empty()) return false;

    char* end = nullptr;
    const unsigned long long id = std::strtoull(parts[0].c_str(), &end, 10);
    if (*end != '\0' || id == 0) return false;

    float gain, pan, radio, quality;
    float extra[2] = {0.0f, 0.0f};  // muffle, reverb
    if (!ParseFloat(parts[1], gain) || !ParseFloat(parts[2], pan) ||
        !ParseFloat(parts[3], radio) || !ParseFloat(parts[4], quality)) {
        return false;
    }
    for (size_t i = 5; i < parts.size(); ++i) {
        if (!ParseFloat(parts[i], extra[i - 5])) return false;
    }
    out.muffle = Clamp(extra[0], 0.0f, 1.0f);
    out.reverb = Clamp(extra[1], 0.0f, 1.0f);
    userId = id;
    out.gain = Clamp(gain, 0.0f, 2.0f);  // >1 = player boosted that voice type in settings
    out.pan = Clamp(pan, -1.0f, 1.0f);
    out.radio = radio >= 0.5f;
    out.quality = Clamp(quality, 0.0f, 1.0f);
    return true;
}

Mixer::Mixer() : rng_(0x5eed) { snapshot_.store(std::make_shared<const Snapshot>()); }

void Mixer::Publish(std::shared_ptr<const Snapshot> snapshot) { snapshot_.store(std::move(snapshot)); }

std::shared_ptr<const Snapshot> Mixer::Current() const { return snapshot_.load(); }

// Radio band: 300 Hz - 3.2 kHz when clean, narrowing to about 550 Hz - 2.1 kHz as the signal gets weak
// (far away, behind hills, jammed) - the thin, distant radio sound.
void Mixer::DesignBand(VoiceState& s, float quality, bool reset) {
    const float r = static_cast<float>(s.rate);
    const float lo = kRadioLowCut + (1.0f - quality) * 250.0f;
    const float hi = std::min(kRadioHighCut - (1.0f - quality) * 1100.0f, r * 0.45f);
    for (Biquad* hp : {&s.hp1, &s.hp2}) {
        DesignHighPass(r, lo, hp->b0, hp->b1, hp->b2, hp->a1, hp->a2);
        if (reset) hp->Reset();
    }
    for (Biquad* lp : {&s.lp1, &s.lp2}) {
        DesignLowPass(r, hi, lp->b0, lp->b1, lp->b2, lp->a1, lp->a2);
        if (reset) lp->Reset();
    }
    s.bandSet = quality;
}

void Mixer::Configure(VoiceState& s, int32_t rate) {
    s.rate = rate;
    DesignBand(s, 1.0f, true);
    s.muffleSet = -1.0f;  // redesign the muffle filter for the new rate
    // Room echo: Freeverb-style comb lengths (tuned at 44.1 kHz), scaled to this rate; short = a room, not a hall.
    const float scale = static_cast<float>(rate) / 44100.0f * 0.7f;
    const int combLen[4] = {1116, 1188, 1277, 1356};
    const int allLen[2] = {556, 441};
    for (int i = 0; i < 4; ++i) { s.comb[i].assign(static_cast<size_t>(combLen[i] * scale), 0.0f); s.combPos[i] = 0; s.combLow[i] = 0; }
    for (int i = 0; i < 2; ++i) { s.allp[i].assign(static_cast<size_t>(allLen[i] * scale), 0.0f); s.allpPos[i] = 0; }
}

float Mixer::Reverb(VoiceState& s, float x) {
    float out = 0.0f;
    for (int i = 0; i < 4; ++i) {
        std::vector<float>& buf = s.comb[i];
        const float y = buf[s.combPos[i]];
        s.combLow[i] = y * 0.7f + s.combLow[i] * 0.3f;  // damping: duller tail
        buf[s.combPos[i]] = x + s.combLow[i] * 0.72f;
        if (++s.combPos[i] >= buf.size()) s.combPos[i] = 0;
        out += y;
    }
    out *= 0.25f;
    for (int i = 0; i < 2; ++i) {
        std::vector<float>& buf = s.allp[i];
        const float b = buf[s.allpPos[i]];
        buf[s.allpPos[i]] = out + b * 0.5f;
        out = b - out;
        if (++s.allpPos[i] >= buf.size()) s.allpPos[i] = 0;
    }
    return out;
}

void Mixer::Process(uint64_t userId, int16_t* data, uint64_t samplesPerChannel,
                    int32_t sampleRate, uint64_t channels, bool& outShouldMute) {
    outShouldMute = false;
    if (data == nullptr || samplesPerChannel == 0 || channels == 0 || sampleRate <= 0) return;

    const std::shared_ptr<const Snapshot> snap = snapshot_.load();
    if (!snap || !snap->inGame) return;  // menus/briefing: plain Discord voice

    const size_t total = static_cast<size_t>(samplesPerChannel * channels);
    const auto found = snap->speakers.find(userId);

    std::lock_guard<std::mutex> lock(stateMutex_);
    if (found == snap->speakers.end()) {
        // Lobby member with no in-game unit (or not in range of anything): silent.
        std::memset(data, 0, total * sizeof(int16_t));
        outShouldMute = true;
        states_.erase(userId);
        return;
    }

    ProcessLocked(userId, found->second, data, samplesPerChannel, sampleRate, channels, outShouldMute);
}

void Mixer::ProcessWith(uint64_t userId, const SpeakerParams& p, int16_t* data, uint64_t samplesPerChannel,
                        int32_t sampleRate, uint64_t channels, bool& outShouldMute) {
    outShouldMute = false;
    if (data == nullptr || samplesPerChannel == 0 || channels == 0 || sampleRate <= 0) return;
    std::lock_guard<std::mutex> lock(stateMutex_);
    ProcessLocked(userId, p, data, samplesPerChannel, sampleRate, channels, outShouldMute);
}

void Mixer::ProcessLocked(uint64_t userId, const SpeakerParams& p, int16_t* data, uint64_t samplesPerChannel,
                          int32_t sampleRate, uint64_t channels, bool& outShouldMute) {
    const size_t total = static_cast<size_t>(samplesPerChannel * channels);
    VoiceState& s = states_[userId];
    if (s.rate != sampleRate) Configure(s, sampleRate);
    if (p.radio != s.wasRadio) {
        s.hp1.Reset(); s.hp2.Reset(); s.lp1.Reset(); s.lp2.Reset();
        s.wasRadio = p.radio;
        s.pan = p.pan;  // don't sweep the pan when switching path
    }

    const float targetGain = p.gain;
    if (targetGain < kSilent && s.gain < kSilent) {
        std::memset(data, 0, total * sizeof(int16_t));
        outShouldMute = true;
        s.gain = 0.0f;
        return;
    }

    const size_t n = static_cast<size_t>(samplesPerChannel);
    const size_t ch = static_cast<size_t>(channels);
    if (mono_.size() < n) mono_.resize(n);
    for (size_t i = 0; i < n; ++i) {
        float sum = 0.0f;
        for (size_t c = 0; c < ch; ++c) sum += data[i * ch + c];
        mono_[i] = sum / (32768.0f * static_cast<float>(ch));
    }

    const float q = p.quality;
    const float noiseAmp = 0.008f + (1.0f - q) * (1.0f - q) * 0.20f;
    const float drive = 2.0f + (1.0f - q) * 4.0f;
    const float driveNorm = 1.0f / std::tanh(drive);
    std::uniform_real_distribution<float> noise(-1.0f, 1.0f);
    std::uniform_real_distribution<float> unit(0.0f, 1.0f);
    const float fs = static_cast<float>(sampleRate);
    if (p.radio && std::fabs(q - s.bandSet) > 0.04f) DesignBand(s, q, false);

    // Weak signal: slow fading (deeper the weaker) and, below 40 %, short dropouts where the voice
    // breaks up into static - more often the closer to the edge of range.
    const float weakSig = p.radio ? (1.0f - q) : 0.0f;
    const float fadeDepth = weakSig * weakSig * 0.6f;
    if (p.radio && s.dropout <= 0 && q < 0.4f && unit(rng_) < (0.4f - q) * 0.6f) {
        s.dropout = static_cast<int>(fs * (0.04f + unit(rng_) * 0.10f));
    }
    const float fadeStep = 2.0f * 3.14159265f * (0.6f + unit(rng_) * 0.4f) / fs;

    const float muffleAmt = p.muffle;
    const float reverbWet = p.radio ? 0.0f : p.reverb * 0.45f;

    // Muffle: cutoff slides from 8 kHz (barely there) to 500 Hz (through a wall / hull).
    const bool muffled = muffleAmt > 0.01f;
    if (muffled && std::fabs(muffleAmt - s.muffleSet) > 0.01f) {
        const float cutoff = std::min(8000.0f * std::pow(500.0f / 8000.0f, muffleAmt), static_cast<float>(sampleRate) * 0.45f);
        const bool fresh = s.muffleSet < 0.0f;
        for (Biquad* f : {&s.mf1, &s.mf2}) {
            DesignLowPass(static_cast<float>(sampleRate), cutoff, f->b0, f->b1, f->b2, f->a1, f->a2);
            if (fresh) f->Reset();
        }
        s.muffleSet = muffleAmt;
    } else if (!muffled) {
        s.muffleSet = -1.0f;
    }

    const float startGain = s.gain;
    const float startPan = s.pan;
    for (size_t i = 0; i < n; ++i) {
        const float t = static_cast<float>(i + 1) / static_cast<float>(n);
        const float g = startGain + (targetGain - startGain) * t;  // de-zipper ramp
        float x = mono_[i];
        if (p.radio) {
            float voice = x;
            if (fadeDepth > 0.0f) {
                s.fadePhase += fadeStep;
                if (s.fadePhase > 6.2831853f) s.fadePhase -= 6.2831853f;
                voice *= 1.0f - fadeDepth * (0.5f + 0.5f * std::sin(s.fadePhase));
            }
            if (s.dropout > 0) { voice = 0.0f; --s.dropout; }
            x = voice + noise(rng_) * (s.dropout > 0 ? noiseAmp * 2.5f : noiseAmp);
            x = s.lp2.Run(s.lp1.Run(s.hp2.Run(s.hp1.Run(x))));
            x = std::tanh(x * drive) * driveNorm;
        } else {
            if (muffled) x = s.mf2.Run(s.mf1.Run(x));
            if (reverbWet > 0.0f) x = x * (1.0f - reverbWet * 0.4f) + Reverb(s, x) * reverbWet;
        }
        // Direct voice: pan = where they are. Radio: pan = which ear that radio is set to.
        const float pan = startPan + (p.pan - startPan) * t;
        const float left = x * g * std::min(1.0f, 1.0f - pan);
        const float right = x * g * std::min(1.0f, 1.0f + pan);
        for (size_t c = 0; c < ch; ++c) {
            float v = (ch >= 2 && c == 0) ? left : (ch >= 2 && c == 1) ? right : (left + right) * 0.5f;
            if (ch == 1) v = x * g;  // mono output: no panning possible
            data[i * ch + c] = static_cast<int16_t>(std::lrint(Clamp(v, -1.0f, 1.0f) * 32767.0f));
        }
    }
    s.gain = targetGain;
    s.pan = p.pan;
}

}  // namespace dr
