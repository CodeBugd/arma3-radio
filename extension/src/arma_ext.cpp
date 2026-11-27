// Arma 3 callExtension entry points for arma3radio_x64.dll (server-run voice, no Discord).
//
// Player side:
//   "arma3radio" callExtension "version" | "status" | "me" | "speaking" | "miclevel" | "devices" | "stats"
//   "arma3radio" callExtension ["init", []]                         (opens mic + speakers)
//   "arma3radio" callExtension ["join", ["host1,host2,...", port, voiceId, token]] (pass from the server; all
//                                                       addresses are tried at once, the first to answer is used)
//   "arma3radio" callExtension ["leave", []] / ["standby", []]
//   "arma3radio" callExtension ["speakers", ["id|gain|pan|radio|quality|muffle", ...]] / ["passthrough", []]
//   "arma3radio" callExtension ["audio", [key, value]] / ["ptt", [0|1]] / ["echo", [0|1, radio 0|1]]
//   "arma3radio" callExtension ["garble", ["gain|pan|quality", "gain|pan|quality"]]  scrambled radio (encrypted,
//                                                       can't read) on the handheld / long-range slot; "" or gain 0 = off
//   "arma3radio" callExtension ["radio_check", [radio 0|1]]  -> seconds of our own last words played back, or "empty"
// Server side (the relay):
//   "arma3radio" callExtension ["relay_start", [port]] / ["relay_stop", []] / "relay_status"
//   "arma3radio" callExtension "relay_addresses" (comma list for players) / "relay_report" (reachability line)
//   "arma3radio" callExtension ["relay_register", [ownerId]]   -> "voiceId|token"
//   "arma3radio" callExtension ["relay_unregister", [ownerId]]
//   "arma3radio" callExtension ["routes", ["speakerId|*" | "speakerId|id,id", ...]]
#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <string>
#include <unordered_map>

#include "devices.h"
#include "dsp.h"
#include "relay.h"
#include "voice.h"
#include "util.h"

#define DR_EXPORT extern "C" __declspec(dllexport)

namespace {

constexpr const char* kVersion = "Arma3Radio 0.20.0";

void Write(char* output, unsigned int size, const std::string& s) {
    if (size == 0) return;
    strncpy_s(output, size, s.c_str(), _TRUNCATE);
}

// Arma passes SQF strings with their surrounding quotes and doubled inner quotes.
std::string Unquote(const char* raw) {
    std::string s = raw ? raw : "";
    if (s.size() >= 2 && s.front() == '"' && s.back() == '"') {
        s = s.substr(1, s.size() - 2);
        std::string out;
        out.reserve(s.size());
        for (size_t i = 0; i < s.size(); ++i) {
            out += s[i];
            if (s[i] == '"' && i + 1 < s.size() && s[i + 1] == '"') ++i;
        }
        return out;
    }
    return s;
}

std::string HandleSimple(const std::string& fn) {
    auto& svc = dr::VoiceClient::Instance();
    if (fn == "version") return kVersion;
    if (fn == "status") return svc.Status();
    if (fn == "me") return svc.MyId();
    if (fn == "stats") return svc.Stats();
    if (fn == "relay_status") return dr::Relay::Instance().Status();
    if (fn == "relay_addresses") return dr::Relay::Instance().Addresses();
    if (fn == "relay_report") return dr::Relay::Instance().NetworkReport();
    if (fn == "devices") return dr::ToSqfArray(dr::EnumerateWindowsDevices());
    if (fn == "speaking") return svc.Speaking();
    if (fn == "miclevel") {
        char buf[32];
        snprintf(buf, sizeof buf, "%.1f", svc.MicLevelDb());
        return buf;
    }
    return "error:unknown function " + fn;
}

}  // namespace

DR_EXPORT void __stdcall RVExtensionVersion(char* output, unsigned int outputSize) {
    Write(output, outputSize, kVersion);
}

DR_EXPORT void __stdcall RVExtension(char* output, unsigned int outputSize, const char* function) {
    Write(output, outputSize, HandleSimple(function ? function : ""));
}

