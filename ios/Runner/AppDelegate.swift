import AVFoundation
import CoreGraphics
import Flutter
import QuickLook
import UIKit
import WebKit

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

/// Native launcher quick actions and future home screen widget integration.
final class NativeIntegrationBridge {
  static let shared = NativeIntegrationBridge()
  private static let typePrefix = "com.intersetwq.pullread."
  private var channel: FlutterMethodChannel?
  private var pendingAction: String?

  func register(with messenger: FlutterBinaryMessenger) {
    let channel = FlutterMethodChannel(
      name: "pullread/native",
      binaryMessenger: messenger
    )
    self.channel = channel
    channel.setMethodCallHandler { [weak self] call, result in
      switch call.method {
      case "getPendingAction":
        let action = self?.pendingAction
        self?.pendingAction = nil
        result(action)
      case "setShortcuts":
        let args = call.arguments as? [String: Any]
        let items = args?["shortcuts"] as? [[String: Any]] ?? []
        self?.setShortcuts(items)
        result(true)
      case "updateWidget":
        // The iOS WidgetKit extension will consume this payload once added.
        result(true)
      default:
        result(FlutterMethodNotImplemented)
      }
    }
  }

  func setShortcuts(_ items: [[String: Any]]) {
    let shortcuts: [UIApplicationShortcutItem] = items.compactMap {
      item -> UIApplicationShortcutItem? in
      guard let id = item["id"] as? String, !id.isEmpty,
        let label = item["label"] as? String, !label.isEmpty
      else { return nil }
      let icon: UIApplicationShortcutIcon
      switch id {
      case "continue":
        icon = UIApplicationShortcutIcon(type: .play)
      case "bookshelf":
        icon = UIApplicationShortcutIcon(type: .bookmark)
      case "search":
        icon = UIApplicationShortcutIcon(type: .search)
      case "updates":
        icon = UIApplicationShortcutIcon(type: .update)
      default:
        icon = UIApplicationShortcutIcon(type: .compose)
      }
      return UIApplicationShortcutItem(
        type: Self.typePrefix + id,
        localizedTitle: label,
        localizedSubtitle: nil,
        icon: icon,
        userInfo: ["id": id as NSString]
      )
    }
    DispatchQueue.main.async {
      UIApplication.shared.shortcutItems = shortcuts
    }
  }

  /// Called for both cold-start (`connectionOptions.shortcutItem`) and warm
  /// quick-action launches. Stores the action until Flutter consumes it.
  func handleShortcut(type: String) {
    guard type.hasPrefix(Self.typePrefix) else { return }
    let action = String(type.dropFirst(Self.typePrefix.count))
    DispatchQueue.main.async { [weak self] in
      guard let self else { return }
      self.pendingAction = action
      guard let channel = self.channel else { return }
      channel.invokeMethod("onAction", arguments: action) { [weak self] _ in
        if self?.pendingAction == action {
          self?.pendingAction = nil
        }
      }
    }
  }
}

@main
@objc class AppDelegate: FlutterAppDelegate, FlutterImplicitEngineDelegate {
  private let tapFeedback = TapFeedbackPlayer()
  private let artifactPreview = ArtifactPreview()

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
    PdfExportHandler.shared.register(
      with: engineBridge.applicationRegistrar.messenger()
    )
    ReadAloudHandler.shared.register(
      with: engineBridge.applicationRegistrar.messenger()
    )
    NativeIntegrationBridge.shared.register(
      with: engineBridge.applicationRegistrar.messenger()
    )
    let appIconChannel = FlutterMethodChannel(
      name: "app_icon",
      binaryMessenger: engineBridge.applicationRegistrar.messenger()
    )
    appIconChannel.setMethodCallHandler { call, result in
      switch call.method {
      case "getInfo":
        let bundle = Bundle.main
        let info = bundle.infoDictionary ?? [:]
        let versionName = info["CFBundleShortVersionString"] as? String ?? ""
        let versionCode: Int
        if let raw = info["CFBundleVersion"] as? String {
          versionCode = Int(raw) ?? 0
        } else if let raw = info["CFBundleVersion"] as? NSNumber {
          versionCode = raw.intValue
        } else {
          versionCode = 0
        }
        let payload: [String: Any] = [
          "packageName": bundle.bundleIdentifier ?? "",
          "versionName": versionName,
          "versionCode": versionCode,
        ]
        result(payload)
      default:
        result(FlutterMethodNotImplemented)
      }
    }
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
    case "txt": return "text/plain"
    default: return "application/octet-stream"
    }
  }
}

