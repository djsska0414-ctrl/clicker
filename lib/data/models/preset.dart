import 'dart:convert';

import 'model_values.dart';

final class Preset {
  Preset({
    required this.id,
    required this.setlistId,
    required this.title,
    this.sortOrder = 0,
    this.bpm = 120,
    this.numerator = 4,
    this.denominator = 4,
    List<int>? accents,
    this.subdivision = 'quarter',
    this.subdivisionVolume = .45,
    String sound = 'woodblock',
    this.clickVolume = .9,
    this.introAssetId,
    this.introFadeMs = 500,
    this.introOffsetMs = 0,
    this.equalPower = true,
    this.key = 'C',
    this.padEnabled = false,
    this.padType = 'open_5th',
    String padPolicy = 'fade_after_count_in',
    int? padSustainBeats,
    this.padVolume = .5,
    this.countInBars = 1,
    String voicePack = 'en_male',
    this.countInWithClick = true,
    this.sectionVoiceCue = true,
    this.autoAdvanceNextSong = false,
    this.voiceVolume = .9,
    this.introVolume = 1,
    this.createdAt = 0,
    this.updatedAt = 0,
  }) : accents = List.unmodifiable(accents ?? defaultAccents(numerator)),
       sound = normalizeSound(sound),
       voicePack = normalizeVoicePack(voicePack),
       padSustainBeats = (padSustainBeats ?? (padPolicy == 'sustain' ? -1 : 0))
           .clamp(-1, 32)
           .toInt();

  final String id;
  final String setlistId;
  final String title;
  final int sortOrder;
  final double bpm;
  final int numerator;
  final int denominator;
  final List<int> accents;
  final String subdivision;
  final double subdivisionVolume;
  final String sound;
  final double clickVolume;
  final String? introAssetId;
  final int introFadeMs;
  final int introOffsetMs;
  final bool equalPower;
  final String key;
  final bool padEnabled;
  final String padType;

  /// 본곡 첫 박부터 유지할 박 수다. 0이면 즉시 감쇠하고 -1이면 계속 유지한다.
  final int padSustainBeats;
  final double padVolume;
  final int countInBars;
  final String voicePack;
  final bool countInWithClick;
  final bool sectionVoiceCue;
  final bool autoAdvanceNextSong;
  final double voiceVolume;
  final double introVolume;
  final int createdAt;
  final int updatedAt;

  String get meter => '$numerator/$denominator';
  String get padPolicy =>
      padSustainBeats == -1 ? 'sustain' : 'fade_after_count_in';
  bool get hasIntro => introAssetId != null;
  static List<int> defaultAccents(int beats) => List.generate(
    beats,
    (i) => i == 0 ? 3 : (i == 2 && beats == 4 ? 2 : 1),
  );

  RowMap toMap() => {
    'id': id,
    'setlist_id': setlistId,
    'title': title,
    'sort_order': sortOrder,
    'bpm': bpm,
    'numerator': numerator,
    'denominator': denominator,
    'accents': jsonEncode(accents),
    'subdivision': subdivision,
    'subdivision_volume': subdivisionVolume,
    'sound': sound,
    'click_volume': clickVolume,
    'intro_asset_id': introAssetId,
    'intro_fade_ms': introFadeMs,
    'intro_offset_ms': introOffsetMs,
    'equal_power': equalPower ? 1 : 0,
    'key': key,
    'pad_enabled': padEnabled ? 1 : 0,
    'pad_type': padType,
    'pad_policy': padPolicy,
    'pad_sustain_beats': padSustainBeats,
    'pad_volume': padVolume,
    'count_in_bars': countInBars,
    'voice_pack': voicePack,
    'count_in_with_click': countInWithClick ? 1 : 0,
    'section_voice_cue': sectionVoiceCue ? 1 : 0,
    'auto_advance_next_song': autoAdvanceNextSong ? 1 : 0,
    'voice_volume': voiceVolume,
    'intro_volume': introVolume,
    'created_at': createdAt,
    'updated_at': updatedAt,
  };

  RowMap toJson() => {
    ...toMap(),
    'accents': accents,
    'equal_power': equalPower,
    'pad_enabled': padEnabled,
    'count_in_with_click': countInWithClick,
    'section_voice_cue': sectionVoiceCue,
    'auto_advance_next_song': autoAdvanceNextSong,
  };

