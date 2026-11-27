// Where players can reach this server's voice relay, worked out without any outside service:
//   - this PC's own IPv4 addresses (a rented server usually has its public address right on its network card)
//   - the home router, asked over UPnP (built into Windows) to forward the voice port to this PC, which
//     also tells us the router's public address
// Players' games try every address at once and keep the first that answers (voice.h).
#pragma once

#include <cstdint>
#include <string>
#include <vector>

namespace dr {

struct LocalAddress {
    std::string ip;
    bool isPublic = false;  // not 10/8, 172.16/12, 192.168/16, 100.64/10 (CGNAT), 169.254/16, 127/8
};

std::vector<LocalAddress> LocalIPv4Addresses();
bool IsPublicIPv4(const std::string& ip);

// Asks the router to forward UDP `port` to `internalIp`:`port` (keeps an existing mapping). Slow (seconds):
// call from a background thread. Returns the router's public address, or "" with `why` filled in.
std::string UpnpForwardUdp(uint16_t port, const std::string& internalIp, std::string& why);

}  // namespace dr
