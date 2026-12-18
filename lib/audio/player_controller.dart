import 'dart:async';
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';

import '../data/models/clicker_models.dart';
import '../data/repositories/clicker_repository.dart';
import '../domain/tap_tempo_calculator.dart';
import 'audio_engine_adapter.dart';
import 'background_playback_bridge.dart';

class PlayerController extends ChangeNotifier {
  PlayerController(
    this.repository, {
    AudioEngineAdapter? engine,
    Clock? clock,
    BackgroundPlaybackBridge? backgroundBridge,
  }) : _ownsEngine = engine == null,
       _backgroundBridge =
           backgroundBridge ?? MethodChannelBackgroundPlaybackBridge(),
       tempo = TapTempoCalculator(clock: clock) {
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
  Preset? current;
  BeatEventData? beat;
  bool locked = false;
  bool loading = false;
  bool flashing = false;
  bool tapping = false;
  String? warning;
  Timer? _pulse;
  Timer? _tapPulse;
  int _generation=0;
  late int _buffer;
  AppSettings get settings=>repository.settings ?? const AppSettings();
  bool get playing=>engine.isPlaying;
  List<Preset> get songs => current==null ? [] : repository.presetsFor(current!.setlistId);
  int get index=>songs.indexWhere((p)=>p.id==current?.id);
  bool get padOn => playing ? engine.isPadActive : (current?.padEnabled ?? false);

  AudioEngineAdapter _newEngine() => Platform.environment.containsKey('FLUTTER_TEST')
    ? SimulatedAudioEngineAdapter() : AudioEngineAdapter.create(framesPerBurst:settings.bufferSize);

  void _connect(AudioEngineAdapter next) {
    engine=next;
    _buffer=settings.bufferSize;
    _subscription=next.beatEvents.listen((event) {
      if(!playing || !identical(engine,next)) return;
      beat=event;
      flashing=settings.visualFlash;
      _pulse?.cancel();
      if(flashing) _pulse=Timer(const Duration(milliseconds:75),(){
        flashing=false;
        notifyListeners();
      });
      notifyListeners();
    },onError:(Object error) {
      warning='오디오 출력을 확인해 주세요.';
      stop();
    });
  }

  void refresh([Preset? selected]) {
    final wakeLock = settings.wakeLock;
    if (_wakeLock != wakeLock) {
      _wakeLock = wakeLock;
      unawaited(_backgroundBridge.setKeepScreenOn(wakeLock));
    }

    final id = selected?.id ?? current?.id;
    final song = (id == null ? null : repository.getPreset(id)) ??
        repository.setlists.expand((s) => repository.presetsFor(s.id)).firstOrNull;
    final rebuildEngine = _ownsEngine && _buffer != settings.bufferSize;
    if (!rebuildEngine && identical(song, current) && (playing || loading)) {
      notifyListeners();
      return;
    }

    // 곡 전환 중에는 오디오 엔진만 초기화하고 재생 서비스는 유지한다.
    _resetPlayback();
    if (rebuildEngine) {
      unawaited(_subscription?.cancel());
      engine.dispose();
      _connect(_newEngine());
    }
    current = song;
    warning = null;
    tempo.reset();
    if (_serviceActive && song != null) {
      unawaited(_start(song));
      return;
    }
    _stopService();
    notifyListeners();
  }

  void move(int delta) {
    final list = songs;
    final to=index+delta;
    if (locked || to<0 || to>=list.length) return;
    refresh(list[to]);
  }

  void toggleLock() {
    locked=!locked;
    tempo.reset();
    notifyListeners();
  }

  void _save(Preset value) {
    final previous = current;
    repository.savePreset(value);
    current = value;
    if (playing && (previous?.bpm != value.bpm || previous?.title != value.title)) {
      _syncService(value);
    }
    notifyListeners();
  }

  void changeBpm(double bpm) {
    if(locked || current==null) return;
    final value=TapTempoCalculator.normalizeBpm(bpm);
    engine.setBpm(value);
    _save(current!.copyWith(bpm:value));
  }
  void tap() {
    if(locked || current==null) return;
    final value=tempo.tap();
    tapping=true;
    _tapPulse?.cancel();
    _tapPulse=Timer(const Duration(milliseconds:130),(){
      tapping=false;
      notifyListeners();
    });
    if(value==null) {
      notifyListeners();
    } else {
      changeBpm(value);
    }
  }
  void togglePad() {
    if(locked || current==null || current!.hasIntro) return;
    final active=!padOn;
    engine.togglePad(active);
    _save(current!.copyWith(padEnabled:active));
  }
  void setMeter(Preset next) {
    if(locked || current?.id!=next.id) return;
    engine.setTimeSignature(next.numerator,next.denominator,next.accents);
    engine.setSubdivision(next.subdivisionType);
    engine.setVolumes(click:next.clickVolume,subdivision:next.subdivisionVolume,pad:next.padVolume,
      intro:next.introVolume,voice:next.voicePack=='off'?0:next.voiceVolume);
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

  void _setSound(String sound) {
    if(engine.isSimulated) return;
    final hz=switch(sound){'bell'=>1350.0,'digital'=>970.0,_=>670.0};
    final length=sound=='bell'?4800:1440;
    for(var i=0;i<4;i++){
      final frequency=hz*[.85,1.0,1.35,.68][i];
      final volume=[.5,.75,.95,.45][i];
      final data=Float32List(length);
      for(var n=0;n<length;n++){
        final phase=2*math.pi*frequency*n/48000;
        final tone=switch(sound){
          'bell'=>.7*math.sin(phase)+.3*math.sin(phase*2.4),
          'digital'=>math.sin(phase),
          _=>.65*math.sin(phase)+.35*math.sin(phase*1.68),
        };
        data[n]=tone*volume*math.exp(-7*n/length);
      }
      engine.loadClickPcm(i,data);
    }
  }

  Future<void> togglePlay() async {
    if (playing || loading) {
      stop();
      return;
    }
    final song = current;
    if (song != null) await _start(song);
  }

  Future<void> _start(Preset song) async {
    final request = ++_generation;
    warning = null;
    try {
      engine.clearIntro();
      engine.applyPreset(song);
      _setSound(song.sound);
      final asset = song.hasIntro
          ? repository.getIntroAsset(song.introAssetId!)
          : null;
      if (asset != null) {
        loading = true;
        notifyListeners();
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