  factory Preset.fromMap(RowMap row) => Preset(
    id: row['id'] as String,
    setlistId: row['setlist_id'] as String,
    title: row['title'] as String,
    sortOrder: row['sort_order'] as int,
    bpm: (row['bpm'] as num).toDouble(),
    numerator: row['numerator'] as int,
    denominator: row['denominator'] as int,
    accents: readAccents(row['accents']),
    subdivision: row['subdivision'] as String,
    subdivisionVolume: (row['subdivision_volume'] as num).toDouble(),
    sound: row['sound'] as String,
    clickVolume: (row['click_volume'] as num).toDouble(),
    introAssetId: row['intro_asset_id'] as String?,
    introFadeMs: row['intro_fade_ms'] as int,
    introOffsetMs: row['intro_offset_ms'] as int,
    equalPower: readFlag(row['equal_power']),
    key: row['key'] as String,
    padEnabled: readFlag(row['pad_enabled']),
    padType: row['pad_type'] as String,
    padPolicy: row['pad_policy'] as String? ?? 'fade_after_count_in',
    padSustainBeats: row['pad_sustain_beats'] as int?,
    padVolume: (row['pad_volume'] as num).toDouble(),
    countInBars: row['count_in_bars'] as int,
    voicePack: normalizeVoicePack(row['voice_pack']),
    countInWithClick: readFlag(row['count_in_with_click']),
    sectionVoiceCue: readFlag(row['section_voice_cue'] ?? true),
    autoAdvanceNextSong: readFlag(row['auto_advance_next_song'] ?? false),
    voiceVolume: (row['voice_volume'] as num).toDouble(),
    introVolume: (row['intro_volume'] as num).toDouble(),
    createdAt: row['created_at'] as int,
    updatedAt: row['updated_at'] as int,
  );

  factory Preset.fromJson(RowMap json) => Preset.fromMap(json);

  Preset copyWith({
    String? id,
    String? setlistId,
    String? title,
    int? sortOrder,
    double? bpm,
    int? numerator,
    int? denominator,
    List<int>? accents,
    String? subdivision,
    double? subdivisionVolume,
    String? sound,
    double? clickVolume,
    String? introAssetId,
    bool clearIntroAssetId = false,
    int? introFadeMs,
    int? introOffsetMs,
    bool? equalPower,
    String? key,
    bool? padEnabled,
    String? padType,
    String? padPolicy,
    int? padSustainBeats,
    double? padVolume,
    int? countInBars,
    String? voicePack,
    bool? countInWithClick,
    bool? sectionVoiceCue,
    bool? autoAdvanceNextSong,
    double? voiceVolume,
    double? introVolume,
    int? createdAt,
    int? updatedAt,
  }) => Preset(
    id: id ?? this.id,
    setlistId: setlistId ?? this.setlistId,
    title: title ?? this.title,
    sortOrder: sortOrder ?? this.sortOrder,
    bpm: bpm ?? this.bpm,
    numerator: numerator ?? this.numerator,
    denominator: denominator ?? this.denominator,
    accents: accents ??
        (numerator != null && numerator != this.numerator
            ? defaultAccents(numerator)
            : this.accents),
    subdivision: subdivision ?? this.subdivision,
    subdivisionVolume: subdivisionVolume ?? this.subdivisionVolume,
    sound: sound ?? this.sound,
    clickVolume: clickVolume ?? this.clickVolume,
    introAssetId: clearIntroAssetId ? null : introAssetId ?? this.introAssetId,
    introFadeMs: introFadeMs ?? this.introFadeMs,
    introOffsetMs: introOffsetMs ?? this.introOffsetMs,
    equalPower: equalPower ?? this.equalPower,
    key: key ?? this.key,
    padEnabled: padEnabled ?? this.padEnabled,
    padType: padType ?? this.padType,
    padPolicy: padPolicy ?? this.padPolicy,
    padSustainBeats:
        padSustainBeats ?? (padPolicy == null ? this.padSustainBeats : null),
    padVolume: padVolume ?? this.padVolume,
    countInBars: countInBars ?? this.countInBars,
    voicePack: voicePack ?? this.voicePack,
    countInWithClick: countInWithClick ?? this.countInWithClick,
    sectionVoiceCue: sectionVoiceCue ?? this.sectionVoiceCue,
    autoAdvanceNextSong: autoAdvanceNextSong ?? this.autoAdvanceNextSong,
    voiceVolume: voiceVolume ?? this.voiceVolume,
    introVolume: introVolume ?? this.introVolume,
    createdAt: createdAt ?? this.createdAt,
    updatedAt: updatedAt ?? this.updatedAt,
  );
}
