import 'package:flutter/material.dart';

import '../../data/models.dart';
import '../../data/repositories/clicker_repository.dart';
import '../../theme/stage_theme.dart';

const _raised = Color(0xFF17191F);
const _line = Color(0xFF262932);

class SettingsScreen extends StatefulWidget {
  const SettingsScreen({
    super.key,
    required this.repository,
    this.onChanged,
  });

  final ClickerRepository repository;
  final ValueChanged<AppSettings>? onChanged;

  // 저장 형식에 없는 기본 패드와 버퍼 값은 저장소를 사용하는 동안만 유지한다.
  static final _padEnabled = Expando<bool>();
  static final _bufferOverride = Expando<int>();

  static bool defaultPadEnabledFor(ClickerRepository repository) =>
      _padEnabled[repository] ?? false;

  static AppSettings settingsFor(ClickerRepository repository) {
    final saved = repository.settings ?? const AppSettings();
    return saved.copyWith(bufferSize: _bufferOverride[repository]);
  }

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  AppSettings get value => SettingsScreen.settingsFor(widget.repository);

  void save(AppSettings next) {
    final repository = widget.repository;
    final saved = repository.settings ?? const AppSettings();
    final canSave = bufferSizes.contains(next.bufferSize);
    repository.saveSettings(
      canSave ? next : next.copyWith(bufferSize: saved.bufferSize),
    );
    SettingsScreen._bufferOverride[repository] = canSave ? null : next.bufferSize;
    setState(() {});
    widget.onChanged?.call(next);
  }

  Widget group(String name, IconData icon, List<Widget> tiles) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 22),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(4, 0, 4, 10),
            child: Row(children: [
              Icon(icon, size: 18, color: StageTheme.roseRed),
              const SizedBox(width: 8),
              Text(name, style: const TextStyle(
                fontFamily: 'Pretendard', color: StageTheme.text,
                fontSize: 15, fontWeight: FontWeight.w700,
              )),
            ]),
          ),
          Material(
            color: StageTheme.card,
            clipBehavior: Clip.antiAlias,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(16),
              side: const BorderSide(color: _line, width: 1),
            ),
            child: Column(children: [
              for (final (i, tile) in tiles.indexed) ...[
                if (i > 0)
                  const Divider(height: 1, thickness: 1, indent: 16, endIndent: 16, color: _line),
                tile,
              ],
            ]),
          ),
        ],
      ),
    );
  }

  Widget options<T>(T current, Map<T, String> items, ValueChanged<T> change) {
    return DropdownButton<T>(
      value: current,
      dropdownColor: _raised,
      borderRadius: BorderRadius.circular(12),
      underline: const SizedBox.shrink(),
      icon: const Icon(Icons.expand_more_rounded, color: StageTheme.mutedText),
      style: const TextStyle(
        fontFamily: 'Pretendard', color: StageTheme.roseRed, fontWeight: FontWeight.w600, fontSize: 14,
      ),
      items: [
        for (final entry in items.entries)
          DropdownMenuItem(value: entry.key, child: Text(entry.value)),
      ],
      onChanged: (item) {
        if (item != null) change(item);
      },
    );
  }

  Widget toggle(String title, String? detail, bool enabled, ValueChanged<bool> change) {
    return SwitchListTile(
      title: Text(title),
      subtitle: detail == null ? null : Text(detail),
      activeTrackColor: StageTheme.roseRed,
      activeThumbColor: StageTheme.background,
      inactiveTrackColor: _raised,
      inactiveThumbColor: StageTheme.mutedText,
      value: enabled,
      onChanged: change,
    );
  }

  @override
  Widget build(BuildContext context) {
    final settings = value;
    return Scaffold(
      backgroundColor: StageTheme.background,
      appBar: AppBar(
        backgroundColor: StageTheme.background,
        foregroundColor: StageTheme.text,
        surfaceTintColor: Colors.transparent,
        title: const Text('설정'),
      ),
      body: SafeArea(
        child: ListTileTheme(
          data: const ListTileThemeData(
            contentPadding: EdgeInsets.symmetric(horizontal: 16, vertical: 4),
            titleTextStyle: TextStyle(
              fontFamily: 'Pretendard', color: StageTheme.text, fontSize: 16, fontWeight: FontWeight.w600,
            ),
            subtitleTextStyle: TextStyle(
              fontFamily: 'Pretendard', color: StageTheme.mutedText, fontSize: 13, height: 1.5,
            ),
          ),
          child: ListView(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 24),
            children: [
              group('새 프리셋 기본값', Icons.tune_rounded, [
                ListTile(
                  title: const Text('기본 클릭 음색'),
                  subtitle: const Text('기본 모드에서 즉시 적용'),
                  trailing: options(settings.defaultSound, sounds,
                    (sound) => save(settings.copyWith(defaultSound: sound))),
                ),
                ListTile(
                  title: const Text('카운트 보이스팩'),
                  subtitle: const Text('오프라인 영어 음성'),
                  trailing: options(
                    settings.defaultVoicePack,
                    voicePacks,
                    (pack) => save(settings.copyWith(defaultVoicePack: pack)),
                  ),
                ),
                ListTile(
                  title: const Text('기본 패드 음색'),
                  subtitle: const Text('앱을 닫을 때까지 유지'),
                  trailing: options(
                    SettingsScreen.defaultPadEnabledFor(widget.repository),
                    const {false: '끄기', true: '오픈 5도'},
                    (enabled) => setState(() {
                      SettingsScreen._padEnabled[widget.repository] = enabled;
                    }),
                  ),
                ),
              ]),
              group('무대 화면', Icons.light_mode_outlined, [
                toggle('시각 플래시', '박자에 맞춰 화면을 밝힙니다.', settings.visualFlash,
                  (v) => save(settings.copyWith(visualFlash: v))),
                toggle('화면 켜짐 유지', '연주 중 화면 꺼짐 방지', settings.wakeLock,
                  (v) => save(settings.copyWith(wakeLock: v))),
              ]),
              group('오디오', Icons.graphic_eq_rounded, [
                ListTile(
                  title: const Text('오디오 버퍼 크기'),
                  subtitle: bufferSizes.contains(settings.bufferSize)
                      ? null : const Text('앱을 닫을 때까지 유지'),
                  trailing: options(
                    settings.bufferSize,
                    {for (final n in const [64, 128, 192, 256, 512]) n: '$n 프레임'},
                    (v) => save(settings.copyWith(bufferSize: v)),
                  ),
                ),
                toggle(
                  '블루투스 지연 경고',
                  settings.bluetoothWarning ? '무선 연결 시 클릭이 늦게 들릴 수 있습니다.' : null,
                  settings.bluetoothWarning,
                  (v) => save(settings.copyWith(bluetoothWarning: v)),
                ),
              ]),
            ],
          ),
        ),
      ),
    );
  }
}
