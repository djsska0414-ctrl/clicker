import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';

import '../data/models/clicker_models.dart';
import '../data/repositories/clicker_repository.dart';
import '../data/repositories/persistent_clicker_repository.dart';
import '../domain/tap_tempo_calculator.dart';
import 'audio_asset_loader.dart';
import 'audio_engine_adapter.dart';
import 'background_playback_bridge.dart';

class PlayerController extends ChangeNotifier {
  PlayerController(
    this.repository, {
    AudioEngineAdapter? engine,
    Clock? clock,
    BackgroundPlaybackBridge? backgroundBridge,
    bool initialPerformanceMode = false,
  }) : performanceMode = initialPerformanceMode,
       _ownsEngine = engine == null,
       _backgroundBridge =
           backgroundBridge ?? MethodChannelBackgroundPlaybackBridge(),
       tempo = TapTempoCalculator(clock: clock) {
    if (repository case PersistentClickerRepository repo) {
      _freePreset = repo.freePreset ?? _freePreset;
    }
    _connect(engine ?? _newEngine());
    _backgroundBridge.setOnStopRequested(stop);
    refresh();
  }

  final ClickerRepository repository;
  final TapTempoCalculator tempo;
  final bool _ownsEngine;
  final BackgroundPlaybackBridge _backgroundBridge;
  bool _serviceActive = false;
  bool? _wakeLock;
  late AudioEngineAdapter engine;
  StreamSubscription<BeatEventData>? _subscription;

  bool performanceMode;
  Preset? _stagePreset;
  Preset _freePreset = Preset(
    id: 'free',
    setlistId: '',
    title: '기본 모드',
    bpm: 112.0,
    numerator: 4,
    denominator: 4,
    key: 'C',
    countInBars: 1,
    padEnabled: false,
    padVolume: 0.85,
    padSustainBeats: 0,
  );
  Preset? get current => performanceMode ? _stagePreset : _freePreset;

  Future<void>? _assetsReady;
  bool _disposed = false;
  String? _sound;
  String? _voicePack;
  BeatEventData? beat;
  bool locked = false;
  bool loading = false;
  bool flashing = false;
  bool tapping = false;
  String? warning;
  Timer? _pulse;
  Timer? _tapPulse;
  int _generation = 0;
  late int _buffer;

  AppSettings get settings => repository.settings ?? const AppSettings();
  bool get playing => engine.isPlaying;
  List<Preset> get songs => !performanceMode || _stagePreset == null
      ? const []
      : repository.presetsFor(_stagePreset!.setlistId);
  int get index => songs.indexWhere((p) => p.id == current?.id);
  bool get padOn => playing ? engine.isPadActive : (current?.padEnabled ?? false);

  AudioEngineAdapter _newEngine() =>
      Platform.environment.containsKey('FLUTTER_TEST')
          ? SimulatedAudioEngineAdapter()
          : AudioEngineAdapter.create(framesPerBurst: settings.bufferSize);

  void _connect(AudioEngineAdapter next) {
    engine = next;
    _assetsReady = null;
    _sound = _voicePack = null;
    _buffer = settings.bufferSize;
    _subscription = next.beatEvents.listen((event) {
      if (!playing || !identical(engine, next)) return;
      beat = event;
      flashing = settings.visualFlash;
      _pulse?.cancel();
      if (flashing) {
        _pulse = Timer(const Duration(milliseconds: 75), () {
          flashing = false;
          notifyListeners();
        });
      }
      notifyListeners();
    }, onError: (Object error) {
      warning = '오디오 출력을 확인해 주세요.';
      stop();
    });
  }

  Preset _withDefaults(Preset preset) {
    final defaults = settings;
    if (preset.sound == defaults.defaultSound &&
        preset.voicePack == defaults.defaultVoicePack) {
      return preset;
    }
    return preset.copyWith(
      sound: defaults.defaultSound,
      voicePack: defaults.defaultVoicePack,
    );
  }

  void setPerformanceMode(bool enabled) {
    if (locked || performanceMode == enabled) return;
    final previous = current;
    performanceMode = enabled;
    _stagePreset = null;
    _refresh(previous);
  }

  void refresh([Preset? selected]) => _refresh(current, selected);

