import 'model_values.dart';

final class IntroAsset {
  const IntroAsset({
required this.id,
required this.filePath,
this.durationMs = 0,
this.sampleRate = 48000,
this.channels = 1,
this.detectedBpm,
this.firstDownbeatMs = 0,
this.clickEntryMs = 0,
this.fadeStartMs = 0,
this.createdAt = 0,
});

final String id;
final String filePath;
final int durationMs;
final int sampleRate;
final int channels;
final double? detectedBpm;
final double firstDownbeatMs;
final double clickEntryMs;
final double fadeStartMs;
final int createdAt;

RowMap toMap() => {
'id': id,
'file_path': filePath,
'duration_ms': durationMs,
'sample_rate': sampleRate,
'channels': channels,
'detected_bpm': detectedBpm,
'first_downbeat_ms': firstDownbeatMs,
'click_entry_ms': clickEntryMs,
'fade_start_ms': fadeStartMs,
'created_at': createdAt,
};

RowMap toJson() => toMap();

factory IntroAsset.fromMap(RowMap row) => IntroAsset(
id: row['id'] as String,
filePath: row['file_path'] as String,
durationMs: row['duration_ms'] as int,
sampleRate: row['sample_rate'] as int,
channels: row['channels'] as int,
detectedBpm: (row['detected_bpm'] as num?)?.toDouble(),
firstDownbeatMs: (row['first_downbeat_ms'] as num).toDouble(),
clickEntryMs: (row['click_entry_ms'] as num).toDouble(),
fadeStartMs: (row['fade_start_ms'] as num).toDouble(),
createdAt: row['created_at'] as int,
);

factory IntroAsset.fromJson(RowMap json) => IntroAsset.fromMap(json);

IntroAsset copyWith({
String? id,
String? filePath,
int? durationMs,
int? sampleRate,
int? channels,
double? detectedBpm,
bool clearDetectedBpm = false,
double? firstDownbeatMs,
double? clickEntryMs,
double? fadeStartMs,
int? createdAt,
}) => IntroAsset(
id: id ?? this.id,
filePath: filePath ?? this.filePath,
durationMs: durationMs ?? this.durationMs,
sampleRate: sampleRate ?? this.sampleRate,
channels: channels ?? this.channels,
detectedBpm: clearDetectedBpm ? null : detectedBpm ?? this.detectedBpm,
firstDownbeatMs: firstDownbeatMs ?? this.firstDownbeatMs,
clickEntryMs: clickEntryMs ?? this.clickEntryMs,
fadeStartMs: fadeStartMs ?? this.fadeStartMs,
createdAt: createdAt ?? this.createdAt,
);
}
