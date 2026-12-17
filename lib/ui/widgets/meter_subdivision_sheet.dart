import 'package:flutter/material.dart';

import '../../data/models.dart';
import '../../theme/stage_theme.dart';

class MeterSubdivisionSheet extends StatefulWidget {
  const MeterSubdivisionSheet({super.key, required this.preset});
  final Preset preset;

  static Future<Preset?> show(BuildContext context, Preset preset) =>
    showModalBottomSheet<Preset>(
      context:context, isScrollControlled:true, useSafeArea:true,
      backgroundColor:StageTheme.background, showDragHandle:true,
      builder:(_) => MeterSubdivisionSheet(preset:preset),
    );

  @override
  State<MeterSubdivisionSheet> createState() => _MeterSubdivisionSheetState();
}

class _MeterSubdivisionSheetState extends State<MeterSubdivisionSheet> {
  late Preset draft = widget.preset;
  static const labels = ['약','중','강','최강'];
  // 분자를 잠시 줄였다가 늘려도 편집 중이던 뒷박의 강세를 보존한다.
  late final levels = List<int>.generate(16, (i) =>
      i < widget.preset.accents.length ? widget.preset.accents[i] : 0);

  Widget number(String label,int value, List<int> choices,ValueChanged<int> changed) =>
    Expanded(child:DropdownButtonFormField<int>(
      initialValue:value,
      decoration:InputDecoration(labelText:label),
      items: [for (final n in choices) DropdownMenuItem(value:n,child:Text('$n'))],
      onChanged:(n){if (n != null) setState(()=>changed(n));},
    ));

  @override
  Widget build(BuildContext context) {
    final heading = Theme.of(context).textTheme.titleMedium;
    return SafeArea(top:false,child:ConstrainedBox(
      constraints:BoxConstraints(maxHeight:MediaQuery.sizeOf(context).height*.86),
      child:Column(mainAxisSize:MainAxisSize.min,children:[
        Flexible(child:SingleChildScrollView(padding:const EdgeInsets.fromLTRB(20,0,20,8),child:
          Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
            Text('박자와 세분박',style:Theme.of(context).textTheme.headlineSmall),
            const SizedBox(height:24),
            Row(children:[
              number('분자',draft.numerator,List.generate(16,(i)=>i+1),(n){
                draft = draft.copyWith(numerator:n,accents:levels.sublist(0,n));
              }),
              const Padding(padding:EdgeInsets.symmetric(horizontal:16),child:Text('/',style:TextStyle(fontSize:24))),
              number('분모',draft.denominator,denominators,(n)=> draft = draft.copyWith(denominator:n)),
            ]),
            const SizedBox(height:24),
            Text('박자별 강세',style:heading),
            const Text('각 박을 눌러 약 · 중 · 강 · 최강으로 바꿉니다.',style:TextStyle(color:StageTheme.mutedText)),
            const SizedBox(height:12),
            Wrap(spacing:8,runSpacing:8,children:[
              for (final (i,level) in draft.accents.indexed)
                Semantics(label:'${i+1}박 ${labels[level]}',button:true,
                  hint:'누르면 다음 강세로 바뀝니다.',child:Material(
                  color:level==3 ? StageTheme.roseRed : level==2 ? StageTheme.skyBlue : level==1 ? const Color(0xff215579) : StageTheme.card,
                  borderRadius:BorderRadius.circular(12),
                  child:InkWell(
                    key:ValueKey('accent-$i'),
                    borderRadius:BorderRadius.circular(12),
                    onTap:()=>setState((){
                      levels[i]=(level+1)%labels.length;
                      draft = draft.copyWith(accents:levels.sublist(0,draft.numerator));
                    }),
                    child:Container(
                      constraints:const BoxConstraints(minWidth:56,minHeight:64),
                      padding:const EdgeInsets.all(8),
                      child:Center(widthFactor:1,heightFactor:1,child:
                        ExcludeSemantics(child:Text('${i+1}\n${labels[level]}',
                          textAlign:TextAlign.center,style:TextStyle(
                          fontWeight:FontWeight.w800,color:level>=2 ? StageTheme.background : StageTheme.text))))),
                  ),
                )),
            ]),
            const SizedBox(height:24),
            Text('세분박',style:heading),
            Wrap(spacing:8,children:[
              for(final entry in subdivisions.entries)
                ChoiceChip(label:Text(entry.value),selected:draft.subdivision==entry.key,
                  onSelected:(_)=>setState(()=>draft=draft.copyWith(subdivision:entry.key))),
            ]),
            const SizedBox(height:20),
            Text('세분박 음량  ${(draft.subdivisionVolume*100).round()}%',style:heading),
            Slider(value:draft.subdivisionVolume,divisions:100,
              onChanged:(v)=>setState(()=>draft=draft.copyWith(subdivisionVolume:v))),
          ]))),
        Padding(padding:const EdgeInsets.all(16),child:SizedBox(width:double.infinity,child:
          FilledButton(onPressed:()=>Navigator.pop(context,draft),child:const Text('적용')))),
      ]),
    ));
  }
}
