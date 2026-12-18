
import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show HapticFeedback;

import '../../audio/player_controller.dart';
import '../../data/models.dart';
import '../../theme/stage_theme.dart';
import '../widgets/meter_subdivision_sheet.dart';
import 'preset_editor_screen.dart';
import 'setlist_manager_screen.dart';
import 'settings_screen.dart';

const _glass = Color(0xE617191F);
const _hairline = BorderSide(color: StageTheme.border, width: 1);
const _corners = BorderRadius.all(Radius.circular(16));
const _glassShape = RoundedRectangleBorder(
  borderRadius: _corners,
  side: BorderSide(color: Color(0x1AFFFFFF), width: 1),
);
const _label = TextStyle(
  fontFamily: 'Pretendard',
  fontWeight: FontWeight.w600,
  fontFeatures: [FontFeature.tabularFigures()],
);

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

  Future<void> _openSettings(BuildContext context) async {
    controller.stop();
    await Navigator.of(context).push<void>(
      MaterialPageRoute<void>(
        builder: (_) => SettingsScreen(
          repository: controller.repository,
          onChanged: (_) => controller.refresh(),
        ),
      ),
    );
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
        backgroundColor: StageTheme.background,
        body: ColoredBox(
          color: controller.flashing
              ? StageTheme.signalRed.withAlpha(38)
              : Colors.transparent,
          child: SafeArea(
            child: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 840),
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
                  child: Column(
                    children: [
                      _header(context, song),
                      const SizedBox(height: 8),
                      Expanded(
                        child: LayoutBuilder(builder: (context, size) {
                          return SingleChildScrollView(
                            child: ConstrainedBox(
                              constraints: BoxConstraints(minHeight: size.maxHeight),
                              child: Column(
                                mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                                children: [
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
                                    Text(
                                      message,
                                      textAlign: TextAlign.center,
                                      style: _label.copyWith(color: StageTheme.warning),
                                    ),
                                ],
                              ),
                            ),
                          );
                        }),
                      ),
                      _navigation(),
                      const SizedBox(height: 8),
                      _transport(song),
                    ],
                  ),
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
              color: _glass,
              shape: _glassShape,
              clipBehavior: Clip.antiAlias,
              child: InkWell(
                onTap: locked ? null : () => _openSetlist(context),
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                  child: Row(
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              list?.name ?? '셋리스트',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: _label.copyWith(
                                color: StageTheme.mutedText,
                                fontSize: 13,
                                fontWeight: FontWeight.w500,
                              ),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              song?.title ?? '곡 선택',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: _label.copyWith(
                                color: StageTheme.text,
                                fontSize: 19,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ],
                        ),
                      ),
                      const Icon(Icons.expand_more_rounded, color: StageTheme.mutedText),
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
            foregroundColor: locked ? StageTheme.signalRed : StageTheme.text,
            backgroundColor: locked ? StageTheme.signalRed.withAlpha(24) : null,
            textStyle: _label,
            padding: const EdgeInsets.symmetric(horizontal: 6),
          ),
          onPressed: controller.toggleLock,
          icon: Icon(locked ? Icons.lock : Icons.lock_open),
          label: Text(locked ? '잠금 해제' : '잠금'),
        ),
        IconButton(
          tooltip: '설정',
          icon: const Icon(Icons.settings_outlined),
          onPressed: locked ? null : () => _openSettings(context),
        ),
      ],
    );
  }

  Widget _badge(String text, Color color) => DecoratedBox(
    decoration: BoxDecoration(
      color: color == StageTheme.signalRed ? color.withAlpha(24) : StageTheme.card,
      border: Border.all(color: StageTheme.border),
      borderRadius: BorderRadius.circular(12),
    ),
    child: Padding(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
      child: Text(text, style: _label.copyWith(color: color)),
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
          foregroundColor: controller.padOn ? StageTheme.signalRed : StageTheme.text,
          backgroundColor: controller.padOn
              ? StageTheme.signalRed.withAlpha(24)
              : StageTheme.surfaceElevated,
          side: controller.padOn
              ? const BorderSide(color: StageTheme.signalRed)
              : _hairline,
          textStyle: _label,
          padding: const EdgeInsets.symmetric(horizontal: 12),
        ),
        child: Text(controller.padOn ? '패드 켜짐' : '패드 꺼짐'),
      ),
      _badge(song.hasIntro ? '인트로 모드' : '패드와 카운트인', StageTheme.mutedText),
      if (controller.engine.isCountingIn)
        _badge('카운트인', StageTheme.signalRed),
    ],
  );

  Widget _beats(Preset song) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 14),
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
    final strong = accent >= 2;
    const color = StageTheme.signalRed;
    return Semantics(
      label: strong ? '$number박 강박' : '$number박',
      excludeSemantics: true,
      selected: active,
      child: Container(
        key: ValueKey('beat-$number'),
        width: 40,
        height: 40,
        margin: const EdgeInsets.symmetric(horizontal: 8),
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          color: active ? color : StageTheme.card,
          border: Border.all(
            color: active ? color : strong ? color.withAlpha(130) : StageTheme.border,
            width: 1,
          ),
          boxShadow: active
              ? [
                  BoxShadow(
                    color: color.withAlpha(strong ? 160 : 100),
                    blurRadius: strong ? 20 : 12,
                    spreadRadius: strong ? 2 : 0,
                  ),
                ]
              : null,
        ),
        alignment: Alignment.center,
        child: Text(
          '$number',
          style: _label.copyWith(
            color: active ? StageTheme.background : StageTheme.mutedText,
            fontSize: 16,
            fontWeight: FontWeight.w700,
          ),
        ),
      ),
    );
  }

  Widget _tempo(Preset song, double height) => Column(
    children: [
      SizedBox(
        height: (height * .38).clamp(96.0, 250.0).toDouble(),
        width: double.infinity,
        child: FittedBox(
          child: Text(
            song.bpm.toStringAsFixed(1),
            style: const TextStyle(
              fontFamily: 'Pretendard',
              fontFeatures: [FontFeature.tabularFigures()],
              color: StageTheme.accentWhite,
              fontSize: 144,
              height: 1.05,
              fontWeight: FontWeight.w800,
              letterSpacing: -5,
            ),
          ),
        ),
      ),
      Text(
        '분당 박자 수',
        style: _label.copyWith(color: StageTheme.mutedText, letterSpacing: 1.2),
      ),
      const SizedBox(height: 12),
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
                minimumSize: const Size(0, 56),
                padding: EdgeInsets.zero,
                backgroundColor: StageTheme.card,
                foregroundColor: StageTheme.accentWhite,
                disabledBackgroundColor: StageTheme.card,
                disabledForegroundColor: StageTheme.disabled,
                side: _hairline,
                textStyle: const TextStyle(
                  fontFamily: 'Pretendard',
                  fontFeatures: [FontFeature.tabularFigures()],
                  fontSize: 20,
                  fontWeight: FontWeight.w600,
                ),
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
          backgroundColor: StageTheme.card,
          side: _hairline,
          labelStyle: _label,
          avatar: Icon(icon, size: 19),
          label: Text(label),
          onPressed: controller.locked ? null : () => _editMeter(context, song),
        ),
    ],
  );

  Widget _transport(Preset? song) {
    final canTap = song != null && !controller.locked;
    final stopping = controller.playing || controller.loading;
    final tapping = canTap && controller.tapping;
    const style = TextStyle(
      fontFamily: 'Pretendard',
      fontSize: 28,
      fontWeight: FontWeight.w600,
    );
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
                child: Material(
                  color: tapping ? StageTheme.signalRed.withAlpha(60) : _glass,
                  shape: tapping
                      ? _glassShape.copyWith(
                          side: const BorderSide(color: StageTheme.signalRed),
                        )
                      : _glassShape,
                  animationDuration: Duration.zero,
                  child: Center(
                    child: Text(
                      '탭',
                      style: style.copyWith(
                        color: canTap ? StageTheme.accentWhite : StageTheme.disabled,
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: FilledButton.icon(
              style: FilledButton.styleFrom(
                shape: const RoundedRectangleBorder(borderRadius: _corners),
                backgroundColor: stopping ? StageTheme.signalRed : StageTheme.accentWhite,
                foregroundColor: StageTheme.background,
                iconColor: StageTheme.background,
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
    final songs = controller.songs;
    final index = controller.index;
    final previous = index > 0 ? songs[index - 1] : null;
    final next = index >= 0 && index + 1 < songs.length ? songs[index + 1] : null;
    return Row(
      children: [
        Expanded(
          child: _songButton(previous: true, song: previous),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 8),
          child: _badge('${index + 1} / ${songs.length}', StageTheme.text),
        ),
        Expanded(
          child: _songButton(previous: false, song: next),
        ),
      ],
    );
  }

  Widget _songButton({required bool previous, required Preset? song}) {
    final enabled = song != null && !controller.locked;
    final boundary = previous ? '첫 곡' : '마지막 곡';
    return OutlinedButton(
      style: OutlinedButton.styleFrom(
        minimumSize: const Size(72, 72),
        visualDensity: VisualDensity.standard,
        padding: const EdgeInsets.all(8),
        backgroundColor: _glass,
        disabledBackgroundColor: _glass,
        foregroundColor: StageTheme.text,
        disabledForegroundColor: StageTheme.disabled,
        side: _glassShape.side,
        shape: _glassShape,
        textStyle: _label.copyWith(fontSize: 17),
      ),
      onPressed: enabled
          ? () async {
              controller.move(previous ? -1 : 1);
              await HapticFeedback.selectionClick();
            }
          : null,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            textDirection: previous ? TextDirection.ltr : TextDirection.rtl,
            children: [
              Icon(previous ? Icons.skip_previous : Icons.skip_next, size: 24),
              const SizedBox(width: 4),
              Flexible(
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text(previous ? '이전 곡' : '다음 곡'),
                ),
              ),
            ],
          ),
          const SizedBox(height: 4),
          Text(
            song?.title ?? (controller.current == null ? '' : boundary),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: _label.copyWith(
              color: StageTheme.mutedText,
              fontSize: 13,
              fontWeight: FontWeight.w500,
            ),
          ),
        ],
      ),
    );
  }
}
