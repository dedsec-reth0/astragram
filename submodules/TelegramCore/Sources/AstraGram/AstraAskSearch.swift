import Foundation
import Postbox
import SwiftSignalKit
internal import sqlcipher

/// One message that may answer an `AstraAskQuestion`.
public struct AstraAskResult: Equatable {
    public enum Source: Int32 {
        case text = 0
        /// What was said in a voice or a round video message.
        case voice = 1
        /// What is written on a photo.
        case photo = 2
    }

    public let messageId: MessageId
    public let source: Source
    public let chatTitle: String
    public let authorName: String
    public let isOutgoing: Bool
    public let text: String
    public let timestamp: Int32
    public let score: Double
    /// The date, the address or the number itself; nil when the message only speaks of it.
    public let span: String?
    /// The message is a wish on the day asked about: its own date is the answer.
    public let isWish: Bool
}

/// The text of a voice message or a photo, read on this device (`AstraAskReader`), so that it can be asked about.
public struct AstraReadText: Equatable {
    public let messageId: MessageId
    public let source: AstraAskResult.Source
    public let chatTitle: String
    public let authorName: String
    public let isOutgoing: Bool
    public let timestamp: Int32
    public let text: String

    public init(message: Message, source: AstraAskResult.Source, text: String) {
        self.init(messageId: message.id, source: source, chatTitle: message.peers[message.id.peerId]?.debugDisplayTitle ?? "", authorName: message.author?.debugDisplayTitle ?? "", isOutgoing: !message.flags.contains(.Incoming), timestamp: message.timestamp, text: text)
    }

    init(messageId: MessageId, source: AstraAskResult.Source, chatTitle: String, authorName: String, isOutgoing: Bool, timestamp: Int32, text: String) {
        self.messageId = messageId
        self.source = source
        self.chatTitle = chatTitle
        self.authorName = authorName
        self.isOutgoing = isOutgoing
        self.timestamp = timestamp
        self.text = text
    }
}

/// Finds the messages that answer a question: among those on this device, through Telegram's own search, and in what was
/// read from voice messages and photos. Nothing goes anywhere but to Telegram, as with its usual search.
public enum AstraAskSearch {
    /// One thing after another: on a concurrent queue a signal's end can overtake its value, and the value is lost.
    private static let queue = Queue(name: "org.astragram.AskSearch")
    private static let maxResults = 30
    /// Of one chat asked about, and of each of many.
    private static let messagesOfOneChat = 4000
    private static let messagesOfEach = 250
    private static let maxChats = 50
    private static let maxNamedChats = 4

    private struct Chat {
        let id: PeerId
        let question: AstraAskQuestion
    }

    /// The first answer comes from the device, the next ones as Telegram answers; the last has `isFinal`. `peerId`: only
    /// that chat. `excluded`: locked and hidden chats, never looked into.
    public static func results(account: Account, question: AstraAskQuestion, peerId: PeerId?, excluded: Set<PeerId>) -> Signal<(results: [AstraAskResult], isFinal: Bool), NoError> {
        return self.chats(account: account, question: question, peerId: peerId, excluded: excluded)
        |> mapToSignal { chats, isEverywhere -> Signal<(results: [AstraAskResult], isFinal: Bool), NoError> in
            let local = self.local(account: account, chats: chats, limit: isEverywhere ? self.messagesOfEach : self.messagesOfOneChat)
            let read = AstraMessageStore.forAccount(account).askTexts()
            |> map { texts -> [AstraAskResult] in
                let questions = Dictionary(chats.map { ($0.id, $0.question) }, uniquingKeysWith: { first, _ in first })
                return texts.compactMap { text in
                    guard !excluded.contains(text.messageId.peerId), let question = questions[text.messageId.peerId] ?? (isEverywhere ? question : nil) else {
                        return nil
                    }
                    return self.result(question: question, text: text, isBroadcast: false)
                }
            }
            var remote: [Signal<[AstraAskResult], NoError>] = []
            if isEverywhere {
                for query in question.queries {
                    remote.append(self.search(account: account, location: .general(scope: .everywhere, groupId: nil, tags: nil, minDate: nil, maxDate: nil, folderId: nil, communityId: nil), query: query, question: question, excluded: excluded))
                }
            } else {
                for chat in chats where chat.id.namespace != Namespaces.Peer.SecretChat {
                    // Several chats of the same name share the requests.
                    for query in chat.question.queries.prefix(chats.count == 1 ? 6 : 3) {
                        remote.append(self.search(account: account, location: .peer(peerId: chat.id, fromId: nil, tags: nil, reactions: nil, threadId: nil, minDate: nil, maxDate: nil), query: query, question: chat.question, excluded: excluded))
                    }
                }
            }
            return combineLatest(queue: self.queue, [local, read])
            |> take(1)
            |> mapToSignal { found -> Signal<(results: [AstraAskResult], isFinal: Bool), NoError> in
                let near = found.flatMap { $0 }
                if remote.isEmpty {
                    return .single((results: self.best(near), isFinal: true))
                }
                return .single((results: self.best(near), isFinal: false))
                |> then(combineLatest(queue: self.queue, remote)
                |> take(1)
                |> map { far -> (results: [AstraAskResult], isFinal: Bool) in
                    return (results: self.best(near + far.flatMap { $0 }), isFinal: true)
                })
            }
        }
    }

