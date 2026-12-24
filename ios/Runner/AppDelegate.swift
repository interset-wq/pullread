import AVFoundation
import Flutter
import QuickLook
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
    artifactPreview.register(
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

/// Presents read-only artifact copies through QuickLook. Original repository
/// files stay untouched; the system viewer reads only the temporary copy.
final class ArtifactPreview: NSObject, QLPreviewControllerDataSource, QLPreviewControllerDelegate {
  private var previewURL: URL?

  func register(with messenger: FlutterBinaryMessenger) {
    let channel = FlutterMethodChannel(
      name: "pullread/artifact",
      binaryMessenger: messenger
    )
    channel.setMethodCallHandler { [weak self] call, result in
      self?.handle(call, result: result)
    }
  }

  private func handle(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
    guard call.method == "open" else {
      result(FlutterMethodNotImplemented)
      return
    }
    guard
      let args = call.arguments as? [String: Any],
      let path = args["path"] as? String,
      !path.isEmpty
    else {
      result(
        FlutterError(
          code: "bad_args",
          message: "path is required",
          details: nil
        )
      )
      return
    }
    let fileName =
      (args["fileName"] as? String)
      ?? URL(fileURLWithPath: path).lastPathComponent
    DispatchQueue.main.async { [weak self] in
      self?.open(path: path, fileName: fileName, result: result)
    }
  }

  private func open(
    path: String,
    fileName: String,
    result: @escaping FlutterResult
  ) {
    guard FileManager.default.fileExists(atPath: path) else {
      result(
        FlutterError(code: "failed", message: "File does not exist", details: nil)
      )
      return
    }
    guard let host = Self.topViewController() else {
      result(
        FlutterError(
          code: "failed",
          message: "No view controller to present QuickLook",
          details: nil
        )
      )
      return
    }
    guard
      let caches = FileManager.default.urls(
        for: .cachesDirectory,
        in: .userDomainMask
      ).first
    else {
      result(
        FlutterError(
          code: "failed",
          message: "Cache directory is unavailable",
          details: nil
        )
      )
      return
    }
    let root = caches.appendingPathComponent("artifact_preview", isDirectory: true)
    try? FileManager.default.removeItem(at: root)
    do {
      try FileManager.default.createDirectory(
        at: root,
        withIntermediateDirectories: true
      )
      let target = root.appendingPathComponent(Self.sanitize(fileName))
      try FileManager.default.copyItem(
        at: URL(fileURLWithPath: path),
        to: target
      )
      guard QLPreviewController.canPreview(target as NSURL) else {
        result(
          FlutterError(
            code: "no_handler",
            message: "QuickLook cannot preview this file",
            details: nil
          )
        )
        return
      }
      previewURL = target
      let controller = QLPreviewController()
      controller.dataSource = self
      controller.delegate = self
      host.present(controller, animated: true)
      result(true)
    } catch {
      result(
        FlutterError(
          code: "failed",
          message: error.localizedDescription,
          details: nil
        )
      )
    }
  }

  func numberOfPreviewItems(in controller: QLPreviewController) -> Int {
    previewURL == nil ? 0 : 1
  }

  func previewController(
    _ controller: QLPreviewController,
    previewItemAt index: Int
  ) -> QLPreviewItem {
    (previewURL ?? URL(fileURLWithPath: "")) as NSURL
  }

  private static func sanitize(_ raw: String) -> String {
    let candidate = raw.trimmingCharacters(in: .whitespacesAndNewlines)
    let base = (candidate as NSString).lastPathComponent
    if base.isEmpty || base == "." || base == ".." {
      return "artifact.bin"
    }
    return base
  }

  private static func topViewController() -> UIViewController? {
    let scenes = UIApplication.shared.connectedScenes.compactMap {
      $0 as? UIWindowScene
    }
    let windows = scenes.flatMap { $0.windows }
    let window = windows.first(where: { $0.isKeyWindow }) ?? windows.first
    var controller = window?.rootViewController
    while let presented = controller?.presentedViewController {
      controller = presented
    }
    return controller
  }
}
