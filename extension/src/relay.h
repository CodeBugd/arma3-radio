// The voice relay that runs inside the extension on the Arma server (dedicated, or the host's game).
//
// It owns one UDP socket. Players say HELLO with the id + token the server handed them in game, then
// send their compressed voice. The relay forwards each packet only to the listeners that the server's
// mission scripts say may hear that speaker (SetRoutes, ~4x a second). It never decodes or mixes audio.
#pragma once

#include <cstdint>
#include <string>
#include <unordered_map>
#include <vector>

namespace dr {

struct Route {
    bool everyone = false;           // e.g. talking on a radio (channels are checked by the listener)
    std::vector<uint32_t> listeners; // otherwise: just these voice ids
};

class Relay {
public:
    static Relay& Instance();  // leaked on purpose, like the client

    // Opens the UDP port and starts the relay thread. "" = OK (or already running on that port).
    std::string Start(uint16_t port);
    void Stop();

    // Hands out a voice id + secret token for one player (key = the player's network owner id, so the
    // same player gets the same id back after a respawn or re-ask). Returns "id|tokenhex", or "" if not running.
    std::string Register(const std::string& key);
    // Forget a player who left (key as above).
    void Unregister(const std::string& key);

    // Replaces the routing table. Speakers with no entry are heard by nobody.
    void SetRoutes(std::unordered_map<uint32_t, Route> routes);

    // "off" | "running|<port>|<players connected>|<packets forwarded>|<packets rejected>"
    std::string Status() const;

    // Addresses players can try, best first: this PC's public addresses, the router's public address (UPnP),
    // then this PC's local-network addresses. Comma-separated; filled in a few seconds after Start.
    std::string Addresses() const;
    // One line for the server log about reachability (public address found? router forwarding?). "" until known.
    std::string NetworkReport() const;

    // Parses one "speakerId|*" or "speakerId|id,id,id" entry from SQF. false if malformed.
    static bool ParseRoute(const std::string& entry, uint32_t& speaker, Route& out);

private:
    Relay() = default;
    struct Impl;
    Impl* impl_ = nullptr;
};

}  // namespace dr
