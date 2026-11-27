#include "audio_win.h"

#include <windows.h>
#include <mmdeviceapi.h>
#include <audioclient.h>
#include <functiondiscoverykeys_devpkey.h>
#include <wrl/client.h>

#include <chrono>
#include <vector>

#include "devices.h"
#include "proto.h"
#include "util.h"

using Microsoft::WRL::ComPtr;

namespace dr {
namespace {

std::string Narrow(const wchar_t* w) {
    if (!w) return "";
    const int n = WideCharToMultiByte(CP_UTF8, 0, w, -1, nullptr, 0, nullptr, nullptr);
    std::string s(n > 0 ? n - 1 : 0, '\0');
    if (n > 1) WideCharToMultiByte(CP_UTF8, 0, w, -1, s.data(), n, nullptr, nullptr);
    return s;
}

std::string Hr(const char* what, HRESULT hr) {
    char buf[96];
    snprintf(buf, sizeof buf, "%s failed (0x%08lX)", what, static_cast<unsigned long>(hr));
    return buf;
}

// The endpoint whose name matches `wanted` (see MatchDeviceName), else the default one.
HRESULT OpenDevice(IMMDeviceEnumerator* en, bool capture, const std::string& wanted, ComPtr<IMMDevice>& out) {
    const EDataFlow flow = capture ? eCapture : eRender;
    if (!wanted.empty()) {
        ComPtr<IMMDeviceCollection> list;
        if (SUCCEEDED(en->EnumAudioEndpoints(flow, DEVICE_STATE_ACTIVE, &list))) {
            UINT count = 0;
            list->GetCount(&count);
            std::vector<ComPtr<IMMDevice>> devs;
            std::vector<std::string> names;
            for (UINT i = 0; i < count; ++i) {
                ComPtr<IMMDevice> d;
                ComPtr<IPropertyStore> props;
                if (FAILED(list->Item(i, &d)) || FAILED(d->OpenPropertyStore(STGM_READ, &props))) continue;
                PROPVARIANT v;
                PropVariantInit(&v);
                if (SUCCEEDED(props->GetValue(PKEY_Device_FriendlyName, &v)) && v.vt == VT_LPWSTR) {
                    devs.push_back(d);
                    names.push_back(Narrow(v.pwszVal));
                }
                PropVariantClear(&v);
            }
            const int idx = MatchDeviceName(wanted, names);
            if (idx >= 0) { out = devs[idx]; return S_OK; }
            Log("audio: device \"" + wanted + "\" not found, using the default");
        }
    }
    return en->GetDefaultAudioEndpoint(flow, eConsole, &out);
}

}  // namespace

void AudioStream::StartCapture(CaptureFn fn) {
    if (thread_.joinable()) return;
    capture_ = std::move(fn);
    stop_ = false;
    thread_ = std::thread([this] { Run(true); });
}

void AudioStream::StartRender(RenderFn fn) {
    if (thread_.joinable()) return;
    render_ = std::move(fn);
    stop_ = false;
    thread_ = std::thread([this] { Run(false); });
}

void AudioStream::SetDevice(const std::string& name) {
    std::lock_guard<std::mutex> lock(mu_);
    if (name == device_) return;
    device_ = name;
    ++deviceGen_;
}

void AudioStream::Stop() {
    stop_ = true;
    if (thread_.joinable()) thread_.join();
}

std::string AudioStream::LastError() const {
    std::lock_guard<std::mutex> lock(mu_);
    return error_;
}

void AudioStream::Run(bool capture) {
    CoInitializeEx(nullptr, COINIT_MULTITHREADED);
    const char* kind = capture ? "microphone" : "playback";
    std::vector<int16_t> silence;
    while (!stop_) {
        std::string err;
        const uint32_t gen = deviceGen_.load();
        std::string wanted;
        {
            std::lock_guard<std::mutex> lock(mu_);
            wanted = device_;
        }
        HANDLE event = CreateEventW(nullptr, FALSE, FALSE, nullptr);
        do {
            ComPtr<IMMDeviceEnumerator> en;
            HRESULT hr = CoCreateInstance(__uuidof(MMDeviceEnumerator), nullptr, CLSCTX_ALL, IID_PPV_ARGS(&en));
            if (FAILED(hr)) { err = Hr("MMDeviceEnumerator", hr); break; }
            ComPtr<IMMDevice> dev;
            hr = OpenDevice(en.Get(), capture, wanted, dev);
            if (FAILED(hr)) { err = std::string("no ") + kind + " device"; break; }
            ComPtr<IAudioClient> client;
            hr = dev->Activate(__uuidof(IAudioClient), CLSCTX_ALL, nullptr, reinterpret_cast<void**>(client.GetAddressOf()));
            if (FAILED(hr)) { err = Hr("IAudioClient", hr); break; }

            WAVEFORMATEX fmt{};
            fmt.wFormatTag = WAVE_FORMAT_PCM;
            fmt.nChannels = capture ? 1 : 2;
            fmt.nSamplesPerSec = proto::kSampleRate;
            fmt.wBitsPerSample = 16;
            fmt.nBlockAlign = WORD(fmt.nChannels * 2);
            fmt.nAvgBytesPerSec = fmt.nSamplesPerSec * fmt.nBlockAlign;
            const DWORD flags = AUDCLNT_STREAMFLAGS_EVENTCALLBACK | AUDCLNT_STREAMFLAGS_AUTOCONVERTPCM |
                                AUDCLNT_STREAMFLAGS_SRC_DEFAULT_QUALITY;
            hr = client->Initialize(AUDCLNT_SHAREMODE_SHARED, flags, 1000000 /* 100 ms */, 0, &fmt, nullptr);
            if (FAILED(hr)) { err = Hr("audio Initialize", hr); break; }
            client->SetEventHandle(event);
            UINT32 bufferFrames = 0;
            client->GetBufferSize(&bufferFrames);

            ComPtr<IAudioCaptureClient> cap;
            ComPtr<IAudioRenderClient> ren;
            hr = capture ? client->GetService(IID_PPV_ARGS(&cap)) : client->GetService(IID_PPV_ARGS(&ren));
            if (FAILED(hr)) { err = Hr("audio GetService", hr); break; }
            hr = client->Start();
            if (FAILED(hr)) { err = Hr("audio Start", hr); break; }
            Log(std::string("audio: ") + kind + " open" + (wanted.empty() ? " (default device)" : " (" + wanted + ")"));
            {
                std::lock_guard<std::mutex> lock(mu_);
                error_.clear();
            }

            // Playback keeps ~40 ms queued: enough to ride out thread hiccups, little added delay.
            const UINT32 target = std::min<UINT32>(bufferFrames, proto::kFrameSamples * 2);
            while (!stop_ && deviceGen_.load() == gen) {
                WaitForSingleObject(event, 100);
                if (capture) {
                    UINT32 packet = 0;
                    while (SUCCEEDED(hr = cap->GetNextPacketSize(&packet)) && packet > 0) {
                        BYTE* data = nullptr;
                        UINT32 frames = 0;
                        DWORD bf = 0;
                        hr = cap->GetBuffer(&data, &frames, &bf, nullptr, nullptr);
                        if (FAILED(hr)) break;
                        if (bf & AUDCLNT_BUFFERFLAGS_SILENT) {
                            silence.assign(frames, 0);
                            capture_(silence.data(), frames);
                        } else {
                            capture_(reinterpret_cast<const int16_t*>(data), frames);
                        }
                        cap->ReleaseBuffer(frames);
                    }
                } else {
                    UINT32 padding = 0;
                    while (SUCCEEDED(hr = client->GetCurrentPadding(&padding)) && padding < target &&
                           bufferFrames - padding >= UINT32(proto::kFrameSamples)) {
                        BYTE* data = nullptr;
                        hr = ren->GetBuffer(proto::kFrameSamples, &data);
                        if (FAILED(hr)) break;
                        render_(reinterpret_cast<int16_t*>(data), proto::kFrameSamples);
                        ren->ReleaseBuffer(proto::kFrameSamples, 0);
                    }
                }
                if (FAILED(hr)) { err = Hr(capture ? "microphone read" : "playback write", hr); break; }
            }
            client->Stop();
        } while (false);
        CloseHandle(event);
        if (!err.empty()) {
            {
                std::lock_guard<std::mutex> lock(mu_);
                if (error_ != err) Log(std::string("audio: ") + err);
                error_ = err;
            }
            // Unplugged / not available: try again shortly (or at once if the device setting changes).
            for (int i = 0; i < 20 && !stop_ && deviceGen_.load() == gen; ++i) Sleep(100);
        }
    }
    CoUninitialize();
}

}  // namespace dr
