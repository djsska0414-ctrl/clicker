#include "clicker_ffi.h"
#include "audio_engine.h"
#include "intro_analyzer.h"

#include <cmath>
#include <memory>
#include <mutex>

struct ClickerEngine {
    explicit ClickerEngine(const ClickerEngineConfig& config)
        : engine(config), live(config.use_offline_backend == 0) {}
    clicker::AudioEngine engine;
    const bool live;
};

namespace {
std::mutex g_live_engine_mutex;
ClickerEngine* g_active_live_engine = nullptr;

// 메모리 할당과 백엔드 초기화에서 발생한 예외가 C 경계를 넘지 않게 한다.
template <typename F>
int32_t guarded(F operation) noexcept {
    try { return operation(); }
    catch (...) { return CLICKER_INTERNAL_ERROR; }
}

bool flag(int32_t x) { return x == 0 || x == 1; }
bool gain(float x) { return x >= 0 && x <= 1; }

int32_t startEngine(ClickerEngineHandle h, bool preview) {
    if (!h) return CLICKER_INVALID_ARGUMENT;
    return guarded([&]() -> int32_t {
        if (!h->live) return h->engine.start(preview);
        // 엔진 교체 후 이전 세션의 재생이나 미리듣기 요청이 뒤늦게 도착할 수 있다.
        std::lock_guard<std::mutex> lock(g_live_engine_mutex);
        if (h != g_active_live_engine) return CLICKER_INVALID_STATE;
        return h->engine.start(preview);
    });
}
}

