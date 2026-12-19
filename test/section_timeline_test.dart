import 'dart:io';

import 'package:clicker/audio/audio_engine_adapter.dart';
import 'package:clicker/audio/background_playback_bridge.dart';
import 'package:clicker/audio/player_controller.dart';
import 'package:clicker/data/models/clicker_models.dart';
import 'package:clicker/data/repositories/clicker_repository.dart';
import 'package:clicker/data/repositories/persistent_clicker_repository.dart';
import 'package:clicker/theme/stage_theme.dart';
import 'package:clicker/ui/screens/live_player_screen.dart';
import 'package:clicker/ui/screens/section_editor_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

const _beat = Duration(milliseconds: 500);
const _bar = Duration(seconds: 2);
const _labels = ['인트로', '벌스', '코러스', '브릿지', '섹션'];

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

Future<void> _showPlayer(WidgetTester tester, PlayerController player) async {
  await tester.pumpWidget(
    MaterialApp(
      theme: StageTheme.dark,
      home: LivePlayerScreen(controller: player),
    ),
  );
}

void main() {
  test('다섯 종류의 섹션 순서와 마디 수, 곡별 설정을 저장하고 다시 불러온다', () {
    const bars = [3, 8, 6, 4, 2];
    void check(ClickerRepository repository) {
      final saved = repository.sectionsFor('a');
      expect(saved.map((s) => s.label), _labels);
      expect(saved.map((s) => s.barCount), bars);
      expect(saved.map((s) => s.sectionOrder), [0, 1, 2, 3, 4]);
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
    final name = 'clicker_sections_${pid}_${DateTime.now().microsecondsSinceEpoch}';
    final store = File.fromUri(dir.uri.resolve('$name.json'));
    final pending = File('${store.path}.tmp');
    addTearDown(() {
      for (final file in [store, pending]) {
        if (file.existsSync()) file.deleteSync();
      }
    });
    IOOverrides.runZoned(
      () {
        save(PersistentClickerRepository(dir));
        expect(store.existsSync(), isTrue);
        check(PersistentClickerRepository(dir));
      },
      createFile: (path) => path.endsWith('.tmp') ? pending : store,
    );
  });

  testWidgets('카운트인을 제외한 본곡 첫 박마다 섹션과 마디 위치가 갱신된다', (tester) async {
    final player = _player(InMemoryClickerRepository())
      ..saveSections('a', _sections([3, 2]))
      ..toggleCountIn();
    await player.togglePlay();
    await tester.pump();
    expect(player.beat!.isCountIn, isTrue);
    expect(player.currentSectionIndex, isNull);

    void check(int bar, int beat, int index, int sectionBar, int remaining) {
      final BeatEventData event = player.beat!;
      expect(event.isCountIn, isFalse);
      expect((event.barNumber, event.beatNumber), (bar, beat));
      expect(player.currentSectionIndex, index);
      expect(player.currentSectionBar, sectionBar);
      expect(player.remainingBarsInSection, remaining);
    }

    await tester.pump(_bar);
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

  testWidgets('마지막 마디 첫 박에서만 다음 섹션의 영어 보이스 큐를 한 번 재생한다', (tester) async {
    final player = _player(InMemoryClickerRepository());
    final engine = player.engine as SimulatedAudioEngineAdapter;
    final parts = _sections([2, 2, 2, 2, 2]);
    player.saveSections('a', [...parts, parts.first.copyWith(id: 'return')]);
    await player.togglePlay();
    await tester.pump();
    expect(player.current!.voicePack, 'en_female');
    const cues = [1, 2, 3, 4, 0];
    for (var i = 0; i < cues.length; i++) {
      await tester.pump(_beat * 3);
      expect(engine.triggeredCues, cues.take(i));
      await tester.pump(_beat);
      expect(player.beat!.beatNumber, 1);
      expect(player.currentSectionBar, 2);
      expect(engine.triggeredCues, cues.take(i + 1));
      await tester.pump(_bar);
      expect(player.currentSectionIndex, i + 1);
      expect(engine.triggeredCues, cues.take(i + 1));
    }
    expect(
      engine.triggeredCues.map((index) => sectionTypes[index].cueFile),
      ['verse', 'chorus', 'bridge', 'section', 'intro'],
    );
    player.stop();
  });

  testWidgets('빈 타임라인에서 섹션을 추가하고 다시 편집할 수 있다', (tester) async {
    final player = _player(InMemoryClickerRepository());
    await _showPlayer(tester, player);
    expect(find.text('섹션 타임라인을 설정해 보세요'), findsOneWidget);
    await tester.tap(find.text('+ 섹션 추가'));
    await tester.pumpAndSettle();
    expect(find.byType(SectionEditorScreen), findsOneWidget);
    await tester.tap(find.text('+ 인트로'));
    await tester.pumpAndSettle();
    for (final label in ['섹션 전환 시 보이스 안내', '다음 곡으로 자동 이어가기']) {
      await tester.ensureVisible(find.text(label));
      await tester.tap(find.text(label));
      await tester.pumpAndSettle();
    }
    await tester.tap(find.text('저장'));
    await tester.pumpAndSettle();
    expect(player.sections.single.label, '인트로');
    expect(player.current!.sectionVoiceCue, isFalse);
    expect(player.current!.autoAdvanceNextSong, isTrue);
    expect(find.text('4마디'), findsOneWidget);
    await tester.tap(find.text('섹션 편집'));
    await tester.pumpAndSettle();
    expect(find.byType(SectionEditorScreen), findsOneWidget);
  });

  testWidgets('좁은 화면에서도 헤더가 한 줄이고 잠금 중에는 섹션 선택이 바뀌지 않는다', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(360, 800);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final player = _player(InMemoryClickerRepository())
      ..saveSections('a', _sections([4, 8, 8, 4, 4]));
    await _showPlayer(tester, player);
    final center = tester.getCenter(find.byType(SegmentedButton<bool>)).dy;
    for (final label in ['셋리스트 관리', '프리셋 편집', '잠금', '설정']) {
      expect(tester.getCenter(find.byTooltip(label)).dy, closeTo(center, 1));
    }
    player.tapSectionCard(4);
    await tester.pumpAndSettle();
    expect(find.text('섹션').hitTestable(), findsOneWidget);
    await tester.tap(find.text('잠금'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('브릿지'));
    expect(player.currentSectionIndex, 4);
    await tester.tap(find.text('잠금 해제'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('브릿지'));
    expect(player.currentSectionIndex, 3);
    await tester.pumpAndSettle();
  });

  testWidgets('카드를 누르면 다음 마디에 점프하고 현재 섹션은 한 번만 반복한다', (tester) async {
    final player = _player(InMemoryClickerRepository())
      ..saveSections('a', _sections([4, 2, 3, 2]));
    await _showPlayer(tester, player);
    final card = find.widgetWithText(InkWell, '코러스');
    expect(tester.getSize(card).height, 78);
    expect(tester.getSize(card).width, greaterThanOrEqualTo(116));
    final haptics = <Object?>[];
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      (call) async {
        if (call.method == 'HapticFeedback.vibrate') haptics.add(call.arguments);
        return null;
      },
    );
    await player.togglePlay();
    await tester.pump();
    await tester.tap(card);
    await tester.pump();
    expect(player.queuedSectionIndex, 2);
    expect(find.text('다음 마디 이동'), findsOneWidget);
    await tester.pump(_beat * 3);
    expect(player.currentSectionIndex, 0);
    await tester.pump(_beat);
    expect(player.currentSectionIndex, 2);
    expect(player.currentSectionBar, 1);
    expect(player.queuedSectionIndex, isNull);
    expect(find.text('다음 마디 이동'), findsNothing);
    expect(find.text('1 / 3 마디'), findsOneWidget);

    await tester.pump(_bar);
    expect(player.currentSectionBar, 2);
    await tester.tap(card);
    await tester.pump();
    expect(player.repeatCurrentSection, isTrue);
    expect(find.text('1회 반복'), findsOneWidget);
    expect(haptics, List.filled(2, 'HapticFeedbackType.selectionClick'));
    await tester.pump(_bar);
    expect(player.currentSectionIndex, 2);
    expect(player.currentSectionBar, 1);
    expect(player.repeatCurrentSection, isFalse);
    expect(find.text('1회 반복'), findsNothing);
    await tester.pump(_bar * 2);
    final preview = find.text('다음: 브릿지 · 1마디 남음');
    expect(tester.widget<Text>(preview).style!.color, StageTheme.signalRed);
    final progress = tester.widget<LinearProgressIndicator>(
      find.byType(LinearProgressIndicator),
    );
    expect(progress.value, 1);
    expect(progress.color, StageTheme.signalRed);
    await tester.pump(_bar);
    expect(player.currentSectionIndex, 3);
    player.stop();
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
          ..saveSections('b', const [
            PresetSection(id: 'next', presetId: 'b', label: '코러스', barCount: 2),
          ]);
        await player.togglePlay();
        await tester.pump();
        await tester.pump(_bar * 2 + _beat * 3);
        expect(player.current!.id, 'a');
        expect(player.currentSectionIndex, 1);
        expect(player.currentSectionBar, 2);
        expect(player.playing, isTrue);
        expect((player.engine as SimulatedAudioEngineAdapter).triggeredCues, isEmpty);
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
