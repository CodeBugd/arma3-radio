#include "util.h"

#define WIN32_LEAN_AND_MEAN
#include <windows.h>
#include <dpapi.h>
#include <shlobj.h>

#include <chrono>
#include <ctime>
#include <fstream>
#include <iterator>
#include <mutex>
#include <vector>

namespace dr {
namespace fs = std::filesystem;

namespace {
std::mutex g_logMutex;

std::string Trim(std::string s) {
    const char* ws = " \t\r\n";
    s.erase(0, s.find_first_not_of(ws));
    const size_t last = s.find_last_not_of(ws);
    s.erase(last == std::string::npos ? 0 : last + 1);
    return s;
}
}  // namespace

fs::path DataDir() {
    PWSTR raw = nullptr;
    fs::path base;
    if (SUCCEEDED(SHGetKnownFolderPath(FOLDERID_LocalAppData, 0, nullptr, &raw))) {
        base = fs::path(raw);
    } else {
        base = fs::temp_directory_path();
    }
    CoTaskMemFree(raw);
    const fs::path dir = base / L"Arma3Radio";
    std::error_code ec;
    fs::create_directories(dir, ec);
    return dir;
}

fs::path ModuleDir() {
    HMODULE self = nullptr;
    GetModuleHandleExW(GET_MODULE_HANDLE_EX_FLAG_FROM_ADDRESS | GET_MODULE_HANDLE_EX_FLAG_UNCHANGED_REFCOUNT,
                       reinterpret_cast<LPCWSTR>(&ModuleDir), &self);
    std::wstring buf(MAX_PATH, L'\0');
    while (true) {
        const DWORD len = GetModuleFileNameW(self, buf.data(), static_cast<DWORD>(buf.size()));
        if (len == 0) return fs::current_path();
        if (len < buf.size()) { buf.resize(len); break; }
        buf.resize(buf.size() * 2);
    }
    return fs::path(buf).parent_path();
}

void Log(const std::string& line) {
    std::lock_guard<std::mutex> lock(g_logMutex);
    static const fs::path file = DataDir() / L"arma3radio.log";
    std::ofstream out(file, std::ios::app);
    if (!out) return;
    const std::time_t now = std::chrono::system_clock::to_time_t(std::chrono::system_clock::now());
    std::tm tm{};
    localtime_s(&tm, &now);
    char stamp[32];
    std::strftime(stamp, sizeof stamp, "%Y-%m-%d %H:%M:%S", &tm);
    out << stamp << "  " << line << '\n';
}

static fs::path TokenFile() { return DataDir() / L"refresh_token.bin"; }

void SaveRefreshToken(const std::string& token) {
    DATA_BLOB in{static_cast<DWORD>(token.size()), reinterpret_cast<BYTE*>(const_cast<char*>(token.data()))};
    DATA_BLOB out{};
    if (!CryptProtectData(&in, L"Arma3Radio token", nullptr, nullptr, nullptr,
                          CRYPTPROTECT_UI_FORBIDDEN, &out)) {
        Log("token: CryptProtectData failed " + std::to_string(GetLastError()));
        return;
    }
    std::ofstream f(TokenFile(), std::ios::binary | std::ios::trunc);
    f.write(reinterpret_cast<const char*>(out.pbData), out.cbData);
    LocalFree(out.pbData);
}

std::optional<std::string> LoadRefreshToken() {
    std::ifstream f(TokenFile(), std::ios::binary);
    if (!f) return std::nullopt;
    std::vector<char> blob((std::istreambuf_iterator<char>(f)), std::istreambuf_iterator<char>());
    if (blob.empty()) return std::nullopt;
    DATA_BLOB in{static_cast<DWORD>(blob.size()), reinterpret_cast<BYTE*>(blob.data())};
    DATA_BLOB out{};
    if (!CryptUnprotectData(&in, nullptr, nullptr, nullptr, nullptr, CRYPTPROTECT_UI_FORBIDDEN, &out)) {
        Log("token: stored token could not be decrypted; ignoring it");
        return std::nullopt;
    }
    std::string token(reinterpret_cast<const char*>(out.pbData), out.cbData);
    SecureZeroMemory(out.pbData, out.cbData);
    LocalFree(out.pbData);
    return token;
}

void DeleteRefreshToken() {
    std::error_code ec;
    fs::remove(TokenFile(), ec);
}

std::string ReadIniValue(const std::string& key) {
    std::ifstream f(ModuleDir() / L"arma3radio.ini");
    std::string line;
    while (std::getline(f, line)) {
        line = Trim(line);
        if (line.empty() || line[0] == '#' || line[0] == ';') continue;
        const size_t eq = line.find('=');
        if (eq == std::string::npos) continue;
        if (Trim(line.substr(0, eq)) == key) return Trim(line.substr(eq + 1));
    }
    return {};
}

}  // namespace dr