DR_EXPORT int __stdcall RVExtensionArgs(char* output, unsigned int outputSize, const char* function,
                                        const char** argv, unsigned int argc) {
    auto& svc = dr::VoiceClient::Instance();
    const std::string fn = function ? function : "";


    if (fn == "speakers") {
        auto snap = std::make_shared<dr::Snapshot>();
        snap->inGame = true;
        int bad = 0;
        for (unsigned int i = 0; i < argc; ++i) {
            uint64_t id = 0;
            dr::SpeakerParams p;
            if (dr::ParseSpeaker(Unquote(argv[i]), id, p)) snap->speakers[id] = p;
            else ++bad;
        }
        svc.GetMixer().Publish(std::move(snap));
        Write(output, outputSize, bad ? "bad entries: " + std::to_string(bad) : "OK");
        return bad ? 1 : 0;
    }
    if (fn == "passthrough") {
        svc.GetMixer().Publish(std::make_shared<dr::Snapshot>());
        Write(output, outputSize, "OK");
        return 0;
    }
    if (fn == "init") {
        const std::string err = svc.Start(true);
        Write(output, outputSize, err.empty() ? "OK" : "error:" + err);
        return err.empty() ? 0 : 1;
    }
    if (fn == "join") {
        if (argc < 4) {
            Write(output, outputSize, "error:join needs [host, port, voiceId, token]");
            return 1;
        }
        const std::string err = svc.Join(Unquote(argv[0]), uint16_t(std::atoi(Unquote(argv[1]).c_str())),
                                          uint32_t(std::strtoul(Unquote(argv[2]).c_str(), nullptr, 10)), Unquote(argv[3]));
        Write(output, outputSize, err.empty() ? "OK" : "error:" + err);
        return err.empty() ? 0 : 1;
    }
    if (fn == "radio_check") {
        const float secs = svc.RadioCheck(!(argc > 0 && Unquote(argv[0]) == "0"));
        char buf[32];
        snprintf(buf, sizeof buf, "%.1f", secs);
        Write(output, outputSize, secs > 0 ? buf : "empty");
        return 0;
    }
    if (fn == "garble") {
        for (int slot = 0; slot < 2; ++slot) {
            float g = 0, pan = 0, q = 1;
            if (unsigned(slot) < argc) {
                const std::string e = Unquote(argv[slot]);
                if (std::sscanf(e.c_str(), "%f|%f|%f", &g, &pan, &q) < 1) g = 0;
            }
            svc.SetGarble(slot, g, pan, q);
        }
        Write(output, outputSize, "OK");
        return 0;
    }
    if (fn == "echo") {
        svc.SetEcho(argc > 0 && Unquote(argv[0]) == "1", argc > 1 && Unquote(argv[1]) == "1");
        Write(output, outputSize, "OK");
        return 0;
    }
    // ---- the relay (server) ----
    if (fn == "relay_start") {
        const int port = argc > 0 ? std::atoi(Unquote(argv[0]).c_str()) : 0;
        if (port <= 0 || port > 65535) {
            Write(output, outputSize, "error:relay_start needs a port");
            return 1;
        }
        const std::string err = dr::Relay::Instance().Start(uint16_t(port));
        Write(output, outputSize, err.empty() ? "OK" : "error:" + err);
        return err.empty() ? 0 : 1;
    }
    if (fn == "relay_stop") {
        dr::Relay::Instance().Stop();
        Write(output, outputSize, "OK");
        return 0;
    }
    if (fn == "relay_register" || fn == "relay_unregister") {
        const std::string key = argc > 0 ? Unquote(argv[0]) : "";
        if (key.empty()) {
            Write(output, outputSize, "error:" + fn + " needs a key");
            return 1;
        }
        if (fn == "relay_unregister") {
            dr::Relay::Instance().Unregister(key);
            Write(output, outputSize, "OK");
            return 0;
        }
        const std::string r = dr::Relay::Instance().Register(key);
        Write(output, outputSize, r.empty() ? "error:relay not running" : r);
        return r.empty() ? 1 : 0;
    }
    if (fn == "routes") {
        std::unordered_map<uint32_t, dr::Route> routes;
        int bad = 0;
        for (unsigned int i = 0; i < argc; ++i) {
            uint32_t sp = 0;
            dr::Route r;
            if (dr::Relay::ParseRoute(Unquote(argv[i]), sp, r)) routes[sp] = std::move(r);
            else ++bad;
        }
        dr::Relay::Instance().SetRoutes(std::move(routes));
        Write(output, outputSize, bad ? "bad entries: " + std::to_string(bad) : "OK");
        return bad ? 1 : 0;
    }
    if (fn == "standby") {
        svc.Standby();
        Write(output, outputSize, "OK");
        return 0;
    }
    if (fn == "leave") {
        svc.Leave();
        Write(output, outputSize, "OK");
        return 0;
    }
    if (fn == "audio") {
        if (argc < 2) {
            Write(output, outputSize, "error:audio needs [key, value]");
            return 1;
        }
        const std::string err = svc.SetAudio(Unquote(argv[0]), Unquote(argv[1]));
        Write(output, outputSize, err.empty() ? "OK" : "error:" + err);
        return err.empty() ? 0 : 1;
    }
    if (fn == "ptt") {
        const bool on = argc > 0 && (Unquote(argv[0]) == "1" || Unquote(argv[0]) == "true");
        svc.SetPtt(on);
        Write(output, outputSize, "OK");
        return 0;
    }
    Write(output, outputSize, HandleSimple(fn));
    return 0;
}
