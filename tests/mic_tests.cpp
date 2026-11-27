// Mic chain checks (micproc.h) with synthetic signals:
//  - steady fan-like noise: RNNoise says "not speech" and removes most of it
//  - echo: what we play comes back into the mic 40 ms later at half volume; echo cancellation removes most of it
#include <cmath>
#include <cstdio>
#include <random>
#include <string>
#include <vector>

#include "micproc.h"

static int failures = 0;
static void Check(bool ok, const char* what, const std::string& got) {
    std::printf("%s %-48s -> %s\n", ok ? "ok  " : "FAIL", what, got.c_str());
    if (!ok) ++failures;
}
static double Db(const std::vector<int16_t>& v, size_t from) {
    double e = 0;
    for (size_t i = from; i < v.size(); ++i) e += double(v[i]) * v[i];
    return 10 * std::log10(e / double(v.size() - from) + 1e-9);
}

int main() {
    std::minstd_rand rng(7);
    std::normal_distribution<float> g(0.f, 1.f);
    char buf[128];

    {   // 3 s of low-passed noise (like a fan)
        dr::MicProcessor m;
        m.SetAutoGain(false);
        std::vector<int16_t> in(48000 * 3), out;
        float lp = 0;
        for (auto& s : in) { lp = 0.9f * lp + 0.1f * g(rng); s = int16_t(lp * 6000); }
        out = in;
        double speech = 0;
        int frames = 0;
        for (size_t i = 0; i + 960 <= out.size(); i += 960, ++frames) speech += m.Process(out.data() + i);
        speech /= frames;
        snprintf(buf, sizeof buf, "average %.2f", speech);
        Check(speech < 0.3, "fan noise is not taken for speech", buf);
        const double drop = Db(in, 48000) - Db(out, 48000);
        snprintf(buf, sizeof buf, "%.1f dB quieter", drop);
        Check(drop > 10, "noise suppression removes fan noise", buf);
    }
    {   // echo: far end = noise bursts we "play"; the mic hears them 40 ms later at -6 dB
        dr::MicProcessor m;
        m.SetNoiseSuppression(false);
        m.SetAutoGain(false);
        m.SetEchoCancellation(true);
        const size_t n = 48000 * 6, delay = 48000 / 25;
        std::vector<int16_t> far(n), mic(n, 0), out;
        for (auto& s : far) s = int16_t(std::clamp(g(rng) * 3000.f, -32000.f, 32000.f));
        for (size_t i = delay; i < n; ++i) mic[i] = int16_t(far[i - delay] / 2);
        out = mic;
        std::vector<int16_t> stereo(960 * 2);
        for (size_t i = 0; i + 960 <= n; i += 960) {
            for (int k = 0; k < 960; ++k) stereo[2 * k] = stereo[2 * k + 1] = far[i + k];
            m.OnPlayback(stereo.data(), 960);
            m.Process(out.data() + i);
        }
        const double drop = Db(mic, 48000 * 4) - Db(out, 48000 * 4);  // last 2 s, after it has adapted
        snprintf(buf, sizeof buf, "%.1f dB quieter", drop);
        Check(drop > 10, "echo cancellation removes the played-back echo", buf);
    }
    std::printf("%s (%d failed)\n", failures ? "FAILED" : "ALL PASSED", failures);
    return failures ? 1 : 0;
}
