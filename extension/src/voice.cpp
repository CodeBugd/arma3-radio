#include "voice.h"

#include <winsock2.h>
#include <ws2tcpip.h>
#include <windows.h>

#include <opus.h>

#include <algorithm>
#include <atomic>
#include <chrono>
#include <cmath>
#include <cstdlib>
#include <cstring>
#include <deque>
#include <map>
#include <memory>
#include <mutex>
#include <thread>
#include <unordered_map>
#include <vector>

#include "audio_win.h"
#include "crypto.h"
#include "micproc.h"
#include "proto.h"
#include "util.h"

namespace dr {
namespace {

using Clock = std::chrono::steady_clock;
using std::chrono::milliseconds;

constexpr int kStartFrames = 3;     // buffer 60 ms before starting to play someone
constexpr int kMaxQueued = 12;      // more than 240 ms waiting = we fell behind: skip ahead
constexpr int kMaxConcealed = 5;    // 100 ms with nothing arriving = they stopped talking
constexpr int kVadHangover = 15;    // keep sending 300 ms after the voice drops below the threshold

// One remote speaker: packets waiting to be played, and their decoder.
struct Stream {
    OpusDecoder* dec = nullptr;
    std::map<uint16_t, std::vector<uint8_t>> queue;  // keyed by seq; wraparound handled in Push/Pull
    bool playing = false;
    uint16_t next = 0;
    int concealed = 0;
    Clock::time_point lastRecv{};

    Stream() {
        int err = 0;
        dec = opus_decoder_create(proto::kSampleRate, 1, &err);
    }
    ~Stream() { if (dec) opus_decoder_destroy(dec); }
    Stream(const Stream&) = delete;
    Stream& operator=(const Stream&) = delete;

    // Oldest queued seq (by distance from `next`, which handles 65535 -> 0).
    uint16_t Oldest() const {
        uint16_t best = queue.begin()->first;
        int bestD = 1 << 20;
        for (auto& [seq, _] : queue) {
            const int d = int16_t(seq - next);
            if (d < bestD) { bestD = d; best = seq; }
        }
        return best;
    }

    void Push(uint16_t seq, const uint8_t* data, size_t n) {
        lastRecv = Clock::now();
        if (playing) {
            const int d = int16_t(seq - next);
            if (d < 0) return;  // arrived too late, already concealed
            if (d > 50) { queue.clear(); playing = false; }  // a jump: treat as a new talk spurt
        }
        queue[seq].assign(data, data + n);
        if (!playing && int(queue.size()) >= kStartFrames) {
            next = queue.begin()->first;
            next = Oldest();
            playing = true;
            concealed = 0;
        }
    }

    // One 20 ms frame of mono audio into `out`. false = nothing to play.
    bool Pull(int16_t* out) {
        if (!dec) return false;
        if (!playing) {
            // Short bursts that never reached kStartFrames (a word or two): play them after a moment anyway.
            if (!queue.empty() && Clock::now() - lastRecv > milliseconds(60)) {
                next = Oldest();
                playing = true;
                concealed = 0;
            } else {
                return false;
            }
        }
        while (int(queue.size()) > kMaxQueued) {  // fell behind: drop the oldest
            queue.erase(Oldest());
            next = Oldest();
        }
        auto it = queue.find(next);
        int got;
        if (it != queue.end()) {
            got = opus_decode(dec, it->second.data(), opus_int32(it->second.size()), out, proto::kFrameSamples, 0);
            queue.erase(it);
            concealed = 0;
        } else {
            if (queue.empty() && concealed >= kMaxConcealed) {
                playing = false;
                concealed = 0;
                return false;
            }
            // Lost or late: rebuild it from the next packet's backup copy (FEC) if we have it, else guess (PLC).
            auto after = queue.find(uint16_t(next + 1));
            if (after != queue.end()) {
                got = opus_decode(dec, after->second.data(), opus_int32(after->second.size()), out, proto::kFrameSamples, 1);
            } else {
                got = opus_decode(dec, nullptr, 0, out, proto::kFrameSamples, 0);
            }
            ++concealed;
        }
        ++next;
        if (got != proto::kFrameSamples) {
            std::memset(out, 0, proto::kFrameSamples * sizeof(int16_t));
        }
        return true;
    }
};

}  // namespace

struct VoiceClient::Impl {
    Mixer* mixer = nullptr;

