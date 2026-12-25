import 'dart:math' show max, min;

import 'package:flutter/gestures.dart' show PointerDeviceKind;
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
    final draft = preset ?? Preset(
      id: 'song-${DateTime.now().microsecondsSinceEpoch}',
      setlistId: listId!,
      title: '',
      sortOrder: (songs.lastOrNull?.sortOrder ?? -1) + 1,
      sound: SettingsScreen.settingsFor(db).defaultSound,
      padEnabled: false,
    );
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
                  if (song.padEnabled) ...[
                    const SizedBox(height: 8),
                    _badge('[PAD]', '패드'),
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
                child: _DownwardSetlistDropdown(
                  setlists: db.setlists,
                  selectedId: listId,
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

class _DownwardSetlistDropdown extends StatefulWidget {
  const _DownwardSetlistDropdown({
    required this.setlists,
    required this.selectedId,
    required this.onChanged,
  });

  final List<Setlist> setlists;
  final String? selectedId;
  final ValueChanged<String> onChanged;

  @override
  State<_DownwardSetlistDropdown> createState() => _DownwardSetlistDropdownState();
}

class _DownwardSetlistDropdownState extends State<_DownwardSetlistDropdown> {
  static const _itemHeight = 48.0;
  static const _maxHeight = 4 * _itemHeight;
  static const _offset = Offset(0, 4);

  final _link = LayerLink();
  LocalHistoryEntry? _menu;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (ModalRoute.isCurrentOf(context) == false) _closeMenu();
  }

  @override
  void dispose() {
    _closeMenu();
    super.dispose();
  }

  void _closeMenu() => _menu?.remove();

  void _openMenu(int selectedIndex) {
    final route = ModalRoute.of(context);
    if (_menu != null || route == null || !route.isCurrent) return;

    final overlay = Overlay.of(context);
    final field = context.findRenderObject()! as RenderBox;
    final width = field.size.width;
    final bottom = field.localToGlobal(Offset(0, field.size.height)).dy;
    final screen = MediaQuery.of(overlay.context);
    final available = screen.size.height - screen.padding.bottom - bottom - _offset.dy;
    final totalHeight = widget.setlists.length * _itemHeight;
    final height = min(available, min(totalHeight, _maxHeight));
    if (height <= 0) return;

    // 메뉴 위치는 고정하고 선택한 항목이 보이도록 목록만 스크롤한다.
    final controller = ScrollController(
      initialScrollOffset: max(0.0, (selectedIndex + 1) * _itemHeight - height),
      keepScrollOffset: false,
    );
    final entry = OverlayEntry(
      builder: (context) => Stack(
        children: [
          Positioned.fill(
            child: ModalBarrier(
              onDismiss: _closeMenu,
              semanticsLabel: MaterialLocalizations.of(context).modalBarrierDismissLabel,
            ),
          ),
          CompositedTransformFollower(
            link: _link,
            showWhenUnlinked: false,
            targetAnchor: Alignment.bottomLeft,
            followerAnchor: Alignment.topLeft,
            offset: _offset,
            child: SizedBox(
              width: width,
              height: height,
              child: _menuList(context, controller),
            ),
          ),
        ],
      ),
    );

    // 뒤로 가기와 바깥 터치, 화면 이탈 시 같은 경로로 메뉴를 정리한다.
    _menu = LocalHistoryEntry(
      impliesAppBarDismissal: false,
      onRemove: () {
        _menu = null;
        entry.remove();
        entry.dispose();
        controller.dispose();
      },
    );
    route.addLocalHistoryEntry(_menu!);
    overlay.insert(entry);
  }

  Widget _menuList(BuildContext context, ScrollController controller) {
    final behavior = ScrollConfiguration.of(context);
    return Material(
      color: _raised,
      clipBehavior: Clip.antiAlias,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: const BorderSide(color: _line),
      ),
      child: ScrollConfiguration(
        behavior: behavior.copyWith(
          dragDevices: {...behavior.dragDevices, PointerDeviceKind.mouse},
        ),
        child: ListView.builder(
          controller: controller,
          padding: EdgeInsets.zero,
          itemExtent: _itemHeight,
          itemCount: widget.setlists.length,
          itemBuilder: (context, index) {
            final list = widget.setlists[index];
            final selected = list.id == widget.selectedId;
            return ListTile(
              minTileHeight: _itemHeight,
              selected: selected,
              selectedColor: StageTheme.roseRed,
              selectedTileColor: StageTheme.roseRed.withAlpha(24),
              textColor: StageTheme.text,
              title: Text(list.name, maxLines: 1, overflow: TextOverflow.ellipsis),
              trailing: selected ? const Icon(Icons.check_rounded, size: 20) : null,
              onTap: () {
                _closeMenu();
                widget.onChanged(list.id);
              },
            );
          },
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final index = widget.setlists.indexWhere((list) => list.id == widget.selectedId);
    return CompositedTransformTarget(
      link: _link,
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: widget.setlists.isEmpty ? null : () => _openMenu(index),
        child: InputDecorator(
          decoration: const InputDecoration(
            labelText: '셋리스트',
            filled: true,
            fillColor: StageTheme.card,
            suffixIcon: Icon(Icons.expand_more_rounded, color: StageTheme.mutedText),
          ),
          child: Text(
            index < 0 ? '셋리스트 없음' : widget.setlists[index].name,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(color: index < 0 ? StageTheme.mutedText : StageTheme.text),
          ),
        ),
      ),
    );
  }
}
