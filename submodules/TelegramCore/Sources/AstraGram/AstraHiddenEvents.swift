import Foundation
import Postbox
import SwiftSignalKit
import Emoji
internal import TelegramApi
internal import sqlcipher

/// Something the server told this device and Telegram does not show: a reaction taken back, a name before it changed.
public struct AstraHiddenEvent: Equatable {
    public enum Kind: Int32 {
        /// `oldValue` is the reaction taken back, `newValue` the one put instead (empty: none), `detail` the message.
        case reactionRemoved = 0
        /// `oldValue` is the former name, `detail` the former username; either is empty when it did not change.
        case profileChanged = 1
        /// The account was deleted; `oldValue` is the name it had, `detail` its username.
        case accountDeleted = 2
        /// Every message of the chat was deleted at once. Who did it is not known.
        case chatDeleted = 3
    }

    public let rowId: Int64
    public let kind: Kind
    public let messageId: MessageId?
    public let authorName: String
    public let oldValue: String
    public let newValue: String
    public let detail: String
    public let timestamp: Int32

    public init(rowId: Int64, kind: Kind, messageId: MessageId?, authorName: String, oldValue: String, newValue: String, detail: String, timestamp: Int32) {
        self.rowId = rowId
        self.kind = kind
        self.messageId = messageId
        self.authorName = authorName
        self.oldValue = oldValue
        self.newValue = newValue
        self.detail = detail
        self.timestamp = timestamp
    }
}

/// What a chat hides: the deleted and edited messages still in it, and the events.
public struct AstraHiddenChatContent: Equatable {
    /// Deleted messages kept in the chat and edited ones whose earlier text is saved, oldest first.
    public let messages: [MessageIndex]
    /// Oldest first.
    public let events: [AstraHiddenEvent]

    public init(messages: [MessageIndex], events: [AstraHiddenEvent]) {
        self.messages = messages
        self.events = events
    }

    public var count: Int {
        return self.messages.count + self.events.count
    }
}

/// The hooks that save the events. They only read what Telegram itself sent to this device; nothing is requested. When
/// someone is online is deliberately not among the events.
enum AstraHiddenEvents {
    private static let mediaBoxPaths = Atomic<[PeerId: String]>(value: [:])
    private static let removedContacts = Atomic<Set<PeerId>>(value: Set())

    /// The peer hooks have no media box at hand, by which the account's store is found.
    static func register(accountPeerId: PeerId, mediaBox: MediaBox) {
        let path = mediaBox.basePath
        let _ = self.mediaBoxPaths.modify { current in
            var current = current
            current[accountPeerId] = path
            return current
        }
    }

    /// A contact's name is the one the user gave. When the contact is removed the server sends the person's own name,
    /// which is not a change of name.
    static func noteContactsRemoved(_ peerIds: [PeerId]) {
        let _ = self.removedContacts.modify { $0.union(peerIds) }
    }

    // MARK: Reactions

    /// The reactions other people took back. A list that leaves somebody out proves nothing (large groups and channels
    /// name only the last few), so only a complete one counts.
    static func removedReactions(previous: ReactionsMessageAttribute?, updated: ReactionsMessageAttribute?, accountPeerId: PeerId) -> [(peerId: PeerId, old: MessageReaction.Reaction, new: MessageReaction.Reaction?)] {
        guard let previous = previous, !previous.isTags else {
            return []
        }
        let updatedPeers = updated?.recentPeers ?? []
        let updatedCount = (updated?.reactions ?? []).reduce(0, { $0 + Int($1.count) })
        if updatedCount != updatedPeers.count {
            return []
        }
        var result: [(peerId: PeerId, old: MessageReaction.Reaction, new: MessageReaction.Reaction?)] = []
        for item in previous.recentPeers {
            if item.isMy || item.peerId == accountPeerId || item.value == .stars {
                continue
            }
            let current = updatedPeers.filter { $0.peerId == item.peerId }.map { $0.value }
            if current.contains(item.value) {
                continue
            }
            let added = current.first(where: { value in
                return !previous.recentPeers.contains(where: { $0.peerId == item.peerId && $0.value == value })
            })
            result.append((peerId: item.peerId, old: item.value, new: added))
        }
        return result
    }

