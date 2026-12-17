import 'dart:convert';

import '../db/schema_ddl.dart';
import '../models.dart';

/// 저장은 같은 기본 키가 있으면 갱신한다. 순서 변경, 복제, 복원은 각각 하나의 작업이다.
abstract interface class ClickerRepository {
  List<Setlist> get setlists;
  Setlist? getSetlist(String id);
  void saveSetlist(Setlist value);
  void deleteSetlist(String id);

  List<Preset> presetsFor(String setlistId);
  Preset? getPreset(String id);
  void savePreset(Preset value);
  void deletePreset(String id);
  void reorderPresets(String setlistId, int oldIndex, int newIndex);
  Preset duplicatePreset(String id);

  List<PresetSection> sectionsFor(String presetId);
  PresetSection? getSection(String id);
  void saveSection(PresetSection value);
  void deleteSection(String id);

  List<IntroAsset> get introAssets;
  IntroAsset? getIntroAsset(String id);
  void saveIntroAsset(IntroAsset value);
  void deleteIntroAsset(String id);

  AppSettings? get settings;
  void saveSettings(AppSettings value);
  void deleteSettings();

  String exportBackupJson();
  void importBackupJson(String source);
}

class _Tables {
  final lists = <String, Setlist>{};
  final presets = <String, Preset>{};
  final sections = <String, PresetSection>{};
  final assets = <String, IntroAsset>{};
  AppSettings? settings;
}

final class InMemoryClickerRepository implements ClickerRepository {
  InMemoryClickerRepository({bool seed = false}) {
    if (!seed) return;
    const list = Setlist(id: '첫공연', name: '첫 공연');
    saveSettings(const AppSettings());
    saveSetlist(list);
    savePreset(Preset(
      id: '첫곡',
      setlistId: list.id,
      title: '새벽의 시작',
      bpm: 112,
    ));
    savePreset(Preset(
      id: '둘째곡',
      setlistId: list.id,
      title: '파도 위에서',
      sortOrder: 1,
      bpm: 84,
      numerator: 6,
      denominator: 8,
      accents: const [2, 0, 0, 1, 0, 0],
      padEnabled: true,
    ));
    savePreset(Preset(
      id: '마지막곡',
      setlistId: list.id,
      title: '다시 만날 때',
      sortOrder: 2,
      bpm: 128,
      countInBars: 2,
    ));
  }

  _Tables _data = _Tables();

  static void _require(bool condition, String message) {
    if (!condition) throw FormatException(message);
  }

  static void _checkRow(String id, String name, int order) {
    _require(id.trim().isNotEmpty && name.trim().isNotEmpty && order >= 0,
      '식별자, 이름 또는 순서를 확인해 주세요.');
  }

  static void _checkRhythm(double bpm, int numerator, int denominator, String subdivision) {
    _require(bpm >= 20 && bpm <= 300 && numerator >= 1 && numerator <= 16 &&
      denominators.contains(denominator) && subdivisions.containsKey(subdivision),
      '빠르기와 박자 설정을 확인해 주세요.');
  }

  static List<T> _ordered<T>(Iterable<T> rows, int Function(T) order) {
    final result = rows.toList()..sort((a,b) => order(a).compareTo(order(b)));
    return List.unmodifiable(result);
  }

  @override
  List<Setlist> get setlists => _ordered(_data.lists.values, (s) => s.sortOrder);
  @override
  Setlist? getSetlist(String id) => _data.lists[id];
  @override
  void saveSetlist(Setlist value) {
    _checkRow(value.id, value.name, value.sortOrder);
    _data.lists[value.id] = value;
  }

  @override
  void deleteSetlist(String id) {
    final ids = presetsFor(id).map((p) => p.id).toSet();
    _data.sections.removeWhere((_,s) => ids.contains(s.presetId));
    _data.presets.removeWhere((_,p) => p.setlistId == id);
    _data.lists.remove(id);
  }

  @override
  List<Preset> presetsFor(String setlistId) => _ordered(
    _data.presets.values.where((p) => p.setlistId == setlistId), (p) => p.sortOrder);
  @override
  Preset? getPreset(String id) => _data.presets[id];
  @override
  void savePreset(Preset value) {
    _checkRow(value.id, value.title, value.sortOrder);
    _checkRhythm(value.bpm,value.numerator,value.denominator,value.subdivision);
    _require(_data.lists.containsKey(value.setlistId) &&
      (!value.hasIntro || _data.assets.containsKey(value.introAssetId)), '셋리스트 또는 인트로를 찾을 수 없습니다.');
    _require(value.accents.length == value.numerator &&
      value.accents.every((a) => a >= 0 && a <= 3), '박자별 강세를 확인해 주세요.');
    _require([value.clickVolume,value.subdivisionVolume,value.padVolume,value.voiceVolume,value.introVolume]
      .every((v) => v >= 0 && v <= 1), '음량 범위를 벗어났습니다.');
    _require(keys.contains(value.key) && sounds.containsKey(value.sound) &&
      value.padType == 'open_5th' && padPolicies.containsKey(value.padPolicy) &&
      voicePacks.containsKey(value.voicePack) && value.countInBars >= 0 &&
      value.countInBars <= 2 && value.introOffsetMs.abs() <= 500 &&
      value.introFadeMs >= 0 && value.introFadeMs <= 10000, '오프닝 설정을 확인해 주세요.');
    _data.presets[value.id] = value;
  }

