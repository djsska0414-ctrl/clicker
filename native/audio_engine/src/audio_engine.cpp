#include "audio_engine.h"

#include <algorithm>
#include <cmath>
#include <stdexcept>
#include <utility>

namespace clicker {
namespace {
using Buffer = std::vector<float>;
constexpr double pi = 3.14159265358979323846;
constexpr double subdivisions[] = {0, 2, 4, 3, 4.0 / 3.0};

double cosineRise(double x) noexcept {
    return 0.5 - 0.5 * std::cos(pi * std::clamp(x, 0.0, 1.0));
}

bool validPcm(const float* pcm, std::size_t size) {
    return std::all_of(pcm, pcm + size, [](float x) { return std::isfinite(x); });
}

Buffer makeClick(int rate, int slot) {
    constexpr double hz[] = {940, 1320, 1760, 2500};
    constexpr double gain[] = {0.68, 0.82, 0.97, 0.48};
    Buffer pcm(rate / 20);
    for (std::size_t i = 0; i < pcm.size(); ++i) {
        const double t = static_cast<double>(i + 1) / rate;
        const double env = std::min(1.0, t * 4000.0) * std::exp(-145 * t) * cosineRise((0.05 - t) / 0.004);
        pcm[i] = static_cast<float>(gain[slot] * env * std::sin(2 * pi * hz[slot] * t));
    }
    return pcm;
}

Buffer makePad(int rate, int key) {
    const double root = 440.0 * std::exp2((key - 21) / 12.0);
    const double fifth = std::exp2(7.0 / 12.0);
    const int loop = 2 * rate;
    const int overlap = static_cast<int>(std::llround(0.080 * rate));
    auto wave = [&](int i) {
        const double phase = 2 * pi * root * i / rate;
        return 0.38 * std::sin(phase) + 0.27 * std::sin(fifth * phase) + 0.19 * std::sin(2 * phase);
    };
    Buffer pcm(loop);
    for (int i = 0; i < loop; ++i) {
        double value = wave(i);
        // 루프 끝 다음 샘플부터 시작하는 꼬리를 앞부분과 겹쳐 위상 점프를 없앤다.
        if (i < overlap) {
            const double w = cosineRise(static_cast<double>(i) / (overlap - 1));
            value = (1 - w) * wave(loop + i) + w * value;
        }
        pcm[i] = static_cast<float>(value);
    }
    return pcm;
}

// 유성 펄스와 마찰음을 세 포먼트 공진기에 통과시켜 한국어 숫자 음절을 만든다.
struct Syllable {
    double f1, f2, f3;
    char onset, coda;
};

void appendSyllable(Buffer& pcm, int rate, Syllable syllable, double seconds, double pitch) {
    const auto n = static_cast<int>(std::llround(seconds * rate));
    const double formants[] = {syllable.f1, syllable.f2, syllable.f3};
    const double weights[] = {1.0, 0.60, 0.27};
    double a[3]{}, b[3]{}, y1[3]{}, y2[3]{};
    for (int k = 0; k < 3; ++k) {
        const double r = std::exp(-pi * (75 + 35 * k) / rate);
        a[k] = 2 * r * std::cos(2 * pi * formants[k] / rate);
        b[k] = -r * r;
    }
    const bool hiss = syllable.onset == 's' || syllable.onset == 'c';
    const bool burst = syllable.onset == 'p' || syllable.onset == 'k';
    const double lead = hiss ? 0.21 : (burst ? 0.085 : 0.0);
    uint32_t seed = 713;
    double phase = 0, lastNoise = 0;
    for (int i = 0; i < n; ++i) {
        const double x = static_cast<double>(i) / n;
        seed = seed * 1664525u + 1013904223u;
        const double noise = static_cast<double>(seed >> 8) / 8388608.0 - 1;
        const double friction = (noise - lastNoise) * (syllable.onset == 'c' ? 0.50 : 0.34);
        lastNoise = noise;
        phase += pitch * (1.07 - 0.18 * x) / rate;
        const double pulse = phase >= 1 ? 1.0 : 0.0;
        phase -= pulse;
        double vowel = 0;
        for (int k = 0; k < 3; ++k) {
            const double y = pulse + a[k] * y1[k] + b[k] * y2[k];
            y2[k] = y1[k];
            y1[k] = y;
            vowel += weights[k] * (y - y2[k]);
        }
        const double tail = syllable.coda ? cosineRise((x - 0.70) / 0.17) : 0;
        const double finalSound = syllable.coda == 'm' ? 0.65 * std::sin(4 * pi * phase)
                                : syllable.coda == 'l' ? 0.80 * std::sin(6 * pi * phase) : 0;
        const double body = (1 - tail) * vowel + tail * finalSound;
        const double v = cosineRise((x - lead) / 0.055);
        const double env = cosineRise(x / 0.034) * cosineRise((1 - x) / 0.13);
        pcm.push_back(static_cast<float>(env * ((1 - v) * (hiss || burst ? friction : 0) + v * body)));
    }
}

Buffer makeVoice(int rate, int number) {
    // 일, 이, 삼, 사, 오, 육, 칠, 팔, 구, 십 순서이며 두 음절은 짧게 이어 붙인다.
    constexpr Syllable digits[] = {
        {310, 2240, 3000, 0, 'l'}, {310, 2240, 3000, 0, 0},
        {780, 1250, 2600, 's', 'm'}, {780, 1250, 2600, 's', 0},
        {470, 820, 2460, 0, 0}, {330, 940, 2350, 0, 'k'},
        {320, 2180, 2950, 'c', 'l'}, {760, 1280, 2680, 'p', 'l'},
        {340, 850, 2360, 'k', 0}, {305, 2210, 2980, 's', 'p'}
    };
    Buffer pcm;
    if (number > 10) appendSyllable(pcm, rate, digits[9], 0.105, 183);
    appendSyllable(pcm, rate, digits[(number - 1) % 10], number > 10 ? 0.14 : 0.205, 174);
    float peak = 0.001f;
    for (float s : pcm) peak = std::max(peak, std::abs(s));
    for (float& s : pcm) s *= 0.92f / peak;
    return pcm;
}
}

AudioEngine::AudioEngine(const ClickerEngineConfig& config)
    : rate_(config.sample_rate), burst_(config.frames_per_burst),
      offline_(config.use_offline_backend != 0) {
    if (rate_ < 8000 || rate_ > 192000 || burst_ < 1 || burst_ > 65536)
        throw std::invalid_argument("지원하지 않는 출력 형식");
    if (offline_) backend_ = std::make_unique<OfflineAudioBackend>();
    else backend_ = std::make_unique<OboeAudioBackend>();
    for (int i = 0; i < 4; ++i) clicks_[i] = makeClick(rate_, i);
    for (int i = 0; i < 12; ++i) pads_[i].samples = makePad(rate_, i);
    for (int i = 0; i < 16; ++i) voices_[i] = makeVoice(rate_, i + 1);
}

AudioEngine::~AudioEngine() { stop(); }

float AudioEngine::softLimit(double x) noexcept {
    const double a = std::abs(x);
    if (a <= 0.85) return static_cast<float>(x);
    return static_cast<float>(std::copysign(0.85 + 0.145 * std::tanh((a - 0.85) / 0.145), x));
}

void AudioEngine::finishPreview() noexcept {
    if (running_ && previewFinished()) stop();
}

int64_t AudioEngine::ms(double millis) const noexcept {
    return std::llround(millis * rate_ / 1000.0);
}

int32_t AudioEngine::loadIntro(const float* stereo, int32_t frames, int32_t rate,
                               double fadeStart, double duration, double entry, double offset,
                               bool equalPower) {
    finishPreview();
    if (running_) return CLICKER_INVALID_STATE;
    if (!stereo || frames <= 0 || rate < 8000 || rate > 384000 ||
        !(fadeStart >= 0 && fadeStart <= 86400000) || !(duration >= 0 && duration <= 86400000) ||
        !(entry >= 0 && entry <= 86400000) || !(std::abs(offset) <= 86400000))
        return CLICKER_INVALID_ARGUMENT;
    Intro tmp;
    const int64_t count = std::max<int64_t>(1, std::llround(static_cast<double>(frames) * rate_ / rate));
    if (static_cast<uint64_t>(count) > tmp.samples.max_size() / 2 ||
        static_cast<std::size_t>(frames) > tmp.samples.max_size() / 2 ||
        !validPcm(stereo, 2ULL * frames)) return CLICKER_INVALID_ARGUMENT;
    tmp.samples.resize(static_cast<std::size_t>(count) * 2);
    for (int64_t i = 0; i < count; ++i) {
        const int64_t scaled = i * rate;
        const auto j = static_cast<std::size_t>(scaled / rate_);
        const auto k = std::min(j + 1, static_cast<std::size_t>(frames - 1));
        const double u = static_cast<double>(scaled % rate_) / rate_;
        for (std::size_t ch = 0; ch < 2; ++ch)
            tmp.samples[2 * i + ch] = static_cast<float>((1 - u) * stereo[2 * j + ch] + u * stereo[2 * k + ch]);
    }
    tmp.fadeStart = ms(fadeStart);
    tmp.fadeLength = ms(duration);
    tmp.entry = std::max(0.0, (entry + offset) * rate_ / 1000.0);
    tmp.equalPower = equalPower;
    intro_ = std::move(tmp);
    return CLICKER_OK;
}

int32_t AudioEngine::clearIntro() noexcept {
    finishPreview();
    if (running_) return CLICKER_INVALID_STATE;
    intro_ = {};
    return CLICKER_OK;
}

int32_t AudioEngine::loadShot(bool voice, int32_t slot, const float* pcm, int32_t frames) {
    finishPreview();
    if (running_) return CLICKER_INVALID_STATE;
    if (!pcm || frames <= 0 || frames > 10 * rate_ || slot < 0 || slot >= (voice ? 16 : 4) ||
        !validPcm(pcm, frames)) return CLICKER_INVALID_ARGUMENT;
    Buffer copy(pcm, pcm + frames);
    (voice ? voices_[slot] : clicks_[slot]).swap(copy);
    return CLICKER_OK;
}

int32_t AudioEngine::loadCuePcm(int32_t slot, const float* mono, int32_t frames) {
    if (slot < 0 || slot >= static_cast<int32_t>(cues_.size()) || !mono ||
        frames <= 0 || frames > 10 * rate_) return CLICKER_INVALID_ARGUMENT;
    finishPreview();
    if (running_) return CLICKER_INVALID_STATE;
    if (!validPcm(mono, frames)) return CLICKER_INVALID_ARGUMENT;
    Buffer copy(mono, mono + frames);
    cues_[slot].swap(copy);
    return CLICKER_OK;
}

int32_t AudioEngine::triggerCue(int32_t slot) noexcept {
    if (slot < 0 || slot >= static_cast<int32_t>(cues_.size())) return CLICKER_INVALID_ARGUMENT;
    if (!running_ || previewFinished() || cues_[slot].empty()) return CLICKER_INVALID_STATE;
    return cueTriggers_.push(slot) ? CLICKER_OK : CLICKER_QUEUE_FULL;
}

int32_t AudioEngine::triggerVoice(int32_t beatNumber) noexcept {
    if (beatNumber < 1 || beatNumber > static_cast<int32_t>(voices_.size())) return CLICKER_INVALID_ARGUMENT;
    if (!running_ || previewFinished() || voices_[beatNumber - 1].empty()) return CLICKER_INVALID_STATE;
    return voiceTriggers_.push(beatNumber - 1) ? CLICKER_OK : CLICKER_QUEUE_FULL;
}

double AudioEngine::Pad::level(float volume) const noexcept {
    const double gain = 1.55 * volume;
    // 내장 합성음은 루프 파형과 기울기를 보존하도록 높은 이득만 부드럽게 제한한다.
    // 사용자 음원은 원래의 상대 음량을 유지하고 최종 합산 단계에서만 제한한다.
    constexpr double synthHeadroom = 1.05;
    return synthesized && gain > 0.85 * synthHeadroom
        ? synthHeadroom * AudioEngine::softLimit(gain / synthHeadroom) : gain;
}

float AudioEngine::Pad::at(int64_t frame) const noexcept {
    return samples[static_cast<std::size_t>(frame % static_cast<int64_t>(samples.size()))];
}

int32_t AudioEngine::loadPadPcm(int32_t key, const float* mono, int32_t frames) {
    finishPreview();
    if (running_) return CLICKER_INVALID_STATE;
    if (key < 0 || key >= static_cast<int32_t>(pads_.size()) || !mono || frames <= 0 ||
        static_cast<std::size_t>(frames) > pads_[key].samples.max_size() ||
        !validPcm(mono, frames)) return CLICKER_INVALID_ARGUMENT;
    pads_[key] = {Buffer(mono, mono + frames), false};
    return CLICKER_OK;
}

int32_t AudioEngine::setPadSustainBeats(int32_t beats) noexcept {
    auto settings = requested_;
    settings.sustainBeats = beats < 0 ? -1 : beats;
    return configure(settings);
}

int32_t AudioEngine::setCountInSectionCue(int32_t cueSlot) noexcept {
    if (cueSlot < -1 || cueSlot >= static_cast<int32_t>(cues_.size())) return CLICKER_INVALID_ARGUMENT;
    auto s = requested_;
    s.countInSectionCue = cueSlot;
    return configure(s);
}

int32_t AudioEngine::configure(const Settings& settings) noexcept {
    const auto& s = settings;
    if (!(s.bpm >= 20 && s.bpm <= 400) || s.numerator < 1 || s.numerator > 16 ||
        s.denominator < 1 || s.denominator > 32 || (s.denominator & (s.denominator - 1)) ||
        s.subdivision < 0 || s.subdivision > 4 || s.key < 0 || s.key > 11 ||
        s.bars < 0 || s.bars > 2 ||
        s.countInSectionCue < -1 || s.countInSectionCue >= static_cast<int32_t>(cues_.size()))
        return CLICKER_INVALID_ARGUMENT;
    for (int level : s.accents)
        if (level < 0 || level > 2) return CLICKER_INVALID_ARGUMENT;
    for (float gain : {s.click, s.subdiv, s.pad, s.voice, s.intro})
        if (!(gain >= 0 && gain <= 1)) return CLICKER_INVALID_ARGUMENT;
    finishPreview();
    if (running_ && !changes_.push(settings)) return CLICKER_QUEUE_FULL;
    requested_ = settings;
    return CLICKER_OK;
}

double AudioEngine::Ramp::at(int64_t frame) const noexcept {
    if (frame >= start + length) return to;
    return from + (to - from) * static_cast<double>(frame - start) / static_cast<double>(length);
}

void AudioEngine::Ramp::target(int64_t frame, double value, int64_t duration) noexcept {
    from = at(frame);
    start = frame;
    to = value;
    length = duration;
}

int32_t AudioEngine::start(bool preview) {
    const bool hasIntro = !intro_.samples.empty();
    if (preview && !hasIntro) return CLICKER_INVALID_STATE;
    if (running_) {
        if (!preview && previewEnd_ == forever) return CLICKER_INVALID_STATE;
        stop();
    }
    changes_.reset();
    cueTriggers_.reset();
    voiceTriggers_.reset();
    events_.reset();
    current_ = requested_;
    previewDone_.store(false, std::memory_order_release);
    previewStart_ = preview ? std::max<int64_t>(0, std::llround(intro_.entry) - ms(2500)) : 0;
    previewEnd_ = preview ? previewStart_ + 5LL * rate_ : forever;
    cursor_ = previewStart_;
    nextBeat_ = hasIntro ? intro_.entry : 0;
    nextSub_ = nextBeat_;
    beat_ = bar_ = 1;
    lastBeatAccent_ = current_.accents[0];
    countBars_ = hasIntro ? 0 : current_.bars;
    regular_ = false;
    regularBeats_ = 0;
    activeShots_ = 0;
    previousKey_ = current_.key;
    padKeyMix_ = {1, 1, 0, 0};
    padGain_ = {};
    if (!hasIntro && current_.padEnabled) padGain_ = {1, 1, 0, 0};
    running_ = true;
    try {
        if (!backend_->start(*this, rate_, burst_)) {
            stop();
            return CLICKER_BACKEND_ERROR;
        }
    } catch (...) {
        stop();
        return CLICKER_BACKEND_ERROR;
    }
    return CLICKER_OK;
}

void AudioEngine::stop() noexcept {
    if (running_) backend_->stop();
    running_ = false;
}

int32_t AudioEngine::poll(ClickerBeatEvent* events, int32_t capacity) noexcept {
    if (capacity < 0 || (capacity && !events)) return CLICKER_INVALID_ARGUMENT;
    int32_t n = 0;
    while (n < capacity && events_.pop(events[n])) ++n;
    return n;
}

int32_t AudioEngine::renderOffline(float* output, int32_t frames) noexcept {
    if (!output || frames <= 0 || frames > INT32_MAX / 2) return CLICKER_INVALID_ARGUMENT;
    if (!offline_ || !running_) return CLICKER_INVALID_STATE;
    render(output, frames);
    return CLICKER_OK;
}

double AudioEngine::period(double subdivision) const noexcept {
    return (rate_ * 60.0) / (current_.bpm * subdivision);
}

void AudioEngine::applyChanges() noexcept {
    Settings update{};
    // 생산자가 계속 기록하더라도 한 콜백에서 처리할 명령 수는 제한한다.
    for (int i = 0; i < maxCommands && changes_.pop(update); ++i) {
        if (regular_ || nextBeat_ > intro_.entry) {
            const double now = static_cast<double>(cursor_);
            const double ratio = current_.bpm / update.bpm * current_.denominator / update.denominator;
            nextBeat_ = now + (nextBeat_ - now) * ratio;
            nextSub_ = now + (nextSub_ - now) * ratio;
        }
        if (update.subdivision != current_.subdivision || update.denominator != current_.denominator)
            nextSub_ = nextBeat_;
        if (beat_ > update.numerator) beat_ = 1;
        if (current_.key != update.key) {
            previousKey_ = current_.key;
            padKeyMix_ = {0, 1, cursor_, ms(80)};
        }
        // 인트로 시작 시 자동 패드는 생략하되 재생 후 명시적인 토글은 허용한다.
        if (current_.padRevision != update.padRevision || current_.padEnabled != update.padEnabled) {
            padGain_.target(cursor_, update.padEnabled ? 1 : 0, ms(update.padEnabled ? 500 : 80));
        } else if (update.sustainBeats != current_.sustainBeats && update.padEnabled &&
                   intro_.samples.empty() && padGain_.to == 0 &&
                   (update.sustainBeats < 0 || update.sustainBeats >= regularBeats_)) {
            // 자동 감쇠 중에 지속 시간을 늘리면 현재 음량에서 부드럽게 복귀한다.
            padGain_.target(cursor_, 1, ms(500));
        }
        current_ = update;
    }
    // 새 음성 볼륨을 반영한 뒤 박자와 무관하게 이번 버퍼의 첫 프레임부터 재생한다.
    int32_t slot;
    for (int i = 0; i < maxCommands && cueTriggers_.pop(slot); ++i)
        trigger(cues_[slot], &Settings::voice);
    for (int i = 0; i < maxCommands && voiceTriggers_.pop(slot); ++i)
        trigger(voices_[slot], &Settings::voice);
}

void AudioEngine::trigger(const Buffer& buffer, float Settings::*volume) noexcept {
    if (current_.*volume == 0 || buffer.empty()) return;
    // 긴 사용자 원샷이 모두 겹치면 남은 길이가 가장 짧은 슬롯을 재사용한다.
    std::size_t index = activeShots_;
    if (index < shots_.size()) ++activeShots_;
    else {
        index = 0;
        for (std::size_t i = 1; i < shots_.size(); ++i)
            if (shots_[i].remaining < shots_[index].remaining) index = i;
    }
    shots_[index] = {buffer.data(), buffer.size(), volume};
}

void AudioEngine::onBeat() noexcept {
    const bool counting = countBars_ > 0;
    if (!counting && !regular_) {
        regular_ = true;
        nextSub_ = nextBeat_;
    }
    if (regular_) {
        // 정규 첫 박의 시작점에는 경과한 박이 없다. 세분박은 이 함수에 들어오지 않는다.
        if (current_.sustainBeats >= 0 && regularBeats_ >= current_.sustainBeats &&
            current_.padEnabled && padGain_.to > 0 && intro_.samples.empty())
            padGain_.target(cursor_, 0, ms(1500));
        ++regularBeats_;
    }
    const auto accent = current_.accents[beat_ - 1];
    lastBeatAccent_ = accent;
    if (counting) {
        if (countBars_ == 1 && current_.countInSectionCue >= 0 &&
            current_.countInSectionCue < static_cast<int32_t>(cues_.size())) {
            if (beat_ == 1) {
                trigger(cues_[current_.countInSectionCue], &Settings::voice);
            } else {
                const int32_t voiceNum = current_.numerator <= 4
                    ? beat_
                    : (beat_ - (current_.numerator - 4));
                if (voiceNum >= 1 && voiceNum <= 4)
                    trigger(voices_[voiceNum - 1], &Settings::voice);
            }
        } else {
            trigger(voices_[beat_ - 1], &Settings::voice);
        }
    }
    if (!counting || current_.withClick) trigger(clicks_[accent], &Settings::click);
    events_.push({cursor_, bar_, beat_, accent, counting ? 1 : 0});
    if (++beat_ > current_.numerator) {
        beat_ = 1;
        ++bar_;
        if (counting && --countBars_ == 0) bar_ = 1;
    }
    nextBeat_ += period(current_.denominator / 4.0);
}

double AudioEngine::introGain(int64_t frame) const noexcept {
    if (frame >= intro_.fadeStart + intro_.fadeLength) return 0;
    // 직류 오프셋이 있는 파일의 양 끝과 길이 0인 컷에도 짧은 완충 구간을 둔다.
    const auto last = static_cast<int64_t>(intro_.samples.size() / 2) - 1;
    const auto end = intro_.fadeLength == 0 ? std::min(last, intro_.fadeStart) : last;
    const auto edge = std::min(frame, end - frame);
    double gain = edge < ms(3) ? cosineRise(static_cast<double>(edge) / ms(3)) : 1.0;
    if (frame > intro_.fadeStart) {
        const double x = static_cast<double>(frame - intro_.fadeStart) / intro_.fadeLength;
        gain *= intro_.equalPower ? std::cos(0.5 * pi * x) : 1.0 - x;
    }
    return gain * current_.intro;
}

void AudioEngine::mix(float* out, int64_t end) noexcept {
    const auto& pad = pads_[current_.key];
    const auto& previousPad = pads_[previousKey_];
    const double padLevel = pad.level(current_.pad);
    const double previousLevel = padKeyMix_.at(cursor_) < 1 ? previousPad.level(current_.pad) : 0;
    const int64_t introEnd = std::min<int64_t>(intro_.samples.size() / 2, intro_.fadeStart + intro_.fadeLength);
    while (cursor_ < end) {
        const double padGain = padGain_.at(cursor_);
        if (!activeShots_ && cursor_ >= introEnd && padGain == 0 && padGain_.to == 0) {
            std::fill_n(out, 2 * (end - cursor_), 0.0f);
            cursor_ = end;
            return;
        }
        double mono = 0;
        for (std::size_t i = 0; i < activeShots_;) {
            auto& shot = shots_[i];
            // 재생 중인 원샷에도 이번 버퍼에서 받은 볼륨을 적용한다.
            mono += static_cast<double>(*shot.data++) * (current_.*shot.volume);
            if (--shot.remaining == 0) shot = shots_[--activeShots_];
            else ++i;
        }
        if (padGain > 0) {
            double sound = pad.at(cursor_) * padLevel;
            const double phase = padKeyMix_.at(cursor_);
            if (phase < 1) {
                const double w = cosineRise(phase);
                sound = (1 - w) * previousPad.at(cursor_) * previousLevel + w * sound;
            }
            const double attack = std::min(1.0, static_cast<double>(cursor_) / ms(500));
            mono += sound * padGain * attack;
        }
        double left = mono, right = mono;
        if (cursor_ < introEnd) {
            const double gain = introGain(cursor_);
            left += gain * intro_.samples[2 * cursor_];
            right += gain * intro_.samples[2 * cursor_ + 1];
        }
        if (previewEnd_ != forever) {
            const auto edge = std::min(previewStart_ ? cursor_ - previewStart_ : forever,
                                       previewEnd_ - 1 - cursor_);
            if (edge < ms(3)) {
                const double window = cosineRise(static_cast<double>(edge) / ms(3));
                left *= window;
                right *= window;
            }
        }
        *out++ = softLimit(left);
        *out++ = softLimit(right);
        ++cursor_;
    }
}

void AudioEngine::render(float* out, int32_t frames) noexcept {
    if (!out || frames <= 0) return;
    if (!running_ || cursor_ >= previewEnd_) {
        std::fill_n(out, 2LL * frames, 0.0f);
        return;
    }
    applyChanges();
    const double beatScale = current_.denominator / 4.0;
    const double division = subdivisions[current_.subdivision];
    const int64_t end = cursor_ + frames;
    const int64_t until = std::min(end, previewEnd_);
    while (cursor_ < until) {
        // 반올림은 현재 버퍼 내의 오프셋을 구할 때만 적용하고 누적 위치는 실수로 유지한다.
        const int64_t beatOffset = std::llround(nextBeat_) - cursor_;
        const int64_t subOffset = regular_ && division > 0 ? std::llround(nextSub_) - cursor_ : forever;
        if (beatOffset <= 0 || subOffset <= 0) {
            const bool mainBeat = beatOffset <= 0;
            if (mainBeat) onBeat();
            // 반올림으로 한 프레임 늦어진 세분박도 본박과 겹치면 한 번만 재생한다.
            if (regular_ && division > 0 && std::llround(nextSub_) <= cursor_ + 1) {
                if (!mainBeat) trigger(clicks_[lastBeatAccent_], &Settings::subdiv);
                nextSub_ += period(beatScale * division);
            }
            continue;
        }
        const int64_t count = std::min({beatOffset, subOffset, until - cursor_});
        mix(out, cursor_ + count);
        out += 2 * count;
    }
    if (cursor_ < end) std::fill_n(out, 2 * (end - cursor_), 0.0f);
    if (cursor_ >= previewEnd_) previewDone_.store(true, std::memory_order_release);
}
}