/// Renders a loopback print page in an offscreen WKWebView and paginates it
/// into an A4 PDF with UIPrintPageRenderer. The Dart side keeps the local
/// server alive until the result callback returns.
final class PdfExportHandler: NSObject {
  static let shared = PdfExportHandler()
  private var channel: FlutterMethodChannel?
  private var active: [String: PdfExportJob] = [:]

  func register(with messenger: FlutterBinaryMessenger) {
    let channel = FlutterMethodChannel(
      name: "pullread/pdf",
      binaryMessenger: messenger
    )
    self.channel = channel
    channel.setMethodCallHandler { [weak self] call, result in
      self?.handle(call, result: result)
    }
  }

  private func handle(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
    if call.method == "cancel" {
      let jobs = Array(active.values)
      for job in jobs {
        job.cancel()
      }
      result(!jobs.isEmpty)
      return
    }
    guard call.method == "exportPdf" else {
      result(FlutterMethodNotImplemented)
      return
    }
    guard
      let args = call.arguments as? [String: Any],
      let urlString = args["url"] as? String,
      let url = URL(string: urlString),
      url.scheme?.lowercased() == "http",
      let host = url.host,
      (host == "127.0.0.1" || host == "localhost"),
      let outputPath = args["outputPath"] as? String,
      !outputPath.isEmpty
    else {
      result(
        FlutterError(
          code: "bad_args",
          message: "Only local print pages with an output path can be exported",
          details: nil
        )
      )
      return
    }
    let title = (args["title"] as? String) ?? "PullRead"
    let id = UUID().uuidString
    let job = PdfExportJob(
      url: url,
      outputPath: outputPath,
      title: title,
      onProgress: { [weak self] progress in
        DispatchQueue.main.async {
          self?.channel?.invokeMethod("onProgress", arguments: progress)
        }
      }
    ) { [weak self] payload, errorCode, error in
      DispatchQueue.main.async {
        self?.active.removeValue(forKey: id)
        if let payload = payload {
          result(payload)
        } else {
          result(
            FlutterError(
              code: errorCode ?? "failed",
              message: error ?? "PDF export failed",
              details: nil
            )
          )
        }
      }
    }
    active[id] = job
    job.start()
  }
}

private final class PdfExportJob: NSObject, WKNavigationDelegate {
  private let url: URL
  private let outputPath: String
  private let title: String
  private let onProgress: ([String: Any]) -> Void
  private let completion: ([String: Any]?, String?, String?) -> Void
  private var webView: WKWebView?
  private var lastProgressKey: String?
  private var finished = false

  init(
    url: URL,
    outputPath: String,
    title: String,
    onProgress: @escaping ([String: Any]) -> Void,
    completion: @escaping ([String: Any]?, String?, String?) -> Void
  ) {
    self.url = url
    self.outputPath = outputPath
    self.title = title
    self.onProgress = onProgress
    self.completion = completion
    super.init()
  }

  func start() {
    let configuration = WKWebViewConfiguration()
    configuration.websiteDataStore = .nonPersistent()
    configuration.preferences.javaScriptCanOpenWindowsAutomatically = false
    let rootView = Self.keyWindowRootView()
    let frame = rootView?.bounds ?? CGRect(x: 0, y: 0, width: 794, height: 1123)
    let web = WKWebView(frame: frame, configuration: configuration)
    web.navigationDelegate = self
    web.backgroundColor = .white
    web.isOpaque = true
    web.isHidden = true
    rootView?.addSubview(web)
    webView = web
    web.load(URLRequest(url: url))
  }