    static func recordReactionChange(transaction: Transaction, mediaBox: MediaBox, accountPeerId: PeerId, id: MessageId, updated: ReactionsMessageAttribute?) {
        guard AstraGramSettings.current.chatReveal, id.namespace == Namespaces.Message.Cloud, let message = transaction.getMessage(id), message.astraDeletedAt == nil else {
            return
        }
        let previous = message.attributes.first(where: { $0 is ReactionsMessageAttribute }) as? ReactionsMessageAttribute
        let removed = self.removedReactions(previous: previous, updated: updated, accountPeerId: accountPeerId)
        if removed.isEmpty {
            return
        }
        let snippet = String(message.text.prefix(60)).replacingOccurrences(of: "\n", with: " ")
        let now = Int32(Date().timeIntervalSince1970)
        let store = AstraMessageStore.forMediaBoxBasePath(mediaBox.basePath)
        for item in removed {
            store.saveHiddenEvent(
                peerId: id.peerId,
                authorId: item.peerId,
                event: AstraHiddenEvent(
                    rowId: 0,
                    kind: .reactionRemoved,
                    messageId: id,
                    authorName: transaction.getPeer(item.peerId)?.debugDisplayTitle ?? "",
                    oldValue: self.text(transaction: transaction, reaction: item.old),
                    newValue: item.new.flatMap { self.text(transaction: transaction, reaction: $0) } ?? "",
                    detail: snippet,
                    timestamp: now
                )
            )
        }
    }

    private static func text(transaction: Transaction, reaction: MessageReaction.Reaction) -> String {
        switch reaction {
        case let .builtin(value):
            return value.strippedEmoji
        case let .custom(fileId):
            if let file = transaction.getMedia(MediaId(namespace: Namespaces.Media.CloudFile, id: fileId)) as? TelegramMediaFile {
                for attribute in file.attributes {
                    if case let .CustomEmoji(_, _, alt, _) = attribute, !alt.isEmpty {
                        return alt
                    }
                }
            }
            return "✨"
        case .stars:
            return "⭐️"
        }
    }

    // MARK: Names

    private static func name(_ user: TelegramUser) -> String {
        return [user.firstName, user.lastName].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " ")
    }

    /// Only people the user has a chat with: names of strangers in groups are not collected.
    private static func hasChat(transaction: Transaction, peerId: PeerId) -> Bool {
        return transaction.getTopPeerMessageIndex(peerId: peerId, namespace: Namespaces.Message.Cloud) != nil
    }

    static func recordProfileChange(transaction: Transaction, accountPeerId: PeerId, previous: TelegramUser?, updated: TelegramUser, user: Api.User) {
        guard case let .user(userData) = user, let previous = previous, previous.id != accountPeerId, previous.botInfo == nil, !previous.isDeleted else {
            return
        }
        // A short copy of the user ("min") may leave names out.
        if (userData.flags & (1 << 20)) != 0 {
            return
        }
        let isContact = (userData.flags & (1 << 11)) != 0
        let isDeleted = (userData.flags & (1 << 13)) != 0
        let previousName = self.name(previous)
        let previousUsername = previous.addressName ?? ""
        var formerName = ""
        var formerUsername = ""
        if !isDeleted {
            let wasRemoved = self.removedContacts.with { $0.contains(previous.id) }
            if previousName != self.name(updated) && !previousName.isEmpty && !isContact && !wasRemoved && !transaction.isPeerContact(peerId: previous.id) {
                formerName = previousName
            }
            if wasRemoved && !isContact {
                let _ = self.removedContacts.modify { $0.subtracting([previous.id]) }
            }
            if !previousUsername.isEmpty && previousUsername.lowercased() != (updated.addressName ?? "").lowercased() {
                formerUsername = previousUsername
            }
            if formerName.isEmpty && formerUsername.isEmpty {
                return
            }
        }
        self.save(transaction: transaction, accountPeerId: accountPeerId, peerId: previous.id, kind: isDeleted ? .accountDeleted : .profileChanged, name: isDeleted ? previousName : formerName, username: isDeleted ? previousUsername : formerUsername)
    }

    /// `updateUserName`, of which TelegramCore applies the username only.
    static func recordUsernameChange(transaction: Transaction, accountPeerId: PeerId, previous: Peer?, updated: Peer) {
        guard let previous = previous as? TelegramUser, let updated = updated as? TelegramUser, previous.id != accountPeerId, previous.botInfo == nil else {
            return
        }
        guard let username = previous.addressName, !username.isEmpty, username.lowercased() != (updated.addressName ?? "").lowercased() else {
            return
        }
        self.save(transaction: transaction, accountPeerId: accountPeerId, peerId: previous.id, kind: .profileChanged, name: "", username: username)
    }

    private static func save(transaction: Transaction, accountPeerId: PeerId, peerId: PeerId, kind: AstraHiddenEvent.Kind, name: String, username: String) {
        guard AstraGramSettings.current.chatReveal, self.hasChat(transaction: transaction, peerId: peerId), let path = self.mediaBoxPaths.with({ $0[accountPeerId] }) else {
            return
        }
        AstraMessageStore.forMediaBoxBasePath(path).saveHiddenEvent(
            peerId: peerId,
            authorId: peerId,
            event: AstraHiddenEvent(rowId: 0, kind: kind, messageId: nil, authorName: name, oldValue: name, newValue: "", detail: username, timestamp: Int32(Date().timeIntervalSince1970))
        )
    }

    // MARK: Whole chats

    /// A private chat whose last messages all went with this deletion.
    static func recordChatDeletion(transaction: Transaction, mediaBox: MediaBox, deleted: [MessageId], removed: [MessageId]) {
        guard AstraGramSettings.current.chatReveal else {
            return
        }
        for (peerId, ids) in Dictionary(grouping: deleted, by: { $0.peerId }) {
            guard peerId.namespace == Namespaces.Peer.CloudUser, ids.count >= 3 else {
                continue
            }
            let removedIds = Set(removed)
            let stored = transaction.messageIdsInRange(peerId: peerId, namespace: Namespaces.Message.Cloud, range: 1 ... Int32.max - 1, limit: 300, fromUpperBound: true)
            let hasOther = stored.contains(where: { id in
                return !removedIds.contains(id) && transaction.getMessage(id)?.astraDeletedAt == nil
            })
            if hasOther {
                continue
            }
            AstraMessageStore.forMediaBoxBasePath(mediaBox.basePath).saveHiddenEvent(
                peerId: peerId,
                authorId: nil,
                event: AstraHiddenEvent(rowId: 0, kind: .chatDeleted, messageId: nil, authorName: "", oldValue: "", newValue: "", detail: "", timestamp: Int32(Date().timeIntervalSince1970))
            )
        }
    }
}

