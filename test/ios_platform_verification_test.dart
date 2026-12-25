import 'dart:io';

import 'package:clicker/audio/audio_engine_adapter.dart';
import 'package:clicker/audio/player_controller.dart';
import 'package:clicker/data/models.dart';
import 'package:clicker/data/repositories/clicker_repository.dart';
import 'package:clicker/main.dart';
import 'package:clicker/ui/screens/live_player_screen.dart';
import 'package:clicker/ui/screens/preset_editor_screen.dart';
import 'package:clicker/ui/screens/section_editor_screen.dart';
import 'package:clicker/ui/screens/settings_screen.dart';
import 'package:clicker/ui/widgets/meter_subdivision_sheet.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

const _timeline = ['Intro', 'Verse', 'Pre', 'Chorus'];
const _tempoButtons = ['-1', '-0.1', '+0.1', '+1'];
const _sections = [..._timeline, 'Bridge', 'Interlude', 'Outro', 'Solo', 'Section'];
const _iPhone15 = ('iPhone 15', Size(390, 844), FakeViewPadding(top: 59, bottom: 34));
const _phones = [
  ('iPhone SE', Size(375, 667), FakeViewPadding(top: 20, bottom: 0)),
  _iPhone15,
  ('iPhone 15 Pro Max', Size(430, 932), FakeViewPadding(top: 59, bottom: 34)),
];

WidgetTesterCallback _onIos(WidgetTesterCallback verify) => (tester) {
  debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
  void resetPlatform() => debugDefaultTargetPlatformOverride = null;
  addTearDown(resetPlatform);
  addTearDown(tester.view.reset);
  // Flutter는 addTearDown을 실행하기 전에 플랫폼 설정을 검사한다.
  return verify(tester).whenComplete(resetPlatform);
};

Future<(PlayerController, SimulatedAudioEngineAdapter)> _pumpApp(
  WidgetTester tester,
  Size size,
  FakeViewPadding padding,
) async {
  tester.view
    ..devicePixelRatio = 1
    ..physicalSize = size
    ..viewPadding = padding
    ..padding = padding;
  final engine = SimulatedAudioEngineAdapter();
  addTearDown(engine.dispose);
  await tester.pumpWidget(
    ClickerApp(
      repository: InMemoryClickerRepository(seed: true),
      engineAdapter: engine,
      clock: () => tester.binding.clock.now().millisecondsSinceEpoch,
    ),
  );
  await tester.pumpAndSettle();
  return (tester.widget<LivePlayerScreen>(find.byType(LivePlayerScreen)).controller, engine);
}

