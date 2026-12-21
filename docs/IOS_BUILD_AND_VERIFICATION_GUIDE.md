# CLICKER v2.2.0 iOS 빌드 및 실기기 검증 가이드

> 이 문서는 **① Mac(Xcode) 직접 빌드**와 **② GitHub Actions(`macos-15`) 클라우드 자동 빌드·시뮬레이터 검증** 두 가지 방법을 모두 안내합니다.

---

## 1. Android vs iOS 기능·UI·UX 100% 동일성 구현 현황

| 영역 | Android (`v2.1.2`) | iOS (`v2.2.0`) | 상태 |
| --- | --- | --- | :---: |
| **UI / UX & 폰트** | Pretendard + Raycast OLED Dark + 1페이지 공연모드 + 9종 섹션 카드 편집기 | 동일 Flutter 위젯 + iPhone SE / 15 / Pro Max SafeArea(노치·홈 인디케이터) 검증 완료 | ✅ |
| **Zero-Drift 오디오 엔진** | C++17 + Oboe / AAudio (48kHz Float32 스테레오) | C++17 + **CoreAudio `AudioUnit` (`RemoteIO`)** 48kHz Float32 인터리브 스테레오 | ✅ |
| **네이티브 FFI 심벌 링크** | `libclicker_audio_engine.so` (Gradle CMake) | 로컬 CocoaPods [`clicker_audio_engine.podspec`](../clicker_audio_engine.podspec) + 25개 심벌 `-Wl,-u` 강제 보존 (`DynamicLibrary.process()`) | ✅ |
| **백그라운드 재생 & 잠금화면 정지** | `ClickerPlaybackService` (`mediaPlayback` + 알림바 정지) | `AppDelegate.swift` (`AVAudioSession .playback` + `UIBackgroundModes: audio` + `MPNowPlayingInfoCenter` + `MPRemoteCommandCenter` 정지 역동기화) | ✅ |
| **화면 켜짐 유지** | `FLAG_KEEP_SCREEN_ON` | `UIApplication.shared.isIdleTimerDisabled` | ✅ |
| **영구 데이터 저장** | `applicationContext.filesDir` | `Application Support/clicker` (`PersistentClickerRepository` JSON 영구 저장) | ✅ |
| **앱 아이콘 & 런치 스크린** | 시안 E (`BPM`) `mipmap-*` | 시안 E (`BPM`) 불투명 RGB `AppIcon.appiconset` 19종 + OLED 다크(`#07080A`) `LaunchScreen.storyboard` | ✅ |

---

## 2. 방법 A — GitHub Actions(`macos-15`) 자동 빌드 & 시뮬레이터 검증

Windows PC만 있어도 GitHub 저장소에 푸시하면 **Apple Silicon macOS + Xcode 클라우드 러너**가 자동으로 전체 빌드와 시뮬레이터 구동 검증을 수행합니다.

1. GitHub에 새 저장소(Private 또는 Public)를 생성합니다.
2. 로컬 프로젝트(`C:\Users\user\Desktop\clicker`)에서 원격 저장소를 연결하고 푸시합니다:
   ```powershell
   git remote add origin https://github.com/<내아이디>/<저장소명>.git
   git push -u origin master --tags
   ```
3. GitHub 저장소의 **Actions** 탭 → **`CLICKER iOS Build & Simulator Verification`** 워크플로우([`.github/workflows/ios-build.yml`](../.github/workflows/ios-build.yml))가 자동 실행됩니다:
   - `flutter analyze` & `flutter test` (55/55)
   - macOS Clang C++17 오디오 엔진 빌드 & QA 7/7
   - `cd ios && pod install --repo-update` (`clicker_audio_engine` Pod 링크 검증)
   - iPhone 시뮬레이터 빌드 → 부팅 → 설치 → 실행 5초 유지 & 크래시 로그(`DiagnosticReports`) 0건 검증
   - 미서명 Release `.ipa` 패키징 및 아티팩트 **`CLICKER-iOS-v2.2.0-unsigned-ipa`** 업로드
