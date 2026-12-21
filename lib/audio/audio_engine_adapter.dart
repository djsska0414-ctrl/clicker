import 'dart:async';
import 'dart:ffi';
import 'dart:io' show Platform;
import 'dart:math' as math;
import 'dart:typed_data';

import '../data/models/clicker_models.dart';
import 'clicker_ffi_bindings.dart';
import 'wav_audio.dart';

/// 테스트에서는 네이티브 라이브러리를 열지 않고 시뮬레이터를 선택할 수 있다.
AudioEngineAdapter createAudioEngineAdapter({bool preferNative = true}) =>
    preferNative
        ? AudioEngineAdapter.create()
        : SimulatedAudioEngineAdapter();

abstract interface class AudioEngineAdapter {
  /// 라이브러리나 필수 심벌이 없으면 소리 없이 박자를 진행한다.
  factory AudioEngineAdapter.create({
    String? libraryPath,
    int sampleRate = 48000,
    int framesPerBurst = 192,
    bool? useOfflineBackend,
  }) {
    _checkConfig(sampleRate, framesPerBurst);
    try {
      return NativeFfiAudioEngineAdapter(
        libraryPath: libraryPath,
        sampleRate: sampleRate,
        framesPerBurst: framesPerBurst,
        useOfflineBackend: useOfflineBackend,
      );
    } on Object catch (error) {
      if (error is! ArgumentError &&
          error is! UnsupportedError &&
          error is! StateError) {
        rethrow;
      }
      return SimulatedAudioEngineAdapter(sampleRate: sampleRate);
    }
  }

  bool get isSimulated;
  bool get isPlaying;
  bool get isCountingIn;
  bool get isPadActive;
  Stream<BeatEventData> get beatEvents;

  void applyPreset(Preset preset);
  void start([Preset? preset]);
  void stop();
  void setBpm(double bpm);
  void setTimeSignature(int numerator, int denominator, [List<int>? accents]);
  void setSubdivision(SubdivisionType type);
  void setVolumes({
    required double click,
    required double subdivision,
    required double pad,
    required double voice,
    required double intro,
  });
  void setPadConfig({
    required int keyIndex,
    required bool enabled,
    required PadSustainMode mode,
  });
  void setPadSustainBeats(int sustainBeats);
  void togglePad([bool? active]);
  void setCountInConfig(int bars, {bool withClick = true});
  void setCountInSectionCue(int cueIndex);
  Future<void> loadIntro(IntroAsset asset, Preset preset, {WavAudio? audio});
  void loadIntroPcm(
    List<double> stereo, {
    required int sampleRate,
    required double fadeStartMs,
    required double fadeDurationMs,
    required double clickEntryMs,
    double manualOffsetMs = 0,
    FadeCurve fadeCurve = FadeCurve.equalPower,
  });
  void clearIntro();
  void previewIntroTransition();
  void loadClickPcm(int accentLevel, List<double> mono);
  void loadPadPcm(int keyIndex, Float32List monoPcm);
  void loadVoicePcm(int beatNumber, List<double> mono);
  void loadCuePcm(int cueIndex, Float32List monoPcm);
  void triggerCue(int cueIndex);
  void triggerVoice(int beatNumber);
  IntroAnalysisData? analyzeIntroPcm(List<double> mono, int sampleRate);
  void dispose();
}

void _checkConfig(int sampleRate, int framesPerBurst) {
  RangeError.checkValueInInterval(sampleRate, 8000, 192000);
  RangeError.checkValueInInterval(framesPerBurst, 1, 65536);
}

void _checkStatus(int status) {
  if (status == ClickerStatus.ok) return;
  final message = switch (status) {
    ClickerStatus.invalidArgument => '오디오 설정값이 잘못되었습니다.',
    ClickerStatus.invalidState => '현재 재생 상태에서는 실행할 수 없습니다.',
    ClickerStatus.queueFull => '오디오 설정 대기열이 가득 찼습니다.',
    ClickerStatus.backendError => '오디오 출력 장치를 열 수 없습니다.',
    ClickerStatus.noTempo => '인트로에서 박자를 찾지 못했습니다.',
    _ => '오디오 엔진 오류가 발생했습니다. (코드 $status)',
  };
  throw StateError(message);
}

