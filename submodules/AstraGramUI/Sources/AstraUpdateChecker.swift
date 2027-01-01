import Foundation
import UIKit
import TelegramCore

/// Online updates. A sideloaded app cannot replace itself: SideStore installs the update (it re-signs the IPA).
/// AstraGram checks the latest GitHub release and offers to open it in SideStore; SideStore can also follow the source
/// that CI publishes (astragram/ci/publish_release.py) and show updates on its own.
public enum AstraUpdateChecker {
    public static let repository = "dedsec-reth0/astragram"

    public static var sourceUrl: String {
        return "https://github.com/\(AstraUpdateChecker.repository)/releases/download/sidestore-source/source.json"
    }

    private static let lastCheckKey = "astragram.update.lastCheck"
    private static let skippedBuildKey = "astragram.update.skippedBuild"

    private struct Release {
        let version: String
        let build: Int
        let ipaUrl: String
        let pageUrl: String
        let notes: String
    }

    private static var isRussian: Bool {
        return AstraInterfaceLanguage.isRussian
    }

    private static func t(_ ru: String, _ en: String) -> String {
        return AstraUpdateChecker.isRussian ? ru : en
    }

    private static var currentBuild: Int {
        return Int(Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? "") ?? 0
    }

    /// The build under AstraGram's own bundle ID, which installs next to the official Telegram. The IPA is marked by
    /// astragram/ci/separate_ipa.py; a signer may change the ID itself.
    private static var hasSeparateId: Bool {
        return Bundle.main.infoDictionary?["AstraSeparateID"] as? Bool ?? false
    }

    /// AstraGram opened inside LiveContainer, which sets this variable for the apps it runs. AltStore must not be offered
    /// there: it would install a second, empty AstraGram next to the one with the data.
    private static var isInLiveContainer: Bool {
        return getenv("LC_HOME_PATH") != nil
    }

