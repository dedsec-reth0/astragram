import Foundation
import UIKit
import UserNotifications

/// AltStore and SideStore sign AstraGram with the user's Apple ID. With a free Apple ID the signature lasts 7 days, and
/// once it runs out iOS simply refuses to open the app, with no word about why. AstraGram reads the expiry date from its
/// own provisioning profile, warns two days ahead with an alert, and leaves local notifications for the last day, so the
/// user refreshes the app in AltStore in time.
public enum AstraSignatureExpiry {
    /// How long before the expiry the alert starts to show.
    static let warningInterval: TimeInterval = 2.0 * 24.0 * 60.0 * 60.0
    /// The alert shows at most this often.
    static let alertInterval: TimeInterval = 12.0 * 60.0 * 60.0

    private static let lastAlertKey = "astragram.signature.lastAlert"
    private static let notificationIds = ["astragram.signature.expiry.24h", "astragram.signature.expiry.3h"]

    private static var isRussian: Bool {
        let language = Locale.preferredLanguages.first?.lowercased() ?? ""
        return language.hasPrefix("ru") || language.hasPrefix("uk") || language.hasPrefix("be")
    }

    private static func t(_ ru: String, _ en: String) -> String {
        return AstraSignatureExpiry.isRussian ? ru : en
    }

    /// The expiry date in a provisioning profile's bytes. A profile is a signed CMS envelope with the plist inside in
    /// plain text, so the plist is cut out without decoding the signature.
    static func expirationDate(profileData data: Data) -> Date? {
        guard let start = data.range(of: Data("<?xml".utf8)), let end = data.range(of: Data("</plist>".utf8), in: start.lowerBound ..< data.endIndex) else {
            return nil
        }
        let plistData = data.subdata(in: start.lowerBound ..< end.upperBound)
        guard let plist = (try? PropertyListSerialization.propertyList(from: plistData, format: nil)) as? [String: Any] else {
            return nil
        }
        return plist["ExpirationDate"] as? Date
    }

    /// The expiry date of the running app's signature, or nil when there is no profile (the simulator, App Store
    /// builds) or it cannot be read.
    public static let expirationDate: Date? = {
        guard let url = Bundle.main.url(forResource: "embedded", withExtension: "mobileprovision"), let data = try? Data(contentsOf: url) else {
            return nil
        }
        return AstraSignatureExpiry.expirationDate(profileData: data)
    }()

