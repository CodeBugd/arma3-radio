// Wire format between players and the voice relay that runs on the Arma server (UDP).
//
// Every packet starts with the 4-byte magic "A3S2" and a 1-byte type. Numbers are little-endian.
// Everything after the clear header is AES-128-GCM sealed (crypto.h) with the player's own key (their
// 16-byte voice pass): the clear header is authenticated as AAD, ctr is the nonce counter, tag is 12 bytes.
//
//   HELLO      player -> server  magic 1 | id u32 | ctr u64 | sealed(flags u8: bit0 echo test) | tag
//   HELLO_OK   server -> player  magic 2 | id u32
//   HELLO_BAD  server -> player  magic 3                       (unknown id, or it didn't decrypt)
//   VOICE      player -> server  magic 4 | id u32 | seq u16 | ctr u64 | sealed(opus) | tag   (speaker's key)
//   VOICE      server -> player  magic 4 | speakerId u32 | seq u16 | ctr u64 | sealed(opus) | tag (LISTENER's key)
//   BYE        player -> server  magic 5 | id u32 | ctr u64 | tag
//
// The relay decrypts each voice packet with the speaker's key and seals a fresh copy for every listener
// with that listener's key, so nobody can read or fake another player's voice. A HELLO must carry a larger
// counter than the last one accepted for that id (so a copied HELLO can't move a player to another address),
// and VOICE is only accepted from the address of the last good HELLO.
#pragma once

#include <cstdint>
#include <cstring>
#include <string>

namespace dr::proto {

constexpr uint8_t kMagic[4] = {'A', '3', 'S', '2'};
constexpr size_t kHeader = 5;           // magic + type
constexpr size_t kVoiceAad = 11;        // magic + type + id + seq (authenticated, in clear)
constexpr size_t kVoiceHeader = 19;     // + ctr: sealed opus starts here
constexpr size_t kHelloAad = 9;         // magic + type + id
constexpr size_t kHelloSize = 9 + 8 + 1 + 12;
constexpr size_t kByeSize = 9 + 8 + 12;
constexpr size_t kTokenSize = 16;
constexpr size_t kMaxPacket = 1500;

constexpr int kSampleRate = 48000;
constexpr int kFrameSamples = 960;      // 20 ms at 48 kHz

enum Type : uint8_t { kHello = 1, kHelloOk = 2, kHelloBad = 3, kVoice = 4, kBye = 5 };
enum HelloFlags : uint8_t { kFlagEcho = 1 };

inline void PutU32(uint8_t* p, uint32_t v) { for (int i = 0; i < 4; ++i) p[i] = uint8_t(v >> (8 * i)); }
inline void PutU16(uint8_t* p, uint16_t v) { p[0] = uint8_t(v); p[1] = uint8_t(v >> 8); }
inline uint32_t GetU32(const uint8_t* p) { return p[0] | (p[1] << 8) | (p[2] << 16) | (uint32_t(p[3]) << 24); }
inline void PutU64(uint8_t* p, uint64_t v) { for (int i = 0; i < 8; ++i) p[i] = uint8_t(v >> (8 * i)); }
inline uint64_t GetU64(const uint8_t* p) { uint64_t v = 0; for (int i = 7; i >= 0; --i) v = (v << 8) | p[i]; return v; }
inline uint16_t GetU16(const uint8_t* p) { return uint16_t(p[0] | (p[1] << 8)); }

inline size_t PutHeader(uint8_t* p, Type t) {
    std::memcpy(p, kMagic, 4);
    p[4] = t;
    return kHeader;
}

// Returns the type, or 0 if this isn't one of our packets.
inline uint8_t ReadType(const uint8_t* p, size_t n) {
    if (n < kHeader || std::memcmp(p, kMagic, 4) != 0) return 0;
    return p[4];
}

// "00ff..." <-> 16 bytes
std::string ToHex(const uint8_t* data, size_t n);
bool FromHex(const std::string& hex, uint8_t* out, size_t n);

}  // namespace dr::proto
