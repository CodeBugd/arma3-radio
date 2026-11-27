#include "devices.h"

#define WIN32_LEAN_AND_MEAN
#include <windows.h>
#include <initguid.h>  // define PKEY_Device_FriendlyName here instead of linking a lib
#include <mmdeviceapi.h>
#include <propkey.h>
#include <functiondiscoverykeys_devpkey.h>

#include <algorithm>
#include <cctype>

namespace dr {
namespace {

std::string Utf8(const wchar_t* w) {
    if (!w) return {};
    const int n = WideCharToMultiByte(CP_UTF8, 0, w, -1, nullptr, 0, nullptr, nullptr);
    if (n <= 1) return {};
    std::string s(static_cast<size_t>(n - 1), '\0');
    WideCharToMultiByte(CP_UTF8, 0, w, -1, s.data(), n, nullptr, nullptr);
    return s;
}

std::vector<std::string> Endpoints(IMMDeviceEnumerator* en, EDataFlow flow) {
    std::vector<std::string> names;
    IMMDeviceCollection* col = nullptr;
    if (FAILED(en->EnumAudioEndpoints(flow, DEVICE_STATE_ACTIVE, &col))) return names;
    UINT count = 0;
    col->GetCount(&count);
    for (UINT i = 0; i < count; ++i) {
        IMMDevice* dev = nullptr;
        if (FAILED(col->Item(i, &dev))) continue;
        IPropertyStore* props = nullptr;
        if (SUCCEEDED(dev->OpenPropertyStore(STGM_READ, &props))) {
            PROPVARIANT v;
            PropVariantInit(&v);
            if (SUCCEEDED(props->GetValue(PKEY_Device_FriendlyName, &v)) && v.vt == VT_LPWSTR) {
                names.push_back(Utf8(v.pwszVal));
            }
            PropVariantClear(&v);
            props->Release();
        }
        dev->Release();
    }
    col->Release();
    std::sort(names.begin(), names.end());
    return names;
}

std::string Lower(std::string s) {
    std::transform(s.begin(), s.end(), s.begin(), [](unsigned char c) { return static_cast<char>(std::tolower(c)); });
    return s;
}

std::string SqfString(const std::string& s) {
    std::string out = "\"";
    for (char c : s) {
        out += c;
        if (c == '"') out += '"';
    }
    return out + "\"";
}

}  // namespace

DeviceLists EnumerateWindowsDevices() {
    DeviceLists lists;
    // Arma's thread may already be in an apartment; RPC_E_CHANGED_MODE still lets us use COM.
    const HRESULT init = CoInitializeEx(nullptr, COINIT_MULTITHREADED);
    IMMDeviceEnumerator* en = nullptr;
    if (SUCCEEDED(CoCreateInstance(__uuidof(MMDeviceEnumerator), nullptr, CLSCTX_ALL,
                                   __uuidof(IMMDeviceEnumerator), reinterpret_cast<void**>(&en)))) {
        lists.inputs = Endpoints(en, eCapture);
        lists.outputs = Endpoints(en, eRender);
        en->Release();
    }
    if (SUCCEEDED(init)) CoUninitialize();
    return lists;
}

std::string ToSqfArray(const DeviceLists& lists) {
    auto arr = [](const std::vector<std::string>& v) {
        std::string s = "[";
        for (size_t i = 0; i < v.size(); ++i) s += (i ? "," : "") + SqfString(v[i]);
        return s + "]";
    };
    return "[" + arr(lists.inputs) + "," + arr(lists.outputs) + "]";
}

int MatchDeviceName(const std::string& wanted, const std::vector<std::string>& candidates) {
    const std::string w = Lower(wanted);
    if (w.empty()) return -1;
    for (size_t i = 0; i < candidates.size(); ++i)
        if (Lower(candidates[i]) == w) return static_cast<int>(i);
    for (size_t i = 0; i < candidates.size(); ++i) {
        const std::string c = Lower(candidates[i]);
        if (!c.empty() && (c.find(w) != std::string::npos || w.find(c) != std::string::npos)) return static_cast<int>(i);
    }
    return -1;
}

}  // namespace dr
