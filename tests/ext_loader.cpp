// Loads arma3radio_x64.dll the way Arma does (LoadLibrary + GetProcAddress) and exercises the
// callExtension entry points with Arma-style quoted args, including a real relay + join on 127.0.0.1
// (no microphone/speakers: "init" is not called).
#include <windows.h>

#include <cstdio>
#include <string>
#include <vector>

using VersionFn = void(__stdcall*)(char*, unsigned int);
using ExtFn = void(__stdcall*)(char*, unsigned int, const char*);
using ArgsFn = int(__stdcall*)(char*, unsigned int, const char*, const char**, unsigned int);

static int failures = 0;
static void Check(bool ok, const char* what, const std::string& got) {
    std::printf("%s %-44s -> %s\n", ok ? "ok  " : "FAIL", what, got.c_str());
    if (!ok) ++failures;
}

int main(int argc, char** argv) {
    if (argc < 2) {
        std::printf("usage: ext_loader <path to arma3radio_x64.dll>\n");
        return 2;
    }
    HMODULE dll = LoadLibraryA(argv[1]);
    if (!dll) {
        std::printf("LoadLibrary failed: %lu\n", GetLastError());
        return 1;
    }
    auto version = reinterpret_cast<VersionFn>(GetProcAddress(dll, "RVExtensionVersion"));
    auto ext = reinterpret_cast<ExtFn>(GetProcAddress(dll, "RVExtension"));
    auto args = reinterpret_cast<ArgsFn>(GetProcAddress(dll, "RVExtensionArgs"));
    Check(version && ext && args, "exports present (undecorated names)", version && ext && args ? "yes" : "no");
    if (!version || !ext || !args) return 1;

    char out[4096];
    version(out, sizeof out);
    Check(std::string(out).rfind("Arma3Radio", 0) == 0, "RVExtensionVersion", out);
    ext(out, sizeof out, "status");
    Check(std::string(out) == "idle", "status before init", out);
    ext(out, sizeof out, "me");
    Check(std::string(out).empty(), "me before join", out);
    ext(out, sizeof out, "relay_status");
    Check(std::string(out) == "off", "relay_status before start", out);

    std::vector<const char*> speakers = {"\"12|0.5|0.2|0|1\"", "\"34|1|0|1|0.4|0.6\""};
    int rc = args(out, sizeof out, "speakers", speakers.data(), 2);
    Check(rc == 0 && std::string(out) == "OK", "speakers (2 valid)", out);
    std::vector<const char*> bad = {"\"123|oops\""};
    rc = args(out, sizeof out, "speakers", bad.data(), 1);
    Check(rc == 1, "speakers (malformed entry rejected)", out);

    // Audio settings
    std::vector<const char*> vol = {"\"input_volume\"", "\"80\""};
    rc = args(out, sizeof out, "audio", vol.data(), 2); Check(rc == 0, "audio input_volume 80", out);
    std::vector<const char*> mode = {"\"voice_mode\"", "\"ptt\""};
    rc = args(out, sizeof out, "audio", mode.data(), 2); Check(rc == 0, "audio voice_mode ptt", out);
    std::vector<const char*> badMode = {"\"voice_mode\"", "\"loud\""};
    rc = args(out, sizeof out, "audio", badMode.data(), 2); Check(rc == 1, "audio voice_mode invalid", out);
    std::vector<const char*> badNum = {"\"output_volume\"", "\"abc\""};
    rc = args(out, sizeof out, "audio", badNum.data(), 2); Check(rc == 1, "audio output_volume not a number", out);
    std::vector<const char*> discordOnly = {"\"noise_suppression\"", "\"true\""};
    rc = args(out, sizeof out, "audio", discordOnly.data(), 2); Check(rc == 0, "audio noise_suppression on", out);

    // Relay + join, end to end through the DLL
    rc = args(out, sizeof out, "join", nullptr, 0); Check(rc == 1, "join without a pass rejected", out);
    std::vector<const char*> port = {"23917"};
    rc = args(out, sizeof out, "relay_start", port.data(), 1);
    Check(rc == 0, "relay_start 23917", out);
    std::vector<const char*> owner = {"\"5\""};
    rc = args(out, sizeof out, "relay_register", owner.data(), 1);
    const std::string pass = out;
    const size_t bar = pass.find('|');
    Check(rc == 0 && bar != std::string::npos && pass.size() == bar + 33, "relay_register -> id|token", pass.substr(0, bar) + "|<token>");
    rc = args(out, sizeof out, "relay_register", owner.data(), 1);
    Check(std::string(out) == pass, "relay_register again = same pass", std::string(out) == pass ? "same" : "different");

    if (bar != std::string::npos) {
        const std::string id = "\"" + pass.substr(0, bar) + "\"";
        const std::string tok = "\"" + pass.substr(bar + 1) + "\"";
        std::vector<const char*> wrong = {"\"127.0.0.1\"", "23917", id.c_str(), "\"00000000000000000000000000000000\""};
        args(out, sizeof out, "join", wrong.data(), 4);
        std::string st;
        for (int i = 0; i < 40; ++i) { Sleep(50); ext(out, sizeof out, "status"); st = out; if (st.rfind("error:", 0) == 0) break; }
        Check(st.find("didn't accept") != std::string::npos, "join with a wrong token is refused", st);

        std::vector<const char*> join = {"\"127.0.0.1\"", "23917", id.c_str(), tok.c_str()};
        rc = args(out, sizeof out, "join", join.data(), 4);
        Check(rc == 0, "join with the right pass", out);
        for (int i = 0; i < 40; ++i) { Sleep(50); ext(out, sizeof out, "status"); st = out; if (st == "in_call") break; }
        Check(st == "in_call", "status after join", st);
        ext(out, sizeof out, "me");
        Check(std::string(out) == pass.substr(0, bar), "me = voice id", out);
        ext(out, sizeof out, "relay_status");
        Check(std::string(out).rfind("running|23917|1|0|", 0) == 0, "relay sees 1 player", out);
    }

    std::vector<const char*> routes = {"\"1|*\"", "\"2|1,3\""};
    rc = args(out, sizeof out, "routes", routes.data(), 2); Check(rc == 0, "routes", out);
    std::vector<const char*> badRoutes = {"\"x|*\""};
    rc = args(out, sizeof out, "routes", badRoutes.data(), 1); Check(rc == 1, "routes malformed rejected", out);

    rc = args(out, sizeof out, "standby", nullptr, 0); Check(rc == 0, "standby", out);
    ext(out, sizeof out, "status");
    Check(std::string(out) == "standby", "status after standby", out);
    rc = args(out, sizeof out, "leave", nullptr, 0); Check(rc == 0, "leave", out);
    rc = args(out, sizeof out, "relay_stop", nullptr, 0); Check(rc == 0, "relay_stop", out);
    ext(out, sizeof out, "devices");
    Check(std::string(out).rfind("[[", 0) == 0, "devices (Windows endpoints)", out);
    ext(out, sizeof out, "miclevel");
    Check(std::string(out) == "-100.0", "miclevel with no mic open", out);

    std::printf("%s (%d failed)\n", failures ? "FAILED" : "ALL PASSED", failures);
    return failures ? 1 : 0;
}
