import 'package:clicker/audio/audio_engine_adapter.dart';
import 'package:clicker/data/models.dart';
import 'package:clicker/data/repositories/clicker_repository.dart';
import 'package:clicker/main.dart';
import 'package:clicker/ui/screens/live_player_screen.dart';
import 'package:clicker/ui/screens/setlist_manager_screen.dart';
import 'package:clicker/ui/screens/settings_screen.dart';
import 'package:clicker/ui/widgets/meter_subdivision_sheet.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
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

Future<void> _tapSongButton(WidgetTester tester, String label) async {
  await tester.tap(find.bySemanticsLabel(label));
  await tester.pumpAndSettle();
}

Future<void> _pumpPerformanceApp(WidgetTester tester) async {
  await _pumpApp(tester);
  await _tapText(tester, '공연 모드');
}

void main() {
  testWidgets('자유 메트로놈으로 시작하고 공연 모드를 누르면 첫 곡을 표시한다', (tester) async {
    await _pumpApp(tester);

    expect(find.byType(LivePlayerScreen), findsOneWidget);
    expect(find.text('자유 메트로놈'), findsOneWidget);
    expect(find.text('112.0'), findsOneWidget);
    expect(find.text('공연 모드에 저장'), findsOneWidget);
    expect(find.text('새벽의 시작'), findsNothing);
    expect(find.bySemanticsLabel('다음 곡'), findsNothing);

    await _tapText(tester, '공연 모드');
    expect(find.text('자유 메트로놈'), findsNothing);
    expect(find.byTooltip('셋리스트 관리'), findsOneWidget);
    expect(find.text('1 / 3'), findsOneWidget);
    expect(find.text('새벽의 시작'), findsOneWidget);
    expect(find.text('112.0'), findsOneWidget);
    expect(find.text('분당 박자 수'), findsOneWidget);
    expect(find.text('탭').hitTestable(), findsOneWidget);
    expect(find.text('재생').hitTestable(), findsOneWidget);
  });

  testWidgets('첫 박 표시등을 직접 누르면 무음, 약, 중, 강 순서로 순환한다', (tester) async {
    await _pumpApp(tester);
    final beat = find.byKey(const ValueKey('beat-1'));
    final muteIcon = find.descendant(of: beat, matching: find.byIcon(Icons.volume_off));
    expect(find.bySemanticsLabel('1박 강'), findsOneWidget);

    for (final label in ['무음', '약', '중', '강']) {
      await tester.tap(beat);
      await tester.pumpAndSettle();
      expect(find.bySemanticsLabel('1박 $label'), findsOneWidget);
      expect(muteIcon, label == '무음' ? findsOneWidget : findsNothing);
    }
  });

  testWidgets('분당 박자 수를 위아래로 끌면 정수 단위로 한 칸씩 바뀐다', (tester) async {
    await _pumpApp(tester);
    await tester.drag(find.text('112.0'), const Offset(0, -24));
    await tester.pumpAndSettle();
    expect(find.text('113.0'), findsOneWidget);

    await tester.drag(find.text('113.0'), const Offset(0, 24));
    await tester.pumpAndSettle();
    expect(find.text('112.0'), findsOneWidget);
  });

  testWidgets('카운트인 버튼으로 한 마디 카운트인을 끄고 다시 켠다', (tester) async {
    await _pumpApp(tester);
    final controller = tester.widget<LivePlayerScreen>(find.byType(LivePlayerScreen)).controller;
    expect(controller.current!.countInBars, 1);
    await _tapText(tester, '카운트인');
    expect(controller.current!.countInBars, 0);
    await _tapText(tester, '카운트인');
    expect(controller.current!.countInBars, 1);
  });

  testWidgets('박자 표시를 직접 탭해 박자별 강세와 세분박을 함께 적용한다', (tester) async {
    await _pumpApp(tester);
    expect(find.text('박자 설정'), findsNothing);
    expect(find.text('4/4 · 기본 박').hitTestable(), findsOneWidget);
    await _tapText(tester, '4/4 · 기본 박');
    expect(find.byType(MeterSubdivisionSheet), findsOneWidget);
    expect(find.text('박자와 세분박'), findsOneWidget);
    expect(find.text('박자별 강세'), findsOneWidget);
    expect(find.text('세분박'), findsOneWidget);

    final first = find.byKey(const ValueKey('accent-0'));
    expect(find.text('1\n강'), findsOneWidget);
    for (final label in ['무음', '약', '중', '강', '무음']) {
      await tester.tap(first);
      await tester.pumpAndSettle();
      expect(find.text('1\n$label'), findsOneWidget);
      expect(
        find.descendant(of: first, matching: find.byIcon(Icons.volume_off)),
        label == '무음' ? findsOneWidget : findsNothing,
      );
    }
    await _tapText(tester, '셋잇단음표');
    await _tapText(tester, '적용');
    expect(find.byType(MeterSubdivisionSheet), findsNothing);
    expect(find.bySemanticsLabel('1박 무음'), findsOneWidget);
    expect(find.text('4/4 · 셋잇단음표'), findsOneWidget);
  });

  testWidgets('기본 모드의 현재 설정을 공연 셋리스트에 새 곡으로 저장한다', (tester) async {
    await _pumpApp(tester);
    await _tapText(tester, '+1');
    await _tapText(tester, '카운트인');
    await _tapText(tester, '공연 모드에 저장');
    expect(find.text('새 곡으로 저장'), findsOneWidget);
    await tester.enterText(find.byType(TextFormField), '연습 곡');
    await _tapText(tester, '저장');
    expect(find.text('자유 메트로놈'), findsOneWidget);
    expect(find.text('‘연습 곡’ 곡을 공연 모드에 저장했습니다.'), findsOneWidget);

    await _tapText(tester, '공연 모드');
    final controller = tester.widget<LivePlayerScreen>(find.byType(LivePlayerScreen)).controller;
    expect(controller.songs, hasLength(4));
    final saved = controller.songs.singleWhere((song) => song.title == '연습 곡');
    expect(saved.bpm, 113.0);
    expect(saved.countInBars, 0);
  });

  testWidgets('하단 버튼으로 BPM을 1과 0.1 단위로 올리고 내린다', (tester) async {
    await _pumpPerformanceApp(tester);
    for (final (label, bpm) in const [
      ('+0.1', '112.1'),
      ('+1', '113.1'),
      ('-1', '112.1'),
      ('-0.1', '112.0'),
    ]) {
      await _tapText(tester, label);
      expect(find.text(bpm), findsOneWidget);
    }
  });

  testWidgets('라이브 잠금 중에는 BPM 조절이 차단되고 해제하면 다시 조절된다', (tester) async {
    await _pumpPerformanceApp(tester);
    await _tapText(tester, '잠금');
    expect(find.text('잠금 해제'), findsOneWidget);
    await _tapText(tester, '4/4 · 기본 박');
    expect(find.byType(MeterSubdivisionSheet), findsNothing);

    for (final label in ['-1', '-0.1', '+0.1', '+1']) {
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
    await _pumpPerformanceApp(tester);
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
    await _pumpPerformanceApp(tester);
    await _tapText(tester, '패드 꺼짐');
    expect(find.text('패드 켜짐'), findsOneWidget);
    await _tapText(tester, '패드 켜짐');
    expect(find.text('패드 꺼짐'), findsOneWidget);
  });

  testWidgets('접근성 동작으로 다음 곡과 이전 곡을 선택하면 곡명과 BPM, 순서가 바뀐다', (tester) async {
    await _pumpPerformanceApp(tester);
    tester.semantics.tap(find.semantics.byLabel('다음 곡'));
    await tester.pumpAndSettle();
    expect(find.text('파도 위에서'), findsOneWidget);
    expect(find.text('84.0'), findsOneWidget);
    expect(find.text('2 / 3'), findsOneWidget);

    tester.semantics.tap(find.semantics.byLabel('이전 곡'));
    await tester.pumpAndSettle();
    expect(find.text('새벽의 시작'), findsOneWidget);
    expect(find.text('112.0'), findsOneWidget);
    expect(find.text('1 / 3'), findsOneWidget);
  });

  testWidgets('곡 이동 버튼은 아이콘만 표시하고 접근성 안내와 잠금 동작을 유지한다', (tester) async {
    await _pumpPerformanceApp(tester);
    final haptics = <Object?>[];
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      (call) async {
        if (call.method == 'HapticFeedback.vibrate') haptics.add(call.arguments);
        return null;
      },
    );

    void expectSongButton(String label, String title, {bool enabled = true}) {
      final semantics = find.bySemanticsLabel(label);
      expect(
        tester.getSemantics(semantics),
        isSemantics(
          label: label,
          value: title,
          isButton: true,
          isEnabled: enabled,
          hasTapAction: enabled,
        ),
      );
      final button = find.descendant(
        of: semantics,
        matching: find.byType(OutlinedButton),
      );
      final icon = label == '이전 곡'
          ? Icons.skip_previous_rounded
          : Icons.skip_next_rounded;
      final symbol = find.descendant(of: button, matching: find.byIcon(icon));
      expect(tester.widget<Icon>(symbol).size, 44);
      expect(
        find.descendant(of: button, matching: find.byType(Text)),
        findsNothing,
      );
      expect(tester.getSize(button).height, greaterThanOrEqualTo(60));
      expect(tester.widget<OutlinedButton>(button).enabled, enabled);
    }

    expectSongButton('이전 곡', '첫 곡', enabled: false);
    expectSongButton('다음 곡', '파도 위에서');
    await _tapSongButton(tester, '다음 곡');
    expectSongButton('이전 곡', '새벽의 시작');
    expectSongButton('다음 곡', '다시 만날 때');

    await _tapText(tester, '잠금');
    expectSongButton('이전 곡', '새벽의 시작', enabled: false);
    expectSongButton('다음 곡', '다시 만날 때', enabled: false);
    await _tapText(tester, '잠금 해제');
    await _tapSongButton(tester, '다음 곡');
    expectSongButton('이전 곡', '파도 위에서');
    expectSongButton('다음 곡', '마지막 곡', enabled: false);
    expect(find.text('3 / 3'), findsOneWidget);
    expect(haptics, List.filled(2, 'HapticFeedbackType.selectionClick'));
  });

  testWidgets('재생과 곡 변경을 서비스에 전달하고 네이티브 정지 요청을 반영한다', (tester) async {
    const channel = MethodChannel('com.clicker/background_playback');
    final messenger = tester.binding.defaultBinaryMessenger;
    final calls = <MethodCall>[];
    messenger.setMockMethodCallHandler(channel, (call) async {
      calls.add(call);
      return null;
    });

    void expectCall(String method, [Object? arguments]) {
      expect(calls.single.method, method);
      expect(calls.single.arguments, arguments);
      calls.clear();
    }

    await _pumpPerformanceApp(tester);
    final screen = tester.widget<LivePlayerScreen>(find.byType(LivePlayerScreen));
    final controller = screen.controller;
    expectCall('setKeepScreenOn', {'enabled': true});

    await tester.tap(find.text('재생'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expectCall('startService', {'title': '새벽의 시작', 'bpm': 112.0});
    expect(find.text('정지'), findsOneWidget);
    expect(find.text('박자 설정'), findsNothing);
    expect(find.text('탭'), findsNothing);

    controller.changeBpm(113.5);
    expectCall('updateService', {'title': '새벽의 시작', 'bpm': 113.5});
    controller.move(1);
    expectCall('updateService', {'title': '파도 위에서', 'bpm': 84.0});
    controller.repository.saveSettings(
      controller.settings.copyWith(wakeLock: false),
    );
    controller.refresh();
    expectCall('setKeepScreenOn', {'enabled': false});
    expect(controller.playing, isTrue);

    await tester.pump();
    await tester.tap(find.text('정지'));
    await tester.pumpAndSettle();
    expectCall('stopService');
    expect(controller.playing, isFalse);
    expect(find.text('박자 설정'), findsNothing);
    expect(find.text('6/8 · 기본 박').hitTestable(), findsOneWidget);
    expect(find.text('탭').hitTestable(), findsOneWidget);

    await tester.tap(find.text('재생'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expectCall('startService', {'title': '파도 위에서', 'bpm': 84.0});
    final stopRequest = channel.codec.encodeMethodCall(
      const MethodCall('onStopRequested'),
    );
    final response = messenger.handlePlatformMessage(channel.name, stopRequest, null);
    await tester.pumpAndSettle();
    expect(await response, isNotNull);
    expectCall('stopService');
    expect(controller.playing, isFalse);
    expect(find.text('재생'), findsOneWidget);

    await tester.pumpWidget(const SizedBox.shrink());
    expectCall('stopService');
    expect(await messenger.handlePlatformMessage(channel.name, stopRequest, null), isNull);
  });

  testWidgets('셋리스트 카드에서 소수점 BPM을 확인하고 곡 선택 후 설정 화면을 연다', (tester) async {
    await _pumpPerformanceApp(tester);
    await _tapText(tester, '+0.1');
    await tester.tap(find.byTooltip('셋리스트 관리'));
    await tester.pumpAndSettle();
    expect(find.byType(SetlistManagerScreen), findsOneWidget);
    expect(find.text('셋리스트 관리'), findsOneWidget);
    expect(
      find.descendant(
        of: find.widgetWithText(Card, '새벽의 시작'),
        matching: find.textContaining('분당 112.1박'),
      ),
      findsOneWidget,
    );

    await _tapText(tester, '파도 위에서');
    expect(find.byType(LivePlayerScreen), findsOneWidget);
    expect(find.text('파도 위에서'), findsOneWidget);

    await tester.tap(find.byTooltip('설정'));
    await tester.pumpAndSettle();
    expect(find.byType(SettingsScreen), findsOneWidget);
    expect(find.text('설정'), findsOneWidget);
    expect(find.text('새 프리셋 기본값'), findsNothing);
    expect(find.text('기본 클릭 음색'), findsNothing);
    expect(find.text('무대 화면'), findsOneWidget);
    expect(find.text('오디오'), findsOneWidget);
    expect(find.text('백업 내보내기'), findsNothing);
    expect(find.text('백업 불러오기'), findsNothing);
  });

  testWidgets('기본 모드 설정에는 클릭 음색과 카운트 보이스팩이 표시된다', (tester) async {
    await _pumpApp(tester);
    await tester.tap(find.byTooltip('설정'));
    await tester.pumpAndSettle();

    expect(find.text('새 프리셋 기본값'), findsOneWidget);
    expect(find.text('기본 클릭 음색'), findsOneWidget);
    expect(find.text('카운트 보이스팩'), findsOneWidget);
    expect(find.text('기본 패드 음색'), findsNothing);
  });

  testWidgets('셋리스트 메뉴는 아래로 네 항목만 펼쳐지고 스크롤로 다른 목록을 선택한다', (tester) async {
    final repository = InMemoryClickerRepository();
    for (var i = 1; i <= 6; i++) {
      repository.saveSetlist(Setlist(id: '$i', name: '셋리스트 $i', sortOrder: i));
    }
    final engine = SimulatedAudioEngineAdapter();
    addTearDown(engine.dispose);
    await tester.pumpWidget(
      MaterialApp(
        home: SetlistManagerScreen(
          repository: repository,
          engine: engine,
          selected: Preset(id: 'song', setlistId: '6', title: '선택한 곡'),
        ),
      ),
    );

    final trigger = find.widgetWithText(InputDecorator, '셋리스트 6');
    final triggerBottom = tester.getBottomLeft(trigger).dy;
    await tester.tap(trigger);
    await tester.pumpAndSettle();

    final menu = find.descendant(
      of: find.byType(CompositedTransformFollower),
      matching: find.byType(ListView),
    );
    final bounds = tester.getRect(menu);
    expect(bounds.top, greaterThanOrEqualTo(triggerBottom));
    expect(bounds.height, lessThanOrEqualTo(200));
    // 화면 밖에 미리 만든 항목은 제외하고 실제로 누를 수 있는 항목만 센다.
    expect(find.byType(ListTile).hitTestable(), findsNWidgets(4));
    expect(find.text('셋리스트 1').hitTestable(), findsNothing);

    await tester.dragFrom(bounds.topCenter + const Offset(0, 24), const Offset(0, 120));
    await tester.pumpAndSettle();
    await _tapText(tester, '셋리스트 1');
    expect(menu, findsNothing);
    expect(find.widgetWithText(InputDecorator, '셋리스트 1'), findsOneWidget);
  });
}
