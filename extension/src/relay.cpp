#include "relay.h"

#include <winsock2.h>
#include <ws2tcpip.h>
#include <windows.h>
#include <bcrypt.h>

#include <algorithm>
#include <atomic>
#include <chrono>
#include <cstdlib>
#include <cstring>
#include <memory>
#include <mutex>
#include <thread>

#include "crypto.h"
#include "netinfo.h"
#include "proto.h"
#include "util.h"

namespace dr {
namespace proto {

std::string ToHex(const uint8_t* data, size_t n) {
    static const char* d = "0123456789abcdef";
    std::string s;
    for (size_t i = 0; i < n; ++i) { s += d[data[i] >> 4]; s += d[data[i] & 15]; }
    return s;
}

bool FromHex(const std::string& hex, uint8_t* out, size_t n) {
    if (hex.size() != n * 2) return false;
    auto v = [](char c) -> int {
        if (c >= '0' && c <= '9') return c - '0';
        if (c >= 'a' && c <= 'f') return c - 'a' + 10;
        if (c >= 'A' && c <= 'F') return c - 'A' + 10;
        return -1;
    };
    for (size_t i = 0; i < n; ++i) {
        const int hi = v(hex[2 * i]), lo = v(hex[2 * i + 1]);
        if (hi < 0 || lo < 0) return false;
        out[i] = uint8_t(hi * 16 + lo);
    }
    return true;
}

}  // namespace proto

namespace {

using Clock = std::chrono::steady_clock;

bool SameAddr(const sockaddr_in& a, const sockaddr_in& b) {
    return a.sin_addr.s_addr == b.sin_addr.s_addr && a.sin_port == b.sin_port;
}

}  // namespace

struct Relay::Impl {
    struct Player {
        uint32_t id = 0;
        uint8_t token[proto::kTokenSize] = {};
        std::unique_ptr<AesGcm> cipher = std::make_unique<AesGcm>();  // key = token
        uint64_t lastHelloCtr = 0;  // a HELLO must beat this (copied HELLOs are ignored)
        uint64_t sendCtr = 0;       // our counter for packets sealed to this player
        bool hasAddr = false;
        sockaddr_in addr{};
        Clock::time_point lastSeen{};
        bool echo = false;
    };

    mutable std::mutex mu;
    SOCKET sock = INVALID_SOCKET;
    uint16_t port = 0;
    std::atomic<bool> running{false};
    std::thread thread;
    uint32_t nextId = 1;
    std::unordered_map<std::string, uint32_t> keyToId;
    std::unordered_map<uint32_t, Player> players;
    std::unordered_map<uint32_t, Route> routes;
    std::atomic<uint64_t> forwarded{0};
    std::atomic<uint64_t> rejected{0};    // packets that failed to decrypt / came from the wrong address
    std::atomic<uint64_t> generation{0};  // a restarted relay's old thread must not touch the new socket

    // Reachability (netinfo.h), filled by a background thread after Start.
    mutable std::mutex netMu;
    std::vector<std::string> publicIps, lanIps;
    std::string upnpIp, report;

    void DiscoverNetwork(uint16_t p) {
        const auto locals = LocalIPv4Addresses();
        std::vector<std::string> pub, lan;
        for (const auto& a : locals) (a.isPublic ? pub : lan).push_back(a.ip);
        {
            std::lock_guard<std::mutex> lock(netMu);
            publicIps = pub;
            lanIps = lan;
        }
        std::string upnp, why, rep;
        if (!lan.empty()) upnp = UpnpForwardUdp(p, lan.front(), why);
        if (!upnp.empty() && !IsPublicIPv4(upnp)) {
            why = "the router's own address " + upnp + " is not public (double NAT / carrier NAT)";
            upnp.clear();
        }
        auto join = [](const std::vector<std::string>& v) {
            std::string r;
            for (const auto& x : v) r += (r.empty() ? "" : ", ") + x;
            return r.empty() ? std::string("none") : r;
        };
        if (!pub.empty()) {
            rep = "players reach voice on " + join(pub) + " UDP " + std::to_string(p) +
                  " (public address on this PC; make sure the firewall allows it)";
        } else if (!upnp.empty()) {
            rep = "router forwards UDP " + std::to_string(p) + " (UPnP); players reach voice on " + upnp;
        } else {
            rep = "NO public address found and UPnP failed (" + why + "): players outside this network can't reach voice. "
                  "Forward UDP " + std::to_string(p) + " to " + (lan.empty() ? std::string("this PC") : lan.front()) +
                  " on the router and set 'Voice server address' to the public IP.";
        }
        if (!upnp.empty() && !why.empty()) rep += " (note: " + why + ")";
        Log("relay: " + rep + " | local: " + join(pub) + " / " + join(lan));
        std::lock_guard<std::mutex> lock(netMu);
        upnpIp = upnp;
        report = rep;
    }

