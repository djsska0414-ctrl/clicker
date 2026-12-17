import 'dart:convert';

import 'package:clicker/data/db/schema_ddl.dart';
import 'package:clicker/data/models.dart';
import 'package:clicker/data/repositories/clicker_repository.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  late ClickerRepository db;
  const list = Setlist(id:'a',name:'금요일');
  const intro = IntroAsset(id:'i',filePath:'여름.wav',detectedBpm: 113.5);
  final song = Preset(id:'b',setlistId:'a',title:'여름',introAssetId:'i');
  const section = PresetSection(id:'s',presetId:'b',name:'후렴',bars:8);
  const settings = AppSettings();

  setUp(() {
    db = InMemoryClickerRepository()
      ..saveSetlist(list)
      ..saveIntroAsset(intro)
      ..savePreset(song)
      ..saveSection(section)
      ..saveSettings(settings);
  });

  test('다섯 모델은 행과 백업 변환 후 값과 불변성을 유지한다', () {
    expect(Setlist.fromMap(list.toMap()).toJson(),list.toJson());
    expect(Preset.fromMap(song.toMap()).toJson(),song.toJson());
    expect(PresetSection.fromMap(section.toMap()).toJson(),section.toJson());
    expect(IntroAsset.fromMap(intro.toMap()).toJson(),intro.toJson());
    expect(AppSettings.fromMap(settings.toMap()).toJson(),settings.toJson());
    final source = [2,1,1,0];
    final copy = song.copyWith(accents:source);
    source[0] = 0;
    expect(copy.accents.first,2);
    expect(() => copy.accents.clear(),throwsUnsupportedError);
    expect(copy.copyWith(clearIntroAssetId:true).introAssetId,isNull);
  });

  test('셋리스트, 곡, 인트로, 구간 및 전체 설정을 갱신하고 삭제한다', () {
    db..saveSetlist(list.copyWith(name:'토요일'))
      ..savePreset(song.copyWith(bpm:119.3))
      ..saveIntroAsset(intro.copyWith(durationMs:2400))
      ..saveSection(section.copyWith(bars:12))
      ..saveSettings(settings.copyWith(wakeLock:false));
    expect(db.getSetlist('a')?.name,'토요일');
    expect(db.getPreset('b')?.bpm,119.3);
    expect(db.getIntroAsset('i')?.durationMs,2400);
    expect(db.getSection('s')?.bars,12);
    expect(db.settings?.wakeLock,isFalse);
    db..deleteIntroAsset('i')..deleteSection('s')..deleteSettings();
    expect(db.introAssets,isEmpty);
    expect(db.getPreset('b')!.hasIntro,isFalse);
    expect(db.sectionsFor('b'),isEmpty);
    expect(db.settings,isNull);
    db..deletePreset('b')..deleteSetlist('a');
    expect(db.getPreset('b'),isNull);
    expect(db.setlists,isEmpty);
  });

  test('드래그로 양방향 이동 시 순서 번호가 연속적이고 다른 목록은 그대로다', () {
    db..savePreset(song.copyWith(id:'c',sortOrder:1))
      ..savePreset(song.copyWith(id:'d',sortOrder:2))
      ..saveSetlist(list.copyWith(id:'e'))
      ..savePreset(song.copyWith(id:'f',setlistId:'e'))
      ..reorderPresets('a',0,3);
    expect(db.presetsFor('a').map((p) => p.id),['c','d','b']);
    db.reorderPresets('a',2,0);
    expect(db.presetsFor('a').map((p) => p.id),['b','c','d']);
    expect(db.presetsFor('a').map((p) => p.sortOrder),[0,1,2]);
    expect(db.presetsFor('e').single.id,'f');
  });

  test('구간 복제와 연쇄 삭제는 공유 인트로를 보존한다', () {
    db.saveSection(section.copyWith(id:'t',name:'간주',sortOrder:1,bpm:95,numerator:3));
    final copy = db.duplicatePreset('b');
    expect(copy.id,isNot('b'));
    expect(db.sectionsFor(copy.id).last.numerator,3);
    expect(db.sectionsFor(copy.id).last.bpm,95);
    db.deletePreset('b');
    expect(db.sectionsFor('b'),isEmpty);
    expect(db.sectionsFor(copy.id),hasLength(2));
    db.deleteSetlist('a');
    expect(db.presetsFor('a'),isEmpty);
    expect(db.sectionsFor(copy.id),isEmpty);
    expect(db.introAssets,hasLength(1));
  });

  test('버전 1 백업을 왕복하고 잘못된 복원은 원본을 훼손하지 않는다', () {
    final backup = db.exportBackupJson();
    final restored = InMemoryClickerRepository()..importBackupJson(backup);
    expect(restored.exportBackupJson(),backup);
    final json = jsonDecode(backup) as RowMap;
    expect(json['schema_version'],1);
    for (final change in <RowMap>[
      {'schema_version':2},
      {'schema_version':1.0},
      {'setlists':[list,list]},
      {'intro_assets':<Object>[]},
      {'presets':[song.copyWith(bpm:301)]},
      {'preset_sections':[section.copyWith(presetId:'미등록')]},
      {'app_settings':[settings.copyWith(bufferSize:999)]},
      {'app_settings':null},
    ]) {
      expect(() => db.importBackupJson(jsonEncode({...json,...change})),throwsFormatException);
      expect(db.exportBackupJson(),backup);
    }
    expect(() => db.importBackupJson('['),throwsFormatException);
  });

  test('이행 어댑터는 최초에만 다섯 테이블과 색인을 생성한다',() async {
    final statements = <String>[];
    Future<void> execute(String statement) async => statements.add(statement);
    await migrateSchema(0,execute);
    expect(statements.where((s)=>s.startsWith('CREATE TABLE')),hasLength(5));
    await migrateSchema(1,execute);
    expect(statements,schemaDdl);
  });
}
