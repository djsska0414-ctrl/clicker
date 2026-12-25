import 'dart:async';
import 'dart:io';
import 'dart:math' show max;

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
  int? currentSectionIndex;
  int currentSectionBar = 1;
  int? queuedSectionIndex;
  int? _cuedJumpSectionIndex;
  bool repeatCurrentSection = false;
  int? _lastSectionBarNumber;
  int? _cueCountdownBar;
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

  List<PresetSection> get sections => !performanceMode || current == null
      ? const []
      : repository.sectionsFor(current!.id);

  PresetSection? get currentSection {
    final position = currentSectionIndex;
    return position == null ? null : sections.elementAtOrNull(position);
  }

  int? get _requestedSectionIndex =>
      queuedSectionIndex ?? (repeatCurrentSection ? currentSectionIndex : null);

  Preset? get _automaticNextSong {
    if (current?.autoAdvanceNextSong != true) return null;
    final list = songs;
    final position = list.indexWhere((song) => song.id == current?.id);
    return position < 0 ? null : list.elementAtOrNull(position + 1);
  }

  PresetSection? get nextSection {
    final requested = _requestedSectionIndex;
    if (requested != null) return sections.elementAtOrNull(requested);
    final position = currentSectionIndex;
    if (position == null) return null;
    final next = sections.elementAtOrNull(position + 1);
    if (next != null) return next;
    final song = _automaticNextSong;
    return song == null ? null : repository.sectionsFor(song.id).firstOrNull;
  }

  int get remainingBarsInSection {
    final total = currentSection?.barCount ?? 0;
    return total > currentSectionBar ? total - currentSectionBar : 0;
  }

  bool get isQueuedJumpCueBar =>
      queuedSectionIndex != null && _cuedJumpSectionIndex == queuedSectionIndex;

  int get barsUntilSectionTransition {
    final active = currentSection;
    if (active == null) return 0;
    if (queuedSectionIndex != null) {
      return current?.sectionVoiceCue == true && !isQueuedJumpCueBar ? 2 : 1;
    }
    if (repeatCurrentSection) return 1;
    return max(1, active.barCount - currentSectionBar + 1);
  }

  void _focusSection(int? position) {
    currentSectionIndex = position;
    currentSectionBar = 1;
    queuedSectionIndex = null;
    _cuedJumpSectionIndex = null;
    repeatCurrentSection = false;
  }

  void _resetSections() {
    _lastSectionBarNumber = null;
    _cueCountdownBar = null;
    _focusSection(null);
  }

  void tapSectionCard(int index) {
    if (locked || index < 0 || index >= sections.length) return;
    _cuedJumpSectionIndex = null;
    if (!playing) {
      _focusSection(index);
    } else if (index == currentSectionIndex) {
      repeatCurrentSection = !repeatCurrentSection;
      queuedSectionIndex = null;
    } else {
      queuedSectionIndex = queuedSectionIndex == index ? null : index;
      repeatCurrentSection = false;
    }
    notifyListeners();
  }

  void _onSectionDownbeat(int barNumber) {
    if (_lastSectionBarNumber == barNumber) return;
    _cueCountdownBar = null;
    final list = sections;
    if (list.isEmpty) return;

    // 미리 선택한 섹션도 본곡 첫 박에는 1마디에서 시작한다.
    final first = _lastSectionBarNumber == null;
    _lastSectionBarNumber = barNumber;
    final position = currentSectionIndex;
    final queued = queuedSectionIndex;
    if (queued != null && queued < list.length) {
      // 예약한 섹션을 한 마디 동안 안내한 뒤 다음 첫 박에 이동한다.
      if (current!.sectionVoiceCue && !isQueuedJumpCueBar) {
        if (position != null &&
            position < list.length &&
            currentSectionBar < list[position].barCount) {
          currentSectionBar++;
        }
        _cuedJumpSectionIndex = queued;
        _triggerSectionCue(list[queued]);
        _cueCountdownBar = barNumber;
        return;
      }
      _focusSection(queued);
    } else if (position == null || position >= list.length) {
      _focusSection(0);
    } else if (first || repeatCurrentSection) {
      _focusSection(position);
    } else if (currentSectionBar < list[position].barCount) {
      currentSectionBar++;
    } else if (position + 1 < list.length) {
      _focusSection(position + 1);
    } else {
      if (_automaticNextSong != null) {
        move(1, automatic: true);
      } else {
        stop();
      }
      return;
    }

    // 점프한 섹션이 한 마디여도 이 박에서는 다음 목적지만 한 번 안내한다.
    final activeIndex = currentSectionIndex!;
    if (currentSectionBar == list[activeIndex].barCount &&
        current!.sectionVoiceCue) {
      final target = list.elementAtOrNull(
        _requestedSectionIndex ?? activeIndex + 1,
      );
      if (target != null) {
        _triggerSectionCue(target);
      } else if (_automaticNextSong != null) {
        _triggerCueSlot(nextSongCueIndex);
      } else {
        return;
      }
      _cueCountdownBar = barNumber;
    }
  }

  int _countInCueSlotFor(Preset song) {
    if (!performanceMode ||
        sections.isEmpty ||
        !song.sectionVoiceCue ||
        song.countInBars <= 0) {
      return -1;
    }
    final startIndex = queuedSectionIndex ?? currentSectionIndex ?? 0;
    final index =
        (startIndex < 0 || startIndex >= sections.length) ? 0 : startIndex;
    return sectionCueIndexFor(sections[index].label);
  }

  void _triggerSectionCue(PresetSection target) {
    _triggerCueSlot(sectionCueIndexFor(target.label));
  }

  void _triggerCueSlot(int slot) {
    try {
      engine.triggerCue(slot);
    } on StateError {
      warning = '섹션 보이스 큐를 재생할 수 없습니다.';
    }
  }

  void _triggerVoiceCountdown(int remaining) {
    try {
      engine.triggerVoice(remaining);
    } on StateError {
      warning = '카운트다운 보이스를 재생할 수 없습니다.';
    }
  }

  AudioEngineAdapter _newEngine() =>
      Platform.environment.containsKey('FLUTTER_TEST')
          ? SimulatedAudioEngineAdapter()
          : AudioEngineAdapter.create(framesPerBurst: settings.bufferSize);

  void _connect(AudioEngineAdapter next) {
    engine = next;
    _assetsReady = null;
    _sound = _voicePack = null;
    _buffer = settings.bufferSize;
  }

  void _listenForBeats(int request) {
    // 같은 엔진으로 다음 곡을 시작해도 이전 곡의 대기 중인 박은 전달하지 않는다.
    unawaited(_subscription?.cancel());
    _subscription = engine.beatEvents.listen((event) {
      if (!playing || request != _generation) return;
      if (performanceMode && !event.isCountIn) {
        if (event.beatNumber == 1) {
          _onSectionDownbeat(event.barNumber);
          if (request != _generation) return;
        } else if (event.beatNumber >= 2 &&
            _cueCountdownBar == event.barNumber) {
          final song = current;
          if (song != null && song.sectionVoiceCue) {
            final voiceNum = song.numerator <= 4
                ? event.beatNumber
                : (event.beatNumber - (song.numerator - 4));
            if (voiceNum >= 1 && voiceNum <= 4) {
              _triggerVoiceCountdown(voiceNum);
            }
          }
        }
      }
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
      if (request != _generation) return;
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
      engine.setCountInSectionCue(_countInCueSlotFor(song));
      unawaited(_prepareAssets(song));
    }
    _stopService();
    notifyListeners();
  }

  void move(int delta, {bool automatic = false}) {
    final list = songs;
    final to = index + delta;
    if ((locked && !automatic) || to < 0 || to >= list.length) return;
    refresh(list[to]);
  }

  void saveSections(
    String presetId,
    List<PresetSection> nextSections, {
    bool? sectionVoiceCue,
    bool? autoAdvanceNextSong,
  }) {
    final preset = repository.getPreset(presetId);
    if (preset == null) return;
    final selected = performanceMode && current?.id == presetId;
    final activeId = selected ? currentSection?.id : null;
    final queued = queuedSectionIndex;
    final queuedId = selected && queued != null
        ? sections.elementAtOrNull(queued)?.id
        : null;
    final updated = preset.copyWith(
      sectionVoiceCue: sectionVoiceCue,
      autoAdvanceNextSong: autoAdvanceNextSong,
      updatedAt: DateTime.now().millisecondsSinceEpoch,
    );
    repository.replaceSections(updated, nextSections);
    if (selected) {
      _stagePreset = updated;
      // 순서가 바뀌어도 같은 섹션을 재생하고 예약한 섹션을 유지한다.
      final position = nextSections.indexWhere((s) => s.id == activeId);
      if (position < 0) {
        _resetSections();
      } else {
        currentSectionIndex = position;
        final count = nextSections[position].barCount;
        if (currentSectionBar > count) currentSectionBar = count;
        final target = nextSections.indexWhere((s) => s.id == queuedId);
        final wasCued = isQueuedJumpCueBar;
        queuedSectionIndex = target < 0 ? null : target;
        _cuedJumpSectionIndex = wasCued ? queuedSectionIndex : null;
      }
    }
    notifyListeners();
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
    if (locked || song == null) return;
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
        if (voices) ...[
          AudioAssetLoader.loadVoicePack(
            target,
            song.voicePack,
            isCurrent: active,
          ),
          AudioAssetLoader.loadSectionCues(
            target,
            song.voicePack,
            isCurrent: active,
          ),
        ],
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
      engine.setCountInSectionCue(_countInCueSlotFor(song));
      final ready = _prepareAssets(song);
      if (ready != null) {
        loading = true;
        notifyListeners();
        await ready;
      }
      if (request != _generation) return;
      _listenForBeats(request);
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
    _resetSections();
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