    // ---- settings (game thread writes, audio threads read) ----
    std::atomic<int> inputVolume{100};
    std::atomic<int> outputVolume{100};
    std::atomic<bool> pttMode{false};
    std::atomic<bool> vadAuto{true};
    std::atomic<float> vadThreshold{-60.0f};
    std::atomic<bool> pttActive{false};
    std::atomic<bool> echo{false};
    std::atomic<bool> echoRadio{false};

    // ---- state ----
    mutable std::mutex mu;  // status, host, streams
    std::string status = "idle";
    std::atomic<bool> joined{false};
    std::atomic<bool> standby{false};
    std::atomic<uint32_t> myId{0};
    uint8_t token[proto::kTokenSize] = {};
    AesGcm sealer;   // our packets to the server (capture + network threads, under ctrMu)
    // (the server's packets to us are opened with a key object owned by each connection's network thread)
    std::mutex ctrMu;
    uint64_t ctr = 0;
    // Where the relay is. Join gets every address the server might have (its public address, the router's,
    // its local-network one); we say hello to all of them and keep the first that answers.
    std::mutex srvMu;
    std::vector<sockaddr_in> candidates;
    std::string candidateText;
    sockaddr_in server{};
    std::atomic<bool> locked{false};

    static bool Same(const sockaddr_in& a, const sockaddr_in& b) {
        return a.sin_addr.s_addr == b.sin_addr.s_addr && a.sin_port == b.sin_port;
    }
    std::vector<sockaddr_in> Targets() {
        std::lock_guard<std::mutex> lock(srvMu);
        if (locked.load()) return {server};
        return candidates;
    }
    std::atomic<SOCKET> sock{INVALID_SOCKET};
    std::atomic<uint64_t> joinGen{0};
    Clock::time_point joinedAt{};
    std::atomic<int64_t> lastOkMs{0};  // when the relay last answered HELLO (ms since joinedAt epoch below)
    std::unordered_map<uint32_t, std::unique_ptr<Stream>> streams;

    // ---- capture side (capture thread only) ----
    OpusEncoder* enc = nullptr;
    std::vector<int16_t> frame;  // collecting 960 samples
    int vadHold = 0;
    uint16_t seq = 0;
    std::atomic<bool> sending{false};
    std::atomic<float> micDb{-100.0f};
    std::atomic<float> speechProb{0.0f};

    // ---- radio check (capture thread fills `recent`, MixOut plays `playback`) ----
    std::mutex checkMu;
    std::deque<std::vector<int16_t>> recent;    // last speech frames (20 ms each), at most kCheckFrames
    std::deque<std::vector<int16_t>> playback;  // what the radio check is playing now
    bool checkRadio = true;
    int64_t lastSpeechMs = 0;
    static constexpr size_t kCheckFrames = 200; // 4 s
    MicProcessor proc;

    // ---- scrambled radio (encrypted traffic we can't read; game thread sets, MixOut plays) ----
    static constexpr int kGarbleSlots = 2;
    std::atomic<float> garbleGain[kGarbleSlots] = {};
    std::atomic<float> garblePan[kGarbleSlots] = {};
    std::atomic<float> garbleQ[kGarbleSlots] = {};
    int garbleLeft[kGarbleSlots] = {};      // samples left in the current burst
    float garbleLevel[kGarbleSlots] = {};
    float garbleStep[kGarbleSlots] = {};    // buzz frequency / sample rate
    float garblePhase[kGarbleSlots] = {};
    std::minstd_rand garbleRng{0x5eed};

    // ---- stats ----
    std::atomic<uint64_t> sent{0}, received{0}, concealedFrames{0}, badPackets{0};

    bool audioStarted = false;
    AudioStream mic, speakers;

    static int64_t NowMs() {
        return std::chrono::duration_cast<milliseconds>(Clock::now().time_since_epoch()).count();
    }

