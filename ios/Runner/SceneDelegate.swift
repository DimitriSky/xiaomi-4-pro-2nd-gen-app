import Flutter
import UIKit

class SceneDelegate: FlutterSceneDelegate {
  override func scene(_ scene: UIScene, openURLContexts URLContexts: Set<UIOpenURLContext>) {
    for context in URLContexts {
      let url = context.url
      if url.scheme == "scooterkey" && url.host == "oauth" {
        AppDelegate.oauthChannel?.invokeMethod("onCallback", arguments: url.absoluteString)
        return
      }
    }
    super.scene(scene, openURLContexts: URLContexts)
  }
}
