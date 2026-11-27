// Microphone capture and speaker playback with Windows' own audio system (WASAPI, shared mode).
// Windows converts to and from our fixed format (48 kHz, 16-bit; mono in, stereo out), so there is
// no resampling here. Each stream runs on its own thread until Stop() and re-opens the device by
// itself if it disappears (unplugged headset) or when the chosen device changes.
#pragma once

#include <atomic>
#include <cstdint>
#include <functional>
#include <mutex>
#include <string>
#include <thread>

namespace dr {

class AudioStream {
public:
    // Capture: called with 48 kHz mono samples as they arrive (any count).
    using CaptureFn = std::function<void(const int16_t* mono, size_t frames)>;
    // Playback: fill `frames` 48 kHz stereo frames (interleaved L R).
    using RenderFn = std::function<void(int16_t* stereo, size_t frames)>;

    void StartCapture(CaptureFn fn);
    void StartRender(RenderFn fn);
    // Windows device name ("" = system default). Re-opens the device if it changed.
    void SetDevice(const std::string& name);
    void Stop();
    // "" while working, else what went wrong last (for the log/status).
    std::string LastError() const;

    ~AudioStream() { Stop(); }

private:
    void Run(bool capture);

    CaptureFn capture_;
    RenderFn render_;
    std::thread thread_;
    std::atomic<bool> stop_{false};
    std::atomic<uint32_t> deviceGen_{0};
    mutable std::mutex mu_;
    std::string device_;
    std::string error_;
};

}  // namespace dr
