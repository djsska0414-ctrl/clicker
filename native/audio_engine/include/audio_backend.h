#pragma once

#include <cstdint>
#include <memory>

namespace clicker {
class AudioEngine;

class IAudioBackend {
public:
    virtual ~IAudioBackend() = default;
    virtual bool start(AudioEngine& engine, int32_t sampleRate, int32_t framesPerBurst) = 0;
    // 반환 시점에는 더 이상 렌더 콜백이 실행되지 않아야 한다.
    virtual void stop() noexcept = 0;
};

class OfflineAudioBackend final : public IAudioBackend {
public:
    // 출력 버퍼는 호출자가 제공하며 장치나 별도 스레드를 열지 않는다.
    bool start(AudioEngine&, int32_t, int32_t) override { return true; }
    void stop() noexcept override {}
};

class OboeAudioBackend final : public IAudioBackend {
public:
    OboeAudioBackend();
    ~OboeAudioBackend() override;
    bool start(AudioEngine&, int32_t sampleRate, int32_t framesPerBurst) override;
    void stop() noexcept override;

private:
    struct Impl;
    std::unique_ptr<Impl> impl_;
};
}
