// Per-speaker voice processing for Discord Social SDK received-audio frames.
// The SDK lets us modify each decoded frame in place before Discord plays it,
// so all "radio" behaviour happens here: distance gain, stereo pan, and a
// band-limited, noisy, clipped radio voice.
#pragma once

#include <atomic>
#include <cstdint>
#include <memory>
#include <mutex>
#include <random>
#include <string>
#include <unordered_map>
#include <vector>

namespace dr {

// What the game says about one remote speaker, from this listener's point of view.
struct SpeakerParams {
    float gain = 0.0f;     // 0..2, loudness (distance falloff x player's volume setting)
    float pan = 0.0f;      // -1 (left) .. +1 (right): direction, or the radio's ear setting
    bool radio = false;    // heard through the radio instead of directly
    float quality = 1.0f;  // 0..1 radio signal quality (1 = clean)
    float muffle = 0.0f;   // 0..1 how muffled (walls, closed vehicles): low-pass from ~8 kHz down to ~500 Hz
    float reverb = 0.0f;   // 0..1 room echo (speaker indoors), direct voice only
};

struct Snapshot {
    bool inGame = false;  // false = pass audio through untouched (menus, briefing)
    std::unordered_map<uint64_t, SpeakerParams> speakers;
};

// Parses one "voiceId|gain|pan|radio|quality[|muffle[|reverb]]" entry sent from SQF.
bool ParseSpeaker(const std::string& entry, uint64_t& userId, SpeakerParams& out);

class Mixer {
public:
    Mixer();

    // Called from the game thread whenever positions are recomputed.
    void Publish(std::shared_ptr<const Snapshot> snapshot);
    std::shared_ptr<const Snapshot> Current() const;

    // Called from the SDK's audio thread for each decoded remote frame.
    void Process(uint64_t userId, int16_t* data, uint64_t samplesPerChannel,
                 int32_t sampleRate, uint64_t channels, bool& outShouldMute);
    // Same, with the settings given directly (echo test: our own voice back from the server).
    void ProcessWith(uint64_t userId, const SpeakerParams& p, int16_t* data, uint64_t samplesPerChannel,
                     int32_t sampleRate, uint64_t channels, bool& outShouldMute);

private:
    struct Biquad {
        float b0 = 1, b1 = 0, b2 = 0, a1 = 0, a2 = 0;
        float z1 = 0, z2 = 0;
        float Run(float x) {
            float y = b0 * x + z1;
            z1 = b1 * x - a1 * y + z2;
            z2 = b2 * x - a2 * y;
            return y;
        }
        void Reset() { z1 = z2 = 0; }
    };

    struct VoiceState {
        float gain = 0.0f;
        float pan = 0.0f;
        bool wasRadio = false;
        int32_t rate = 0;
        Biquad hp1, hp2, lp1, lp2;  // radio band: two cascaded 2nd-order stages each side
        Biquad mf1, mf2;            // muffle low-pass
        float muffleSet = -1.0f;    // muffle amount the mf filters are designed for
        float bandSet = -1.0f;      // radio quality the band filters are designed for
        // Radio at the edge of range: slow fading and short dropouts.
        float fadePhase = 0.0f;
        int dropout = 0;            // samples of dropout left
        // Small room echo (comb + all-pass reverb, mono).
        std::vector<float> comb[4], allp[2];
        size_t combPos[4] = {}, allpPos[2] = {};
        float combLow[4] = {};
    };

    void Configure(VoiceState& s, int32_t rate);
    void DesignBand(VoiceState& s, float quality, bool reset);
    float Reverb(VoiceState& s, float x);
    void ProcessLocked(uint64_t userId, const SpeakerParams& p, int16_t* data, uint64_t samplesPerChannel,
                       int32_t sampleRate, uint64_t channels, bool& outShouldMute);

    std::atomic<std::shared_ptr<const Snapshot>> snapshot_;
    std::mutex stateMutex_;  // audio-thread state; uncontended in practice
    std::unordered_map<uint64_t, VoiceState> states_;
    std::minstd_rand rng_;
    std::vector<float> mono_;
};

}  // namespace dr
