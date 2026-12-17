import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../data/models.dart';
import '../../data/repositories/clicker_repository.dart';
import '../../theme/stage_theme.dart';

class SettingsScreen extends StatefulWidget {
  const SettingsScreen({
    super.key,
    required this.repository,
    this.onChanged,
    this.onRestore,
  });

  final ClickerRepository repository;
  final ValueChanged<AppSettings>? onChanged;
  final VoidCallback? onRestore;

  // 저장 형식에 없는 기본 패드와 버퍼 값은 저장소를 사용하는 동안만 유지한다.
  static final _padEnabled = Expando<bool>();
  static final _bufferOverride = Expando<int>();

  static bool defaultPadEnabledFor(ClickerRepository repository) =>
      _padEnabled[repository] ?? false;

  static AppSettings settingsFor(ClickerRepository repository) {
    final saved = repository.settings ?? const AppSettings();
    return saved.copyWith(bufferSize: _bufferOverride[repository]);
  }

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  AppSettings get value => SettingsScreen.settingsFor(widget.repository);

  void save(AppSettings next) {
    final repository = widget.repository;
    final saved = repository.settings ?? const AppSettings();
    final canSave = bufferSizes.contains(next.bufferSize);
    repository.saveSettings(canSave ? next : next.copyWith(bufferSize: saved.bufferSize));
    SettingsScreen._bufferOverride[repository] = canSave ? null : next.bufferSize;
    setState(() {});
    widget.onChanged?.call(next);
  }

  Future<void> backup(bool restore) async {
    final result = await showDialog<bool>(
      context:context, builder:(_) => _BackupDialog(restore:restore, repository:widget.repository));
    if (!mounted || result != true) return;
    if (restore) {
      SettingsScreen._bufferOverride[widget.repository] = null;
      SettingsScreen._padEnabled[widget.repository] = null;
      setState(() {});
      widget.onRestore?.call();
      if (!mounted) return;
      widget.onChanged?.call(value);
    }
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
      content:Text(restore ? '백업을 불러왔습니다.' : '백업을 클립보드에 복사했습니다.')));
  }

  Widget group(String name,List<Widget> tiles) => Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
    Padding(padding:const EdgeInsets.fromLTRB(4,22,0,10),child:Text(name,
      style:const TextStyle(color:StageTheme.skyBlue,fontWeight:FontWeight.bold,fontSize:15))),
    Card(clipBehavior:Clip.antiAlias,child:Column(children:tiles)),
  ]);

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar:AppBar(title:const Text('설정')),
    body:SafeArea(child:ListView(padding:const EdgeInsets.fromLTRB(16,0,16,36),children:[
      group('새 프리셋 기본값',[
        ListTile(
          title: const Text('기본 클릭 음색'),
          trailing: DropdownButton<String>(
            value: value.defaultSound,
            underline: const SizedBox.shrink(),
            items: [
              for (final entry in sounds.entries)
                DropdownMenuItem(value: entry.key, child: Text(entry.value)),
            ],
            onChanged: (sound) {
              if (sound != null) save(value.copyWith(defaultSound: sound));
            },
          ),
        ),
        ListTile(
          title: const Text('기본 패드 음색'),
          subtitle: const Text('앱을 닫을 때까지 유지'),
          trailing: DropdownButton<bool>(
            value: SettingsScreen.defaultPadEnabledFor(widget.repository),
            underline: const SizedBox.shrink(),
            items: const [
              DropdownMenuItem(value: false, child: Text('끄기')),
              DropdownMenuItem(value: true, child: Text('오픈 5도')),
            ],
            onChanged: (enabled) {
              if (enabled == null) return;
              setState(() => SettingsScreen._padEnabled[widget.repository] = enabled);
            },
          ),
        ),
      ]),
      group('무대 화면',[
        SwitchListTile(title:const Text('시각 플래시'),subtitle:const Text('박자에 맞춰 화면을 밝힙니다.'),
          value:value.visualFlash,onChanged:(v)=>save(value.copyWith(visualFlash:v))),
        SwitchListTile(title:const Text('화면 켜짐 유지'),subtitle:const Text('연주 중 화면 꺼짐 방지'),
          value:value.wakeLock,onChanged:(v)=>save(value.copyWith(wakeLock:v))),
      ]),
      group('오디오',[
        ListTile(title:const Text('오디오 버퍼 크기'),
          subtitle: bufferSizes.contains(value.bufferSize)
              ? null : const Text('앱을 닫을 때까지 유지'),
          trailing:DropdownButton<int>(
          value:value.bufferSize,underline:const SizedBox.shrink(),
          items:[for(final n in const [64, 128, 192, 256, 512])
            DropdownMenuItem(value:n,child:Text('$n 프레임'))],
          onChanged:(v){if (v!=null) save(value.copyWith(bufferSize:v));})),
        SwitchListTile(title:const Text('블루투스 지연 경고'),value:value.bluetoothWarning,
          onChanged:(v)=>save(value.copyWith(bluetoothWarning:v)),
          subtitle:value.bluetoothWarning ? const Text('무선 연결 시 클릭이 늦게 들릴 수 있습니다.') : null),
      ]),
      group('JSON 백업',[
        ListTile(leading:const Icon(Icons.file_upload_outlined),title:const Text('백업 내보내기'),
          trailing:const Icon(Icons.chevron_right),onTap:()=>backup(false)),
        ListTile(leading:const Icon(Icons.file_download_outlined),title:const Text('백업 불러오기'),
          trailing:const Icon(Icons.chevron_right),onTap:()=>backup(true)),
      ]),
      const Padding(padding:EdgeInsets.all(12),child:Text('백업에는 인트로 파일 경로가 포함됩니다. 음원 파일은 별도로 보관해 주세요.',
        style:TextStyle(color:StageTheme.mutedText))),
    ])));
}

class _BackupDialog extends StatefulWidget {
  const _BackupDialog({required this.restore,required this.repository});
  final bool restore;
  final ClickerRepository repository;
  @override
  State<_BackupDialog> createState()=>_BackupDialogState();
}

class _BackupDialogState extends State<_BackupDialog> {
  late final input = TextEditingController(text:widget.restore ? '' : widget.repository.exportBackupJson());
  String? error;

  @override
  void dispose(){
    input.dispose();
    super.dispose();
  }

  Future<void> confirm() async {
    try {
      if(widget.restore){
        widget.repository.importBackupJson(input.text);
      }else{
        await Clipboard.setData(ClipboardData(text:input.text));
      }
      if(mounted) Navigator.pop(context,true);
    } on FormatException {
      setState(()=>error='백업 버전과 내용을 확인해 주세요.');
    } on PlatformException {
      if(mounted) setState(()=>error='복사할 수 없습니다. 직접 선택해 주세요.');
    }
  }

  @override
  Widget build(BuildContext context)=>AlertDialog(
    title:Text(widget.restore?'백업 불러오기':'백업 내보내기'),
    scrollable:true,
    content:Column(mainAxisSize:MainAxisSize.min,children:[
      if(widget.restore) const Padding(padding:EdgeInsets.only(bottom:16),
        child:Text('불러오면 현재 셋리스트와 설정이 모두 교체됩니다.')),
      TextField(controller:input,readOnly:!widget.restore,maxLines:6,
        decoration:InputDecoration(hintText:'백업 JSON 붙여넣기',errorText:error,errorMaxLines:3)),
    ]),
    actions:[
      TextButton(onPressed:()=>Navigator.pop(context),child:const Text('취소')),
      TextButton(onPressed:confirm,child:Text(widget.restore?'교체하기':'복사하기')),
    ]);
}
