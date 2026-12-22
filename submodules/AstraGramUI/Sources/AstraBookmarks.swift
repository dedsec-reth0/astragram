import Foundation
import Postbox
import SwiftSignalKit
import TelegramCore
import AccountContext

/// A message saved to AstraGram's local bookmarks.
public struct AstraBookmark: Codable, Equatable {
    public let peerId: Int64
    public let namespace: Int32
    public let messageId: Int32
    public let chatTitle: String
    public let text: String
    public let date: Int32
    public let savedAt: Int32

    public var engineMessageId: EngineMessage.Id {
        return EngineMessage.Id(peerId: EnginePeer.Id(self.peerId), namespace: self.namespace, id: self.messageId)
    }
}

/// Local bookmarks of earlier versions, on this device only. New ones are not made: Telegram's Saved Messages took their
/// place, and the page moves the old ones there (`moveToSavedMessages`). A backup still carries them.
public enum AstraBookmarks {
    private static let defaultsKey = "ayugram.bookmarks.v1"
    private static let promise = ValuePromise<[AstraBookmark]>(AstraBookmarks.load(), ignoreRepeated: true)

    /// The bookmarks (message texts and chat titles) are kept in a file of their own, not in the app's preferences: the
    /// file is left out of iPhone backups (iCloud, a computer) and is readable only after the first unlock.
    private static var fileURL: URL? {
        guard let directory = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first?.appendingPathComponent("astragram", isDirectory: true) else {
            return nil
        }
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true, attributes: [.protectionKey: FileProtectionType.completeUntilFirstUserAuthentication])
        return directory.appendingPathComponent("bookmarks.json")
    }

    private static func load() -> [AstraBookmark] {
        if let url = AstraBookmarks.fileURL, let data = try? Data(contentsOf: url) {
            return (try? JSONDecoder().decode([AstraBookmark].self, from: data)) ?? []
        }
        // Bookmarks of earlier versions, in the preferences: moved to the file once.
        guard let data = UserDefaults.standard.data(forKey: AstraBookmarks.defaultsKey) else {
            return []
        }
        let bookmarks = (try? JSONDecoder().decode([AstraBookmark].self, from: data)) ?? []
        if AstraBookmarks.write(bookmarks) {
            UserDefaults.standard.removeObject(forKey: AstraBookmarks.defaultsKey)
        }
        return bookmarks
    }

    @discardableResult
    private static func write(_ bookmarks: [AstraBookmark]) -> Bool {
        guard var url = AstraBookmarks.fileURL, let data = try? JSONEncoder().encode(bookmarks) else {
            return false
        }
        do {
            try data.write(to: url, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
            var values = URLResourceValues()
            values.isExcludedFromBackup = true
            try? url.setResourceValues(values)
            return true
        } catch {
            return false
        }
    }

    private static func save(_ bookmarks: [AstraBookmark]) {
        AstraBookmarks.write(bookmarks)
        AstraBookmarks.promise.set(bookmarks)
    }

    public static var all: [AstraBookmark] {
        return AstraBookmarks.load()
    }

    public static var signal: Signal<[AstraBookmark], NoError> {
        return AstraBookmarks.promise.get()
    }

    /// Whether any bookmark can be shown now (those of a chat locked with Face ID only while it is unlocked).
    public static var hasVisible: Bool {
        return AstraBookmarks.load().contains(where: { AstraChatLock.canShow($0.peerId) })
    }

    public static func remove(id: EngineMessage.Id) {
        AstraBookmarks.save(AstraBookmarks.load().filter { $0.engineMessageId != id })
    }

    /// Forwards the messages of `bookmarks` to Saved Messages, oldest first, and removes the bookmarks of those that
    /// went. The others stay: a deleted message, a chat that forbids forwarding or belongs to another account. The
    /// counts of moved and kept ones, once.
    static func moveToSavedMessages(context: AccountContext, bookmarks: [AstraBookmark]) -> Signal<(moved: Int, kept: Int), NoError> {
        let accountPeerId = context.account.peerId
        let ids = bookmarks.sorted(by: { $0.savedAt < $1.savedAt }).map { $0.engineMessageId }.filter { $0.namespace == Namespaces.Message.Cloud && $0.peerId.namespace != Namespaces.Peer.SecretChat }
        // Already in Saved Messages: only the bookmark goes.
        let alreadySaved = Set(ids.filter { $0.peerId == accountPeerId })
        var idsByPeer: [EnginePeer.Id: [EngineMessage.Id]] = [:]
        for id in ids where id.peerId != accountPeerId {
            idsByPeer[id.peerId, default: []].append(id)
        }

        // One chat at a time asked for, since a chat the account has left fails the whole request.
        let loaded: [Signal<[EngineMessage.Id], NoError>] = idsByPeer.map { peerId, ids -> Signal<[EngineMessage.Id], NoError> in
            let forbidsForwarding = context.engine.data.get(TelegramEngine.EngineData.Item.Peer.CopyProtectionEnabled(id: peerId, respectLocalOverride: false))
            let messages = context.engine.messages.getMessagesLoadIfNecessary(ids)
            |> mapToSignal { result -> Signal<[Message], GetMessagesError> in
                switch result {
                case .progress:
                    return .complete()
                case let .result(messages):
                    return .single(messages)
                }
            }
            |> `catch` { _ -> Signal<[Message], NoError> in
                return .single([])
            }
            |> take(1)
            |> timeout(30.0, queue: Queue.mainQueue(), alternate: .single([]))
            return combineLatest(forbidsForwarding, messages)
            |> map { forbidsForwarding, messages -> [EngineMessage.Id] in
                if forbidsForwarding {
                    return []
                }
                return messages.filter { message in
                    return !message.isCopyProtectedAtSource && !message.isSelfExpiring && !message.media.contains(where: { $0 is TelegramMediaAction })
                }.map { $0.id }
            }
        }
        let available: Signal<[[EngineMessage.Id]], NoError> = loaded.isEmpty ? .single([]) : combineLatest(loaded)
        return available
        |> take(1)
        |> mapToSignal { available -> Signal<Set<EngineMessage.Id>, NoError> in
            let available = Set(available.flatMap { $0 })
            let forwarded = ids.filter { available.contains($0) }
            if forwarded.isEmpty {
                return .single(Set())
            }
            return enqueueMessages(account: context.account, peerId: accountPeerId, messages: forwarded.map { id -> EnqueueMessage in
                return .forward(source: id, threadId: nil, grouping: .auto, attributes: [], correlationId: nil)
            })
            |> take(1)
            |> map { sentIds -> Set<EngineMessage.Id> in
                return Set(zip(forwarded, sentIds).compactMap { source, sent in
                    return sent == nil ? nil : source
                })
            }
        }
        |> deliverOnMainQueue
        |> map { sent -> (moved: Int, kept: Int) in
            let gone = sent.union(alreadySaved)
            AstraBookmarks.save(AstraBookmarks.load().filter { !gone.contains($0.engineMessageId) })
            return (moved: gone.count, kept: bookmarks.count - gone.count)
        }
    }

    public static func replaceAll(_ bookmarks: [AstraBookmark]) {
        AstraBookmarks.save(bookmarks)
    }
}
