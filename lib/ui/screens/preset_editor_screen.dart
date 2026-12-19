import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../audio/audio_engine_adapter.dart';
import '../../audio/wav_audio.dart';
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
  late IntroAsset? asset = draft.hasIntro ? widget.repository.getIntroAsset(draft.introAssetId!) : null;
  late final title = TextEditingController(text:draft.title);
  late final bpm = TextEditingController(text:draft.bpm.toStringAsFixed(1));
  late final path = TextEditingController(text:asset?.filePath ?? '');
  final form = GlobalKey<FormState>();
  WavAudio? audio;
  Timer? preview;
  Timer? _analysisDelay;
  bool busy=false;
  String? message;

  @override
  void dispose(){
    _analysisDelay?.cancel();
    stopPreview();
    title.dispose();
    bpm.dispose();
    path.dispose();
    super.dispose();
  }

  void update(Preset next) => setState(()=>draft=next);
  void stopPreview() {
    if (preview == null) return;
    preview?.cancel();
    preview=null;
    widget.engine..stop()..clearIntro();
  }

  void _changePath(String value) {
    _analysisDelay?.cancel();
    stopPreview();
    setState(() {audio=null;asset=null;message=null;});
    if (value.trim().toLowerCase().endsWith('.wav')) {
      _analysisDelay = Timer(const Duration(milliseconds: 550), () async {
        if (mounted && !busy) await analyze();
      });
    }
  }
  double? get typedBpm => double.tryParse(bpm.text.replaceAll(',','.'));
  bool get valid => typedBpm!=null && typedBpm!>=20 && typedBpm!<=300;
  void suggest(double ratio) {
    bpm.text=TapTempoCalculator.normalizeBpm(asset!.detectedBpm!*ratio).toStringAsFixed(1);
  }

  Future<bool> analyze() async {
    _analysisDelay?.cancel();
    final file = path.text.trim();
    if(file.isEmpty || busy) return false;
    stopPreview();
    setState(() {busy=true; message=null;});
    try {
      final wav=await WavAudio.read(file);
      if(!mounted || path.text.trim()!=file) return false;
      final analysis=widget.engine.analyzeIntroPcm(wav.mono,wav.sampleRate);
      final now=DateTime.now();
      audio=wav;
      asset=IntroAsset(id:'intro-${now.microsecondsSinceEpoch}',filePath:file,
        durationMs:wav.durationMs,sampleRate:wav.sampleRate,channels:wav.channels,
        detectedBpm:analysis?.bpm,firstDownbeatMs:analysis?.firstDownbeatMs ?? 0,
        clickEntryMs:analysis?.clickEntryMs ?? wav.durationMs.toDouble(),
        fadeStartMs:analysis?.fadeStartMs ?? math.max(0.0,wav.durationMs-500.0),
        createdAt:now.millisecondsSinceEpoch);
      if(analysis==null) message='박자를 추정하기 어려워 입력한 빠르기를 사용합니다.';
      return true;
    } on FormatException catch(e) {
      message=e.message;
    } on Exception {
      message='파일을 읽지 못했습니다. 경로와 접근 권한을 확인해 주세요.';
    } on StateError {
      message='오디오 분석에 실패했습니다.';
    } finally {
      if(mounted) setState(()=>busy=false);
    }
    return false;
  }

  Future<void> listen() async {
    if(preview!=null) {
      setState(stopPreview);
      return;
    }
    if(!valid) {
      form.currentState!.validate();
      return;
    }
    if(asset==null && !await analyze()) return;
    if(!mounted) return;
    final track=asset!;
    setState(() => busy = true);
    try {
      audio ??= await WavAudio.read(track.filePath);
      if (!mounted) return;
      final engine=widget.engine;
      final playback = draft.copyWith(bpm:typedBpm, introAssetId:track.id);
      engine.stop();
      engine.applyPreset(playback);
      await engine.loadIntro(track,playback,audio:audio);
      if (!mounted) return;
      engine.previewIntroTransition();
      setState((){
        if(engine.isSimulated) message='시뮬레이션에서는 소리가 나지 않습니다.';
        preview=Timer(const Duration(seconds:5),(){
          if(mounted) setState(stopPreview);
        });
      });
    } on Exception {
      message='파일을 읽지 못했습니다. 경로와 음원 형식을 확인해 주세요.';
    } on StateError {
      message='미리듣기를 시작할 수 없습니다.';
    } finally {
      if (mounted) setState(() => busy=false);
    }
  }

  Future<void> save() async {
    if (!form.currentState!.validate()) return;
    if (path.text.trim().isNotEmpty && asset==null && !await analyze()) return;
    if(!mounted || !form.currentState!.validate()) return;
    stopPreview();
    final now=DateTime.now().millisecondsSinceEpoch;
    final updated=draft.copyWith(title:title.text.trim(),bpm:TapTempoCalculator.normalizeBpm(typedBpm!),
      createdAt:isNew?now:draft.createdAt,updatedAt:now,
      clearIntroAssetId:asset==null,introAssetId:asset?.id);
    if(asset!=null) widget.repository.saveIntroAsset(asset!);
    widget.repository.savePreset(updated);
    Navigator.pop(context,updated);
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

  Widget _slider(
    String label,
    int value,
    int min,
    int max,
    ValueChanged<int> onChanged,
  ) {
    final display = '${value > 0 && min < 0 ? '+' : ''}$value ms';
    return Column(
      children: [
        Row(
          children: [
            Expanded(child: Text(label, style: _label)),
            Text(display, style: _button.copyWith(color: StageTheme.text)),
          ],
        ),
        Slider(
          value: value.toDouble(),
          min: min.toDouble(),
          max: max.toDouble(),
          divisions: (max - min) ~/ 10,
          activeColor: StageTheme.accentWhite,
          inactiveColor: StageTheme.border,
          label: display,
          semanticFormatterCallback: (v) => '${v.round()}밀리초',
          onChanged: (v) => onChanged(v.round()),
        ),
      ],
    );
  }

  Widget _songInfo() {
    return _section('곡 정보', Icons.music_note_outlined, [
      TextFormField(
        controller: title,
        style: _value.copyWith(fontWeight: FontWeight.w700),
        textInputAction: TextInputAction.next,
        decoration: const InputDecoration(labelText: '곡명'),
        validator: (v) =>
            v == null || v.trim().isEmpty ? '곡명을 입력해 주세요.' : null,
      ),
      TextFormField(
        controller: bpm,
        style: _value.copyWith(
          fontSize: 28,
          fontWeight: FontWeight.w800,
          color: StageTheme.accentWhite,
        ),
        keyboardType: const TextInputType.numberWithOptions(decimal: true),
        decoration: const InputDecoration(
          labelText: '빠르기',
          suffixText: 'BPM',
          suffixStyle: _label,
        ),
        validator: (_) => valid ? null : '20~300 사이로 입력해 주세요.',
      ),
      OutlinedButton(
        onPressed: () async {
          final value = await MeterSubdivisionSheet.show(context, draft);
          if (mounted && value != null) update(value);
        },
        child: Row(
          children: [
            const Icon(Icons.tune, size: 18, color: StageTheme.mutedText),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                '박자  ${draft.meter}  ·  ${subdivisions[draft.subdivision]}',
              ),
            ),
            const Icon(Icons.chevron_right, color: StageTheme.mutedText),
          ],
        ),
      ),
      _picker('클릭 음색', sounds, draft.sound,
          (v) => update(draft.copyWith(sound: v))),
    ]);
  }

  Future<void> _editSections() async {
    if (!form.currentState!.validate()) return;
    stopPreview();
    final preset = draft.copyWith(
      title: title.text.trim(),
      bpm: TapTempoCalculator.normalizeBpm(typedBpm!),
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
      autoAdvanceNextSong: updated.autoAdvanceNextSong,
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
        onTap: busy ? null : _editSections,
      ),
    );
  }

  Widget _suggestion(double? detected) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          detected == null
              ? '자동 BPM 제안'
              : '추천 빠르기  ${detected.toStringAsFixed(1)} BPM',
          style: detected == null
              ? _label
              : _value.copyWith(fontWeight: FontWeight.w700),
        ),
        const SizedBox(height: 8),
        Row(
          children: [
            for (final pair in [('적용', 1.0), ('0.5x', .5), ('2x', 2.0)]) ...[
              if (pair.$2 != 1) const SizedBox(width: 8),
              Expanded(
                child: OutlinedButton(
                  style: OutlinedButton.styleFrom(
                    padding: const EdgeInsets.symmetric(horizontal: 4),
                    foregroundColor: pair.$2 == 1 && detected != null
                        ? StageTheme.signalRed
                        : StageTheme.text,
                  ),
                  onPressed: detected == null ? null : () => suggest(pair.$2),
                  child: Text(pair.$1),
                ),
              ),
            ],
          ],
        ),
      ],
    );
  }

  Widget _intro(bool attached) {
    final playing = preview != null;
    return _section('인트로 음원', Icons.multitrack_audio, [
      TextField(
        controller: path,
        style: _value,
        enabled: !busy,
        onChanged: _changePath,
        autocorrect: false,
        enableSuggestions: false,
        decoration: InputDecoration(
          labelText: 'WAV 파일 경로',
          prefixIcon: const Icon(Icons.audio_file_outlined, size: 20),
          suffixIcon: attached
              ? IconButton(
                  tooltip: '인트로 제거',
                  onPressed: busy
                      ? null
                      : () {
                          path.clear();
                          _changePath('');
                        },
                  icon: const Icon(Icons.close, size: 18),
                )
              : null,
        ),
      ),
      OutlinedButton.icon(
        onPressed: !attached || busy ? null : analyze,
        icon: const Icon(Icons.auto_graph, size: 20),
        label: Text(busy ? '분석 중…' : '자동 BPM 분석'),
      ),
      if (message != null)
        Semantics(liveRegion: true, child: Text(message!, style: _label)),
      _suggestion(asset?.detectedBpm),
      const Divider(height: 1, thickness: 1, color: StageTheme.border),
      Column(
        children: [
          _slider('페이드 길이', draft.introFadeMs, 0, 10000,
              (v) => update(draft.copyWith(introFadeMs: v))),
          _slider('진입 오프셋', draft.introOffsetMs, -500, 500,
              (v) => update(draft.copyWith(introOffsetMs: v))),
        ],
      ),
      FilledButton.icon(
        style: FilledButton.styleFrom(
          backgroundColor: playing ? StageTheme.signalRed : StageTheme.accentWhite,
          foregroundColor: StageTheme.background,
          disabledBackgroundColor: StageTheme.surfaceElevated,
          disabledForegroundColor: StageTheme.disabled,
          minimumSize: const Size(0, 48),
          textStyle: _button,
        ),
        onPressed: !attached || busy ? null : listen,
        icon: Icon(playing ? Icons.stop : Icons.headphones, size: 20),
        label: Text(playing ? '미리듣기 정지' : '전환 5초 미리듣기'),
      ),
    ]);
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

  Widget _opening(bool attached) {
    return _section('대체 오프닝', Icons.piano_outlined, [
      if (attached)
        Container(
          padding: const EdgeInsets.all(12),
          decoration: const BoxDecoration(
            color: StageTheme.surfaceElevated,
            borderRadius: _corners,
            border: Border.fromBorderSide(_edge),
          ),
          child: const Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('인트로 우선', style: _button),
              SizedBox(height: 4),
              Text('인트로가 우선 재생됩니다. 패드와 카운트인은 음원이 없을 때 사용합니다.', style: _label),
            ],
          ),
        ),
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
      const Divider(height: 1, thickness: 1, color: StageTheme.border),
      const Text('카운트인', style: _label),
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

  @override
  Widget build(BuildContext context) {
    final attached = path.text.trim().isNotEmpty;
    final theme = StageTheme.dark;
    return Theme(
      data: theme.copyWith(
        inputDecorationTheme: theme.inputDecorationTheme.copyWith(
          labelStyle: _label,
          floatingLabelStyle: _label,
          errorStyle: _label.copyWith(color: StageTheme.signalRed, fontSize: 12),
          contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 16),
        ),
        outlinedButtonTheme: OutlinedButtonThemeData(
          style: OutlinedButton.styleFrom(
            backgroundColor: StageTheme.surfaceElevated,
            foregroundColor: StageTheme.text,
            disabledForegroundColor: StageTheme.disabled,
            minimumSize: const Size(0, 46),
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
            textStyle: _button,
            side: _edge,
            shape: const RoundedRectangleBorder(borderRadius: _corners),
          ),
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
                onPressed: busy ? null : save,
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
                      _timeline(),
                      const SizedBox(height: 16),
                      _intro(attached),
                      const SizedBox(height: 16),
                      _opening(attached),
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
