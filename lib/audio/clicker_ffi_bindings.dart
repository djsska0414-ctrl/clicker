import 'dart:ffi';
import 'dart:io' show Platform;

// 필드 순서와 정렬은 네이티브 헤더의 선언을 따른다.
final class ClickerEngineNative extends Opaque {}

typedef ClickerEngineHandle = Pointer<ClickerEngineNative>;

final class ClickerEngineConfigNative extends Struct {
  @Int32()
  external int sampleRate;

  @Int32()
  external int framesPerBurst;

  @Int32()
  external int useOfflineBackend;
}

final class ClickerBeatEventNative extends Struct {
  @Int64()
  external int samplePosition;

  @Int32()
  external int barNumber;

  @Int32()
  external int beatNumber;

  @Int32()
  external int accentLevel;

  @Int32()
  external int isCountIn;
}

final class ClickerIntroAnalysisResultNative extends Struct {
  @Double()
  external double bpm;

  @Double()
  external double firstDownbeatMs;

  @Double()
  external double clickEntryMs;

  @Double()
  external double fadeStartMs;

  @Double()
  external double confidence;
}

abstract final class ClickerStatus {
  static const int ok = 0;
  static const int invalidArgument = -1;
  static const int invalidState = -2;
  static const int queueFull = -3;
  static const int backendError = -4;
  static const int noTempo = -5;
  static const int internalError = -6;
}

typedef _CommandNative = Int32 Function(ClickerEngineHandle);
typedef _Command = int Function(ClickerEngineHandle);
typedef _OptionNative = Int32 Function(ClickerEngineHandle, Int32);
typedef _Option = int Function(ClickerEngineHandle, int);
typedef _ShotNative = Int32 Function(
  ClickerEngineHandle, Int32, Pointer<Float>, Int32,
);
typedef _Shot = int Function(ClickerEngineHandle, int, Pointer<Float>, int);
typedef _Signature = int Function(
  ClickerEngineHandle, int, int, Pointer<Int32>, int,
);
typedef _Volumes = int Function(
  ClickerEngineHandle, double, double, double, double, double,
);
typedef _Intro = int Function(
  ClickerEngineHandle, Pointer<Float>, int, int, double, double, double,
  double, int,
);
typedef _Analyze = int Function(
  Pointer<Float>, int, int, Pointer<ClickerIntroAnalysisResultNative>,
);
typedef _Poll = int Function(
  ClickerEngineHandle, Pointer<ClickerBeatEventNative>, int,
);

/// 재생 도중에 누락된 심벌을 발견하지 않도록 생성 시 전부 확인한다.
final class ClickerFfiBindings {
  factory ClickerFfiBindings.open({String? libraryPath}) =>
      ClickerFfiBindings(openLibrary(libraryPath: libraryPath));

  static DynamicLibrary openLibrary({String? libraryPath}) {
    if (libraryPath != null) return DynamicLibrary.open(libraryPath);
    if (Platform.isWindows) {
      return DynamicLibrary.open('clicker_audio_engine.dll');
    }
    if (Platform.isAndroid || Platform.isLinux) {
      return DynamicLibrary.open('libclicker_audio_engine.so');
    }
    if (Platform.isIOS || Platform.isMacOS) return DynamicLibrary.process();
    throw UnsupportedError('이 운영체제에는 기본 오디오 엔진이 없습니다.');
  }

