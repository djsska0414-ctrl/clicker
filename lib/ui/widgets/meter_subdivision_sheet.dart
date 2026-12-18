import 'package:flutter/material.dart';

import '../../data/models.dart';
import '../../theme/stage_theme.dart';

const _line = Color(0xFF262932);
const _raised = Color(0xFF17191F);

class MeterSubdivisionSheet extends StatefulWidget {
  const MeterSubdivisionSheet({super.key, required this.preset});
  final Preset preset;

  static Future<Preset?> show(BuildContext context, Preset preset) =>
      showModalBottomSheet<Preset>(
        context: context,
        isScrollControlled: true,
        useSafeArea: true,
        backgroundColor: const Color(0xFF0E1014),
        elevation: 0,
        showDragHandle: true,
        shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
          side: BorderSide(color: _line, width: 1),
        ),
        builder: (_) => MeterSubdivisionSheet(preset: preset),
      );

  @override
  State<MeterSubdivisionSheet> createState() => _MeterSubdivisionSheetState();
}

class _MeterSubdivisionSheetState extends State<MeterSubdivisionSheet> {
  late Preset draft = widget.preset;
  static const labels = ['무음', '약', '중', '강'];

  // 분자를 잠시 줄였다가 늘려도 편집 중이던 뒷박의 강세를 보존한다.
  late final levels = List<int>.generate(16, (i) =>
      i < widget.preset.accents.length ? widget.preset.accents[i] : 1);

  Widget number(String label, int value, List<int> choices, ValueChanged<int> changed) {
    return Expanded(
      child: DropdownButtonFormField<int>(
        initialValue: value,
        dropdownColor: _raised,
        borderRadius: BorderRadius.circular(12),
        decoration: InputDecoration(labelText: label),
        items: [
          for (final n in choices) DropdownMenuItem(value: n, child: Text('$n')),
        ],
        onChanged: (n) {
          if (n != null) setState(() => changed(n));
        },
      ),
    );
  }

  Widget accent(int i, int level) {
    final fill = switch (level) {
      3 => StageTheme.roseRed,
      2 => StageTheme.roseRed.withAlpha(40),
      1 => _raised,
      _ => StageTheme.background,
    };
    final ink = switch (level) {
      3 => StageTheme.background,
      2 => StageTheme.roseRed,
      1 => StageTheme.text,
      _ => StageTheme.mutedText,
    };
    return Semantics(
      label: '${i + 1}박 ${labels[level]}',
      button: true,
      hint: '누르면 다음 강세로 바뀝니다.',
      child: Material(
        color: fill,
        clipBehavior: Clip.antiAlias,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(12),
          side: BorderSide(color: level >= 2 ? StageTheme.roseRed : _line),
        ),
        child: InkWell(
          key: ValueKey('accent-$i'),
          onTap: () => setState(() {
            levels[i] = (level + 1) % labels.length;
            draft = draft.copyWith(accents: levels.sublist(0, draft.numerator));
          }),
          child: ConstrainedBox(
            constraints: const BoxConstraints(minWidth: 56, minHeight: 64),
            child: Stack(
              alignment: Alignment.center,
              children: [
                Padding(
                  padding: const EdgeInsets.all(8),
                  child: ExcludeSemantics(
                    child: Text(
                      '${i + 1}\n${labels[level]}',
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontFamily: 'Pretendard', fontWeight: FontWeight.w700, color: ink,
                      ),
                    ),
                  ),
                ),
                if (level == 0)
                  const Positioned(
                    top: 4,
                    right: 4,
                    child: Icon(Icons.volume_off, size: 14, color: StageTheme.mutedText),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget subdivision(String key, String label) {
    final selected = draft.subdivision == key;
    return ChoiceChip(
      label: Text(label),
      selected: selected,
      selectedColor: StageTheme.roseRed,
      backgroundColor: _raised,
      showCheckmark: false,
      side: BorderSide(color: selected ? StageTheme.roseRed : _line),
      labelStyle: TextStyle(
        fontFamily: 'Pretendard',
        fontWeight: FontWeight.w600,
        color: selected ? StageTheme.background : StageTheme.text,
      ),
      onSelected: (_) => setState(() => draft = draft.copyWith(subdivision: key)),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context).textTheme;
    final heading = theme.titleMedium?.copyWith(fontWeight: FontWeight.w700);
    return SafeArea(
      top: false,
      child: ConstrainedBox(
        constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height * .86),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          Flexible(
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text('박자와 세분박', style: theme.headlineSmall?.copyWith(fontWeight: FontWeight.w700)),
                const SizedBox(height: 24),
                Row(children: [
                  number('분자', draft.numerator, List.generate(16, (i) => i + 1), (n) {
                    draft = draft.copyWith(numerator: n, accents: levels.sublist(0, n));
                  }),
                  const Padding(
                    padding: EdgeInsets.symmetric(horizontal: 16),
                    child: Text('/', style: TextStyle(
                      fontFamily: 'Pretendard', fontSize: 24, color: StageTheme.mutedText,
                    )),
                  ),
                  number('분모', draft.denominator, denominators,
                    (n) => draft = draft.copyWith(denominator: n)),
                ]),
                const SizedBox(height: 24),
                Text('박자별 강세', style: heading),
                const SizedBox(height: 4),
                Text('각 박을 누르면 무음 · 약 · 중 · 강 순서로 바뀝니다.',
                  style: theme.bodySmall?.copyWith(color: StageTheme.mutedText)),
                const SizedBox(height: 12),
                Wrap(spacing: 8, runSpacing: 8, children: [
                  for (final (i, level) in draft.accents.indexed) accent(i, level),
                ]),
                const SizedBox(height: 24),
                Text('세분박', style: heading),
                const SizedBox(height: 6),
                Wrap(spacing: 8, runSpacing: 4, children: [
                  for (final entry in subdivisions.entries) subdivision(entry.key, entry.value),
                ]),
                const SizedBox(height: 20),
                Row(children: [
                  Expanded(child: Text('세분박 음량', style: heading)),
                  Text('${(draft.subdivisionVolume * 100).round()}%',
                    style: heading?.copyWith(color: StageTheme.roseRed)),
                ]),
                Slider(
                  value: draft.subdivisionVolume,
                  divisions: 100,
                  activeColor: StageTheme.roseRed,
                  inactiveColor: _line,
                  onChanged: (v) => setState(() => draft = draft.copyWith(subdivisionVolume: v)),
                ),
              ]),
            ),
          ),
          const Divider(height: 1, thickness: 1, color: _line),
          Padding(
            padding: const EdgeInsets.all(16),
            child: SizedBox(
              width: double.infinity,
              child: FilledButton(
                style: FilledButton.styleFrom(
                  backgroundColor: const Color(0xFFFFFFFF),
                  foregroundColor: StageTheme.background,
                ),
                onPressed: () => Navigator.pop(context, draft),
                child: const Text('적용'),
              ),
            ),
          ),
        ]),
      ),
    );
  }
}
