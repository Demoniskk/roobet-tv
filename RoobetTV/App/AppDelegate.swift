import UIKit

@main
final class AppDelegate: UIResponder, UIApplicationDelegate {}

/// UIKit scene instead of a SwiftUI App, because the remote needs its own window class.
final class SceneDelegate: UIResponder, UIWindowSceneDelegate {
    var window: UIWindow?

    func scene(_ scene: UIScene, willConnectTo session: UISceneSession, options: UIScene.ConnectionOptions) {
        guard let scene = scene as? UIWindowScene else { return }
        let controller = BrowserViewController()
        let window = RemoteWindow(windowScene: scene)
        window.remote = controller.remote
        window.rootViewController = controller
        window.makeKeyAndVisible()
        self.window = window
    }

    func sceneWillResignActive(_ scene: UIScene) {
        (window?.rootViewController as? BrowserViewController)?.saveSession()
    }
}
