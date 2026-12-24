import 'package:clicker/domain/tap_tempo_calculator.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  late TapTempoCalculator calculator;
  var now = 0;
  double? after(int ms) {
    now += ms;
    return calculator.tap();
  }

  setUp(() {
    now = 0;
    calculator = TapTempoCalculator(clock: () => now);
    expect(calculator.tap(), isNull);
  });

  test('사분위 범위로 느린 탭과 빠른 탭을 제외하고 최근 8개만 보관한다', () {
    for (final ms in [700, 500, 500, 500, 1700, 500, 500, 500]) {
      after(ms);
    }
    expect(after(90), 120);
    expect(calculator.intervalCount, 8);
    for (var i = 0; i < 8; i++) {
      after(400);
    }
    expect(after(400), 150);
  });

  test('정확히 2500밀리초는 유효하고 초과하면 다시 첫 탭이 된다', () {
    expect(after(2500), 24);
    expect(after(2501), isNull);
    expect(calculator.intervalCount, 0);
    expect(after(500), 120);
    expect(after(0), isNull);
    calculator.reset();
    expect(after(500), isNull);
  });

  test('분당 박자 수를 가장 가까운 정수로 반올림한다', () {
    expect(TapTempoCalculator.normalizeBpm(120.4), 120.0);
    expect(TapTempoCalculator.normalizeBpm(120.6), 121.0);
  });

  test('분당 박자 수를 20에서 300 사이로 제한한다', () {
    expect(after(100), 300);
    // 20에 해당하는 3000밀리초 간격은 리셋되므로 하한은 직접 확인한다.
    expect(TapTempoCalculator.normalizeBpm(15), 20);
    expect(TapTempoCalculator.normalizeBpm(305), 300);
  });
}
