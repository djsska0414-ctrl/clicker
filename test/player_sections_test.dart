import 'package:clicker/audio/audio_engine_adapter.dart';
import 'package:clicker/audio/background_playback_bridge.dart';
import 'package:clicker/audio/player_controller.dart';
import 'package:clicker/data/models.dart';
import 'package:clicker/data/repositories/clicker_repository.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final intro = PresetSection(id: 'i', presetId: 'a', name: '인트로', bars: 2);
  final verse = PresetSection(id: 'v', presetId: 'a', label: '벌스', barCount: 1);
  final chorus = PresetSection(
    id: 'c',
    presetId: 'a',
    label: '코러스',
    barCount: 3,
  );
  const beat = Duration(milliseconds: 500);
  const bar = Duration(seconds: 1);
  late InMemoryClickerRepository repo;
  late SimulatedAudioEngineAdapter engine;
  late PlayerController player;

  setUp(() {
    repo = InMemoryClickerRepository()
      ..saveSetlist(const Setlist(id: 'list', name: '공연'));
    for (final (order, id) in const ['a', 'b'].indexed) {
      repo.savePreset(
        Preset(
          id: id,
          setlistId: 'list',
          title: id,
          sortOrder: order,
          numerator: 2,
          countInBars: 0,
        ),
      );
    }
    engine = SimulatedAudioEngineAdapter();
    player = PlayerController(
      repo,
      engine: engine,
      initialPerformanceMode: true,
      backgroundBridge: const NoopBackgroundPlaybackBridge(),
    );
  });

  tearDown(() {
    player.dispose();
    engine.dispose();
  });

  test('섹션 유형의 기본 마디 수와 큐 번호를 유지하고 이전 프리셋을 복원한다', () {
    expect(sectionTypeOrder, [
      'Intro',
      'Verse',
      'Pre',
      'Chorus',
      'Bridge',
      'Interlude',
      'Outro',
      'Solo',
      'Section',
    ]);
    final defaultBars = sectionTypeOrder.map(sectionDefaultBarsFor);
    final cueIndices = sectionTypeOrder.map(sectionCueIndexFor);
    expect(defaultBars, [4, 8, 4, 8, 4, 4, 4, 8, 4]);
    expect(cueIndices, [0, 1, 2, 3, 4, 5, 6, 7, 8]);
    expect(readyCueIndex, 9);
    expect(nextSongCueIndex, 10);
    expect(nextSongCueFile, 'next_song');
    expect(normalizeSectionLabel('인트로'), 'Intro');
    expect(normalizeSectionLabel('간주'), 'Interlude');
    expect(normalizeSectionLabel('브릿지'), 'Bridge');
    expect(sectionCueIndexFor('간주'), 5);
    expect(sectionCueIndexFor('알수없음'), 8);
    expect(verse.name, 'Verse');
    expect(chorus.name, 'Chorus');

    final row = player.current!.toMap()
      ..remove('section_voice_cue')
      ..remove('auto_advance_next_song');
    final old = Preset.fromMap(row);
    expect(old.sectionVoiceCue, isTrue);
    expect(old.autoAdvanceNextSong, isFalse);
    final edited = old.copyWith(
      sectionVoiceCue: false,
      autoAdvanceNextSong: true,
    );
    expect(Preset.fromJson(edited.toJson()).toMap(), edited.toMap());
    expect(edited.toMap()['section_voice_cue'], 0);
    expect(edited.toMap()['auto_advance_next_song'], 1);
  });

  test('소수 첫째 자리까지 BPM을 저장하고 다이얼은 반올림한 값에서 1씩 조절한다', () {
    player.changeBpm(120.46);
    expect(player.current!.bpm, 120.5);
    expect(repo.getPreset('a')!.bpm, 120.5);
    player.adjustBpmByDial(1);
    expect(player.current!.bpm, 122.0);

    player.changeBpm(120.44);
    expect(player.current!.bpm, 120.4);
    player.adjustBpmByDial(-1);
    expect(player.current!.bpm, 119.0);
    expect(repo.getPreset('a')!.bpm, 119.0);
  });

  test('곡별로 순서를 다시 매기고 잘못된 목록을 저장해도 기존 구성을 보존한다', () {
    player.saveSections('a', [intro, verse], sectionVoiceCue: false);
    player.saveSections('a', [chorus, intro], autoAdvanceNextSong: true);
    expect(player.sections.map((s) => s.id), ['c', 'i']);
    expect(player.sections.map((s) => s.sectionOrder), [0, 1]);
    expect(repo.getSection('v'), isNull);
    expect(player.current!.sectionVoiceCue, isFalse);
    expect(player.current!.autoAdvanceNextSong, isTrue);
    expect(() => player.saveSections('b', [intro]), throwsFormatException);
    expect(
      () => player.saveSections('a', [verse.copyWith(barCount: 0)]),
      throwsFormatException,
    );
    expect(player.sections.map((s) => s.id), ['c', 'i']);
    player.saveSections('a', []);
    expect(player.sections, isEmpty);
  });

  testWidgets('2/4박자에서 Intro와 Verse를 차례로 안내하고 곡 끝에서 멈춘다', (tester) async {
    final introCue = sectionCueIndexFor('Intro');
    player.saveSections('a', [intro, verse]);
    player.toggleCountIn();
    await player.togglePlay();
    await tester.pump();
    expect(player.beat!.isCountIn, isTrue);
    expect(player.currentSection, isNull);
    expect(engine.triggeredCues, [introCue]);
    expect(engine.triggeredVoices, isEmpty);
    await tester.pump(beat);
    expect(player.beat!.isCountIn, isTrue);
    expect(engine.triggeredCues, [introCue]);
    expect(engine.triggeredVoices, [2]);

    await tester.pump(beat);
    expect(player.currentSectionIndex, 0);
    expect(player.currentSectionBar, 1);
    expect(player.remainingBarsInSection, 1);
    await tester.pump(beat);
    expect(engine.triggeredCues, [introCue]);
    expect(engine.triggeredVoices, [2]);
    await tester.pump(beat);
    expect(player.currentSectionBar, 2);
    expect(player.remainingBarsInSection, 0);
    expect(engine.triggeredCues, [introCue, 1]);
    expect(engine.triggeredVoices, [2]);
    await tester.pump(beat);
    expect(engine.triggeredVoices, [2, 2]);
    await tester.pump(beat);
    expect(player.currentSection?.id, 'v');
    expect(player.nextSection, isNull);
    expect(player.playing, isTrue);
    await tester.pump(bar);
    expect(player.playing, isFalse);
    expect(player.currentSectionIndex, isNull);
    expect(engine.triggeredCues, [introCue, 1]);
    expect(engine.triggeredVoices, [2, 2]);
  });

  void prepareCountIn({int bars = 1, bool sectionVoiceCue = true}) {
    player.setMeter(
      player.current!.copyWith(numerator: 4, denominator: 4, countInBars: bars),
    );
    player.saveSections('a', [
      intro,
      verse,
      chorus,
    ], sectionVoiceCue: sectionVoiceCue);
  }

  Future<void> checkFinalCountInBar(WidgetTester tester, int cue) async {
    expect(player.beat!.isCountIn, isTrue);
    expect(player.beat!.beatNumber, 1);
    expect(engine.triggeredCues, [cue]);
    expect(engine.triggeredVoices, isEmpty);
    await tester.pump(beat);
    expect(engine.triggeredVoices, [2]);
    await tester.pump(beat);
    expect(engine.triggeredVoices, [2, 3]);
    await tester.pump(beat);
    expect(player.beat!.isCountIn, isTrue);
    expect(engine.triggeredCues, [cue]);
    expect(engine.triggeredVoices, [2, 3, 4]);
    await tester.pump(beat);
    expect(player.beat!.isCountIn, isFalse);
  }

  testWidgets('4/4박자 한 마디 카운트인에 Intro와 2, 3, 4를 안내한다', (tester) async {
    prepareCountIn();
    await player.togglePlay();
    await tester.pump();
    await checkFinalCountInBar(tester, sectionCueIndexFor('Intro'));
    expect(player.currentSection?.name, 'Intro');
    player.stop();
  });

  testWidgets('4/4박자에서 Verse로 시작하면 카운트인에 Verse와 2, 3, 4를 안내한다', (tester) async {
    prepareCountIn();
    player.saveSections('a', [verse, chorus]);
    await player.togglePlay();
    await tester.pump();
    await checkFinalCountInBar(tester, sectionCueIndexFor('Verse'));
    expect(player.currentSection?.name, 'Verse');
    player.stop();
  });

  testWidgets('4/4박자 두 마디 카운트인 중 둘째 마디에만 Intro와 2, 3, 4가 나온다', (tester) async {
    prepareCountIn(bars: 2);
    await player.togglePlay();
    await tester.pump();
    await tester.pump(beat * 3);
    expect(player.beat!.isCountIn, isTrue);
    expect(player.beat!.barNumber, 1);
    expect(engine.triggeredCues, isEmpty);
    expect(engine.triggeredVoices, isEmpty);

    await tester.pump(beat);
    expect(player.beat!.barNumber, 2);
    await checkFinalCountInBar(tester, sectionCueIndexFor('Intro'));
    expect(player.currentSection?.name, 'Intro');
    player.stop();
  });

  testWidgets('4/4박자 카운트인에서 미리 선택한 Chorus와 2, 3, 4를 안내한다', (tester) async {
    prepareCountIn();
    player.tapSectionCard(2);
    await player.togglePlay();
    await tester.pump();
    await checkFinalCountInBar(tester, sectionCueIndexFor('Chorus'));
    expect(player.currentSection?.name, 'Chorus');
    player.stop();
  });

  testWidgets('4/4박자에서 섹션 안내를 끄면 카운트인에 큐와 숫자 음성이 모두 없다', (tester) async {
    prepareCountIn(sectionVoiceCue: false);
    await player.togglePlay();
    await tester.pump();
    await tester.pump(beat * 3);
    expect(player.beat!.isCountIn, isTrue);
    expect(engine.triggeredCues, isEmpty);
    expect(engine.triggeredVoices, isEmpty);
    player.stop();
  });

  testWidgets('미리 선택한 섹션에서 시작해 한 마디 안내 후 이동하고 현재 섹션을 한 번 반복한다', (tester) async {
    player.saveSections('a', [intro, verse, chorus]);
    player.tapSectionCard(2);
    expect(player.currentSectionBar, 1);
    await player.togglePlay();
    await tester.pump();
    expect(player.currentSectionIndex, 2);
    expect(player.currentSectionBar, 1);
    player.tapSectionCard(0);
    player.tapSectionCard(0);
    expect(player.queuedSectionIndex, isNull);
    player.tapSectionCard(2);
    expect(player.repeatCurrentSection, isTrue);
    player.tapSectionCard(1);
    expect(player.repeatCurrentSection, isFalse);
    expect(player.nextSection?.id, 'v');
    await tester.pump(beat);
    expect(player.currentSectionIndex, 2);
    expect(engine.triggeredCues, isEmpty);
    expect(engine.triggeredVoices, isEmpty);
    await tester.pump(beat);
    expect(player.currentSectionIndex, 2);
    expect(player.queuedSectionIndex, 1);
    expect(engine.triggeredCues, [sectionCueIndexFor('Verse')]);
    await tester.pump(beat);
    expect(engine.triggeredVoices, [2]);

    // 이동한 벌스가 한 마디이므로 도착한 첫 박에 바로 코러스를 안내한다.
    await tester.pump(beat);
    expect(player.currentSectionIndex, 1);
    expect(player.queuedSectionIndex, isNull);
    expect(engine.triggeredCues, [1, 3]);
    expect(engine.triggeredVoices, [2]);
    await tester.pump(beat);
    expect(engine.triggeredVoices, [2, 2]);
    await tester.pump(beat);
    expect(player.currentSectionIndex, 2);
    await tester.pump(bar);
    expect(player.currentSectionBar, 2);
    player.tapSectionCard(0);
    player.tapSectionCard(2);
    expect(player.queuedSectionIndex, isNull);
    expect(player.nextSection?.id, 'c');
    await tester.pump(bar);
    expect(player.currentSectionBar, 1);
    expect(player.repeatCurrentSection, isFalse);
    await tester.pump(bar);
    expect(player.currentSectionBar, 2);
    expect(engine.triggeredCues, [1, 3]);
    expect(engine.triggeredVoices, [2, 2]);
    player.stop();
  });

  testWidgets('이전 섹션을 예약하면 현재 섹션의 마지막 마디에 안내한 뒤 첫 마디로 돌아간다', (tester) async {
    player.saveSections('a', [intro, verse, chorus]);
    await player.togglePlay();
    await tester.pump();
    await tester.pump(bar * (intro.bars + verse.bars + 1));
    expect(player.currentSectionIndex, 2);
    expect(player.currentSectionBar, 2);

    player.tapSectionCard(0);
    expect(player.queuedSectionIndex, 0);
    expect(player.currentSectionIndex, 2);
    await tester.pump(beat);
    expect(player.beat!.beatNumber, 2);
    expect(player.currentSectionIndex, 2);
    expect(player.currentSectionBar, 2);
    expect(player.queuedSectionIndex, 0);

    await tester.pump(beat);
    expect(player.currentSectionIndex, 2);
    expect(player.currentSectionBar, 3);
    expect(player.isQueuedJumpCueBar, isTrue);
    expect(engine.triggeredCues.last, sectionCueIndexFor('Intro'));
    await tester.pump(beat);
    expect(player.currentSectionIndex, 2);
    expect(engine.triggeredVoices, [2, 2, 2]);
    await tester.pump(beat);
    expect(player.beat!.beatNumber, 1);
    expect(player.currentSectionIndex, 0);
    expect(player.currentSectionBar, 1);
    expect(player.queuedSectionIndex, isNull);
    player.stop();
  });

  for (final (numerator, denominator, counts) in const [
    (4, 4, [2, 3, 4]),
    (5, 4, [1, 2, 3, 4]),
    (6, 8, [null, 1, 2, 3, 4]),
  ]) {
    testWidgets(
      '$numerator/$denominator박자에서 예약한 섹션명과 카운트를 한 마디 안내한 뒤 첫 박에 이동한다',
      (tester) async {
        final step = denominator == 8 ? beat ~/ 2 : beat;
        player.setMeter(
          player.current!.copyWith(
            numerator: numerator,
            denominator: denominator,
          ),
        );
        player.saveSections('a', [intro, verse, chorus], sectionVoiceCue: true);
        await player.togglePlay();
        await tester.pump();
        await tester.pump(step);
        player.tapSectionCard(2);
        expect(player.barsUntilSectionTransition, 2);
        await tester.pump(step * (numerator - 2));
        expect(player.beat!.beatNumber, numerator);
        expect(engine.triggeredCues, isEmpty);
        expect(engine.triggeredVoices, isEmpty);

        // 인트로의 마지막 마디에는 원래 다음 섹션인 벌스 대신 코러스만 안내한다.
        await tester.pump(step);
        expect(player.beat!.barNumber, 2);
        expect(player.beat!.beatNumber, 1);
        expect(player.currentSection?.id, intro.id);
        expect(player.currentSectionBar, 2);
        expect(player.isQueuedJumpCueBar, isTrue);
        expect(player.barsUntilSectionTransition, 1);
        expect(engine.triggeredCues, [sectionCueIndexFor('Chorus')]);
        expect(engine.triggeredVoices, isEmpty);
        final voices = <int>[];
        for (final count in counts) {
          await tester.pump(step);
          if (count != null) voices.add(count);
          expect(engine.triggeredVoices, voices);
          expect(player.currentSectionIndex, 0);
          expect(player.queuedSectionIndex, 2);
        }

        await tester.pump(step);
        expect(player.beat!.barNumber, 3);
        expect(player.beat!.beatNumber, 1);
        expect(player.currentSection?.id, chorus.id);
        expect(player.currentSectionBar, 1);
        expect(player.queuedSectionIndex, isNull);
        expect(player.isQueuedJumpCueBar, isFalse);
        expect(engine.triggeredCues, [sectionCueIndexFor('Chorus')]);
        expect(engine.triggeredVoices, voices);
        player.stop();
      },
    );
  }

  testWidgets('보이스 안내를 끄면 예약한 섹션으로 다음 마디 첫 박에 바로 이동한다', (tester) async {
    player.saveSections('a', [intro, verse, chorus], sectionVoiceCue: false);
    await player.togglePlay();
    await tester.pump();
    player.tapSectionCard(2);
    expect(player.barsUntilSectionTransition, 1);
    await tester.pump(beat);
    expect(player.currentSectionIndex, 0);
    await tester.pump(beat);
    expect(player.beat!.beatNumber, 1);
    expect(player.currentSectionIndex, 2);
    expect(player.currentSectionBar, 1);
    expect(player.queuedSectionIndex, isNull);
    expect(engine.triggeredCues, isEmpty);
    expect(engine.triggeredVoices, isEmpty);
    player.stop();
  });

  testWidgets('자동 이어가기 직전 마디에 다음 곡의 첫 섹션명 대신 Next Song과 2, 3, 4를 안내한다', (
    tester,
  ) async {
    player.setMeter(player.current!.copyWith(numerator: 4));
    player.saveSections('a', [intro], autoAdvanceNextSong: true);
    player.saveSections('b', [chorus.copyWith(presetId: 'b')]);
    await player.togglePlay();
    await tester.pump();
    await tester.pump(beat * 3);
    expect(engine.triggeredCues, isEmpty);
    expect(engine.triggeredVoices, isEmpty);

    await tester.pump(beat);
    expect(player.currentSectionBar, intro.bars);
    expect(player.nextSection?.name, 'Chorus');
    expect(player.beat!.beatNumber, 1);
    expect(engine.triggeredCues, [nextSongCueIndex]);
    expect(engine.triggeredVoices, isEmpty);
    const counts = [2, 3, 4];
    for (final (index, count) in counts.indexed) {
      await tester.pump(beat);
      expect(player.current?.id, 'a');
      expect(player.beat!.beatNumber, count);
      expect(engine.triggeredVoices, counts.take(index + 1));
    }
    await tester.pump(beat);
    expect(player.current?.id, 'b');
    expect(player.currentSection?.name, 'Chorus');
    expect(player.currentSectionBar, 1);
    expect(player.beat!.beatNumber, 1);
    expect(engine.triggeredCues, [nextSongCueIndex]);
    expect(engine.triggeredVoices, [2, 3, 4]);
    player.stop();
  });

  testWidgets('안내를 끄고 잠가도 다음 곡으로 넘어가며 마지막 곡에서는 멈춘다', (tester) async {
    player.saveSections(
      'a',
      [verse],
      sectionVoiceCue: false,
      autoAdvanceNextSong: true,
    );
    player.saveSections('b', [
      intro.copyWith(bars: 1),
    ], autoAdvanceNextSong: true);
    await player.togglePlay();
    await tester.pump();
    player.toggleLock();
    await tester.pump(bar);
    expect(player.current?.id, 'b');
    expect(player.currentSection?.id, 'i');
    expect(player.currentSectionBar, 1);
    expect(player.playing, isTrue);
    expect(engine.triggeredCues, isEmpty);
    expect(engine.triggeredVoices, isEmpty);
    await tester.pump(bar);
    expect(player.playing, isFalse);
    expect(engine.triggeredCues, isEmpty);
    expect(engine.triggeredVoices, isEmpty);
  });

  Future<void> startVerse(
    WidgetTester tester,
    int numerator,
    int denominator, {
    bool sectionVoiceCue = true,
  }) async {
    player.setMeter(
      player.current!.copyWith(numerator: numerator, denominator: denominator),
    );
    // 벌스가 한 마디이므로 재생을 시작한 첫 박이 마지막 마디의 첫 박이다.
    player.saveSections('a', [verse, chorus], sectionVoiceCue: sectionVoiceCue);
    await player.togglePlay();
    await tester.pump();
    expect(player.currentSection?.id, 'v');
    expect(player.beat!.beatNumber, 1);
    expect(engine.triggeredCues, sectionVoiceCue ? [3] : isEmpty);
    expect(engine.triggeredVoices, isEmpty);
  }

  testWidgets('4/4박자에서 첫 박에 섹션을 안내하고 2~4박에 2, 3, 4를 센다', (tester) async {
    await startVerse(tester, 4, 4);
    await tester.pump(beat);
    expect(engine.triggeredVoices, [2]);
    await tester.pump(beat);
    expect(engine.triggeredVoices, [2, 3]);
    await tester.pump(beat);
    expect(engine.triggeredVoices, [2, 3, 4]);
    expect(engine.triggeredCues, [3]);
    player.stop();
  });

  testWidgets('3/4박자에서 첫 박에 섹션을 안내하고 2~3박에 2, 3을 센다', (tester) async {
    await startVerse(tester, 3, 4);
    await tester.pump(beat);
    expect(engine.triggeredVoices, [2]);
    await tester.pump(beat);
    expect(engine.triggeredVoices, [2, 3]);
    expect(engine.triggeredCues, [3]);
    player.stop();
  });

  testWidgets('5/4박자에서 첫 박에 섹션을 안내하고 2~5박에 1, 2, 3, 4를 센다', (tester) async {
    await startVerse(tester, 5, 4);
    await tester.pump(beat);
    expect(engine.triggeredVoices, [1]);
    await tester.pump(beat);
    expect(engine.triggeredVoices, [1, 2]);
    await tester.pump(beat);
    expect(engine.triggeredVoices, [1, 2, 3]);
    await tester.pump(beat);
    expect(engine.triggeredVoices, [1, 2, 3, 4]);
    expect(engine.triggeredCues, [3]);
    player.stop();
  });

  testWidgets('6/8박자에서 첫 박에 섹션을 안내하고 3~6박에 1, 2, 3, 4를 센다', (tester) async {
    const eighth = Duration(milliseconds: 250);
    await startVerse(tester, 6, 8);
    await tester.pump(eighth);
    expect(engine.triggeredVoices, isEmpty);
    await tester.pump(eighth);
    expect(engine.triggeredVoices, [1]);
    await tester.pump(eighth);
    expect(engine.triggeredVoices, [1, 2]);
    await tester.pump(eighth);
    expect(engine.triggeredVoices, [1, 2, 3]);
    await tester.pump(eighth);
    expect(engine.triggeredVoices, [1, 2, 3, 4]);
    expect(engine.triggeredCues, [3]);
    player.stop();
  });

  testWidgets('섹션 안내를 끄면 다음 섹션으로 넘어갈 때까지 큐와 숫자 음성이 모두 없다', (tester) async {
    await startVerse(tester, 4, 4, sectionVoiceCue: false);
    await tester.pump(beat * 4);
    expect(player.currentSection?.id, 'c');
    expect(engine.triggeredCues, isEmpty);
    expect(engine.triggeredVoices, isEmpty);
    player.stop();
  });
}