  void _refresh(Preset? previous, [Preset? selected]) {
    final wakeLock = settings.wakeLock;
    if (_wakeLock != wakeLock) {
      _wakeLock = wakeLock;
      unawaited(_backgroundBridge.setKeepScreenOn(wakeLock));
    }

    if (performanceMode) {
      final id = selected?.id ?? _stagePreset?.id;
      _stagePreset = (id == null ? null : repository.getPreset(id)) ??
          repository.setlists
              .expand((s) => repository.presetsFor(s.id))
              .firstOrNull;
    } else {
      _freePreset = _withDefaults(_freePreset);
    }
    final song = current;
    final rebuildEngine = _ownsEngine && _buffer != settings.bufferSize;
    if (!rebuildEngine && identical(song, previous) && (playing || loading)) {
      notifyListeners();
      return;
    }

    // 곡 전환 중에는 오디오 엔진만 초기화하고 재생 서비스는 유지한다.
    final resume = playing || loading || _serviceActive;
    _resetPlayback();
    if (rebuildEngine) {
      unawaited(_subscription?.cancel());
      engine.dispose();
      _connect(_newEngine());
    }
    warning = null;
    tempo.reset();
    if (resume && song != null) {
      unawaited(_start(song));
      return;
    }
    if (song != null) {
      engine.applyPreset(song);
      unawaited(_prepareAssets(song));
    }
    _stopService();
    notifyListeners();
  }

  void move(int delta) {
    final list = songs;
    final to = index + delta;
    if (locked || to < 0 || to >= list.length) return;
    refresh(list[to]);
  }

  void toggleLock() {
    locked = !locked;
    tempo.reset();
    notifyListeners();
  }

  void _save(Preset value) {
    final previous = current;
    if (performanceMode) {
      repository.savePreset(value);
      _stagePreset = value;
    } else {
      if (repository case PersistentClickerRepository repo) {
        repo.saveFreePreset(value);
      }
      _freePreset = _withDefaults(value);
    }
    if (previous?.sound != current?.sound ||
        previous?.voicePack != current?.voicePack) {
      _refresh(previous);
      return;
    }
    if (playing &&
        (previous?.bpm != value.bpm || previous?.title != value.title)) {
      _syncService(value);
    }
    notifyListeners();
  }

  Preset saveFreeModeToSetlist({
    required String setlistId,
    required String title,
    String? overwritePresetId,
  }) {
    if (repository.getSetlist(setlistId) == null || title.trim().isEmpty) {
      throw const FormatException('셋리스트와 곡 이름을 확인해 주세요.');
    }
    final original = overwritePresetId == null
        ? null
        : repository.getPreset(overwritePresetId);
    if (overwritePresetId != null && original?.setlistId != setlistId) {
      throw const FormatException('선택한 셋리스트에 덮어쓸 곡이 없습니다.');
    }
    final now = DateTime.now();
    var id = original?.id ?? 'song-${now.microsecondsSinceEpoch}';
    if (original == null) {
      var suffix = 0;
      while (repository.getPreset(id) != null) {
        id = 'song-${now.microsecondsSinceEpoch}-${++suffix}';
      }
    }
    final saved = _withDefaults(_freePreset).copyWith(
      id: id,
      setlistId: setlistId,
      title: title.trim(),
      sortOrder: original?.sortOrder ??
          (repository.presetsFor(setlistId).lastOrNull?.sortOrder ?? -1) + 1,
      createdAt: original?.createdAt ?? now.millisecondsSinceEpoch,
      updatedAt: now.millisecondsSinceEpoch,
    );
    repository.savePreset(saved);
    if (performanceMode &&
        (_stagePreset == null || _stagePreset!.id == saved.id)) {
      refresh(saved);
    } else {
      notifyListeners();
    }
    return saved;
  }

  void adjustBpmByDial(int delta) {
    final song = current;
    if (song != null) changeBpm((song.bpm.round() + delta).toDouble());
  }

  void changeBpm(double bpm) {
    final song = current;
    if (locked || song == null) return;
    final value = TapTempoCalculator.normalizeBpm(bpm);
    engine.setBpm(value);
    _save(song.copyWith(bpm: value));
  }

  void tap() {
    if (locked || current == null) return;
    final value = tempo.tap();
    tapping = true;
    _tapPulse?.cancel();
    _tapPulse = Timer(const Duration(milliseconds: 130), () {
      tapping = false;
      notifyListeners();
    });
    if (value == null) {
      notifyListeners();
    } else {
      changeBpm(value);
    }
  }

  void togglePad() {
    final song = current;
    if (locked || song == null || song.hasIntro) return;
    final active = !padOn;
    engine.togglePad(active);
    _save(song.copyWith(padEnabled: active));
  }

  void setKeyRoot(String key) {
    final song = current;
    final keyIndex = keys.indexOf(key);
    if (locked || song == null || keyIndex < 0 || key == song.key) return;
    engine.setPadConfig(
      keyIndex: keyIndex,
      enabled: song.padEnabled,
      mode: song.padSustainMode,
    );
    _save(song.copyWith(key: key));
  }

  void _setVolumes(Preset song) {
    engine.setVolumes(
      click: song.clickVolume,
      subdivision: song.subdivisionVolume,
      pad: song.padVolume,
      voice: song.voiceVolume,
      intro: song.introVolume,
    );
  }