    private static func fetchLatest(completion: @escaping (Release?) -> Void) {
        guard let url = URL(string: "https://api.github.com/repos/\(AstraUpdateChecker.repository)/releases/latest") else {
            completion(nil)
            return
        }
        var request = URLRequest(url: url, timeoutInterval: 20.0)
        request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        URLSession.shared.dataTask(with: request, completionHandler: { data, _, _ in
            var release: Release?
            if let data = data, let object = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any], let tag = object["tag_name"] as? String {
                // Tags are v<version>-<build>.
                let parts = tag.dropFirst().split(separator: "-")
                if parts.count == 2, let build = Int(parts[1]) {
                    let assets = object["assets"] as? [[String: Any]] ?? []
                    // Releases carry a light .ipa (extensions stripped, installable with a free Apple ID) and a -full one
                    // that needs 7 App IDs; their order in the reply is not fixed, so the light one is picked by name, as
                    // publish_release.py does for the AltStore source. Older releases have only one .ipa.
                    let ipas = assets.compactMap { $0["browser_download_url"] as? String }.filter { $0.hasSuffix(".ipa") }
                    let ipaUrl = ipas.first(where: { !$0.hasSuffix("-full.ipa") }) ?? ipas.first
                    if AstraUpdateChecker.hasSeparateId {
                        // Uploaded by publish_release.py before the release itself, to a pre-release of its own.
                        let ipaUrl = "https://github.com/\(AstraUpdateChecker.repository)/releases/download/separate/AstraGram-\(parts[0])-\(build)-separate.ipa"
                        release = Release(version: String(parts[0]), build: build, ipaUrl: ipaUrl, pageUrl: object["html_url"] as? String ?? "", notes: object["body"] as? String ?? "")
                    } else if let ipaUrl = ipaUrl {
                        release = Release(version: String(parts[0]), build: build, ipaUrl: ipaUrl, pageUrl: object["html_url"] as? String ?? "", notes: object["body"] as? String ?? "")
                    }
                }
            }
            DispatchQueue.main.async {
                completion(release)
            }
        }).resume()
    }

    private static func topViewController(_ window: UIWindow?) -> UIViewController? {
        var controller = window?.rootViewController
        while let presented = controller?.presentedViewController {
            controller = presented
        }
        return controller
    }

    /// Checks at launch (at most twice a day) when "Check for updates" is on.
    public static func checkOnLaunch(window: UIWindow?) {
        guard AstraGramSettings.current.checkForUpdates, !AstraStudio.isOffline else {   // not over the promo studio's films
            return
        }
        let now = Date().timeIntervalSince1970
        let lastCheck = UserDefaults.standard.double(forKey: AstraUpdateChecker.lastCheckKey)
        if now - lastCheck < 12.0 * 60.0 * 60.0 {
            return
        }
        AstraUpdateChecker.fetchLatest(completion: { release in
            guard let release = release else {
                return
            }
            // Saved only after a check that worked: a launch while offline or rate-limited must not block the next
            // launches from checking for 12 hours.
            UserDefaults.standard.set(now, forKey: AstraUpdateChecker.lastCheckKey)
            guard release.build > AstraUpdateChecker.currentBuild, release.build != UserDefaults.standard.integer(forKey: AstraUpdateChecker.skippedBuildKey) else {
                return
            }
            if let controller = AstraUpdateChecker.topViewController(window) {
                AstraUpdateChecker.presentUpdate(release, from: controller, allowSkip: true)
            }
        })
    }

    /// "Update" under a message this version cannot show, and every other place of Telegram's that leads to its App Store
    /// page: AstraGram's own update, not the official Telegram.
    public static func openUpdate(window: UIWindow?) {
        guard let controller = AstraUpdateChecker.topViewController(window), !(controller is UIAlertController) else {
            return
        }
        AstraUpdateChecker.checkNow(from: controller)
    }

    /// "Check for Updates" in AstraGram settings. `completion` is called before the answer shows.
    public static func checkNow(from controller: UIViewController, completion: @escaping () -> Void = {}) {
        AstraUpdateChecker.fetchLatest(completion: { release in
            completion()
            if let release = release, release.build > AstraUpdateChecker.currentBuild {
                AstraUpdateChecker.presentUpdate(release, from: controller, allowSkip: false)
            } else {
                let text = release == nil ? AstraUpdateChecker.t("Не удалось проверить обновления. Проверьте подключение к интернету.", "Could not check for updates. Check your internet connection.") : AstraUpdateChecker.t("У вас последняя версия.", "You have the latest version.")
                let alert = UIAlertController(title: nil, message: text, preferredStyle: .alert)
                alert.addAction(UIAlertAction(title: "OK", style: .default))
                if AstraUpdateChecker.isInLiveContainer {
                    alert.addAction(UIAlertAction(title: AstraUpdateChecker.t("Скопировать адрес источника", "Copy Source Address"), style: .default, handler: { _ in
                        UIPasteboard.general.string = AstraUpdateChecker.sourceUrl
                    }))
                } else {
                    alert.addAction(UIAlertAction(title: AstraUpdateChecker.t("Добавить источник в AltStore", "Add Source to AltStore"), style: .default, handler: { _ in
                        AstraUpdateChecker.openSideStoreSource()
                    }))
                }
                alert.astraFollowTheme()
                controller.present(alert, animated: true)
            }
        })
    }

    private static func presentUpdate(_ release: Release, from controller: UIViewController, allowSkip: Bool) {
        // The version people see elsewhere: one step per build after 103783 (as in astragram/ci/publish_release.py).
        let version = (release.build > 103783 ? "1.0.\(release.build - 103783)" : "1.0.0") + " (Telegram \(release.version))"
        let inLiveContainer = AstraUpdateChecker.isInLiveContainer
        var message: String
        if inLiveContainer {
            // LiveContainer's own names of the tab and the buttons; in its question the app is listed by its folder.
            let folder = Bundle.main.bundleURL.lastPathComponent
            message = AstraUpdateChecker.t("Версия \(version). В LiveContainer откройте «Источники», нажмите «Установить» у AstraGram и выберите красную строку \(folder), а не «Установить как новый». Данные и вход сохранятся.", "Version \(version). In LiveContainer open Sources, tap Install next to AstraGram and choose the red line \(folder), not \"Install as new\". Your data and login are kept.")
        } else {
            message = AstraUpdateChecker.t("Версия \(version). Обновление устанавливает AltStore, данные и вход сохранятся.", "Version \(version). AltStore installs the update; your data and login are kept.")
        }
        let notes = release.notes.components(separatedBy: "\n").first?.trimmingCharacters(in: .whitespaces) ?? ""
        if !notes.isEmpty {
            message += "\n\n" + notes
        }
        let alert = UIAlertController(title: AstraUpdateChecker.t("Доступно обновление AstraGram", "AstraGram Update Available"), message: message, preferredStyle: .alert)
        if inLiveContainer {
            alert.addAction(UIAlertAction(title: AstraUpdateChecker.t("Открыть LiveContainer", "Open LiveContainer"), style: .default, handler: { _ in
                // The address is at hand if the source is not added yet. LiveContainer refuses install links while an
                // app runs in it, so this only leads to its own screen.
                UIPasteboard.general.string = AstraUpdateChecker.sourceUrl
                if let url = URL(string: "livecontainer://livecontainer-launch?bundle-name=ui") {
                    UIApplication.shared.open(url)
                }
            }))
        } else {
            alert.addAction(UIAlertAction(title: AstraUpdateChecker.t("Обновить в AltStore", "Update in AltStore"), style: .default, handler: { _ in
                AstraUpdateChecker.openSideStoreInstall(release)
            }))
        }
        if allowSkip {
            alert.addAction(UIAlertAction(title: AstraUpdateChecker.t("Пропустить эту версию", "Skip This Version"), style: .default, handler: { _ in
                UserDefaults.standard.set(release.build, forKey: AstraUpdateChecker.skippedBuildKey)
            }))
        }
        alert.addAction(UIAlertAction(title: AstraUpdateChecker.t("Позже", "Later"), style: .cancel))
        alert.astraFollowTheme()
        controller.present(alert, animated: true)
    }

    // MARK: Remote settings

    private static let seenNoticeKey = "astragram.remoteConfig.seenNotice"

    /// At launch: downloads the remote settings (at most once an hour) and shows their notice, once per notice id.
    public static func checkRemoteConfig(window: UIWindow?) {
        AstraUpdateChecker.showRemoteNoticeIfNeeded(window: window)
        AstraRemoteConfig.refresh(completion: {
            AstraUpdateChecker.showRemoteNoticeIfNeeded(window: window)
        })
    }

    private static func showRemoteNoticeIfNeeded(window: UIWindow?) {
        guard !AstraStudio.isOffline || AstraRemoteConfig.isLocalOverride, let notice = AstraRemoteConfig.notice(russian: AstraUpdateChecker.isRussian),
              UserDefaults.standard.string(forKey: AstraUpdateChecker.seenNoticeKey) != notice.id else {
            return
        }
        // Not over another alert (an update offer, "What's new"): the next launch shows it.
        guard let controller = AstraUpdateChecker.topViewController(window), !(controller is UIAlertController) else {
            return
        }
        UserDefaults.standard.set(notice.id, forKey: AstraUpdateChecker.seenNoticeKey)
        let alert = UIAlertController(title: notice.title ?? "AstraGram", message: notice.text, preferredStyle: .alert)
        if let link = notice.url, let url = URL(string: link), url.scheme == "https" || url.scheme == "tg" {
            alert.addAction(UIAlertAction(title: AstraUpdateChecker.t("Подробнее", "Learn More"), style: .default, handler: { _ in
                UIApplication.shared.open(url)
            }))
        }
        alert.addAction(UIAlertAction(title: "OK", style: .cancel))
        alert.astraFollowTheme()
        controller.present(alert, animated: true)
    }

    // MARK: What's new

    private static let lastSeenBuildKey = "astragram.whatsNew.lastSeenBuild"

    /// The release notes' list of changes: the lines before the first heading (the install instructions follow it).
    static func changes(fromReleaseBody body: String) -> String {
        var lines: [String] = []
        for line in body.components(separatedBy: "\n") {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            if trimmed.hasPrefix("#") {
                break
            }
            if !trimmed.isEmpty {
                lines.append(trimmed)
            }
        }
        return lines.prefix(12).joined(separator: "\n")
    }

    /// After an update, once: what changed in this build, from its GitHub release. A fresh install shows nothing.
    /// The build counts as seen only once its notes were shown (or found empty), so an offline first launch tries again.
    public static func showWhatsNewIfUpdated(window: UIWindow?) {
        let build = AstraUpdateChecker.currentBuild
        guard build > 0 else {
            return
        }
        let lastSeen = UserDefaults.standard.integer(forKey: AstraUpdateChecker.lastSeenBuildKey)
        if lastSeen == 0 {
            UserDefaults.standard.set(build, forKey: AstraUpdateChecker.lastSeenBuildKey)
            return
        }
        guard build > lastSeen else {
            return
        }
        // CFBundleShortVersionString is <version>.<build>, the release tag v<version>-<build>.
        var version = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? ""
        if version.hasSuffix(".\(build)") {
            version.removeLast(".\(build)".count)
        }
        guard let url = URL(string: "https://api.github.com/repos/\(AstraUpdateChecker.repository)/releases/tags/v\(version)-\(build)") else {
            return
        }
        var request = URLRequest(url: url, timeoutInterval: 20.0)
        request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        URLSession.shared.dataTask(with: request, completionHandler: { data, response, _ in
            let status = (response as? HTTPURLResponse)?.statusCode ?? 0
            var title: String?
            var changes = ""
            if let data = data, let object = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] {
                title = object["name"] as? String
                changes = AstraUpdateChecker.changes(fromReleaseBody: object["body"] as? String ?? "")
            }
            DispatchQueue.main.async {
                // A release that does not exist (a local build) is seen too; a network failure is not.
                if status == 404 || (status == 200 && changes.isEmpty) {
                    UserDefaults.standard.set(build, forKey: AstraUpdateChecker.lastSeenBuildKey)
                    return
                }
                guard status == 200, let controller = AstraUpdateChecker.topViewController(window), !(controller is UIAlertController) else {
                    return
                }
                UserDefaults.standard.set(build, forKey: AstraUpdateChecker.lastSeenBuildKey)
                let alert = UIAlertController(title: AstraUpdateChecker.t("Что нового", "What's New") + (title.map { "\n" + $0 } ?? ""), message: changes, preferredStyle: .alert)
                alert.addAction(UIAlertAction(title: AstraUpdateChecker.t("Канал новостей", "News Channel"), style: .default, handler: { _ in
                    if let url = URL(string: AstraLinks.newsChannel) {
                        UIApplication.shared.open(url)
                    }
                }))
                alert.addAction(UIAlertAction(title: "OK", style: .cancel))
                alert.astraFollowTheme()
                controller.present(alert, animated: true)
            }
        }).resume()
    }

    private static func encoded(_ value: String) -> String {
        return value.addingPercentEncoding(withAllowedCharacters: .alphanumerics) ?? value
    }

    /// Opens the first of `urls` that an installed app handles (AltStore, then SideStore), else calls `fallback`.
    private static func openFirst(_ urls: [URL], fallback: @escaping () -> Void) {
        guard let url = urls.first else {
            fallback()
            return
        }
        UIApplication.shared.open(url, options: [:], completionHandler: { success in
            if !success {
                AstraUpdateChecker.openFirst(Array(urls.dropFirst()), fallback: fallback)
            }
        })
    }

    private static func openSideStoreInstall(_ release: Release) {
        let ipaUrl = AstraUpdateChecker.encoded(release.ipaUrl)
        let urls = ["altstore://install?url=\(ipaUrl)", "sidestore://install?url=\(ipaUrl)"].compactMap(URL.init(string:))
        AstraUpdateChecker.openFirst(urls, fallback: {
            if let page = URL(string: release.pageUrl.isEmpty ? release.ipaUrl : release.pageUrl) {
                UIApplication.shared.open(page)
            }
        })
    }

    public static func openSideStoreSource() {
        let sourceUrl = AstraUpdateChecker.encoded(AstraUpdateChecker.sourceUrl)
        let urls = ["altstore://source?url=\(sourceUrl)", "sidestore://source?url=\(sourceUrl)"].compactMap(URL.init(string:))
        AstraUpdateChecker.openFirst(urls, fallback: {
            UIPasteboard.general.string = AstraUpdateChecker.sourceUrl
            let alert = UIAlertController(title: AstraUpdateChecker.t("Адрес источника скопирован", "Source Address Copied"), message: AstraUpdateChecker.t("AltStore или SideStore на этом iPhone не нашлись. Установите одно из них и добавьте источник по этому адресу.", "Neither AltStore nor SideStore was found on this iPhone. Install one of them and add the source with this address."), preferredStyle: .alert)
            alert.addAction(UIAlertAction(title: AstraUpdateChecker.t("Страница установки", "Installation Page"), style: .default, handler: { _ in
                if let url = URL(string: AstraLinks.installPage(russian: AstraUpdateChecker.isRussian)) {
                    UIApplication.shared.open(url)
                }
            }))
            alert.addAction(UIAlertAction(title: "OK", style: .cancel))
            alert.astraFollowTheme()
            astraTopViewController()?.present(alert, animated: true)
        })
    }
}
