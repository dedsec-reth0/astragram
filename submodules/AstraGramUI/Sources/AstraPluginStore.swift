import Foundation
import SwiftSignalKit
import TelegramCore

/// The plugin store's catalogue: every plugin in it was checked by `astragram/ci/plugin_store.js` and read by a person.
///
/// It is one JSON file with the plugins' code inside, next to the AltStore source; the app carries the copy of its build.
/// Downloading sends nothing but a plain GET to GitHub, and never which plugin is wanted. The app does not take the file's
/// word: a plugin whose hash, header or permissions do not match its entry is left out (`isValid`).
///
/// `revoked` names (by the hash of its code) a plugin that turned out to be bad: it stops running wherever it is installed
/// once the app has the new catalogue. A catalogue older than the one the app has is refused, so it cannot come back.
public enum AstraPluginStore {
    static let url = "https://github.com/dedsec-reth0/astragram/releases/download/sidestore-source/plugins.json"

    public struct Localized: Codable, Equatable {
        public let ru: String
        public let en: String

        public func text(russian: Bool) -> String {
            return russian ? self.ru : self.en
        }
    }

    public struct Lines: Codable, Equatable {
        public let ru: [String]
        public let en: [String]
    }

    public struct Category: Codable, Equatable {
        public let id: String
        public let ru: String
        public let en: String
    }

    public struct Item: Codable, Equatable {
        public let id: String
        public let version: String
        public let author: String
        public let category: String
        public let permissions: [String]
        public let name: Localized
        public let description: Localized
        public let usage: Lines
        public let sha256: String
        public let source: String
        /// The first build of the app that has what the plugin needs.
        public let minBuild: Int?

        var permissionSet: Set<AstraPluginPermission> {
            return Set(self.permissions.compactMap { AstraPluginPermission(rawValue: $0) })
        }
    }

    public struct Catalog: Codable, Equatable {
        public let format: String
        public let version: Int
        public let revision: Int
        public let categories: [Category]
        public var plugins: [Item]
        public let revoked: [String: Localized]
    }

    /// Where an installed plugin stands with the store.
    enum Status {
        case notInstalled
        /// The code in the store, unchanged.
        case installed
        /// Another version of the store's plugin.
        case updateAvailable
        /// Another author's plugin with the same id, installed from a file.
        case conflict
    }

    static let maxSourceSize = 64 * 1024
    private static let maxCatalogSize = 4 * 1024 * 1024
    private static let lastFetchKey = "astragram.pluginStore.lastFetch"

    private static var cacheFile: URL {
        let directory = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        return directory.appendingPathComponent("astragram-plugin-store.json")
    }

    private static let state = Atomic<Catalog>(value: AstraPluginStore.initialCatalog())
    private static let promise = ValuePromise<Catalog>(AstraPluginStore.current, ignoreRepeated: true)

    public static var current: Catalog {
        return AstraPluginStore.state.with { $0 }
    }

    /// The catalogue in use, then every newer one.
    static var catalog: Signal<Catalog, NoError> {
        return AstraPluginStore.promise.get()
    }

    private static func initialCatalog() -> Catalog {
        let bundled = AstraPluginStore.parse(Data(AstraPluginResources.catalog.utf8)) ?? Catalog(format: "", version: 1, revision: 0, categories: [], plugins: [], revoked: [:])
        if let data = try? Data(contentsOf: AstraPluginStore.cacheFile), let cached = AstraPluginStore.parse(data), cached.revision > bundled.revision {
            return cached
        }
        return bundled
    }

    static func parse(_ data: Data) -> Catalog? {
        guard data.count <= AstraPluginStore.maxCatalogSize, var catalog = try? JSONDecoder().decode(Catalog.self, from: data), catalog.format == "astragram-plugins", catalog.version == 1 else {
            return nil
        }
        let build = Int(Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? "") ?? 0
        let revoked = catalog.revoked
        catalog.plugins = catalog.plugins.filter { item in
            return AstraPluginStore.isValid(item) && revoked[item.sha256] == nil && (item.minBuild ?? 0) <= build
        }
        return catalog
    }