Future<void> _verifyViewports(WidgetTester tester) async {
  final screen = find.byType(LivePlayerScreen);
  final scroll = find.descendant(of: screen, matching: find.byType(SingleChildScrollView));
  for (final (device, size, padding) in _phones) {
    final safeArea = Rect.fromLTRB(0, padding.top, size.width, size.height - padding.bottom);
    Rect expectSafe(Finder target) {
      expect(target.hitTestable(), findsOneWidget, reason: device);
      final rect = tester.getRect(target);
      expect(rect.intersect(safeArea), rect, reason: '$device $target');
      return rect;
    }

    final (controller, _) = await _pumpApp(tester, size, padding);
    expect(tester.takeException(), isNull, reason: device);
    expect(find.text('자유 메트로놈'), findsOneWidget, reason: device);
    expect(scroll, findsNothing, reason: device);
    expectSafe(find.text('4/4 · 기본 박'));
    expect(find.text('박자 설정'), findsNothing, reason: device);

    await tester.tap(find.text('공연 모드'));
    await tester.pump();
    // 이전 곡과 다음 곡을 모두 선택할 수 있도록 가운데 곡을 사용한다.
    controller.move(1);
    final id = controller.current!.id;
    controller.saveSections(id, [
      for (final name in _timeline) PresetSection(id: name, presetId: id, name: name),
    ]);
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull, reason: device);
    expect(scroll, findsNothing, reason: device);
    expect(controller.sections.map((s) => s.name), _timeline);
    for (final label in ['공연 모드', '섹션 편집', '분당 박자 수', ..._tempoButtons, '탭', '재생']) {
      expectSafe(find.text(label));
    }
    expectSafe(find.text('6/8 · 기본 박'));
    expect(find.text('박자 설정'), findsNothing, reason: device);
    for (final (label, icon) in const [
      ('이전 곡', Icons.skip_previous_rounded),
      ('다음 곡', Icons.skip_next_rounded),
    ]) {
      final button = find.bySemanticsLabel(label);
      expectSafe(button);
      expect(find.descendant(of: button, matching: find.byIcon(icon)), findsOneWidget);
      expect(find.text(label), findsNothing);
    }

    // 둘째 곡의 카운트인 한 마디가 끝난 뒤 본곡 첫 마디를 확인한다.
    await tester.tap(find.text('재생'));
    await tester.pump();
    expect(tester.takeException(), isNull, reason: device);
    await tester.pump(const Duration(seconds: 3));
    expect(tester.takeException(), isNull, reason: device);
    expect(controller.playing, isTrue, reason: device);
    expect(controller.currentSection?.name, 'Intro', reason: device);
    expect(scroll, findsNothing, reason: device);
    for (final label in ['84.0', 'BPM', '6/8 · 기본 박', '정지']) {
      expectSafe(find.text(label));
    }
    for (final label in ['분당 박자 수', ..._tempoButtons, '박자 설정', '탭']) {
      expect(find.text(label), findsNothing, reason: device);
    }

    // 현재 섹션은 진행 막대가 있는 큰 카드로, 나머지는 아래 그리드에 표시한다.
    final active = find.widgetWithText(InkWell, 'Intro');
    final grid = find.byType(GridView);
    final activeRect = expectSafe(active);
    final progress = find.descendant(of: active, matching: find.byType(LinearProgressIndicator));
    expect(progress, findsOneWidget, reason: device);
    expect(activeRect.bottom, lessThanOrEqualTo(tester.getTopLeft(grid).dy), reason: device);
    for (final name in _timeline.skip(1)) {
      final card = find.descendant(of: grid, matching: find.widgetWithText(InkWell, name));
      final cardRect = expectSafe(card);
      expect(activeRect.height, greaterThan(cardRect.height), reason: '$device $name');
    }

    await tester.tap(find.text('정지'));
    await tester.pumpAndSettle();
    expect(controller.playing, isFalse, reason: device);
    expectSafe(find.text('재생'));
    expect(tester.takeException(), isNull, reason: device);
  }
}