extern "C" {
ClickerEngineHandle clicker_engine_create(const ClickerEngineConfig* config) {
    const ClickerEngineConfig defaults{48000, 192, 1};
    const auto& c = config ? *config : defaults;
    if (c.sample_rate < 8000 || c.sample_rate > 192000 || c.frames_per_burst < 1 ||
        c.frames_per_burst > 65536 || !flag(c.use_offline_backend)) return nullptr;
    try {
        auto handle = std::make_unique<ClickerEngine>(c);
        if (handle->live) {
            std::lock_guard<std::mutex> lock(g_live_engine_mutex);
            if (g_active_live_engine) g_active_live_engine->engine.stop();
            g_active_live_engine = handle.get();
        }
        return handle.release();
    } catch (...) { return nullptr; }
}

void clicker_engine_destroy(ClickerEngineHandle h) {
    if (h && h->live) {
        std::lock_guard<std::mutex> lock(g_live_engine_mutex);
        if (h == g_active_live_engine) {
            h->engine.stop();
            g_active_live_engine = nullptr;
        }
    }
    delete h;
}

int32_t clicker_engine_start(ClickerEngineHandle h) {
    return startEngine(h, false);
}

int32_t clicker_engine_stop(ClickerEngineHandle h) {
    if (!h) return CLICKER_INVALID_ARGUMENT;
    std::unique_lock<std::mutex> lock(g_live_engine_mutex, std::defer_lock);
    if (h->live) lock.lock();
    h->engine.stop();
    return CLICKER_OK;
}

int32_t clicker_engine_set_bpm(ClickerEngineHandle h, double bpm) {
    if (!h || !(bpm >= 20 && bpm <= 400)) return CLICKER_INVALID_ARGUMENT;
    auto s = h->engine.settings();
    s.bpm = bpm;
    return h->engine.configure(s);
}

int32_t clicker_engine_set_time_signature(ClickerEngineHandle h, int32_t numerator,
                                          int32_t denominator, const int32_t* levels, int32_t count) {
    if (!h || numerator < 1 || numerator > 16 || denominator < 1 || denominator > 32 ||
        (denominator & (denominator - 1)) || count < 0 || count > numerator || (count && !levels))
        return CLICKER_INVALID_ARGUMENT;
    auto s = h->engine.settings();
    s.numerator = numerator;
    s.denominator = denominator;
    s.accents.fill(0);
    s.accents[0] = 2;
    for (int32_t i = 0; i < count; ++i) {
        if (levels[i] < 0 || levels[i] > 2) return CLICKER_INVALID_ARGUMENT;
        s.accents[i] = levels[i];
    }
    return h->engine.configure(s);
}

int32_t clicker_engine_set_subdivision(ClickerEngineHandle h, int32_t type) {
    if (!h || type < 0 || type > 4) return CLICKER_INVALID_ARGUMENT;
    auto s = h->engine.settings();
    s.subdivision = type;
    return h->engine.configure(s);
}

int32_t clicker_engine_set_volumes(ClickerEngineHandle h, float click, float subdiv,
                                  float pad, float voice, float intro) {
    if (!h || !gain(click) || !gain(subdiv) || !gain(pad) || !gain(voice) || !gain(intro))
        return CLICKER_INVALID_ARGUMENT;
    auto s = h->engine.settings();
    s.click = click;
    s.subdiv = subdiv;
    s.pad = pad;
    s.voice = voice;
    s.intro = intro;
    return h->engine.configure(s);
}

int32_t clicker_engine_set_pad_config(ClickerEngineHandle h, int32_t key, int32_t enabled, int32_t mode) {
    if (!h || key < 0 || key > 11 || !flag(enabled) || !flag(mode)) return CLICKER_INVALID_ARGUMENT;
    auto s = h->engine.settings();
    s.key = key;
    if (mode == 1) s.sustainBeats = -1;
    else if (s.sustainBeats < 0) s.sustainBeats = 0;
    s.padEnabled = enabled != 0;
    ++s.padRevision;
    return h->engine.configure(s);
}

int32_t clicker_engine_load_pad_pcm(ClickerEngineHandle h, int32_t key,
                                    const float* mono, int32_t frames) {
    if (!h) return CLICKER_INVALID_ARGUMENT;
    return guarded([&] { return h->engine.loadPadPcm(key, mono, frames); });
}

int32_t clicker_engine_set_pad_sustain_beats(ClickerEngineHandle h, int32_t beats) {
    if (!h) return CLICKER_INVALID_ARGUMENT;
    return h->engine.setPadSustainBeats(beats);
}

int32_t clicker_engine_toggle_pad(ClickerEngineHandle h, int32_t active) {
    if (!h || !flag(active)) return CLICKER_INVALID_ARGUMENT;
    auto s = h->engine.settings();
    s.padEnabled = active != 0;
    ++s.padRevision;
    return h->engine.configure(s);
}

int32_t clicker_engine_set_count_in_config(ClickerEngineHandle h, int32_t bars, int32_t withClick) {
    if (!h || bars < 0 || bars > 2 || !flag(withClick)) return CLICKER_INVALID_ARGUMENT;
    auto s = h->engine.settings();
    s.bars = bars;
    s.withClick = withClick != 0;
    return h->engine.configure(s);
}

int32_t clicker_engine_set_count_in_section_cue(ClickerEngineHandle h, int32_t cue_index_or_neg1) {
    if (!h) return CLICKER_INVALID_ARGUMENT;
    return h->engine.setCountInSectionCue(cue_index_or_neg1);
}

int32_t clicker_engine_load_intro_pcm(ClickerEngineHandle h, const float* pcm, int32_t frames,
                                     int32_t rate, double start, double duration, double entry,
                                     double offset, int32_t equalPower) {
    if (!h || !flag(equalPower)) return CLICKER_INVALID_ARGUMENT;
    return guarded([&] { return h->engine.loadIntro(pcm, frames, rate, start, duration, entry,
                                                    offset, equalPower != 0); });
}

int32_t clicker_engine_clear_intro(ClickerEngineHandle h) {
    return h ? h->engine.clearIntro() : CLICKER_INVALID_ARGUMENT;
}

int32_t clicker_engine_preview_intro_transition(ClickerEngineHandle h) {
    return startEngine(h, true);
}

int32_t clicker_engine_load_click_pcm(ClickerEngineHandle h, int32_t accent,
                                      const float* pcm, int32_t frames) {
    if (!h) return CLICKER_INVALID_ARGUMENT;
    return guarded([&] { return h->engine.loadShot(false, accent, pcm, frames); });
}

int32_t clicker_engine_load_voice_pcm(ClickerEngineHandle h, int32_t beat,
                                      const float* pcm, int32_t frames) {
    if (!h || beat < 1 || beat > 16) return CLICKER_INVALID_ARGUMENT;
    return guarded([&] { return h->engine.loadShot(true, beat - 1, pcm, frames); });
}

int32_t clicker_engine_load_cue_pcm(ClickerEngineHandle h, int32_t slot,
                                    const float* mono, int32_t frames) {
    if (!h) return CLICKER_INVALID_ARGUMENT;
    return guarded([&] { return h->engine.loadCuePcm(slot, mono, frames); });
}

int32_t clicker_engine_trigger_cue(ClickerEngineHandle h, int32_t slot) {
    if (!h) return CLICKER_INVALID_ARGUMENT;
    return h->engine.triggerCue(slot);
}

int32_t clicker_engine_trigger_voice(ClickerEngineHandle h, int32_t beat) {
    if (!h) return CLICKER_INVALID_ARGUMENT;
    return h->engine.triggerVoice(beat);
}

int32_t clicker_engine_poll_beat_events(ClickerEngineHandle h, ClickerBeatEvent* events, int32_t capacity) {
    if (!h || capacity < 0 || (capacity && !events)) return CLICKER_INVALID_ARGUMENT;
    return h->engine.poll(events, capacity);
}

int32_t clicker_analyze_intro_pcm(const float* pcm, int32_t frames, int32_t rate,
                                  ClickerIntroAnalysisResult* out) {
    if (!pcm || !out || rate < 8000 || rate > 384000 || frames < rate)
        return CLICKER_INVALID_ARGUMENT;
    *out = {};
    return guarded([&] { return clicker::analyzeIntro(pcm, frames, rate, *out); });
}

int32_t clicker_engine_render_offline(ClickerEngineHandle h, float* out, int32_t frames) {
    if (!h || !out || frames <= 0 || frames > INT32_MAX / 2) return CLICKER_INVALID_ARGUMENT;
    return h->engine.renderOffline(out, frames);
}
}
