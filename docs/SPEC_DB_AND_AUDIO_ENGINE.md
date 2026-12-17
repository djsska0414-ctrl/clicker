# Clicker PRD v1.3 요약 — DB 스키마와 오디오 엔진

PRD 원문을 작업 폴더에서 확인할 수 없어 7절은 [스키마 정의](../lib/data/db/schema_ddl.dart)와 [저장소](../lib/data/repositories/clicker_repository.dart), 8절은 [공개 헤더](../native/audio_engine/include/clicker_ffi.h)와 [엔진 구현](../native/audio_engine/src/audio_engine.cpp)을 기준으로 정리했다.

## 7. SQLite 스키마

### 7.1 테이블과 관계

스키마 버전은 1이다. 연결마다 트랜잭션 전에 `PRAGMA foreign_keys = ON`을 적용한다. 최초 생성 시 테이블과 인덱스를 한 트랜잭션에서 만든다. `app_settings`를 제외한 기본 키는 `id TEXT`다. 시간 위치와 길이는 밀리초, 볼륨은 0~1, 불리언은 정수 0 또는 1이다.

| 테이블 | 주요 열 | 관계와 제약 |
|---|---|---|
| `setlists` | `name`, `sort_order`, `created_at`, `updated_at` | 목록 이름은 공백일 수 없다. 목록 삭제 시 소속 프리셋도 삭제한다. |
| `presets` | `setlist_id`, `title`, `sort_order`, 박자·음색·믹서·오프닝 설정, `intro_asset_id`, 생성·수정 시각 | 목록 하나에 속한다. 프리셋 삭제 시 구간도 삭제한다. 인트로 참조는 선택 사항이다. |
| `preset_sections` | `preset_id`, `name`, `sort_order`, `bars`, `bpm`, `numerator`, `denominator`, `subdivision` | 프리셋별 구간이다. 마디 수는 양수이고 기본값은 4다. |
| `intro_assets` | `file_path`, `duration_ms`, `sample_rate`, `channels`, 분석값, `created_at` | 1채널 또는 2채널 음원을 여러 프리셋에서 공유한다. 음원 행을 삭제하면 프리셋의 참조만 NULL로 바꾼다. |
| `app_settings` | `default_sound`, `visual_flash`, `wake_lock`, `buffer_size`, `bluetooth_warning` | 정수 기본 키 1만 허용한다. 버퍼는 64·128·256·512프레임이며 기본값은 256이다. |

`sort_order`는 0 이상이다. `idx_presets_order(setlist_id, sort_order)`와 `idx_sections_order(preset_id, sort_order)`가 목록별·프리셋별 정렬을 지원하고, `idx_presets_intro(intro_asset_id)`가 음원 참조 조회를 지원한다.

### 7.2 저장값과 엔진 인자의 대응

- 프리셋과 구간의 기본값은 120 BPM, 4/4다. DB는 20~300 BPM, 분자 1~16, 분모 2·4·8·16을 허용한다. 엔진은 20~400 BPM과 분모 1·32도 지원한다.
- `accents`는 분자 길이의 JSON 배열이다. 약박 0, 중강박 1, 강박 2를 사용한다. `subdivision`의 `quarter`, `eighth`, `sixteenth`, `triplet`, `dotted_eighth`는 차례로 0~4다. 0이면 기본 박만 출력한다.
- `sound`는 `wood`, `bell`, `digital` 중 하나다. `click_volume`, `subdivision_volume`, `pad_volume`, `voice_volume`, `intro_volume`을 이 순서로 전달한다.
- `key`는 C부터 B까지 반음 순서로 0~11에 대응한다. `pad_enabled`가 켜진 패드는 `open_5th`를 쓴다. `pad_policy`의 `fade_after_count_in`은 0, `sustain`은 1이다. `count_in_bars`는 0·1·2, `voice_pack`은 `ko`·`en`·`off`이고 `count_in_with_click`으로 클릭 동반 여부를 정한다.
- 분석 BPM은 `detected_bpm`에 저장하고 미검출 시 NULL을 쓴다. `first_downbeat_ms`, `click_entry_ms`, `fade_start_ms`는 같은 이름의 열에 저장한다. 신뢰도는 스키마 v1에 저장하지 않는다. 프리셋별로 `intro_fade_ms`(0~10,000, 기본 500), `intro_offset_ms`(−500~500), `equal_power`를 적용한다.

백업 JSON은 `schema_version`과 다섯 테이블 이름의 배열로 구성한다. 복원은 임시 저장소에서 버전, 중복 키, 값 범위와 참조 관계를 검증한 뒤 기존 데이터를 교체한다.

## 8. C++17 오디오 엔진

### 8.1 백엔드와 C 인터페이스