/// 두 엔진에서 공통으로 사용하는 재생 상태와 입력 검증.
abstract base class _Playback implements AudioEngineAdapter {
  _Playback(this.sampleRate) {
    _checkConfig(sampleRate, 1);
  }

  final int sampleRate;
  final _events = StreamController<BeatEventData>.broadcast();
  bool _disposed = false;
  bool _playing = false;
  bool _counting = false;
  bool _padActive = false;
  int _regularBeats = 0;
  Timer? _previewTimer;
  int? _introEntry;
  int _introRequest = 0;
  String? _loadedAssetId;
  double _bpm = 120;
  int _denominator = 4;
  List<int> _accents = Preset.defaultAccents(4);
  int _countInBars = 0;
  int _countInSectionCue = -1;
  bool _padEnabled = false;
  int _padSustainBeats = 0;

  _NativeEngine? get _native;

  @override
  bool get isSimulated => _native == null;
  @override
  bool get isPlaying => _playing;
  @override
  bool get isCountingIn => _counting;
  @override
  bool get isPadActive => _padActive;
  @override
  Stream<BeatEventData> get beatEvents => _events.stream;

  void _checkOpen({bool stopped = false}) {
    if (_disposed) throw StateError('이미 종료한 오디오 엔진입니다.');
    if (stopped && _playing) throw StateError('먼저 재생을 정지해 주세요.');
  }

  @override
  void applyPreset(Preset preset) {
    _checkOpen();
    if (_loadedAssetId != null && _loadedAssetId != preset.introAssetId) {
      clearIntro();
    }
    setBpm(preset.bpm);
    setTimeSignature(preset.numerator, preset.denominator, preset.accents);
    setSubdivision(preset.subdivisionType);
    setVolumes(
      click: preset.clickVolume,
      subdivision: preset.subdivisionVolume,
      pad: preset.padVolume,
      voice: preset.voiceVolume,
      intro: preset.introVolume,
    );
    setPadConfig(
      keyIndex: keys.indexOf(preset.key),
      enabled: preset.padEnabled,
      mode: preset.padSustainMode,
    );
    setPadSustainBeats(preset.padSustainBeats);
    setCountInConfig(preset.countInBars, withClick: preset.countInWithClick);
  }

  @override
  void setBpm(double bpm) {
    _checkOpen();
    if (!(bpm >= 20 && bpm <= 300)) {
      throw ArgumentError('분당 박자 수는 20에서 300 사이여야 합니다.');
    }
    _native?.command((api, handle) => api.setBpm(handle, bpm));
    _bpm = bpm;
  }

  @override
  void setTimeSignature(int numerator, int denominator, [List<int>? accents]) {
    _checkOpen();
    RangeError.checkValueInInterval(numerator, 1, 16);
    final levels = List<int>.unmodifiable(
      accents ?? Preset.defaultAccents(numerator),
    );
    if (!denominators.contains(denominator) ||
        levels.length != numerator ||
        levels.any((level) => level < 0 || level > 3)) {
      throw ArgumentError('박자표와 각 박의 강세를 확인해 주세요.');
    }
    _native?.setMeter(denominator, levels);
    _accents = levels;
    _denominator = denominator;
  }

  @override
  void setSubdivision(SubdivisionType type) {
    _checkOpen();
    _native?.command((api, handle) => api.setSubdivision(handle, type.index));
  }

  @override
  void setVolumes({
    required double click,
    required double subdivision,
    required double pad,
    required double voice,
    required double intro,
  }) {
    _checkOpen();
    if (![click, subdivision, pad, voice, intro].every((v) => v >= 0 && v <= 1)) {
      throw ArgumentError('음량은 0에서 1 사이여야 합니다.');
    }
    _native?.setVolumes(click, subdivision, pad, voice, intro);
  }

  @override
  void setPadConfig({
    required int keyIndex,
    required bool enabled,
    required PadSustainMode mode,
  }) {
    _checkOpen();
    RangeError.checkValueInInterval(keyIndex, 0, 11);
    _native?.command((api, handle) =>
        api.setPadConfig(handle, keyIndex, enabled ? 1 : 0, mode.index));
    if (mode == PadSustainMode.continuous) {
      _padSustainBeats = -1;
    } else if (_padSustainBeats < 0) {
      _padSustainBeats = 0;
    }
    _updatePad(enabled);
  }

  @override
  void setPadSustainBeats(int sustainBeats) {
    _checkOpen();
    RangeError.checkValueInInterval(sustainBeats, -1, 32);
    _native?.command((api, handle) =>
        api.setPadSustainBeats(handle, sustainBeats));
    _padSustainBeats = sustainBeats;
    if (sustainBeats < 0 || sustainBeats >= _regularBeats) {
      _updatePad(_padEnabled);
    }
  }

  void _updatePad(bool enabled) {
    _padEnabled = enabled;
    _padActive = _playing && _introEntry == null && enabled;
  }

  @override
  void togglePad([bool? active]) {
    _checkOpen();
    final enabled = active ?? !(_playing ? _padActive : _padEnabled);
    _native?.command((api, handle) => api.togglePad(handle, enabled ? 1 : 0));
    _updatePad(enabled);
  }

  @override
  void setCountInConfig(int bars, {bool withClick = true}) {
    _checkOpen();
    RangeError.checkValueInInterval(bars, 0, 2);
    _native?.command((api, handle) =>
        api.setCountInConfig(handle, bars, withClick ? 1 : 0));
    _countInBars = bars;
  }

  @override
  void setCountInSectionCue(int cueIndex) {
    _checkOpen();
    RangeError.checkValueInInterval(cueIndex, -1, 15);
    final setCue = _native?.api.setCountInSectionCue;
    if (setCue != null) {
      _native?.command((_, handle) => setCue(handle, cueIndex));
    }
    _countInSectionCue = cueIndex;
  }

  @override
  Future<void> loadIntro(IntroAsset asset, Preset preset, {WavAudio? audio}) async {
    _checkOpen(stopped: true);
    final request = ++_introRequest;
    final wav = audio ?? await WavAudio.read(asset.filePath);
    if (request != _introRequest || _disposed) return;
    final entry = asset.clickEntryMs > 0 ? asset.clickEntryMs : wav.durationMs.toDouble();
    loadIntroPcm(
      wav.stereo,
      sampleRate: wav.sampleRate,
      fadeStartMs: math.max(0.0, entry - preset.introFadeMs),
      fadeDurationMs: preset.introFadeMs.toDouble(),
      clickEntryMs: entry,
      manualOffsetMs: preset.introOffsetMs.toDouble(),
      fadeCurve: preset.fadeCurve,
    );
    _loadedAssetId = asset.id;
  }

  @override
  void loadIntroPcm(
    List<double> stereo, {
    required int sampleRate,
    required double fadeStartMs,
    required double fadeDurationMs,
    required double clickEntryMs,
    double manualOffsetMs = 0,
    FadeCurve fadeCurve = FadeCurve.equalPower,
  }) {
    _checkOpen(stopped: true);
    RangeError.checkValueInInterval(sampleRate, 8000, 384000);
    if (stereo.isEmpty || stereo.length.isOdd ||
        ![fadeStartMs, fadeDurationMs, clickEntryMs, manualOffsetMs.abs()]
            .every((v) => v >= 0 && v <= 86400000)) {
      throw ArgumentError('인트로의 좌우 채널과 재생 시점을 확인해 주세요.');
    }
    _native?.withPcm<void>(stereo, (api, handle, data) {
      _checkStatus(api.loadIntroPcm(
        handle, data, stereo.length ~/ 2, sampleRate, fadeStartMs,
        fadeDurationMs, clickEntryMs, manualOffsetMs,
        fadeCurve == FadeCurve.equalPower ? 1 : 0,
      ));
    });
    _introRequest++;
    _loadedAssetId = null;
    _introEntry = math.max(
      0, ((clickEntryMs + manualOffsetMs) * this.sampleRate / 1000).round(),
    );
  }

  @override
  void clearIntro() {
    _checkOpen(stopped: true);
    _native?.command((api, handle) => api.clearIntro(handle));
    _introRequest++;
    _loadedAssetId = null;
    _introEntry = null;
  }

  @override
  void loadClickPcm(int accentLevel, List<double> mono) {
    _checkOpen(stopped: true);
    RangeError.checkValueInInterval(accentLevel, 0, 3);
    RangeError.checkValueInInterval(mono.length, 1, 10 * sampleRate);
    _native?.withPcm<void>(mono, (api, handle, data) {
      _checkStatus(api.loadClickPcm(handle, accentLevel, data, mono.length));
    });
  }

  @override
  void loadPadPcm(int keyIndex, Float32List monoPcm) {
    _checkOpen(stopped: true);
    RangeError.checkValueInInterval(keyIndex, 0, 11);
    RangeError.checkValueInInterval(monoPcm.length, 1, 0x7fffffff);
    _native?.withPcm<void>(monoPcm, (api, handle, data) {
      _checkStatus(api.loadPadPcm(handle, keyIndex, data, monoPcm.length));
    });
  }

  @override
  void loadVoicePcm(int beatNumber, List<double> mono) {
    _checkOpen(stopped: true);
    RangeError.checkValueInInterval(beatNumber, 1, 16);
    RangeError.checkValueInInterval(mono.length, 1, 10 * sampleRate);
    _native?.withPcm<void>(mono, (api, handle, data) {
      _checkStatus(api.loadVoicePcm(handle, beatNumber, data, mono.length));
    });
  }

  @override
  void loadCuePcm(int cueIndex, Float32List monoPcm) {
    _checkOpen(stopped: true);
    RangeError.checkValueInInterval(cueIndex, 0, 15);
    RangeError.checkValueInInterval(monoPcm.length, 1, 10 * sampleRate);
    final load = _native?.api.loadCuePcm;
    if (load == null) return;
    _native?.withPcm<void>(monoPcm, (_, handle, data) {
      _checkStatus(load(handle, cueIndex, data, monoPcm.length));
    });
  }

  @override
  void triggerCue(int cueIndex) {
    _checkOpen();
    RangeError.checkValueInInterval(cueIndex, 0, 15);
    final trigger = _native?.api.triggerCue;
    if (trigger == null) return;
    _native?.command((_, handle) => trigger(handle, cueIndex));
  }

  @override
  void triggerVoice(int beatNumber) {
    _checkOpen();
    RangeError.checkValueInInterval(beatNumber, 1, 16);
    final trigger = _native?.api.triggerVoice;
    if (trigger == null) return;
    _native?.command((_, handle) => trigger(handle, beatNumber));
  }

  @override
  IntroAnalysisData? analyzeIntroPcm(List<double> mono, int sampleRate) {
    _checkOpen();
    RangeError.checkValueInInterval(sampleRate, 8000, 384000);
    if (mono.length < sampleRate) return null;
    final engine = _native;
    if (engine != null) return engine.analyze(mono, sampleRate);
    final bpm = WavAudio.estimateBpm(
      mono is Float32List ? mono : Float32List.fromList(mono), sampleRate,
    );
    if (bpm == null) return null;
    final period = 60000 / bpm;
    final entry = (mono.length * 1000 / sampleRate / period).floor() * period;
    return IntroAnalysisData(
      bpm: bpm,
      firstDownbeatMs: 0,
      clickEntryMs: entry,
      fadeStartMs: math.max(0.0, entry - period),
    );
  }

  @override
  void start([Preset? preset]) {
    _checkOpen();
    if (_playing) return;
    if (preset != null) applyPreset(preset);
    _begin(preview: false);
  }

  @override
  void previewIntroTransition() {
    _checkOpen();
    if (_introEntry == null) throw StateError('먼저 인트로를 불러와 주세요.');
    if (_playing) stop();
    _begin(preview: true);
  }

  void _begin({required bool preview}) {
    _native?.setClickMuted(_accents.first == 0);
    _native?.command((api, handle) => preview
        ? api.previewIntroTransition(handle)
        : api.start(handle));
    _playing = true;
    _regularBeats = 0;
    _counting = _introEntry == null && _countInBars > 0;
    _padActive = _introEntry == null && _padEnabled;
    try {
      if (preview) _previewTimer = Timer(const Duration(seconds: 5), stop);
      _startEvents(preview);
    } catch (_) {
      stop();
      rethrow;
    }
  }

  void _startEvents(bool preview);
  Timer? _timer;

  void _emit(BeatEventData beat) {
    _counting = beat.isCountIn;
    if (!_counting) {
      // 본곡 첫 박의 시작에는 아직 한 박도 지나지 않았다.
      if (_padSustainBeats >= 0 && _regularBeats >= _padSustainBeats) {
        _padActive = false;
      }
      _regularBeats++;
    }
    _events.add(beat);
  }

  @override
  void stop() {
    if (!_playing) return;
    _timer?.cancel();
    _timer = null;
    _previewTimer?.cancel();
    _previewTimer = null;
    _playing = _counting = _padActive = false;
    _native?.command((api, handle) => api.stop(handle));
  }

  @override
  void dispose() {
    if (_disposed) return;
    try {
      stop();
    } finally {
      _disposed = true;
      _native?.dispose();
      unawaited(_events.close());
    }
  }
}

