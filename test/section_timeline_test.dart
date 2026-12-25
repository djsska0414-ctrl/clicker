import 'dart:io';

import 'package:clicker/audio/audio_engine_adapter.dart';
import 'package:clicker/audio/background_playback_bridge.dart';
import 'package:clicker/audio/player_controller.dart';
import 'package:clicker/data/models/clicker_models.dart';
import 'package:clicker/data/repositories/clicker_repository.dart';
import 'package:clicker/data/repositories/persistent_clicker_repository.dart';
import 'package:clicker/theme/stage_theme.dart';
import 'package:clicker/ui/screens/live_player_screen.dart';
import 'package:clicker/ui/screens/preset_editor_screen.dart';
import 'package:clicker/ui/screens/section_editor_screen.dart';
import 'package:clicker/ui/widgets/meter_subdivision_sheet.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

const _beat = Duration(milliseconds: 500);
const _bar = Duration(seconds: 2);
const _labels = [
  'Intro',
  'Verse',
  'Pre',
  'Chorus',
  'Bridge',
  'Interlude',
  'Outro',
  'Solo',
  'Section',
];

List<PresetSection> _sections(List<int> bars) => [
  for (final (index, count) in bars.indexed)
    PresetSection(
      id: 'part-$index',
      presetId: 'a',
      label: _labels[index],
      barCount: count,
    ),
];

PlayerController _player(ClickerRepository repository) {
  repository.saveSetlist(const Setlist(id: 'list', name: '공연'));
  for (final (index, id) in const ['a', 'b'].indexed) {
    repository.savePreset(
      Preset(
        id: id,
        setlistId: 'list',
        title: index == 0 ? '첫 번째 곡' : '두 번째 곡',
        sortOrder: index,
        bpm: 120,
        countInBars: 0,
        voicePack: 'en_female',
      ),
    );
  }
  final engine = SimulatedAudioEngineAdapter();
  final player = PlayerController(
    repository,
    engine: engine,
    initialPerformanceMode: true,
    backgroundBridge: const NoopBackgroundPlaybackBridge(),
  );
  addTearDown(engine.dispose);
  addTearDown(player.dispose);
  return player;
}

void _setPhoneSize(WidgetTester tester, Size size) {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = size;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
}

Future<void> _showPlayer(WidgetTester tester, PlayerController player) async {
  await tester.pumpWidget(
    MaterialApp(
      theme: StageTheme.dark,
      home: LivePlayerScreen(controller: player),
    ),
  );
}

Future<void> _startLivePlayback(WidgetTester tester) async {
  await tester.tap(find.text('재생'));
  await tester.pump();
  // 260밀리초 전환이 끝나고 다음 박이 오기 전에 재생 화면을 확인한다.
  await tester.pump(const Duration(milliseconds: 300));
}

