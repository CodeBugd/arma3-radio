// Synthesises the radio's click/squelch sounds (all original, nothing sampled) as
// 16-bit mono WAVs. build_mod.ps1 runs it, converts the WAVs to Arma's .wss and packs them.
//
//   gen_sounds <output folder>
//
//   radio_tx_on   you pressed the radio key: click + rising two-tone chirp
//   radio_tx_off  you released it: click + falling chirp
//   radio_rx_on   someone on your channel keyed up: squelch-open crackle
//   radio_rx_off  they let go: short beep + static tail (squelch closing)
//   lr_*          the same four for the manpack (long range): lower, darker, different rhythm
#include <algorithm>
#include <cmath>
#include <cstdint>
#include <cstdio>
#include <filesystem>
#include <fstream>
#include <random>
#include <string>
#include <vector>

namespace {

constexpr int kRate = 44100;
constexpr double kPi = 3.14159265358979;

struct Biquad {
    double b0 = 1, b1 = 0, b2 = 0, a1 = 0, a2 = 0, z1 = 0, z2 = 0;
    static Biquad Make(bool high, double freq) {
        Biquad f;
        const double w0 = 2 * kPi * freq / kRate, alpha = std::sin(w0) / (2 * 0.7071), c = std::cos(w0), a0 = 1 + alpha;
        f.b0 = (high ? (1 + c) / 2 : (1 - c) / 2) / a0;
        f.b1 = (high ? -(1 + c) : (1 - c)) / a0;
        f.b2 = f.b0;
        f.a1 = -2 * c / a0;
        f.a2 = (1 - alpha) / a0;
        return f;
    }
    double Run(double x) {
        const double y = b0 * x + z1;
        z1 = b1 * x - a1 * y + z2;
        z2 = b2 * x - a2 * y;
        return y;
    }
};

using Buf = std::vector<double>;
std::minstd_rand g_rng(1234);

size_t Samples(double ms) { return static_cast<size_t>(ms * kRate / 1000.0); }

// Linear fade in/out over `ms` at both ends, so nothing pops.
void Fade(Buf& b, double ms) {
    const size_t n = std::min(Samples(ms), b.size() / 2);
    for (size_t i = 0; i < n; ++i) {
        const double g = double(i) / n;
        b[i] *= g;
        b[b.size() - 1 - i] *= g;
    }
}

Buf Tone(double hz, double ms, double amp) {
    Buf b(Samples(ms));
    for (size_t i = 0; i < b.size(); ++i) b[i] = amp * std::sin(2 * kPi * hz * i / kRate);
    Fade(b, 3);
    return b;
}

Buf Noise(double ms, double amp, double decayMs) {
    std::uniform_real_distribution<double> u(-1, 1);
    Buf b(Samples(ms));
    for (size_t i = 0; i < b.size(); ++i) {
        const double env = decayMs > 0 ? std::exp(-double(i) / Samples(decayMs)) : 1.0;
        b[i] = amp * env * u(g_rng);
    }
    Fade(b, 2);
    return b;
}

// The "tk" of a push-to-talk switch: a very short decaying burst.
Buf Click(double amp) {
    std::uniform_real_distribution<double> u(-1, 1);
    Buf b(Samples(6));
    for (size_t i = 0; i < b.size(); ++i) b[i] = amp * std::exp(-double(i) / Samples(0.8)) * u(g_rng);
    return b;
}

Buf Cat(std::initializer_list<Buf> parts) {
    Buf out;
    for (const Buf& p : parts) out.insert(out.end(), p.begin(), p.end());
    return out;
}

void Mix(Buf& into, const Buf& add, size_t at = 0) {
    if (into.size() < at + add.size()) into.resize(at + add.size(), 0.0);
    for (size_t i = 0; i < add.size(); ++i) into[at + i] += add[i];
}

// Same voice band as the in-game radio effect, plus gentle clipping, then normalise.
// The manpack uses a lower top end (darker, "bigger" radio) to sound different.
Buf Radio(Buf b, double peak, double highCut = 3200) {
    Biquad h1 = Biquad::Make(true, 300), h2 = Biquad::Make(true, 300);
    Biquad l1 = Biquad::Make(false, highCut), l2 = Biquad::Make(false, highCut);
    for (double& x : b) x = std::tanh(2.0 * l2.Run(l1.Run(h2.Run(h1.Run(x)))));
    double m = 1e-9;
    for (double x : b) m = std::max(m, std::fabs(x));
    for (double& x : b) x *= peak / m;
    Fade(b, 2);
    return b;
}

bool WriteWav(const std::filesystem::path& file, const Buf& b) {
    std::ofstream f(file, std::ios::binary);
    if (!f) return false;
    auto u32 = [&](uint32_t v) { f.write(reinterpret_cast<const char*>(&v), 4); };
    auto u16 = [&](uint16_t v) { f.write(reinterpret_cast<const char*>(&v), 2); };
    const uint32_t bytes = static_cast<uint32_t>(b.size() * 2);
    f.write("RIFF", 4); u32(36 + bytes); f.write("WAVE", 4);
    f.write("fmt ", 4); u32(16); u16(1); u16(1); u32(kRate); u32(kRate * 2); u16(2); u16(16);
    f.write("data", 4); u32(bytes);
    for (double x : b) u16(static_cast<uint16_t>(static_cast<int16_t>(std::lrint(std::clamp(x, -1.0, 1.0) * 32767))));
    return static_cast<bool>(f);
}

}  // namespace

