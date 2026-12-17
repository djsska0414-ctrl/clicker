import 'dart:io';
import 'dart:isolate';
import 'dart:math' as math;
import 'dart:typed_data';

/// 인트로 파일은 별도 격리 실행 영역에서 읽고 좌우 교차 배열로 변환한다.
class WavAudio {
  WavAudio._(this.stereo, this.sampleRate, this.channels);
  final Float32List stereo;
  final int sampleRate;
  final int channels;
  int get frames => stereo.length ~/ 2;
  int get durationMs => (frames * 1000 / sampleRate).round();

  Float32List get mono {
    final result = Float32List(frames);
    for (var i = 0; i < frames; i++) {
      result[i] = (stereo[i * 2] + stereo[i * 2+1]) / 2;
    }
    return result;
  }

  static Future<WavAudio> read(String path) => Isolate.run(() async {
    final file = File(path);
    if (await file.length() > 128 * 1024 * 1024) {
      throw const FormatException('128MB 이하의 인트로를 선택해 주세요.');
    }
    return decode(await file.readAsBytes());
  });

  static WavAudio decode(Uint8List bytes) {
    final data = ByteData.sublistView(bytes);
    int short(int at) => data.getUint16(at, Endian.little);
    int word(int at) => data.getUint32(at, Endian.little);
    String tag(int at) => String.fromCharCodes(bytes, at, at + 4);
    const invalid = FormatException('손상되었거나 지원되지 않는 WAV 파일입니다.');
    if (bytes.length < 12 || tag(0) != 'RIFF' || tag(8) != 'WAVE') throw invalid;
    int? formatAt;
    int? start;
    var size = 0;
    final end = word(4) + 8;
    if (end > bytes.length) throw invalid;
    for (var pos = 12; pos + 8 <= end;) {
      final length = word(pos + 4);
      final payload = pos + 8;
      if (payload + length > end) throw invalid;
      if (tag(pos) == 'fmt ' && length >= 16) formatAt = payload;
      if (tag(pos) == 'data') {
        start = payload;
        size = length;
      }
      pos = payload + length + (length & 1);
    }
    if (formatAt == null || start == null || size == 0) throw invalid;
    final format = short(formatAt);
    final channels = short(formatAt + 2);
    final rate = word(formatAt + 4);
    final bits = short(formatAt + 14);
    if ((channels != 1 && channels != 2) || rate < 8000 || rate > 384000 ||
      !(format == 1 && [8,16,24,32].contains(bits) || format == 3 && bits == 32)) {
      throw invalid;
    }
    final step = bits ~/ 8;
    final stride = step * channels;
    if (short(formatAt + 12) != stride || size % stride != 0) throw invalid;
    final frames = size ~/ stride;
    if (frames > 16000000) throw const FormatException('인트로 길이를 줄여 주세요.');
    double sample(int at) {
      if (format == 3) {
        final value = data.getFloat32(at, Endian.little);
        if (!value.isFinite) throw invalid;
        return value.clamp(-1.0,1.0);
      }
      return switch(bits) {
        8 => (bytes[at] - 128)/128,
        16 => data.getInt16(at, Endian.little)/32768,
        24 => (short(at) + (data.getInt8(at + 2) << 16))/8388608,
        _ => data.getInt32(at, Endian.little)/2147483648,
      };
    }
    final output = Float32List(frames * 2);
    for (var i = 0; i < frames; i++) {
      final at = start + i * stride;
      output[i*2] = sample(at);
      output[i*2+1] = channels == 1 ? output[i*2] : sample(at + step);
    }
    return WavAudio._(output, rate, channels);
  }

  /// 시뮬레이터용 추정치. 반복되는 뚜렷한 소리의 간격이 없으면 제안하지 않는다.
  static double? estimateBpm(Float32List samples, int rate) {
    final window = math.max(1, rate ~/ 100);
    final levels = <double>[];
    var peak = 0.0;
    for (var i = 0; i + window <= samples.length; i += window) {
      var level = 0.0;
      for (var j = 0; j < window; j++) {
        level += samples[i+j].abs();
      }
      levels.add(level);
      peak = math.max(peak,level);
    }
    if (peak < .0001) return null;
    final gaps = <int>[];
    var last = -1000;
    var prior = 0.0;
    for (final (i,level) in levels.indexed) {
      if (level > peak * .2 && level > prior * 1.6 && i - last >= 18) {
        if (last >= 0 && i - last <= 300) gaps.add(i-last);
        last = i;
      }
      prior = level;
    }
    if (gaps.length < 2) return null;
    gaps.sort();
    final median = gaps[gaps.length ~/ 2];
    final near = gaps.where((g) => (g-median).abs() <= median * .1);
    if (near.length < 2 || near.length * 2 < gaps.length) return null;
    final bpm = 60 * rate * near.length / (window * near.reduce((a,b) => a+b));
    return (bpm * 10).round()/10;
  }
}