  void setPadVolume(double volume) {
    final song = current;
    if (locked || song == null) return;
    final next = song.copyWith(padVolume: volume.clamp(0.0, 1.0).toDouble());
    _setVolumes(next);
    _save(next);
  }

  void setPadSustainBeats(int beats) {
    final song = current;
    if (locked || song == null) return;
    final next = song.copyWith(padSustainBeats: beats.clamp(-1, 32).toInt());
    engine.setPadSustainBeats(next.padSustainBeats);
    _save(next);
  }

  void toggleCountIn() {
    final song = current;
    if (locked || song == null) return;
    final bars = song.countInBars == 0 ? 1 : 0;
    engine.setCountInConfig(bars, withClick: song.countInWithClick);
    _save(song.copyWith(countInBars: bars));
  }

  void cycleBeatAccent(int beatIndex) {
    final song = current;
    if (locked || song == null || beatIndex < 0 || beatIndex >= song.numerator) {
      return;
    }
    final accents = song.accents.toList();
    accents[beatIndex] = (accents[beatIndex] + 1) % 4;
    engine.setTimeSignature(song.numerator, song.denominator, accents);
    _save(song.copyWith(accents: accents));
  }

  void setMeter(Preset next) {
    if (locked || current?.id != next.id) return;
    engine.setTimeSignature(next.numerator, next.denominator, next.accents);
    engine.setSubdivision(next.subdivisionType);
    _setVolumes(next);
    _save(next);
  }

  void _syncService(Preset song) {
    if (_serviceActive) {
      unawaited(_backgroundBridge.updateService(title: song.title, bpm: song.bpm));
    } else {
      _serviceActive = true;
      unawaited(_backgroundBridge.startService(title: song.title, bpm: song.bpm));
    }
  }

  void _stopService() {
    if (!_serviceActive) return;
    _serviceActive = false;
    unawaited(_backgroundBridge.stopService());
  }

  Future<void>? _prepareAssets(Preset song) {
    final target = engine;
    if (target is SimulatedAudioEngineAdapter) return null;
    final previous = _assetsReady;
    final clicks = _sound != song.sound;
    final voices = _voicePack != song.voicePack;
    if (!clicks && !voices) return previous;
    _sound = song.sound;
    _voicePack = song.voicePack;
    bool active() => !_disposed && identical(engine, target) && !target.isPlaying;

    // 이전 요청이 바뀐 음색을 덮어쓰지 않도록 같은 엔진의 교체 작업은 순서대로 처리한다.
    Future<void> load() async {
      if (previous != null) await previous;
      if (!active()) return;
      await Future.wait([
        if (previous == null)
          AudioAssetLoader.loadAllPads(target, isCurrent: active),
        if (clicks)
          AudioAssetLoader.loadClickSound(target, song.sound, isCurrent: active),
        if (voices)
          AudioAssetLoader.loadVoicePack(target, song.voicePack, isCurrent: active),
      ]);
    }

    return _assetsReady = load();
  }

  Future<void> togglePlay() async {
    if (playing || loading) {
      stop();
      return;
    }
    if (!performanceMode) _freePreset = _withDefaults(_freePreset);
    final song = current;
    if (song != null) await _start(song);
  }

  Future<void> _start(Preset song) async {
    final request = ++_generation;
    warning = null;
    try {
      engine.clearIntro();
      engine.applyPreset(song);
      final ready = _prepareAssets(song);
      final asset = song.hasIntro
          ? repository.getIntroAsset(song.introAssetId!)
          : null;
      if (ready != null || asset != null) {
        loading = true;
        notifyListeners();
        if (ready != null) await ready;
        if (request != _generation) return;
      }
      if (asset != null) {
        try {
          await engine.loadIntro(asset, song);
        } on Exception {
          if (request != _generation) return;
          warning = '인트로를 읽을 수 없어 대체 오프닝으로 재생합니다.';
        }
      }
      if (request != _generation) return;
      engine.start();
      _syncService(current ?? song);
    } on StateError {
      if (request != _generation) return;
      _stopService();
      warning = '오디오 장치를 시작할 수 없습니다.';
    } finally {
      if (request == _generation) {
        loading = false;
        notifyListeners();
      }
    }
  }

  void _resetPlayback() {
    _generation++;
    _pulse?.cancel();
    engine.stop();
    engine.clearIntro();
    loading = flashing = false;
    beat = null;
  }

  void stop() {
    _stopService();
    _resetPlayback();
    notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    _generation++;
    _pulse?.cancel();
    _tapPulse?.cancel();
    unawaited(_subscription?.cancel());
    unawaited(_backgroundBridge.stopService());
    _backgroundBridge.dispose();
    engine.stop();
    if (_ownsEngine) engine.dispose();
    super.dispose();
  }
}
