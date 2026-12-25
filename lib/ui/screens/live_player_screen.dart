import 'dart:math' show max, min;
import 'dart:ui' show PointerDeviceKind;

import 'package:flutter/gestures.dart' show DragStartBehavior;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show HapticFeedback;

import '../../audio/player_controller.dart';
import '../../data/models.dart';
import '../../theme/stage_theme.dart';
import '../widgets/meter_subdivision_sheet.dart';
import 'preset_editor_screen.dart';
import 'section_editor_screen.dart';
import 'setlist_manager_screen.dart';
import 'settings_screen.dart';

const _glass = Color(0xE617191F);
const _playTransition = Duration(milliseconds: 260);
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
final _editStyle = TextButton.styleFrom(
  minimumSize: const Size(0, 32),
  padding: const EdgeInsets.symmetric(horizontal: 8),
  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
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
          showPresetDefaults: !controller.performanceMode,
          onChanged: (_) => controller.refresh(),
        ),
      ),
    );
  }

  Future<void> _saveToSetlist(BuildContext context) async {
    final lists = controller.repository.setlists;
    if (lists.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: const Text('먼저 셋리스트를 만들어 주세요.'),
          action: SnackBarAction(
            label: '셋리스트 관리',
            onPressed: () {
              if (context.mounted && !controller.locked) _openSetlist(context);
            },
          ),
        ),
      );
      return;
    }

    var listId = lists.first.id;
    String? overwriteId;
    var title = '';
    String? error;
    final saved = await showDialog<Preset>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (context, setState) {
          final songs = controller.repository.presetsFor(listId);
          void save() {
            if (controller.locked) return;
            try {
              final result = controller.saveFreeModeToSetlist(
                setlistId: listId,
                title: overwriteId == null
                    ? title
                    : songs.firstWhere((song) => song.id == overwriteId).title,
                overwritePresetId: overwriteId,
              );
              Navigator.pop(dialogContext, result);
            } on FormatException catch (e) {
              setState(() => error = e.message);
            }
          }

          return AlertDialog(
            backgroundColor: StageTheme.card,
            title: const Text('공연 모드에 저장'),
            scrollable: true,
            content: SizedBox(
              width: 360,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  DropdownButtonFormField<String>(
                    initialValue: listId,
                    decoration: const InputDecoration(labelText: '셋리스트'),
                    isExpanded: true,
                    items: [
                      for (final list in lists)
                        DropdownMenuItem(
                          value: list.id,
                          child: Text(list.name, overflow: TextOverflow.ellipsis),
                        ),
                    ],
                    onChanged: (id) {
                      if (id == null || id == listId) return;
                      setState(() {
                        listId = id;
                        overwriteId = null;
                        error = null;
                      });
                    },
                  ),
                  if (songs.isNotEmpty) ...[
                    const SizedBox(height: 16),
                    DropdownButtonFormField<String>(
                      key: ValueKey(listId),
                      initialValue: overwriteId ?? '',
                      decoration: const InputDecoration(labelText: '저장 방식'),
                      isExpanded: true,
                      items: [
                        const DropdownMenuItem(value: '', child: Text('새 곡으로 저장')),
                        for (final song in songs)
                          DropdownMenuItem(
                            value: song.id,
                            child: Text(
                              '덮어쓰기 · ${song.title}',
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                      ],
                      onChanged: (id) => setState(() {
                        overwriteId = id == '' ? null : id;
                        error = null;
                      }),
                    ),
                  ],
                  const SizedBox(height: 16),
                  if (overwriteId == null)
                    TextFormField(
                      initialValue: title,
                      decoration: const InputDecoration(labelText: '곡명'),
                      onChanged: (value) => title = value,
                      onFieldSubmitted: (_) => save(),
                    )
                  else
                    const Text('선택한 곡의 설정을 현재 설정으로 덮어씁니다.'),
                  if (error != null)
                    Text(error!, style: _label.copyWith(color: StageTheme.warning)),
                ],
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(dialogContext),
                child: const Text('취소'),
              ),
              FilledButton(
                onPressed: save,
                child: Text(overwriteId == null ? '저장' : '덮어쓰기'),
              ),
            ],
          );
        },
      ),
    );
    if (!context.mounted || saved == null) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text('‘${saved.title}’ 곡을 공연 모드에 저장했습니다.')),
    );
  }

  Future<void> _editMeter(BuildContext context, Preset song) async {
    final changed = await MeterSubdivisionSheet.show(context, song);
    if (context.mounted && changed != null) controller.setMeter(changed);
  }

  Future<void> _editSections(BuildContext context, Preset song) async {
    await Navigator.of(context).push<bool>(
      MaterialPageRoute<bool>(
        builder: (_) => SectionEditorScreen(
          preset: song,
          repository: controller.repository,
          onSaved: (sections, voiceCue, autoAdvance) => controller.saveSections(
            song.id,
            sections,
            sectionVoiceCue: voiceCue,
            autoAdvanceNextSong: autoAdvance,
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: controller,
    builder: (context, _) {
      final song = controller.current;
      final sections = controller.sections;
      final livePlaying = controller.performanceMode &&
          (controller.playing || controller.loading);
      return Scaffold(
        resizeToAvoidBottomInset: false,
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
                  padding: const EdgeInsets.fromLTRB(14, 8, 14, 8),
                  child: Column(
                    spacing: 4,
                    children: [
                      _header(context, song),
                      if (song == null)
                        const Expanded(
                          child: Center(child: Text('셋리스트에서 곡을 추가해 주세요.')),
                        )
                      else ...[
                        _opening(context, song),
                        Expanded(
                          child: _playerBody(context, song, sections, livePlaying),
                        ),
                        AnimatedSize(
                          duration: _playTransition,
                          curve: Curves.easeOutCubic,
                          alignment: Alignment.bottomCenter,
                          child: AnimatedOpacity(
                            duration: _playTransition,
                            opacity: livePlaying ? 0 : 1,
                            child: livePlaying
                                ? const SizedBox(width: double.infinity)
                                : _adjustments(song),
                          ),
                        ),
                      ],
                      if (controller.warning case final String message)
                        FittedBox(
                          fit: BoxFit.scaleDown,
                          child: Text(
                            message,
                            style: _label.copyWith(color: StageTheme.warning),
                          ),
                        ),
                      if (controller.performanceMode) _navigation(),
                      _transport(song, livePlaying: livePlaying),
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

  Widget _playerBody(
    BuildContext context,
    Preset song,
    List<PresetSection> sections,
    bool livePlaying,
  ) => AnimatedSwitcher(
    duration: _playTransition,
    switchInCurve: Curves.easeOutCubic,
    switchOutCurve: Curves.easeInCubic,
    transitionBuilder: (child, animation) => FadeTransition(
      opacity: animation,
      child: SlideTransition(
        position: Tween<Offset>(
          begin: const Offset(0, 0.03),
          end: Offset.zero,
        ).animate(animation),
        child: child,
      ),
    ),
    // 전환 중 겹치는 이전 화면은 터치와 접근성 탐색에서 제외한다.
    layoutBuilder: (current, previous) => Stack(
      fit: StackFit.expand,
      children: [
        for (final child in [...previous, ?current])
          IgnorePointer(
            key: child.key,
            ignoring: child != current,
            child: ExcludeSemantics(excluding: child != current, child: child),
          ),
      ],
    ),
    child: Column(
      key: ValueKey(livePlaying),
      spacing: 4,
      children: [
        if (livePlaying && sections.isNotEmpty) ...[
          _compactTempo(context, song),
          Expanded(child: _liveSections(song, sections)),
        ] else ...[
          if (controller.performanceMode && !livePlaying)
            _sectionTimeline(context, song, sections),
          Expanded(child: _beatsAndTempo(song, editable: !livePlaying)),
        ],
      ],
    ),
  );

  Widget _header(BuildContext context, Preset? song) {
    final locked = controller.locked;
    final performance = controller.performanceMode;
    final compact = MediaQuery.sizeOf(context).width < 420;
    final iconStyle = IconButton.styleFrom(
      minimumSize: Size.zero,
      fixedSize: Size(compact ? 40 : 48, 48),
      padding: EdgeInsets.zero,
      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
    );
    final lockLabel = locked ? '잠금 해제' : '잠금';
    return Column(
      children: [
        Row(
          children: [
            SizedBox(
              width: compact ? 108 : 136,
              height: 48,
              child: SegmentedButton<bool>(
                segments: const [
                  ButtonSegment(
                    value: false,
                    label: FittedBox(fit: BoxFit.scaleDown, child: Text('기본')),
                  ),
                  ButtonSegment(
                    value: true,
                    label: FittedBox(fit: BoxFit.scaleDown, child: Text('공연 모드')),
                  ),
                ],
                selected: {performance},
                showSelectedIcon: false,
                expandedInsets: EdgeInsets.zero,
                style: SegmentedButton.styleFrom(
                  backgroundColor: StageTheme.card,
                  foregroundColor: StageTheme.mutedText,
                  selectedBackgroundColor: StageTheme.accentWhite,
                  selectedForegroundColor: StageTheme.background,
                  padding: const EdgeInsets.symmetric(horizontal: 2),
                  textStyle: _label.copyWith(fontSize: 13),
                  shape: const RoundedRectangleBorder(borderRadius: _corners),
                ),
                onSelectionChanged: locked
                    ? null
                    : (modes) => controller.setPerformanceMode(modes.single),
              ),
            ),
            if (performance) ...[
              const SizedBox(width: 6),
              Expanded(
                child: Row(
                  children: [
                    Flexible(child: _songChip(context, song)),
                    if (song != null)
                      IconButton(
                        tooltip: '프리셋 편집',
                        style: iconStyle,
                        icon: const Icon(Icons.edit_outlined, size: 21),
                        onPressed: locked
                            ? null
                            : () => _open(
                                context,
                                PresetEditorScreen(
                                  preset: song,
                                  repository: controller.repository,
                                  engine: controller.engine,
                                ),
                              ),
                      ),
                  ],
                ),
              ),
            ] else
              const Spacer(),
            IconButton(
              tooltip: lockLabel,
              style: iconStyle,
              color: locked ? StageTheme.signalRed : StageTheme.text,
              onPressed: controller.toggleLock,
              icon: FittedBox(
                fit: BoxFit.scaleDown,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(locked ? Icons.lock : Icons.lock_open, size: 20),
                    Text(lockLabel, style: _label.copyWith(fontSize: 10)),
                  ],
                ),
              ),
            ),
            IconButton(
              tooltip: '설정',
              style: iconStyle,
              icon: const Icon(Icons.settings_outlined),
              onPressed: locked ? null : () => _openSettings(context),
            ),
          ],
        ),
        if (!performance) ...[
          const SizedBox(height: 6),
          Row(
            children: [
              Expanded(
                child: Text(
                  '자유 메트로놈',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: _label.copyWith(fontSize: 17),
                ),
              ),
              OutlinedButton.icon(
                onPressed: locked ? null : () => _saveToSetlist(context),
                icon: const Icon(Icons.playlist_add_rounded, size: 20),
                label: const Text('공연 모드에 저장'),
                style: OutlinedButton.styleFrom(
                  minimumSize: const Size(0, 38),
                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  padding: const EdgeInsets.symmetric(horizontal: 10),
                  backgroundColor: _glass,
                ),
              ),
            ],
          ),
        ],
      ],
    );
  }

  Widget _songChip(BuildContext context, Preset? song) => Tooltip(
    message: '셋리스트 관리',
    child: Material(
      color: _glass,
      shape: _glassShape,
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: controller.locked ? null : () => _openSetlist(context),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 8),
          child: SizedBox(
            height: 40,
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Flexible(
                  child: Text(
                    song?.title ?? '곡 선택',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: _label.copyWith(fontSize: 15, fontWeight: FontWeight.w700),
                  ),
                ),
                const SizedBox(width: 4),
                const Text('▾', style: TextStyle(color: StageTheme.mutedText)),
              ],
            ),
          ),
        ),
      ),
    ),
  );

  Widget _badge(String text, Color color) => DecoratedBox(
    decoration: BoxDecoration(
      color: color == StageTheme.signalRed ? color.withAlpha(24) : StageTheme.card,
      border: Border.all(color: StageTheme.border),
      borderRadius: BorderRadius.circular(12),
    ),
    child: Padding(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
      child: Text(text, style: _label.copyWith(fontSize: 13, color: color)),
    ),
  );

  Widget _controlRow(List<Widget> children) => FittedBox(
    fit: BoxFit.scaleDown,
    child: Row(mainAxisSize: MainAxisSize.min, spacing: 8, children: children),
  );

  Widget _opening(BuildContext context, Preset song) {
    final locked = controller.locked;
    final countIn = song.countInBars > 0;
    return _controlRow([
      OutlinedButton(
        onPressed: locked ? null : () => _showPadSettings(context),
        style: _toggleStyle(false),
        child: Text('키 ${song.key}'),
      ),
      OutlinedButton(
        onPressed: locked ? null : controller.togglePad,
        style: _toggleStyle(controller.padOn),
        child: Text(controller.padOn ? '패드 켜짐' : '패드 꺼짐'),
      ),
      Semantics(
        toggled: countIn,
        child: OutlinedButton(
          onPressed: locked ? null : controller.toggleCountIn,
          style: _toggleStyle(countIn),
          child: const Text('카운트인'),
        ),
      ),
      if (controller.engine.isCountingIn)
        _badge('카운트인 중', StageTheme.signalRed),
    ]);
  }

  ButtonStyle _toggleStyle(bool active) => OutlinedButton.styleFrom(
    foregroundColor: active ? StageTheme.signalRed : StageTheme.text,
    backgroundColor: active
        ? StageTheme.signalRed.withAlpha(24)
        : StageTheme.surfaceElevated,
    side: active ? const BorderSide(color: StageTheme.signalRed) : _hairline,
    textStyle: _label,
    minimumSize: const Size(0, 38),
    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
    padding: const EdgeInsets.symmetric(horizontal: 10),
  );

  Future<void> _showPadSettings(BuildContext context) =>
      showModalBottomSheet<void>(
        context: context,
        backgroundColor: StageTheme.card,
        isScrollControlled: true,
        useSafeArea: true,
        showDragHandle: true,
        builder: (context) => ListenableBuilder(
          listenable: controller,
          builder: (context, _) {
            final song = controller.current;
            if (song == null) return const SizedBox.shrink();
            final beats = song.padSustainBeats;
            final volume = (song.padVolume * 100).round();
            final locked = controller.locked;
            const choices = {
              0: '카운트인 직후',
              4: '4박',
              8: '8박',
              16: '16박',
              -1: '계속 유지',
            };

            return SafeArea(
              top: false,
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 20),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text('패드 키', style: _label.copyWith(fontSize: 20)),
                        ),
                        TextButton(
                          onPressed: () => Navigator.pop(context),
                          child: const Text('완료'),
                        ),
                      ],
                    ),
                    GridView(
                      shrinkWrap: true,
                      physics: const NeverScrollableScrollPhysics(),
                      gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                        crossAxisCount: 4,
                        mainAxisExtent: 48,
                        crossAxisSpacing: 6,
                        mainAxisSpacing: 6,
                      ),
                      padding: EdgeInsets.zero,
                      children: [
                        for (final root in keys)
                          OutlinedButton(
                            style: _toggleStyle(song.key == root),
                            onPressed: locked ? null : () => controller.setKeyRoot(root),
                            child: Text(root),
                          ),
                      ],
                    ),
                    const SizedBox(height: 22),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        const Text('패드 볼륨', style: _label),
                        Text('$volume%', style: _label),
                      ],
                    ),
                    Slider(
                      value: song.padVolume,
                      divisions: 100,
                      activeColor: StageTheme.signalRed,
                      label: '$volume%',
                      onChanged: locked ? null : controller.setPadVolume,
                    ),
                    const SizedBox(height: 8),
                    const Text('패드 유지 박자 수', style: _label),
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 6,
                      children: [
                        for (final choice in choices.entries)
                          ChoiceChip(
                            label: Text(choice.value),
                            selected: choice.key == beats,
                            showCheckmark: false,
                            selectedColor: StageTheme.signalRed.withAlpha(32),
                            side: choice.key == beats
                                ? const BorderSide(color: StageTheme.signalRed)
                                : _hairline,
                            onSelected: locked
                                ? null
                                : (_) => controller.setPadSustainBeats(choice.key),
                          ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        IconButton.outlined(
                          tooltip: '한 박 줄이기',
                          onPressed: locked || beats <= 1
                              ? null
                              : () => controller.setPadSustainBeats(beats - 1),
                          icon: const Icon(Icons.remove),
                        ),
                        SizedBox(
                          width: 124,
                          child: Text(
                            beats < 1 ? '박자 지정' : '$beats박 유지',
                            textAlign: TextAlign.center,
                            style: _label,
                          ),
                        ),
                        IconButton.outlined(
                          tooltip: '한 박 늘리기',
                          onPressed: locked || beats >= 32
                              ? null
                              : () => controller.setPadSustainBeats(
                                  beats < 1 ? 1 : beats + 1,
                                ),
                          icon: const Icon(Icons.add),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            );
          },
        ),
      );

  Widget _sectionEditButton(
    BuildContext context,
    Preset song, {
    required bool empty,
  }) => TextButton(
    style: _editStyle,
    onPressed: controller.locked ? null : () => _editSections(context, song),
    child: Text(empty ? '+ 섹션 추가' : '섹션 편집'),
  );

  Widget _sectionTimeline(
    BuildContext context,
    Preset song,
    List<PresetSection> sections,
  ) {
    final index = controller.currentSectionIndex;
    final start = sections.elementAtOrNull(index ?? 0);
    return Column(
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                start == null
                    ? '섹션 타임라인을 설정해 보세요'
                    : '시작: ${start.label} · ${start.barCount}마디',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: _label.copyWith(
                  fontSize: 14,
                  color: start == null ? StageTheme.mutedText : StageTheme.text,
                ),
              ),
            ),
            const SizedBox(width: 6),
            _sectionEditButton(context, song, empty: sections.isEmpty),
          ],
        ),
        if (sections.isNotEmpty)
          _SectionRail(
            key: ValueKey(song.id),
            currentIndex: index,
            itemCount: sections.length,
            itemBuilder: (_, i) => _railCard(sections[i], i),
          ),
      ],
    );
  }

  Widget _railCard(PresetSection section, int index) {
    final selected = controller.currentSectionIndex == index;
    return _sectionCard(
      index,
      selected: selected,
      color: selected ? StageTheme.signalRed.withAlpha(28) : _glass,
      side: selected
          ? const BorderSide(color: StageTheme.signalRed, width: 2)
          : _hairline,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 10),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(
                  Icons.circle,
                  size: 10,
                  color: Color(sectionColorFor(section.label)),
                ),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    section.label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: _label.copyWith(fontSize: 17, fontWeight: FontWeight.w800),
                  ),
                ),
              ],
            ),
            Text(
              '${section.barCount}마디',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: _label.copyWith(
                fontSize: 14,
                color: selected ? StageTheme.text : StageTheme.mutedText,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _liveSections(Preset song, List<PresetSection> sections) {
    final activeIdx =
        (controller.currentSectionIndex ?? controller.queuedSectionIndex ?? 0)
            .clamp(0, sections.length - 1)
            .toInt();
    final active = sections[activeIdx];
    final isMainPlaying = controller.playing && !controller.engine.isCountingIn;
    final otherIndices = [
      for (var i = 0; i < sections.length; i++)
        if (i != activeIdx) i,
    ];
    final nextTargetIdx = controller.queuedSectionIndex ??
        (controller.repeatCurrentSection
            ? null
            : (activeIdx + 1 < sections.length ? activeIdx + 1 : null));
    final nextSection = nextTargetIdx == null
        ? null
        : sections[nextTargetIdx.clamp(0, sections.length - 1).toInt()];
    final songIndex = activeIdx == sections.length - 1 && song.autoAdvanceNextSong
        ? controller.index
        : -1;
    final nextSong = songIndex < 0
        ? null
        : controller.songs.elementAtOrNull(songIndex + 1);

    final started = isMainPlaying &&
        (controller.currentSectionIndex != null || controller.isQueuedJumpCueBar);
    // 카운트인 중 예약하면 현재 섹션이 정해지기 전에 안내 마디가 시작될 수 있다.
    final remaining = max(1, controller.barsUntilSectionTransition);
    final lastBar = started && remaining == 1;
    final String preview;
    if (!started) {
      final start = controller.queuedSectionIndex == null
          ? active
          : nextSection ?? active;
      preview = controller.engine.isCountingIn
          ? '카운트인 · 시작: ${start.label}'
          : '시작: ${start.label} · ${start.barCount}마디';
    } else {
      final target = controller.repeatCurrentSection
          ? active.label
          : nextSection?.label ?? nextSong?.title;
      preview = target == null
          ? '곡 종료까지 ${remaining}마디 남음'
          : '다음: $target · ${remaining}마디 남음';
    }

    final singleRow = sections.length <= 3 || otherIndices.length <= 2;
    final targetPosition = nextTargetIdx == null
        ? -1
        : otherIndices.indexOf(nextTargetIdx);
    return MediaQuery.withClampedTextScaling(
      maxScaleFactor: 1.1,
      child: LayoutBuilder(
        builder: (context, size) {
          const previewHeight = 24.0;
          const minCardHeight = 106.0;
          final gap = size.maxHeight < 300 ? 6.0 : 10.0;
          final beatHeight = min(64.0, max(28.0, size.maxHeight * 0.16));
          final room = size.maxHeight - beatHeight - previewHeight - gap * 3;
          // 그리드 두 줄을 먼저 확보하고, 재생 전환 중에는 현재 카드를 더 줄인다.
          final short = room < minCardHeight + 2 * 72 + _LiveSectionGrid.rowGap;
          final rowHeight = singleRow
              ? min(84.0, max(64.0, room * 0.35))
              : (short ? 60.0 : 72.0);
          final footerHeight = otherIndices.isEmpty
              ? previewHeight
              : singleRow
              ? rowHeight
              : rowHeight * 2 + _LiveSectionGrid.rowGap;
          final cardHeight = min(156.0, max(48.0, room - footerHeight));
          final grid = _LiveSectionGrid(
            key: ValueKey(song.id),
            activeIdx: activeIdx,
            targetPosition: targetPosition,
            rowHeight: rowHeight,
            itemCount: otherIndices.length,
            itemBuilder: (_, position) {
              final i = otherIndices[position];
              return _remainingSectionCard(
                sections[i],
                i,
                isNext: i == nextTargetIdx,
                isPast: i < activeIdx,
              );
            },
          );
          return Column(
            spacing: gap,
            mainAxisAlignment: singleRow
                ? MainAxisAlignment.spaceEvenly
                : MainAxisAlignment.start,
            children: [
              _fittedBeats(song, size.maxWidth, beatHeight),
              SizedBox(
                height: previewHeight,
                child: Center(
                  child: Text(
                    preview,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: _label.copyWith(
                      fontSize: 15,
                      height: 1.2,
                      fontWeight: lastBar ? FontWeight.w800 : FontWeight.w600,
                      color: lastBar ? StageTheme.signalRed : StageTheme.text,
                    ),
                  ),
                ),
              ),
              SizedBox(
                width: double.infinity,
                height: cardHeight,
                child: _activeSectionCard(
                  active,
                  activeIdx,
                  playing: isMainPlaying,
                  compact: cardHeight < 72,
                ),
              ),
              if (otherIndices.isEmpty)
                SizedBox(
                  height: previewHeight,
                  child: Text(
                    nextSong == null ? '마지막 섹션' : '다음 곡: ${nextSong.title}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: _label.copyWith(fontSize: 14, color: StageTheme.mutedText),
                  ),
                )
              else if (singleRow)
                SizedBox(height: rowHeight, child: grid)
              else
                Expanded(child: grid),
            ],
          );
        },
      ),
    );
  }

  Widget _activeSectionCard(
    PresetSection active,
    int index, {
    required bool playing,
    required bool compact,
  }) {
    final bars = Text(
      playing
          ? '${controller.currentSectionBar} / ${active.barCount} 마디'
          : '${active.barCount}마디',
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: _label.copyWith(
        fontSize: 18,
        height: 1.15,
        fontWeight: FontWeight.w700,
        color: StageTheme.text,
      ),
    );
    return _sectionCard(
      index,
      selected: true,
      color: StageTheme.signalRed.withAlpha(32),
      side: const BorderSide(color: StageTheme.signalRed, width: 2.2),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisAlignment: MainAxisAlignment.spaceEvenly,
          children: [
            Row(
              children: [
                Icon(
                  Icons.circle,
                  size: 12,
                  color: Color(sectionColorFor(active.label)),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    active.label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: _label.copyWith(
                      fontSize: 28,
                      height: 1.1,
                      fontWeight: FontWeight.w800,
                      color: StageTheme.accentWhite,
                    ),
                  ),
                ),
                if (compact) ...[const SizedBox(width: 8), bars],
                if (controller.repeatCurrentSection) ...[
                  const SizedBox(width: 8),
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(20),
                      color: StageTheme.signalRed,
                    ),
                    child: Text(
                      '1회 반복',
                      style: _label.copyWith(
                        fontSize: 13,
                        color: StageTheme.background,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
                ],
              ],
            ),
            if (!compact) bars,
            LinearProgressIndicator(
              value: playing ? controller.currentSectionBar / active.barCount : 0.0,
              color: StageTheme.signalRed,
              backgroundColor: StageTheme.border,
              borderRadius: BorderRadius.circular(3),
              minHeight: 6,
            ),
          ],
        ),
      ),
    );
  }

  Widget _remainingSectionCard(
    PresetSection section,
    int index, {
    required bool isNext,
    required bool isPast,
  }) {
    final isQueued = controller.queuedSectionIndex == index;
    final highlighted = isNext || isQueued;
    return _sectionCard(
      index,
      color: highlighted ? StageTheme.surfaceElevated : StageTheme.card,
      side: highlighted
          ? BorderSide(color: StageTheme.accentWhite.withAlpha(115), width: 1.4)
          : _hairline,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          crossAxisAlignment: CrossAxisAlignment.start,
          spacing: 2,
          children: [
            Row(
              children: [
                Icon(
                  Icons.circle,
                  size: 9,
                  color: Color(sectionColorFor(section.label)),
                ),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    section.label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: _label.copyWith(
                      fontSize: 15,
                      height: 1.15,
                      fontWeight: highlighted ? FontWeight.w700 : FontWeight.w600,
                      color: isPast && !isQueued
                          ? StageTheme.mutedText
                          : StageTheme.text,
                    ),
                  ),
                ),
              ],
            ),
            FittedBox(
              fit: BoxFit.scaleDown,
              child: Row(
                mainAxisSize: MainAxisSize.min,
                spacing: 8,
                children: [
                  Text(
                    '${section.barCount}마디',
                    style: _label.copyWith(
                      fontSize: 13,
                      height: 1.15,
                      color: StageTheme.mutedText,
                    ),
                  ),
                  if (highlighted)
                    Text(
                      isQueued ? '이동 예약' : '다음',
                      style: _label.copyWith(
                        fontSize: 12,
                        height: 1.15,
                        color: StageTheme.mutedText,
                      ),
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _sectionCard(
    int index, {
    bool selected = false,
    required Color color,
    required BorderSide side,
    required Widget child,
  }) => Semantics(
    button: true,
    selected: selected,
    enabled: !controller.locked,
    child: Material(
      color: color,
      shape: _glassShape.copyWith(side: side),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: controller.locked
            ? null
            : () async {
                controller.tapSectionCard(index);
                await HapticFeedback.selectionClick();
              },
        child: child,
      ),
    ),
  );

  Widget _beatsAndTempo(Preset song, {required bool editable}) => LayoutBuilder(
    builder: (context, size) => Column(
      mainAxisAlignment: MainAxisAlignment.center,
      spacing: 4,
      children: [
        _fittedBeats(
          song,
          size.maxWidth,
          max(size.maxHeight / 3, size.maxHeight - 116),
        ),
        Text(
          '분당 박자 수',
          style: _label.copyWith(
            fontSize: 12,
            color: StageTheme.mutedText,
            letterSpacing: 1.0,
          ),
        ),
        Flexible(child: _tempo(song)),
        _rhythm(context, song, editable: editable),
      ],
    ),
  );

  // 16박도 두 줄 안에 배치하고, 화면이 짧으면 박자 표시를 줄인다.
  Widget _fittedBeats(Preset song, double width, double height) => ConstrainedBox(
    constraints: BoxConstraints(maxHeight: height),
    child: FittedBox(
      fit: BoxFit.scaleDown,
      child: ConstrainedBox(
        constraints: BoxConstraints(maxWidth: max(width, 8 * 42.0)),
        child: _beats(song),
      ),
    ),
  );

  Widget _beats(Preset song) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 4),
    child: Wrap(
      alignment: WrapAlignment.center,
      spacing: song.accents.length >= 8 ? 0 : 6,
      runSpacing: 4,
      children: [
        for (final (i, accent) in song.accents.indexed)
          _beat(i, accent, controller.beat?.beatNumber == i + 1),
      ],
    ),
  );

  Widget _beat(int index, int accent, bool active) {
    final number = index + 1;
    final muted = accent == 0;
    final lit = active && !muted;
    const levels = ['무음', '약', '중', '강'];
    const borders = [
      StageTheme.surfaceElevated,
      StageTheme.border,
      StageTheme.skyBlue,
      StageTheme.signalRed,
    ];
    final onTap = controller.locked
        ? null
        : () => controller.cycleBeatAccent(index);
    return Semantics(
      label: '$number박 ${levels[accent]}',
      button: true,
      enabled: !controller.locked,
      selected: active,
      excludeSemantics: true,
      onTap: onTap,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: Container(
          key: ValueKey('beat-$number'),
          width: 38,
          height: 38,
          margin: const EdgeInsets.all(2),
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: lit
                ? StageTheme.signalRed
                : muted ? StageTheme.background : StageTheme.card,
            border: Border.all(
              color: muted && active ? StageTheme.disabled : borders[accent],
              width: accent >= 2 ? 2 : 1,
            ),
            boxShadow: lit
                ? [
                    BoxShadow(
                      color: StageTheme.signalRed.withAlpha(accent >= 2 ? 160 : 100),
                      blurRadius: accent >= 2 ? 20 : 12,
                    ),
                  ]
                : null,
          ),
          child: Stack(
            alignment: Alignment.center,
            children: [
              Text(
                '$number',
                style: _label.copyWith(
                  color: lit
                      ? StageTheme.background
                      : muted ? StageTheme.disabled : StageTheme.text,
                  fontSize: 16,
                  fontWeight: FontWeight.w700,
                ),
              ),
              if (muted)
                const Positioned(
                  right: 1,
                  bottom: 1,
                  child: Icon(Icons.volume_off, size: 13, color: StageTheme.mutedText),
                ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _tempo(Preset song) {
    const style = TextStyle(
      fontFamily: 'Pretendard',
      fontFeatures: [FontFeature.tabularFigures()],
      color: StageTheme.accentWhite,
      fontSize: 144,
      height: 1.05,
      fontWeight: FontWeight.w800,
      letterSpacing: -5,
    );
    return _TempoDial(
      controller: controller,
      child: SizedBox(
        width: double.infinity,
        child: FittedBox(
          fit: BoxFit.contain,
          child: Stack(
            alignment: Alignment.center,
            children: [
              const ExcludeSemantics(
                child: Visibility(
                  visible: false,
                  maintainSize: true,
                  maintainAnimation: true,
                  maintainState: true,
                  child: Text('000.0', style: style),
                ),
              ),
              Text(song.bpm.toStringAsFixed(1), style: style),
            ],
          ),
        ),
      ),
    );
  }

  Widget _compactTempo(BuildContext context, Preset song) => _controlRow([
    _TempoDial(
      controller: controller,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.baseline,
        textBaseline: TextBaseline.alphabetic,
        children: [
          Text(
            song.bpm.toStringAsFixed(1),
            style: _label.copyWith(
              color: StageTheme.accentWhite,
              fontSize: 44,
              height: 1.05,
              fontWeight: FontWeight.w800,
            ),
          ),
          const SizedBox(width: 4),
          Text(
            'BPM',
            style: _label.copyWith(fontSize: 14, color: StageTheme.mutedText),
          ),
        ],
      ),
    ),
    _meterText(song),
  ]);

  Widget _adjustments(Preset song) => Row(
    children: [
      for (final (label, delta) in const [
        ('-1', -1.0),
        ('-0.1', -0.1),
        ('+0.1', 0.1),
        ('+1', 1.0),
      ])
        Expanded(
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 3),
            child: OutlinedButton(
              style: OutlinedButton.styleFrom(
                minimumSize: const Size(0, 44),
                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                padding: EdgeInsets.zero,
                backgroundColor: StageTheme.card,
                foregroundColor: StageTheme.accentWhite,
                disabledBackgroundColor: StageTheme.card,
                disabledForegroundColor: StageTheme.disabled,
                side: _hairline,
                textStyle: const TextStyle(
                  fontFamily: 'Pretendard',
                  fontFeatures: [FontFeature.tabularFigures()],
                  fontSize: 18,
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

  String _meterLabel(Preset song) =>
      '${song.meter} · ${subdivisions[song.subdivision]!}';

  Widget _meterText(Preset song) => Text(
    _meterLabel(song),
    style: _label.copyWith(fontSize: 16, color: StageTheme.text),
  );

  Widget _rhythm(BuildContext context, Preset song, {required bool editable}) {
    if (!editable) return _meterText(song);
    return Semantics(
      label: '박자 설정',
      value: _meterLabel(song),
      button: true,
      enabled: !controller.locked,
      child: InkWell(
        borderRadius: BorderRadius.circular(10),
        onTap: controller.locked ? null : () => _editMeter(context, song),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
          child: ExcludeSemantics(child: _meterText(song)),
        ),
      ),
    );
  }

  Widget _transport(Preset? song, {required bool livePlaying}) {
    final canTap = !livePlaying && song != null && !controller.locked;
    final stopping = controller.playing || controller.loading;
    final tapping = canTap && controller.tapping;
    const style = TextStyle(
      fontFamily: 'Pretendard',
      fontSize: 24,
      fontWeight: FontWeight.w600,
    );
    return SizedBox(
      height: controller.performanceMode ? 68 : 76,
      child: LayoutBuilder(
        builder: (context, size) => Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            AnimatedContainer(
              duration: _playTransition,
              curve: Curves.easeOutCubic,
              width: livePlaying ? 0 : (size.maxWidth + 10) / 2,
              padding: EdgeInsets.only(right: livePlaying ? 0 : 10),
              child: Material(
                color: tapping ? StageTheme.signalRed.withAlpha(60) : _glass,
                shape: tapping
                    ? _glassShape.copyWith(
                        side: const BorderSide(color: StageTheme.signalRed),
                      )
                    : _glassShape,
                animationDuration: Duration.zero,
                child: livePlaying
                    ? null
                    : Semantics(
                        button: true,
                        enabled: canTap,
                        onTap: canTap ? controller.tap : null,
                        child: Listener(
                          behavior: HitTestBehavior.opaque,
                          onPointerDown: canTap ? (_) => controller.tap() : null,
                          child: Center(
                            child: FittedBox(
                              fit: BoxFit.scaleDown,
                              child: Text(
                                '탭',
                                style: style.copyWith(
                                  color: canTap
                                      ? StageTheme.accentWhite
                                      : StageTheme.disabled,
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
              ),
            ),
            Expanded(
              child: FilledButton.icon(
                style: FilledButton.styleFrom(
                  shape: const RoundedRectangleBorder(borderRadius: _corners),
                  backgroundColor: stopping
                      ? StageTheme.signalRed
                      : StageTheme.accentWhite,
                  foregroundColor: StageTheme.background,
                  iconColor: StageTheme.background,
                  padding: EdgeInsets.zero,
                  textStyle: style,
                ),
                onPressed: song == null ? null : controller.togglePlay,
                icon: Icon(stopping ? Icons.stop : Icons.play_arrow, size: 30),
                label: Text(stopping ? '정지' : '재생'),
              ),
            ),
          ],
        ),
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
    final title = song?.title ?? boundary;
    Future<void> move() async {
      controller.move(previous ? -1 : 1);
      await HapticFeedback.selectionClick();
    }

    return Semantics(
      label: previous ? '이전 곡' : '다음 곡',
      value: title,
      button: true,
      enabled: enabled,
      excludeSemantics: true,
      onTap: enabled ? move : null,
      child: OutlinedButton(
        style: OutlinedButton.styleFrom(
          minimumSize: const Size(62, 62),
          fixedSize: const Size.fromHeight(62),
          visualDensity: VisualDensity.standard,
          padding: const EdgeInsets.symmetric(horizontal: 8),
          backgroundColor: _glass,
          disabledBackgroundColor: _glass,
          side: _glassShape.side,
          shape: _glassShape,
        ),
        onPressed: enabled ? move : null,
        child: Icon(
          previous ? Icons.skip_previous_rounded : Icons.skip_next_rounded,
          size: 44,
          color: enabled ? StageTheme.accentWhite : StageTheme.disabled,
        ),
      ),
    );
  }
}

class _LiveSectionGrid extends StatefulWidget {
  const _LiveSectionGrid({
    super.key,
    required this.activeIdx,
    required this.targetPosition,
    required this.rowHeight,
    required this.itemCount,
    required this.itemBuilder,
  });

  static const rowGap = 6.0;
  final int activeIdx;
  final int targetPosition;
  final double rowHeight;
  final int itemCount;
  final IndexedWidgetBuilder itemBuilder;

  @override
  State<_LiveSectionGrid> createState() => _LiveSectionGridState();
}

class _LiveSectionGridState extends State<_LiveSectionGrid> {
  final _scroll = ScrollController(keepScrollOffset: false);

  @override
  void initState() {
    super.initState();
    _showTargetRow();
  }

  @override
  void didUpdateWidget(_LiveSectionGrid oldWidget) {
    super.didUpdateWidget(oldWidget);
    // 박자 갱신이나 이동 예약 중에는 연주자가 직접 옮긴 위치를 유지한다.
    if (widget.activeIdx != oldWidget.activeIdx) _showTargetRow();
  }

  void _showTargetRow() {
    if (widget.targetPosition < 0 || widget.itemCount <= 2) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_scroll.hasClients) return;
      final row = widget.targetPosition ~/ 2;
      final top = row * (widget.rowHeight + _LiveSectionGrid.rowGap);
      final offset = top.clamp(0.0, _scroll.position.maxScrollExtent).toDouble();
      if (offset != _scroll.offset) _scroll.jumpTo(offset);
    });
  }

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final behavior = ScrollConfiguration.of(context);
    return ScrollConfiguration(
      behavior: behavior.copyWith(
        dragDevices: {...behavior.dragDevices, PointerDeviceKind.mouse},
      ),
      child: GridView.builder(
        controller: _scroll,
        primary: false,
        padding: EdgeInsets.zero,
        physics: widget.itemCount <= 2
            ? const NeverScrollableScrollPhysics()
            : const AlwaysScrollableScrollPhysics(),
        gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
          crossAxisCount: 2,
          mainAxisExtent: widget.rowHeight,
          mainAxisSpacing: _LiveSectionGrid.rowGap,
          crossAxisSpacing: 8,
        ),
        itemCount: widget.itemCount,
        itemBuilder: widget.itemBuilder,
      ),
    );
  }
}

class _SectionRail extends StatefulWidget {
  const _SectionRail({
    super.key,
    required this.currentIndex,
    required this.itemCount,
    required this.itemBuilder,
  });

  final int? currentIndex;
  final int itemCount;
  final IndexedWidgetBuilder itemBuilder;

  @override
  State<_SectionRail> createState() => _SectionRailState();
}

class _SectionRailState extends State<_SectionRail> {
  static const _width = 126.0;
  static const _gap = 8.0;
  final _scroll = ScrollController();

  @override
  void didUpdateWidget(_SectionRail oldWidget) {
    super.didUpdateWidget(oldWidget);
    // 섹션이 바뀔 때만 따라가 연주자가 다른 카드를 살펴볼 수 있게 한다.
    final index = widget.currentIndex;
    if (index == null || index == oldWidget.currentIndex) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_scroll.hasClients) return;
      final position = _scroll.position;
      final left = index * (_width + _gap);
      if (left >= position.pixels &&
          left + _width <= position.pixels + position.viewportDimension) {
        return;
      }
      _scroll.animateTo(
        left.clamp(0.0, position.maxScrollExtent).toDouble(),
        duration: const Duration(milliseconds: 180),
        curve: Curves.easeOut,
      );
    });
  }

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => SizedBox(
    height: 72.0,
    child: MediaQuery.withClampedTextScaling(
      maxScaleFactor: 1.1,
      child: ListView.separated(
        controller: _scroll,
        scrollDirection: Axis.horizontal,
        padding: EdgeInsets.zero,
        itemCount: widget.itemCount,
        separatorBuilder: (_, _) => const SizedBox(width: _gap),
        itemBuilder: (context, index) => SizedBox(
          width: _width,
          child: widget.itemBuilder(context, index),
        ),
      ),
    ),
  );
}

class _TempoDial extends StatefulWidget {
  const _TempoDial({required this.controller, required this.child});

  final PlayerController controller;
  final Widget child;

  @override
  State<_TempoDial> createState() => _TempoDialState();
}

class _TempoDialState extends State<_TempoDial> {
  static const _pixelsPerStep = 18.0;
  double _distance = 0;

  void _drag(DragUpdateDetails details) {
    final controller = widget.controller;
    if (controller.locked) return;
    _distance -= details.delta.dy;
    while (_distance.abs() >= _pixelsPerStep) {
      final step = _distance > 0 ? 1 : -1;
      _distance -= step * _pixelsPerStep;
      final before = controller.current?.bpm;
      controller.adjustBpmByDial(step);
      if (controller.current?.bpm == before) {
        _distance = 0;
        break;
      }
      HapticFeedback.selectionClick();
    }
  }

  @override
  Widget build(BuildContext context) {
    final locked = widget.controller.locked;
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      dragStartBehavior: DragStartBehavior.down,
      onVerticalDragStart: locked ? null : (_) => _distance = 0,
      onVerticalDragUpdate: locked ? null : _drag,
      child: widget.child,
    );
  }
}
