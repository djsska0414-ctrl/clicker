#ifndef CLICKER_FFI_H
#define CLICKER_FFI_H

#include <stdint.h>

#ifdef _WIN32
#  if defined(CLICKER_ENGINE_EXPORTS)
#    define CLICKER_API __declspec(dllexport)
#  elif defined(CLICKER_ENGINE_IMPORTS) && !defined(CLICKER_STATIC)
#    define CLICKER_API __declspec(dllimport)
#  else
#    define CLICKER_API
#  endif
#elif defined(__GNUC__) && !defined(CLICKER_STATIC)
#  define CLICKER_API __attribute__((visibility("default")))
#else
#  define CLICKER_API
#endif

#ifdef __cplusplus
extern "C" {
#endif

typedef struct ClickerEngine* ClickerEngineHandle;

typedef struct ClickerEngineConfig {
    int32_t sample_rate;
    int32_t frames_per_burst;
    int32_t use_offline_backend;
} ClickerEngineConfig;

typedef struct ClickerBeatEvent {
    int64_t sample_position; /* 원본 타임라인의 절대 출력 프레임 */
    int32_t bar_number;      /* 카운트인과 본곡에서 각각 1부터 시작 */
    int32_t beat_number;
    int32_t accent_level;    /* 0 약박, 1 중강박, 2 강박 */
    int32_t is_count_in;
} ClickerBeatEvent;

typedef struct ClickerIntroAnalysisResult {
    double bpm;
    double first_downbeat_ms;
    double click_entry_ms; /* 마지막 박 격자에 맞춘 권장 진입 시점 */
    double fade_start_ms;
    double confidence;     /* 0부터 1까지의 주기 신뢰도 */
} ClickerIntroAnalysisResult;

enum ClickerStatus {
    CLICKER_OK = 0,
    CLICKER_INVALID_ARGUMENT = -1,
    CLICKER_INVALID_STATE = -2,
    CLICKER_QUEUE_FULL = -3,
    CLICKER_BACKEND_ERROR = -4,
    CLICKER_NO_TEMPO = -5,
    CLICKER_INTERNAL_ERROR = -6
};

/* 생성 실패 시 널 포인터를 반환한다. 제어 호출은 한 스레드에서 직렬화한다.
   오프라인 출력은 use_offline_backend를 1로 설정하고 시작한 뒤 요청한다. */
CLICKER_API ClickerEngineHandle clicker_engine_create(const ClickerEngineConfig* config);
CLICKER_API void clicker_engine_destroy(ClickerEngineHandle handle);
CLICKER_API int32_t clicker_engine_start(ClickerEngineHandle handle);
CLICKER_API int32_t clicker_engine_stop(ClickerEngineHandle handle);
CLICKER_API int32_t clicker_engine_set_bpm(ClickerEngineHandle handle, double bpm);
/* 액센트 배열이 없으면 개수를 0으로 지정해 기본 강약을 사용한다. */
CLICKER_API int32_t clicker_engine_set_time_signature(
    ClickerEngineHandle handle, int32_t numerator, int32_t denominator,
    const int32_t* accent_levels, int32_t accent_count);
/* 0 기본 박만, 1 8분음표, 2 16분음표, 3 셋잇단음표, 4 점8분음표 */
CLICKER_API int32_t clicker_engine_set_subdivision(ClickerEngineHandle handle, int32_t subdivision_type);
CLICKER_API int32_t clicker_engine_set_volumes(
    ClickerEngineHandle handle, float click_vol, float subdiv_vol, float pad_vol,
    float voice_vol, float intro_vol);
/* 키는 도부터 반음 순서, 지속 모드는 0 자동 감쇠, 1 지속이다. */
CLICKER_API int32_t clicker_engine_set_pad_config(
    ClickerEngineHandle handle, int32_t key_index_0_to_11, int32_t enabled, int32_t sustain_mode);
/* 정지 중에 엔진 샘플레이트의 모노 루프를 복사한다. */
CLICKER_API int32_t clicker_engine_load_pad_pcm(
    ClickerEngineHandle handle, int32_t key_index_0_to_11, const float* mono_pcm, int32_t frame_count);
/* 음수는 계속 유지한다. 0은 정규 첫 박에서, 양수는 해당 박 수가 지난 뒤 1.5초간 감쇠한다. */
CLICKER_API int32_t clicker_engine_set_pad_sustain_beats(ClickerEngineHandle handle, int32_t sustain_beats);
CLICKER_API int32_t clicker_engine_toggle_pad(ClickerEngineHandle handle, int32_t active);
CLICKER_API int32_t clicker_engine_set_count_in_config(
    ClickerEngineHandle handle, int32_t bars, int32_t with_click);
/* -1은 기본 카운트인 음성을 사용한다. 0~15는 마지막 카운트인 마디의 첫 박에
   해당 큐를 재생하고 남은 박 중 최대 세 박을 거꾸로 센다. */
CLICKER_API int32_t clicker_engine_set_count_in_section_cue(
    ClickerEngineHandle handle, int32_t cue_index_or_neg1);

/* 정지 중에만 교체할 수 있다. 인트로는 좌우 교차 배열이며 반환 전에 복사한다. */
CLICKER_API int32_t clicker_engine_load_intro_pcm(
    ClickerEngineHandle handle, const float* interleaved_pcm, int32_t frame_count,
    int32_t sample_rate, double fade_start_ms, double fade_duration_ms,
    double click_entry_ms, double manual_offset_ms, int32_t equal_power);
CLICKER_API int32_t clicker_engine_clear_intro(ClickerEngineHandle handle);
/* 보정된 진입점의 최대 2.5초 전부터 총 5초를 재생한다. */
CLICKER_API int32_t clicker_engine_preview_intro_transition(ClickerEngineHandle handle);
/* 모노 원샷은 엔진 샘플레이트를 사용한다. 클릭 슬롯 3은 세분박이다. */
CLICKER_API int32_t clicker_engine_load_click_pcm(
    ClickerEngineHandle handle, int32_t accent_level, const float* mono_pcm, int32_t frame_count);
CLICKER_API int32_t clicker_engine_load_voice_pcm(
    ClickerEngineHandle handle, int32_t beat_number_1_to_16, const float* mono_pcm, int32_t frame_count);
/* 큐 슬롯은 0~15번이다. 0 인트로, 1 벌스, 2 프리, 3 코러스, 4 브리지,
   5 인터루드, 6 아웃트로, 7 솔로, 8 섹션, 9 레디로 사용한다.
   정지 중에 엔진 샘플레이트의 모노 음원을 최대 10초까지 복사한다. */
CLICKER_API int32_t clicker_engine_load_cue_pcm(
    ClickerEngineHandle handle, int32_t cue_index_0_to_15, const float* mono_pcm, int32_t frame_count);
/* 재생 중에 위의 큐 슬롯(0~15번)을 지정하면 다음 출력 버퍼의 첫 프레임부터
   해당 음원을 음성 볼륨으로 한 번 재생한다. */
CLICKER_API int32_t clicker_engine_trigger_cue(ClickerEngineHandle handle, int32_t cue_index_0_to_15);
/* 지정한 박 번호(1~16)에 불러온 카운트인 음성을 다음 출력 버퍼의 첫 프레임부터 한 번 재생한다. */
CLICKER_API int32_t clicker_engine_trigger_voice(ClickerEngineHandle handle, int32_t beat_number_1_to_16);
/* 읽은 이벤트 수 또는 음수 오류 코드를 반환한다. */
CLICKER_API int32_t clicker_engine_poll_beat_events(
    ClickerEngineHandle handle, ClickerBeatEvent* out_events, int32_t max_events);
CLICKER_API int32_t clicker_analyze_intro_pcm(
    const float* mono_pcm, int32_t frame_count, int32_t sample_rate, ClickerIntroAnalysisResult* out_result);
/* 출력은 프레임당 좌우 두 개의 실수이다. */
CLICKER_API int32_t clicker_engine_render_offline(
    ClickerEngineHandle handle, float* out_interleaved, int32_t num_frames);

#ifdef __cplusplus
}
#endif
#endif