    /// The chats to look into, each with the question as asked there. A chat named in the question ("у Вани") is the only
    /// one looked into; else all, the latest first.
    private static func chats(account: Account, question: AstraAskQuestion, peerId: PeerId?, excluded: Set<PeerId>) -> Signal<([Chat], Bool), NoError> {
        return account.postbox.transaction { transaction -> ([Chat], Bool) in
            if let peerId {
                guard !excluded.contains(peerId) else {
                    return ([], false)
                }
                return ([Chat(id: peerId, question: question.inside(title: transaction.getPeer(peerId)?.debugDisplayTitle ?? ""))], false)
            }
            var peers: [(peer: Peer, timestamp: Int32)] = []
            for groupId in [PeerGroupId.root, Namespaces.PeerGroup.archive] {
                for peer in transaction.getChatListPeers(groupId: groupId, filterPredicate: nil, additionalFilter: nil) where !excluded.contains(peer.id) {
                    if let index = transaction.getTopPeerMessageIndex(peerId: peer.id, namespace: Namespaces.Message.Cloud) {
                        peers.append((peer, index.timestamp))
                    }
                }
            }
            peers.sort(by: { $0.timestamp > $1.timestamp })
            // People first: "у Вани" is the chat with them, not a group with the name in its title.
            let isPerson: (Peer) -> Bool = { ($0 as? TelegramUser)?.botInfo == nil && $0 is TelegramUser }
            let named = peers.map { $0.peer }.filter { !self.isBroadcast($0) && question.isNamed($0.debugDisplayTitle) }
            let people = named.filter(isPerson)
            let chosen = (people.isEmpty ? named : people).prefix(self.maxNamedChats)
            if !chosen.isEmpty {
                let chats = chosen.map { Chat(id: $0.id, question: question.inside(title: $0.debugDisplayTitle)) }.filter { !$0.question.isEmpty }
                if !chats.isEmpty {
                    return (chats, false)
                }
            }
            return (peers.map { $0.peer }.filter { !self.isBroadcast($0) }.prefix(self.maxChats).map { Chat(id: $0.id, question: question) }, true)
        }
    }

    private static func isBroadcast(_ peer: Peer?) -> Bool {
        if let channel = peer as? TelegramChannel, case .broadcast = channel.info {
            return true
        }
        return false
    }

    /// The messages already on the device, whatever form their words have. A chat at a time, so that the database is not
    /// held for long.
    private static func local(account: Account, chats: [Chat], limit: Int) -> Signal<[AstraAskResult], NoError> {
        return combineLatest(queue: self.queue, chats.map { chat -> Signal<[AstraAskResult], NoError> in
            return account.postbox.transaction { transaction -> [Message] in
                var messages: [Message] = []
                transaction.scanTopMessages(peerId: chat.id, namespace: chat.id.namespace == Namespaces.Peer.SecretChat ? Namespaces.Message.SecretIncoming : Namespaces.Message.Cloud, limit: limit, { message in
                    messages.append(message)
                    return messages.count < limit
                })
                return messages
            }
            |> deliverOn(self.queue)
            |> map { messages -> [AstraAskResult] in
                return messages.compactMap { self.result(question: chat.question, message: $0) }
            }
        })
        |> map { found -> [AstraAskResult] in
            return found.flatMap { $0 }
        }
    }

