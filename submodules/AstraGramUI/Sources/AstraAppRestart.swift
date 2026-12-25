import Foundation
import UIKit
import UserNotifications

/// AstraGram: "Restart AstraGram". iOS has no way for an app to relaunch itself, so the app leaves a local notification
/// that opens it again when tapped, goes to the Home Screen and exits.
public enum AstraAppRestart {
    /// With notifications off nothing would come to open the app again: `confirmWithoutNotification` then says so on the
    /// main queue, and closes the app with the action it gets only if the user agrees.
    public static func perform(title: String, text: String, confirmWithoutNotification: @escaping (@escaping () -> Void) -> Void) {
        UNUserNotificationCenter.current().getNotificationSettings(completionHandler: { settings in
            let isAllowed: Bool
            switch settings.authorizationStatus {
            case .denied, .notDetermined:
                isAllowed = false
            default:
                isAllowed = true
            }
            DispatchQueue.main.async {
                if isAllowed {
                    AstraAppRestart.close(title: title, text: text)
                } else {
                    confirmWithoutNotification({
                        AstraAppRestart.close(title: title, text: text)
                    })
                }
            }
        })
    }

    private static func close(title: String, text: String) {
        UserDefaults.standard.synchronize()

        let content = UNMutableNotificationContent()
        content.title = title
        content.body = text
        let request = UNNotificationRequest(identifier: "astragram.restart", content: content, trigger: UNTimeIntervalNotificationTrigger(timeInterval: 1.5, repeats: false))
        UNUserNotificationCenter.current().add(request, withCompletionHandler: { _ in
            DispatchQueue.main.async {
                // Leaves to the Home Screen with the usual animation instead of vanishing like a crash.
                let suspend = NSSelectorFromString("suspend")
                if UIApplication.shared.responds(to: suspend) {
                    let _ = UIApplication.shared.perform(suspend)
                }
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.7, execute: {
                    exit(0)
                })
            }
        })
    }
}