final class SimulatedAudioEngineAdapter extends _Playback {
  SimulatedAudioEngineAdapter({int sampleRate = 48000}) : super(sampleRate);

  final List<int> triggeredCues = [];
  final List<int> triggeredVoices = [];

  @override
  void triggerCue(int cueIndex) {
    super.triggerCue(cueIndex);
    triggeredCues.add(cueIndex);
  }

  @override
  void triggerVoice(int beatNumber) {
    super.triggerVoice(beatNumber);
    triggeredVoices.add(beatNumber);
  }

  @override
  _NativeEngine? get _native => null;

  @override
  void _startEvents(bool preview) {
    var bar = 1;
    var beat = 1;
    var remaining = _counting ? _countInBars : 0;
    var nextFrame = (_introEntry ?? 0).toDouble();
    final startFrame = preview ? math.max(0, nextFrame.round() - sampleRate * 5 ~/ 2) : 0;
    double beatLength() => sampleRate * 240 / (_bpm * _denominator);
    var period = beatLength();
    var previousFrame = startFrame;
    // 박 간격의 소수부를 유지하고, 이벤트를 내보낼 때만 프레임을 반올림한다.
    void advance(int frame) {
      final updated = beatLength();
      if (period != updated) {
        // 빠르기를 바꿔도 인트로 진입 시점과 현재 박의 진행 비율은 유지한다.
        if (nextFrame > (_introEntry ?? 0)) {
          nextFrame = previousFrame + (nextFrame - previousFrame) * updated / period;
        }
        period = updated;
      }
      previousFrame = frame;
      while (nextFrame.round() <= frame) {
        if (beat > _accents.length) beat = 1;
        if (remaining == 1 && _countInSectionCue >= 0) {
          if (beat == 1) {
            triggeredCues.add(_countInSectionCue);
          } else {
            final voiceNum = _accents.length <= 4
                ? beat
                : (beat - (_accents.length - 4));
            if (voiceNum >= 1 && voiceNum <= 4) triggeredVoices.add(voiceNum);
          }
        }
        _emit(BeatEventData(
          samplePosition: nextFrame.round(),
          barNumber: bar,
          beatNumber: beat,
          accentLevel: _accents[beat - 1],
          isCountIn: remaining > 0,
        ));
        if (++beat > _accents.length) {
          beat = 1;
          bar++;
          if (remaining > 0 && --remaining == 0) bar = 1;
        }
        nextFrame += period;
      }
    }

    advance(startFrame);
    _timer = Timer.periodic(const Duration(milliseconds: 5), (timer) {
      advance(startFrame + timer.tick * sampleRate ~/ 200);
    });
  }
}

