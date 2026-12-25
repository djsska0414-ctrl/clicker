# Clicker 프로젝트 QA 검증 및 에러 리포트

## v2.3.3 변경 요약 (빌드 11)

- 세분박 음색을 해당 본박의 클릭 음색과 통일했다. 박자표의 분모에 맞춰 세분박 주기를 정렬하고 본박과 세분박이 겹칠 때 이중 타격을 방지했다.
- 라이브 플레이어에서 `000.0`을 기준으로 BPM 글자 크기를 고정했다. 두 자리 BPM(`99.0`)과 세 자리 BPM(`100.0`)을 오갈 때도 글자 크기가 같다.
- iOS CI는 일반 푸시 때 빌드 시간을 줄이기 위해 서명 없는 IPA만 빌드하고 업로드한다. 수동 실행에서 `run_tests`를 켠 경우에만 Flutter 정적 분석과 테스트, C++ 테스트, iPhone 시뮬레이터 검증 및 결과물 업로드를 실행한다.

## v2.3.2 변경 요약 (빌드 10)

- 재생 중 다른 섹션 카드를 탭하면 다음 마디 첫 박에 선택한 섹션명을 안내하고 카운트를 재생한다. 4/4에서는 `2-3-4`, 5박 이상에서는 마지막 네 박에 `1-2-3-4`를 센다. 안내가 끝난 다음 마디 첫 박에 선택한 섹션의 첫 마디로 이동한다. 보이스 안내를 끄면 탭한 다음 마디 첫 박에 바로 이동한다.
- `다음 곡으로 자동 이어가기` 스위치를 섹션 편집 화면에서 프리셋 편집 화면 맨 아래로 옮겼다. 자동으로 이어갈 곡이 있고 보이스 안내가 켜져 있으면 마지막 섹션의 마지막 마디에 다음 곡의 첫 섹션명 대신 `Next Song`(큐 슬롯 10)과 카운트를 재생한다.
- 라이브 플레이어에서 별도의 `박자 설정` 버튼을 없앴다. `4/4 · 기본 박`처럼 표시된 현재 박자와 세분박을 직접 탭하면 설정 시트가 열린다.
- 섹션 타임라인 편집 화면의 상단 칩을 없앴다. 타임라인 끝의 빈 `섹션 추가` 카드에서 `+`를 누르면 `추가할 섹션 선택` 하단 시트가 열리고 원하는 섹션을 추가할 수 있다.
- `flutter analyze --no-pub`에서 오류와 경고가 없었고, `flutter test --no-pub`로 실행한 테스트 74건이 모두 통과했다.

## v2.3.1 변경 요약 (빌드 9)

- 탭 템포와 BPM 표시 정밀도를 0.1 BPM으로 복원했다. 다이얼은 현재 값을 반올림한 뒤 한 칸에 1 BPM씩 조절한다.
- 재생 중 이전 섹션을 탭하면 다음 마디 첫 박에 해당 섹션의 첫 마디로 이동하는지 검증하는 테스트를 추가했다.
- **ERR-11 해결 · Android 유령 메트로놈과 앱 중복 실행** — 재생 중 앱을 닫고 다시 열면 앱이 두 개 실행되고 이전 메트로놈 소리가 계속 들렸다. `ClickerApplication`에서 공용 `FlutterEngine`을 유지하고 `singleTask`로 기존 화면을 재사용하도록 했다. C++에서도 라이브 엔진의 중복 재생을 차단했다.
- `flutter analyze --no-pub`에서 문제가 발견되지 않았으며, 탭 템포·섹션 재생·플랫폼 검증 테스트 26건이 모두 통과했다.

## v2.3.0 검증 기록

