import 'dart:convert';
import 'dart:io';

import 'package:clicker/data/models.dart';
import 'package:clicker/data/repositories/persistent_clicker_repository.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  late Directory dir;
  PersistentClickerRepository open() => PersistentClickerRepository(dir);

  setUp(() {
    dir = Directory.systemTemp.createTempSync('clicker_test_');
  });

  tearDown(() {
    dir.deleteSync(recursive: true);
  });

  const list = Setlist(
    id: 'list',
    name: '여름 공연',
    sortOrder: 2,
    createdAt: 10,
    updatedAt: 20,
  );
  const intro = IntroAsset(
    id: 'intro',
    filePath: '음원/여름.wav',
    durationMs: 5400,
    sampleRate: 44100,
    channels: 2,
    detectedBpm: 97.5,
    firstDownbeatMs: 125.5,
    clickEntryMs: 2000,
    fadeStartMs: 4700,
    createdAt: 30,
  );
  final song = Preset(
    id: 'song',
    setlistId: list.id,
    title: '여름',
    bpm: 97.5,
    numerator: 3,
    denominator: 8,
    accents: const [3, 0, 2],
    subdivision: 'triplet',
    subdivisionVolume: .32,
    sound: 'beep',
    clickVolume: .71,
    introAssetId: intro.id,
    introFadeMs: 700,
    introOffsetMs: -85,
    equalPower: false,
    key: 'F♯',
    padEnabled: true,
    padSustainBeats: 8,
    padVolume: .64,
    countInBars: 2,
    voicePack: 'en_female',
    countInWithClick: false,
    voiceVolume: .8,
    introVolume: .67,
    createdAt: 40,
    updatedAt: 50,
  );
  final section = PresetSection(
    id: 'section',
    presetId: 'song',
    name: '후렴',
    sortOrder: 1,
    bars: 8,
    bpm: 104.5,
    numerator: 6,
    denominator: 8,
    subdivision: 'eighth',
  );
  const settings = AppSettings(
    defaultSound: 'cowbell',
    defaultVoicePack: 'en_female',
    visualFlash: false,
    wakeLock: false,
    bufferSize: 128,
    bluetoothWarning: false,
  );
  final free = song.copyWith(
    id: 'free',
    setlistId: '',
    title: '기본 모드',
    bpm: 138.5,
    sound: settings.defaultSound,
    clearIntroAssetId: true,
    padSustainBeats: -1,
  );

  test('처음 열면 샘플 셋리스트와 프리셋이 없다', () {
    final repo = open();
    expect(repo.setlists, isEmpty);
    expect(repo.getPreset('첫곡'), isNull);
    expect(repo.introAssets, isEmpty);
    expect(repo.settings, isNull);
    expect(repo.freePreset, isNull);
  });

  test('손상된 JSON을 백업하고 빈 상태에서 다시 저장할 수 있다', () {
    final file = File.fromUri(dir.uri.resolve('clicker_store.json'));
    const broken = '{"setlists":[';
    file.writeAsStringSync(broken);

    final repo = open();
    expect(repo.setlists, isEmpty);
    expect(repo.settings, isNull);
    expect(File('${file.path}.bak').readAsStringSync(), broken);
    repo.saveSetlist(list);
    expect(open().setlists.single.toJson(), list.toJson());
  });

  test('구간 목록이 없는 구버전 JSON을 복원하고 새 구간을 저장할 수 있다', () {
    final file = File.fromUri(dir.uri.resolve('clicker_store.json'));
    file.writeAsStringSync(jsonEncode({
      'setlists': [list],
      'intro_assets': [intro],
      'presets': [song],
      'app_settings': settings,
    }));

    final repo = open();
    expect(repo.getPreset(song.id)?.toJson(), song.toJson());
    expect(repo.sectionsFor(song.id), isEmpty);
    expect(repo.settings?.toJson(), settings.toJson());
    repo.saveSection(section);
    expect(open().sectionsFor(song.id).single.toJson(), section.toJson());
  });

  test('다시 열면 모든 모델과 기본 모드의 필드가 그대로 복원된다', () {
    open()
      ..saveSetlist(list)
      ..saveIntroAsset(intro)
      ..savePreset(song)
      ..saveSection(section)
      ..saveSettings(settings)
      ..saveFreePreset(free);

    final repo = open();
    expect(repo.setlists.single.toJson(), list.toJson());
    expect(repo.presetsFor(list.id).single.toJson(), song.toJson());
    expect(repo.sectionsFor(song.id).single.name, '후렴');
    expect(repo.sectionsFor(song.id).single.toJson(), section.toJson());
    expect(repo.introAssets.single.toJson(), intro.toJson());
    expect(repo.settings?.toJson(), settings.toJson());
    expect(repo.freePreset?.toJson(), free.toJson());
    expect(repo.getPreset(free.id), isNull);
    expect(dir.listSync().single.path, endsWith('clicker_store.json'));
  });

  test('복제와 순서 변경 및 삭제 결과를 각각 다시 읽을 수 있다', () {
    final repo = open()
      ..saveSetlist(list)
      ..saveIntroAsset(intro)
      ..savePreset(song)
      ..savePreset(song.copyWith(id: 'second', sortOrder: 1))
      ..saveSection(section)
      ..saveSettings(settings);
    final copy = repo.duplicatePreset(song.id);
    final copiedSection = open().sectionsFor(copy.id).single;
    expect(copiedSection.name, section.name);

    open().reorderPresets(list.id, 0, 3);
    expect(open().presetsFor(list.id).map((p) => p.id), [
      copy.id, 'second', song.id,
    ]);
    open().deletePreset('second');
    final remaining = open().presetsFor(list.id);
    expect(remaining.map((p) => p.id), [copy.id, song.id]);
    expect(remaining.map((p) => p.sortOrder), [0, 1]);

    open().deleteSection(copiedSection.id);
    expect(open().sectionsFor(copy.id), isEmpty);
    open().deleteIntroAsset(intro.id);
    expect(open().introAssets, isEmpty);
    expect(open().getPreset(song.id)!.introAssetId, isNull);
    open().deleteSettings();
    expect(open().settings, isNull);
    open().deleteSetlist(list.id);
    final empty = open();
    expect(empty.setlists, isEmpty);
    expect(empty.presetsFor(list.id), isEmpty);
    expect(empty.getSection(section.id), isNull);
  });
}