final class NativeFfiAudioEngineAdapter extends _Playback {
  NativeFfiAudioEngineAdapter({
    String? libraryPath,
    ClickerFfiBindings? bindings,
    int sampleRate = 48000,
    int framesPerBurst = 192,
    bool? useOfflineBackend,
    this.autoRender = true,
  }) : super(sampleRate) {
    _checkConfig(sampleRate, framesPerBurst);
    _native = _NativeEngine(
      bindings ?? ClickerFfiBindings.open(libraryPath: libraryPath),
      sampleRate,
      framesPerBurst,
      useOfflineBackend ?? !(Platform.isAndroid || Platform.isIOS),
    );
  }

  final bool autoRender;
  @override
  late final _NativeEngine _native;

  int _nextBeatIndex = 0;
  int _framesSinceBeat = 0;

  // 엔진에는 무음 슬롯이 없다. 현재 클릭의 여음을 남긴 뒤 다음 박의 클릭 음량만 바꾼다.
  void _poll(int frames) {
    _framesSinceBeat += frames;
    _native.poll((event) {
      _framesSinceBeat = 0;
      _nextBeatIndex = event.beatNumber % _accents.length;
      final index = event.beatNumber - 1;
      _emit(event.copyWith(accentLevel: index < _accents.length
          ? _accents[index]
          : event.accentLevel + 1));
    });
    final delay = math.min(0.07, 120 / (_bpm * _denominator));
    if (_framesSinceBeat >= sampleRate * delay) {
      if (_nextBeatIndex >= _accents.length) _nextBeatIndex = 0;
      _native.setClickMuted(_accents[_nextBeatIndex] == 0);
    }
  }

