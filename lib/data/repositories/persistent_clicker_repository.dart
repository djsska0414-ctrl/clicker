import 'dart:convert';
import 'dart:io';

import '../models.dart';
import 'clicker_repository.dart';

class PersistentClickerRepository implements ClickerRepository {
  PersistentClickerRepository(Directory storageDir)
    : _file = File.fromUri(storageDir.uri.resolve('clicker_store.json')) {
    if (_file.existsSync()) _restore();
  }

  final File _file;
  final _memory = InMemoryClickerRepository(seed: false);
  Preset? _freePreset;

  void _restore() {
    final data = jsonDecode(_file.readAsStringSync()) as RowMap;
    Iterable<RowMap> rows(String key) =>
        (data[key] as List<Object?>).cast<RowMap>();

    // 프리셋의 참조 무결성을 검사하기 전에 셋리스트와 인트로를 복원한다.
    for (final row in rows('setlists')) {
      _memory.saveSetlist(Setlist.fromJson(row));
    }
    for (final row in rows('intro_assets')) {
      _memory.saveIntroAsset(IntroAsset.fromJson(row));
    }
    for (final row in rows('presets')) {
      _memory.savePreset(Preset.fromJson(row));
    }
    for (final row in rows('preset_sections')) {
      _memory.saveSection(PresetSection.fromJson(row));
    }
    final settings = data['app_settings'] as RowMap?;
    if (settings != null) _memory.saveSettings(AppSettings.fromJson(settings));
    final free = data['free_preset'] as RowMap?;
    if (free != null) _freePreset = Preset.fromJson(free);
  }

  T _commit<T>(T Function() change) {
    final result = change();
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
    final temp = File('${_file.path}.tmp');
    temp.writeAsStringSync(json, flush: true);
    temp.renameSync(_file.path);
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
