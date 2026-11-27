#include "crypto.h"

#include <windows.h>
#include <bcrypt.h>

#include <chrono>
#include <cstring>
#include <mutex>

namespace dr {
namespace {

BCRYPT_ALG_HANDLE Algorithm() {
    static BCRYPT_ALG_HANDLE alg = [] {
        BCRYPT_ALG_HANDLE a = nullptr;
        if (BCryptOpenAlgorithmProvider(&a, BCRYPT_AES_ALGORITHM, nullptr, 0) != 0) return BCRYPT_ALG_HANDLE(nullptr);
        if (BCryptSetProperty(a, BCRYPT_CHAINING_MODE, reinterpret_cast<PUCHAR>(const_cast<wchar_t*>(BCRYPT_CHAIN_MODE_GCM)),
                              sizeof(BCRYPT_CHAIN_MODE_GCM), 0) != 0) {
            BCryptCloseAlgorithmProvider(a, 0);
            return BCRYPT_ALG_HANDLE(nullptr);
        }
        return a;
    }();
    return alg;
}

void MakeNonce(Dir dir, uint64_t counter, uint8_t nonce[12]) {
    std::memset(nonce, 0, 12);
    nonce[0] = static_cast<uint8_t>(dir);
    for (int i = 0; i < 8; ++i) nonce[4 + i] = uint8_t(counter >> (8 * i));
}

}  // namespace

AesGcm::~AesGcm() {
    if (key_) BCryptDestroyKey(key_);
}

bool AesGcm::SetKey(const uint8_t key[16]) {
    BCRYPT_ALG_HANDLE alg = Algorithm();
    if (!alg) return false;
    if (key_) { BCryptDestroyKey(key_); key_ = nullptr; }
    BCRYPT_KEY_HANDLE h = nullptr;
    if (BCryptGenerateSymmetricKey(alg, &h, nullptr, 0, const_cast<PUCHAR>(key), 16, 0) != 0) return false;
    key_ = h;
    return true;
}

bool AesGcm::Seal(Dir dir, uint64_t counter, const uint8_t* aad, size_t aadLen,
                  const uint8_t* plain, size_t n, uint8_t* out) const {
    if (!key_) return false;
    uint8_t nonce[12];
    MakeNonce(dir, counter, nonce);
    BCRYPT_AUTHENTICATED_CIPHER_MODE_INFO info;
    BCRYPT_INIT_AUTH_MODE_INFO(info);
    info.pbNonce = nonce;
    info.cbNonce = sizeof nonce;
    info.pbAuthData = const_cast<PUCHAR>(aad);
    info.cbAuthData = ULONG(aadLen);
    info.pbTag = out + n;
    info.cbTag = ULONG(kTagSize);
    ULONG written = 0;
    uint8_t dummy = 0;
    return BCryptEncrypt(static_cast<BCRYPT_KEY_HANDLE>(key_), n ? const_cast<PUCHAR>(plain) : &dummy, ULONG(n), &info,
                         nullptr, 0, n ? out : &dummy, ULONG(n), &written, 0) == 0;
}

bool AesGcm::Open(Dir dir, uint64_t counter, const uint8_t* aad, size_t aadLen,
                  const uint8_t* in, size_t n, uint8_t* plain) const {
    if (!key_) return false;
    uint8_t nonce[12];
    MakeNonce(dir, counter, nonce);
    BCRYPT_AUTHENTICATED_CIPHER_MODE_INFO info;
    BCRYPT_INIT_AUTH_MODE_INFO(info);
    info.pbNonce = nonce;
    info.cbNonce = sizeof nonce;
    info.pbAuthData = const_cast<PUCHAR>(aad);
    info.cbAuthData = ULONG(aadLen);
    info.pbTag = const_cast<PUCHAR>(in + n);
    info.cbTag = ULONG(kTagSize);
    ULONG written = 0;
    uint8_t dummy = 0;
    return BCryptDecrypt(static_cast<BCRYPT_KEY_HANDLE>(key_), n ? const_cast<PUCHAR>(in) : &dummy, ULONG(n), &info,
                         nullptr, 0, n ? plain : &dummy, ULONG(n), &written, 0) == 0;
}

uint64_t NextCounter(uint64_t& last) {
    const uint64_t now = uint64_t(std::chrono::duration_cast<std::chrono::microseconds>(
        std::chrono::system_clock::now().time_since_epoch()).count());
    last = now > last ? now : last + 1;
    return last;
}

}  // namespace dr