Future<void> _verifyFlow(WidgetTester tester) async {
  const channel = MethodChannel('com.clicker/background_playback');
  final messenger = tester.binding.defaultBinaryMessenger;
  final calls = <MethodCall>[];
  messenger.setMockMethodCallHandler(channel, (call) async {
    calls.add(call);
    return null;
  });
  addTearDown(() => messenger.setMockMethodCallHandler(channel, null));

  void expectCall(String method, [Object? arguments]) {
    expect(calls.single, isMethodCall(method, arguments: arguments));
    calls.clear();
  }

  Future<void> tap(Finder target) async {
    await tester.tap(target);
    await tester.pumpAndSettle();
  }

  final (_, size, padding) = _iPhone15;
  final (controller, engine) = await _pumpApp(tester, size, padding);
  expectCall('setKeepScreenOn', {'enabled': true});
  expect(find.text('자유 메트로놈'), findsOneWidget);
  expect(find.text('박자 설정'), findsNothing);
  await tap(find.text('4/4 · 기본 박'));
  expect(find.byType(MeterSubdivisionSheet), findsOneWidget);
  await tap(find.text('적용'));
  expect(find.byType(MeterSubdivisionSheet), findsNothing);
  expect(find.text('112.0'), findsOneWidget);
  await tap(find.text('+1'));
  expect(find.text('113.0'), findsOneWidget);
  await tap(find.text('+0.1'));
  expect(find.text('113.1'), findsOneWidget);
  await tap(find.text('-0.1'));
  expect(find.text('113.0'), findsOneWidget);

  // 두 번 탭해 한 박을 500밀리초로 맞춘 뒤 새 곡으로 저장한다.
  const beat = Duration(milliseconds: 500);
  const title = '연습 곡';
  await tester.tap(find.text('탭'));
  await tester.pump(beat);
  await tap(find.text('탭'));
  expect(find.text('120.0'), findsOneWidget);
  await tap(find.text('공연 모드에 저장'));
  await tester.enterText(find.byType(TextFormField), title);
  await tap(find.text('저장'));
  await tester.pump(const Duration(seconds: 5)); // 저장 알림이 재생 버튼을 가리지 않게 한다.
  await tap(find.text('공연 모드'));
  await tap(find.byTooltip('셋리스트 관리'));
  await tap(find.text(title));
  expect(controller.current!.title, title);

  // 새 곡에서는 첫 섹션을 저장하면 버튼이 '섹션 편집'으로 바뀐다.
  await tap(find.text('+ 섹션 추가'));
  expect(find.byType(SectionEditorScreen), findsOneWidget);
  expect(find.text('섹션 타임라인 편집'), findsOneWidget);
  expect(find.text('저장').hitTestable(), findsOneWidget);
  expect(find.text('+ Intro'), findsNothing);
  expect(find.text('다음 곡으로 자동 이어가기'), findsNothing);
  for (final name in ['Intro', 'Chorus']) {
    await tap(find.widgetWithText(Card, '섹션 추가'));
    expect(find.widgetWithText(BottomSheet, '추가할 섹션 선택'), findsOneWidget);
    for (final label in _sections) {
      expect(find.widgetWithText(ListTile, label), findsOneWidget);
    }
    await tap(find.widgetWithText(ListTile, name));
    expect(find.text('추가할 섹션 선택'), findsNothing);
    final reduce = find.byTooltip('한 마디 줄이기').last;
    for (var bars = sectionDefaultBarsFor(name); bars > 1; bars--) {
      await tester.tap(reduce);
      await tester.pump();
    }
  }
  expect(find.byTooltip('앞으로 이동'), findsNothing);
  expect(find.byTooltip('뒤로 이동'), findsNothing);
  await tap(find.text('저장'));
  expect(controller.sections.map((s) => (s.name, s.bars)), [('Intro', 1), ('Chorus', 1)]);
  await tap(find.text('섹션 편집'));
  expect(find.byType(SectionEditorScreen), findsOneWidget);
  expect(find.text('1마디'), findsNWidgets(2));
  await tap(find.byType(BackButton));

  expect(controller.current!.countInBars, 1);
  await tester.tap(find.text('재생'));
  await tester.pump();
  expectCall('startService', {'title': title, 'bpm': 120.0});
  expect(controller.beat!.isCountIn, isTrue);
  final introCue = sectionCueIndexFor('Intro');
  expect(introCue, 0);
  expect(engine.triggeredCues, [introCue]);
  expect(engine.triggeredVoices, isEmpty);
  await tester.pump(beat * 3);
  expect(engine.triggeredVoices, [2, 3, 4]);

  // 인트로가 한 마디이므로 본곡 첫 박에 코러스를 예고한다.
  await tester.pump(beat);
  expect(controller.beat!.isCountIn, isFalse);
  expect(controller.beat!.barNumber, 1);
  expect(controller.currentSection?.name, 'Intro');
  expect(engine.triggeredCues, [introCue, sectionCueIndexFor('Chorus')]);
  expect(engine.triggeredVoices, [2, 3, 4]);
  await tester.pump(beat * 3);
  expect(engine.triggeredVoices, [2, 3, 4, 2, 3, 4]);

  // iOS 잠금 화면에서 앱으로 보내는 정지 요청을 재현한다.
  expect(controller.playing, isTrue);
  final stop = channel.codec.encodeMethodCall(const MethodCall('onStopRequested'));
  final response = messenger.handlePlatformMessage(channel.name, stop, null);
  await tester.pump();
  expect(channel.codec.decodeEnvelope((await response)!), isNull);
  expectCall('stopService');
  expect(controller.playing, isFalse);
  expect(find.text('재생').hitTestable(), findsOneWidget);

  await tap(find.byTooltip('프리셋 편집'));
  expect(find.byType(PresetEditorScreen), findsOneWidget);
  for (final heading in ['곡 정보', '카운트인', '섹션 타임라인', '패드', '다음 곡 전환']) {
    expect(find.text(heading), findsOneWidget);
  }
  expect(find.text('인트로 음원'), findsNothing);
  expect(find.text('패드 및 카운트인'), findsNothing);
  final advance = find.widgetWithText(SwitchListTile, '다음 곡으로 자동 이어가기');
  await tester.ensureVisible(advance);
  await tester.pumpAndSettle();
  expect(tester.widget<SwitchListTile>(advance).value, isFalse);
  await tap(advance);
  await tap(find.text('저장'));
  expect(controller.current!.autoAdvanceNextSong, isTrue);
  expect(controller.repository.getPreset(controller.current!.id)!.autoAdvanceNextSong, isTrue);

  // 공연 모드에서는 새 프리셋 기본값을 숨기고 무대와 오디오 설정을 보여 준다.
  await tap(find.byTooltip('설정'));
  expect(find.byType(SettingsScreen), findsOneWidget);
  expect(find.text('새 프리셋 기본값'), findsNothing);
  expect(find.text('기본 클릭 음색'), findsNothing);
  expect(find.text('무대 화면').hitTestable(), findsOneWidget);
  expect(find.text('오디오').hitTestable(), findsOneWidget);
  await tap(find.byType(BackButton));

  await tap(find.text('기본'));
  await tap(find.byTooltip('설정'));
  expect(find.byType(SettingsScreen), findsOneWidget);
  expect(find.text('기본 클릭 음색').hitTestable(), findsOneWidget);
  expect(find.text('카운트 보이스팩').hitTestable(), findsOneWidget);
  expect(find.text('기본 패드 음색'), findsNothing);
  expect(tester.takeException(), isNull);
}

