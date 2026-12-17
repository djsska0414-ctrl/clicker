/// 기기 시간이 바뀌어도 역행하지 않는 밀리초 시계.
typedef Clock = int Function();

class TapTempoCalculator {
  TapTempoCalculator({Clock? clock}) : _clock = clock ?? _monotonicClock();

  static Clock _monotonicClock() {
    final watch = Stopwatch()..start();
    return () => watch.elapsedMilliseconds;
  }

  final Clock _clock;
  final List<int> _intervals = [];
  int? _previous;
  int get intervalCount => _intervals.length;

  void reset() {
    _previous = null;
    _intervals.clear();
  }

  /// 첫 탭과 리셋 직후에는 아직 유효한 간격이 없다.
  double? tap() {
    final now = _clock();
    final last = _previous;
    _previous = now;
    if (last == null || now - last > 2500 || now < last) {
      _intervals.clear();
      return null;
    }
    if (now == last) return null;
    if (_intervals.length == 8) _intervals.removeAt(0);
    _intervals.add(now - last);
    final sorted = _intervals.toList()..sort();
    Iterable<int> samples = sorted;
    if (sorted.length >= 4) {
      double quantile(double fraction) {
        final index = (sorted.length - 1) * fraction;
        final lower = sorted[index.floor()];
        return lower + (sorted[index.ceil()] - lower) * (index - index.floor());
      }
      final q1 = quantile(.25);
      final q3 = quantile(.75);
      final margin = 1.5 * (q3 - q1);
      samples = sorted.where((n) => n >= q1 - margin && n <= q3 + margin);
    }
    final mean = samples.reduce((a, b) => a + b) / samples.length;
    return normalizeBpm(60000 / mean);
  }

  /// 탭 간격 제한과 별개로 직접 입력 및 배속 변환에도 같은 범위를 적용한다.
  static double normalizeBpm(double bpm) =>
      (bpm.clamp(20.0, 300.0) * 10).round() / 10;
}
