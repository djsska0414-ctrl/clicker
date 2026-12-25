import AVFoundation
import Flutter
import MediaPlayer
import UIKit

@main
@objc class AppDelegate: FlutterAppDelegate, FlutterImplicitEngineDelegate {
  private var backgroundPlayback: ClickerBackgroundPlaybackPlugin?

  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }

  func didInitializeImplicitFlutterEngine(_ engineBridge: FlutterImplicitEngineBridge) {
    GeneratedPluginRegistrant.register(with: engineBridge.pluginRegistry)
    guard let messenger = engineBridge.pluginRegistry
      .registrar(forPlugin: "ClickerBackgroundPlaybackPlugin")?.messenger()
    else { return }
    backgroundPlayback = ClickerBackgroundPlaybackPlugin(messenger: messenger)
  }
}

private final class ClickerBackgroundPlaybackPlugin {
  private let channel: FlutterMethodChannel
  private var remoteCommandTargets: [(MPRemoteCommand, Any)] = []
  private var interruptionObserver: NSObjectProtocol?

  init(messenger: FlutterBinaryMessenger) {
    channel = FlutterMethodChannel(
      name: "com.clicker/background_playback", binaryMessenger: messenger
    )
    // startService 호출 전에도 첫 박자부터 무음 모드와 화면 잠금 상태에서 재생할 수 있게 한다.
    configureAudioSessionCategory()
    channel.setMethodCallHandler { [weak self] call, result in
      guard let self = self else {
        result(FlutterMethodNotImplemented)
        return
      }
      self.handle(call, result: result)
    }
  }

  deinit {
    channel.setMethodCallHandler(nil)
    stopService()
  }

  private func handle(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
    let arguments = call.arguments as? [String: Any]
    switch call.method {
    case "getAppDataDir":
      getAppDataDir(result)

    case "startService", "updateService":
      // Flutter의 숫자와 불리언은 모두 NSNumber로 전달되므로 타입을 구분한다.
      guard let title = arguments?["title"] as? String,
            let bpm = arguments?["bpm"] as? NSNumber,
            CFGetTypeID(bpm) != CFBooleanGetTypeID(),
            bpm.doubleValue.isFinite else {
        result(FlutterError(code: "INVALID_ARGUMENT", message: "곡명과 BPM이 필요합니다.", details: nil))
        return
      }
      if call.method == "startService" {
        startService()
      }
      updateNowPlaying(title: title, bpm: bpm.doubleValue)
      result(nil)

    case "stopService":
      stopService()
      result(nil)

    case "setKeepScreenOn":
      guard let flag = arguments?["enabled"] as? NSNumber,
            CFGetTypeID(flag) == CFBooleanGetTypeID() else {
        result(FlutterError(code: "INVALID_ARGUMENT", message: "화면 유지 여부가 필요합니다.", details: nil))
        return
      }
      let enabled = flag.boolValue
      DispatchQueue.main.async {
        UIApplication.shared.isIdleTimerDisabled = enabled
        result(nil)
      }

    default:
      result(FlutterMethodNotImplemented)
    }
  }

  private func getAppDataDir(_ result: FlutterResult) {
    let manager = FileManager.default
    guard let support = manager.urls(for: .applicationSupportDirectory, in: .userDomainMask).first else {
      result(FlutterError(code: "STORAGE_ERROR", message: "앱 지원 폴더를 찾을 수 없습니다.", details: nil))
      return
    }
    let directory = support.appendingPathComponent("clicker", isDirectory: true)
    do {
      try manager.createDirectory(at: directory, withIntermediateDirectories: true)
      result(directory.path)
    } catch {
      result(FlutterError(code: "STORAGE_ERROR", message: "데이터 폴더를 만들 수 없습니다.",
                          details: error.localizedDescription))
    }
  }

  private func configureAudioSessionCategory() {
    try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .default)
    try? AVAudioSession.sharedInstance().setPreferredSampleRate(48000)
  }

  private func startService() {
    configureAudioSessionCategory()
    let session = AVAudioSession.sharedInstance()
    try? session.setPreferredIOBufferDuration(0.004)
    try? session.setActive(true)

    // 시작 요청이 반복되어도 원격 명령과 인터럽트 알림은 한 번만 등록한다.
    guard remoteCommandTargets.isEmpty else { return }
    let center = MPRemoteCommandCenter.shared()
    for command in [center.stopCommand, center.pauseCommand, center.togglePlayPauseCommand] {
      command.isEnabled = true
      let target = command.addTarget { [weak self] _ in
        self?.requestStop()
        return .success
      }
      remoteCommandTargets.append((command, target))
    }

    interruptionObserver = NotificationCenter.default.addObserver(
      forName: AVAudioSession.interruptionNotification, object: session, queue: .main
    ) { [weak self] notification in
      guard let type = notification.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt,
            type == AVAudioSession.InterruptionType.began.rawValue else { return }
      self?.requestStop()
    }
  }

  private func requestStop() {
    DispatchQueue.main.async { [weak self] in
      guard let self = self, !self.remoteCommandTargets.isEmpty else { return }
      self.channel.invokeMethod("onStopRequested", arguments: nil)
    }
  }

  private func updateNowPlaying(title: String, bpm: Double) {
    let tempo = String(bpm)
    let formattedBpm = tempo.hasSuffix(".0") ? String(tempo.dropLast(2)) : tempo
    MPNowPlayingInfoCenter.default().nowPlayingInfo = [
      MPMediaItemPropertyTitle: title,
      MPMediaItemPropertyArtist: "CLICKER · \(formattedBpm) BPM",
      MPNowPlayingInfoPropertyPlaybackRate: 1.0,
    ]
  }

  private func stopService() {
    MPNowPlayingInfoCenter.default().nowPlayingInfo = nil
    for (command, target) in remoteCommandTargets {
      command.removeTarget(target)
    }
    remoteCommandTargets.removeAll()
    if let observer = interruptionObserver {
      NotificationCenter.default.removeObserver(observer)
      interruptionObserver = nil
    }
    try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
  }
}