  ClickerFfiBindings(DynamicLibrary library)
      : create = library.lookupFunction<
            ClickerEngineHandle Function(Pointer<ClickerEngineConfigNative>),
            ClickerEngineHandle Function(Pointer<ClickerEngineConfigNative>)>(
          'clicker_engine_create',
        ),
        destroy = library.lookupFunction<
            Void Function(ClickerEngineHandle),
            void Function(ClickerEngineHandle)>('clicker_engine_destroy'),
        start = library.lookupFunction<_CommandNative, _Command>(
          'clicker_engine_start',
        ),
        stop = library.lookupFunction<_CommandNative, _Command>(
          'clicker_engine_stop',
        ),
        setBpm = library.lookupFunction<
            Int32 Function(ClickerEngineHandle, Double),
            int Function(ClickerEngineHandle, double)>('clicker_engine_set_bpm'),
        setTimeSignature = library.lookupFunction<
            Int32 Function(ClickerEngineHandle, Int32, Int32, Pointer<Int32>,
                Int32), _Signature>('clicker_engine_set_time_signature'),
        setSubdivision = library.lookupFunction<_OptionNative, _Option>(
          'clicker_engine_set_subdivision',
        ),
        setVolumes = library.lookupFunction<
            Int32 Function(ClickerEngineHandle, Float, Float, Float, Float,
                Float), _Volumes>('clicker_engine_set_volumes'),
        setPadConfig = library.lookupFunction<
            Int32 Function(ClickerEngineHandle, Int32, Int32, Int32),
            int Function(ClickerEngineHandle, int, int, int)>(
          'clicker_engine_set_pad_config',
        ),
        setPadSustainBeats = library.lookupFunction<_OptionNative, _Option>(
          'clicker_engine_set_pad_sustain_beats',
        ),
        togglePad = library.lookupFunction<_OptionNative, _Option>(
          'clicker_engine_toggle_pad',
        ),
        setCountInConfig = library.lookupFunction<
            Int32 Function(ClickerEngineHandle, Int32, Int32),
            int Function(ClickerEngineHandle, int, int)>(
          'clicker_engine_set_count_in_config',
        ),
        setCountInSectionCue =
            library.providesSymbol('clicker_engine_set_count_in_section_cue')
                ? library.lookupFunction<_OptionNative, _Option>(
                    'clicker_engine_set_count_in_section_cue',
                  )
                : null,
        loadIntroPcm = library.lookupFunction<
            Int32 Function(ClickerEngineHandle, Pointer<Float>, Int32, Int32,
                Double, Double, Double, Double, Int32), _Intro>(
          'clicker_engine_load_intro_pcm',
        ),
        clearIntro = library.lookupFunction<_CommandNative, _Command>(
          'clicker_engine_clear_intro',
        ),
        previewIntroTransition = library.lookupFunction<_CommandNative, _Command>(
          'clicker_engine_preview_intro_transition',
        ),
        loadClickPcm = library.lookupFunction<_ShotNative, _Shot>(
          'clicker_engine_load_click_pcm',
        ),
        loadPadPcm = library.lookupFunction<_ShotNative, _Shot>(
          'clicker_engine_load_pad_pcm',
        ),
        loadVoicePcm = library.lookupFunction<_ShotNative, _Shot>(
          'clicker_engine_load_voice_pcm',
        ),
        // 섹션 큐가 없는 이전 엔진에서도 기존 클릭과 카운트인은 유지한다.
        loadCuePcm = library.providesSymbol('clicker_engine_load_cue_pcm')
            ? library.lookupFunction<_ShotNative, _Shot>(
                'clicker_engine_load_cue_pcm',
              )
            : null,
        triggerCue = library.providesSymbol('clicker_engine_trigger_cue')
            ? library.lookupFunction<_OptionNative, _Option>(
                'clicker_engine_trigger_cue',
              )
            : null,
        triggerVoice = library.providesSymbol('clicker_engine_trigger_voice')
            ? library.lookupFunction<_OptionNative, _Option>(
                'clicker_engine_trigger_voice',
              )
            : null,
        pollBeatEvents = library.lookupFunction<
            Int32 Function(ClickerEngineHandle, Pointer<ClickerBeatEventNative>,
                Int32), _Poll>('clicker_engine_poll_beat_events'),
        analyzeIntroPcm = library.lookupFunction<
            Int32 Function(Pointer<Float>, Int32, Int32,
                Pointer<ClickerIntroAnalysisResultNative>), _Analyze>(
          'clicker_analyze_intro_pcm',
        ),
        renderOffline = library.lookupFunction<
            Int32 Function(ClickerEngineHandle, Pointer<Float>, Int32),
            int Function(ClickerEngineHandle, Pointer<Float>, int)>(
          'clicker_engine_render_offline',
        );

  final ClickerEngineHandle Function(Pointer<ClickerEngineConfigNative>) create;
  final void Function(ClickerEngineHandle) destroy;
  final _Command start;
  final _Command stop;
  final int Function(ClickerEngineHandle, double) setBpm;
  final _Signature setTimeSignature;
  final _Option setSubdivision;
  final _Volumes setVolumes;
  final int Function(ClickerEngineHandle, int, int, int) setPadConfig;
  final _Option setPadSustainBeats;
  final _Option togglePad;
  final int Function(ClickerEngineHandle, int, int) setCountInConfig;
  final _Option? setCountInSectionCue;
  final _Intro loadIntroPcm;
  final _Command clearIntro;
  final _Command previewIntroTransition;
  final _Shot loadClickPcm;
  final _Shot loadPadPcm;
  final _Shot loadVoicePcm;
  final _Shot? loadCuePcm;
  final _Option? triggerCue;
  final _Option? triggerVoice;
  final _Poll pollBeatEvents;
  final _Analyze analyzeIntroPcm;
  final int Function(ClickerEngineHandle, Pointer<Float>, int) renderOffline;
}
