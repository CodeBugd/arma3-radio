// End-to-end voice test without sound cards: a relay on 127.0.0.1 and three players in this process.
// A "speaks" a 440 Hz tone (fed as if it came from the microphone). The routing lets only B hear A.
// Checks: B hears a tone at the right pitch, C hears nothing, the echo test returns A's own voice,
// a listener's game settings (gain 0) silence a speaker, a wrong pass is refused, standby goes quiet.
#include <winsock2.h>
#include <windows.h>

#include <cmath>
#include <cstdio>
#include <string>
#include <vector>

#include "relay.h"
#include "voice.h"

static int failures = 0;
static std::string speakingMidTalk;  // what the first listener saw as "speaking" halfway through
static void Check(bool ok, const char* what, const std::string& got) {
    std::printf("%s %-52s -> %s\n", ok ? "ok  " : "FAIL", what, got.c_str());
    if (!ok) ++failures;
}

struct Pass { uint32_t id; std::string token; };
static Pass Register(const std::string& key) {
    const std::string r = dr::Relay::Instance().Register(key);
    const size_t bar = r.find('|');
    return {uint32_t(std::stoul(r.substr(0, bar))), r.substr(bar + 1)};
}

static bool WaitInCall(dr::VoiceClient& c) {
    for (int i = 0; i < 60; ++i) {
        if (c.Status() == "in_call") return true;
        Sleep(50);
    }
    return false;
}

// Energy (RMS) of the left channel and the zero-crossing pitch estimate.
struct Heard { double rms = 0; double hz = 0; };
static Heard Measure(const std::vector<int16_t>& stereo) {
    Heard h;
    double e = 0;
    int crossings = 0;
    size_t n = stereo.size() / 2;
    for (size_t i = 0; i < n; ++i) {
        const double v = stereo[2 * i];
        e += v * v;
        if (i > 0 && (stereo[2 * i - 2] < 0) != (stereo[2 * i] < 0)) ++crossings;
    }
    h.rms = n ? std::sqrt(e / n) : 0;
    h.hz = n ? crossings / 2.0 / (double(n) / 48000.0) : 0;
    return h;
}

// A talks for `frames` x 20 ms; returns what B and C played (only the audible part is measured).
static void Talk(dr::VoiceClient& a, std::vector<dr::VoiceClient*> listeners, int frames,
                 std::vector<std::vector<int16_t>>& heard, double& phase) {
    heard.assign(listeners.size(), {});
    std::vector<int16_t> mic(960), mix(960 * 2);
    for (int f = 0; f < frames + 10; ++f) {  // +10: let the last packets play out
        if (f < frames) {
            for (int i = 0; i < 960; ++i) {
                mic[i] = int16_t(12000 * std::sin(phase));
                phase += 2 * 3.14159265358979 * 440.0 / 48000.0;
            }
            a.OnCapture(mic.data(), mic.size());
        }
        Sleep(20);
        if (f == frames / 2) speakingMidTalk = listeners[0]->Speaking();
        for (size_t l = 0; l < listeners.size(); ++l) {
            listeners[l]->MixOut(mix.data(), 960);
            bool audible = false;
            for (int16_t s : mix) if (s != 0) { audible = true; break; }
            if (audible) heard[l].insert(heard[l].end(), mix.begin(), mix.end());
        }
    }
}