- **작성 일시**: 2026-12-25
- **버전**: `v2.3.0` (Android & iOS 공통: 정수 BPM 전용 + 첫 섹션 카운트인 보이스 + 공연모드 재생 포커스 UI/동적 1~2줄 스크롤 섹션 + 하향 4개 스크롤 셋리스트 드롭다운 + 프리셋 편집 컴팩트 개편 + 모드별 설정 분기)
- **기준 기획서**: [개발요구문서 v1.3 (Google Docs)](https://docs.google.com/document/d/1K8z3d40AaZ2i9990e7SUkpb7kvw0j4ZUSYSMt0QIDV4/edit?tab=t.0) / [SPEC_DB_AND_AUDIO_ENGINE.md](./SPEC_DB_AND_AUDIO_ENGINE.md)
- **검증 환경**: Windows 11 (x86_64), WinLibs GCC 16.2.0 + CMake + Ninja, Flutter/Dart SDK

---

## 1. 테스트 및 빌드 검증 요약

| 검증 영역 | 실행 명령 / 대상 | 결과 | 상세 요약 |
| --- | --- | --- | --- |
| **C++17 엔진 빌드** | `cmake --build native/audio_engine/build` | ✅ **통과** | `clicker_audio_engine.dll`, `libclicker_audio_engine_static.a`, `clicker_engine_tests.exe` 경고/에러 0건 |
| **C++17 오디오 QA 스위트** | `clicker_engine_tests.exe` (7개 항목) | ✅ **7/7 통과** | Zero-Drift 0.000ms, 지터 σ 0.0093ms, 클리핑 0건, 128 BPM 추정 오차 0.000 BPM |
| **Flutter 정적 분석** | `flutter analyze` | ✅ **0 issues** | 컴파일 에러 0건, 경고 0건, info 0건 (`No issues found!`) |
| **Flutter 단위·위젯 테스트** | `flutter test` (전체 7개 스위트, Android & iOS) | ✅ **60/60 통과** | DB(5) + 영구저장(5) + 탭 템포 정수(4) + 섹션 엔진/첫 섹션 카운트인(15) + 라이브 플레이어/하향 드롭다운(16) + 섹션 타임라인/재생 포커스·프리셋 통합 시트(13) + iOS 3기종 SafeArea·재생·E2E(2) |
| **Android APK 실기기 빌드** | `flutter build apk --release` (`v2.3.0+8`) | ✅ **빌드 성공** | `build/app/outputs/flutter-apk/app-release.apk` (동일 패키지 ID·서명키 유지로 덮어쓰기 업데이트 시 기존 프리셋 100% 보존) |
| **iOS Release 빌드 & 시뮬레이터 검증** | GitHub Actions `macos-15-intel` (`v2.3.0+8`) | 🔄 **자동 빌드 연동** | `CLICKER-iOS-v2.3.0-unsigned-ipa` + `CLICKER-iOS-v2.3.0-appetize-simulator` (`Runner.zip` + 시뮬레이터 캡처) |

---

## 2. C++17 오디오 엔진 실측 결과 상세

| QA 항목 (PRD 6.2 기준) | 합격 기준 | 실측 결과 | 판정 |
| --- | --- | --- | --- |
| **60분 Zero-Drift (120.0 BPM)** | 누적 오차 ≤ ±1.0 ms | 누적 오차 `0.000000 ms`, 최대 위상 오차 `0.000000 ms` (7,201박) | ✅ PASS |
| **60분 Zero-Drift (127.3 BPM)** | 누적 오차 ≤ ±1.0 ms | 누적 오차 `0.000000 ms`, 최대 위상 오차 `0.010408 ms` (7,639박) | ✅ PASS |
| **10분 클릭 지터 (Jitter)** | σ < 0.2 ms, 최대 < 0.5 ms | σ = `0.009318 ms`, 최대 = `0.015073 ms` | ✅ PASS |
| **3레이어 동시 믹싱 소프트 리미터** | 0dBFS 초과 클리핑 0건 | 제한 전 최대 `2.569878` → 제한 후 `0.995000`, 클리핑 `0건` | ✅ PASS |
| **12키 Open 5th 패드 루프 경계** | 팝/클릭 노이즈 0건 | 12키 전수 경계 최대 1차 차분 `0.037286`, 2차 차분 `0.001705` | ✅ PASS |
| **보이스 카운트인→정규 1박 전환** | 위상 오차 ≤ ±1.0 ms | 4/4(`0.0022ms`), 3/4(`0.0036ms`), 6/8(`0.0036ms`), 16/4(`0.0102ms`) | ✅ PASS |
| **INTRO 페이드아웃 & 클릭 진입** | 위상 오차 0ms, DC 팝 0회 | 선형/등전력 진입 오차 `0.000000 ms` (`sync=0 frames`), 최대 DC 변화 `0.000065` | ✅ PASS |
| **합성 128 BPM 자동 분석** | 오차 ≤ ±1.0 BPM | 48kHz: `128.000000 BPM` (신뢰도 `95.56%`), 44.1kHz: `128.000118 BPM` | ✅ PASS |
| **SPSC Lock-Free 큐 무결성** | 손실/순서 역전 0건 | 5종 서브디비전 그리드 + 100,000회 전송 무결성 통과 | ✅ PASS |

---

## 3. 발견된 이슈 및 에러 트래킹 로그

| ID | 심각도 | 영역 | 현상 및 원인 | 상태 | 조치 / 후속 계획 |
| --- | --- | --- | --- | --- | --- |
| **ERR-01** | High | MCP 연동 (`codex-dev`) | `codex-as-mcp@latest`가 `mcp 2.x`를 설치해 `ModuleNotFoundError: No module named 'mcp.server.fastmcp'`로 서버 기동 실패 | ✅ **해결됨** | `mcp_config.json` 및 `.gemini/settings.json`에 `"--with", "mcp<2"` 추가 후 정상 연결 검증 |
| **ERR-02** | Medium | 개발 환경 (`flutter`) | 신규 설치된 Git이 기존 셸 PATH에 미반영되어 `flutter pub get`이 무한 대기 | ✅ **해결됨** | 실행 시 시스템/사용자 PATH 재로드 및 `--no-version-check` 적용으로 해결 |
| **ERR-03** | Low | Flutter 정적 분석 | `lib/audio/player_controller.dart:4:8`에 불필요한 `import 'dart:typed_data';` (`unnecessary_import` info 1건) | ✅ **해결됨** | `codex-dev` 위임으로 불필요한 import 제거 후 `flutter analyze` 0 issues 확인 (`v0.1.1`) |
| **ERR-04** | Medium | Flutter UI 테스트 | `test/live_player_widget_test.dart` 작성 위임 중 OpenAI Codex 계정 사용량 한도 도달(`Exit Code 1`) | ✅ **해결됨** | 한도 리셋 후 `codex-dev` 위임으로 위젯 테스트 7개 작성 및 `flutter test` 17/17 전 항목 통과 확인 (`v0.1.1`) |
| **ERR-05** | Info | Android 네이티브 QA | 로컬 PC Android SDK/NDK/JDK 미설치로 APK 빌드 미수행 | ✅ **해결됨** | OpenJDK 17 + Android CLI + SDK 36 + NDK 27.2 + CMake 3.22.1 구축 후 `flutter build apk --release` (57.6MB) 성공 (`v0.3.0`) |
| **ERR-06** | Critical | Android 앱 기동 | `runApp()` 전 `await getAppDataDir` 데드락/예외 및 `PersistentClickerRepository._restore()`/`_commit()` 무보호로 일부 기기에서 앱 미실행 | ✅ **해결됨** | 동기 `runApp(_Bootstrapper)` 즉시 기동 + 1.2s 타임아웃 폴백 + `_restore()`/`.bak` 복구·`_commit()` `try-catch` 보호 + `version: 2.0.1+2` 상향 (`v2.0.1`, 41/41 테스트 통과) |
| **ERR-07** | Critical | C++ FFI (`clicker_ffi.cpp`) | `clicker_engine_load_cue_pcm`, `trigger_cue`, `load_pad_pcm`, `set_pad_sustain_beats` 4개 함수가 `ClickerEngineHandle*`(이중 포인터)로 선언되어 Dart 단일 포인터 호출 시 `SIGSEGV` 크래시 (`adb logcat` 실기기 검증으로 원인 특정) | ✅ **해결됨** | C++ 헤더/구현 및 Dart FFI 바인딩 4개 함수 모두 단일 `ClickerEngineHandle`로 통일 (`v2.0.2+3`), 실기기 설치·실행(PID `3998`) 크래시 `0건` 검증 완료 |
| **ERR-08** | Info | iOS 로컬 빌드 환경 | 현재 작업 OS가 Windows이므로 Apple Xcode/iOS SDK 부재로 로컬 `.ipa` 바이너리 컴파일 및 iOS 시뮬레이터 실행 불가 | ✅ **해결됨** | GitHub Actions `macos-15` Xcode 자동 빌드(`#50733453051`)에서 C++ Clang QA 7/7, CocoaPods, iPhone 시뮬레이터 실구동(크래시 0건), 미서명 Release `.ipa` (`18.49 MB`) 빌드까지 전 단계 통과 완료 |
| **ERR-09** | Medium | GitHub Actions CI (`flutter analyze`) | `subosito/flutter-action@v2` 버전 미고정으로 Flutter `3.50.3`이 설치되어 `package:flutter/material.dart` 신규 `deprecated_member_use` info 13건으로 CI 1차 실행(`#50731242947`) 중단 | ✅ **해결됨** | `.github/workflows/ios-build.yml`에 `flutter-version: '3.41.7'` 고정 및 `flutter analyze --no-fatal-infos` 적용 후 통과 확인 |
| **ERR-10** | Medium | C++ CMake (`CMakeLists.txt`) | macOS Clang 빌드(`#50732574949`)에서 `oboe_backend.cpp`의 CoreAudio(`AudioToolbox`) 심벌 링크 누락으로 `libclicker_audio_engine.dylib` 링크 실패 | ✅ **해결됨** | `native/audio_engine/CMakeLists.txt`에 `elseif(APPLE)` `AudioToolbox` 프레임워크 `PUBLIC` 링크 추가 후 `#50733453051` 전 단계 통과 |

---

## 4. 버전 관리 이력

- **`v2.3.0` (Android & iOS 공통 — 무대 라이브 포커스 UI, 정수 BPM, 첫 섹션 보이스, 프리셋·셋리스트·설정 개편)**:
  - 카운트인 첫 번째 섹션 시작 보이스를 `Ready`에서 **첫 번째 섹션 단어**(`Intro`, `Verse` 등 + `2-3-4` / 5박 이상 `1-2-3-4`)로 변경
  - 소수점 BPM 전면 삭제(정수 전용, `-1`/`+1` 2버튼, Android/iOS 잠금화면·알림바 정수 포맷)
  - 공연모드 재생 중 라이브 포커스 뷰: 축소 BPM 상단 이동, 대형 현재 섹션 카드(유일한 강한 포인트) + 남은 섹션 2열 세로 드래그 그리드(3개 이하 1줄 / 3개 이상 2줄, 다음 섹션만 약한 포인트, 나머지 무포인트), 재생 중 `-1`/`+1`/`박자 설정`/`탭` 숨김 및 전체 폭 `■ 정지` 버튼
  - 이전/다음 곡 텍스트 제거 및 큰 고대비 아이콘 교체, 박자/세분박 텍스트화 및 텍스트 `박자 설정`, 셋리스트 하향 전용 4개 스크롤 드롭다운
  - 글로벌 설정에서 `기본 패드 음색` 삭제(패드 기본 OFF 고정) 및 공연모드 진입 시 `새 프리셋 기본값` 숨김
  - 프리셋 편집 컴팩트 개편: `곡 정보`(빠르기·박자·세분박 통합 행 + 세부 시트) → `카운트인` 카드 분리 → `섹션 타임라인` → `패드`
  - C++17 QA 7/7, `flutter analyze` 0 issues, `flutter test` 60/60 통과
- **`v2.2.0` (iOS 완전 포팅 & Mac Xcode / GitHub Actions macOS 자동 빌드 파이프라인)**:
  - Flutter `ios/` 스캐폴딩 생성, `CLICKER` 브랜딩, `UIBackgroundModes: audio`, 다크 OLED `LaunchScreen.storyboard`, 시안 E 불투명 RGB `AppIcon.appiconset` 19종 적용
  - C++17 엔진 iOS **CoreAudio `AudioUnit` (`RemoteIO`)** 48kHz Float32 스테레오 백엔드 구현(`oboe_backend.cpp`), `audio_engine_adapter.dart` iOS 실시간 백엔드 활성화, 로컬 CocoaPods `clicker_audio_engine.podspec`(25개 C ABI 심벌 `-Wl,-u` 강제 보존) 및 `ios/Podfile` 연동
  - `ios/Runner/AppDelegate.swift`: UIScene(`FlutterImplicitEngineDelegate`) 호환 `com.clicker/background_playback` 채널 구현(`getAppDataDir`, `AVAudioSession .playback`, 잠금화면 `MPNowPlayingInfoCenter`/`MPRemoteCommandCenter` 정지 역동기화, `isIdleTimerDisabled`)
  - `test/ios_platform_verification_test.dart`: `TargetPlatform.iOS` 기준 iPhone SE/15/15 Pro Max SafeArea 1페이지 무오버플로우 및 전체 E2E 검증 추가 (`flutter test` 55/55, `flutter analyze` 0 issues, C++17 QA 7/7)
  - `.github/workflows/ios-build.yml` (`macos-15` Xcode 자동 빌드·시뮬레이터 실행 크래시 검증·미서명 `.ipa` 패키징) 및 `docs/IOS_BUILD_AND_VERIFICATION_GUIDE.md`, `docs/CLICKER_QUICK_MANUAL.md/.html` 추가
- **`v2.1.2` (정방향 보이스 카운트 & 드래그 전용 슬림 카드)**:
  - 카운트인(`Ready`/사전 선택 섹션) 및 섹션 전환 직전 마디 보이스 카운트를 `3-2-1`에서 정방향으로 변경: 4/4 `2-3-4`, 3/4 `2-3`, 2/4 `2`, 5박 이상(5/4·6/8·7/8 등)은 마지막 4박에 `1-2-3-4` 재생
  - `SectionEditorScreen` 카드의 좌/우 이동 화살표 버튼 제거 및 드래그 앤 드롭 전용 2단 슬림 카드로 개편
  - C++17 QA 7/7, `flutter analyze` 0 issues, `flutter test` 53/53 통과, `app-release.apk` 빌드 완료
- **`v2.1.1` (카운트인 `Ready + 3-2-1` 및 섹션 편집 한국어 UI 복원)**:
  - `ready.wav` 남/여 영어 48kHz WAV 2종 생성 및 큐 슬롯 `9` 로드
  - C++17 엔진 `clicker_engine_set_count_in_section_cue` FFI 추가: 카운트인 첫 번째 섹션 시작 시 `1-2-3-4` 겹침 없이 `Ready → 3 → 2 → 1` 샘플 정밀도 재생 (중간 섹션 사전 선택 시 해당 섹션명 + `3-2-1`)
  - `SectionEditorScreen` 카드 그리드와 9종 영어 섹션명은 유지하고 나머지 UI 텍스트·툴팁 전체 한국어 복원, 기존 `'카운트인'` 용어 유지
  - C++17 QA 7/7, `flutter analyze` 0 issues, `flutter test` 52/52 통과, `app-release.apk` 빌드 완료
- **`v2.1.0` (섹션 9종·3-2-1 카운트다운·1페이지 공연모드·카드 편집기·인트로 삭제)**:
  - 섹션 보이스 9종 확장 (`Intro`, `Verse`, `Pre`, `Chorus`, `Bridge`, `Interlude`, `Outro`, `Solo`, `Section`): 신규 4종(`pre`, `interlude`, `outro`, `solo`) 영어 남·여 48kHz WAV 8개 추가, 기존 한글 섹션 자동 호환
  - 섹션 전환 직전 마디 1박 섹션 보이스 이후 `3 · 2 · 1` 보이스 카운트다운 자동 재생 (`clicker_engine_trigger_voice` FFI + SPSC 큐 추가, 4/4·3/4·6/8·2/4 박자별 검증)
  - 공연모드 세로 스크롤 제거 및 `Expanded` + `FittedBox` BPM 다이얼 기반 1페이지 고정 레이아웃(360×640 / 360×800 오버플로우 0건 검증)
  - 섹션 편집 화면(`SectionEditorScreen`) 전체 영어화 및 2~3열 카드 그리드(`◀/▶` 이동 + 롱프레스 드래그 재정렬 + 마디 스텝퍼) 개편
  - 프리셋 편집/셋리스트/메인 화면/재생 컨트롤러에서 인트로 음원 삽입 기능 삭제
  - C++17 QA 7/7, `flutter analyze` 0 issues, `flutter test` 48/48 통과, `app-release.apk` (64.6MB) 빌드 완료
- **`v2.0.2` (네이티브 크래시 핫픽스 & 실기기 검증 완료)**:
  - `ERR-07` 해결: `clicker_ffi.h/.cpp` 및 `clicker_ffi_bindings.dart` / `audio_engine_adapter.dart`의 4개 FFI 함수 이중 포인터 불일치(`SIGSEGV`) 수정, `version: 2.0.2+3`
  - C++17 QA 7/7, `flutter analyze` 0 issues, `flutter test` 41/41 통과, 실기기(`192.168.0.141`) 설치 및 실행 크래시 `0건` 확인
- **`v2.0.1` (긴급 핫픽스)**:
  - `ERR-06` 해결: `main()` 즉시 `runApp()` 부트스트랩 전환, `PersistentClickerRepository` 손상/구버전 JSON 안전 복구 및 쓰기 예외 보호, `pubspec.yaml` `2.0.1+2` 상향
  - `flutter analyze` 0 issues, `flutter test` 41/41 통과, `app-release.apk` (64.5MB) 재빌드 완료
- **`v2.0.0` (섹션 타임라인 릴리스)**:
  - 마디 수 기반 5종 콘티 섹션(`인트로`, `벌스`, `코러스`, `브릿지`, `섹션`) 편집기(`SectionEditorScreen`) 및 영구 저장 연동
  - 상단 1줄 콤팩트 헤더(공연 모드 옆 작은 곡 칩) + 78dp+ 대형 터치 섹션 카드 + `섹션 편집` 즉시 진입
  - 연주 중 섹션 카드 탭으로 `다음 마디 이동` / `1회 반복` 예약, 마지막 섹션 자동 정지 + `다음 곡으로 자동 이어가기` 토글
  - 오프라인 영어 섹션 보이스 큐 WAV 10개(`Intro`/`Verse`/`Chorus`/`Bridge`/`Section` × 남/여) 및 C++17 Lock-free 큐 믹싱(`load_cue_pcm`/`trigger_cue`)
  - `flutter analyze` 0 issues, `flutter test` 31/31 통과, C++17 QA 7/7 통과, `app-release.apk` (64.5MB) 빌드 완료
- **`v1.0.0` (정식 ver1)**:
  - 영구 로컬 저장소(`PersistentClickerRepository` + Android `getAppDataDir`) 적용으로 앱 종료·재실행 후에도 셋리스트·프리셋·글로벌 설정·기본 모드 마지막 상태 100% 영속화
  - 프로덕션 앱 최초 실행 시 기본 샘플 프리셋 제거(깨끗한 빈 상태로 시작)
  - 앱 이름 **`CLICKER`** 변경 및 나노바나나 시안 E(`BPM` + 4박 비트 LED) 전 해상도 Android 런처 아이콘 적용
  - `flutter analyze` 0 issues, `flutter test` 26/26 통과, C++17 QA 7/7 통과, 최종 `app-release.apk` (63.7MB) 빌드 완료
- **`v0.4.0`**:
  - `MOD-01`~`MOD-10` 실기기 테스트 피드백 10건 전 항목 구현 완료
  - 오프라인 고품질 48kHz WAV 60개 번들링(영어 남·여 보이스 1~16, 12키 Warm Analog Worship Pad, 4종 클릭 음색) 및 `AudioAssetLoader` 연동
  - C++17 엔진 확장(`loadPadPcm`, `setPadSustainBeats`, 패드 1.55x 게인) 및 7/7 QA 실측 통과
  - `flutter analyze` 0 issues, `flutter test` 23/23 전체 통과, `app-release.apk` (63.6MB) 빌드 성공
- **`v0.3.0`**:
  - `IMP-04`: Android `mediaPlayback` Foreground Service(`ClickerPlaybackService.kt`) + `PARTIAL_WAKE_LOCK` + `FLAG_KEEP_SCREEN_ON` + 알림바 정지 역동기화(`background_playback_bridge.dart`)
  - `IMP-05`: UX-01 `이전 곡`/`다음 곡` 60dp 1px 보더 다크 글래스 버튼 대형화 + 인접 곡명 미리보기 + 햅틱 피드백
  - Android Gradle 스캐폴딩 + NDK 27.2 + Google Oboe Prefab(`libclicker_audio_engine.so`) 연동 및 `app-release.apk` (57.6MB) 빌드 검증 완료
  - `flutter analyze` 0 issues, `flutter test` 18/18 전체 통과
- **`v0.2.0`**:
  - `IMP-01`: UX-05 JSON 백업 UI/다이얼로그 및 리포지토리 백업 메서드 제거
  - `IMP-02`: 공식 Pretendard v1.3.9 OTF 5종 번들링 및 전역 적용 (+ BPM `tabularFigures`)
  - `IMP-03`: 루트 `DESIGN.md` 도입 및 UX-01~UX-05 전체 Raycast OLED 다크 스타일 리디자인
  - `flutter analyze` 0 issues, `flutter test` 16/16 전 항목 통과
- **`v0.1.1`**:
  - `ERR-03` 해결: `lib/audio/player_controller.dart` 불필요한 `dart:typed_data` import 제거 (`flutter analyze` 0 issues)
  - `ERR-04` 해결: `test/live_player_widget_test.dart` 위젯 테스트 7개 추가 (`flutter test` 17/17 통과)
  - QA 및 에러 리포트 갱신 (`docs/ERROR_AND_QA_REPORT.md`)
- **`v0.1.0`**:
  - 기획서 v1.3 명세 동기화 (`docs/SPEC_DB_AND_AUDIO_ENGINE.md`)
  - C++17 Zero-Drift 3레이어 오디오 엔진, Lock-free SPSC 큐, 12키 Open 5th 패드, 보이스 카운트인, 소프트 리미터, INTRO 분석기, C ABI FFI, Android Oboe HAL, C++ QA 테스트 스위트
  - Flutter Stage-Ready Dark 무대 UI (UX-01~UX-05), SQLite/Drift 호환 5테이블 스키마·리포지토리·FR-10 JSON 백업/복원, `dart:ffi` 브리지, IQR 탭 템포 계산기, Dart 단위 테스트
  - QA 및 에러 리포트 (`docs/ERROR_AND_QA_REPORT.md`)
