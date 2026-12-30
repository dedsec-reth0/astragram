import Foundation
import Postbox
import SwiftSignalKit

/// AstraGram: an upgraded AstraGram gift as a chat's theme. Telegram does not know these gifts, so the theme is kept on
/// this device and only covers what the chat has: nothing is sent, the other person's chat stays as it is, and taking the
/// theme off brings back the chat's own theme and wallpaper.
public enum AstraChatTheme {
    private struct Stored: Codable {
        /// The `ChatTheme`, encoded as Telegram stores it.
        var theme: Data
        /// The chat's own wallpaper when the theme was set. Telegram takes it off for a gift's theme; here it is only not
        /// shown, until the chat gets another one.
        var wallpaper: Data?
    }

    private struct Entry: Equatable {
        var theme: ChatTheme
        var wallpaper: TelegramWallpaper?
    }

    /// Every slug of an AstraGram gift's theme starts so; Telegram's never do.
    private static let slugPrefix = "astra-"

    private static let cached = Atomic<[PeerId: [String: Entry]]>(value: [:])
    private static let changesPipe = ValuePipe<Void>()

    private static func key(_ accountPeerId: PeerId) -> String {
        return "astragram.chatThemes.\(accountPeerId.toInt64())"
    }

    /// The slug a gift's theme goes by. `ref` is how the server names the gift on its owner's profile.
    public static func slug(ref: String, number: Int32) -> String {
        return "\(AstraChatTheme.slugPrefix)\(ref)-\(number)"
    }

    private static func entries(_ accountPeerId: PeerId) -> [String: Entry] {
        if let entries = AstraChatTheme.cached.with({ $0[accountPeerId] }) {
            return entries
        }
        var entries: [String: Entry] = [:]
        if let data = UserDefaults.standard.data(forKey: AstraChatTheme.key(accountPeerId)), let stored = try? JSONDecoder().decode([String: Stored].self, from: data) {
            for (id, item) in stored {
                guard let theme = try? AdaptedPostboxDecoder().decode(ChatTheme.self, from: item.theme) else {
                    continue
                }
                entries[id] = Entry(theme: theme, wallpaper: item.wallpaper.flatMap { try? AdaptedPostboxDecoder().decode(TelegramWallpaperNativeCodable.self, from: $0) }?.value)
            }
        }
        let _ = AstraChatTheme.cached.modify { all in
            var all = all
            all[accountPeerId] = entries
            return all
        }
        return entries
    }

    private static func store(_ entries: [String: Entry], accountPeerId: PeerId) {
        let _ = AstraChatTheme.cached.modify { all in
            var all = all
            all[accountPeerId] = entries
            return all
        }
        var stored: [String: Stored] = [:]
        for (id, entry) in entries {
            guard let theme = try? AdaptedPostboxEncoder().encode(entry.theme) else {
                continue
            }
            stored[id] = Stored(theme: theme, wallpaper: entry.wallpaper.flatMap { try? AdaptedPostboxEncoder().encode(TelegramWallpaperNativeCodable($0)) })
        }
        if let data = try? JSONEncoder().encode(stored) {
            UserDefaults.standard.set(data, forKey: AstraChatTheme.key(accountPeerId))
        }
        AstraChatTheme.changesPipe.putNext(Void())
    }

    /// Shows `theme` in the chat with `peerId`, over `wallpaper`, the one the chat has now.
    public static func set(_ theme: ChatTheme, over wallpaper: TelegramWallpaper?, peerId: PeerId, accountPeerId: PeerId) {
        var entries = AstraChatTheme.entries(accountPeerId)
        entries["\(peerId.toInt64())"] = Entry(theme: theme, wallpaper: wallpaper)
        AstraChatTheme.store(entries, accountPeerId: accountPeerId)
    }

    /// Takes the chat's AstraGram theme off; false when it had none.
    @discardableResult
    public static func remove(peerId: PeerId, accountPeerId: PeerId) -> Bool {
        var entries = AstraChatTheme.entries(accountPeerId)
        guard entries.removeValue(forKey: "\(peerId.toInt64())") != nil else {
            return false
        }
        AstraChatTheme.store(entries, accountPeerId: accountPeerId)
        return true
    }

    /// The other chats that show the gift's theme: on Telegram a gift is the theme of one chat at a time.
    public static func chats(ref: String, except peerId: PeerId, accountPeerId: PeerId) -> [PeerId] {
        return AstraChatTheme.entries(accountPeerId).compactMap { id, entry -> PeerId? in
            guard entry.theme.id.hasPrefix("\(AstraChatTheme.slugPrefix)\(ref)-"), let value = Int64(id), value != peerId.toInt64() else {
                return nil
            }
            return PeerId(value)
        }.sorted()
    }

    /// The gift left the profile: its theme goes too, as Telegram's does.
    public static func removeGift(ref: String, accountPeerId: PeerId) {
        let entries = AstraChatTheme.entries(accountPeerId)
        let rest = entries.filter { !$0.value.theme.id.hasPrefix("\(AstraChatTheme.slugPrefix)\(ref)-") }
        if rest.count != entries.count {
            AstraChatTheme.store(rest, accountPeerId: accountPeerId)
        }
    }

    /// Whether this is an AstraGram gift's theme: Telegram's server must never be asked to set one.
    public static func isLocal(_ theme: ChatTheme?) -> Bool {
        guard let theme, case .gift = theme else {
            return false
        }
        return theme.id.hasPrefix(AstraChatTheme.slugPrefix)
    }

    private static func entry(peerId: PeerId, accountPeerId: PeerId) -> Signal<Entry?, NoError> {
        return (Signal<Void, NoError>.single(Void())
        |> then(AstraChatTheme.changesPipe.signal()))
        |> map { _ -> Entry? in
            return AstraChatTheme.entries(accountPeerId)["\(peerId.toInt64())"]
        }
        |> distinctUntilChanged
    }

    /// The theme the chat shows, given its own.
    public static func shown(over theme: Signal<ChatTheme?, NoError>, peerId: PeerId?, accountPeerId: PeerId) -> Signal<ChatTheme?, NoError> {
        guard let peerId else {
            return theme
        }
        return combineLatest(theme, AstraChatTheme.entry(peerId: peerId, accountPeerId: accountPeerId))
        |> map { theme, entry -> ChatTheme? in
            return entry?.theme ?? theme
        }
    }

    /// The chat's own wallpaper, or nil while an AstraGram theme set over it is on.
    public static func shownWallpaper(over wallpaper: Signal<TelegramWallpaper?, NoError>, peerId: PeerId?, accountPeerId: PeerId) -> Signal<TelegramWallpaper?, NoError> {
        guard let peerId else {
            return wallpaper
        }
        return combineLatest(wallpaper, AstraChatTheme.entry(peerId: peerId, accountPeerId: accountPeerId))
        |> map { wallpaper, entry -> TelegramWallpaper? in
            if let entry, entry.wallpaper == wallpaper {
                return nil
            }
            return wallpaper
        }
    }
}
