import 'model_values.dart';

final class PresetSection {
  const PresetSection({
required this.id,
required this.presetId,
required this.name,
this.sortOrder = 0,
this.bars = 4,
this.bpm = 120,
this.numerator = 4,
this.denominator = 4,
this.subdivision = 'quarter',
});

final String id;
final String presetId;
final String name;
final int sortOrder;
final int bars;
final double bpm;
final int numerator;
final int denominator;
final String subdivision;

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
int? sortOrder,
int? bars,
double? bpm,
int? numerator,
int? denominator,
String? subdivision,
}) => PresetSection(
id: id ?? this.id,
presetId: presetId ?? this.presetId,
name: name ?? this.name,
sortOrder: sortOrder ?? this.sortOrder,
bars: bars ?? this.bars,
bpm: bpm ?? this.bpm,
numerator: numerator ?? this.numerator,
denominator: denominator ?? this.denominator,
subdivision: subdivision ?? this.subdivision,
);
}