  private static func keyWindowRootView() -> UIView? {
    let scenes = UIApplication.shared.connectedScenes.compactMap {
      $0 as? UIWindowScene
    }
    let windows = scenes.flatMap { $0.windows }
    let window = windows.first(where: { $0.isKeyWindow }) ?? windows.first
    return window?.rootViewController?.view
  }

  func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
    schedulePoll()
  }

  func webView(
    _ webView: WKWebView,
    didFail navigation: WKNavigation!,
    withError error: Error
  ) {
    finish(nil, "Failed to load print document: \(error.localizedDescription)")
  }

  func webView(
    _ webView: WKWebView,
    didFailProvisionalNavigation navigation: WKNavigation!,
    withError error: Error
  ) {
    finish(nil, "Failed to load print document: \(error.localizedDescription)")
  }

  private func schedulePoll() {
    guard !finished else { return }
    DispatchQueue.main.asyncAfter(deadline: .now() + 0.18) { [weak self] in
      self?.poll()
    }
  }

  private func poll() {
    guard !finished, let web = webView else { return }
    let script =
      "(function(){try{" +
      "if(window.__pullreadPdfError){return 'ERR:'+window.__pullreadPdfError;}" +
      "var p=window.__pullreadPdfProgress||{};" +
      "var state=window.__pullreadPdfReady===true?'OK':'WAIT';" +
      "return state+'|'+(p.stage||'')+'|'+(p.done||0)+'|'+(p.total||0);" +
      "}catch(e){return 'ERR:'+e;}})()"
    web.evaluateJavaScript(script) { [weak self] value, error in
      DispatchQueue.main.async {
        guard let self = self, !self.finished else { return }
        if error != nil {
          self.schedulePoll()
          return
        }
        let text = (value as? String) ?? ""
        if text.hasPrefix("ERR:") {
          self.finish(nil, "Print page failed: \(text.dropFirst(4))")
          return
        }
        let parts = text.split(separator: "|", omittingEmptySubsequences: false)
        let state = parts.count > 0 ? String(parts[0]) : ""
        let stage = parts.count > 1 ? String(parts[1]) : ""
        let done = parts.count > 2 ? Int(parts[2]) ?? 0 : 0
        let total = parts.count > 3 ? Int(parts[3]) ?? 0 : 0
        if !stage.isEmpty || total > 0 {
          self.reportProgress(stage: stage, done: done, total: total)
        }
        if state == "OK" {
          self.reportProgress(stage: "print", done: 0, total: 0)
          DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) { [weak self] in
            self?.printToPDF()
          }
        } else {
          self.schedulePoll()
        }
      }
    }
  }

  private func reportProgress(stage: String, done: Int, total: Int) {
    let key = "\(stage)|\(done)|\(total)"
    if key == lastProgressKey { return }
    lastProgressKey = key
    onProgress(["stage": stage, "done": done, "total": total])
  }

  func cancel() {
    finish(nil, "PDF export was cancelled", code: "cancelled")
  }

  private func printToPDF() {
    guard !finished, let web = webView else { return }
    reportProgress(stage: "print", done: 0, total: 0)
    let pageWidth: CGFloat = 595.28
    let pageHeight: CGFloat = 841.89
    let paperRect = CGRect(x: 0, y: 0, width: pageWidth, height: pageHeight)
    let printableRect = paperRect.inset(
      by: UIEdgeInsets(top: 39.69, left: 36.85, bottom: 39.69, right: 36.85)
    )
    let renderer = UIPrintPageRenderer()
    renderer.setValue(NSValue(cgRect: paperRect), forKey: "paperRect")
    renderer.setValue(
      NSValue(cgRect: printableRect),
      forKey: "printableRect"
    )
    let formatter = web.viewPrintFormatter()
    renderer.addPrintFormatter(formatter, startingAtPageAt: 0)

    let data = NSMutableData()
    let metadata: [String: Any] = [kCGPDFContextTitle as String: title]
    UIGraphicsBeginPDFContextToData(data, paperRect, metadata)
    let initialPages = max(renderer.numberOfPages, 1)
    renderer.prepare(forDrawingPages: NSRange(location: 0, length: initialPages))
    let pageCount = max(renderer.numberOfPages, 1)
    for page in 0..<pageCount {
      UIGraphicsBeginPDFPage()
      renderer.drawPage(at: page, in: UIGraphicsGetPDFContextBounds())
    }
    UIGraphicsEndPDFContext()

    do {
      let fileURL = URL(fileURLWithPath: outputPath)
      try FileManager.default.createDirectory(
        at: fileURL.deletingLastPathComponent(),
        withIntermediateDirectories: true
      )
      try data.write(to: fileURL, options: .atomic)
      finish(["ok": true, "bytes": data.length, "pages": pageCount], nil)
    } catch {
      finish(nil, "Could not write PDF: \(error.localizedDescription)")
    }
  }

  private func finish(
    _ payload: [String: Any]?,
    _ error: String?,
    code: String = "failed"
  ) {
    guard !finished else { return }
    finished = true
    lastProgressKey = nil
    webView?.stopLoading()
    webView?.navigationDelegate = nil
    webView?.removeFromSuperview()
    webView = nil
    completion(payload, payload == nil ? code : nil, error)
  }
}