`native/audio_engine/include/audio_backend.h`의 `IAudioBackend`가 장치 수명 주기를 정의한다. `bool start(AudioEngine& engine, int32_t sampleRate, int32_t framesPerBurst)`는 스트림 시작 성공 여부를 반환한다. `void stop() noexcept`가 반환한 뒤에는 렌더 콜백이 실행되지 않는다. 소멸자는 가상이다.

`native/audio_engine/include/clicker_ffi.h`는 `extern "C"`와 불투명 핸들 `ClickerEngineHandle`을 사용한다. 아래 표에서 분석 함수를 제외한 이름에는 `clicker_engine_` 접두사가 붙는다.

| 작업 | 함수 | 호출 규약 |
|---|---|---|
| 수명 주기 | `create`, `start`, `stop`, `destroy` | 구성은 출력 레이트, 버스트당 프레임 수, 오프라인 여부다. 널 구성은 48 kHz, 192프레임, 오프라인이다. 생성 실패 시 널 핸들을 반환한다. |
| 박자 설정 | `set_bpm`, `set_time_signature`, `set_subdivision` | 악센트 배열을 생략하면 포인터를 널로, 개수를 0으로 전달한다. |
| 믹서 설정 | `set_volumes`, `set_pad_config`, `toggle_pad`, `set_count_in_config` | 볼륨 인자 순서는 클릭, 세분박, 패드, 보이스, 인트로다. 카운트인은 마디 수와 클릭 동반 여부를 받는다. |
| 음원 교체 | `load_click_pcm`, `load_voice_pcm`, `load_intro_pcm`, `clear_intro` | 정지 중에만 호출한다. 클릭은 슬롯 0~3, 보이스는 박 번호 1~16이다. 모노 인트로 파일은 좌우 두 채널로 변환해서 전달한다. |
| 재생과 관측 | `preview_intro_transition`, `render_offline`, `poll_beat_events` | 출력 버퍼는 프레임 수의 두 배 길이다. 박 이벤트는 절대 프레임, 마디·박 번호, 악센트, 카운트인 여부를 담는다. |
| 독립 분석 | `clicker_analyze_intro_pcm` | 핸들 없이 1초 이상의 모노 PCM, 프레임 수, 레이트와 결과 포인터를 받는다. 템포를 찾지 못하면 `CLICKER_NO_TEMPO`를 반환한다. |

- Android는 Oboe의 AAudio 저지연 스테레오 출력을 사용한다. Oboe 패키지가 없으면 기기의 AAudio를 동적으로 연결한다. 그 외 플랫폼에서 장치 백엔드는 시작에 실패하고 `OfflineAudioBackend`는 호출자가 공급한 버퍼에 렌더링한다.
- C 호출 순서는 `create → 설정·PCM 로드 → start 또는 preview_intro_transition → poll_beat_events → stop → destroy`다. 오프라인에서는 시작 후 `render_offline`으로 프레임을 진행한다. 상태값은 성공 0, 오류 음수이며 폴링은 읽은 개수를 반환한다.
- 제어 호출은 한 스레드에서 직렬화한다. 정지 중에 인트로 스테레오 PCM과 엔진 레이트의 모노 원샷을 복사한다. 인트로는 필요시 선형 보간한다. 출력은 32비트 실수 좌우 교차 배열이다.
- 재생 중 설정은 SPSC 큐(128개)로 전달하고, 기본 박 이벤트는 반대 방향 큐(4,096개)로 전달한다. 포화 시 설정은 오류를 반환하고 새 이벤트는 버린다. 렌더 콜백은 힙 할당, 잠금, 입출력, 예외 발생 없이 동작한다.

### 8.2 자료형과 반환값

| 구조체 | C 필드 선언 순서와 의미 |
|---|---|
| `ClickerEngineConfig` | `int32_t` 세 개로 `sample_rate`(8,000~192,000 Hz), `frames_per_burst`(1~65,536), `use_offline_backend`(0 또는 1)을 지정한다. |
| `ClickerBeatEvent` | `int64_t sample_position` 뒤에 `int32_t` 네 개가 온다. 순서는 `bar_number`, `beat_number`, `accent_level`, `is_count_in`이다. |
| `ClickerIntroAnalysisResult` | `double` 다섯 개를 `bpm`, `first_downbeat_ms`, `click_entry_ms`, `fade_start_ms`, `confidence` 순서로 읽는다. |

상태 코드는 성공(0), 잘못된 인자(−1), 잘못된 상태(−2), 명령 큐 포화(−3), 백엔드 오류(−4), 템포 검출 실패(−5), 내부 오류(−6)다. `poll_beat_events`는 읽은 이벤트 수 또는 음수 오류 코드를 반환한다. `destroy`의 반환형은 `void`다.