void main() {
  test('iOS 잠금 화면은 BPM이 정수일 때만 끝의 .0을 생략한다', () {
    final delegate = File('ios/Runner/AppDelegate.swift').readAsStringSync();
    expect(delegate, contains('let tempo = String(bpm)'));
    expect(
      delegate,
      contains('tempo.hasSuffix(".0") ? String(tempo.dropLast(2)) : tempo'),
    );
    expect(delegate, contains(r'\(formattedBpm) BPM'));
  });

  test('Android는 앱에 다시 진입할 때 기존 작업과 공용 플러터 엔진을 재사용한다', () {
    const android = 'android/app/src/main';
    const kotlin = '$android/kotlin/com/clicker/clicker';
    final manifest = File('$android/AndroidManifest.xml').readAsStringSync();
    expect(manifest, contains('android:name=".ClickerApplication"'));
    expect(manifest, contains('android:launchMode="singleTask"'));
    expect(manifest, isNot(contains('android:taskAffinity=""')));

    final app = File('$kotlin/ClickerApplication.kt').readAsStringSync();
    const cache = 'FlutterEngineCache.getInstance()';
    expect(app, contains('if ($cache.get(SHARED_ENGINE_ID) != null) return'));
    expect(app, contains('$cache.put(SHARED_ENGINE_ID, engine)'));
    final activity = File('$kotlin/MainActivity.kt').readAsStringSync();
    expect(
      activity,
      contains('getCachedEngineId(): String = ClickerApplication.SHARED_ENGINE_ID'),
    );
    expect(activity, contains('shouldDestroyEngineWithHost(): Boolean = false'));
  });

  testWidgets('아이폰 세 기종에서 기본 모드와 공연 모드가 안전 영역에 들어온다', _onIos(_verifyViewports));
  testWidgets('iOS에서 곡 저장, 섹션 편집, 음성 안내, 잠금 화면 정지와 설정을 확인한다', _onIos(_verifyFlow));
}