/// Native read-aloud using AVSpeechSynthesizer. Configures a playback audio
/// session so narration continues with the screen locked or the app in the
/// background (UIBackgroundModes includes audio). Dart owns text extraction
/// and position persistence; this handler owns the utterance queue.
final class ReadAloudHandler: NSObject, AVSpeechSynthesizerDelegate {
  static let shared = ReadAloudHandler()
  private var channel: FlutterMethodChannel?
  private let synthesizer = AVSpeechSynthesizer()
  private var segments: [String] = []
  private var index = 0
  private var rate: Float = 1.0
  private var language = "en-US"
  private var active = false
  private var paused = false
  private var restartAfterCancel = false
  private var currentUtterance: AVSpeechUtterance?

  private override init() {
    super.init()
    synthesizer.delegate = self
  }

  func register(with messenger: FlutterBinaryMessenger) {
    let channel = FlutterMethodChannel(
      name: "pullread/tts",
      binaryMessenger: messenger
    )
    self.channel = channel
    channel.setMethodCallHandler { [weak self] call, result in
      self?.handle(call, result: result)
    }
  }

  private func handle(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
    let args = call.arguments as? [String: Any] ?? [:]
    switch call.method {
    case "start":
      let raw = args["segments"] as? [String] ?? []
      let cleaned = raw.filter {
        !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
      }
      guard !cleaned.isEmpty else {
        result(
          FlutterError(
            code: "bad_args",
            message: "segments must not be empty",
            details: nil
          )
        )
        return
      }
      let startIndex = args["startIndex"] as? Int ?? 0
      let nextRate = Float((args["rate"] as? NSNumber)?.doubleValue ?? 1.0)
      let nextLanguage = args["language"] as? String ?? "en-US"
      stopInternal(notify: false)
      segments = cleaned
      index = max(0, min(startIndex, cleaned.count - 1))
      rate = max(0.5, min(2.0, nextRate))
      language = nextLanguage.isEmpty ? "en-US" : nextLanguage
      active = true
      paused = false
      configureSession()
      send("onState", ["state": "playing"])
      speakCurrent()
      result(true)
    case "pause":
      if active && !paused {
        paused = true
        if synthesizer.isSpeaking {
          _ = synthesizer.pauseSpeaking(at: .immediate)
        }
        send("onState", ["state": "paused"])
      }
      result(true)
    case "resume":
      if active && paused {
        paused = false
        if synthesizer.isPaused {
          _ = synthesizer.continueSpeaking()
        } else {
          speakCurrent()
        }
        send("onState", ["state": "playing"])
      }
      result(true)
    case "stop":
      stopInternal(notify: true)
      result(true)
    case "setRate":
      let nextRate = Float((args["rate"] as? NSNumber)?.doubleValue ?? 1.0)
      let clamped = max(0.5, min(2.0, nextRate))
      if clamped != rate {
        rate = clamped
        if active && !paused && synthesizer.isSpeaking {
          restartAfterCancel = true
          _ = synthesizer.stopSpeaking(at: .immediate)
        }
      }
      result(true)
    default:
      result(FlutterMethodNotImplemented)
    }
  }

