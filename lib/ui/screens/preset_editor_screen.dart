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
  late final isNew = widget.repository.getPreset(draft.id)==null;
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

  Widget group(String label,IconData icon,List<Widget> children)=>Padding(
    padding:const EdgeInsets.only(bottom:16),
    child:Card(child:Padding(padding:const EdgeInsets.all(16),child:
      Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
        Row(children:[Icon(icon,color:StageTheme.skyBlue),const SizedBox(width:10),
          Expanded(child:Text(label,style:Theme.of(context).textTheme.titleLarge))]),
        for(final child in children) ...[const SizedBox(height:16),child],
      ]))));

  Widget picker(String label,Map<String,String> items, String value, ValueChanged<String> select)=>
    DropdownButtonFormField<String>(initialValue:value,isExpanded:true,
      decoration:InputDecoration(labelText:label),
      items:[for(final e in items.entries) DropdownMenuItem(value:e.key,child:Text(e.value))],
      onChanged:(v){if(v!=null) select(v);});

  Widget slider(String label,int value,int min,int max,ValueChanged<int> set)=>Column(
    crossAxisAlignment:CrossAxisAlignment.start,children:[
      Text('$label   ${value>0 && min<0 ? '+' : ''}$value ms'),
      Slider(value:value.toDouble(),min:min.toDouble(),max:max.toDouble(),divisions:(max-min)~/10,
        label:'$value ms',onChanged:(v)=>set(v.round())),
    ]);

  @override
  Widget build(BuildContext context) {
    final attached=path.text.trim().isNotEmpty;
    final detected=asset?.detectedBpm;
    return Scaffold(
      appBar:AppBar(title:Text(isNew?'새 프리셋':'프리셋 편집'),actions:[
        TextButton(onPressed:busy?null:save,child:const Text('저장')),
      ]),
      body:SafeArea(child:Form(key:form,autovalidateMode:AutovalidateMode.onUserInteraction,
        child:SingleChildScrollView(padding:const EdgeInsets.all(16),child:
          Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
            group('곡 정보',Icons.music_note_outlined,[
              TextFormField(controller:title,decoration:const InputDecoration(labelText:'곡명'),
                validator:(v)=>v==null || v.trim().isEmpty ? '곡명을 입력해 주세요.' : null),
              TextFormField(controller:bpm,keyboardType:const TextInputType.numberWithOptions(decimal:true),
                decoration:const InputDecoration(labelText:'빠르기',suffixText:'BPM'),
                validator:(_)=>valid ? null : '20~300 사이로 입력해 주세요.'),
              OutlinedButton.icon(onPressed:() async {
                final value=await MeterSubdivisionSheet.show(context,draft);
                if(mounted && value!=null) update(value);
              },icon:const Icon(Icons.tune),label:Text('박자  ${draft.meter}  ·  ${subdivisions[draft.subdivision]}')),
              picker('클릭 음색',sounds,draft.sound,(v)=>update(draft.copyWith(sound:v))),
            ]),
            group('인트로 음원',Icons.multitrack_audio,[
              TextField(controller:path,enabled:!busy,onChanged:_changePath,
                autocorrect:false,enableSuggestions:false,
                decoration:InputDecoration(labelText:'WAV 파일 경로',suffixIcon:attached?IconButton(
                tooltip:'인트로 제거',onPressed:(){
                  path.clear();
                  _changePath('');
                },icon:const Icon(Icons.close)):null)),
              OutlinedButton.icon(onPressed:!attached||busy ? null : analyze,icon:const Icon(Icons.auto_graph),
                label:Text(busy?'분석 중…':'자동 BPM 분석')),
              if(message!=null) Text(message!,style:const TextStyle(color:StageTheme.skyBlue)),
              Text(detected==null ? '자동 BPM 제안' : '추천 빠르기  ${detected.toStringAsFixed(1)} BPM'),
              Wrap(spacing:8,children:[
                for(final pair in [('적용',1.0),('0.5x',.5),('2x',2.0)])
                  OutlinedButton(onPressed:detected==null ? null : ()=>suggest(pair.$2),child:Text(pair.$1)),
              ]),
              slider('페이드 길이',draft.introFadeMs,0,10000,(v)=>update(draft.copyWith(introFadeMs:v))),
              slider('진입 오프셋',draft.introOffsetMs,-500,500,(v)=>update(draft.copyWith(introOffsetMs:v))),
              OutlinedButton.icon(onPressed:!attached||busy?null:listen,icon:Icon(preview==null?Icons.headphones:Icons.stop),
                label:Text(preview==null?'전환 5초 미리듣기':'미리듣기 정지')),
            ]),
            group('대체 오프닝',Icons.piano_outlined,[
              if(attached) ...[
                const Align(alignment:Alignment.centerLeft,child:Chip(
                  avatar:Icon(Icons.first_page, color:StageTheme.skyBlue),
                  label:Text('인트로 우선', style:TextStyle(color:StageTheme.skyBlue,fontWeight:FontWeight.bold)),
                )),
                const Text('인트로가 우선 재생됩니다. 패드와 카운트인은 음원이 없을 때 사용합니다.'),
              ],
              SwitchListTile(contentPadding:EdgeInsets.zero,title:const Text('패드 사용'),
                subtitle:Text(draft.padType=='open_5th'?'개방 5도':'패드 음색'),
                value:draft.padEnabled,onChanged:(v)=>update(draft.copyWith(padEnabled:v))),
              const Text('곡의 키'),
              Wrap(spacing:6,children:[
                for(final note in keys) ChoiceChip(label:Text(note),selected:draft.key==note,showCheckmark:false,
                  onSelected:(_)=>update(draft.copyWith(key:note))),
              ]),
              picker('패드 유지',padPolicies,draft.padPolicy,(v)=>update(draft.copyWith(padPolicy:v))),
              const Text('카운트인'),
              SegmentedButton<int>(showSelectedIcon:false,segments:[
                for(var n=0;n<=2;n++) ButtonSegment(value:n,label:Text(n==0?'없음':'$n마디')),
              ],selected:{draft.countInBars},onSelectionChanged:(v)=>update(draft.copyWith(countInBars:v.first))),
              picker('보이스팩',voicePacks,draft.voicePack,(v)=>update(draft.copyWith(voicePack:v))),
              SwitchListTile(contentPadding:EdgeInsets.zero,title:const Text('카운트인에 클릭 포함'),
                value:draft.countInWithClick,onChanged:(v)=>update(draft.copyWith(countInWithClick:v))),
            ]),
          ])))));
  }
}
