import '../models.dart';

export '../models.dart';

/// 선언 순서는 네이티브 엔진의 세분박 번호와 같다.
enum SubdivisionType {
  quarter('quarter'),
  eighth('eighth'),
  sixteenth('sixteenth'),
  triplet('triplet'),
  dottedEighth('dotted_eighth');

  const SubdivisionType(this.storageKey);
  final String storageKey;

  static SubdivisionType fromKey(String key) => values.firstWhere(
    (type) => type.storageKey == key,
    orElse: () => throw const FormatException('알 수 없는 세분박입니다.'),
  );
}

enum PadSustainMode {
  fadeAfterCountIn('fade_after_count_in'),
  continuous('sustain');

  const PadSustainMode(this.storageKey);
  final String storageKey;

  static PadSustainMode fromKey(String key) => values.firstWhere(
    (mode) => mode.storageKey == key,
    orElse: () => throw const FormatException('알 수 없는 패드 지속 방식입니다.'),
  );
}

enum FadeCurve { equalPower, linear }

/// 저장된 키를 그대로 유지하면서 재생 시에는 열거형으로 변환한다.
extension PresetPlaybackOptions on Preset {
  SubdivisionType get subdivisionType => SubdivisionType.fromKey(subdivision);
  PadSustainMode get padSustainMode => PadSustainMode.fromKey(padPolicy);
  FadeCurve get fadeCurve => equalPower ? FadeCurve.equalPower : FadeCurve.linear;

  Preset withPlaybackOptions({
    SubdivisionType? subdivisionType,
    PadSustainMode? padSustainMode,
    FadeCurve? fadeCurve,
  }) => copyWith(
    subdivision: subdivisionType?.storageKey,
    padPolicy: padSustainMode?.storageKey,
    equalPower: fadeCurve == null ? null : fadeCurve == FadeCurve.equalPower,
  );
}

extension SectionPlaybackOptions on PresetSection {
  SubdivisionType get subdivisionType => SubdivisionType.fromKey(subdivision);
}

/// 마디와 박은 1부터 시작하며 본곡에 진입하면 마디를 다시 센다.
final class BeatEventData {
  const BeatEventData({
    required this.samplePosition,
    required this.barNumber,
    required this.beatNumber,
    required this.accentLevel,
    required this.isCountIn,
  });

  final int samplePosition;
  final int barNumber;
  final int beatNumber;
  final int accentLevel;
  final bool isCountIn;

  RowMap toMap() => {
    'sample_position': samplePosition,
    'bar_number': barNumber,
    'beat_number': beatNumber,
    'accent_level': accentLevel,
    'is_count_in': isCountIn ? 1 : 0,
  };

  factory BeatEventData.fromMap(RowMap row) => BeatEventData(
    samplePosition: row['sample_position'] as int,
    barNumber: row['bar_number'] as int,
    beatNumber: row['beat_number'] as int,
    accentLevel: row['accent_level'] as int,
    isCountIn: readFlag(row['is_count_in']),
  );

  RowMap toJson() => {...toMap(), 'is_count_in': isCountIn};

  factory BeatEventData.fromJson(RowMap json) => BeatEventData.fromMap(json);

  BeatEventData copyWith({
    int? samplePosition,
    int? barNumber,
    int? beatNumber,
    int? accentLevel,
    bool? isCountIn,
  }) => BeatEventData(
    samplePosition: samplePosition ?? this.samplePosition,
    barNumber: barNumber ?? this.barNumber,
    beatNumber: beatNumber ?? this.beatNumber,
    accentLevel: accentLevel ?? this.accentLevel,
    isCountIn: isCountIn ?? this.isCountIn,
  );
}

final class IntroAnalysisData {
  const IntroAnalysisData({
    required this.bpm,
    required this.firstDownbeatMs,
    required this.clickEntryMs,
    required this.fadeStartMs,
    this.confidence = 0,
  });

  final double bpm;
  final double firstDownbeatMs;
  final double clickEntryMs;
  final double fadeStartMs;
  final double confidence;

  RowMap toMap() => {
    'bpm': bpm,
    'first_downbeat_ms': firstDownbeatMs,
    'click_entry_ms': clickEntryMs,
    'fade_start_ms': fadeStartMs,
    'confidence': confidence,
  };

  factory IntroAnalysisData.fromMap(RowMap row) => IntroAnalysisData(
    bpm: (row['bpm'] as num).toDouble(),
    firstDownbeatMs: (row['first_downbeat_ms'] as num).toDouble(),
    clickEntryMs: (row['click_entry_ms'] as num).toDouble(),
    fadeStartMs: (row['fade_start_ms'] as num).toDouble(),
    confidence: (row['confidence'] as num?)?.toDouble() ?? 0,
  );

  RowMap toJson() => toMap();

  factory IntroAnalysisData.fromJson(RowMap json) =>
      IntroAnalysisData.fromMap(json);

  IntroAnalysisData copyWith({
    double? bpm,
    double? firstDownbeatMs,
    double? clickEntryMs,
    double? fadeStartMs,
    double? confidence,
  }) => IntroAnalysisData(
    bpm: bpm ?? this.bpm,
    firstDownbeatMs: firstDownbeatMs ?? this.firstDownbeatMs,
    clickEntryMs: clickEntryMs ?? this.clickEntryMs,
    fadeStartMs: fadeStartMs ?? this.fadeStartMs,
    confidence: confidence ?? this.confidence,
  );
}
