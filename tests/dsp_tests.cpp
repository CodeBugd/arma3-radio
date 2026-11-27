// Checks the per-speaker processing with synthetic tones. No SDK needed.
#include <algorithm>
#include <cmath>
#include <cstdio>
#include <vector>

#include "devices.h"
#include "dsp.h"

using namespace dr;

static int g_failures = 0;
#define CHECK(cond)                                                          \
    do {                                                                     \
        if (!(cond)) {                                                       \
            std::printf("FAIL %s:%d  %s\n", __FILE__, __LINE__, #cond);      \
            ++g_failures;                                                    \
        }                                                                    \
    } while (0)

constexpr int kRate = 48000;
constexpr int kFrame = 960;  // 20 ms, what the SDK delivers at 48 kHz
constexpr double kPi = 3.14159265358979;

static std::vector<int16_t> Tone(double hz, double amp, int channels, int frames, int offset = 0) {
    std::vector<int16_t> v(static_cast<size_t>(frames) * channels);
    for (int i = 0; i < frames; ++i) {
        const auto s = static_cast<int16_t>(std::lrint(amp * 32767.0 * std::sin(2 * kPi * hz * (i + offset) / kRate)));
        for (int c = 0; c < channels; ++c) v[static_cast<size_t>(i) * channels + c] = s;
    }
    return v;
}

static double Rms(const std::vector<int16_t>& v, int channels, int channel) {
    double sum = 0;
    size_t n = 0;
    for (size_t i = channel; i < v.size(); i += channels, ++n) sum += double(v[i]) * v[i];
    return std::sqrt(sum / double(n)) / 32768.0;
}

static std::shared_ptr<Snapshot> Snap(bool inGame, uint64_t id, SpeakerParams p) {
    auto s = std::make_shared<Snapshot>();
    s->inGame = inGame;
    if (id) s->speakers[id] = p;
    return s;
}

// Runs several frames so gain/pan ramps and filters settle; returns the last frame.
static std::vector<int16_t> Settle(Mixer& m, uint64_t id, double hz, int channels, bool& mute, int frames = 10) {
    std::vector<int16_t> buf;
    for (int f = 0; f < frames; ++f) {
        buf = Tone(hz, 0.3, channels, kFrame, f * kFrame);
        m.Process(id, buf.data(), kFrame, kRate, channels, mute);
    }
    return buf;
}

int main() {
    {  // parsing
        uint64_t id = 0;
        SpeakerParams p;
        CHECK(ParseSpeaker("123456789012345678|0.5|-0.25|1|0.75", id, p));
        CHECK(id == 123456789012345678ull);
        CHECK(std::fabs(p.gain - 0.5f) < 1e-6 && std::fabs(p.pan + 0.25f) < 1e-6 && p.radio && std::fabs(p.quality - 0.75f) < 1e-6);
        CHECK(ParseSpeaker("42|3|5|0|1.2e-005", id, p));  // SQF exponent formatting, clamping
        CHECK(p.gain == 2.0f && p.pan == 1.0f && !p.radio);
        CHECK(!ParseSpeaker("42|0.5|0|0", id, p));
        CHECK(!ParseSpeaker("abc|0.5|0|0|1", id, p));
        CHECK(!ParseSpeaker("42|x|0|0|1", id, p));
        CHECK(!ParseSpeaker("0|1|0|0|1", id, p));
    }
    {  // device-name matching and SQF array escaping
        const std::vector<std::string> sdk = {"Speakers (Realtek(R) Audio)", "Microphone (Yeti Stereo Microphone)", "Headset"};
        CHECK(MatchDeviceName("microphone (yeti stereo microphone)", sdk) == 1);  // exact, case-insensitive
        CHECK(MatchDeviceName("Yeti Stereo Microphone", sdk) == 1);               // contained
        CHECK(MatchDeviceName("Headset Microphone (Arctis)", sdk) == 2);          // candidate inside wanted
        CHECK(MatchDeviceName("Nothing like it", sdk) == -1);
        CHECK(MatchDeviceName("", sdk) == -1);
        DeviceLists lists{{"Mic \"A\""}, {"Out 1", "Out 2"}};
        CHECK(ToSqfArray(lists) == "[[\"Mic \"\"A\"\"\"],[\"Out 1\",\"Out 2\"]]");
        CHECK(ToSqfArray(DeviceLists{}) == "[[],[]]");
    }
    {  // out of mission: audio untouched
        Mixer m;
        m.Publish(Snap(false, 0, {}));
        auto buf = Tone(440, 0.3, 2, kFrame);
        const auto orig = buf;
        bool mute = true;
        m.Process(7, buf.data(), kFrame, kRate, 2, mute);
        CHECK(!mute && buf == orig);
    }
    {  // in mission, speaker not in snapshot: silenced
        Mixer m;
        m.Publish(Snap(true, 0, {}));
        auto buf = Tone(440, 0.3, 2, kFrame);
        bool mute = false;
        m.Process(7, buf.data(), kFrame, kRate, 2, mute);
        CHECK(mute && Rms(buf, 2, 0) == 0.0);
    }
    {  // direct, full gain, centred: same level both sides
        Mixer m;
        m.Publish(Snap(true, 7, {1.0f, 0.0f, false, 1.0f}));
        bool mute = true;
        auto out = Settle(m, 7, 440, 2, mute);
        CHECK(!mute);
        CHECK(std::fabs(Rms(out, 2, 0) - 0.3 / std::sqrt(2.0)) < 0.002);
        CHECK(std::fabs(Rms(out, 2, 0) - Rms(out, 2, 1)) < 1e-4);
    }
    {  // direct, hard right: left silent
        Mixer m;
        m.Publish(Snap(true, 7, {1.0f, 1.0f, false, 1.0f}));
        bool mute = true;
        auto out = Settle(m, 7, 440, 2, mute);
        CHECK(Rms(out, 2, 0) < 1e-4 && Rms(out, 2, 1) > 0.2);
    }
    {  // half gain halves the level once settled
        Mixer m;
        m.Publish(Snap(true, 7, {0.5f, 0.0f, false, 1.0f}));
        bool mute = true;
        auto out = Settle(m, 7, 440, 2, mute);
        CHECK(std::fabs(Rms(out, 2, 0) - 0.15 / std::sqrt(2.0)) < 0.002);
    }
    {  // gain ramps (no click): first frame after a jump starts near the old level
        Mixer m;
        m.Publish(Snap(true, 7, {0.01f, 0.0f, false, 1.0f}));
        bool mute = false;
        Settle(m, 7, 440, 1, mute);
        m.Publish(Snap(true, 7, {1.0f, 0.0f, false, 1.0f}));
        auto buf = Tone(440, 0.3, 1, kFrame);
        m.Process(7, buf.data(), kFrame, kRate, 1, mute);
        std::vector<int16_t> head(buf.begin(), buf.begin() + 96), tail(buf.end() - 96, buf.end());
        CHECK(Rms(head, 1, 0) < Rms(tail, 1, 0) * 0.3);
    }
    {  // zero gain from silence: muted
        Mixer m;
        m.Publish(Snap(true, 7, {0.0f, 0.0f, false, 1.0f}));
        auto buf = Tone(440, 0.3, 2, kFrame);
        bool mute = false;
        m.Process(7, buf.data(), kFrame, kRate, 2, mute);
        CHECK(mute);
    }
    {  // radio band-pass: 1 kHz passes, 100 Hz and 8 kHz are cut
        auto level = [](double hz) {
            Mixer m;
            m.Publish(Snap(true, 7, {1.0f, 0.0f, true, 1.0f}));
            bool mute = true;
            auto out = Settle(m, 7, hz, 2, mute, 25);
            return Rms(out, 2, 0);
        };
        const double mid = level(1000), low = level(100), high = level(8000);
        std::printf("radio rms: 100Hz=%.4f 1kHz=%.4f 8kHz=%.4f\n", low, mid, high);
        CHECK(mid > 0.15);
        CHECK(low < mid * 0.15);
        CHECK(high < mid * 0.15);
    }
    {  // radio set to the left ear: right channel silent; centred radio: both sides equal
        Mixer m;
        m.Publish(Snap(true, 7, {1.0f, -1.0f, true, 1.0f}));
        bool mute = true;
        auto out = Settle(m, 7, 1000, 2, mute, 25);
        CHECK(Rms(out, 2, 1) < 1e-4 && Rms(out, 2, 0) > 0.15);
        Mixer c;
        c.Publish(Snap(true, 7, {1.0f, 0.0f, true, 1.0f}));
        auto both = Settle(c, 7, 1000, 2, mute, 25);
        CHECK(std::fabs(Rms(both, 2, 0) - Rms(both, 2, 1)) < 1e-4);
    }
    {  // muffle: optional 6th field; a fully muffled voice loses its highs but keeps its lows
        uint64_t id = 0;
        SpeakerParams p;
        CHECK(ParseSpeaker("42|1|0|0|1|0.75", id, p) && std::fabs(p.muffle - 0.75f) < 1e-6);
        CHECK(ParseSpeaker("42|1|0|0|1", id, p) && p.muffle == 0.0f);
        CHECK(!ParseSpeaker("42|1|0|0|1|x", id, p));
        auto level = [](double hz, float muffle) {
            Mixer m;
            m.Publish(Snap(true, 7, {1.0f, 0.0f, false, 1.0f, muffle}));
            bool mute = true;
            auto out = Settle(m, 7, hz, 2, mute, 25);
            return Rms(out, 2, 0);
        };
        const double clearHigh = level(3000, 0), mutedHigh = level(3000, 1), mutedLow = level(200, 1);
        std::printf("muffle: 3kHz clear=%.4f muffled=%.4f, 200Hz muffled=%.4f\n", clearHigh, mutedHigh, mutedLow);
        CHECK(mutedHigh < clearHigh * 0.1);
        CHECK(mutedLow > 0.15);
    }
    {  // poor radio signal adds audible noise even to a band-centre tone
        auto noiseLevel = [](float quality) {
            Mixer m;
            m.Publish(Snap(true, 7, {1.0f, 0.0f, true, quality}));
            bool mute = true;
            std::vector<int16_t> buf;
            for (int f = 0; f < 25; ++f) {
                buf.assign(kFrame * 2, 0);  // silent input: only noise remains
                m.Process(7, buf.data(), kFrame, kRate, 2, mute);
            }
            return Rms(buf, 2, 0);
        };
        const double clean = noiseLevel(1.0f), poor = noiseLevel(0.1f);
        std::printf("radio noise: q=1.0 %.4f  q=0.1 %.4f\n", clean, poor);
        CHECK(poor > clean * 5);
    }

    // ---- 0.16: distance sound, room echo ----
    {  // parsing the new fields
        uint64_t id = 0;
        SpeakerParams p;
        CHECK(ParseSpeaker("7|1|0|0|1|0|0.5", id, p) && p.reverb == 0.5f);
        CHECK(!ParseSpeaker("7|1|0|0|1|0|0.5|0.3", id, p));  // too many fields
    }
    {  // weak radio signal: the band narrows. Measured as the strength of the tone itself (Goertzel), 2.8 kHz
       // relative to 1 kHz, because the radio's soft clipping evens out plain loudness.
        auto mag = [](float q, double hz) {
            Mixer m;
            SpeakerParams p;
            p.gain = 1; p.radio = true; p.quality = q;
            m.Publish(Snap(true, 1, p));
            bool mute = false;
            double re = 0, im = 0;
            for (int f = 0; f < 40; ++f) {
                auto buf = Tone(hz, 0.05, 2, kFrame, f * kFrame);
                m.Process(1, buf.data(), kFrame, kRate, 2, mute);
                if (f < 20) continue;
                for (int i = 0; i < kFrame; ++i) {
                    const double t = 2 * kPi * hz * (f * kFrame + i) / kRate;
                    re += buf[2 * i] * std::cos(t);
                    im += buf[2 * i] * std::sin(t);
                }
            }
            return std::sqrt(re * re + im * im);
        };
        const double clean = mag(1.0f, 2800) / mag(1.0f, 1000), weak = mag(0.2f, 2800) / mag(0.2f, 1000);
        std::printf("radio 2.8 kHz vs 1 kHz: q=1.0 %.3f  q=0.2 %.3f\n", clean, weak);
        CHECK(weak < clean * 0.75);
    }
    {  // edge of range: the voice drops out now and then (some 20 ms frames lose the tone)
        Mixer m;
        SpeakerParams p;
        p.gain = 1; p.radio = true; p.quality = 0.15f;
        m.Publish(Snap(true, 1, p));
        bool mute = false;
        std::vector<double> lv;
        for (int f = 0; f < 300; ++f) {
            auto buf = Tone(1000, 0.4, 2, kFrame, f * kFrame);
            m.Process(1, buf.data(), kFrame, kRate, 2, mute);
            lv.push_back(Rms(buf, 2, 0));
        }
        std::vector<double> sorted = lv;
        std::sort(sorted.begin(), sorted.end());
        const double median = sorted[sorted.size() / 2], low = sorted[sorted.size() / 20];
        std::printf("edge of range: median frame %.3f, quietest 5%% %.3f\n", median, low);
        CHECK(low < median * 0.6);
        // a clean signal never drops out
        Mixer c;
        p.quality = 1.0f;
        c.Publish(Snap(true, 1, p));
        std::vector<double> cl;
        for (int f = 0; f < 300; ++f) {
            auto buf = Tone(1000, 0.4, 2, kFrame, f * kFrame);
            c.Process(1, buf.data(), kFrame, kRate, 2, mute);
            if (f > 5) cl.push_back(Rms(buf, 2, 0));
        }
        std::sort(cl.begin(), cl.end());
        CHECK(cl.front() > cl[cl.size() / 2] * 0.9);
    }
    {  // room echo: after a short burst stops, an indoor voice rings on; an outdoor one doesn't
        auto tail = [](float reverb) {
            Mixer m;
            SpeakerParams p;
            p.gain = 1; p.reverb = reverb;
            m.Publish(Snap(true, 1, p));
            bool mute = false;
            for (int f = 0; f < 5; ++f) { auto b = Tone(500, 0.4, 2, kFrame, f * kFrame); m.Process(1, b.data(), kFrame, kRate, 2, mute); }
            std::vector<int16_t> quiet(kFrame * 2, 0);
            m.Process(1, quiet.data(), kFrame, kRate, 2, mute);  // first silent frame after the burst
            return Rms(quiet, 2, 0);
        };
        const double dry = tail(0.0f), wet = tail(1.0f);
        std::printf("room echo tail: outdoors %.4f, indoors %.4f\n", dry, wet);
        CHECK(dry < 0.001 && wet > 0.01);
    }
    std::printf(g_failures ? "%d FAILED\n" : "all dsp tests passed\n", g_failures);
    return g_failures ? 1 : 0;
}
