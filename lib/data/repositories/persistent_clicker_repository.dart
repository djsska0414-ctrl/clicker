import 'dart:convert';
import 'dart:io';

import '../models.dart';
import 'clicker_repository.dart';

class PersistentClickerRepository implements ClickerRepository {
  PersistentClickerRepository(Directory storageDir)
    : _file = File.fromUri(storageDir.uri.resolve('clicker_store.json')) {
    _restore();
  }

  final File _file;
  var _memory = InMemoryClickerRepository(seed: false);
  Preset? _freePreset;

  void _restore() {
    try {
      if (!_file.existsSync()) return;
      final data = jsonDecode(_file.readAsStringSync()) as RowMap;

      Iterable<RowMap> rows(String key) {
        final value = data[key];
        if (value is! List) return const [];
        return value.whereType<RowMap>();
      }

      void restoreRow(Object? row, void Function(RowMap) save) {
        if (row is! RowMap) return;
        try {
          save(row);
        } catch (_) {
          // 손상되었거나 참조 대상이 없는 항목만 건너뛴다.
        }
      }

      // 프리셋의 참조 무결성을 검사하기 전에 셋리스트와 인트로를 복원한다.
      for (final row in rows('setlists')) {
        restoreRow(row, (r) => _memory.saveSetlist(Setlist.fromJson(r)));
      }
      for (final row in rows('intro_assets')) {
        restoreRow(row, (r) => _memory.saveIntroAsset(IntroAsset.fromJson(r)));
      }
      for (final row in rows('presets')) {
        restoreRow(row, (r) => _memory.savePreset(Preset.fromJson(r)));
      }
      for (final row in rows('preset_sections')) {
        restoreRow(row, (r) => _memory.saveSection(PresetSection.fromJson(r)));
      }
      restoreRow(
        data['app_settings'],
        (r) => _memory.saveSettings(AppSettings.fromJson(r)),
      );
      restoreRow(data['free_preset'], (r) => _freePreset = Preset.fromJson(r));
    } catch (_) {
      _memory = InMemoryClickerRepository(seed: false);
      _freePreset = null;
      try {
        _file.renameSync('${_file.path}.bak');
      } catch (_) {
        // 백업할 수 없어도 빈 상태로 시작한다.
      }
    }
  }

  T _commit<T>(T Function() change) {
    final result = change();
    try {
      final lists = setlists;
      final presets = lists.expand((list) => presetsFor(list.id)).toList();
      final json = jsonEncode({
        'setlists': lists,
        'presets': presets,
        'preset_sections': presets.expand((p) => sectionsFor(p.id)).toList(),
        'intro_assets': introAssets,
        'app_settings': settings,
        'free_preset': freePreset,
      });
      _file.parent.createSync(recursive: true);
      final temp = File('${_file.path}.tmp');
      temp.writeAsStringSync(json, flush: true);
      temp.renameSync(_file.path);
    } catch (_) {
      // 파일 저장에 실패해도 메모리에 반영된 변경 사항은 유지한다.
    }
    return result;
  }

  Preset? get freePreset => _freePreset;

  void saveFreePreset(Preset value) => _commit(() {
    _freePreset = value;
  });

  @override
  List<Setlist> get setlists => _memory.setlists;

  @override
  Setlist? getSetlist(String id) => _memory.getSetlist(id);

  @override
  void saveSetlist(Setlist value) => _commit(() => _memory.saveSetlist(value));

  @override
  void deleteSetlist(String id) => _commit(() => _memory.deleteSetlist(id));

  @override
  List<Preset> presetsFor(String setlistId) => _memory.presetsFor(setlistId);

  @override
  Preset? getPreset(String id) => _memory.getPreset(id);

  @override
  void savePreset(Preset value) => _commit(() => _memory.savePreset(value));

  @override
  void deletePreset(String id) => _commit(() => _memory.deletePreset(id));

  @override
  void reorderPresets(String setlistId, int oldIndex, int newIndex) =>
      _commit(() => _memory.reorderPresets(setlistId, oldIndex, newIndex));

  @override
  Preset duplicatePreset(String id) => _commit(() => _memory.duplicatePreset(id));

  @override
  List<PresetSection> sectionsFor(String presetId) =>
      _memory.sectionsFor(presetId);

  @override
  PresetSection? getSection(String id) => _memory.getSection(id);

  @override
  void saveSection(PresetSection value) =>
      _commit(() => _memory.saveSection(value));

  @override
  void deleteSection(String id) => _commit(() => _memory.deleteSection(id));

  @override
  void replaceSections(Preset preset, List<PresetSection> sections) =>
      _commit(() => _memory.replaceSections(preset, sections));

  @override
  List<IntroAsset> get introAssets => _memory.introAssets;

  @override
  IntroAsset? getIntroAsset(String id) => _memory.getIntroAsset(id);

  @override
  void saveIntroAsset(IntroAsset value) =>
      _commit(() => _memory.saveIntroAsset(value));

  @override
  void deleteIntroAsset(String id) => _commit(() {
    _memory.deleteIntroAsset(id);
    if (_freePreset?.introAssetId == id) {
      _freePreset = _freePreset!.copyWith(clearIntroAssetId: true);
    }
  });

  @override
  AppSettings? get settings => _memory.settings;

  @override
  void saveSettings(AppSettings value) =>
      _commit(() => _memory.saveSettings(value));

  @override
  void deleteSettings() => _commit(_memory.deleteSettings);
}
