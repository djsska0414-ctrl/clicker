import 'model_values.dart';

final class PresetSection {
  PresetSection({
    required this.id,
    required this.presetId,
    String? name,
    String? label,
    int sortOrder = 0,
    int? sectionOrder,
    int? bars,
    int? barCount,
    this.bpm = 120,
    this.numerator = 4,
    this.denominator = 4,
    this.subdivision = 'quarter',
  }) : name = normalizeSectionLabel(label ?? name ?? 'Section'),
       sortOrder = sectionOrder ?? sortOrder,
       _bars = barCount ?? bars;

  final String id;
  final String presetId;
  final String name;
  final int sortOrder;
  final int? _bars;
  final double bpm;
  final int numerator;
  final int denominator;
  final String subdivision;

  // 기존 저장 필드를 유지하고 마디 수를 지정하지 않은 새 섹션에만 기본값을 쓴다.
  int get bars => _bars ?? sectionDefaultBarsFor(name);
  String get label => name;
  int get sectionOrder => sortOrder;
  int get barCount => bars;

  RowMap toMap() => {
    'id': id,
    'preset_id': presetId,
    'name': name,
    'sort_order': sortOrder,
    'bars': bars,
    'bpm': bpm,
    'numerator': numerator,
    'denominator': denominator,
    'subdivision': subdivision,
  };

  RowMap toJson() => toMap();

  factory PresetSection.fromMap(RowMap row) => PresetSection(
    id: row['id'] as String,
    presetId: row['preset_id'] as String,
    name: row['name'] as String,
    sortOrder: row['sort_order'] as int,
    bars: row['bars'] as int,
    bpm: (row['bpm'] as num).toDouble(),
    numerator: row['numerator'] as int,
    denominator: row['denominator'] as int,
    subdivision: row['subdivision'] as String,
  );

  factory PresetSection.fromJson(RowMap json) => PresetSection.fromMap(json);

  PresetSection copyWith({
    String? id,
    String? presetId,
    String? name,
    String? label,
    int? sortOrder,
    int? sectionOrder,
    int? bars,
    int? barCount,
    double? bpm,
    int? numerator,
    int? denominator,
    String? subdivision,
  }) => PresetSection(
    id: id ?? this.id,
    presetId: presetId ?? this.presetId,
    name: label ?? name ?? this.name,
    sortOrder: sectionOrder ?? sortOrder ?? this.sortOrder,
    bars: barCount ?? bars ?? this.bars,
    bpm: bpm ?? this.bpm,
    numerator: numerator ?? this.numerator,
    denominator: denominator ?? this.denominator,
    subdivision: subdivision ?? this.subdivision,
  );
}
