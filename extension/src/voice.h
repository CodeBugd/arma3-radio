// The player's side of server-run voice: microphone -> Opus -> UDP to the relay on the Arma server,
// and voice from the relay -> jitter buffer -> Opus decode -> the radio/proximity effects (Mixer) ->
// speakers. Arma's main thread only calls the small methods below; the network and the two audio
// streams each run on their own thread.
#pragma once

#include <cstdint>
#include <string>

#include "dsp.h"

namespace dr {

class VoiceClient {
public:
    static VoiceClient& Instance();  // leaked on purpose: joining threads during DLL unload deadlocks
    VoiceClient();                   // the tests make several; the game uses Instance()

    // Opens the microphone and speakers (unless audio is off, for the tests). Idempotent. "" = OK.
    std::string Start(bool withAudio = true);

    // Connect to the server's relay with the id + token the server gave us in game.
    std::string Join(const std::string& host, uint16_t port, uint32_t voiceId, const std::string& tokenHex);
    void Leave();
    // Mission ended: stop sending and hearing until the next Join.
    void Standby();

    // Keys: input_device, output_device (Windows names, "" = default), input_volume 0..100,
    // output_volume 0..200, voice_mode (vad|ptt), vad_auto (0/1), vad_threshold -100..0.
    // Discord-only keys (echo_cancellation, noise_suppression, agc, krisp) are accepted and ignored.
    std::string SetAudio(const std::string& key, const std::string& value);
    void SetPtt(bool active);
    // Echo test: the server sends our own voice back to us, heard plainly (or as a radio).
    void SetEcho(bool on, bool radio);
    // Radio check: play our own last words (up to ~4 s of speech, after the mic clean-up) back to us only,
    // as a radio (or plain). Nothing is sent. Returns how many seconds will play (0 = nothing recorded).
    float RadioCheck(bool radio);
    // Encrypted traffic we can't read (side encryption): play scrambled-data noise in radio slot 0..1
    // (0 = handheld, 1 = long range) through the radio effect. gain 0 = off.
    void SetGarble(int slot, float gain, float pan, float quality);

    float MicLevelDb() const;
    // Voice ids heard in the last 300 ms (and ours while sending), comma-separated. For lip movement.
    std::string Speaking() const;
    // idle | ready | joining | in_call | standby | error:<text>
    std::string Status() const;
    std::string MyId() const;  // our voice id, "" before Join
    // Debug line for the log / SQF: packets in/out, lost, streams.
    std::string Stats() const;

    Mixer& GetMixer() { return mixer_; }

    // ---- For the tests (and the audio threads): feed microphone audio / pull the mix ----
    void OnCapture(const int16_t* mono48k, size_t frames);
    void MixOut(int16_t* stereo48k, size_t frames);

private:
    struct Impl;
    Impl* impl_ = nullptr;
    Mixer mixer_;
};

}  // namespace dr
