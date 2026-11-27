#include "netinfo.h"

#include <winsock2.h>
#include <ws2tcpip.h>
#include <iphlpapi.h>
#include <windows.h>
#include <natupnp.h>
#include <oleauto.h>

#include <memory>

namespace dr {
namespace {

std::wstring Wide(const std::string& s) {
    return std::wstring(s.begin(), s.end());  // IP addresses and fixed ASCII text only
}

std::string Narrow(const wchar_t* w) {
    std::string s;
    for (; w && *w; ++w) s += char(*w);
    return s;
}

struct Bstr {
    BSTR b;
    explicit Bstr(const std::wstring& s) : b(SysAllocString(s.c_str())) {}
    ~Bstr() { SysFreeString(b); }
};

template <class T>
struct Com {
    T* p = nullptr;
    ~Com() { if (p) p->Release(); }
    T** operator&() { return &p; }
    T* operator->() { return p; }
    explicit operator bool() const { return p != nullptr; }
};

}  // namespace

bool IsPublicIPv4(const std::string& ip) {
    in_addr a{};
    if (inet_pton(AF_INET, ip.c_str(), &a) != 1) return false;
    const uint32_t v = ntohl(a.s_addr);
    auto in = [v](uint32_t net, int bits) { return (v >> (32 - bits)) == (net >> (32 - bits)); };
    return !(in(0x0A000000, 8) || in(0xAC100000, 12) || in(0xC0A80000, 16) || in(0x64400000, 10) ||
             in(0xA9FE0000, 16) || in(0x7F000000, 8) || v == 0);
}

std::vector<LocalAddress> LocalIPv4Addresses() {
    std::vector<LocalAddress> out;
    ULONG size = 16 * 1024;
    std::unique_ptr<uint8_t[]> buf;
    ULONG rc = ERROR_BUFFER_OVERFLOW;
    for (int tries = 0; tries < 3 && rc == ERROR_BUFFER_OVERFLOW; ++tries) {
        buf.reset(new uint8_t[size]);
        rc = GetAdaptersAddresses(AF_INET, GAA_FLAG_SKIP_ANYCAST | GAA_FLAG_SKIP_MULTICAST | GAA_FLAG_SKIP_DNS_SERVER |
                                               GAA_FLAG_INCLUDE_GATEWAYS,
                                  nullptr, reinterpret_cast<IP_ADAPTER_ADDRESSES*>(buf.get()), &size);
    }
    if (rc != NO_ERROR) return out;
    for (auto* ad = reinterpret_cast<IP_ADAPTER_ADDRESSES*>(buf.get()); ad; ad = ad->Next) {
        if (ad->OperStatus != IfOperStatusUp || ad->IfType == IF_TYPE_SOFTWARE_LOOPBACK) continue;
        // Virtual switches with no gateway (Hyper-V, WSL, VPN host-only) can't reach players.
        if (!ad->FirstGatewayAddress) continue;
        for (auto* u = ad->FirstUnicastAddress; u; u = u->Next) {
            char ip[64] = {};
            inet_ntop(AF_INET, &reinterpret_cast<sockaddr_in*>(u->Address.lpSockaddr)->sin_addr, ip, sizeof ip);
            LocalAddress a{ip, IsPublicIPv4(ip)};
            if (a.ip.rfind("169.254.", 0) == 0) continue;
            out.push_back(a);
        }
    }
    return out;
}

std::string UpnpForwardUdp(uint16_t port, const std::string& internalIp, std::string& why) {
    const HRESULT init = CoInitializeEx(nullptr, COINIT_MULTITHREADED);
    std::string result;
    do {
        Com<IUPnPNAT> nat;
        if (FAILED(CoCreateInstance(__uuidof(UPnPNAT), nullptr, CLSCTX_ALL, __uuidof(IUPnPNAT), reinterpret_cast<void**>(&nat)))) {
            why = "Windows UPnP is not available";
            break;
        }
        Com<IStaticPortMappingCollection> maps;
        // Windows finds the router in the background; the first asks often come back empty.
        for (int tries = 0; tries < 4 && !maps; ++tries) {
            if (tries) Sleep(2000);
            if (FAILED(nat->get_StaticPortMappingCollection(&maps))) maps.p = nullptr;
        }
        if (!maps) {
            why = "no router answered UPnP (turned off on the router, or not a home router)";
            break;
        }
        Bstr udp(L"UDP");
        Com<IStaticPortMapping> map;
        HRESULT hr = maps->get_Item(port, udp.b, &map);
        if (FAILED(hr) || !map) {
            Bstr ip(Wide(internalIp));
            Bstr desc(L"Arma 3 Radio voice");
            hr = maps->Add(port, udp.b, port, ip.b, VARIANT_TRUE, desc.b, &map);
            if (FAILED(hr) || !map) {
                char b[96];
                snprintf(b, sizeof b, "the router refused to forward the port (0x%08lX)", static_cast<unsigned long>(hr));
                why = b;
                break;
            }
        } else {
            BSTR cur = nullptr;
            if (SUCCEEDED(map->get_InternalClient(&cur)) && cur) {
                if (Narrow(cur) != internalIp) why = "port already forwarded to " + Narrow(cur) + " (another PC?)";
                SysFreeString(cur);
            }
        }
        BSTR ext = nullptr;
        if (SUCCEEDED(map->get_ExternalIPAddress(&ext)) && ext) {
            result = Narrow(ext);
            SysFreeString(ext);
        }
        if (result.empty() && why.empty()) why = "the router didn't say its public address";
    } while (false);
    if (SUCCEEDED(init)) CoUninitialize();
    return result;
}

}  // namespace dr
