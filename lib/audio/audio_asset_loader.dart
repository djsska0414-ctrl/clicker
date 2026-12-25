import 'dart:typed_data';

import 'package:flutter/services.dart' show rootBundle;

import '../data/models/model_values.dart';
import 'audio_engine_adapter.dart';
import 'wav_audio.dart';

abstract final class AudioAssetLoader {
  // 기존 세분박 슬롯에도 강박 음원을 넣어 별도의 고음 클릭이 섞이지 않게 한다.
  static const _clickSlots = ['weak', 'medium', 'strong', 'strong'];

  static Future<void> loadClickSound(
    AudioEngineAdapter engine,
    String soundId, {
    bool Function()? isCurrent,
  }) async {
    final id = normalizeSound(soundId);
    final sound = sounds.containsKey(id) ? id : 'woodblock';
    for (final (slot, suffix) in _clickSlots.indexed) {
      if (isCurrent != null && !isCurrent()) return;
      await _load(
        'clicks/${sound}_$suffix.wav',
        (pcm) => engine.loadClickPcm(slot, pcm),
        isCurrent,
      );
    }
  }

  static Future<void> loadAllPads(
    AudioEngineAdapter engine, {
    bool Function()? isCurrent,
  }) async {
    for (var key = 0; key < keys.length; key++) {
      if (isCurrent != null && !isCurrent()) return;
      await _load(
        'pads/pad_$key.wav',
        (pcm) => engine.loadPadPcm(key, pcm),
        isCurrent,
      );
    }
  }

  static Future<void> loadVoicePack(
    AudioEngineAdapter engine,
    String voicePackId, {
    bool Function()? isCurrent,
  }) async {
    final pack = normalizeVoicePack(voicePackId);
    for (var beat = 1; beat <= 16; beat++) {
      if (isCurrent != null && !isCurrent()) return;
      await _load(
        'voice_$pack/$beat.wav',
        (pcm) => engine.loadVoicePcm(beat, pcm),
        isCurrent,
      );
    }
  }

  static Future<void> loadSectionCues(
    AudioEngineAdapter engine,
    String voicePackId, {
    bool Function()? isCurrent,
  }) async {
    final pack = normalizeVoicePack(voicePackId);
    for (final (index, type) in sectionTypes.indexed) {
      if (isCurrent != null && !isCurrent()) return;
      await _load(
        'section_$pack/${type.cueFile}.wav',
        (pcm) => engine.loadCuePcm(index, pcm),
        isCurrent,
      );
    }
    if (isCurrent != null && !isCurrent()) return;
    await _load(
      'section_$pack/$readyCueFile.wav',
      (pcm) => engine.loadCuePcm(readyCueIndex, pcm),
      isCurrent,
    );
    if (isCurrent != null && !isCurrent()) return;
    await _load(
      'section_$pack/$nextSongCueFile.wav',
      (pcm) => engine.loadCuePcm(nextSongCueIndex, pcm),
      isCurrent,
    );
  }

  static Future<void> _load(
    String path,
    void Function(Float32List) upload,
    bool Function()? isCurrent,
  ) async {
    try {
      final data = await rootBundle.load('assets/audio/$path');
      if (isCurrent != null && !isCurrent()) return;
      upload(WavAudio.decode(Uint8List.sublistView(data)).mono);
    } on Object {
      // 테스트 번들이 없거나 한 파일이 손상돼도 나머지 음원은 계속 불러온다.
    }
  }
}
