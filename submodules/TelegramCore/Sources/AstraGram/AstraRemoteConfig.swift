import Foundation
import SwiftSignalKit

/// Remote settings: small changes that reach every user without a new build (a sideloaded app can only change its
/// code through AltStore). A JSON file next to the AltStore source, edited with `astragram/ci/remote_config.py`:
///
///     {
///       "version": 1,
///       "off": { "newsTabOptIn": {}, "bulkSave": { "maxBuild": 103847 } },
///       "texts": { "lostMedia.title": { "ru": "…", "en": "…" } },
///       "notice": { "id": "2026-12-16-a", "ru": "…", "en": "…", "maxBuild": 103847 }
///     }
///
/// - `off` turns features off, optionally only for a range of builds (`minBuild`, `maxBuild`, both inclusive). It can
///   only switch a feature OFF, and only the features in `switchableSettings` or `switchableFeatures`: nothing that
///   protects the user (ghost mode, hidden chats, locks, deleted messages) can be changed from outside.
/// - `texts` replaces texts the app looks up with `text(_:russian:fallback:)`.
/// - `notice` is shown once per `id` (by the app side, `AstraUpdateChecker`).
///
/// The app reads the last copy it downloaded at launch, so a change applies from the next launch (or right away for
/// texts and notices). Downloading sends nothing but a plain GET to GitHub, like the update check.
public enum AstraRemoteConfig {
    public static var url: String {
        return "https://github.com/dedsec-reth0/astragram/releases/download/sidestore-source/remote-config.json"
    }

    /// AstraGramSettings flags the config may force to false. Only conveniences: if one breaks, users lose a feature,
    /// never privacy.
    static let switchableSettings: Set<String> = [
        "newsTabOptIn", "galleryVideoNoteButton", "quietMentionsAndPins", "backgroundNotifications", "keepAliveInBackground",
        "liquidGlassBeta", "musicCapsule", "foldersAtBottom", "onDeviceTranscription", "showObservedActivity",
        "inlineCalculator", "springPresses", "wideMessages", "channelBadge", "showAstraGiftRibbon", "showAppStoreRestricted"
    ]

    /// Features without a settings flag, checked with `isOff(_:)`.
    public static let switchableFeatures: Set<String> = ["bulkSave", "slangTranslation", "paidPreview"]

    public struct Notice: Equatable {
        public let id: String
        public let title: String?
        public let text: String
        public let url: String?
    }

    private struct Range {
        let minBuild: Int?
        let maxBuild: Int?

        init(_ object: Any?) {
            let dictionary = object as? [String: Any]
            self.minBuild = dictionary?["minBuild"] as? Int
            self.maxBuild = dictionary?["maxBuild"] as? Int
        }

        func contains(_ build: Int) -> Bool {
            if let minBuild = self.minBuild, build < minBuild {
                return false
            }
            if let maxBuild = self.maxBuild, build > maxBuild {
                return false
            }
            return true
        }
    }

    private struct Config {
        var off: Set<String> = []
        var texts: [String: [String: String]] = [:]
        var notice: [String: Any]?
    }

    private static let cacheKey = "astragram.remoteConfig.data"
    private static let lastFetchKey = "astragram.remoteConfig.lastFetch"

    static var currentBuild: Int {
        return Int(Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? "") ?? 0
    }

    private static let state = Atomic<Config>(value: AstraRemoteConfig.parse(AstraRemoteConfig.cachedData()))
    private static let changesPipe = ValuePipe<Void>()

    /// Fires on the queue of the download whenever a new config was applied.
    public static var changes: Signal<Void, NoError> {
        return AstraRemoteConfig.changesPipe.signal()
    }

    private static func cachedData() -> Data? {
        #if DEBUG
        // Tests on the simulator: `--remote-config-file <path>` reads a local file instead of the published one.
        let arguments = ProcessInfo.processInfo.arguments
        if let index = arguments.firstIndex(of: "--remote-config-file"), index + 1 < arguments.count {
            return FileManager.default.contents(atPath: arguments[index + 1])
        }
        #endif
        return UserDefaults.standard.data(forKey: AstraRemoteConfig.cacheKey)
    }

    /// A local test file (`--remote-config-file`, debug builds only) is in use.
    public static var isLocalOverride: Bool {
        #if DEBUG
        return ProcessInfo.processInfo.arguments.contains("--remote-config-file")
        #else
        return false
        #endif
    }

