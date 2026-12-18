import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

abstract interface class BackgroundPlaybackBridge {
  Future<void> startService({required String title, required double bpm});
  Future<void> updateService({required String title, required double bpm});
  Future<void> stopService();
  Future<void> setKeepScreenOn(bool enabled);
  void setOnStopRequested(VoidCallback? callback);
  void dispose();
}

final class MethodChannelBackgroundPlaybackBridge
    implements BackgroundPlaybackBridge {
  static const _channel = MethodChannel('com.clicker/background_playback');

  Future<void> _invoke(String method, [Map<String, Object>? arguments]) async {
    try {
      await _channel.invokeMethod<void>(method, arguments);
    } on MissingPluginException {
      // 네이티브 서비스를 제공하지 않는 환경에서도 재생을 계속한다.
      return;
    } on PlatformException catch (error) {
      debugPrint('백그라운드 재생 요청 실패: $method (${error.code})');
    }
  }

  @override
  Future<void> startService({required String title, required double bpm}) =>
      _invoke('startService', {'title': title, 'bpm': bpm});

  @override
  Future<void> updateService({required String title, required double bpm}) =>
      _invoke('updateService', {'title': title, 'bpm': bpm});

  @override
  Future<void> stopService() => _invoke('stopService');

  @override
  Future<void> setKeepScreenOn(bool enabled) =>
      _invoke('setKeepScreenOn', {'enabled': enabled});

  @override
  void setOnStopRequested(VoidCallback? callback) {
    if (callback == null) {
      _channel.setMethodCallHandler(null);
      return;
    }
    _channel.setMethodCallHandler((call) async {
      if (call.method == 'onStopRequested') callback();
    });
  }

  @override
  void dispose() => setOnStopRequested(null);
}

class NoopBackgroundPlaybackBridge implements BackgroundPlaybackBridge {
  const NoopBackgroundPlaybackBridge();

  @override
  Future<void> startService({required String title, required double bpm}) async {}

  @override
  Future<void> updateService({required String title, required double bpm}) async {}

  @override
  Future<void> stopService() async {}

  @override
  Future<void> setKeepScreenOn(bool enabled) async {}

  @override
  void setOnStopRequested(VoidCallback? callback) {}

  @override
  void dispose() {}
}
