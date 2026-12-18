import 'package:clicker/audio/audio_engine_adapter.dart';
import 'package:clicker/main.dart';
import 'package:clicker/ui/screens/live_player_screen.dart';
import 'package:clicker/ui/screens/setlist_manager_screen.dart';
import 'package:clicker/ui/screens/settings_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

Future<void> _pumpApp(WidgetTester tester) async {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = const Size(800, 1000);
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);

  final engine = SimulatedAudioEngineAdapter();
  addTearDown(engine.dispose);
  await tester.pumpWidget(
    ClickerApp(
      engineAdapter: engine,
      clock: () => tester.binding.clock.now().millisecondsSinceEpoch,
    ),
  );
  await tester.pumpAndSettle();
}

Future<void> _tapText(WidgetTester tester, String label) async {
  await tester.tap(find.text(label));
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('첫 곡의 제목과 BPM, 탭과 재생 버튼을 표시한다', (tester) async {
    await _pumpApp(tester);

    expect(find.byType(LivePlayerScreen), findsOneWidget);
    expect(find.text('새벽의 시작'), findsOneWidget);
    expect(find.text('112.0'), findsOneWidget);
    expect(find.text('분당 박자 수'), findsOneWidget);
    expect(find.text('탭').hitTestable(), findsOneWidget);
    expect(find.text('재생').hitTestable(), findsOneWidget);
  });

  testWidgets('BPM을 1과 0.1 단위로 올리고 내린다', (tester) async {
    await _pumpApp(tester);

    for (final (label, bpm) in const [
      ('+1', '113.0'),
      ('+0.1', '113.1'),
      ('-1', '112.1'),
      ('-0.1', '112.0'),
    ]) {
      await _tapText(tester, label);
      expect(find.text(bpm), findsOneWidget);
    }
  });

  testWidgets('라이브 잠금 중에는 BPM 조절이 차단되고 해제하면 다시 조절된다', (tester) async {
    await _pumpApp(tester);
    await _tapText(tester, '잠금');
    expect(find.text('잠금 해제'), findsOneWidget);

    for (final label in ['+1', '-1', '+0.1', '-0.1']) {
      final button = find.widgetWithText(OutlinedButton, label);
      expect(tester.widget<OutlinedButton>(button).onPressed, isNull);
      await _tapText(tester, label);
      expect(find.text('112.0'), findsOneWidget);
    }

    await _tapText(tester, '잠금 해제');
    await _tapText(tester, '+1');
    expect(find.text('113.0'), findsOneWidget);
  });

  testWidgets('500밀리초 간격으로 두 번째 탭을 누르는 순간 BPM이 120으로 바뀐다', (tester) async {
    await _pumpApp(tester);
    final position = tester.getCenter(find.text('탭'));
    final first = await tester.startGesture(position);
    await tester.pump();
    expect(find.text('112.0'), findsOneWidget);
    await first.up();
    await tester.pump(const Duration(milliseconds: 500));

    final second = await tester.startGesture(position);
    await tester.pump();
    expect(find.text('120.0'), findsOneWidget);
    await second.up();
    await tester.pump(const Duration(milliseconds: 150));
  });

  testWidgets('패드 버튼으로 패드를 켜고 끈다', (tester) async {
    await _pumpApp(tester);
    await _tapText(tester, '패드 꺼짐');
    expect(find.text('패드 켜짐'), findsOneWidget);
    await _tapText(tester, '패드 켜짐');
    expect(find.text('패드 꺼짐'), findsOneWidget);
  });

  testWidgets('다음 곡과 이전 곡으로 이동하면 곡명과 BPM, 순서가 바뀐다', (tester) async {
    await _pumpApp(tester);
    await _tapText(tester, '다음 곡');
    expect(find.text('파도 위에서'), findsOneWidget);
    expect(find.text('84.0'), findsOneWidget);
    expect(find.text('2 / 3'), findsOneWidget);

    await _tapText(tester, '이전 곡');
    expect(find.text('새벽의 시작'), findsOneWidget);
    expect(find.text('112.0'), findsOneWidget);
    expect(find.text('1 / 3'), findsOneWidget);
  });

  testWidgets('셋리스트 관리에서 곡을 선택한 뒤 설정 화면을 연다', (tester) async {
    await _pumpApp(tester);
    await tester.tap(find.byTooltip('셋리스트 관리'));
    await tester.pumpAndSettle();
    expect(find.byType(SetlistManagerScreen), findsOneWidget);
    expect(find.text('셋리스트 관리'), findsOneWidget);

    await _tapText(tester, '파도 위에서');
    expect(find.byType(LivePlayerScreen), findsOneWidget);
    expect(find.text('파도 위에서'), findsOneWidget);

    await tester.tap(find.byTooltip('설정'));
    await tester.pumpAndSettle();
    expect(find.byType(SettingsScreen), findsOneWidget);
    expect(find.text('설정'), findsOneWidget);
    expect(find.text('기본 클릭 음색'), findsOneWidget);
    expect(find.text('백업 내보내기'), findsNothing);
    expect(find.text('백업 불러오기'), findsNothing);
  });
}
