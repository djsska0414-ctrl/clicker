import 'package:flutter/material.dart';

import '../../audio/audio_engine_adapter.dart';
import '../../data/models.dart';
import '../../data/repositories/clicker_repository.dart';
import '../../theme/stage_theme.dart';
import 'preset_editor_screen.dart';
import 'settings_screen.dart';

const _line = Color(0xFF262932);
const _raised = Color(0xFF17191F);

class SetlistManagerScreen extends StatefulWidget {
  const SetlistManagerScreen({super.key,required this.repository,required this.engine,this.selected});
  final ClickerRepository repository;
  final AudioEngineAdapter engine;
  final Preset? selected;

  @override
  State<SetlistManagerScreen> createState()=>_SetlistManagerScreenState();
}

class _SetlistManagerScreenState extends State<SetlistManagerScreen> {
  ClickerRepository get db => widget.repository;
  late String? listId = db.setlists.any((s) => s.id == widget.selected?.setlistId)
      ? widget.selected!.setlistId : db.setlists.firstOrNull?.id;
  List<Preset> get songs => listId==null ? [] : db.presetsFor(listId!);

  Future<void> addList() async {
    final form = GlobalKey<FormState>();
    var name='';
    final result=await showDialog<String>(context:context,builder:(context) {
      void submit() {
        if (form.currentState!.validate()) Navigator.pop(context,name.trim());
      }
      return AlertDialog(
      scrollable:true,
      title:const Text('새 셋리스트'),
      content:Form(key:form,child:TextFormField(
        autofocus:true,decoration:const InputDecoration(labelText:'셋리스트 이름'),
        validator:(v) => v==null || v.trim().isEmpty ? '셋리스트 이름을 입력해 주세요.' : null,
        onChanged:(v)=>name=v,onFieldSubmitted:(_)=>submit())),
      actions:[
        TextButton(onPressed:()=>Navigator.pop(context),child:const Text('취소')),
        TextButton(onPressed:submit,child:const Text('만들기')),
      ]);
    });
    if(!mounted || result==null) return;
    final now=DateTime.now();
    setState((){
      listId='set-${now.microsecondsSinceEpoch}';
      db.saveSetlist(Setlist(id:listId!,name:result,sortOrder:(db.setlists.lastOrNull?.sortOrder ?? -1) + 1,
        createdAt:now.millisecondsSinceEpoch,updatedAt:now.millisecondsSinceEpoch));
    });
  }

  Future<void> edit([Preset? preset]) async {
    if(listId==null) await addList();
    if(!mounted || listId==null) return;
    final draft=preset ?? Preset(id:'song-${DateTime.now().microsecondsSinceEpoch}',setlistId:listId!,
      title:'',sortOrder:(songs.lastOrNull?.sortOrder ?? -1) + 1,sound:SettingsScreen.settingsFor(db).defaultSound,
      padEnabled:SettingsScreen.defaultPadEnabledFor(db));
    await Navigator.push<Preset>(context,MaterialPageRoute(builder:(_)=>PresetEditorScreen(
      preset:draft,repository:db,engine:widget.engine)));
    if(mounted) setState((){});
  }

  Future<void> remove(Preset song) async {
    final accepted=await showDialog<bool>(context:context,builder:(context)=>AlertDialog(
      title:const Text('프리셋 삭제'),content:Text('‘${song.title}’ 곡과 저장된 구간을 삭제할까요?'),
      actions:[
        TextButton(onPressed:()=>Navigator.pop(context),child:const Text('취소')),
        TextButton(onPressed:()=>Navigator.pop(context,true),child:const Text('삭제')),
      ]));
    if(mounted && accepted==true) setState(()=>db.deletePreset(song.id));
  }

  Widget _badge(String text, String label) => Semantics(
    label: label,
    excludeSemantics: true,
    child: Container(
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
      decoration: BoxDecoration(
        color: StageTheme.roseRed.withAlpha(24),
        borderRadius: BorderRadius.circular(6),
        border: Border.all(color: StageTheme.roseRed.withAlpha(60)),
      ),
      child: Text(text, style: const TextStyle(
        fontFamily: 'Pretendard', color: StageTheme.roseRed,
        fontSize: 11, fontWeight: FontWeight.w700,
      )),
    ),
  );

