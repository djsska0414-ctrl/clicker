import 'package:flutter/material.dart';

import '../../audio/player_controller.dart';
import '../../data/models.dart';
import '../../theme/stage_theme.dart';
import '../widgets/meter_subdivision_sheet.dart';
import 'preset_editor_screen.dart';
import 'setlist_manager_screen.dart';
import 'settings_screen.dart';

class LivePlayerScreen extends StatelessWidget {
  const LivePlayerScreen({super.key, required this.controller});

  final PlayerController controller;

  Future<void> _open(BuildContext context, Widget screen) async {
    controller.stop();
    final selected = await Navigator.of(context).push<Preset>(
      MaterialPageRoute<Preset>(builder: (_) => screen),
    );
    if (context.mounted) controller.refresh(selected);
  }

  void _openSetlist(BuildContext context) {
    _open(context, SetlistManagerScreen(
      repository: controller.repository,
      engine: controller.engine,
      selected: controller.current,
    ));
  }

  Future<void> _editMeter(BuildContext context, Preset song) async {
    final changed = await MeterSubdivisionSheet.show(context, song);
    if (context.mounted && changed != null) controller.setMeter(changed);
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: controller,
    builder: (context, _) {
      final song = controller.current;
      return Scaffold(
        backgroundColor: controller.flashing
            ? const Color(0xFF163B55)
            : StageTheme.background,
        body: SafeArea(
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 840),
              child: Padding(
                padding: const EdgeInsets.fromLTRB(12, 8, 12, 4),
                child: Column(
                  children: [
                    Expanded(
                      child: LayoutBuilder(builder: (context, size) {
                        return SingleChildScrollView(
                          child: ConstrainedBox(
                            constraints: BoxConstraints(minHeight: size.maxHeight),
                            child: Column(
                              mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                              children: [
                                _header(context, song),
                                if (song == null)
                                  const Text('셋리스트에서 곡을 추가해 주세요.')
                                else ...[
                                  _opening(song),
                                  _beats(song),
                                  _tempo(song, size.maxHeight),
                                  _adjustments(song),
                                  _rhythm(context, song),
                                ],
                                if (controller.warning case final String message)
                                  Text(message, style: const TextStyle(
                                    color: StageTheme.warning,
                                  )),
                              ],
                            ),
                          ),
                        );
                      }),
                    ),
                    const SizedBox(height: 8),
                    _transport(song),
                    _navigation(),
                  ],
                ),
              ),
            ),
          ),
        ),
      );
    },
  );

  Widget _header(BuildContext context, Preset? song) {
    final locked = controller.locked;
    final list = song == null
        ? null
        : controller.repository.getSetlist(song.setlistId);
    return Row(
      children: [
        Expanded(
          child: Tooltip(
            message: '셋리스트 관리',
            child: Material(
              color: StageTheme.card,
              borderRadius: BorderRadius.circular(16),
              clipBehavior: Clip.antiAlias,
              child: InkWell(
                onTap: locked ? null : () => _openSetlist(context),
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                  child: Row(
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(list?.name ?? '셋리스트',
                              maxLines: 1, overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                color: StageTheme.skyBlue, fontSize: 13,
                              )),
                            Text(song?.title ?? '곡 선택',
                              maxLines: 1, overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                fontSize: 19, fontWeight: FontWeight.bold,
                              )),
                          ],
                        ),
                      ),
                      const Icon(Icons.expand_more),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
        IconButton(
          tooltip: '프리셋 편집',
          icon: const Icon(Icons.edit_outlined),
          onPressed: locked || song == null ? null : () => _open(
            context,
            PresetEditorScreen(
              preset: song,
              repository: controller.repository,
              engine: controller.engine,
            ),
          ),
        ),
        TextButton.icon(
          style: TextButton.styleFrom(
            foregroundColor: locked ? StageTheme.roseRed : StageTheme.skyBlue,
            padding: const EdgeInsets.symmetric(horizontal: 6),
          ),
          onPressed: controller.toggleLock,
          icon: Icon(locked ? Icons.lock : Icons.lock_open),
          label: Text(locked ? '잠금 해제' : '잠금'),
        ),
        IconButton(
          tooltip: '설정',
          icon: const Icon(Icons.settings_outlined),
          onPressed: locked ? null : () => _open(
            context, SettingsScreen(repository: controller.repository),
          ),
        ),
      ],
    );
  }

  Widget _badge(String text, Color color) => DecoratedBox(
    decoration: BoxDecoration(
      color: color.withAlpha(32),
      borderRadius: BorderRadius.circular(9),
    ),
    child: Padding(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
      child: Text(text, style: TextStyle(
        color: color, fontWeight: FontWeight.w700,
      )),
    ),
  );

  Widget _opening(Preset song) => Wrap(
    alignment: WrapAlignment.center,
    crossAxisAlignment: WrapCrossAlignment.center,
    spacing: 8,
    runSpacing: 4,
    children: [
      _badge('키 ${song.key}', StageTheme.text),
      OutlinedButton(
        onPressed: controller.locked || song.hasIntro ? null : controller.togglePad,
        style: OutlinedButton.styleFrom(
          foregroundColor: controller.padOn ? StageTheme.skyBlue : StageTheme.mutedText,
          backgroundColor: controller.padOn ? StageTheme.skyBlue.withAlpha(36) : null,
          padding: const EdgeInsets.symmetric(horizontal: 12),
        ),
        child: Text(controller.padOn ? '패드 켜짐' : '패드 꺼짐'),
      ),
      _badge(song.hasIntro ? '인트로 모드' : '패드와 카운트인', StageTheme.skyBlue),
      if (controller.engine.isCountingIn)
        _badge('카운트인', StageTheme.roseRed),
    ],
  );

  Widget _beats(Preset song) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 6),
    child: FittedBox(
      fit: BoxFit.scaleDown,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          for (final (i, accent) in song.accents.indexed)
            _beat(i + 1, accent, controller.beat?.beatNumber == i + 1),
        ],
      ),
    ),
  );

  Widget _beat(int number, int accent, bool active) {
    final color = accent == 3 ? StageTheme.roseRed : StageTheme.strongBeat;
    return Semantics(
      label: '$number박',
      selected: active,
      child: Container(
        key: ValueKey('beat-$number'),
        width: 52,
        height: 52,
        margin: const EdgeInsets.symmetric(horizontal: 6),
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          color: active ? color : StageTheme.card,
          border: Border.all(
            color: accent >= 2 || active ? color : StageTheme.mutedText.withAlpha(90),
            width: accent >= 2 ? 3 : 1,
          ),
          boxShadow: active ? [
            BoxShadow(color: color.withAlpha(140), blurRadius: 14),
          ] : null,
        ),
        alignment: Alignment.center,
        child: Text('$number', style: TextStyle(
          color: active ? StageTheme.background : StageTheme.text,
          fontSize: 22, fontWeight: FontWeight.bold,
        )),
      ),
    );
  }

  Widget _tempo(Preset song, double height) => Column(
    children: [
      SizedBox(
        height: (height * .30).clamp(84.0, 220.0).toDouble(),
        width: double.infinity,
        child: FittedBox(
          child: Text(song.bpm.toStringAsFixed(1),
            style: const TextStyle(
              fontSize: 120, height: 1.1, fontWeight: FontWeight.w900,
              letterSpacing: -4,
            )),
        ),
      ),
      const Text('분당 박자 수', style: TextStyle(color: StageTheme.mutedText)),
    ],
  );

  Widget _adjustments(Preset song) => Row(
    children: [
      for (final (label, delta) in const [
        ('-1', -1.0), ('-0.1', -0.1), ('+0.1', 0.1), ('+1', 1.0),
      ])
        Expanded(
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 3),
            child: OutlinedButton(
              style: OutlinedButton.styleFrom(
                minimumSize: const Size(0, 48),
                padding: EdgeInsets.zero,
                textStyle: const TextStyle(fontSize: 20, fontWeight: FontWeight.bold),
              ),
              onPressed: controller.locked
                  ? null
                  : () => controller.changeBpm(song.bpm + delta),
              child: Text(label),
            ),
          ),
        ),
    ],
  );

  Widget _rhythm(BuildContext context, Preset song) => Wrap(
    alignment: WrapAlignment.center,
    spacing: 10,
    children: [
      for (final (icon, label) in [
        (Icons.music_note, song.meter),
        (Icons.tune, subdivisions[song.subdivision]!),
      ])
        ActionChip(
          avatar: Icon(icon, size: 19),
          label: Text(label),
          onPressed: controller.locked ? null : () => _editMeter(context, song),
        ),
    ],
  );

  Widget _transport(Preset? song) {
    final canTap = song != null && !controller.locked;
    final stopping = controller.playing || controller.loading;
    const style = TextStyle(fontSize: 28, fontWeight: FontWeight.w800);
    const radius = BorderRadius.all(Radius.circular(20));
    return SizedBox(
      height: 88,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Expanded(
            child: Semantics(
              button: true,
              enabled: canTap,
              onTap: canTap ? controller.tap : null,
              child: Listener(
                behavior: HitTestBehavior.opaque,
                onPointerDown: canTap ? (_) => controller.tap() : null,
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    color: controller.tapping ? StageTheme.skyBlue : StageTheme.card,
                    borderRadius: radius,
                  ),
                  child: Center(child: Text('탭', style: style.copyWith(
                    color: !canTap ? Colors.white38
                        : controller.tapping ? StageTheme.background : StageTheme.skyBlue,
                  ))),
                ),
              ),
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: FilledButton.icon(
              style: FilledButton.styleFrom(
                shape: const RoundedRectangleBorder(borderRadius: radius),
                backgroundColor: stopping ? StageTheme.roseRed : StageTheme.skyBlue,
                padding: EdgeInsets.zero,
                textStyle: style,
              ),
              onPressed: song == null ? null : controller.togglePlay,
              icon: Icon(stopping ? Icons.stop : Icons.play_arrow, size: 34),
              label: Text(stopping ? '정지' : '재생'),
            ),
          ),
        ],
      ),
    );
  }

  Widget _navigation() {
    final index = controller.index;
    final total = controller.songs.length;
    return Row(
      children: [
        Expanded(
          child: TextButton.icon(
            onPressed: controller.locked || index <= 0 ? null : () => controller.move(-1),
            icon: const Icon(Icons.skip_previous),
            label: const Text('이전 곡'),
          ),
        ),
        Text('${index + 1} / $total', style: const TextStyle(color: StageTheme.mutedText)),
        Expanded(
          child: TextButton.icon(
            onPressed: controller.locked || index + 1 >= total ? null : () => controller.move(1),
            icon: const Icon(Icons.skip_next),
            label: const Text('다음 곡'),
          ),
        ),
      ],
    );
  }
}