    void Loop(SOCKET s, uint64_t gen) {
        uint8_t buf[proto::kMaxPacket];
        uint8_t plain[proto::kMaxPacket];
        uint8_t out[proto::kMaxPacket];
        while (running.load() && generation.load() == gen) {
            sockaddr_in from{};
            int fromLen = sizeof from;
            const int n = recvfrom(s, reinterpret_cast<char*>(buf), sizeof buf, 0,
                                   reinterpret_cast<sockaddr*>(&from), &fromLen);
            if (n <= 0) continue;  // timeout (so Stop is noticed) or ICMP "port unreachable" noise
            const uint8_t type = proto::ReadType(buf, size_t(n));
            if (type == proto::kHello && n == int(proto::kHelloSize)) {
                const uint32_t id = proto::GetU32(buf + proto::kHeader);
                const uint64_t ctr = proto::GetU64(buf + proto::kHelloAad);
                bool ok = false;
                {
                    std::lock_guard<std::mutex> lock(mu);
                    auto it = players.find(id);
                    uint8_t flags = 0;
                    if (it != players.end() && ctr > it->second.lastHelloCtr &&
                        it->second.cipher->Open(Dir::ToServer, ctr, buf, proto::kHelloAad, buf + proto::kHelloAad + 8, 1, &flags)) {
                        Player& p = it->second;
                        if (!p.hasAddr || !SameAddr(p.addr, from)) {
                            char ip[64] = {};
                            inet_ntop(AF_INET, &from.sin_addr, ip, sizeof ip);
                            Log("relay: voice id " + std::to_string(id) + " connected from " + ip + ":" + std::to_string(ntohs(from.sin_port)));
                        }
                        p.lastHelloCtr = ctr;
                        p.addr = from;
                        p.hasAddr = true;
                        p.lastSeen = Clock::now();
                        p.echo = (flags & proto::kFlagEcho) != 0;
                        ok = true;
                    } else if (it != players.end() && ctr <= it->second.lastHelloCtr && it->second.hasAddr &&
                               SameAddr(it->second.addr, from)) {
                        continue;  // an old HELLO arriving late from the player's own address: ignore quietly
                    }
                }
                if (!ok) ++rejected;
                size_t len = proto::PutHeader(out, ok ? proto::kHelloOk : proto::kHelloBad);
                if (ok) { proto::PutU32(out + len, id); len += 4; }
                sendto(s, reinterpret_cast<const char*>(out), int(len), 0, reinterpret_cast<sockaddr*>(&from), sizeof from);
            } else if (type == proto::kVoice && n > int(proto::kVoiceHeader + kTagSize)) {
                const uint32_t id = proto::GetU32(buf + proto::kHeader);
                const uint64_t ctr = proto::GetU64(buf + proto::kVoiceAad);
                const size_t len = size_t(n) - proto::kVoiceHeader - kTagSize;
                std::lock_guard<std::mutex> lock(mu);
                auto it = players.find(id);
                if (it == players.end() || !it->second.hasAddr || !SameAddr(it->second.addr, from) ||
                    !it->second.cipher->Open(Dir::ToServer, ctr, buf, proto::kVoiceAad, buf + proto::kVoiceHeader, len, plain)) {
                    ++rejected;
                    continue;
                }
                Player& sp = it->second;
                sp.lastSeen = Clock::now();
                // Seal a copy for one listener with THEIR key and send it.
                auto sendTo = [&](Player& l) {
                    std::memcpy(out, buf, proto::kVoiceAad);  // magic, type, speaker id, seq
                    const uint64_t c = NextCounter(l.sendCtr);
                    proto::PutU64(out + proto::kVoiceAad, c);
                    if (!l.cipher->Seal(Dir::ToPlayer, c, out, proto::kVoiceAad, plain, len, out + proto::kVoiceHeader)) return;
                    sendto(s, reinterpret_cast<const char*>(out), n, 0, reinterpret_cast<const sockaddr*>(&l.addr), sizeof l.addr);
                    ++forwarded;
                };
                if (sp.echo) sendTo(sp);
                auto r = routes.find(id);
                if (r == routes.end()) continue;
                if (r->second.everyone) {
                    for (auto& [lid, lp] : players)
                        if (lid != id && lp.hasAddr) sendTo(lp);
                } else {
                    for (uint32_t lid : r->second.listeners) {
                        if (lid == id) continue;
                        auto l = players.find(lid);
                        if (l != players.end() && l->second.hasAddr) sendTo(l->second);
                    }
                }
            } else if (type == proto::kBye && n == int(proto::kByeSize)) {
                const uint32_t id = proto::GetU32(buf + proto::kHeader);
                const uint64_t ctr = proto::GetU64(buf + proto::kHelloAad);
                std::lock_guard<std::mutex> lock(mu);
                auto it = players.find(id);
                if (it != players.end() && it->second.hasAddr && SameAddr(it->second.addr, from) &&
                    it->second.cipher->Open(Dir::ToServer, ctr, buf, proto::kHelloAad, buf + proto::kHelloAad + 8, 0, plain)) {
                    it->second.hasAddr = false;
                }
            }
        }
    }
};

Relay& Relay::Instance() {
    static Relay* r = new Relay();
    return *r;
}

std::string Relay::Start(uint16_t port) {
    if (!impl_) impl_ = new Impl();
    if (impl_->running.load()) {
        return impl_->port == port ? "" : "relay already running on port " + std::to_string(impl_->port);
    }
    WSADATA wsa;
    if (WSAStartup(MAKEWORD(2, 2), &wsa) != 0) return "WSAStartup failed";
    SOCKET s = socket(AF_INET, SOCK_DGRAM, IPPROTO_UDP);
    if (s == INVALID_SOCKET) return "could not create UDP socket";
    // Don't let an ICMP "port unreachable" from a player who left break recvfrom.
    BOOL off = FALSE;
    DWORD ret = 0;
    WSAIoctl(s, _WSAIOW(IOC_VENDOR, 12) /* SIO_UDP_CONNRESET */, &off, sizeof off, nullptr, 0, &ret, nullptr, nullptr);
    DWORD timeout = 200;
    setsockopt(s, SOL_SOCKET, SO_RCVTIMEO, reinterpret_cast<const char*>(&timeout), sizeof timeout);
    int bufSize = 1 << 20;
    setsockopt(s, SOL_SOCKET, SO_RCVBUF, reinterpret_cast<const char*>(&bufSize), sizeof bufSize);
    setsockopt(s, SOL_SOCKET, SO_SNDBUF, reinterpret_cast<const char*>(&bufSize), sizeof bufSize);
    sockaddr_in addr{};
    addr.sin_family = AF_INET;
    addr.sin_addr.s_addr = htonl(INADDR_ANY);
    addr.sin_port = htons(port);
    if (bind(s, reinterpret_cast<sockaddr*>(&addr), sizeof addr) != 0) {
        const int err = WSAGetLastError();
        closesocket(s);
        return "could not open UDP port " + std::to_string(port) + " (error " + std::to_string(err) + ", in use?)";
    }
    impl_->sock = s;
    impl_->port = port;
    impl_->running = true;
    const uint64_t gen = ++impl_->generation;
    impl_->thread = std::thread([this, s, gen] { impl_->Loop(s, gen); });
    impl_->thread.detach();
    Log("relay: listening on UDP " + std::to_string(port));
    {
        std::lock_guard<std::mutex> lock(impl_->netMu);
        impl_->report.clear();
    }
    std::thread([this, port] { impl_->DiscoverNetwork(port); }).detach();
    return "";
}

void Relay::Stop() {
    if (!impl_ || !impl_->running.load()) return;
    impl_->running = false;
    closesocket(impl_->sock);  // wakes recvfrom
    impl_->sock = INVALID_SOCKET;
    std::lock_guard<std::mutex> lock(impl_->mu);
    impl_->players.clear();
    impl_->keyToId.clear();
    impl_->routes.clear();
    Log("relay: stopped");
}

std::string Relay::Register(const std::string& key) {
    if (!impl_ || !impl_->running.load()) return "";
    std::lock_guard<std::mutex> lock(impl_->mu);
    uint32_t id;
    auto k = impl_->keyToId.find(key);
    if (k != impl_->keyToId.end() && impl_->players.count(k->second)) {
        id = k->second;
    } else {
        id = impl_->nextId++;
        impl_->keyToId[key] = id;
        Impl::Player p;
        p.id = id;
        if (BCryptGenRandom(nullptr, p.token, sizeof p.token, BCRYPT_USE_SYSTEM_PREFERRED_RNG) != 0) return "";
        if (!p.cipher->SetKey(p.token)) return "";
        impl_->players.emplace(id, std::move(p));
        Log("relay: registered voice id " + std::to_string(id) + " for owner " + key);
    }
    return std::to_string(id) + "|" + proto::ToHex(impl_->players[id].token, proto::kTokenSize);
}

void Relay::Unregister(const std::string& key) {
    if (!impl_) return;
    std::lock_guard<std::mutex> lock(impl_->mu);
    auto k = impl_->keyToId.find(key);
    if (k == impl_->keyToId.end()) return;
    impl_->players.erase(k->second);
    impl_->routes.erase(k->second);
    impl_->keyToId.erase(k);
}

void Relay::SetRoutes(std::unordered_map<uint32_t, Route> routes) {
    if (!impl_) return;
    std::lock_guard<std::mutex> lock(impl_->mu);
    impl_->routes = std::move(routes);
}

std::string Relay::Status() const {
    if (!impl_ || !impl_->running.load()) return "off";
    std::lock_guard<std::mutex> lock(impl_->mu);
    int connected = 0;
    const auto now = Clock::now();
    for (auto& [id, p] : impl_->players)
        if (p.hasAddr && now - p.lastSeen < std::chrono::seconds(10)) ++connected;
    return "running|" + std::to_string(impl_->port) + "|" + std::to_string(connected) + "|" + std::to_string(impl_->forwarded.load()) +
           "|" + std::to_string(impl_->rejected.load());
}

bool Relay::ParseRoute(const std::string& entry, uint32_t& speaker, Route& out) {
    const size_t bar = entry.find('|');
    if (bar == std::string::npos || bar == 0) return false;
    char* end = nullptr;
    const unsigned long sp = std::strtoul(entry.c_str(), &end, 10);
    if (end != entry.c_str() + bar || sp == 0) return false;
    speaker = uint32_t(sp);
    out = Route{};
    const std::string rest = entry.substr(bar + 1);
    if (rest == "*") { out.everyone = true; return true; }
    size_t start = 0;
    while (start < rest.size()) {
        size_t comma = rest.find(',', start);
        if (comma == std::string::npos) comma = rest.size();
        const std::string part = rest.substr(start, comma - start);
        if (!part.empty()) {
            const unsigned long id = std::strtoul(part.c_str(), &end, 10);
            if (*end != '\0' || id == 0) return false;
            out.listeners.push_back(uint32_t(id));
        }
        start = comma + 1;
    }
    return true;
}

}  // namespace dr

namespace dr {

std::string Relay::Addresses() const {
    if (!impl_) return "";
    std::lock_guard<std::mutex> lock(impl_->netMu);
    std::vector<std::string> all = impl_->publicIps;
    if (!impl_->upnpIp.empty()) all.push_back(impl_->upnpIp);
    all.insert(all.end(), impl_->lanIps.begin(), impl_->lanIps.end());
    std::string out;
    std::vector<std::string> seen;
    for (const auto& a : all) {
        if (std::find(seen.begin(), seen.end(), a) != seen.end()) continue;
        seen.push_back(a);
        out += (out.empty() ? "" : ",") + a;
    }
    return out;
}

std::string Relay::NetworkReport() const {
    if (!impl_) return "";
    std::lock_guard<std::mutex> lock(impl_->netMu);
    return impl_->report;
}

}  // namespace dr