  int get _renderBlock => _accents.contains(0)
      ? math.min(_native.burst, sampleRate ~/ 200)
      : _native.burst;

  @override
  void _startEvents(bool preview) {
    _nextBeatIndex = 0;
    _framesSinceBeat = 0;
    // 데스크톱 백엔드에는 장치 콜백이 없으므로 경과 시간만큼 직접 렌더링한다.
    if (_native.offline && !autoRender) return;
    var rendered = 0;
    _timer = Timer.periodic(const Duration(milliseconds: 5), (timer) {
      try {
        if (_native.offline) {
          final target = timer.tick * sampleRate ~/ 200;
          while (rendered < target) {
            final count = math.min(target - rendered, _renderBlock);
            _native.render(count);
            _poll(count);
            rendered += count;
          }
        } else {
          _poll(sampleRate ~/ 200);
        }
      } catch (error, stack) {
        stop();
        _events.addError(error, stack);
      }
    });
  }

  /// 수동 렌더링 시 좌우 교차 배열을 복사하여 반환한다.
  Float32List renderOffline(int frames) {
    _checkOpen();
    if (!_playing || !_native.offline) {
      throw StateError('오프라인 재생을 먼저 시작해 주세요.');
    }
    RangeError.checkValueInInterval(frames, 1, 0x3fffffff);
    final output = Float32List(frames * 2);
    var offset = 0;
    while (offset < frames) {
      final count = math.min(frames - offset, _renderBlock);
      _native.render(count);
      output.setRange(offset * 2, (offset + count) * 2,
          _native.output.asTypedList(count * 2));
      _poll(count);
      offset += count;
    }
    return output;
  }
}

