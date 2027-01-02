import UIKit
import CoreList
import ProfileModel

// A bare app hosting `ProfilePageScrollerTests`: real controls (`UISwitch`, `UISlider`, `UIButton`) in a logic test (no
// app) leave UIKit a commit handler that traps when the process exits. Class names match `//Tests/Common:Main`'s
// `UIApplicationMain(…, @"Application", @"AppDelegate")`. CoreList and ProfileModel are imported so the host links
// them and the test bundle uses the host's copies.

private let linkCoreList: Any.Type = PhysicsScrollEngine.self
private let linkProfileModel: Any.Type = ProfileScrollVelocity.self

@objc(Application)
final class Application: UIApplication {
}

@objc(AppDelegate)
final class AppDelegate: UIResponder, UIApplicationDelegate {
}

@objc(SceneDelegate)
final class SceneDelegate: UIResponder, UIWindowSceneDelegate {
    var window: UIWindow?

    func scene(_ scene: UIScene, willConnectTo session: UISceneSession, options connectionOptions: UIScene.ConnectionOptions) {
        let window = UIWindow(windowScene: scene as! UIWindowScene)
        window.rootViewController = UIViewController()
        window.makeKeyAndVisible()
        self.window = window
    }
}
