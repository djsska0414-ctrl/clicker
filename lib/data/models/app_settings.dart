import 'model_values.dart';

final class AppSettings {
  const AppSettings({
    this.id = 1,
    String defaultSound = 'woodblock',
    String defaultVoicePack = 'en_male',
    this.visualFlash = true,
    this.wakeLock = true,
    this.bufferSize = 256,
    this.bluetoothWarning = true,
  }) : _defaultSound = defaultSound,
       _defaultVoicePack = defaultVoicePack;

  final int id;
  final String _defaultSound;
  final String _defaultVoicePack;
  final bool visualFlash;
  final bool wakeLock;
  final int bufferSize;
  final bool bluetoothWarning;

  String get defaultSound => normalizeSound(_defaultSound);
  String get defaultVoicePack => normalizeVoicePack(_defaultVoicePack);

  RowMap toMap() => {
    'id': id,
    'default_sound': defaultSound,
    'default_voice_pack': defaultVoicePack,
    'visual_flash': visualFlash ? 1 : 0,
    'wake_lock': wakeLock ? 1 : 0,
    'buffer_size': bufferSize,
    'bluetooth_warning': bluetoothWarning ? 1 : 0,
  };

  RowMap toJson() => {
    ...toMap(),
    'visual_flash': visualFlash,
    'wake_lock': wakeLock,
    'bluetooth_warning': bluetoothWarning,
  };

  factory AppSettings.fromMap(RowMap row) => AppSettings(
    id: row['id'] as int,
    defaultSound: row['default_sound'] as String,
    defaultVoicePack: normalizeVoicePack(row['default_voice_pack']),
    visualFlash: readFlag(row['visual_flash']),
    wakeLock: readFlag(row['wake_lock']),
    bufferSize: row['buffer_size'] as int,
    bluetoothWarning: readFlag(row['bluetooth_warning']),
  );

  factory AppSettings.fromJson(RowMap json) => AppSettings.fromMap(json);

  AppSettings copyWith({
    int? id,
    String? defaultSound,
    String? defaultVoicePack,
    bool? visualFlash,
    bool? wakeLock,
    int? bufferSize,
    bool? bluetoothWarning,
  }) => AppSettings(
    id: id ?? this.id,
    defaultSound: defaultSound ?? this.defaultSound,
    defaultVoicePack: defaultVoicePack ?? this.defaultVoicePack,
    visualFlash: visualFlash ?? this.visualFlash,
    wakeLock: wakeLock ?? this.wakeLock,
    bufferSize: bufferSize ?? this.bufferSize,
    bluetoothWarning: bluetoothWarning ?? this.bluetoothWarning,
  );
}