    private static func parse(_ data: Data?) -> Config {
        guard let data, let object = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else {
            return Config()
        }
        var config = Config()
        let build = AstraRemoteConfig.currentBuild
        for (key, value) in object["off"] as? [String: Any] ?? [:] {
            guard AstraRemoteConfig.switchableSettings.contains(key) || AstraRemoteConfig.switchableFeatures.contains(key) else {
                continue
            }
            if Range(value).contains(build) {
                config.off.insert(key)
            }
        }
        for (key, value) in object["texts"] as? [String: Any] ?? [:] {
            if let translations = value as? [String: String] {
                config.texts[key] = translations
            }
        }
        if let notice = object["notice"] as? [String: Any], Range(notice).contains(build) {
            config.notice = notice
        }
        return config
    }

    /// Whether a feature (`switchableFeatures`, or the settings flag of that name in `switchableSettings`) is turned off
    /// remotely.
    public static func isOff(_ feature: String) -> Bool {
        return AstraRemoteConfig.state.with { $0.off.contains(feature) }
    }

    /// The settings flags turned off remotely (applied by AstraGramSettings.current).
    static var offSettings: Set<String> {
        return AstraRemoteConfig.state.with { $0.off.intersection(AstraRemoteConfig.switchableSettings) }
    }

    /// A text replaced remotely, else `fallback`.
    public static func text(_ key: String, russian: Bool, fallback: String) -> String {
        let translations = AstraRemoteConfig.state.with { $0.texts[key] }
        let value = translations?[russian ? "ru" : "en"] ?? translations?["en"]
        if let value, !value.isEmpty {
            return value
        }
        return fallback
    }

    /// The notice for this build, if there is one.
    public static func notice(russian: Bool) -> Notice? {
        guard let object = AstraRemoteConfig.state.with({ $0.notice }), let id = object["id"] as? String, !id.isEmpty else {
            return nil
        }
        // The word of a closing for versions without its screen (ci/closed_notice.py); here AstraGate shows it.
        if id.hasPrefix("closed-") {
            return nil
        }
        let text = (russian ? object["ru"] as? String : nil) ?? object["en"] as? String ?? object["ru"] as? String ?? ""
        guard !text.isEmpty else {
            return nil
        }
        let title = (russian ? object["title_ru"] as? String : nil) ?? object["title_en"] as? String
        return Notice(id: id, title: title, text: text, url: object["url"] as? String)
    }

    /// Downloads the config at most once an hour. `completion` runs on the main queue after a new config was applied.
    public static func refresh(force: Bool = false, completion: @escaping () -> Void = {}) {
        guard !AstraRemoteConfig.isLocalOverride, !AstraStudio.isOffline, let url = URL(string: AstraRemoteConfig.url) else {
            return
        }
        let now = Date().timeIntervalSince1970
        if !force && now - UserDefaults.standard.double(forKey: AstraRemoteConfig.lastFetchKey) < 60.0 * 60.0 {
            return
        }
        var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 20.0)
        request.httpShouldHandleCookies = false
        URLSession.shared.dataTask(with: request, completionHandler: { data, response, _ in
            let status = (response as? HTTPURLResponse)?.statusCode ?? 0
            // No file yet (404) means no remote changes; a failed download keeps the copy we have.
            let newData: Data?
            if status == 200, let data, (try? JSONSerialization.jsonObject(with: data)) is [String: Any] {
                newData = data
            } else if status == 404 {
                newData = nil
            } else {
                return
            }
            UserDefaults.standard.set(now, forKey: AstraRemoteConfig.lastFetchKey)
            if newData == UserDefaults.standard.data(forKey: AstraRemoteConfig.cacheKey) {
                return
            }
            if let newData {
                UserDefaults.standard.set(newData, forKey: AstraRemoteConfig.cacheKey)
            } else {
                UserDefaults.standard.removeObject(forKey: AstraRemoteConfig.cacheKey)
            }
            let _ = AstraRemoteConfig.state.swap(AstraRemoteConfig.parse(newData))
            AstraRemoteConfig.changesPipe.putNext(Void())
            DispatchQueue.main.async {
                completion()
            }
        }).resume()
    }

    /// `values` with the remotely turned-off flags set to false.
    static func apply(to values: AstraGramSettingsValues) -> AstraGramSettingsValues {
        let off = AstraRemoteConfig.offSettings
        guard !off.isEmpty,
              let data = try? JSONEncoder().encode(values),
              var object = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else {
            return values
        }
        var changed = false
        for key in off {
            if let current = object[key] as? Bool, current {
                object[key] = false
                changed = true
            }
        }
        guard changed, let patched = try? JSONSerialization.data(withJSONObject: object),
              var result = try? JSONDecoder().decode(AstraGramSettingsValues.self, from: patched) else {
            return values
        }
        // Not part of the JSON round trip in every build: keep the key itself.
        result.aiApiKey = values.aiApiKey
        return result
    }
}
