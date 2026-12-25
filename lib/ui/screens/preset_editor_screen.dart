import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../audio/audio_engine_adapter.dart';
import '../../data/models/clicker_models.dart';
import '../../data/repositories/clicker_repository.dart';
import '../../domain/tap_tempo_calculator.dart';
import '../../theme/stage_theme.dart';
import '../widgets/meter_subdivision_sheet.dart';
import 'section_editor_screen.dart';

class PresetEditorScreen extends StatefulWidget {
  const PresetEditorScreen({super.key,required this.preset, required this.repository,required this.engine});
  final Preset preset;
  final ClickerRepository repository;
  final AudioEngineAdapter engine;
  @override
  State<PresetEditorScreen> createState()=>_PresetEditorScreenState();
}

class _PresetEditorScreenState extends State<PresetEditorScreen> {
  late Preset draft = widget.preset;
  bool get isNew => widget.repository.getPreset(draft.id) == null;
  late final title = TextEditingController(text: draft.title);
  final form = GlobalKey<FormState>();

  @override
  void dispose() {
    title.dispose();
    super.dispose();
  }

  void update(Preset next) => setState(() => draft = next);

  void save() {
    if (!form.currentState!.validate()) return;
    final now = DateTime.now().millisecondsSinceEpoch;
    final updated = draft.copyWith(
      title: title.text.trim(),
      bpm: TapTempoCalculator.normalizeBpm(draft.bpm),
      createdAt: isNew ? now : draft.createdAt,
      updatedAt: now,
      clearIntroAssetId: true,
    );
    widget.repository.savePreset(updated);
    Navigator.pop(context, updated);
  }

  static const _label = TextStyle(
    fontFamily: StageTheme.fontFamily,
    fontSize: 14,
    fontWeight: FontWeight.w500,
    color: StageTheme.mutedText,
    fontFeatures: [FontFeature.tabularFigures()],
  );
  static const _value = TextStyle(
    fontFamily: StageTheme.fontFamily,
    fontSize: 16,
    fontWeight: FontWeight.w400,
    color: StageTheme.text,
    fontFeatures: [FontFeature.tabularFigures()],
  );
  static const _button = TextStyle(
    fontFamily: StageTheme.fontFamily,
    fontSize: 15,
    fontWeight: FontWeight.w600,
    fontFeatures: [FontFeature.tabularFigures()],
  );
  static const _edge = BorderSide(color: StageTheme.border, width: 1);
  static const _corners = BorderRadius.all(Radius.circular(12));