    void SetStatus(const std::string& s) {
        std::lock_guard<std::mutex> lock(mu);
        if (status != s) Log("voice: status " + s);
        status = s;
    }

    // HELLO / BYE: id in clear, then a counter and a sealed flags byte (BYE: nothing) that proves we hold the key.
    void SendControl(SOCKET s, proto::Type type) {
        uint8_t p[proto::kHelloSize];
        proto::PutHeader(p, type);
        proto::PutU32(p + proto::kHeader, myId.load());
        const uint8_t flags = echo.load() ? proto::kFlagEcho : 0;
        const size_t body = type == proto::kHello ? 1 : 0;
        {
            std::lock_guard<std::mutex> lock(ctrMu);
            const uint64_t c = NextCounter(ctr);
            proto::PutU64(p + proto::kHelloAad, c);
            if (!sealer.Seal(Dir::ToServer, c, p, proto::kHelloAad, &flags, body, p + proto::kHelloAad + 8)) return;
        }
        const int n = int(type == proto::kHello ? proto::kHelloSize : proto::kByeSize);
        for (const sockaddr_in& t : Targets())
            sendto(s, reinterpret_cast<const char*>(p), n, 0, reinterpret_cast<const sockaddr*>(&t), sizeof t);
    }

    // Network thread for one Join (ends when a new Join/Leave bumps joinGen).
    void NetLoop(SOCKET s, uint64_t gen, std::shared_ptr<AesGcm> opener) {
        uint8_t buf[proto::kMaxPacket];
        uint8_t plain[proto::kMaxPacket];
        int64_t nextHello = 0;
        const int64_t started = NowMs();
        bool rejected = false;
        while (joinGen.load() == gen) {
            const int64_t now = NowMs();
            if (now >= nextHello) {
                SendControl(s, proto::kHello);
                nextHello = now + (lastOkMs.load() > 0 ? 2000 : 500);  // keeps the NAT mapping open too
                const int64_t ok = lastOkMs.load();
                if (!rejected && !standby.load()) {
                    if (ok > 0 && now - ok < 7000) SetStatus("in_call");
                    else if (ok > 0) SetStatus("error:voice server stopped answering");
                    else if (now - started > 8000) {
                        std::string tried;
                        {
                            std::lock_guard<std::mutex> lock(srvMu);
                            tried = candidateText;
                        }
                        SetStatus("error:no answer from the voice server (tried " + tried +
                                  "). Its UDP voice port may be blocked or not forwarded.");
                    }
                    else SetStatus("joining");
                }
            }
            sockaddr_in from{};
            int fromLen = sizeof from;
            const int n = recvfrom(s, reinterpret_cast<char*>(buf), sizeof buf, 0, reinterpret_cast<sockaddr*>(&from), &fromLen);
            if (n <= 0) continue;  // 20 ms timeout
            if (locked.load()) {
                std::lock_guard<std::mutex> lock(srvMu);
                if (!Same(from, server)) continue;  // only our relay talks to us
            }
            switch (proto::ReadType(buf, size_t(n))) {
            case proto::kHelloOk:
                if (!locked.load()) {
                    std::lock_guard<std::mutex> lock(srvMu);
                    bool known = false;
                    for (const auto& c : candidates) known = known || Same(c, from);
                    if (!known) break;
                    server = from;
                    locked = true;
                    char ip[64] = {};
                    inet_ntop(AF_INET, &from.sin_addr, ip, sizeof ip);
                    Log(std::string("voice: reached the voice server at ") + ip + ":" + std::to_string(ntohs(from.sin_port)));
                }
                lastOkMs = NowMs();
                rejected = false;
                break;
            case proto::kHelloBad:
                if (!locked.load()) {
                    bool known = false;
                    std::lock_guard<std::mutex> lock(srvMu);
                    for (const auto& c : candidates) known = known || Same(c, from);
                    if (!known) break;
                }
                if (!rejected) SetStatus("error:the voice server didn't accept our pass (rejoin the server)");
                rejected = true;
                break;
            case proto::kVoice:
                if (n > int(proto::kVoiceHeader + kTagSize) && !standby.load()) {
                    const uint32_t speaker = proto::GetU32(buf + proto::kHeader);
                    const uint16_t sq = proto::GetU16(buf + proto::kHeader + 4);
                    const uint64_t c = proto::GetU64(buf + proto::kVoiceAad);
                    const size_t len = size_t(n) - proto::kVoiceHeader - kTagSize;
                    if (!opener->Open(Dir::ToPlayer, c, buf, proto::kVoiceAad, buf + proto::kVoiceHeader, len, plain)) {
                        ++badPackets;  // not from our server, or tampered with
                        break;
                    }
                    ++received;
                    std::lock_guard<std::mutex> lock(mu);
                    auto& st = streams[speaker];
                    if (!st) st = std::make_unique<Stream>();
                    st->Push(sq, plain, len);
                }
                break;
            default:
                break;
            }
        }
        // Tell the relay we're gone (it would time us out anyway).
        SendControl(s, proto::kBye);
        closesocket(s);
    }

