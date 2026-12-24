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
    super.scene(scene, willConnectTo: session, options: connectionOptions)
  }

  override func scene(
    _ scene: UIScene,
    openURLContexts URLContexts: Set<UIOpenURLContext>
  ) {
    LooseFileInbox.shared.handle(urls: URLContexts.map { $0.url })
    super.scene(scene, openURLContexts: URLContexts)
  }
}
