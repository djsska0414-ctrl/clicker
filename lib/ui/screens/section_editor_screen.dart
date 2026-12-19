import 'package:flutter/material.dart';

import '../../data/models.dart';
import '../../data/repositories/clicker_repository.dart';
import '../../theme/stage_theme.dart';

class SectionEditorScreen extends StatefulWidget {
  const SectionEditorScreen({
    super.key,
    required this.preset,
    required this.repository,
    this.onSaved,
  });

  final Preset preset;
  final ClickerRepository repository;
  final void Function(
    List<PresetSection> sections,
    bool sectionVoiceCue,
    bool autoAdvanceNextSong,
  )? onSaved;

  @override
  State<SectionEditorScreen> createState() => _SectionEditorScreenState();
}

class _SectionEditorScreenState extends State<SectionEditorScreen> {
  late final _sections = [
    for (final section in widget.repository.sectionsFor(widget.preset.id))
      section.copyWith(bars: section.bars.clamp(1, 64).toInt()),
  ];
  late bool _voiceCue = widget.preset.sectionVoiceCue;
  late bool _autoAdvance = widget.preset.autoAdvanceNextSong;
  int _nextId = 0;

  static const _text = TextStyle(
    fontFamily: StageTheme.fontFamily,
    color: StageTheme.text,
    fontSize: 15,
    fontWeight: FontWeight.w600,
    fontFeatures: [FontFeature.tabularFigures()],
  );
  static const _muted = TextStyle(
    fontFamily: StageTheme.fontFamily,
    color: StageTheme.mutedText,
    fontSize: 13,
    fontWeight: FontWeight.w500,
    fontFeatures: [FontFeature.tabularFigures()],
  );

  void _add(String name) {
    final preset = widget.preset;
    final section = PresetSection(
      id: 'section-${DateTime.now().microsecondsSinceEpoch}-${_nextId++}',
      presetId: preset.id,
      name: name,
      sortOrder: _sections.length,
      bars: sectionDefaultBarsFor(name),
      bpm: preset.bpm,
      numerator: preset.numerator,
      denominator: preset.denominator,
      subdivision: preset.subdivision,
    );
    setState(() => _sections.add(section));
  }

  void _reorder(int from, int to) {
    setState(() {
      final moved = _sections.removeAt(from);
      _sections.insert(to > from ? to - 1 : to, moved);
    });
  }