    private static func search(account: Account, location: SearchMessagesLocation, query: String, question: AstraAskQuestion, excluded: Set<PeerId>) -> Signal<[AstraAskResult], NoError> {
        return _internal_searchMessages(account: account, location: location, query: query, state: nil, centerId: nil, limit: 100)
        |> take(1)
        |> map { result, _ -> [AstraAskResult] in
            return result.messages.filter { !excluded.contains($0.id.peerId) }.compactMap { self.result(question: question, message: $0) }
        }
        // Offline, what the device has is shown.
        |> timeout(12.0, queue: self.queue, alternate: .single([]))
    }

    private static func result(question: AstraAskQuestion, message: Message) -> AstraAskResult? {
        if message.containsSecretMedia {
            return nil
        }
        var source = AstraAskResult.Source.text
        var text = AstraDoubleBottom.visible(message.text)
        if text.isEmpty, let transcription = message.attributes.first(where: { $0 is AudioTranscriptionMessageAttribute }) as? AudioTranscriptionMessageAttribute, !transcription.isPending {
            source = .voice
            text = transcription.text
        }
        return self.result(question: question, text: AstraReadText(message: message, source: source, text: text), isBroadcast: self.isBroadcast(message.peers[message.id.peerId]))
    }

    private static func result(question: AstraAskQuestion, text: AstraReadText, isBroadcast: Bool) -> AstraAskResult? {
        let isWish = question.isWish(text.text)
        guard let answer = question.answer(in: text.text) else {
            return nil
        }
        var score = answer.score
        // A wish without a date in it: the day it was sent says it.
        if isWish && answer.span == nil {
            score += 0.4
        }
        // A channel's post is seldom what someone means by "my chats".
        if isBroadcast {
            score *= 0.5
        }
        return AstraAskResult(messageId: text.messageId, source: text.source, chatTitle: text.chatTitle, authorName: text.authorName, isOutgoing: text.isOutgoing, text: text.text, timestamp: text.timestamp, score: score, span: answer.span, isWish: isWish && answer.span == nil)
    }

    /// One result per message, the best first, and of equal ones the latest.
    static func best(_ results: [AstraAskResult]) -> [AstraAskResult] {
        var byId: [MessageId: AstraAskResult] = [:]
        for result in results {
            if let current = byId[result.messageId], current.score >= result.score {
                continue
            }
            byId[result.messageId] = result
        }
        let sorted = byId.values.sorted(by: { lhs, rhs in
            if abs(lhs.score - rhs.score) > 0.001 {
                return lhs.score > rhs.score
            }
            return lhs.timestamp == rhs.timestamp ? lhs.messageId > rhs.messageId : lhs.timestamp > rhs.timestamp
        })
        guard let top = sorted.first else {
            return []
        }
        // Beside a good answer the chance ones only distract.
        return Array(sorted.filter { $0.score >= top.score * 0.4 }.prefix(self.maxResults))
    }
}

extension AstraMessageStore {
    func createAskTable() {
        self.execute("""
            CREATE TABLE IF NOT EXISTS ask_texts (
                peer_id INTEGER NOT NULL,
                namespace INTEGER NOT NULL,
                message_id INTEGER NOT NULL,
                source INTEGER NOT NULL,
                chat_title TEXT NOT NULL,
                author_name TEXT NOT NULL,
                is_outgoing INTEGER NOT NULL,
                timestamp INTEGER NOT NULL,
                text TEXT NOT NULL,
                PRIMARY KEY(peer_id, namespace, message_id)
            )
            """)
    }