void main() {
  test('아홉 종류의 섹션 순서와 마디 수, 곡별 설정을 저장하고 다시 불러온다', () {
    const bars = [3, 8, 6, 4, 2, 5, 7, 12, 1];
    void check(ClickerRepository repository) {
      final saved = repository.sectionsFor('a');
      expect(saved.map((s) => s.label), _labels);
      expect(saved.map((s) => s.barCount), bars);
      expect(saved.map((s) => s.sectionOrder), [0, 1, 2, 3, 4, 5, 6, 7, 8]);
      expect(repository.sectionsFor('b'), isEmpty);
      expect(repository.getPreset('a')!.sectionVoiceCue, isFalse);
      expect(repository.getPreset('a')!.autoAdvanceNextSong, isTrue);
    }

    void save(ClickerRepository repository) {
      _player(repository).saveSections(
        'a',
        _sections(bars),
        sectionVoiceCue: false,
        autoAdvanceNextSong: true,
      );
      check(repository);
    }

    save(InMemoryClickerRepository());
    // 폴더를 생성하지 않고 저장소가 읽고 쓸 파일만 테스트별로 구분한다.
    final dir = Directory.systemTemp;
    final name =
        'clicker_sections_${pid}_${DateTime.now().microsecondsSinceEpoch}';
    final store = File.fromUri(dir.uri.resolve('$name.json'));
    final pending = File('${store.path}.tmp');
    addTearDown(() {
      for (final file in [store, pending]) {
        if (file.existsSync()) file.deleteSync();
      }
    });
    IOOverrides.runZoned(() {
      save(PersistentClickerRepository(dir));
      expect(store.existsSync(), isTrue);
      check(PersistentClickerRepository(dir));
    }, createFile: (path) => path.endsWith('.tmp') ? pending : store);
  });

  testWidgets('카운트인을 제외한 본곡 첫 박마다 섹션과 마디 위치가 갱신된다', (tester) async {
    final player = _player(InMemoryClickerRepository())
      ..saveSections('a', _sections([3, 2]))
      ..toggleCountIn();
    final engine = player.engine as SimulatedAudioEngineAdapter;
    await player.togglePlay();
    await tester.pump();
    expect(player.beat!.isCountIn, isTrue);
    expect(player.currentSectionIndex, isNull);
    expect(engine.triggeredCues, [sectionCueIndexFor('Intro')]);
    expect(engine.triggeredVoices, isEmpty);
    await tester.pump(_beat * 3);
    expect(player.beat!.isCountIn, isTrue);
    expect(player.currentSectionIndex, isNull);
    expect(engine.triggeredCues, [sectionCueIndexFor('Intro')]);
    expect(engine.triggeredVoices, [2, 3, 4]);

    void check(int bar, int beat, int index, int sectionBar, int remaining) {
      final BeatEventData event = player.beat!;
      expect(event.isCountIn, isFalse);
      expect((event.barNumber, event.beatNumber), (bar, beat));
      expect(player.currentSectionIndex, index);
      expect(player.currentSectionBar, sectionBar);
      expect(player.remainingBarsInSection, remaining);
    }

    await tester.pump(_beat);
    check(1, 1, 0, 1, 2);
    await tester.pump(_beat * 3);
    check(1, 4, 0, 1, 2);
    await tester.pump(_beat);
    check(2, 1, 0, 2, 1);
    await tester.pump(_bar);
    check(3, 1, 0, 3, 0);
    await tester.pump(_bar);
    check(4, 1, 1, 1, 1);
    player.stop();
  });

  testWidgets('4/4 마지막 마디에 다음 섹션의 영어 큐와 2, 3, 4를 한 박씩 재생한다', (tester) async {
    final player = _player(InMemoryClickerRepository());
    final engine = player.engine as SimulatedAudioEngineAdapter;
    final parts = _sections(List.filled(_labels.length, 2));
    // Intro도 다음 섹션으로 안내되도록 앞에 두 마디를 덧붙인다.
    player.saveSections('a', [parts.last.copyWith(id: 'lead-in'), ...parts]);
    await player.togglePlay();
    await tester.pump();
    expect(player.current!.voicePack, 'en_female');
    const cues = [0, 1, 2, 3, 4, 5, 6, 7, 8];
    final voices = <int>[];
    for (var i = 0; i < cues.length; i++) {
      await tester.pump(_beat * 3);
      expect(engine.triggeredCues, cues.take(i));
      expect(engine.triggeredVoices, voices);
      await tester.pump(_beat);
      expect(player.beat!.beatNumber, 1);
      expect(player.currentSectionBar, 2);
      expect(engine.triggeredCues, cues.take(i + 1));
      expect(engine.triggeredVoices, voices);
      for (final count in [2, 3, 4]) {
        await tester.pump(_beat);
        voices.add(count);
        expect(engine.triggeredVoices, voices);
      }
      await tester.pump(_beat);
      expect(player.currentSectionIndex, i + 1);
      expect(engine.triggeredCues, cues.take(i + 1));
    }
    // 다음 섹션이 없으면 마지막 마디에도 큐와 숫자 음성이 없다.
    await tester.pump(_bar + _beat * 3);
    expect(engine.triggeredCues, cues);
    expect(engine.triggeredVoices, voices);
    expect(
      engine.triggeredCues.map((index) => sectionTypes[index].cueFile),
      _labels.map((label) => label.toLowerCase()),
    );
    player.stop();
  });

  testWidgets('빈 카드에서 섹션 선택 시트를 열고 마디 수와 순서, 보이스 안내를 편집하고 저장한다', (
    tester,
  ) async {
    final player = _player(InMemoryClickerRepository());
    await _showPlayer(tester, player);
    expect(find.text('섹션 타임라인을 설정해 보세요'), findsOneWidget);
    await tester.tap(find.text('+ 섹션 추가'));
    await tester.pumpAndSettle();
    expect(find.byType(SectionEditorScreen), findsOneWidget);
    expect(find.text('섹션 타임라인 편집'), findsOneWidget);
    expect(find.text('저장'), findsOneWidget);
    expect(find.text('+ Intro'), findsNothing);
    expect(find.text('다음 곡으로 자동 이어가기'), findsNothing);
    final addCard = find.widgetWithText(Card, '섹션 추가');
    expect(
      find.descendant(of: addCard, matching: find.byIcon(Icons.add_rounded)),
      findsOneWidget,
    );

    Future<void> tapInEditor(Finder target) async {
      await tester.ensureVisible(target);
      await tester.pumpAndSettle();
      await tester.tap(target);
      await tester.pumpAndSettle();
    }

    Finder inCard(String label, Finder target) =>
        find.descendant(of: find.widgetWithText(Card, label), matching: target);

    Future<void> dragCard(String from, String to) async {
      final source = find.widgetWithText(LongPressDraggable<int>, from);
      final target = find.widgetWithText(LongPressDraggable<int>, to);
      await tester.ensureVisible(source);
      await tester.pumpAndSettle();
      final gesture = await tester.startGesture(tester.getCenter(source));
      await tester.pump(const Duration(milliseconds: 600));
      await gesture.moveTo(tester.getCenter(target));
      await tester.pump();
      await gesture.up();
      await tester.pumpAndSettle();
    }

    for (final label in [
      'Intro',
      'Chorus',
      'Pre',
      'Interlude',
      'Outro',
      'Solo',
    ]) {
      await tapInEditor(addCard);
      final sheet = find.widgetWithText(BottomSheet, '추가할 섹션 선택');
      expect(sheet, findsOneWidget);
      final choices = find.descendant(
        of: sheet,
        matching: find.byType(ListTile),
      );
      expect(choices, findsNWidgets(_labels.length));
      for (final (index, name) in _labels.indexed) {
        final choice = tester.widget<ListTile>(choices.at(index));
        expect((choice.title as Text).data, name);
        expect(
          (choice.trailing as Text).data,
          '기본 ${sectionDefaultBarsFor(name)}마디',
        );
      }
      await tapInEditor(find.widgetWithText(ListTile, label));
      expect(sheet, findsNothing);
      expect(
        inCard(label, find.text('${sectionDefaultBarsFor(label)}마디')),
        findsOneWidget,
      );
    }
    expect(find.byTooltip('섹션 삭제'), findsNWidgets(6));
    expect(find.byTooltip('앞으로 이동'), findsNothing);
    expect(find.byTooltip('뒤로 이동'), findsNothing);
    final intro = tester.getRect(find.widgetWithText(Card, 'Intro'));
    final chorus = tester.getRect(find.widgetWithText(Card, 'Chorus'));
    expect(chorus.top, intro.top);
    expect(chorus.left, greaterThanOrEqualTo(intro.right));

    await tapInEditor(inCard('Pre', find.byTooltip('한 마디 늘리기')));
    expect(inCard('Pre', find.text('5마디')), findsOneWidget);
    await tapInEditor(inCard('Chorus', find.byTooltip('한 마디 줄이기')));
    expect(inCard('Chorus', find.text('7마디')), findsOneWidget);
    await dragCard('Pre', 'Chorus');
    expect(inCard('Pre', find.text('02')), findsOneWidget);
    await dragCard('Outro', 'Solo');
    expect(inCard('Outro', find.text('06')), findsOneWidget);
    await tapInEditor(inCard('Interlude', find.byTooltip('섹션 삭제')));
    expect(find.widgetWithText(Card, 'Interlude'), findsNothing);

    await tapInEditor(find.widgetWithText(SwitchListTile, '섹션 전환 시 보이스 안내'));
    await tester.tap(find.text('저장'));
    await tester.pumpAndSettle();
    expect(find.byType(SectionEditorScreen), findsNothing);
    expect(player.sections.map((s) => (s.label, s.barCount)), [
      ('Intro', 4),
      ('Pre', 5),
      ('Chorus', 7),
      ('Solo', 8),
      ('Outro', 4),
    ]);
    expect(player.current!.sectionVoiceCue, isFalse);
    expect(player.current!.autoAdvanceNextSong, isFalse);
    expect(
      find.descendant(
        of: find.widgetWithText(InkWell, 'Intro'),
        matching: find.text('4마디'),
      ),
      findsOneWidget,
    );
    await tester.tap(find.text('섹션 편집'));
    await tester.pumpAndSettle();
    expect(find.byType(SectionEditorScreen), findsOneWidget);
    expect(inCard('Pre', find.text('5마디')), findsOneWidget);
    expect(inCard('Solo', find.text('04')), findsOneWidget);
  });

  for (final size in const [Size(360, 640), Size(360, 800)]) {
    testWidgets('공연 모드에서 $size 화면 한 페이지에 모든 주요 조작부가 보인다', (tester) async {
      _setPhoneSize(tester, size);
      final player = _player(InMemoryClickerRepository());
      // 이전 곡과 다음 곡 버튼을 모두 사용할 수 있도록 가운데 곡을 연다.
      player.repository.duplicatePreset('b');
      player.move(1);
      player.saveSections('b', [
        PresetSection(id: 'intro', presetId: 'b', label: 'Intro'),
      ]);
      await _showPlayer(tester, player);
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(
        find.descendant(
          of: find.byType(LivePlayerScreen),
          matching: find.byType(SingleChildScrollView),
        ),
        findsNothing,
      );

      final viewport = Offset.zero & size;
      for (final control in [
        find.text('공연 모드'),
        find.widgetWithText(InkWell, 'Intro'),
        find.text('분당 박자 수'),
        find.text('120.0'),
        find.text('4/4 · 기본 박'),
        find.bySemanticsLabel('이전 곡'),
        find.bySemanticsLabel('다음 곡'),
        find.text('탭'),
        find.text('재생'),
      ]) {
        expect(control.hitTestable(), findsOneWidget);
        final bounds = tester.getRect(control);
        expect(viewport.intersect(bounds), bounds, reason: '$control');
      }
    });
  }

  testWidgets('프리셋 편집 카드 순서를 확인하고 빠르기 시트에서 소수점 BPM을 적용한다', (tester) async {
    final player = _player(InMemoryClickerRepository());
    await _showPlayer(tester, player);
    await tester.tap(find.byTooltip('프리셋 편집'));
    await tester.pumpAndSettle();
    expect(find.byType(PresetEditorScreen), findsOneWidget);
    const titles = ['곡 정보', '카운트인', '섹션 타임라인', '패드', '다음 곡 전환'];
    final cards = find.byType(Card);
    expect(cards, findsNWidgets(titles.length));
    for (final (index, title) in titles.indexed) {
      expect(
        find.descendant(of: cards.at(index), matching: find.text(title)),
        findsOneWidget,
      );
    }
    for (final label in ['인트로 음원', '패드 및 카운트인', 'WAV 파일 경로', '자동 BPM 분석']) {
      expect(find.text(label), findsNothing);
    }

    final row = find.widgetWithText(ElevatedButton, '빠르기 · 박자 · 세분박');
    for (final label in ['120.0 BPM', '4/4 · 기본 박']) {
      expect(
        find.descendant(of: row, matching: find.text(label)),
        findsOneWidget,
      );
    }
    await tester.tap(row);
    await tester.pumpAndSettle();
    expect(find.text('빠르기 · 박자와 세분박'), findsOneWidget);
    final tempo = find.descendant(
      of: find.byType(MeterSubdivisionSheet),
      matching: find.byType(TextFormField),
    );
    expect(find.widgetWithText(TextFormField, '120.0'), findsOneWidget);
    await tester.enterText(tempo, '124.5');
    await tester.pump();
    for (final (label, bpm) in const [
      ('-1', '123.5'),
      ('-0.1', '123.4'),
      ('+0.1', '123.5'),
      ('+1', '124.5'),
    ]) {
      await tester.tap(find.text(label));
      await tester.pump();
      expect(find.widgetWithText(TextFormField, bpm), findsOneWidget);
    }
    await tester.tap(find.text('적용'));
    await tester.pumpAndSettle();
    expect(find.widgetWithText(ElevatedButton, '124.5 BPM'), findsOneWidget);
    await tester.tap(find.text('저장'));
    await tester.pumpAndSettle();
    expect(player.current!.bpm, 124.5);
    expect(find.text('124.5'), findsOneWidget);
  });

  testWidgets('프리셋 편집 맨 아래에서 자동 이어가기를 켜면 섹션 저장 후에도 다음 곡이 이어진다', (tester) async {
    final player = _player(InMemoryClickerRepository())
      ..saveSections('a', _sections([1]));
    await _showPlayer(tester, player);
    await tester.tap(find.byTooltip('프리셋 편집'));
    await tester.pumpAndSettle();
    final advance = find.widgetWithText(SwitchListTile, '다음 곡으로 자동 이어가기');
    expect(
      find.descendant(of: find.byType(Card).last, matching: advance),
      findsOneWidget,
    );
    await tester.ensureVisible(advance);
    await tester.pumpAndSettle();
    expect(tester.widget<SwitchListTile>(advance).value, isFalse);
    await tester.tap(advance);
    await tester.pumpAndSettle();
    expect(tester.widget<SwitchListTile>(advance).value, isTrue);
    await tester.tap(find.text('저장'));
    await tester.pumpAndSettle();
    expect(player.repository.getPreset('a')!.autoAdvanceNextSong, isTrue);
    expect(player.current!.autoAdvanceNextSong, isTrue);

    await tester.tap(find.text('섹션 편집'));
    await tester.pumpAndSettle();
    expect(find.byType(SectionEditorScreen), findsOneWidget);
    expect(find.text('다음 곡으로 자동 이어가기'), findsNothing);
    await tester.tap(find.text('저장'));
    await tester.pumpAndSettle();
    expect(player.current!.autoAdvanceNextSong, isTrue);
    await _startLivePlayback(tester);
    expect(find.text('다음 곡: 두 번째 곡'), findsOneWidget);
    await tester.pump(_bar);
    expect(player.current!.id, 'b');
    expect(player.playing, isTrue);
    player.stop();
  });

  testWidgets('좁은 화면에서도 헤더가 한 줄이고 잠금 중에는 섹션 선택이 바뀌지 않는다', (tester) async {
    _setPhoneSize(tester, const Size(360, 800));
    final player = _player(InMemoryClickerRepository())
      ..saveSections('a', _sections([4, 8, 8, 4, 4]));
    await _showPlayer(tester, player);
    final center = tester.getCenter(find.byType(SegmentedButton<bool>)).dy;
    for (final label in ['셋리스트 관리', '프리셋 편집', '잠금', '설정']) {
      expect(tester.getCenter(find.byTooltip(label)).dy, closeTo(center, 1));
    }
    player.tapSectionCard(4);
    await tester.pumpAndSettle();
    expect(find.text('Bridge').hitTestable(), findsOneWidget);
    await tester.tap(find.text('잠금'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Chorus'));
    expect(player.currentSectionIndex, 4);
    await tester.tap(find.text('잠금 해제'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Chorus'));
    expect(player.currentSectionIndex, 3);
    await tester.pumpAndSettle();
  });

  for (final (count, visible) in [(2, 1), (3, 2), (4, 3), (6, 4)]) {
    final rows = count <= 3 ? 1 : 2;
    testWidgets('전체 섹션이 $count개이면 재생 중 하단에 카드를 $rows줄로 표시한다', (tester) async {
      _setPhoneSize(tester, const Size(360, 640));
      final player = _player(InMemoryClickerRepository())
        ..saveSections('a', _sections(List.filled(count, 4)));
      await _showPlayer(tester, player);
      await _startLivePlayback(tester);

      final grid = find.byType(GridView);
      final cards = find.descendant(of: grid, matching: find.byType(InkWell));
      expect(cards.hitTestable(), findsNWidgets(visible));
      final bounds = tester.getRect(grid);
      final first = tester.getRect(cards.first);
      expect(first.topLeft, bounds.topLeft);
      if (count >= 3) {
        expect(tester.getTopRight(cards.at(1)), bounds.topRight);
      }
      if (rows == 1) {
        expect(bounds.height, first.height);
      } else {
        final secondRow = tester.getRect(cards.at(2));
        expect(secondRow.left, first.left);
        expect(secondRow.top, greaterThan(first.bottom));
        expect(secondRow.bottom, lessThanOrEqualTo(bounds.bottom));
      }
      if (count == 6) {
        // 화면 밖에 미리 생성된 카드도 있으므로 실제로 누를 수 있는지 확인한다.
        final last = find.text('Interlude').hitTestable();
        expect(last, findsNothing);
        await tester.drag(grid, const Offset(0, -90));
        await tester.pump();
        expect(last, findsOneWidget);
      }
      player.stop();
    });
  }

  testWidgets('재생 중 하단에서 이전 섹션을 예약하면 한 마디 안내 후 Intro 첫 마디로 돌아간다', (
    tester,
  ) async {
    _setPhoneSize(tester, const Size(360, 800));
    final player = _player(InMemoryClickerRepository())
      ..saveSections('a', _sections([2, 4, 2, 2]));
    await _showPlayer(tester, player);
    await _startLivePlayback(tester);
    await tester.pump(_bar * 2);
    expect(player.currentSection!.label, 'Verse');
    expect(player.currentSectionBar, 1);

    final intro = find.descendant(
      of: find.byType(GridView),
      matching: find.widgetWithText(InkWell, 'Intro'),
    );
    await tester.tap(intro.hitTestable());
    await tester.pump();
    expect(player.queuedSectionIndex, 0);
    expect(find.text('다음: Intro · 2마디 남음'), findsOneWidget);
    expect(
      find.descendant(of: intro, matching: find.text('이동 예약')),
      findsOneWidget,
    );
    await tester.pump(_beat * 3);
    expect(player.currentSection!.label, 'Verse');
    expect(player.beat!.beatNumber, 4);
    await tester.pump(_beat);
    expect(player.currentSection!.label, 'Verse');
    expect(player.currentSectionBar, 2);
    expect(player.isQueuedJumpCueBar, isTrue);
    expect(find.text('다음: Intro · 1마디 남음'), findsOneWidget);
    expect(
      find.descendant(of: intro, matching: find.text('이동 예약')),
      findsOneWidget,
    );
    await tester.pump(_bar);
    expect(player.beat!.beatNumber, 1);
    expect(player.currentSection!.label, 'Intro');
    expect(player.currentSectionBar, 1);
    expect(player.queuedSectionIndex, isNull);
    expect(find.text('이동 예약'), findsNothing);
    expect(intro, findsNothing);
    expect(
      find.descendant(
        of: find.widgetWithText(InkWell, 'Intro'),
        matching: find.text('1 / 2 마디'),
      ),
      findsOneWidget,
    );
    player.stop();
  });

  testWidgets('재생 중 선택한 섹션을 한 마디 안내한 뒤 이동하고 현재 섹션은 한 번만 반복한다', (tester) async {
    const size = Size(360, 800);
    _setPhoneSize(tester, size);
    final player = _player(InMemoryClickerRepository())
      ..saveSections('a', _sections([4, 2, 2, 3, 2]));
    await _showPlayer(tester, player);
    final haptics = <Object?>[];
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      (call) async {
        if (call.method == 'HapticFeedback.vibrate') {
          haptics.add(call.arguments);
        }
        return null;
      },
    );
    await _startLivePlayback(tester);
    for (final label in ['-1', '-0.1', '+0.1', '+1', '박자 설정', '섹션 편집', '탭']) {
      expect(find.text(label), findsNothing);
    }
    final stop = find.widgetWithText(FilledButton, '정지');
    expect(tester.getSize(stop).width, size.width - 2 * 14);
    expect(tester.widget<Text>(find.text('120.0')).style!.fontSize, 44);
    expect(
      tester.getBottomLeft(find.text('BPM')).dy,
      lessThan(tester.getTopLeft(find.byKey(const ValueKey('beat-1'))).dy),
    );

    Finder card(String label) => find.widgetWithText(InkWell, label);
    for (final section in player.sections) {
      final pin = find.descendant(
        of: card(section.label),
        matching: find.byIcon(Icons.circle),
      );
      expect(
        tester.widget<Icon>(pin).color,
        Color(sectionColorFor(section.label)),
      );
    }
    final intro = card('Intro');
    final active = tester.getRect(intro);
    final grid = tester.getRect(find.byType(GridView));
    final verse = tester.getRect(card('Verse'));
    expect(active.bottom, lessThan(grid.top));
    expect(active.width, grid.width);
    expect(active.height, greaterThan(verse.height));
    final highlight = find.ancestor(of: intro, matching: find.byType(Material));
    expect(
      tester.widget<Material>(highlight.first).color,
      StageTheme.signalRed.withAlpha(32),
    );
    final bar = find.descendant(
      of: intro,
      matching: find.byType(LinearProgressIndicator),
    );
    expect(tester.widget<LinearProgressIndicator>(bar).value, 1 / 4);
    expect(verse.topLeft, grid.topLeft);
    expect(tester.getTopRight(card('Pre')), grid.topRight);
    final chorus = tester.getRect(card('Chorus'));
    final bridge = tester.getRect(card('Bridge'));
    expect(chorus.top, greaterThan(verse.bottom));
    expect(chorus.left, grid.left);
    expect(bridge.top, chorus.top);
    expect(bridge.right, grid.right);

    await tester.tap(card('Chorus'));
    await tester.pump();
    expect(player.queuedSectionIndex, 3);
    expect(
      find.descendant(of: card('Chorus'), matching: find.text('이동 예약')),
      findsOneWidget,
    );
    final engine = player.engine as SimulatedAudioEngineAdapter;
    expect(find.text('다음: Chorus · 2마디 남음'), findsOneWidget);
    await tester.pump(_beat * 3);
    expect(player.currentSectionIndex, 0);
    expect(engine.triggeredCues, isEmpty);
    expect(engine.triggeredVoices, isEmpty);
    await tester.pump(_beat);
    expect(player.beat!.beatNumber, 1);
    expect(player.currentSectionIndex, 0);
    expect(player.queuedSectionIndex, 3);
    expect(find.text('다음: Chorus · 1마디 남음'), findsOneWidget);
    expect(find.text('2 / 4 마디'), findsOneWidget);
    expect(engine.triggeredCues, [sectionCueIndexFor('Chorus')]);
    expect(engine.triggeredVoices, isEmpty);
    await tester.pump(_beat * 3);
    expect(engine.triggeredVoices, [2, 3, 4]);
    expect(player.currentSectionIndex, 0);
    await tester.pump(_beat);
    expect(player.beat!.beatNumber, 1);
    expect(player.currentSectionIndex, 3);
    expect(player.currentSectionBar, 1);
    expect(player.queuedSectionIndex, isNull);
    expect(find.text('이동 예약'), findsNothing);
    expect(find.text('1 / 3 마디'), findsOneWidget);
    expect(tester.getSize(find.byType(GridView)).height, grid.height);
    expect(tester.getTopLeft(card('Intro')), grid.topLeft);
    expect(tester.getTopRight(card('Bridge')), bridge.topRight);

    await tester.pump(_bar);
    expect(player.currentSectionBar, 2);
    await tester.tap(card('Chorus'));
    await tester.pump();
    expect(player.repeatCurrentSection, isTrue);
    expect(find.text('1회 반복'), findsOneWidget);
    expect(haptics, List.filled(2, 'HapticFeedbackType.selectionClick'));
    await tester.pump(_bar);
    expect(player.currentSectionIndex, 3);
    expect(player.currentSectionBar, 1);
    expect(player.repeatCurrentSection, isFalse);
    expect(find.text('1회 반복'), findsNothing);
    await tester.pump(_bar * 2);
    final preview = find.text('다음: Bridge · 1마디 남음');
    expect(tester.widget<Text>(preview).style!.color, StageTheme.signalRed);
    final progress = tester.widget<LinearProgressIndicator>(
      find.byType(LinearProgressIndicator),
    );
    expect(progress.value, 1);
    expect(progress.color, StageTheme.signalRed);
    await tester.pump(_bar);
    expect(player.currentSectionIndex, 4);
    await tester.tap(stop);
    await tester.pumpAndSettle();
    expect(find.byType(GridView), findsNothing);
    expect(find.text('박자 설정'), findsNothing);
    for (final label in ['4/4 · 기본 박', '섹션 편집', '탭', '재생']) {
      expect(find.text(label).hitTestable(), findsOneWidget);
    }
    await tester.tap(find.text('4/4 · 기본 박'));
    await tester.pumpAndSettle();
    expect(find.byType(MeterSubdivisionSheet), findsOneWidget);
  });

  for (final advance in [false, true]) {
    testWidgets(
      advance ? '마지막 섹션이 끝나면 다음 곡 첫 마디로 이동한다' : '마지막 섹션이 끝나면 현재 곡에서 정지한다',
      (tester) async {
        final player = _player(InMemoryClickerRepository())
          ..saveSections(
            'a',
            _sections([1, 2]),
            autoAdvanceNextSong: advance,
            sectionVoiceCue: false,
          )
          ..saveSections('b', [
            PresetSection(
              id: 'next',
              presetId: 'b',
              label: 'Chorus',
              barCount: 2,
            ),
          ]);
        await player.togglePlay();
        await tester.pump();
        await tester.pump(_bar * 2 + _beat * 3);
        expect(player.current!.id, 'a');
        expect(player.currentSectionIndex, 1);
        expect(player.currentSectionBar, 2);
        expect(player.playing, isTrue);
        final engine = player.engine as SimulatedAudioEngineAdapter;
        expect(engine.triggeredCues, isEmpty);
        expect(engine.triggeredVoices, isEmpty);
        await tester.pump(_beat);
        expect(player.playing, advance);
        expect(player.current!.id, advance ? 'b' : 'a');
        if (advance) {
          expect(player.currentSection!.id, 'next');
          expect(player.currentSectionIndex, 0);
          expect(player.currentSectionBar, 1);
          expect(player.beat!.barNumber, 1);
          player.stop();
        } else {
          expect(player.currentSectionIndex, isNull);
          expect(player.beat, isNull);
        }
      },
    );
  }
}