extension AstraMessageStore {
    /// The most events kept of one chat; the oldest go.
    private static let maxHiddenEvents: Int32 = 200
    private static let maxHiddenMessages: Int32 = 1000

    func createHiddenEventsTable() {
        self.execute("""
            CREATE TABLE IF NOT EXISTS hidden_events (
                row_id INTEGER PRIMARY KEY AUTOINCREMENT,
                peer_id INTEGER NOT NULL,
                kind INTEGER NOT NULL,
                namespace INTEGER,
                message_id INTEGER,
                author_id INTEGER,
                author_name TEXT NOT NULL,
                old_value TEXT NOT NULL,
                new_value TEXT NOT NULL,
                detail TEXT NOT NULL,
                timestamp INTEGER NOT NULL
            )
            """)
        self.execute("CREATE INDEX IF NOT EXISTS hidden_events_peer ON hidden_events(peer_id, row_id)")
    }

    func saveHiddenEvent(peerId: PeerId, authorId: PeerId?, event: AstraHiddenEvent) {
        self.queue.async {
            // The same thing told twice (an update and the difference that repeats it) is one event, and somebody who
            // keeps switching reactions on one message takes one row.
            if let statement = self.prepare("""
                DELETE FROM hidden_events WHERE peer_id = ?1 AND kind = ?2 AND author_id IS ?3 AND namespace IS ?4 AND message_id IS ?5 AND (kind = 0 OR (old_value = ?6 AND detail = ?7 AND timestamp > ?8 - 60))
                """) {
                sqlite3_bind_int64(statement, 1, peerId.toInt64())
                sqlite3_bind_int(statement, 2, event.kind.rawValue)
                self.bind(statement, 3, authorId?.toInt64())
                self.bind(statement, 4, event.messageId.flatMap { Int64($0.namespace) })
                self.bind(statement, 5, event.messageId.flatMap { Int64($0.id) })
                self.bind(statement, 6, event.oldValue)
                self.bind(statement, 7, event.detail)
                sqlite3_bind_int(statement, 8, event.timestamp)
                let _ = sqlite3_step(statement)
                sqlite3_finalize(statement)
            }
            guard let statement = self.prepare("""
                INSERT INTO hidden_events (peer_id, kind, namespace, message_id, author_id, author_name, old_value, new_value, detail, timestamp)
                VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
                """) else {
                return
            }
            sqlite3_bind_int64(statement, 1, peerId.toInt64())
            sqlite3_bind_int(statement, 2, event.kind.rawValue)
            self.bind(statement, 3, event.messageId.flatMap { Int64($0.namespace) })
            self.bind(statement, 4, event.messageId.flatMap { Int64($0.id) })
            self.bind(statement, 5, authorId?.toInt64())
            self.bind(statement, 6, event.authorName)
            self.bind(statement, 7, event.oldValue)
            self.bind(statement, 8, event.newValue)
            self.bind(statement, 9, event.detail)
            sqlite3_bind_int(statement, 10, event.timestamp)
            let _ = sqlite3_step(statement)
            sqlite3_finalize(statement)
            self.execute("DELETE FROM hidden_events WHERE peer_id = \(peerId.toInt64()) AND row_id NOT IN (SELECT row_id FROM hidden_events WHERE peer_id = \(peerId.toInt64()) ORDER BY row_id DESC LIMIT \(AstraMessageStore.maxHiddenEvents))")
            self.changesPipe.putNext(Void())
        }
    }

