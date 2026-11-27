// AES-128-GCM with Windows' own crypto (BCrypt). Each player's 16-byte voice pass is their key,
// shared only by that player and the server. Nonces are [direction][0 0 0][64-bit counter], so the
// two directions never reuse a nonce with the same key.
#pragma once

#include <cstddef>
#include <cstdint>

namespace dr {

constexpr size_t kTagSize = 12;  // GCM tag bytes on every sealed packet
constexpr size_t kCtrSize = 8;   // counter bytes carried in the packet (the rest of the nonce is implied)

enum class Dir : uint8_t { ToServer = 1, ToPlayer = 2 };

class AesGcm {
public:
    AesGcm() = default;
    ~AesGcm();
    AesGcm(const AesGcm&) = delete;
    AesGcm& operator=(const AesGcm&) = delete;

    bool SetKey(const uint8_t key[16]);
    bool Ready() const { return key_ != nullptr; }

    // out gets n bytes of ciphertext, then kTagSize bytes of tag. aad is authenticated, not hidden.
    bool Seal(Dir dir, uint64_t counter, const uint8_t* aad, size_t aadLen,
              const uint8_t* plain, size_t n, uint8_t* out) const;
    // in = n bytes of ciphertext followed by the tag. false if anything was tampered with.
    bool Open(Dir dir, uint64_t counter, const uint8_t* aad, size_t aadLen,
              const uint8_t* in, size_t n, uint8_t* plain) const;

private:
    void* key_ = nullptr;  // BCRYPT_KEY_HANDLE
};

// A counter that only goes up, also across reconnects with the same key: microseconds since 1970,
// or last + 1 if that is not larger. Not thread-safe; one per sender.
uint64_t NextCounter(uint64_t& last);

}  // namespace dr
