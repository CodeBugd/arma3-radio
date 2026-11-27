// Small Windows helpers: log file, per-user data folder, DPAPI token storage,
// and the folder this DLL was loaded from.
#pragma once

#include <filesystem>
#include <optional>
#include <string>

namespace dr {

// %LOCALAPPDATA%\Arma3Radio (created on first use).
std::filesystem::path DataDir();

// Folder containing arma3radio_x64.dll (the @Arma3Radio mod folder).
std::filesystem::path ModuleDir();

// Appends a timestamped line to DataDir()/arma3radio.log. Thread-safe.
void Log(const std::string& line);

// Refresh token, encrypted with DPAPI for the current Windows user.
void SaveRefreshToken(const std::string& token);
std::optional<std::string> LoadRefreshToken();
void DeleteRefreshToken();

// Reads key=value from ModuleDir()/arma3radio.ini. Missing key -> empty.
std::string ReadIniValue(const std::string& key);

}  // namespace dr
