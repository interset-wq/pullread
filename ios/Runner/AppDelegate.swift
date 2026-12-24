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
    LooseFileInbox.shared.register(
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

/// Receives a single file opened from the Files app or share sheet and copies
/// it into the app cache so Dart can validate and read a temporary copy.
final class LooseFileInbox {
  static let shared = LooseFileInbox()
  static let channelName = "pullread/loose_file"
  private static let maxBytes = 20 * 1024 * 1024

  private struct PendingItem {
    let url: URL?
    let error: String?
  }

  private let lock = NSLock()
  private var pending: [PendingItem] = []
  private var channel: FlutterMethodChannel?

  private init() {}

  func register(with messenger: FlutterBinaryMessenger) {
    let channel = FlutterMethodChannel(
      name: Self.channelName,
      binaryMessenger: messenger
    )
    lock.lock()
    self.channel = channel
    lock.unlock()
    channel.setMethodCallHandler { [weak self] call, result in
      guard let self = self else {
        result(nil)
        return
      }
      if call.method == "getPendingFile" {
        self.fetchNext(result: result)
      } else {
        result(FlutterMethodNotImplemented)
      }
    }
  }

  func handle(urls: [URL]) {
    let files = urls.filter { $0.isFileURL }
    guard !files.isEmpty else { return }
    lock.lock()
    if files.count > 1 {
      pending.append(PendingItem(url: nil, error: "multiple"))
    } else {
      pending.append(PendingItem(url: files[0], error: nil))
    }
    let channel = self.channel
    lock.unlock()
    DispatchQueue.main.async {
      channel?.invokeMethod("fileAvailable", arguments: nil)
    }
  }

  private func fetchNext(result: @escaping FlutterResult) {
    lock.lock()
    if pending.isEmpty {
      lock.unlock()
      result(nil)
      return
    }
    let item = pending.removeFirst()
    lock.unlock()
    if let error = item.error {
      result(["error": error])
      return
    }
    guard let url = item.url else {
      result(["error": "read_failed", "message": "Missing file URL"])
      return
    }
    DispatchQueue.global(qos: .userInitiated).async {
      let outcome = self.copyToCache(url)
      DispatchQueue.main.async {
        result(outcome)
      }
    }
  }

  private func copyToCache(_ url: URL) -> [String: Any] {
    let scoped = url.startAccessingSecurityScopedResource()
    defer {
      if scoped { url.stopAccessingSecurityScopedResource() }
    }
    if let values = try? url.resourceValues(forKeys: [.fileSizeKey]),
      let size = values.fileSize, size > Self.maxBytes
    {
      return ["error": "too_large"]
    }
    guard
      let caches = FileManager.default.urls(
        for: .cachesDirectory,
        in: .userDomainMask
      ).first
    else {
      return [
        "error": "read_failed",
        "message": "Cache directory is unavailable",
      ]
    }
    let root = caches.appendingPathComponent("loose_incoming", isDirectory: true)
    let target = root.appendingPathComponent(UUID().uuidString)
    do {
      try FileManager.default.createDirectory(
        at: root,
        withIntermediateDirectories: true
      )
      let input = try FileHandle(forReadingFrom: url)
      defer { try? input.close() }
      _ = FileManager.default.createFile(atPath: target.path, contents: nil)
      let output = try FileHandle(forWritingTo: target)
      var finished = false
      defer {
        try? output.close()
        if !finished { try? FileManager.default.removeItem(at: target) }
      }
      var total = 0
      while true {
        let data = try input.read(upToCount: 64 * 1024) ?? Data()
        if data.isEmpty { break }
        total += data.count
        if total > Self.maxBytes {
          return ["error": "too_large"]
        }
        try output.write(contentsOf: data)
      }
      finished = true
      let name = url.lastPathComponent
      return [
        "path": target.path,
        "name": name.isEmpty ? "shared" : name,
        "mimeType": Self.mimeType(for: url),
        "size": total,
      ]
    } catch {
      try? FileManager.default.removeItem(at: target)
      return [
        "error": "read_failed",
        "message": error.localizedDescription,
      ]
    }
  }

  private static func mimeType(for url: URL) -> String {
    switch url.pathExtension.lowercased() {
    case "md", "markdown", "mdx": return "text/markdown"
    case "ipynb": return "application/json"
    case "html", "htm": return "text/html"
    default: return "application/octet-stream"
    }
  }
}