int main(int argc, char** argv) {
    if (argc < 2) {
        std::printf("usage: gen_sounds <output folder>\n");
        return 2;
    }
    const std::filesystem::path out = argv[1];
    std::filesystem::create_directories(out);

    // Key-up: switch click, then a quick rising two-tone chirp over a little hiss.
    Buf txOn = Cat({Click(0.9), Buf(Samples(12)), Tone(1300, 45, 0.5), Tone(1750, 55, 0.5)});
    Mix(txOn, Noise(double(txOn.size()) * 1000 / kRate, 0.05, 0));
    // Key-down: the same, falling.
    Buf txOff = Cat({Click(0.9), Buf(Samples(12)), Tone(1750, 45, 0.5), Tone(1300, 55, 0.5)});
    Mix(txOff, Noise(double(txOff.size()) * 1000 / kRate, 0.05, 0));
    // Squelch opening: click into a short burst of static that settles quickly.
    Buf rxOn = Cat({Click(0.8), Noise(90, 0.7, 45)});
    // Squelch closing: a short beep, then a static tail that dies away.
    Buf rxOff = Cat({Tone(1050, 70, 0.45), Buf(Samples(10)), Click(0.6), Noise(190, 0.6, 70)});

    // Manpack (long range): deeper and a different rhythm, so it's never mistaken for the handheld.
    // Key-up: two low pips. Key-down: one longer low tone.
    Buf lrTxOn = Cat({Click(0.9), Buf(Samples(12)), Tone(760, 45, 0.55), Buf(Samples(35)), Tone(760, 45, 0.55)});
    Mix(lrTxOn, Noise(double(lrTxOn.size()) * 1000 / kRate, 0.05, 0));
    Buf lrTxOff = Cat({Click(0.9), Buf(Samples(12)), Tone(600, 110, 0.55)});
    Mix(lrTxOff, Noise(double(lrTxOff.size()) * 1000 / kRate, 0.05, 0));
    // Squelch open: a longer, darker burst. Squelch close: falling two-tone beep, longer dark tail.
    Buf lrRxOn = Cat({Click(0.8), Noise(150, 0.7, 80)});
    Buf lrRxOff = Cat({Tone(880, 60, 0.45), Tone(640, 70, 0.45), Buf(Samples(10)), Click(0.6), Noise(240, 0.6, 95)});

    struct Out { const char* name; Buf sound; double peak; double highCut; };
    const Out outs[] = {
        {"radio_tx_on", txOn, 0.45, 3200}, {"radio_tx_off", txOff, 0.45, 3200},
        {"radio_rx_on", rxOn, 0.40, 3200}, {"radio_rx_off", rxOff, 0.45, 3200},
        {"lr_tx_on", lrTxOn, 0.50, 2200}, {"lr_tx_off", lrTxOff, 0.50, 2200},
        {"lr_rx_on", lrRxOn, 0.42, 2000}, {"lr_rx_off", lrRxOff, 0.48, 2000},
    };
    for (const Out& o : outs) {
        const auto file = out / (std::string(o.name) + ".wav");
        const Buf radio = Radio(o.sound, o.peak, o.highCut);
        if (!WriteWav(file, radio)) {
            std::printf("could not write %s\n", file.string().c_str());
            return 1;
        }
        std::printf("%s  %.0f ms\n", file.string().c_str(), radio.size() * 1000.0 / kRate);
    }

    // Handling sounds (the radio itself, not over the air, so no radio band): a channel/volume knob detent
    // ("click": sharp tick + a tiny metallic ring) and a rubber key press ("key": a soft low thump).
    // The manpack's are a little lower and heavier.
    auto ring = [](double hz, double ms, double amp, double decayMs) {
        Buf b(Samples(ms));
        for (size_t i = 0; i < b.size(); ++i) b[i] = amp * std::exp(-double(i) / Samples(decayMs)) * std::sin(2 * kPi * hz * i / kRate);
        return b;
    };
    auto thump = [&](double hz, double amp) {
        Buf b = Noise(22, amp, 5);
        Biquad lp = Biquad::Make(false, 900);
        for (double& x : b) x = lp.Run(x);
        Mix(b, ring(hz, 30, amp * 0.6, 7));
        return b;
    };
    Buf knob = Click(0.9);
    Mix(knob, ring(2600, 25, 0.35, 4), Samples(1));
    Buf lrKnob = Click(1.0);
    Mix(lrKnob, ring(1700, 30, 0.4, 6), Samples(1));
    struct Plain { const char* name; Buf sound; double peak; };
    const Plain plain[] = {
        {"radio_click", knob, 0.35}, {"radio_key", thump(420, 0.9), 0.30},
        {"lr_click", lrKnob, 0.40}, {"lr_key", thump(300, 1.0), 0.34},
    };
    for (const Plain& o : plain) {
        Buf b = o.sound;
        double m = 1e-9;
        for (double x : b) m = std::max(m, std::fabs(x));
        for (double& x : b) x *= o.peak / m;
        Fade(b, 1);
        const auto file = out / (std::string(o.name) + ".wav");
        if (!WriteWav(file, b)) {
            std::printf("could not write %s\n", file.string().c_str());
            return 1;
        }
        std::printf("%s  %.0f ms\n", file.string().c_str(), b.size() * 1000.0 / kRate);
    }
    return 0;
}