    /// The entry describes exactly the code it carries, and the code asks for nothing the entry does not show.
    static func isValid(_ item: Item) -> Bool {
        guard item.source.utf8.count <= AstraPluginStore.maxSourceSize, AstraPluginManager.hash(of: item.source) == item.sha256 else {
            return false
        }
        let header = AstraPluginManager.parseHeader(item.source)
        guard header["id"] == item.id, header["version"] == item.version, header["author"] == item.author else {
            return false
        }
        let permissions = item.permissionSet
        guard !permissions.isEmpty, permissions.count == item.permissions.count, AstraPluginManager.permissions(in: header) == permissions else {
            return false
        }
        // One that reads other people's messages and writes into the user's could pass the first on in the second.
        return !(permissions.contains(.incoming) && permissions.contains(.outgoing))
    }

    /// Why a plugin with this code was taken back, if it was.
    static func revocation(ofHash hash: String) -> Localized? {
        return AstraPluginStore.state.with { $0.revoked[hash] }
    }

    static func status(of item: Item, installed: [AstraPluginInfo]) -> Status {
        guard let plugin = installed.first(where: { $0.id == item.id }) else {
            return .notInstalled
        }
        if plugin.sourceHash == item.sha256 {
            return .installed
        }
        return plugin.author == item.author ? .updateAvailable : .conflict
    }

    /// Whether this installed plugin is, to the letter, the one in the store.
    static func isVerified(_ plugin: AstraPluginInfo) -> Bool {
        return AstraPluginStore.state.with { $0.plugins.contains(where: { $0.id == plugin.id && $0.sha256 == plugin.sourceHash }) }
    }

    /// At launch: a plugin taken back stops within half a day. Without plugins there is nothing to ask for.
    public static func refreshForInstalled() {
        if AstraPluginManager.shared.hasPlugins {
            AstraPluginStore.refresh(force: false)
        }
    }

    /// Downloads the catalogue (at most twice a day unless forced). `completion` runs on the main queue: false when the
    /// download failed. The catalogue the app has stays then, and also when none has been published yet.
    static func refresh(force: Bool, completion: @escaping (Bool) -> Void = { _ in }) {
        guard !AstraStudio.isOffline, let url = URL(string: AstraPluginStore.url) else {
            completion(false)
            return
        }
        let now = Date().timeIntervalSince1970
        if !force && now - UserDefaults.standard.double(forKey: AstraPluginStore.lastFetchKey) < 12.0 * 60.0 * 60.0 {
            completion(true)
            return
        }
        var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 20.0)
        request.httpShouldHandleCookies = false
        URLSession.shared.dataTask(with: request, completionHandler: { data, response, _ in
            let statusCode = (response as? HTTPURLResponse)?.statusCode
            let isOk = statusCode == 200
            let catalog = isOk ? data.flatMap { AstraPluginStore.parse($0) } : nil
            DispatchQueue.main.async {
                guard let catalog, let data else {
                    // Until a catalogue is published for the first time there is no file (404), and the one in the app is
                    // the newest there is. Once one has been downloaded, a missing file is a failure like any other.
                    let isNotPublished = statusCode == 404 && UserDefaults.standard.double(forKey: AstraPluginStore.lastFetchKey) == 0.0
                    completion(isNotPublished)
                    return
                }
                UserDefaults.standard.set(now, forKey: AstraPluginStore.lastFetchKey)
                if catalog.revision > AstraPluginStore.current.revision {
                    try? data.write(to: AstraPluginStore.cacheFile, options: .atomic)
                    let hadRevoked = AstraPluginStore.current.revoked
                    let _ = AstraPluginStore.state.swap(catalog)
                    AstraPluginStore.promise.set(catalog)
                    if catalog.revoked != hadRevoked {
                        AstraPluginManager.shared.reload()
                    }
                }
                completion(true)
            }
        }).resume()
    }
}