/// 할당과 반환은 반드시 같은 운영체제 런타임에서 수행한다.
abstract final class _Memory {
  static final _library = Platform.isWindows
      ? DynamicLibrary.open('ucrtbase.dll')
      : DynamicLibrary.process();
  static final _malloc = _library.lookupFunction<
      Pointer<Void> Function(Size), Pointer<Void> Function(int)>('malloc');
  static final free = _library.lookupFunction<
      Void Function(Pointer<Void>), void Function(Pointer<Void>)>('free');

  static Pointer<T> allocate<T extends NativeType>(int bytes) {
    RangeError.checkValueInInterval(bytes, 1, 0x7fffffff);
    final block = _malloc(bytes);
    if (block == nullptr) throw StateError('오디오 메모리가 부족합니다.');
    return block.cast<T>();
  }

  static R using<T extends NativeType, R>(
    int bytes,
    R Function(Pointer<T>) use,
  ) {
    final data = allocate<T>(bytes);
    try {
      return use(data);
    } finally {
      free(data.cast<Void>());
    }
  }
}

final class _NativeEngine {
  _NativeEngine(this.api, int rate, this.burst, this.offline) {
    _handle = _Memory.using<ClickerEngineConfigNative, ClickerEngineHandle>(
      sizeOf<ClickerEngineConfigNative>(),
      (config) {
        config.ref
          ..sampleRate = rate
          ..framesPerBurst = burst
          ..useOfflineBackend = offline ? 1 : 0;
        return api.create(config);
      },
    );
    if (_handle == nullptr) throw StateError('오디오 엔진을 생성할 수 없습니다.');
    try {
      _buffer = _Memory.allocate<ClickerBeatEventNative>(
        _capacity * sizeOf<ClickerBeatEventNative>(),
      );
      if (offline) {
        output = _Memory.allocate<Float>(2 * burst * sizeOf<Float>());
      }
    } catch (_) {
      dispose();
      rethrow;
    }
  }

