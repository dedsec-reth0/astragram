import Foundation
import TelegramCore
import SwiftSignalKit

/// How the News tab draws a post row.
public enum NewsFeedDisplayMode: Int32, Codable, Equatable {
    /// The channel line, up to three lines of text and a thumbnail on the right.
    case compact = 0
    /// A full post, as a feed in Threads or X: the message bubble's content, its media in a horizontal
    /// gallery under the text.
    case expanded = 1
}

/// AstraGram: which subscribed channels an account's feed shows (News Settings).
public struct NewsFeedSourcesSettings: Codable, Equatable {
    public var excludeArchive: Bool
    /// The chat folders whose channels are shown; empty: every channel.
    public var folderIds: [Int32]

    public static let `default` = NewsFeedSourcesSettings(excludeArchive: false, folderIds: [])

    public init(excludeArchive: Bool, folderIds: [Int32]) {
        self.excludeArchive = excludeArchive
        self.folderIds = folderIds
    }
}

public struct NewsFeedSettings: Codable, Equatable {
    public var displayMode: NewsFeedDisplayMode
    /// AstraGram: posts in other languages show translated, by the app's own translation settings (its language, Do Not
    /// Translate). Off until turned on: a translated post's text goes to Telegram's translation.
    public var translatesPosts: Bool
    /// AstraGram: the sources by account id: folders are an account's own.
    public var sources: [String: NewsFeedSourcesSettings]

    public static var defaultSettings: NewsFeedSettings {
        return NewsFeedSettings(displayMode: .compact)
    }

    public init(displayMode: NewsFeedDisplayMode, translatesPosts: Bool = false, sources: [String: NewsFeedSourcesSettings] = [:]) {
        self.displayMode = displayMode
        self.translatesPosts = translatesPosts
        self.sources = sources
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: StringCodingKey.self)
        self.displayMode = NewsFeedDisplayMode(rawValue: try container.decodeIfPresent(Int32.self, forKey: "displayMode") ?? 0) ?? .compact
        self.translatesPosts = try container.decodeIfPresent(Bool.self, forKey: "translatesPosts") ?? false
        self.sources = (try container.decodeIfPresent(Data.self, forKey: "sources")).flatMap { try? JSONDecoder().decode([String: NewsFeedSourcesSettings].self, from: $0) } ?? [:]
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: StringCodingKey.self)
        try container.encode(self.displayMode.rawValue, forKey: "displayMode")
        try container.encode(self.translatesPosts, forKey: "translatesPosts")
        try container.encode(try JSONEncoder().encode(self.sources), forKey: "sources")
    }

    public func withUpdatedDisplayMode(_ displayMode: NewsFeedDisplayMode) -> NewsFeedSettings {
        var result = self
        result.displayMode = displayMode
        return result
    }
}

public func updateNewsFeedSettingsInteractively(accountManager: AccountManager<TelegramAccountManagerTypes>, _ f: @escaping (NewsFeedSettings) -> NewsFeedSettings) -> Signal<Void, NoError> {
    return accountManager.transaction { transaction -> Void in
        transaction.updateSharedData(ApplicationSpecificSharedDataKeys.newsFeedSettings, { entry in
            let currentSettings: NewsFeedSettings
            if let entry = entry?.get(NewsFeedSettings.self) {
                currentSettings = entry
            } else {
                currentSettings = NewsFeedSettings.defaultSettings
            }
            return SharedPreferencesEntry(f(currentSettings))
        })
    }
}
