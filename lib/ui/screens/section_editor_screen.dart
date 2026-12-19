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
    } on FormatException {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'Could not save the timeline. Check the song and section settings.',
          ),
        ),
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

  Widget _summary() {
    final preset = widget.preset;
    final bars = _sections.fold<int>(0, (sum, section) => sum + section.bars);
    final seconds = (bars * preset.numerator * 60 / preset.bpm).round();
    final remainder = (seconds % 60).toString().padLeft(2, '0');
    return Card(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 16),
        child: Text(
          '$bars Bars · Est. ${seconds ~/ 60}:$remainder · '
          '${preset.bpm.toStringAsFixed(1)} BPM',
          style: _text,
          textAlign: TextAlign.center,
        ),
      ),
    );
  }

  Widget _palette() {
    return Wrap(
      spacing: 8,
      runSpacing: 8,
      children: [
        for (final name in sectionTypeOrder)
          ActionChip(
            avatar: Center(child: _dot(name)),
            label: Text('+ $name'),
            labelStyle: _text.copyWith(fontSize: 14),
            labelPadding: const EdgeInsets.only(left: 4, right: 2),
            padding: const EdgeInsets.all(8),
            materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
            onPressed: () => _add(name),
          ),
      ],
    );
  }

  Widget _cardHeader(int index, PresetSection section) {
    return Row(
      children: [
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
            tooltip: 'Remove section',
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
            tooltip: 'Decrease bars',
            icon: const Icon(Icons.remove_rounded, size: 18),
            onPressed: bars > 1 ? () => changeBars(bars - 1) : null,
          ),
          Expanded(
            child: FittedBox(
              fit: BoxFit.scaleDown,
              child: Text(
                '$bars Bars',
                semanticsLabel: '$bars bars',
                style: _text,
              ),
            ),
          ),
          IconButton(
            tooltip: 'Increase bars',
            icon: const Icon(Icons.add_rounded, size: 18),
            onPressed: bars < 64 ? () => changeBars(bars + 1) : null,
          ),
        ],
      ),
    );
  }

  Widget _orderControls(int index) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        IconButton(
          tooltip: 'Move earlier',
          icon: const Icon(Icons.chevron_left_rounded),
          onPressed: index == 0 ? null : () => _reorder(index, index - 1),
        ),
        const Icon(
          Icons.drag_indicator_rounded,
          size: 20,
          color: StageTheme.disabled,
          semanticLabel: 'Long press and drag to reorder',
        ),
        IconButton(
          tooltip: 'Move later',
          icon: const Icon(Icons.chevron_right_rounded),
          onPressed: index == _sections.length - 1
              ? null
              : () => _reorder(index, index + 1),
        ),
      ],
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
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              _cardHeader(index, section),
              _barStepper(index, section),
              _orderControls(index),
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
          const Text('Add Section', style: _text),
          const SizedBox(height: 10),
          _palette(),
          const SizedBox(height: 20),
          if (_sections.isEmpty)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 24),
              child: Text(
                'Tap a section above to build your timeline.',
                textAlign: TextAlign.center,
                style: _muted,
              ),
            )
          else
            Wrap(
              spacing: gap,
              runSpacing: gap,
              children: [
                for (var index = 0; index < _sections.length; index++)
                  _draggableCard(index, cardWidth),
              ],
            ),
          const SizedBox(height: 20),
          _option(
            'Section Voice Cue',
            'Announce next section + 3-2-1 on last bar',
            _voiceCue,
            (value) => setState(() => _voiceCue = value),
          ),
          const SizedBox(height: 12),
          _option(
            'Auto-Advance Next Song',
            'Continue to the next song in setlist at the end',
            _autoAdvance,
            (value) => setState(() => _autoAdvance = value),
          ),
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
            'Section Timeline',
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
                label: const Text('Save'),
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
