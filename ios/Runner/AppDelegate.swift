import AVFoundation
import Flutter
import UIKit

/// 点击反馈：随包提示音 + 中等强度触感。不依赖系统键盘点击音开关。
final class TapFeedbackPlayer {
  private let player: AVAudioPlayer?
  private let impact = UIImpactFeedbackGenerator(style: .medium)

  init() {
    var loaded: AVAudioPlayer?
    let key = FlutterDartProject.lookupKey(forAsset: "assets/sounds/feedback_tap.wav")
    if let path = Bundle.main.path(forResource: key, ofType: nil),
      let audio = try? AVAudioPlayer(contentsOf: URL(fileURLWithPath: path))
    {
      audio.volume = 0.8
      audio.prepareToPlay()
      loaded = audio
    }
    player = loaded
    impact.prepare()
  }

  func play() {
    impact.impactOccurred()
    if let player = player {
      player.currentTime = 0
      player.play()
    }
  }
}

@main
@objc class AppDelegate: FlutterAppDelegate, FlutterImplicitEngineDelegate {
  private let tapFeedback = TapFeedbackPlayer()

  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }

  func didInitializeImplicitFlutterEngine(_ engineBridge: FlutterImplicitEngineBridge) {
    GeneratedPluginRegistrant.register(with: engineBridge.pluginRegistry)
    // 本地文件夹需要安全作用域书签，Dart 侧无法创建，注册原生通道。
    FolderAccess.register(
      with: engineBridge.applicationRegistrar.messenger()
    )
    let feedbackChannel = FlutterMethodChannel(
      name: "app_feedback",
      binaryMessenger: engineBridge.applicationRegistrar.messenger()
    )
    feedbackChannel.setMethodCallHandler { [weak self] call, result in
      switch call.method {
      case "tap":
        self?.tapFeedback.play()
        result(true)
      default:
        result(FlutterMethodNotImplemented)
      }
    }
  }
}