  void _save() {
    final repository = widget.repository;
    final saved = repository.getPreset(widget.preset.id);
    final now = DateTime.now().millisecondsSinceEpoch;
    // 기존 곡은 프리셋 편집 화면에서 작성 중인 다른 설정을 그대로 둔다.
    final preset = (saved ?? widget.preset).copyWith(
      sectionVoiceCue: _voiceCue,
      autoAdvanceNextSong: _autoAdvance,
      createdAt: saved?.createdAt ?? now,
      updatedAt: now,
    );
    final sections = [
      for (final (index, section) in _sections.indexed)
        section.copyWith(sortOrder: index),
    ];
    try {
      // 새 곡은 섹션의 소속을 검사하기 전에 먼저 등록한다.
      if (saved == null) repository.savePreset(preset);
      repository.replaceSections(preset, sections);
    } on FormatException catch (error) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(error.message)),
      );
      return;
    }
    widget.onSaved?.call(sections, _voiceCue, _autoAdvance);
    Navigator.pop(context, true);
  }

  Widget _dot(String name) => Container(
    width: 9,
    height: 9,
    decoration: BoxDecoration(
      shape: BoxShape.circle,
      color: Color(sectionColorFor(name)),
    ),
  );

  Widget _header() {
    final preset = widget.preset;
    final bars = _sections.fold<int>(0, (sum, section) => sum + section.bars);
    final seconds = (bars * preset.numerator * 60 / preset.bpm).round();
    final remainder = (seconds % 60).toString().padLeft(2, '0');
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Card(
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 16),
            child: Text(
              '총 ${bars}마디 · 예상 길이 ${seconds ~/ 60}분 ${remainder}초 · '
              '${preset.bpm.toStringAsFixed(1)} BPM',
              style: _text,
              textAlign: TextAlign.center,
            ),
          ),
        ),
        const SizedBox(height: 10),
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Row(
            children: [
              for (final name in sectionTypeOrder)
                Padding(
                  padding: const EdgeInsets.only(right: 8),
                  child: ActionChip(
                    avatar: Center(child: _dot(name)),
                    label: Text('+ $name'),
                    labelStyle: _text.copyWith(fontSize: 14),
                    onPressed: () => _add(name),
                  ),
                ),
            ],
          ),
        ),
        const SizedBox(height: 10),
        if (_sections.isEmpty)
          const Padding(
            padding: EdgeInsets.symmetric(vertical: 32),
            child: Text(
              '위에서 섹션을 선택해 추가하세요.',
              textAlign: TextAlign.center,
              style: _muted,
            ),
          ),
      ],
    );
  }

  Widget _sectionRow(BuildContext context, int index) {
    final section = _sections[index];
    final bars = section.bars;
    void changeBars(int value) {
      setState(() => _sections[index] = section.copyWith(bars: value));
    }

    return Card(
      key: ValueKey(section.id),
      margin: const EdgeInsets.only(bottom: 8),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 6, horizontal: 4),
        child: Row(
          children: [
            ReorderableDragStartListener(
              index: index,
              child: const SizedBox(
                width: 36,
                height: 48,
                child: Icon(
                  Icons.drag_handle_rounded,
                  color: StageTheme.mutedText,
                  semanticLabel: '드래그하여 순서 변경',
                ),
              ),
            ),
            Text((index + 1).toString().padLeft(2, '0'), style: _muted),
            const SizedBox(width: 10),
            _dot(section.name),
            const SizedBox(width: 8),
            Expanded(child: Text(section.name, style: _text)),
            DecoratedBox(
              decoration: BoxDecoration(
                color: StageTheme.surfaceElevated,
                borderRadius: BorderRadius.circular(12),
              ),
              child: Row(
                children: [
                  IconButton(
                    tooltip: '한 마디 줄이기',
                    icon: const Icon(Icons.remove, size: 18),
                    onPressed: bars > 1 ? () => changeBars(bars - 1) : null,
                  ),
                  SizedBox(
                    width: 28,
                    child: Text(
                      '$bars',
                      semanticsLabel: '${bars}마디',
                      textAlign: TextAlign.center,
                      style: _text,
                    ),
                  ),
                  IconButton(
                    tooltip: '한 마디 늘리기',
                    icon: const Icon(Icons.add, size: 18),
                    onPressed: bars < 64 ? () => changeBars(bars + 1) : null,
                  ),
                ],
              ),
            ),
            IconButton(
              tooltip: '섹션 삭제',
              color: StageTheme.mutedText,
              icon: const Icon(Icons.delete_outline_rounded, size: 20),
              onPressed: () => setState(() => _sections.removeAt(index)),
            ),
          ],
        ),
      ),
    );
  }

  Widget _option(
    String title,
    String subtitle,
    bool value,
    ValueChanged<bool> onChanged,
  ) {
    return Card(
      clipBehavior: Clip.antiAlias,
      child: SwitchListTile(
        contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
        title: Text(title, style: _text),
        subtitle: Text(subtitle, style: _muted),
        activeTrackColor: StageTheme.signalRed,
        activeThumbColor: StageTheme.background,
        value: value,
        onChanged: onChanged,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Theme(
      data: StageTheme.dark,
      child: Scaffold(
        appBar: AppBar(
          centerTitle: false,
          titleSpacing: 0,
          scrolledUnderElevation: 0,
          title: Text(
            '섹션 타임라인 편집',
            style: _text.copyWith(fontSize: 20, fontWeight: FontWeight.w700),
          ),
          actions: [
            Padding(
              padding: const EdgeInsets.only(right: 16),
              child: FilledButton.icon(
                style: FilledButton.styleFrom(
                  backgroundColor: StageTheme.accentWhite,
                  foregroundColor: StageTheme.background,
                  minimumSize: const Size(80, 38),
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  shape: const StadiumBorder(),
                  textStyle: _text.copyWith(color: StageTheme.background),
                ),
                onPressed: _save,
                icon: const Icon(Icons.check_rounded, size: 18),
                label: const Text('저장'),
              ),
            ),
          ],
        ),
        body: SafeArea(
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 672),
              child: ReorderableListView.builder(
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 32),
                header: _header(),
                buildDefaultDragHandles: false,
                itemCount: _sections.length,
                itemBuilder: _sectionRow,
                onReorder: _reorder,
                footer: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    const SizedBox(height: 8),
                    _option(
                      '섹션 전환 시 보이스 안내',
                      '전환 직전 마디에 영어 보이스 큐 재생',
                      _voiceCue,
                      (value) => setState(() => _voiceCue = value),
                    ),
                    const SizedBox(height: 12),
                    _option(
                      '다음 곡으로 자동 이어가기',
                      '마지막 섹션 종료 시 셋리스트 다음 곡으로 자동 전환',
                      _autoAdvance,
                      (value) => setState(() => _autoAdvance = value),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