  @override
  void deletePreset(String id) {
    _data.sections.removeWhere((_,s) => s.presetId == id);
    final removed = _data.presets.remove(id);
    if (removed != null) _renumber(presetsFor(removed.setlistId));
  }

  void _renumber(List<Preset> rows) {
    for (final (index,preset) in rows.indexed) {
      _data.presets[preset.id] = preset.copyWith(sortOrder:index);
    }
  }

  /// 새 위치는 드래그 중 원래 항목이 남아 있는 목록의 삽입 경계이다.
  @override
  void reorderPresets(String setlistId, int oldIndex, int newIndex) {
    final list = presetsFor(setlistId).toList();
    RangeError.checkValidIndex(oldIndex,list);
    RangeError.checkValueInInterval(newIndex, 0, list.length);
    final moved = list.removeAt(oldIndex);
    list.insert(newIndex > oldIndex ? newIndex - 1 : newIndex, moved);
    _renumber(list);
  }

  static String _copyId(String id, Map<String,Object> table) {
    var count = 1;
    while (table.containsKey('${id}_$count')) {
      count++;
    }
    return '${id}_$count';
  }

  @override
  Preset duplicatePreset(String id) {
    final source = getPreset(id);
    if (source == null) throw StateError('복제할 곡이 없습니다.');
    final list = presetsFor(source.setlistId).toList();
    final timestamp = DateTime.now().millisecondsSinceEpoch;
    final copy = source.copyWith(id:_copyId(id,_data.presets),title:'${source.title} 복사본',
      createdAt:timestamp,updatedAt:timestamp);
    list.insert(list.indexOf(source)+1,copy);
    _renumber(list);
    for (final section in sectionsFor(id)) {
      saveSection(section.copyWith(id:_copyId(section.id,_data.sections),presetId:copy.id));
    }
    return getPreset(copy.id)!;
  }

  @override
  List<PresetSection> sectionsFor(String presetId) => _ordered(
    _data.sections.values.where((s) => s.presetId == presetId), (s) => s.sortOrder);
  @override
  PresetSection? getSection(String id) => _data.sections[id];
  @override
  void saveSection(PresetSection value) {
    _checkRow(value.id,value.name,value.sortOrder);
    _checkRhythm(value.bpm,value.numerator,value.denominator,value.subdivision);
    _require(_data.presets.containsKey(value.presetId) && value.bars > 0, '구간의 곡 또는 마디 수가 잘못되었습니다.');
    _data.sections[value.id] = value;
  }
  @override
  void deleteSection(String id) => _data.sections.remove(id);

  @override
  List<IntroAsset> get introAssets => List.unmodifiable(_data.assets.values);
  @override
  IntroAsset? getIntroAsset(String id) => _data.assets[id];
  @override
  void saveIntroAsset(IntroAsset value) {
    _checkRow(value.id,value.filePath,0);
    _require(value.durationMs >= 0 && value.sampleRate > 0 && (value.channels == 1 || value.channels == 2) &&
      (value.detectedBpm == null || (value.detectedBpm!.isFinite && value.detectedBpm! > 0)) &&
      [value.firstDownbeatMs,value.clickEntryMs,value.fadeStartMs].every((n) => n.isFinite && n >= 0),
      '인트로 분석 정보를 확인해 주세요.');
    _data.assets[value.id] = value;
  }
  @override
  void deleteIntroAsset(String id) {
    _data.presets.updateAll((_,p) => p.introAssetId == id ? p.copyWith(clearIntroAssetId:true) : p);
    _data.assets.remove(id);
  }

  @override
  AppSettings? get settings => _data.settings;
  @override
  void saveSettings(AppSettings value) {
    _require(value.id == 1 && bufferSizes.contains(value.bufferSize) && sounds.containsKey(value.defaultSound),
        '전체 설정을 확인해 주세요.');
    _data.settings = value;
  }
  @override
  void deleteSettings() => _data.settings = null;

  @override
  String exportBackupJson() => jsonEncode({
    'schema_version':schemaVersion,
    'setlists':_data.lists.values.toList(),
    'intro_assets':introAssets,
    'presets':_data.presets.values.toList(),
    'preset_sections':_data.sections.values.toList(),
    'app_settings':[?settings],
  });

  @override
  void importBackupJson(String source) {
    try {
      final root = jsonDecode(source) as RowMap;
      _require(root['schema_version'] is int && root['schema_version'] == schemaVersion,
        '지원하지 않는 백업 버전입니다.');
      // 임시 저장소에서 키 중복과 참조 무결성까지 확인한 후 한 번만 교체한다.
      final next = InMemoryClickerRepository();
      void restore<T>(String table,T Function(RowMap) decode,void Function(T) save) {
        final ids = <Object?>{};
        for (final raw in root[table] as List<Object?>) {
          final row = raw as RowMap;
          _require(ids.add(row['id']), '백업에 중복된 식별자가 있습니다.');
          save(decode(row));
        }
      }
      restore('setlists',Setlist.fromJson,next.saveSetlist);
      restore('intro_assets',IntroAsset.fromJson,next.saveIntroAsset);
      restore('presets',Preset.fromJson,next.savePreset);
      restore('preset_sections',PresetSection.fromJson,next.saveSection);
      restore('app_settings',AppSettings.fromJson,next.saveSettings);
      _data = next._data;
    } on TypeError {
      throw const FormatException('백업 필드가 없거나 자료형이 잘못되었습니다.');
    }
  }
}