`clicker_analyze_intro_pcm`은 작업 스레드에서 유한한 모노 `float` 샘플을 분석한다. 입력 레이트 범위는 8,000~384,000 Hz다. 온셋이 세 개 미만이거나 자기상관 신뢰도가 0.30 미만이면 결과를 0으로 비우고 `CLICKER_NO_TEMPO`를 반환한다.

### 8.3 박 위치와 오프닝

4분음표 기준 BPM에서 `N_tick = (Fs × 60.0) / (BPM × S)`다. 기본 박의 S는 분모/4, 8분·16분·셋잇단·점8분음표의 S는 각각 2, 4, 3, 4/3이다. 두 시계를 배정밀도로 누적해 `P_next += N_tick`을 적용하고 출력 위치에서만 `offset = llround(P_next) - C_current`로 반올림한다. 같은 프레임에서는 기본 박이 우선한다.

- **INTRO**가 로드되면 보이스 카운트인을 생략하고 패드를 꺼 둔 채 시작한다. 재생 중에 패드를 따로 켤 수 있다. 인트로는 `fade_start_ms`부터 지정 길이 동안 진행률 u에 따라 `cos(πu/2)` 또는 `1-u`로 감쇠한다. 클릭은 `max(0, click_entry_ms + manual_offset_ms)`에 가장 가까운 출력 프레임에서 시작한다. 미리듣기는 진입점 최대 2.5초 전부터 5초간 재생한다. 이벤트는 원본 타임라인의 절대 프레임을 사용한다.
- **대체 오프닝**은 패드를 켠 경우 500ms 동안 키운다. 0·1·2마디 동안 박마다 숫자를 재생하고 선택에 따라 클릭을 섞는다. 본곡 첫 박에 마디와 박 번호를 1로 되돌린다. 지속 모드 0은 그때부터 1.5초간 패드를 줄이고, 1은 유지한다.
- **분석**은 모노 입력의 에너지 증가량과 스펙트럼 플럭스를 합쳐 온셋을 찾는다. 자기상관과 온셋 간격으로 추정한 템포를 60~200 BPM으로 정규화한다. 신뢰도는 0~1이며 네 박의 강도 패턴으로 첫 강박을 추정한다. 파일 끝을 넘지 않는 마지막 박에 진입점을 맞추고 최대 500ms 앞에서 페이드를 권장한다.

### 8.4 3레이어 믹서와 리미터

| 레이어 | 음원과 제어 |
|---|---|
| 리듬 | 약·중·강·세분박 클릭 슬롯 0~3, 기본 박과 세분박 볼륨 분리 |
| 패드 | 도부터 반음 순서 12키, 근음·완전5도·옥타브, 2초 루프 경계 80ms 코사인 크로스페이드 |
| 오프닝 | 스테레오 인트로 또는 1~16 한국어 숫자 합성 보이스 원샷 |

레이어를 합산한 뒤 채널별로 `a = |x|`를 계산한다. `a ≤ 0.85`이면 x를 그대로 출력한다. 그 위에서는 `sign(x) × (0.85 + 0.145 × tanh((a - 0.85) / 0.145))`를 출력한다.

### 8.5 오프라인 품질 기준

`native/audio_engine/tests/engine_tests.cpp`는 48 kHz 스테레오 출력을 검사한다. 시간 측정은 출력 프레임을 기준으로 하므로 장치 지연이나 운영체제의 콜백 지터는 측정 범위에서 제외한다.

| 항목 | 합격 기준 |
|---|---|
| 장시간 박 위치 | 120.0·127.3 BPM 각각 60분 동안 누적 오차와 최대 위상 오차가 1.0 ms 이하 |
| 연속 클릭 | 127.3 BPM에서 10분간 박 간격 오차의 표준편차가 0.2 ms 미만, 절대 최댓값이 0.5 ms 미만 |
| 최대 볼륨 | 양 채널 모두 유한한 값이고 절댓값이 1 이하이며 중첩 구간의 출력이 리미터 곡선과 일치 |
| 패드 | 12키에서 두 경계의 파형이 반복되고 최대 1차 차분은 0.04 미만, 2차 차분은 0.0022 미만 |
| 카운트인 | 4/4·3/4·6/8 한 마디 뒤 본곡 첫 박의 위상 오차가 1.0 ms 이하 |
| 인트로 | 선형·등전력 페이드 종료와 클릭 진입이 일치하고 프레임 간 직류 변화가 0.0001 미만 |
| 템포 분석 | 합성 128.0 BPM 클릭 트랙 추정 오차가 ±1.0 BPM 이내 |

최대 볼륨 검사에서는 카운트인 동안 기본 클릭·패드·보이스를 동시에 재생한다. 패드 단독 출력과 두 원샷의 원본을 더해 제한 전 진폭을 구하고 각 채널의 실제 출력과 리미터의 기대값을 비교한다.