  Widget _section(String label, IconData icon, List<Widget> children) {
    return Card(
      color: StageTheme.card,
      elevation: 0,
      margin: EdgeInsets.zero,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.all(Radius.circular(16)),
        side: _edge,
      ),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Icon(icon, color: StageTheme.signalRed, size: 21),
                const SizedBox(width: 9),
                Expanded(
                  child: Semantics(
                    header: true,
                    child: Text(
                      label,
                      style: _value.copyWith(
                        fontSize: 18,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                ),
              ],
            ),
            for (final child in children) ...[
              const SizedBox(height: 16),
              child,
            ],
          ],
        ),
      ),
    );
  }

  Widget _picker(
    String label,
    Map<String, String> items,
    String value,
    ValueChanged<String> select,
  ) {
    return DropdownButtonFormField<String>(
      initialValue: value,
      isExpanded: true,
      style: _value,
      dropdownColor: StageTheme.surfaceElevated,
      borderRadius: _corners,
      icon: const Icon(Icons.expand_more, color: StageTheme.mutedText),
      decoration: InputDecoration(labelText: label),
      items: [
        for (final item in items.entries)
          DropdownMenuItem(value: item.key, child: Text(item.value)),
      ],
      onChanged: (next) {
        if (next != null) select(next);
      },
    );
  }

  Widget _tempoAndMeter() {
    return ElevatedButton(
      style: ElevatedButton.styleFrom(
        backgroundColor: StageTheme.surfaceElevated,
        foregroundColor: StageTheme.text,
        surfaceTintColor: Colors.transparent,
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
        side: _edge,
        shape: const RoundedRectangleBorder(borderRadius: _corners),
      ),
      onPressed: () async {
        FocusScope.of(context).unfocus();
        final value = await MeterSubdivisionSheet.show(context, draft, showTempo: true);
        if (mounted && value != null) update(value);
      },
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text('빠르기 · 박자 · 세분박', style: _label.copyWith(fontSize: 12)),
                Wrap(
                  spacing: 12,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Text(
                      '${draft.bpm.toStringAsFixed(1)} BPM',
                      style: _value.copyWith(
                        fontSize: 22,
                        fontWeight: FontWeight.w800,
                        color: StageTheme.accentWhite,
                      ),
                    ),
                    Text(
                      '${draft.meter} · ${subdivisions[draft.subdivision]}',
                      style: _button,
                    ),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          const Icon(Icons.chevron_right, color: StageTheme.mutedText),
        ],
      ),
    );
  }

  Widget _songInfo() {
    return _section('곡 정보', Icons.music_note_outlined, [
      TextFormField(
        controller: title,
        style: _value.copyWith(fontWeight: FontWeight.w700),
        textInputAction: TextInputAction.done,
        decoration: const InputDecoration(labelText: '곡명'),
        validator: (v) =>
            v == null || v.trim().isEmpty ? '곡명을 입력해 주세요.' : null,
      ),
      _tempoAndMeter(),
      _picker('클릭 음색', sounds, draft.sound,
          (v) => update(draft.copyWith(sound: v))),
    ]);
  }

  Future<void> _editSections() async {
    if (!form.currentState!.validate()) return;
    final preset = draft.copyWith(
      title: title.text.trim(),
      bpm: TapTempoCalculator.normalizeBpm(draft.bpm),
    );
    final saved = await Navigator.push<bool>(
      context,
      MaterialPageRoute(
        builder: (_) => SectionEditorScreen(
          preset: preset,
          repository: widget.repository,
        ),
      ),
    );
    if (!mounted || saved != true) return;
    final updated = widget.repository.getPreset(draft.id);
    if (updated == null) return;
    update(draft.copyWith(
      sectionVoiceCue: updated.sectionVoiceCue,
      createdAt: updated.createdAt,
    ));
  }

  Widget _timeline() {
    final sections = widget.repository.sectionsFor(draft.id);
    final bars = sections.fold<int>(0, (sum, section) => sum + section.bars);
    return Card(
      clipBehavior: Clip.antiAlias,
      child: ListTile(
        contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
        leading: const Icon(Icons.timeline_rounded, color: StageTheme.signalRed),
        title: Text(
          '섹션 타임라인',
          style: _value.copyWith(fontSize: 18, fontWeight: FontWeight.w700),
        ),
        subtitle: Text('현재 ${sections.length}개 섹션 · 총 ${bars}마디', style: _label),
        trailing: const Icon(Icons.chevron_right, color: StageTheme.mutedText),
        onTap: _editSections,
      ),
    );
  }

  Widget _keyPicker() {
    return LayoutBuilder(
      builder: (context, constraints) {
        const gap = 6.0;
        final minWidth = math.max(40.0, MediaQuery.textScalerOf(context).scale(34));
        final columns = (constraints.maxWidth + gap) >= 6 * (minWidth + gap)
            ? 6
            : (constraints.maxWidth + gap) >= 4 * (minWidth + gap) ? 4 : 3;
        final width = (constraints.maxWidth - gap * (columns - 1)) / columns;
        return Wrap(
          spacing: gap,
          runSpacing: gap,
          children: [
            for (final note in keys)
              SizedBox(
                width: width,
                child: ChoiceChip(
                  label: Center(child: Text(note)),
                  labelPadding: EdgeInsets.zero,
                  padding: const EdgeInsets.symmetric(vertical: 10),
                  labelStyle: _button.copyWith(
                    color: draft.key == note ? StageTheme.background : StageTheme.text,
                  ),
                  shape: const RoundedRectangleBorder(borderRadius: _corners),
                  side: draft.key == note
                      ? const BorderSide(color: StageTheme.signalRed)
                      : _edge,
                  backgroundColor: StageTheme.surfaceElevated,
                  selectedColor: StageTheme.signalRed,
                  selected: draft.key == note,
                  showCheckmark: false,
                  onSelected: (_) => update(draft.copyWith(key: note)),
                ),
              ),
          ],
        );
      },
    );
  }

  Widget _padSustain() {
    const choices = {
      0: '카운트인 직후(0박)',
      4: '4박',
      8: '8박',
      16: '16박',
      -1: '계속 유지(-1)',
    };
    final beats = draft.padSustainBeats;
    void select(int value) => update(draft.copyWith(padSustainBeats: value));

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const Text('패드 유지', style: _label),
        const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          runSpacing: 4,
          children: [
            for (final choice in choices.entries)
              ChoiceChip(
                label: Text(choice.value),
                selected: beats == choice.key,
                showCheckmark: false,
                backgroundColor: StageTheme.surfaceElevated,
                selectedColor: StageTheme.signalRed,
                labelStyle: _button.copyWith(
                  color: beats == choice.key ? StageTheme.background : StageTheme.text,
                ),
                onSelected: (_) => select(choice.key),
              ),
          ],
        ),
        const SizedBox(height: 8),
        Row(
          children: [
            const Expanded(child: Text('직접 조절(1~32박)', style: _label)),
            IconButton(
              tooltip: '한 박 줄이기',
              onPressed: beats > 1 ? () => select(beats - 1) : null,
              icon: const Icon(Icons.remove),
            ),
            Text(beats > 0 ? '$beats박' : '—', style: _value),
            IconButton(
              tooltip: '한 박 늘리기',
              onPressed: beats < 32 ? () => select(beats > 0 ? beats + 1 : 1) : null,
              icon: const Icon(Icons.add),
            ),
          ],
        ),
        Slider(
          value: beats > 0 ? beats.toDouble() : 1.0,
          min: 1,
          max: 32,
          divisions: 31,
          activeColor: StageTheme.accentWhite,
          inactiveColor: StageTheme.border,
          label: beats > 0 ? '$beats박' : null,
          semanticFormatterCallback: (v) => '${v.round()}박',
          onChanged: (v) => select(v.round()),
        ),
      ],
    );
  }

  Widget _countIn() {
    return SegmentedButton<int>(
      showSelectedIcon: false,
      style: ButtonStyle(
        textStyle: const WidgetStatePropertyAll(_button),
        side: const WidgetStatePropertyAll(_edge),
        shape: const WidgetStatePropertyAll(
          RoundedRectangleBorder(borderRadius: _corners),
        ),
        padding: const WidgetStatePropertyAll(EdgeInsets.symmetric(vertical: 12)),
        backgroundColor: WidgetStateProperty.resolveWith((states) =>
            states.contains(WidgetState.selected)
                ? StageTheme.signalRed
                : StageTheme.surfaceElevated),
        foregroundColor: WidgetStateProperty.resolveWith((states) =>
            states.contains(WidgetState.selected)
                ? StageTheme.background
                : StageTheme.text),
      ),
      segments: [
        for (var n = 0; n <= 2; n++)
          ButtonSegment(value: n, label: Text(n == 0 ? '없음' : '$n마디')),
      ],
      selected: {draft.countInBars},
      onSelectionChanged: (v) => update(draft.copyWith(countInBars: v.first)),
    );
  }

  Widget _countInSection() {
    return _section('카운트인', Icons.record_voice_over_outlined, [
      _countIn(),
      _picker('카운트 보이스팩', voicePacks, draft.voicePack,
          (v) => update(draft.copyWith(voicePack: v))),
      SwitchListTile(
        contentPadding: EdgeInsets.zero,
        activeTrackColor: StageTheme.signalRed,
        activeThumbColor: StageTheme.background,
        title: const Text('카운트인에 클릭 포함', style: _button),
        value: draft.countInWithClick,
        onChanged: (v) => update(draft.copyWith(countInWithClick: v)),
      ),
    ]);
  }

  Widget _padSection() {
    return _section('패드', Icons.piano_outlined, [
      SwitchListTile(
        contentPadding: EdgeInsets.zero,
        activeTrackColor: StageTheme.signalRed,
        activeThumbColor: StageTheme.background,
        title: const Text('패드 사용', style: _button),
        subtitle: Text(draft.padType == 'open_5th' ? '개방 5도' : '패드 음색', style: _label),
        value: draft.padEnabled,
        onChanged: (v) => update(draft.copyWith(padEnabled: v)),
      ),
      const Text('곡의 키', style: _label),
      _keyPicker(),
      _padSustain(),
    ]);
  }

  Widget _nextSongSection() {
    return _section('다음 곡 전환', Icons.skip_next_rounded, [
      SwitchListTile(
        contentPadding: EdgeInsets.zero,
        activeTrackColor: StageTheme.signalRed,
        activeThumbColor: StageTheme.background,
        title: const Text('다음 곡으로 자동 이어가기', style: _button),
        subtitle: const Text(
          '마지막 섹션 종료 시 Next Song 안내 후 다음 곡으로 자동 전환',
          style: _label,
        ),
        value: draft.autoAdvanceNextSong,
        onChanged: (v) => update(draft.copyWith(autoAdvanceNextSong: v)),
      ),
    ]);
  }

  @override
  Widget build(BuildContext context) {
    final theme = StageTheme.dark;
    return Theme(
      data: theme.copyWith(
        inputDecorationTheme: theme.inputDecorationTheme.copyWith(
          labelStyle: _label,
          floatingLabelStyle: _label,
          errorStyle: _label.copyWith(color: StageTheme.signalRed, fontSize: 12),
          contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 16),
        ),
      ),
      child: Scaffold(
        backgroundColor: StageTheme.background,
        appBar: AppBar(
          backgroundColor: StageTheme.background,
          scrolledUnderElevation: 0,
          centerTitle: false,
          titleSpacing: 0,
          title: Text(
            isNew ? '새 프리셋' : '프리셋 편집',
            style: _value.copyWith(fontSize: 20, fontWeight: FontWeight.w700),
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
                  textStyle: _button,
                  shape: const StadiumBorder(),
                ),
                onPressed: save,
                icon: const Icon(Icons.check_rounded, size: 18),
                label: const Text('저장'),
              ),
            ),
          ],
        ),
        body: SafeArea(
          child: Form(
            key: form,
            autovalidateMode: AutovalidateMode.onUserInteraction,
            child: SingleChildScrollView(
              keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 32),
              child: Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 640),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      _songInfo(),
                      const SizedBox(height: 16),
                      _countInSection(),
                      const SizedBox(height: 16),
                      _timeline(),
                      const SizedBox(height: 16),
                      _padSection(),
                      const SizedBox(height: 16),
                      _nextSongSection(),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
