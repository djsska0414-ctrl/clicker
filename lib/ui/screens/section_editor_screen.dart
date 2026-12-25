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
    if (from == to) return;
    setState(() {
      final moved = _sections.removeAt(from);
      _sections.insert(to, moved);
    });
  }

  void _save() {
    final repository = widget.repository;
    final saved = repository.getPreset(widget.preset.id);
    final now = DateTime.now().millisecondsSinceEpoch;
    // 기존 곡은 프리셋 편집 화면에서 작성 중인 다른 설정을 그대로 둔다.
    final preset = (saved ?? widget.preset).copyWith(
      sectionVoiceCue: _voiceCue,
      autoAdvanceNextSong: widget.preset.autoAdvanceNextSong,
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
    } on FormatException {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            '섹션 타임라인을 저장할 수 없습니다. 곡과 섹션 설정을 확인해 주세요.',
          ),
        ),
      );
      return;
    }
    widget.onSaved?.call(sections, _voiceCue, preset.autoAdvanceNextSong);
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

  Widget _summary() {
    final preset = widget.preset;
    final bars = _sections.fold<int>(0, (sum, section) => sum + section.bars);
    final seconds = (bars * preset.numerator * 60 / preset.bpm).round();
    final remainder = (seconds % 60).toString().padLeft(2, '0');
    return Card(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 16),
        child: Text(
          '총 ${bars}마디 · 예상 길이 ${seconds ~/ 60}분 ${remainder}초 · ${preset.bpm.toStringAsFixed(1)} BPM',
          style: _text,
          textAlign: TextAlign.center,
        ),
      ),
    );
  }

  Future<void> _showSectionPicker() {
    return showModalBottomSheet<void>(
      context: context,
      backgroundColor: StageTheme.card,
      isScrollControlled: true,
      useSafeArea: true,
      showDragHandle: true,
      builder: (sheetContext) => SafeArea(
        top: false,
        child: SingleChildScrollView(
          padding: const EdgeInsets.only(bottom: 12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 0, 20, 12),
                child: Text(
                  '추가할 섹션 선택',
                  style: _text.copyWith(
                    fontSize: 20,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              for (final name in sectionTypeOrder)
                ListTile(
                  contentPadding: const EdgeInsets.symmetric(horizontal: 20),
                  leading: _dot(name),
                  minLeadingWidth: 0,
                  title: Text(name, style: _text),
                  trailing: Text(
                    '기본 ${sectionDefaultBarsFor(name)}마디',
                    style: _muted,
                  ),
                  onTap: () {
                    _add(name);
                    Navigator.pop(sheetContext);
                  },
                ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _addSectionCard(double cardWidth) {
    return SizedBox(
      width: cardWidth,
      child: Card(
        color: StageTheme.surfaceElevated,
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: _showSectionPicker,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 90),
            child: const Column(
              mainAxisAlignment: MainAxisAlignment.center,
              spacing: 4,
              children: [
                Icon(Icons.add_rounded, size: 24, color: StageTheme.text),
                Text('섹션 추가', style: _text),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _cardHeader(int index, PresetSection section) {
    return Row(
      children: [
        const Icon(
          Icons.drag_indicator_rounded,
          size: 16,
          color: StageTheme.mutedText,
          semanticLabel: '길게 눌러 드래그하여 순서 변경',
        ),
        const SizedBox(width: 2),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 2),
          decoration: BoxDecoration(
            color: StageTheme.surfaceElevated,
            borderRadius: BorderRadius.circular(6),
          ),
          child: Text(
            (index + 1).toString().padLeft(2, '0'),
            style: _muted.copyWith(fontSize: 11, fontWeight: FontWeight.w600),
          ),
        ),
        const SizedBox(width: 6),
        _dot(section.name),
        const SizedBox(width: 5),
        Expanded(
          child: Text(
            section.name,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: _text.copyWith(fontSize: 14, fontWeight: FontWeight.w700),
          ),
        ),
        SizedBox(
          width: 30,
          child: IconButton(
            tooltip: '섹션 삭제',
            icon: const Icon(Icons.close_rounded, size: 18),
            color: StageTheme.mutedText,
            onPressed: () => setState(() => _sections.removeAt(index)),
          ),
        ),
      ],
    );
  }

  Widget _barStepper(int index, PresetSection section) {
    final bars = section.bars;
    void changeBars(int value) {
      setState(() => _sections[index] = section.copyWith(bars: value));
    }

    return Material(
      color: StageTheme.surfaceElevated,
      borderRadius: BorderRadius.circular(12),
      child: Row(
        children: [
          IconButton(
            tooltip: '한 마디 줄이기',
            icon: const Icon(Icons.remove_rounded, size: 18),
            onPressed: bars > 1 ? () => changeBars(bars - 1) : null,
          ),
          Expanded(
            child: FittedBox(
              fit: BoxFit.scaleDown,
              child: Text(
                '${bars}마디',
                semanticsLabel: '${bars}마디',
                style: _text,
              ),
            ),
          ),
          IconButton(
            tooltip: '한 마디 늘리기',
            icon: const Icon(Icons.add_rounded, size: 18),
            onPressed: bars < 64 ? () => changeBars(bars + 1) : null,
          ),
        ],
      ),
    );
  }

  Widget _sectionCard(int index, {required bool highlighted}) {
    final section = _sections[index];
    return Card(
      color: StageTheme.card,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: BorderSide(
          color: highlighted ? StageTheme.signalRed : StageTheme.border,
        ),
      ),
      child: IconButtonTheme(
        data: IconButtonThemeData(
          style: IconButton.styleFrom(
            minimumSize: const Size(36, 40),
            padding: EdgeInsets.zero,
            tapTargetSize: MaterialTapTargetSize.shrinkWrap,
            disabledForegroundColor: StageTheme.disabled,
          ),
        ),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(8, 2, 8, 8),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              _cardHeader(index, section),
              _barStepper(index, section),
            ],
          ),
        ),
      ),
    );
  }

  Widget _draggableCard(int index, double width) {
    return SizedBox(
      key: ValueKey(_sections[index].id),
      width: width,
      child: DragTarget<int>(
        onWillAcceptWithDetails: (details) => details.data != index,
        onAcceptWithDetails: (details) => _reorder(details.data, index),
        builder: (context, candidates, rejected) {
          final card = _sectionCard(index, highlighted: candidates.isNotEmpty);
          return LongPressDraggable<int>(
            data: index,
            maxSimultaneousDrags: 1,
            feedback: SizedBox(
              width: width,
              child: Transform.scale(
                scale: 0.94,
                child: Theme(data: StageTheme.dark, child: card),
              ),
            ),
            childWhenDragging: Opacity(opacity: 0.35, child: card),
            child: card,
          );
        },
      ),
    );
  }

  Widget _voiceCueOption() {
    return Card(
      clipBehavior: Clip.antiAlias,
      child: SwitchListTile(
        contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
        title: const Text('섹션 전환 시 보이스 안내', style: _text),
        subtitle: const Text(
          '카운트인 및 전환 직전 마디에 섹션 보이스 + 2-3-4(5박 이상 1-2-3-4) 재생',
          style: _muted,
        ),
        activeTrackColor: StageTheme.signalRed,
        activeThumbColor: StageTheme.background,
        value: _voiceCue,
        onChanged: (value) => setState(() => _voiceCue = value),
      ),
    );
  }

  Widget _timeline(BuildContext context, BoxConstraints constraints) {
    const padding = EdgeInsets.fromLTRB(16, 12, 16, 32);
    const gap = 10.0;
    final columns = constraints.maxWidth >= 540 ? 3 : 2;
    final available = constraints.maxWidth - padding.horizontal;
    final cardWidth = (available - gap * (columns - 1)) / columns;

    return Padding(
      padding: padding,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _summary(),
          const SizedBox(height: 20),
          Wrap(
            spacing: gap,
            runSpacing: gap,
            children: [
              for (var index = 0; index < _sections.length; index++)
                _draggableCard(index, cardWidth),
              _addSectionCard(cardWidth),
            ],
          ),
          const SizedBox(height: 20),
          _voiceCueOption(),
        ],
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
          child: Align(
            alignment: Alignment.topCenter,
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 672),
              child: SingleChildScrollView(
                child: LayoutBuilder(builder: _timeline),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