    /// Keeps what was read; an empty text too, so that the message is not read again.
    public func saveAskText(_ text: AstraReadText) {
        self.queue.async {
            guard let statement = self.prepare("INSERT OR REPLACE INTO ask_texts (peer_id, namespace, message_id, source, chat_title, author_name, is_outgoing, timestamp, text) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?)") else {
                return
            }
            sqlite3_bind_int64(statement, 1, text.messageId.peerId.toInt64())
            sqlite3_bind_int(statement, 2, text.messageId.namespace)
            sqlite3_bind_int(statement, 3, text.messageId.id)
            sqlite3_bind_int(statement, 4, text.source.rawValue)
            self.bind(statement, 5, text.chatTitle)
            self.bind(statement, 6, text.authorName)
            sqlite3_bind_int(statement, 7, text.isOutgoing ? 1 : 0)
            sqlite3_bind_int(statement, 8, text.timestamp)
            self.bind(statement, 9, text.text)
            let _ = sqlite3_step(statement)
            sqlite3_finalize(statement)
        }
    }

    /// Everything read so far, those without any text left out.
    func askTexts() -> Signal<[AstraReadText], NoError> {
        return Signal { subscriber in
            self.queue.async {
                var result: [AstraReadText] = []
                if let statement = self.prepare("SELECT peer_id, namespace, message_id, source, chat_title, author_name, is_outgoing, timestamp, text FROM ask_texts WHERE text != ''") {
                    while sqlite3_step(statement) == SQLITE_ROW {
                        result.append(AstraReadText(
                            messageId: MessageId(peerId: PeerId(sqlite3_column_int64(statement, 0)), namespace: sqlite3_column_int(statement, 1), id: sqlite3_column_int(statement, 2)),
                            source: AstraAskResult.Source(rawValue: sqlite3_column_int(statement, 3)) ?? .text,
                            chatTitle: self.columnString(statement, 4) ?? "",
                            authorName: self.columnString(statement, 5) ?? "",
                            isOutgoing: sqlite3_column_int(statement, 6) != 0,
                            timestamp: sqlite3_column_int(statement, 7),
                            text: self.columnString(statement, 8) ?? ""
                        ))
                    }
                    sqlite3_finalize(statement)
                }
                subscriber.putNext(result)
                subscriber.putCompletion()
            }
            return EmptyDisposable
        }
    }

    /// The messages already read.
    public func askReadIds() -> Signal<Set<MessageId>, NoError> {
        return Signal { subscriber in
            self.queue.async {
                var result = Set<MessageId>()
                if let statement = self.prepare("SELECT peer_id, namespace, message_id FROM ask_texts") {
                    while sqlite3_step(statement) == SQLITE_ROW {
                        result.insert(MessageId(peerId: PeerId(sqlite3_column_int64(statement, 0)), namespace: sqlite3_column_int(statement, 1), id: sqlite3_column_int(statement, 2)))
                    }
                    sqlite3_finalize(statement)
                }
                subscriber.putNext(result)
                subscriber.putCompletion()
            }
            return EmptyDisposable
        }
    }

    public func clearAskTexts() {
        self.queue.async {
            self.execute("DELETE FROM ask_texts")
        }
    }
}

extension AstraAskSearch {
    /// The chats whose voice messages and photos are read when no one chat is asked about: with people and with oneself,
    /// the latest first.
    public static func peersToRead(account: Account, excluded: Set<PeerId>, limit: Int) -> Signal<[PeerId], NoError> {
        return account.postbox.transaction { transaction -> [PeerId] in
            var peers: [(id: PeerId, timestamp: Int32)] = []
            for groupId in [PeerGroupId.root, Namespaces.PeerGroup.archive] {
                for peer in transaction.getChatListPeers(groupId: groupId, filterPredicate: nil, additionalFilter: nil) {
                    guard let user = peer as? TelegramUser, user.botInfo == nil, !user.isDeleted, !excluded.contains(user.id), let index = transaction.getTopPeerMessageIndex(peerId: user.id, namespace: Namespaces.Message.Cloud) else {
                        continue
                    }
                    peers.append((user.id, index.timestamp))
                }
            }
            return Array(peers.sorted(by: { $0.timestamp > $1.timestamp }).prefix(limit).map { $0.id })
        }
    }
}