  static const _capacity = 64;
  final ClickerFfiBindings api;
  final int burst;
  final bool offline;
  late final ClickerEngineHandle _handle;
  Pointer<ClickerBeatEventNative> _buffer = nullptr;
  Pointer<Float> output = nullptr;

  void command(int Function(ClickerFfiBindings, ClickerEngineHandle) call) =>
      _checkStatus(call(api, _handle));

  bool _clickMuted = false;
  var _volumes = (0.8, 0.45, 0.5, 0.9, 1.0);

  void setVolumes(double click, double sub, double pad, double voice, double intro) {
    _checkStatus(api.setVolumes(_handle, _clickMuted ? 0 : click, sub, pad, voice, intro));
    _volumes = (click, sub, pad, voice, intro);
  }

  void setClickMuted(bool muted) {
    if (_clickMuted == muted) return;
    final (click, sub, pad, voice, intro) = _volumes;
    _checkStatus(api.setVolumes(_handle, muted ? 0 : click, sub, pad, voice, intro));
    _clickMuted = muted;
  }

  void setMeter(int denominator, List<int> levels) {
    _Memory.using<Int32, void>(levels.length * sizeOf<Int32>(), (data) {
      // 화면의 약·중·강(1~3)을 엔진의 기본 박 슬롯(0~2)에 대응시킨다.
      for (var i = 0; i < levels.length; i++) {
        data[i] = math.max(0, levels[i] - 1);
      }
      _checkStatus(api.setTimeSignature(
        _handle, levels.length, denominator, data, levels.length,
      ));
    });
  }

  R withPcm<R>(
    List<double> samples,
    R Function(ClickerFfiBindings, ClickerEngineHandle, Pointer<Float>) call,
  ) => _Memory.using<Float, R>(samples.length * sizeOf<Float>(), (data) {
    data.asTypedList(samples.length).setAll(0, samples);
    return call(api, _handle, data);
  });

  IntroAnalysisData? analyze(List<double> samples, int rate) =>
      withPcm<IntroAnalysisData?>(samples, (bindings, _, pcm) {
        return _Memory.using<ClickerIntroAnalysisResultNative, IntroAnalysisData?>(
          sizeOf<ClickerIntroAnalysisResultNative>(),
          (out) {
            final result = bindings.analyzeIntroPcm(pcm, samples.length, rate, out);
            if (result == ClickerStatus.noTempo) return null;
            _checkStatus(result);
            final value = out.ref;
            return IntroAnalysisData(
              bpm: value.bpm,
              firstDownbeatMs: value.firstDownbeatMs,
              clickEntryMs: value.clickEntryMs,
              fadeStartMs: value.fadeStartMs,
              confidence: value.confidence,
            );
          },
        );
      });

  void render(int frames) =>
      _checkStatus(api.renderOffline(_handle, output, frames));

  void poll(void Function(BeatEventData) emit) {
    int count;
    do {
      count = api.pollBeatEvents(_handle, _buffer, _capacity);
      if (count < 0) _checkStatus(count);
      for (var i = 0; i < count; i++) {
        final event = _buffer[i];
        emit(BeatEventData(
          samplePosition: event.samplePosition,
          barNumber: event.barNumber,
          beatNumber: event.beatNumber,
          accentLevel: event.accentLevel,
          isCountIn: event.isCountIn != 0,
        ));
      }
    } while (count == _capacity);
  }

  void dispose() {
    api.destroy(_handle);
    _Memory.free(_buffer.cast<Void>());
    _Memory.free(output.cast<Void>());
  }
}