    public static func formatted(_ date: Date, russian: Bool? = nil) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: (russian ?? AstraSignatureExpiry.isRussian) ? "ru_RU" : "en_US")
        formatter.setLocalizedDateFormatFromTemplate("EEEEdMMMMHHmm")
        return formatter.string(from: date)
    }

    /// The line for the About page: when the signature runs out.
    public static var statusText: String? {
        guard let date = AstraSignatureExpiry.expirationDate else {
            return nil
        }
        return AstraSignatureExpiry.t(
            "Подпись приложения действует до: \(AstraSignatureExpiry.formatted(date)). Обновите AstraGram в AltStore или SideStore до этого времени, иначе приложение перестанет открываться.",
            "The app's signature is valid until \(AstraSignatureExpiry.formatted(date)). Refresh AstraGram in AltStore or SideStore before then, or it will stop opening."
        )
    }

    /// Called at launch and every time the app becomes active.
    public static func check(window: UIWindow?) {
        guard let expiry = AstraSignatureExpiry.expirationDate else {
            return
        }
        AstraSignatureExpiry.scheduleNotifications(expiry: expiry)

        let now = Date()
        let remaining = expiry.timeIntervalSince(now)
        guard remaining > 0.0, remaining < AstraSignatureExpiry.warningInterval else {
            return
        }
        let lastAlert = UserDefaults.standard.double(forKey: AstraSignatureExpiry.lastAlertKey)
        if now.timeIntervalSince1970 - lastAlert < AstraSignatureExpiry.alertInterval {
            return
        }
        guard let controller = AstraSignatureExpiry.topViewController(window), !(controller is UIAlertController) else {
            return
        }
        UserDefaults.standard.set(now.timeIntervalSince1970, forKey: AstraSignatureExpiry.lastAlertKey)

        let alert = UIAlertController(
            title: AstraSignatureExpiry.t("Подпись AstraGram скоро истечёт", "AstraGram's signature expires soon"),
            message: AstraSignatureExpiry.t(
                "Подпись действует до: \(AstraSignatureExpiry.formatted(expiry)). После этого iPhone перестанет открывать AstraGram. Откройте AltStore или SideStore и нажмите «Обновить» (Refresh): данные и вход сохранятся.",
                "The signature is valid until \(AstraSignatureExpiry.formatted(expiry)). After that your iPhone will stop opening AstraGram. Open AltStore or SideStore and tap Refresh: your data and login are kept."
            ),
            preferredStyle: .alert
        )
        alert.addAction(UIAlertAction(title: AstraSignatureExpiry.t("Продлить подпись", "Refresh signature"), style: .default, handler: { _ in
            AstraSignatureExpiry.openSigningApp()
        }))
        alert.addAction(UIAlertAction(title: AstraSignatureExpiry.t("Позже", "Later"), style: .cancel))
        controller.present(alert, animated: true)
    }

    /// Opens AltStore, else SideStore. Only an installed app answers its scheme.
    public static func openSigningApp(russian: Bool? = nil) {
        let urls = ["altstore://", "sidestore://"].compactMap(URL.init(string:))
        func open(_ index: Int) {
            guard index < urls.count else {
                if let url = URL(string: AstraLinks.installPage(russian: russian ?? AstraSignatureExpiry.isRussian)) {
                    UIApplication.shared.open(url)
                }
                return
            }
            UIApplication.shared.open(urls[index], options: [:], completionHandler: { success in
                if !success {
                    open(index + 1)
                }
            })
        }
        open(0)
    }

    /// Local notifications 24 and 3 hours before the expiry. They are replaced on every call, so after a refresh the
    /// new date takes over. Nothing is asked: they are only added when notifications are already allowed.
    private static func scheduleNotifications(expiry: Date) {
        let center = UNUserNotificationCenter.current()
        center.getNotificationSettings(completionHandler: { settings in
            center.removePendingNotificationRequests(withIdentifiers: AstraSignatureExpiry.notificationIds)
            guard settings.authorizationStatus == .authorized || settings.authorizationStatus == .provisional else {
                return
            }
            let offsets: [TimeInterval] = [24.0 * 60.0 * 60.0, 3.0 * 60.0 * 60.0]
            for (id, offset) in zip(AstraSignatureExpiry.notificationIds, offsets) {
                let fireDate = expiry.addingTimeInterval(-offset)
                let interval = fireDate.timeIntervalSinceNow
                if interval < 60.0 {
                    continue
                }
                let content = UNMutableNotificationContent()
                content.title = AstraSignatureExpiry.t("Обновите AstraGram в AltStore", "Refresh AstraGram in AltStore")
                content.body = AstraSignatureExpiry.t(
                    "Подпись истекает \(AstraSignatureExpiry.formatted(expiry)). После этого приложение не откроется, пока вы не обновите его в AltStore или SideStore.",
                    "The signature expires \(AstraSignatureExpiry.formatted(expiry)). After that the app will not open until you refresh it in AltStore or SideStore."
                )
                content.sound = .default
                let trigger = UNTimeIntervalNotificationTrigger(timeInterval: interval, repeats: false)
                center.add(UNNotificationRequest(identifier: id, content: content, trigger: trigger))
            }
        })
    }

    private static func topViewController(_ window: UIWindow?) -> UIViewController? {
        var controller = window?.rootViewController
        while let presented = controller?.presentedViewController {
            controller = presented
        }
        return controller
    }
}