4. 완료 후 Actions 결과 하단 **Artifacts**에서 `CLICKER-v2.2.0-unsigned.ipa`를 다운로드합니다.
   - *(실기기 iPhone 설치 시 AltStore / Sideloadly / Xcode로 Apple ID 서명 후 설치)*

---

## 3. 방법 B — Mac(Xcode)에서 직접 빌드 및 iPhone 실기기 설치

Mac으로 이 폴더(`clicker`)를 복사하거나 `git clone`한 뒤 아래 명령을 순서대로 실행합니다:

```bash
# 1. Flutter 패키지 및 iOS CocoaPods 설치 (로컬 C++ CoreAudio 엔진 자동 링크)
flutter pub get
cd ios && pod install --repo-update && cd ..

# 2. iPhone 시뮬레이터에서 바로 실행 및 테스트
open -a Simulator
flutter run

# 3. 실제 iPhone에 서명하여 설치 (Xcode 열기)
open ios/Runner.xcworkspace
```

**Xcode 설정 체크 (실기기 설치 시)**:
1. 좌측 프로젝트 탐색기에서 **`Runner`** → **`Signing & Capabilities`** 선택
2. **`Team`** 항목에서 본인의 Apple ID(무료 개인 팀 가능) 선택
3. 필요 시 **`Bundle Identifier`**(`com.clicker.clicker`)가 중복될 경우 고유 값(예: `com.yourname.clicker`)으로 변경
4. 상단 기기 목록에서 연결된 iPhone 선택 후 **`▶ Run (Cmd+R)`** 클릭

---

## 4. 사전 점검된 iOS 잠재 이슈 및 예방 조치 리포트

| 항목 | 잠재적 버그/에러 원인 | 사전 적용한 예방 조치 |
| --- | --- | --- |
| **UIScene `window == nil`** | 최신 Flutter 3.x iOS 템플릿은 `FlutterImplicitEngineDelegate`를 사용해 기존 `window?.rootViewController` 방식이 실패함 | `didInitializeImplicitFlutterEngine` 내 `engineBridge.pluginRegistry.registrar(forPlugin:)`로 `MethodChannel` 안전 등록 |
| **Release 빌드 FFI 심벌 제거** | Xcode Dead Code Stripping으로 `DynamicLibrary.process()`가 `clicker_engine_*` 심벌을 못 찾는 문제 | `clicker_audio_engine.podspec`의 `OTHER_LDFLAGS`에 25개 C ABI 심벌 `-Wl,-u,_<symbol>` 강제 링크 적용 |
| **아이폰 측면 무음 스위치 무음** | `engine.start()`가 `startService()`보다 먼저 호출되어 `.playback` 세션 설정 전 CoreAudio가 열리는 타이밍 이슈 | `AppDelegate.swift` 초기화 시점에 `AVAudioSession.setCategory(.playback)` + `48000Hz` 사전 설정 |
| **iOS 오프라인 백엔드 폴백** | 기존 `audio_engine_adapter.dart`가 `!Platform.isAndroid`를 오프라인으로 판정해 iOS에서 소리가 안 날 뻔함 | `!(Platform.isAndroid || Platform.isIOS)`로 수정하여 iOS 실시간 CoreAudio 활성화 |
| **AppIcon 알파 채널 리젝** | PNG에 투명 알파 채널이 있으면 Xcode/App Store 검증 실패 | 시안 E 아이콘을 불투명 RGB(`#07080A` 합성)로 19종 전 해상도 생성 |
| **노치·다이내믹 아일랜드 오버플로우** | iPhone SE(667pt) 및 iPhone 15(SafeArea top 59pt, bottom 34pt)에서 공연모드 1페이지 잘림 우려 | `test/ios_platform_verification_test.dart`에서 3기종 SafeArea 전수 검증 통과(오버플로우 0건) |