int main() {
    constexpr uint16_t kPort = 23918;
    const std::string started = dr::Relay::Instance().Start(kPort);
    Check(started.empty(), "relay starts", started.empty() ? dr::Relay::Instance().Status() : started);

    dr::VoiceClient a, b, c;
    a.Start(false); b.Start(false); c.Start(false);
    const Pass pa = Register("A"), pb = Register("B"), pc = Register("C");
    a.Join("127.0.0.1", kPort, pa.id, pa.token);
    b.Join("127.0.0.1", kPort, pb.id, pb.token);
    c.Join("127.0.0.1", kPort, pc.id, pc.token);
    const bool all = WaitInCall(a) && WaitInCall(b) && WaitInCall(c);
    Check(all, "three players in_call", a.Status() + " " + b.Status() + " " + c.Status());
    a.SetAudio("voice_mode", "ptt");
    // The test tone isn't speech: keep noise suppression and auto gain from changing it.
    a.SetAudio("noise_suppression", "0");
    a.SetAudio("agc", "0");
    a.SetPtt(true);

    // Only B may hear A.
    std::unordered_map<uint32_t, dr::Route> routes;
    routes[pa.id].listeners = {pb.id};
    dr::Relay::Instance().SetRoutes(routes);

    double phase = 0;
    std::vector<std::vector<int16_t>> heard;
    Talk(a, {&b, &c}, 50, heard, phase);
    Heard hb = Measure(heard[0]), hc = Measure(heard[1]);
    char buf[160];
    snprintf(buf, sizeof buf, "%.2f s, rms %.0f, %.0f Hz", heard[0].size() / 2 / 48000.0, hb.rms, hb.hz);
    Check(heard[0].size() / 2 >= 960 * 40 && hb.rms > 3000 && std::fabs(hb.hz - 440) < 25, "B hears A's 440 Hz tone (~1 s)", buf);
    snprintf(buf, sizeof buf, "%.2f s audible", heard[1].size() / 2 / 48000.0);
    Check(heard[1].empty(), "C (not routed) hears nothing", buf);
    Check(speakingMidTalk == std::to_string(pa.id), "B sees A speaking (lips)", speakingMidTalk);

    // Everyone may hear A now; B's game settings say A is out of range (gain 0).
    routes[pa.id] = dr::Route{true, {}};
    dr::Relay::Instance().SetRoutes(routes);
    auto snap = std::make_shared<dr::Snapshot>();
    snap->inGame = true;
    dr::SpeakerParams outOfRange;
    outOfRange.gain = 0;
    snap->speakers[pa.id] = outOfRange;
    b.GetMixer().Publish(snap);
    Talk(a, {&b, &c}, 30, heard, phase);
    snprintf(buf, sizeof buf, "B %.2f s, C %.2f s audible", heard[0].size() / 2 / 48000.0, heard[1].size() / 2 / 48000.0);
    Check(heard[0].empty() && heard[1].size() / 2 >= 960 * 20, "route * : C hears, B's gain 0 silences A", buf);

    // Radio effect on C's side: still audible, but band-limited and noisy (pitch estimate goes off).
    auto snapC = std::make_shared<dr::Snapshot>();
    snapC->inGame = true;
    dr::SpeakerParams radio;
    radio.gain = 1; radio.radio = true; radio.quality = 0.5f;
    snapC->speakers[pa.id] = radio;
    c.GetMixer().Publish(snapC);
    Talk(a, {&c}, 30, heard, phase);
    Heard hr = Measure(heard[0]);
    snprintf(buf, sizeof buf, "rms %.0f", hr.rms);
    Check(hr.rms > 1000, "C hears A as a radio", buf);

    // Echo test: A hears itself back from the relay.
    a.SetEcho(true, false);
    Sleep(2200);  // the next HELLO carries the echo flag
    Talk(a, {&a}, 30, heard, phase);
    Heard ha = Measure(heard[0]);
    snprintf(buf, sizeof buf, "%.2f s, %.0f Hz", heard[0].size() / 2 / 48000.0, ha.hz);
    Check(heard[0].size() / 2 >= 960 * 20 && std::fabs(ha.hz - 440) < 25, "echo test: A hears itself", buf);
    a.SetEcho(false, false);

    // Wrong pass is refused; standby stops receiving.
    dr::VoiceClient d;
    d.Start(false);
    d.Join("127.0.0.1", kPort, pa.id, "ffffffffffffffffffffffffffffffff");
    Sleep(800);
    Check(d.Status().find("didn't accept") != std::string::npos, "stolen id with a wrong token refused", d.Status());
    d.Leave();

    // ---- Attacks on the wire ----
    // An eavesdropper catches A's HELLO (here: A' with A's pass talks to a fake server we control),
    // then replays it to the real relay from their own address, and sends tampered copies.
    {
        SOCKET spy = socket(AF_INET, SOCK_DGRAM, IPPROTO_UDP);
        sockaddr_in spyAddr{};
        spyAddr.sin_family = AF_INET;
        spyAddr.sin_addr.s_addr = htonl(INADDR_LOOPBACK);
        spyAddr.sin_port = htons(kPort + 1);
        bind(spy, reinterpret_cast<sockaddr*>(&spyAddr), sizeof spyAddr);
        DWORD to = 1500;
        setsockopt(spy, SOL_SOCKET, SO_RCVTIMEO, reinterpret_cast<const char*>(&to), sizeof to);

        const Pass pe = Register("E");
        dr::VoiceClient e1;
        e1.Start(false);
        e1.Join("127.0.0.1", kPort + 1, pe.id, pe.token);  // talks to the spy socket
        char cap[1500];
        sockaddr_in from{};
        int fl = sizeof from;
        const int capLen = recvfrom(spy, cap, sizeof cap, 0, reinterpret_cast<sockaddr*>(&from), &fl);
        e1.Leave();
        Check(capLen == 30, "captured a HELLO off the wire", std::to_string(capLen) + " bytes");
        bool tokenVisible = false;  // the pass itself must never travel in clear
        {
            std::string hex;
            for (int i = 0; i < capLen; ++i) { char h[3]; snprintf(h, 3, "%02x", (unsigned char)cap[i]); hex += h; }
            tokenVisible = hex.find(pe.token) != std::string::npos;
        }
        Check(!tokenVisible, "the pass is not visible in the HELLO", tokenVisible ? "visible!" : "hidden");

        dr::VoiceClient e2;  // the real player connects (newer counter than the captured HELLO)
        e2.Start(false);
        e2.Join("127.0.0.1", kPort, pe.id, pe.token);
        const bool eIn = WaitInCall(e2);
        Check(eIn, "real player E connects", e2.Status());

        sockaddr_in relay{};
        relay.sin_family = AF_INET;
        relay.sin_addr.s_addr = htonl(INADDR_LOOPBACK);
        relay.sin_port = htons(kPort);
        auto reply = [&](const char* pkt, int len) -> int {
            // Throw away anything still queued (more HELLOs / the BYE that E' sent to the spy).
            u_long nb = 1; ioctlsocket(spy, FIONBIO, &nb);
            char junk[1500];
            while (recv(spy, junk, sizeof junk, 0) > 0) {}
            nb = 0; ioctlsocket(spy, FIONBIO, &nb);
            sendto(spy, pkt, len, 0, reinterpret_cast<sockaddr*>(&relay), sizeof relay);
            char r[64];
            const int n = recv(spy, r, sizeof r, 0);
            return n >= 5 ? r[4] : -1;  // packet type, -1 = no answer
        };
        const int r1 = reply(cap, capLen);
        Check(r1 == 3, "replayed HELLO from another address refused", "answer type " + std::to_string(r1));
        char bad[1500];
        memcpy(bad, cap, capLen);
        bad[capLen - 1] ^= 1;  // flip one bit of the tag
        const int r2 = reply(bad, capLen);
        Check(r2 == 3, "tampered HELLO refused", "answer type " + std::to_string(r2));
        Sleep(300);
        Check(e2.Status() == "in_call", "real player E still connected after the attacks", e2.Status());
        e2.Leave();
        closesocket(spy);
    }

    // Several addresses: an unreachable one first, then the real one. The real one must win.
    {
        const Pass pf = Register("F");
        dr::VoiceClient f;
        f.Start(false);
        f.Join("10.255.255.1, 127.0.0.1", kPort, pf.id, pf.token);
        const bool in = WaitInCall(f);
        Check(in, "several addresses: the one that answers is used", f.Status());
        f.Leave();
        dr::VoiceClient g;  // nothing answers: a clear message after 8 s
        g.Start(false);
        g.Join("10.255.255.1", kPort, pf.id, pf.token);
        Sleep(9000);
        Check(g.Status().find("tried 10.255.255.1 port") != std::string::npos, "unreachable server: clear message", g.Status());
        g.Leave();
    }
    std::printf("info relay addresses: %s\n", dr::Relay::Instance().Addresses().c_str());

    c.Standby();
    Talk(a, {&c}, 20, heard, phase);
    Check(heard[0].empty() && c.Status() == "standby", "standby: hears nothing", c.Status());

    // Radio check: A's last words come back to A only (nothing new is sent).
    {
        const float secs = a.RadioCheck(true);
        std::vector<int16_t> mix(960 * 2);
        int audible = 0;
        for (int f = 0; f < 260; ++f) {
            a.MixOut(mix.data(), 960);
            for (int16_t v : mix) if (v != 0) { ++audible; break; }
        }
        char cb[96];
        snprintf(cb, sizeof cb, "%.1f s recorded, %d frames played", secs, audible);
        Check(secs > 0.3f && audible >= int(secs * 50) - 2, "radio check plays our last words back", cb);
    }
    // Scrambled radio (side encryption): noise through the radio effect while on, silence when off.
    {
        std::vector<int16_t> mix(960 * 2);
        auto level = [&](int frames) {
            double sum = 0; size_t n = 0;
            for (int f = 0; f < frames; ++f) { a.MixOut(mix.data(), 960); for (int16_t v : mix) { sum += double(v) * v; ++n; } }
            return std::sqrt(sum / double(n));
        };
        level(60);  // let the radio check finish
        const double before = level(25);
        a.SetGarble(1, 1.0f, -1.0f, 0.9f);
        const double on = level(50);
        double left = 0, right = 0;
        for (size_t i = 0; i < mix.size(); i += 2) { left += std::abs(mix[i]); right += std::abs(mix[i + 1]); }
        a.SetGarble(1, 0.0f, 0.0f, 1.0f);
        level(5);  // the radio effect's tail
        const double off = level(25);
        char gb[128];
        snprintf(gb, sizeof gb, "rms before %.0f, on %.0f (L %.0f R %.0f), off %.0f", before, on, left / 960, right / 960, off);
        Check(before < 50 && on > 800 && left > right * 3 && off < 50, "scrambled radio plays (left ear) and stops", gb);
    }
    std::printf("A: %s\nB: %s\nrelay: %s\n", a.Stats().c_str(), b.Stats().c_str(), dr::Relay::Instance().Status().c_str());
    a.Leave(); b.Leave(); c.Leave();
    dr::Relay::Instance().Stop();
    std::printf("%s (%d failed)\n", failures ? "FAILED" : "ALL PASSED", failures);
    return failures ? 1 : 0;
}