    void EncodeAndSend(const int16_t* raw) {
        // Level for the mic meter / lips, after the player's input volume.
        int peak = 0;
        double energy = 0;
        for (int i = 0; i < proto::kFrameSamples; ++i) {
            peak = std::max(peak, std::abs(int(raw[i])));
            energy += double(raw[i]) * raw[i];
        }
        micDb = peak > 0 ? 20.0f * std::log10(peak / 32768.0f) : -100.0f;
        const float rmsDb = energy > 0 ? float(10.0 * std::log10(energy / proto::kFrameSamples / (32768.0 * 32768.0))) : -100.0f;

        // Echo cancellation, noise suppression, auto gain (micproc.h). Also tells us how speech-like it is.
        int16_t pcm[proto::kFrameSamples];
        std::memcpy(pcm, raw, sizeof pcm);
        const float speech = proc.Process(pcm);
        speechProb = speech;

        bool open;
        if (pttMode.load()) {
            open = pttActive.load();
        } else {
            // Voice activity. Automatic: RNNoise thinks it's speech (not a fan, keyboard or cough) and it isn't
            // whisper-quiet. Manual: louder than the player's threshold. Both keep sending 300 ms after it stops
            // so word endings aren't clipped. The radio key also opens it, so radio never depends on this.
            const bool voice = vadAuto.load() ? (speech > 0.8f && rmsDb > -60.0f) : (rmsDb > vadThreshold.load());
            if (voice) vadHold = kVadHangover;
            else if (vadHold > 0) --vadHold;
            open = vadHold > 0 || pttActive.load();
        }

        // Radio check: keep the last utterance (speech or a held key). A new one after 1.5 s of quiet replaces it.
        if (open || speech > 0.5f) {
            const int64_t nowMs = NowMs();
            std::lock_guard<std::mutex> lock(checkMu);
            if (nowMs - lastSpeechMs > 1500) recent.clear();
            lastSpeechMs = nowMs;
            recent.emplace_back(pcm, pcm + proto::kFrameSamples);
            if (recent.size() > kCheckFrames) recent.pop_front();
        }

        const SOCKET s = sock.load();
        if (!open || !joined.load() || standby.load() || s == INVALID_SOCKET || !enc || !locked.load()) {
            sending = false;
            return;
        }
        sending = true;
        uint8_t opus[1000];
        const opus_int32 bytes = opus_encode(enc, pcm, proto::kFrameSamples, opus, opus_int32(sizeof opus));
        if (bytes <= 0) return;
        uint8_t pkt[proto::kMaxPacket];
        proto::PutHeader(pkt, proto::kVoice);
        proto::PutU32(pkt + proto::kHeader, myId.load());
        proto::PutU16(pkt + proto::kHeader + 4, seq++);
        {
            std::lock_guard<std::mutex> lock(ctrMu);
            const uint64_t c = NextCounter(ctr);
            proto::PutU64(pkt + proto::kVoiceAad, c);
            if (!sealer.Seal(Dir::ToServer, c, pkt, proto::kVoiceAad, opus, size_t(bytes), pkt + proto::kVoiceHeader)) return;
        }
        const size_t n = proto::kVoiceHeader + size_t(bytes) + kTagSize;
        sockaddr_in to;
        {
            std::lock_guard<std::mutex> lock(srvMu);
            to = server;
        }
        sendto(s, reinterpret_cast<const char*>(pkt), int(n), 0, reinterpret_cast<const sockaddr*>(&to), sizeof to);
        ++sent;
    }
};

VoiceClient& VoiceClient::Instance() {
    static VoiceClient* v = new VoiceClient();
    return *v;
}

VoiceClient::VoiceClient() : impl_(new Impl()) {
    impl_->mixer = &mixer_;
    int err = 0;
    impl_->enc = opus_encoder_create(proto::kSampleRate, 1, OPUS_APPLICATION_VOIP, &err);
    if (impl_->enc) {
        opus_encoder_ctl(impl_->enc, OPUS_SET_BITRATE(24000));
        opus_encoder_ctl(impl_->enc, OPUS_SET_INBAND_FEC(1));
        opus_encoder_ctl(impl_->enc, OPUS_SET_PACKET_LOSS_PERC(10));
        opus_encoder_ctl(impl_->enc, OPUS_SET_COMPLEXITY(5));
        opus_encoder_ctl(impl_->enc, OPUS_SET_SIGNAL(OPUS_SIGNAL_VOICE));
    } else {
        Log("voice: Opus encoder failed to start (" + std::to_string(err) + ")");
    }
    impl_->frame.reserve(proto::kFrameSamples);
}

std::string VoiceClient::Start(bool withAudio) {
    Impl& m = *impl_;
    WSADATA wsa;
    WSAStartup(MAKEWORD(2, 2), &wsa);
    if (withAudio && !m.audioStarted) {
        m.audioStarted = true;
        m.mic.StartCapture([this](const int16_t* mono, size_t frames) { OnCapture(mono, frames); });
        m.speakers.StartRender([this](int16_t* stereo, size_t frames) { MixOut(stereo, frames); });
    }
    std::lock_guard<std::mutex> lock(m.mu);
    if (m.status == "idle") m.status = "ready";
    return "";
}

std::string VoiceClient::Join(const std::string& host, uint16_t port, uint32_t voiceId, const std::string& tokenHex) {
    Impl& m = *impl_;
    uint8_t token[proto::kTokenSize];
    if (voiceId == 0 || !proto::FromHex(tokenHex, token, sizeof token)) return "bad voice pass";

    // "a,b,c": every address the server might be reachable on.
    std::vector<sockaddr_in> addrs;
    std::string text, unknown;
    size_t start = 0;
    while (start <= host.size()) {
        size_t comma = host.find(',', start);
        if (comma == std::string::npos) comma = host.size();
        std::string h = host.substr(start, comma - start);
        while (!h.empty() && h.front() == ' ') h.erase(h.begin());
        while (!h.empty() && h.back() == ' ') h.pop_back();
        start = comma + 1;
        if (h.empty()) continue;
        addrinfo hints{};
        hints.ai_family = AF_INET;
        hints.ai_socktype = SOCK_DGRAM;
        addrinfo* res = nullptr;
        if (getaddrinfo(h.c_str(), std::to_string(port).c_str(), &hints, &res) != 0 || !res) {
            unknown += (unknown.empty() ? "" : ", ") + h;
            continue;
        }
        bool dup = false;
        const sockaddr_in a = *reinterpret_cast<sockaddr_in*>(res->ai_addr);
        for (const auto& x : addrs) dup = dup || Impl::Same(x, a);
        if (!dup) {
            addrs.push_back(a);
            text += (text.empty() ? "" : ", ") + h;
        }
        freeaddrinfo(res);
    }
    if (addrs.empty()) return "can't find the voice server address (" + (unknown.empty() ? host : unknown) + ")";
    text += " port " + std::to_string(port);

    SOCKET s = socket(AF_INET, SOCK_DGRAM, IPPROTO_UDP);
    if (s == INVALID_SOCKET) return "could not create UDP socket";
    BOOL off = FALSE;
    DWORD ret = 0;
    WSAIoctl(s, _WSAIOW(IOC_VENDOR, 12) /* SIO_UDP_CONNRESET */, &off, sizeof off, nullptr, 0, &ret, nullptr, nullptr);
    DWORD timeout = 20;
    setsockopt(s, SOL_SOCKET, SO_RCVTIMEO, reinterpret_cast<const char*>(&timeout), sizeof timeout);
    int bufSize = 1 << 19;
    setsockopt(s, SOL_SOCKET, SO_RCVBUF, reinterpret_cast<const char*>(&bufSize), sizeof bufSize);
    sockaddr_in local{};
    local.sin_family = AF_INET;
    bind(s, reinterpret_cast<sockaddr*>(&local), sizeof local);  // any port

    auto opener = std::make_shared<AesGcm>();
    if (!opener->SetKey(token)) { closesocket(s); return "could not set up encryption"; }
    const uint64_t gen = ++m.joinGen;  // ends the previous connection's thread
    {
        std::lock_guard<std::mutex> lock(m.mu);
        {
            std::lock_guard<std::mutex> srvLock(m.srvMu);
            m.candidates = addrs;
            m.candidateText = text;
            m.locked = false;
        }
        std::memcpy(m.token, token, sizeof token);
        std::lock_guard<std::mutex> ctrLock(m.ctrMu);
        if (!m.sealer.SetKey(token)) return "could not set up encryption";
        m.streams.clear();
        m.status = "joining";
    }
    m.myId = voiceId;
    m.lastOkMs = 0;
    m.standby = false;
    m.joined = true;
    m.sock = s;
    Log("voice: joining " + text + " as voice id " + std::to_string(voiceId) +
        (unknown.empty() ? "" : " (couldn't look up: " + unknown + ")"));
    std::thread([&m, s, gen, opener] { m.NetLoop(s, gen, opener); }).detach();
    return "";
}

void VoiceClient::Leave() {
    Impl& m = *impl_;
    m.joined = false;
    m.locked = false;
    ++m.joinGen;
    m.sock = INVALID_SOCKET;  // the net thread closes it
    m.myId = 0;
    for (auto& g : m.garbleGain) g = 0.0f;
    std::lock_guard<std::mutex> lock(m.mu);
    m.streams.clear();
    m.status = "ready";
}

void VoiceClient::Standby() {
    Impl& m = *impl_;
    m.standby = true;
    for (auto& g : m.garbleGain) g = 0.0f;  // no scrambled radio between missions
    std::lock_guard<std::mutex> lock(m.mu);
    m.streams.clear();
    if (m.joined.load()) m.status = "standby";
}

std::string VoiceClient::SetAudio(const std::string& key, const std::string& value) {
    Impl& m = *impl_;
    auto number = [&](int lo, int hi, int& out) -> std::string {
        char* end = nullptr;
        const double v = std::strtod(value.c_str(), &end);
        if (end == value.c_str()) return key + ": not a number";
        out = std::clamp(int(std::lround(v)), lo, hi);
        return "";
    };
    const bool flag = value == "1" || value == "true";
    int n = 0;
    std::string err;
    if (key == "input_device") m.mic.SetDevice(value);
    else if (key == "output_device") m.speakers.SetDevice(value);
    else if (key == "input_volume") { err = number(0, 100, n); if (err.empty()) m.inputVolume = n; }
    else if (key == "output_volume") { err = number(0, 200, n); if (err.empty()) m.outputVolume = n; }
    else if (key == "vad_auto") m.vadAuto = flag;
    else if (key == "vad_threshold") { err = number(-100, 0, n); if (err.empty()) m.vadThreshold = float(n); }
    else if (key == "voice_mode") {
        if (value == "ptt") m.pttMode = true;
        else if (value == "vad") m.pttMode = false;
        else err = "voice_mode: expected vad or ptt, got " + value;
    }
    else if (key == "noise_suppression") m.proc.SetNoiseSuppression(flag);
    else if (key == "echo_cancellation") m.proc.SetEchoCancellation(flag);
    else if (key == "agc") m.proc.SetAutoGain(flag);
    else err = "unknown audio setting " + key;
    return err;
}

void VoiceClient::SetPtt(bool active) { impl_->pttActive = active; }

float VoiceClient::RadioCheck(bool radio) {
    Impl& m = *impl_;
    std::lock_guard<std::mutex> lock(m.checkMu);
    m.playback.assign(m.recent.begin(), m.recent.end());
    m.checkRadio = radio;
    return m.playback.size() * proto::kFrameSamples / float(proto::kSampleRate);
}

void VoiceClient::SetEcho(bool on, bool radio) {
    impl_->echo = on;
    impl_->echoRadio = radio;
}

float VoiceClient::MicLevelDb() const { return impl_->micDb.load(); }

std::string VoiceClient::Speaking() const {
    Impl& m = *impl_;
    std::string out;
    const uint32_t me = m.myId.load();
    if (m.sending.load() && me) out = std::to_string(me);
    std::lock_guard<std::mutex> lock(m.mu);
    const auto now = Clock::now();
    for (auto& [id, st] : m.streams) {
        if (id == me) continue;
        if (now - st->lastRecv < milliseconds(300)) {
            if (!out.empty()) out += ",";
            out += std::to_string(id);
        }
    }
    return out;
}

std::string VoiceClient::Status() const {
    std::lock_guard<std::mutex> lock(impl_->mu);
    return impl_->status;
}

std::string VoiceClient::MyId() const {
    const uint32_t id = impl_->myId.load();
    return id ? std::to_string(id) : "";
}

std::string VoiceClient::Stats() const {
    Impl& m = *impl_;
    size_t streams;
    {
        std::lock_guard<std::mutex> lock(m.mu);
        streams = m.streams.size();
    }
    return "sent " + std::to_string(m.sent.load()) + " received " + std::to_string(m.received.load()) +
           " concealed " + std::to_string(m.concealedFrames.load()) + " bad " + std::to_string(m.badPackets.load()) +
           " streams " + std::to_string(streams) +
           " mic " + m.mic.LastError() + " out " + m.speakers.LastError();
}

void VoiceClient::SetGarble(int slot, float gain, float pan, float quality) {
    if (slot < 0 || slot >= Impl::kGarbleSlots) return;
    impl_->garbleGain[slot] = std::clamp(gain, 0.0f, 2.0f);
    impl_->garblePan[slot] = std::clamp(pan, -1.0f, 1.0f);
    impl_->garbleQ[slot] = std::clamp(quality, 0.05f, 1.0f);
}

void VoiceClient::OnCapture(const int16_t* mono48k, size_t frames) {
    Impl& m = *impl_;
    const int vol = m.inputVolume.load();
    for (size_t i = 0; i < frames; ++i) {
        int v = mono48k[i];
        if (vol != 100) v = std::clamp(v * vol / 100, -32768, 32767);
        m.frame.push_back(int16_t(v));
        if (int(m.frame.size()) == proto::kFrameSamples) {
            m.EncodeAndSend(m.frame.data());
            m.frame.clear();
        }
    }
}

void VoiceClient::MixOut(int16_t* stereo48k, size_t frames) {
    Impl& m = *impl_;
    std::memset(stereo48k, 0, frames * 2 * sizeof(int16_t));
    const size_t chunk = proto::kFrameSamples;
    std::vector<float> acc(chunk * 2);
    int16_t mono[proto::kFrameSamples];
    int16_t st[proto::kFrameSamples * 2];
    const float outGain = m.outputVolume.load() / 100.0f;
    const uint32_t me = m.myId.load();

    for (size_t off = 0; off + chunk <= frames; off += chunk) {
        std::fill(acc.begin(), acc.end(), 0.0f);
        std::lock_guard<std::mutex> lock(m.mu);
        for (auto it = m.streams.begin(); it != m.streams.end();) {
            Stream& s = *it->second;
            if (!s.playing && s.queue.empty() && Clock::now() - s.lastRecv > std::chrono::seconds(30)) {
                it = m.streams.erase(it);  // gone quiet for a long time (left, or out of range)
                continue;
            }
            const int before = s.concealed;
            if (s.Pull(mono)) {
                if (s.concealed > before) ++m.concealedFrames;
                for (size_t i = 0; i < chunk; ++i) st[2 * i] = st[2 * i + 1] = mono[i];
                bool mute = false;
                if (it->first == me) {
                    // Echo test: our own voice back from the server.
                    SpeakerParams p;
                    p.gain = m.echo.load() ? 1.0f : 0.0f;
                    p.radio = m.echoRadio.load();
                    p.quality = 0.8f;
                    m.mixer->ProcessWith(it->first, p, st, chunk, proto::kSampleRate, 2, mute);
                } else {
                    m.mixer->Process(it->first, st, chunk, proto::kSampleRate, 2, mute);
                }
                if (!mute)
                    for (size_t i = 0; i < chunk * 2; ++i) acc[i] += st[i];
            }
            ++it;
        }
        // Radio check playback: our own voice, only on this PC.
        {
            std::vector<int16_t> frame;
            bool asRadio = true;
            {
                std::lock_guard<std::mutex> ck(m.checkMu);
                if (!m.playback.empty()) {
                    frame = std::move(m.playback.front());
                    m.playback.pop_front();
                    asRadio = m.checkRadio;
                }
            }
            if (!frame.empty()) {
                for (size_t i = 0; i < chunk; ++i) st[2 * i] = st[2 * i + 1] = frame[i];
                SpeakerParams p;
                p.gain = 1.0f;
                p.radio = asRadio;
                p.quality = 0.85f;
                bool mute = false;
                m.mixer->ProcessWith(0xFFFFFFFFull + 1, p, st, chunk, proto::kSampleRate, 2, mute);
                if (!mute)
                    for (size_t i = 0; i < chunk * 2; ++i) acc[i] += st[i];
            }
        }
        // Scrambled radio: digital "hash" - short bursts of noise and buzz at random levels and pitches,
        // put through the same radio effect as voices.
        for (int g = 0; g < Impl::kGarbleSlots; ++g) {
            const float gain = m.garbleGain[g].load();
            if (gain <= 0.0f) { m.garbleLeft[g] = 0; continue; }
            std::uniform_real_distribution<float> unit(0.0f, 1.0f);
            for (size_t i = 0; i < chunk; ++i) {
                if (m.garbleLeft[g] <= 0) {
                    m.garbleLeft[g] = int(proto::kSampleRate * (0.008f + unit(m.garbleRng) * 0.035f));
                    m.garbleLevel[g] = unit(m.garbleRng) < 0.12f ? 0.1f : 0.35f + unit(m.garbleRng) * 0.65f;
                    m.garbleStep[g] = (250.0f + unit(m.garbleRng) * 1800.0f) / float(proto::kSampleRate);
                }
                --m.garbleLeft[g];
                m.garblePhase[g] += m.garbleStep[g];
                if (m.garblePhase[g] >= 1.0f) m.garblePhase[g] -= 1.0f;
                const float buzz = m.garblePhase[g] < 0.5f ? 1.0f : -1.0f;
                const float noise = unit(m.garbleRng) * 2.0f - 1.0f;
                const float v = m.garbleLevel[g] * (0.65f * noise + 0.35f * buzz) * 9000.0f;
                st[2 * i] = st[2 * i + 1] = int16_t(v);
            }
            SpeakerParams p;
            p.gain = gain;
            p.pan = m.garblePan[g].load();
            p.radio = true;
            p.quality = m.garbleQ[g].load();
            bool mute = false;
            m.mixer->ProcessWith(0xFFFFFFFFull + 2 + uint64_t(g), p, st, chunk, proto::kSampleRate, 2, mute);
            if (!mute)
                for (size_t i = 0; i < chunk * 2; ++i) acc[i] += st[i];
        }
        for (size_t i = 0; i < chunk * 2; ++i) {
            const float v = acc[i] * outGain;
            stereo48k[off * 2 + i] = int16_t(std::clamp(v, -32768.0f, 32767.0f));
        }
        m.proc.OnPlayback(stereo48k + off * 2, chunk);  // echo cancellation's reference
    }
}

}  // namespace dr