  Widget _songCard(Preset song, int index) {
    final active = song.id == widget.selected?.id;
    final tempo = song.bpm.toStringAsFixed(song.bpm % 1 == 0 ? 0 : 1);
    return Card(
      key: ValueKey(song.id),
      margin: const EdgeInsets.only(bottom: 10),
      color: StageTheme.card,
      elevation: 0,
      clipBehavior: Clip.antiAlias,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: BorderSide(
          color: active ? StageTheme.roseRed.withAlpha(160) : _line,
          width: 1,
        ),
      ),
      child: Row(children: [
        Container(
          width: 3,
          height: 36,
          decoration: BoxDecoration(
            color: active ? StageTheme.roseRed : Colors.transparent,
            borderRadius: BorderRadius.circular(2),
          ),
        ),
        ReorderableDragStartListener(
          index: index,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 20),
            child: Column(children: [
              Text('${index + 1}'.padLeft(2, '0'), style: TextStyle(
                fontFamily: 'Pretendard', fontSize: 15, fontWeight: FontWeight.w700,
                color: active ? StageTheme.roseRed : StageTheme.mutedText,
              )),
              const Icon(Icons.drag_handle_rounded, color: StageTheme.mutedText),
            ]),
          ),
        ),
        Expanded(
          child: Semantics(
            selected: active,
            child: InkWell(
              onTap: () => Navigator.pop(context, song),
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 16),
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(song.title, overflow: TextOverflow.ellipsis, style: const TextStyle(
                    fontFamily: 'Pretendard', fontWeight: FontWeight.w700,
                    fontSize: 17, color: StageTheme.text,
                  )),
                  const SizedBox(height: 4),
                  Text('분당 $tempo박  ·  ${song.meter}  ·  ${song.key}',
                    style: const TextStyle(
                      fontFamily: 'Pretendard', fontSize: 13, color: StageTheme.mutedText,
                    )),
                  if (song.hasIntro || song.padEnabled) ...[
                    const SizedBox(height: 8),
                    Wrap(spacing: 6, runSpacing: 4, children: [
                      if (song.hasIntro) _badge('[INTRO]', '인트로'),
                      if (song.padEnabled) _badge('[PAD]', '패드'),
                    ]),
                  ],
                ]),
              ),
            ),
          ),
        ),
        IconButton(
          tooltip: '편집',
          color: StageTheme.mutedText,
          onPressed: () => edit(song),
          icon: const Icon(Icons.edit_outlined, size: 20),
        ),
        PopupMenuButton<String>(
          tooltip: '곡 메뉴',
          color: _raised,
          icon: const Icon(Icons.more_vert, color: StageTheme.mutedText),
          onSelected: (action) async {
            if (action == 'copy') {
              setState(() => db.duplicatePreset(song.id));
            } else {
              await remove(song);
            }
          },
          itemBuilder: (_) => const [
            PopupMenuItem(value: 'copy', child: Text('복제')),
            PopupMenuItem(value: 'delete', child: Text('삭제',
              style: TextStyle(fontFamily: 'Pretendard', color: StageTheme.roseRed))),
          ],
        ),
      ]),
    );
  }

  @override
  Widget build(BuildContext context) {
    final rows = songs;
    return Scaffold(
      backgroundColor: StageTheme.background,
      appBar: AppBar(title: const Text('셋리스트 관리')),
      body: SafeArea(
        child: Column(children: [
          Padding(
            padding: const EdgeInsets.all(16),
            child: Row(children: [
              Expanded(
                child: DropdownButtonFormField<String>(
                  key: ValueKey(listId),
                  initialValue: listId,
                  isExpanded: true,
                  dropdownColor: _raised,
                  borderRadius: BorderRadius.circular(12),
                  decoration: const InputDecoration(labelText: '셋리스트'),
                  items: [
                    for (final list in db.setlists)
                      DropdownMenuItem(
                        value: list.id,
                        child: Text(list.name, overflow: TextOverflow.ellipsis),
                      ),
                  ],
                  onChanged: (v) => setState(() => listId = v),
                ),
              ),
              const SizedBox(width: 10),
              IconButton(
                tooltip: '새 셋리스트 추가',
                style: IconButton.styleFrom(
                  backgroundColor: _raised,
                  foregroundColor: StageTheme.text,
                  side: const BorderSide(color: _line),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                ),
                onPressed: addList,
                icon: const Icon(Icons.playlist_add),
              ),
            ]),
          ),
          Expanded(
            child: rows.isEmpty
                ? Center(child: Text(
                    listId == null ? '셋리스트를 만들어 주세요.' : '첫 곡을 추가해 주세요.',
                    style: const TextStyle(fontFamily: 'Pretendard', color: StageTheme.mutedText),
                  ))
                : ReorderableListView.builder(
                    key: ValueKey('songs-$listId'),
                    padding: const EdgeInsets.symmetric(horizontal: 16),
                    buildDefaultDragHandles: false,
                    itemCount: rows.length,
                    onReorder: (from, to) => setState(() => db.reorderPresets(listId!, from, to)),
                    itemBuilder: (_, i) => _songCard(rows[i], i),
                  ),
          ),
          Padding(
            padding: const EdgeInsets.all(16),
            child: SizedBox(
              width: double.infinity,
              child: FilledButton.icon(
                style: FilledButton.styleFrom(
                  backgroundColor: const Color(0xFFFFFFFF),
                  foregroundColor: StageTheme.background,
                ),
                onPressed: () => edit(),
                icon: const Icon(Icons.add_rounded),
                label: const Text('새 프리셋'),
              ),
            ),
          ),
        ]),
      ),
    );
  }
}
