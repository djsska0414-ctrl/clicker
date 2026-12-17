const schemaVersion = 1;

/// 연결마다 외래 키를 활성화하고, 아래 문장은 버전 1로 이행하는 트랜잭션에서 순서대로 실행한다.
const enableForeignKeys = 'PRAGMA foreign_keys = ON';

const schemaDdl = [
  '''
CREATE TABLE setlists (
  id TEXT PRIMARY KEY NOT NULL,
  name TEXT NOT NULL CHECK(length(trim(name)) > 0),
  sort_order INTEGER NOT NULL DEFAULT 0 CHECK(sort_order >= 0),
  created_at INTEGER NOT NULL DEFAULT 0,
  updated_at INTEGER NOT NULL DEFAULT 0
)''',
  '''
CREATE TABLE intro_assets (
  id TEXT PRIMARY KEY NOT NULL,
  file_path TEXT NOT NULL CHECK(length(trim(file_path)) > 0),
  duration_ms INTEGER NOT NULL DEFAULT 0 CHECK(duration_ms >= 0),
  sample_rate INTEGER NOT NULL DEFAULT 48000 CHECK(sample_rate > 0),
  channels INTEGER NOT NULL DEFAULT 1 CHECK(channels IN (1,2)),
  detected_bpm REAL CHECK(detected_bpm > 0),
  first_downbeat_ms REAL NOT NULL DEFAULT 0 CHECK(first_downbeat_ms >= 0),
  click_entry_ms REAL NOT NULL DEFAULT 0 CHECK(click_entry_ms >= 0),
  fade_start_ms REAL NOT NULL DEFAULT 0 CHECK(fade_start_ms >= 0),
  created_at INTEGER NOT NULL DEFAULT 0
)''',
  '''
CREATE TABLE presets (
  id TEXT PRIMARY KEY NOT NULL,
  setlist_id TEXT NOT NULL REFERENCES setlists(id) ON DELETE CASCADE,
  title TEXT NOT NULL CHECK(length(trim(title)) > 0),
  sort_order INTEGER NOT NULL DEFAULT 0 CHECK(sort_order >= 0),
  bpm REAL NOT NULL DEFAULT 120 CHECK(bpm BETWEEN 20 AND 300),
  numerator INTEGER NOT NULL DEFAULT 4 CHECK(numerator BETWEEN 1 AND 16),
  denominator INTEGER NOT NULL DEFAULT 4 CHECK(denominator IN (2,4,8,16)),
  accents TEXT NOT NULL DEFAULT '[2,0,1,0]' CHECK(json_array_length(accents) = numerator),
  subdivision TEXT NOT NULL DEFAULT 'quarter' CHECK(subdivision IN ('quarter','eighth','sixteenth','triplet','dotted_eighth')),
  subdivision_volume REAL NOT NULL DEFAULT 0.45 CHECK(subdivision_volume BETWEEN 0 AND 1),
  sound TEXT NOT NULL DEFAULT 'wood' CHECK(sound IN ('wood','bell','digital')),
  click_volume REAL NOT NULL DEFAULT 0.9 CHECK(click_volume BETWEEN 0 AND 1),
  intro_asset_id TEXT REFERENCES intro_assets(id) ON DELETE SET NULL,
  intro_fade_ms INTEGER NOT NULL DEFAULT 500 CHECK(intro_fade_ms BETWEEN 0 AND 10000),
  intro_offset_ms INTEGER NOT NULL DEFAULT 0 CHECK(intro_offset_ms BETWEEN -500 AND 500),
  equal_power INTEGER NOT NULL DEFAULT 1 CHECK(equal_power IN (0,1)),
  key TEXT NOT NULL DEFAULT 'C' CHECK(key IN ('C','C♯','D','D♯','E','F','F♯','G','G♯','A','A♯','B')),
  pad_enabled INTEGER NOT NULL DEFAULT 0 CHECK(pad_enabled IN (0,1)),
  pad_type TEXT NOT NULL DEFAULT 'open_5th' CHECK(pad_type = 'open_5th'),
  pad_policy TEXT NOT NULL DEFAULT 'fade_after_count_in' CHECK(pad_policy IN ('fade_after_count_in','sustain')),
  pad_volume REAL NOT NULL DEFAULT 0.5 CHECK(pad_volume BETWEEN 0 AND 1),
  count_in_bars INTEGER NOT NULL DEFAULT 1 CHECK(count_in_bars IN (0,1,2)),
  voice_pack TEXT NOT NULL DEFAULT 'ko' CHECK(voice_pack IN ('ko','en','off')),
  count_in_with_click INTEGER NOT NULL DEFAULT 1 CHECK(count_in_with_click IN (0,1)),
  voice_volume REAL NOT NULL DEFAULT 0.9 CHECK(voice_volume BETWEEN 0 AND 1),
  intro_volume REAL NOT NULL DEFAULT 1 CHECK(intro_volume BETWEEN 0 AND 1),
  created_at INTEGER NOT NULL DEFAULT 0,
  updated_at INTEGER NOT NULL DEFAULT 0
)''',
  '''
CREATE TABLE preset_sections (
  id TEXT PRIMARY KEY NOT NULL,
  preset_id TEXT NOT NULL REFERENCES presets(id) ON DELETE CASCADE,
  name TEXT NOT NULL CHECK(length(trim(name)) > 0),
  sort_order INTEGER NOT NULL DEFAULT 0 CHECK(sort_order >= 0),
  bars INTEGER NOT NULL DEFAULT 4 CHECK(bars > 0),
  bpm REAL NOT NULL DEFAULT 120 CHECK(bpm BETWEEN 20 AND 300),
  numerator INTEGER NOT NULL DEFAULT 4 CHECK(numerator BETWEEN 1 AND 16),
  denominator INTEGER NOT NULL DEFAULT 4 CHECK(denominator IN (2,4,8,16)),
  subdivision TEXT NOT NULL DEFAULT 'quarter' CHECK(subdivision IN ('quarter','eighth','sixteenth','triplet','dotted_eighth'))
)''',
  '''
CREATE TABLE app_settings (
  id INTEGER PRIMARY KEY CHECK(id = 1),
  default_sound TEXT NOT NULL DEFAULT 'wood' CHECK(default_sound IN ('wood','bell','digital')),
  visual_flash INTEGER NOT NULL DEFAULT 1 CHECK(visual_flash IN (0,1)),
  wake_lock INTEGER NOT NULL DEFAULT 1 CHECK(wake_lock IN (0,1)),
  buffer_size INTEGER NOT NULL DEFAULT 256 CHECK(buffer_size IN (64,128,256,512)),
  bluetooth_warning INTEGER NOT NULL DEFAULT 1 CHECK(bluetooth_warning IN (0,1))
)''',
  'CREATE INDEX idx_presets_order ON presets(setlist_id, sort_order)',
  'CREATE INDEX idx_sections_order ON preset_sections(preset_id, sort_order)',
  'CREATE INDEX idx_presets_intro ON presets(intro_asset_id)',
];

/// 데이터베이스 드라이버의 버전 변경 콜백에 연결한다.
Future<void> migrateSchema(
  int oldVersion,
  Future<void> Function(String) execute,
) async {
  if (oldVersion == schemaVersion) return;
  if (oldVersion != 0) throw UnsupportedError('지원하지 않는 데이터베이스 버전입니다.');
  for (final statement in schemaDdl) {
    await execute(statement);
  }
}