  private func configureSession() {
    let session = AVAudioSession.sharedInstance()
    try? session.setCategory(.playback, mode: .spokenAudio, options: [.duckOthers])
    try? session.setActive(true)
  }

  private func deactivateSession() {
    try? AVAudioSession.sharedInstance().setActive(
      false,
      options: .notifyOthersOnDeactivation
    )
  }

  private func speakCurrent() {
    guard active, index >= 0, index < segments.count else {
      complete()
      return
    }
    let utterance = AVSpeechUtterance(string: segments[index])
    if let voice = AVSpeechSynthesisVoice(language: language) {
      utterance.voice = voice
    }
    let scaled = AVSpeechUtteranceDefaultSpeechRate * max(0.5, min(2.0, rate))
    utterance.rate = min(
      AVSpeechUtteranceMaximumSpeechRate,
      max(AVSpeechUtteranceMinimumSpeechRate, scaled)
    )
    utterance.postUtteranceDelay = 0
    currentUtterance = utterance
    synthesizer.speak(utterance)
  }

  private func complete() {
    currentUtterance = nil
    active = false
    paused = false
    restartAfterCancel = false
    deactivateSession()
    segments = []
    index = 0
    send("onState", ["state": "completed"])
  }

  private func stopInternal(notify: Bool) {
    let wasActive = active
    restartAfterCancel = false
    active = false
    paused = false
    currentUtterance = nil
    if synthesizer.isSpeaking || synthesizer.isPaused {
      _ = synthesizer.stopSpeaking(at: .immediate)
    }
    deactivateSession()
    segments = []
    index = 0
    if notify && wasActive {
      send("onState", ["state": "stopped"])
    }
  }

  private func send(_ method: String, _ args: [String: Any]) {
    let channel = self.channel
    DispatchQueue.main.async {
      channel?.invokeMethod(method, arguments: args)
    }
  }

  func speechSynthesizer(
    _ synthesizer: AVSpeechSynthesizer,
    didStart utterance: AVSpeechUtterance
  ) {
    guard active, utterance === currentUtterance else { return }
    send("onProgress", ["index": index])
    send("onState", ["state": "playing"])
  }

  func speechSynthesizer(
    _ synthesizer: AVSpeechSynthesizer,
    didFinish utterance: AVSpeechUtterance
  ) {
    guard active, utterance === currentUtterance else { return }
    currentUtterance = nil
    if index + 1 < segments.count {
      index += 1
      speakCurrent()
    } else {
      complete()
    }
  }

  func speechSynthesizer(
    _ synthesizer: AVSpeechSynthesizer,
    didCancel utterance: AVSpeechUtterance
  ) {
    guard utterance === currentUtterance else { return }
    currentUtterance = nil
    if restartAfterCancel {
      restartAfterCancel = false
      if active && !paused {
        speakCurrent()
      }
      return
    }
    if active {
      active = false
      paused = false
      deactivateSession()
      segments = []
      index = 0
      send("onState", ["state": "stopped"])
    }
  }
}
