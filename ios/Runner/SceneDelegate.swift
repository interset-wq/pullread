import Flutter
import UIKit

class SceneDelegate: FlutterSceneDelegate {
  override func scene(
    _ scene: UIScene,
    willConnectTo session: UISceneSession,
    options connectionOptions: UIScene.ConnectionOptions
  ) {
    LooseFileInbox.shared.handle(
      urls: connectionOptions.urlContexts.map { $0.url }
    )
    if let shortcut = connectionOptions.shortcutItem {
      NativeIntegrationBridge.shared.handleShortcut(type: shortcut.type)
    }
    super.scene(scene, willConnectTo: session, options: connectionOptions)
  }

  override func windowScene(
    _ windowScene: UIWindowScene,
    performActionFor shortcutItem: UIApplicationShortcutItem,
    completionHandler: @escaping (Bool) -> Void
  ) {
    NativeIntegrationBridge.shared.handleShortcut(type: shortcutItem.type)
    completionHandler(true)
  }

  override func scene(
    _ scene: UIScene,
    openURLContexts URLContexts: Set<UIOpenURLContext>
  ) {
    LooseFileInbox.shared.handle(urls: URLContexts.map { $0.url })
    super.scene(scene, openURLContexts: URLContexts)
  }
}
