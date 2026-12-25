#pragma once

#include "audio_backend.h"
#include "clicker_ffi.h"
#include "spsc_queue.h"

#include <array>
#include <atomic>
#include <cstdint>
#include <limits>
#include <memory>
#include <vector>

namespace clicker {

struct Settings {
    double bpm = 120.0;
    int32_t numerator = 4, denominator = 4, subdivision = 0;
    std::array<int32_t, 16> accents{2, 0, 1, 0};
    float click = 0.8f, subdiv = 0.45f, pad = 0.5f, voice = 0.9f, intro = 1.0f;
    int32_t key = 0, bars = 0, sustainBeats = 0;
    bool padEnabled = false, withClick = true;
    uint32_t padRevision = 0;
    int32_t countInSectionCue = -1;
};

class AudioEngine {
public:
    explicit AudioEngine(const ClickerEngineConfig& config);
    ~AudioEngine();
    int32_t start(bool preview = false);
    int32_t previewIntroTransition() { return start(true); }
    bool previewFinished() const noexcept { return previewDone_.load(std::memory_order_acquire); }
    void stop() noexcept;
    const Settings& settings() const noexcept { return requested_; }
    int32_t configure(const Settings& settings) noexcept;
    int32_t setCountInSectionCue(int32_t cueSlot) noexcept;
    int32_t loadIntro(const float* stereo, int32_t frames, int32_t rate,
                      double fadeStart, double duration, double entry, double offset, bool equalPower);
    int32_t clearIntro() noexcept;
    int32_t loadShot(bool voice, int32_t slot, const float* samples, int32_t frames);
    int32_t loadCuePcm(int32_t slot, const float* mono, int32_t frames);
    int32_t triggerCue(int32_t slot) noexcept;
    int32_t triggerVoice(int32_t beatNumber) noexcept;
    int32_t loadPadPcm(int32_t key, const float* mono, int32_t frames);
    int32_t setPadSustainBeats(int32_t beats) noexcept;
    int32_t poll(ClickerBeatEvent* events, int32_t capacity) noexcept;
    int32_t renderOffline(float* output, int32_t frames) noexcept;
    void render(float* outInterleaved, int32_t numFrames) noexcept;
    static float softLimit(double sample) noexcept;

private:
    using Buffer = std::vector<float>;
    struct Pad {
        Buffer samples;
        bool synthesized = true;
        double level(float volume) const noexcept;
        float at(int64_t frame) const noexcept;
    };
    struct Intro {
        Buffer samples;
        double entry = 0;
        int64_t fadeStart = 0, fadeLength = 0;
        bool equalPower = true;
    };
    struct Shot {
        const float* data;
        std::size_t remaining;
        float Settings::*volume;
    };
    struct Ramp {
        double from = 0, to = 0;
        int64_t start = 0, length = 0;
        double at(int64_t frame) const noexcept;
        void target(int64_t frame, double value, int64_t duration) noexcept;
    };

    const int32_t rate_, burst_;
    const bool offline_;
    std::unique_ptr<IAudioBackend> backend_;
    // 제어 측은 요청 사본만 바꾸며, 재생 중인 버퍼는 교체하지 않는다.
    bool running_ = false;
    std::atomic<bool> previewDone_{false};
    static_assert(std::atomic<bool>::is_always_lock_free);
    Settings requested_{};
    static constexpr int maxCommands = 128;
    SpscQueue<Settings, maxCommands> changes_;
    SpscQueue<int32_t, maxCommands> cueTriggers_;
    SpscQueue<int32_t, maxCommands> voiceTriggers_;
    SpscQueue<ClickerBeatEvent, 4096> events_;
    std::array<Buffer, 4> clicks_;
    std::array<Buffer, 16> voices_;
    std::array<Buffer, 16> cues_;
    std::array<Pad, 12> pads_;
    Intro intro_;

    // 아래의 재생 상태는 시작 시 초기화한 뒤 렌더 스레드만 갱신한다.
    Settings current_{};
    static constexpr int64_t forever = std::numeric_limits<int64_t>::max();
    int64_t cursor_ = 0, previewStart_ = 0, previewEnd_ = forever;
    double nextBeat_ = 0, nextSub_ = 0;
    int32_t bar_ = 1, beat_ = 1, countBars_ = 0;
    int32_t lastBeatAccent_ = 2;
    bool regular_ = false;
    int64_t regularBeats_ = 0;
    Ramp padGain_, padKeyMix_;
    int32_t previousKey_ = 0;
    std::array<Shot, 32> shots_{};
    std::size_t activeShots_ = 0;

    void finishPreview() noexcept;
    void applyChanges() noexcept;
    void onBeat() noexcept;
    void trigger(const Buffer& buffer, float Settings::*volume) noexcept;
    void mix(float* output, int64_t end) noexcept;
    double introGain(int64_t frame) const noexcept;
    double period(double subdivision) const noexcept;
    int64_t ms(double millis) const noexcept;
};
}