    /// The saved events of a chat, oldest first. On the store's queue.
    private func readHiddenEvents(peerId: PeerId) -> [AstraHiddenEvent] {
        guard let statement = self.prepare("SELECT row_id, kind, namespace, message_id, author_name, old_value, new_value, detail, timestamp FROM hidden_events WHERE peer_id = ? ORDER BY timestamp ASC, row_id ASC") else {
            return []
        }
        defer {
            sqlite3_finalize(statement)
        }
        sqlite3_bind_int64(statement, 1, peerId.toInt64())
        var result: [AstraHiddenEvent] = []
        while sqlite3_step(statement) == SQLITE_ROW {
            guard let kind = AstraHiddenEvent.Kind(rawValue: sqlite3_column_int(statement, 1)) else {
                continue
            }
            var messageId: MessageId?
            if let namespace = self.columnOptionalInt64(statement, 2), let id = self.columnOptionalInt64(statement, 3) {
                messageId = MessageId(peerId: peerId, namespace: Int32(clamping: namespace), id: Int32(clamping: id))
            }
            result.append(AstraHiddenEvent(
                rowId: sqlite3_column_int64(statement, 0),
                kind: kind,
                messageId: messageId,
                authorName: self.columnString(statement, 4) ?? "",
                oldValue: self.columnString(statement, 5) ?? "",
                newValue: self.columnString(statement, 6) ?? "",
                detail: self.columnString(statement, 7) ?? "",
                timestamp: sqlite3_column_int(statement, 8)
            ))
        }
        return result
    }

    private func readHiddenMessageIds(peerId: PeerId) -> [MessageId] {
        var result: [MessageId] = []
        for table in ["deleted_messages", "edit_history"] {
            guard let statement = self.prepare("SELECT namespace, message_id FROM \(table) WHERE peer_id = ? GROUP BY namespace, message_id ORDER BY MAX(row_id) DESC LIMIT \(AstraMessageStore.maxHiddenMessages)") else {
                continue
            }
            sqlite3_bind_int64(statement, 1, peerId.toInt64())
            while sqlite3_step(statement) == SQLITE_ROW {
                result.append(MessageId(peerId: peerId, namespace: sqlite3_column_int(statement, 0), id: sqlite3_column_int(statement, 1)))
            }
            sqlite3_finalize(statement)
        }
        return result
    }

    func hiddenEvents(peerId: PeerId) -> Signal<[AstraHiddenEvent], NoError> {
        return Signal { subscriber in
            self.queue.async {
                subscriber.putNext(self.readHiddenEvents(peerId: peerId))
                subscriber.putCompletion()
            }
            return EmptyDisposable
        }
    }

    /// Everything the chat hides; updates whenever the store changes. The messages are the ones the chat shows as deleted
    /// or can show with their earlier text, so the count matches what is on screen.
    public func hiddenContent(account: Account, peerId: PeerId) -> Signal<AstraHiddenChatContent, NoError> {
        let postbox = account.postbox
        let accountPeerId = account.peerId
        let read: () -> Signal<AstraHiddenChatContent, NoError> = {
            return Signal<([AstraHiddenEvent], [MessageId]), NoError> { subscriber in
                self.queue.async {
                    subscriber.putNext((self.readHiddenEvents(peerId: peerId), self.readHiddenMessageIds(peerId: peerId)))
                    subscriber.putCompletion()
                }
                return EmptyDisposable
            }
            |> mapToSignal { events, ids -> Signal<AstraHiddenChatContent, NoError> in
                return postbox.transaction { transaction -> [Message] in
                    return Set(ids).compactMap { transaction.getMessage($0) }
                }
                |> map { messages -> AstraHiddenChatContent in
                    let hidden = messages.filter { message in
                        return self.isHiddenContent(message: message, accountPeerId: accountPeerId)
                    }
                    return AstraHiddenChatContent(messages: hidden.map { $0.index }.sorted(), events: events)
                }
            }
        }
        return (read() |> then(self.changesPipe.signal() |> mapToSignal { _ in read() }))
        |> distinctUntilChanged
    }

    /// Whether the message stays bright while the chat shows what it hides: it was deleted, or someone else edited it and
    /// its earlier text is saved.
    public func isHiddenContent(message: Message, accountPeerId: PeerId) -> Bool {
        if message.astraDeletedAt != nil {
            return true
        }
        return message.effectivelyIncoming(accountPeerId) && self.previousText(message: message) != nil
    }
}
