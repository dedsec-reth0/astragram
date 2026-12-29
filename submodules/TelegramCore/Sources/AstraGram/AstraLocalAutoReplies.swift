import Foundation
import Postbox
import SwiftSignalKit
internal import TelegramApi

/// AstraGram: the greeting and away messages of "Telegram Business" with Local Premium. Telegram's server sends them only
/// for real Premium, so here the app does, while it runs, from the quick replies kept on this device.
///
/// What goes out is an ordinary message of the account to a real person, so everything unsure means "do not send":
/// `AstraLocalBusiness.isLocal` is asked right before sending (with real Premium the server answers, and a second answer
/// from here would be a duplicate), and the server is asked first what was in the chat before.
final class AstraLocalAutoReplies {
    enum Kind: String, CaseIterable {
        case greeting
        case away
    }

    /// A message that came while the app was not running is still greeted within a day, but "I am away" would be old news.
    static func maxAge(_ kind: Kind) -> Int32 {
        switch kind {
        case .greeting:
            return 24 * 60 * 60
        case .away:
            return 10 * 60
        }
    }

    /// An away message goes to a chat once in this time, so that two accounts that are both away do not answer each other.
    static let awayPause: Int32 = 12 * 60 * 60

    // MARK: The rules

    static func includes(_ recipients: TelegramBusinessRecipients, peerId: PeerId, isContact: Bool, isNewChat: Bool) -> Bool {
        if recipients.excludePeers.contains(peerId) {
            return false
        }
        let isListed = recipients.additionalPeers.contains(peerId)
            || recipients.categories.contains(isContact ? .contacts : .nonContacts)
            || recipients.categories.contains(isNewChat ? .newChats : .existingChats)
        return recipients.exclude ? !isListed : isListed
    }

    /// Whether `timestamp` is within the hours, which count the week's minutes from Monday in the business's time zone.
    static func isOpen(_ hours: TelegramBusinessHours, at timestamp: Int32) -> Bool {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: hours.timezoneId) ?? TimeZone.current
        let components = calendar.dateComponents([.weekday, .hour, .minute], from: Date(timeIntervalSince1970: Double(timestamp)))
        let day = ((components.weekday ?? 2) + 5) % 7
        let minute = day * 24 * 60 + (components.hour ?? 0) * 60 + (components.minute ?? 0)
        let open = hours.weekMinuteSet()
        // Sunday's night hours run on past the end of the week.
        return open.contains(minute) || open.contains(minute + 7 * 24 * 60)
    }

    static func isAway(_ schedule: TelegramBusinessAwayMessage.Schedule, hours: TelegramBusinessHours?, at timestamp: Int32) -> Bool {
        switch schedule {
        case .always:
            return true
        case .outsideWorkingHours:
            // Without hours there is nothing to be outside of.
            guard let hours else {
                return false
            }
            return !self.isOpen(hours, at: timestamp)
        case let .custom(beginTimestamp, endTimestamp):
            return timestamp >= beginTimestamp && timestamp < endTimestamp
        }
    }

    // MARK: What was sent

    private static func sentKey(_ kind: Kind, _ accountPeerId: PeerId) -> String {
        return "astragram.localPremium.autoReply.\(kind.rawValue).\(accountPeerId.toInt64())"
    }

    private static func lastSent(_ kind: Kind, accountPeerId: PeerId, peerId: PeerId) -> Int32? {
        let sent = UserDefaults.standard.dictionary(forKey: self.sentKey(kind, accountPeerId))
        return (sent?["\(peerId.toInt64())"] as? Int).flatMap { Int32(exactly: $0) }
    }

    private static func markSent(_ kind: Kind, accountPeerId: PeerId, peerId: PeerId, at timestamp: Int32) {
        let key = self.sentKey(kind, accountPeerId)
        // Longer than any pause between two greetings of one chat (28 days).
        let expired = Int(timestamp) - 60 * 24 * 60 * 60
        var sent = (UserDefaults.standard.dictionary(forKey: key) ?? [:]).filter { ($0.value as? Int ?? 0) > expired }
        sent["\(peerId.toInt64())"] = Int(timestamp)
        UserDefaults.standard.set(sent, forKey: key)
    }

    static func forget(accountPeerId: PeerId) {
        for kind in Kind.allCases {
            UserDefaults.standard.removeObject(forKey: self.sentKey(kind, accountPeerId))
        }
    }

    // MARK: Deciding

    struct Reply: Equatable {
        let kind: Kind
        let shortcutId: Int32
        /// The message that is answered.
        let messageId: MessageId
        /// For a greeting: the chat must have been quiet since this time.
        let quietSince: Int32?
        let recipients: TelegramBusinessRecipients
        let isContact: Bool

        /// The last word: `previousTimestamp` is the server's time of the message before the answered one, nil if there
        /// is none and the chat is new.
        func isAllowed(previousTimestamp: Int32?) -> Bool {
            if let quietSince = self.quietSince, let previousTimestamp, previousTimestamp >= quietSince {
                return false
            }
            return AstraLocalAutoReplies.includes(self.recipients, peerId: self.messageId.peerId, isContact: self.isContact, isNewChat: previousTimestamp == nil)
        }
    }

    /// "Joined Telegram" does not make a conversation.
    private static func isConversation(_ message: Message) -> Bool {
        return !message.media.contains(where: { ($0 as? TelegramMediaAction)?.action == .peerJoined })
    }

    /// What to answer the message `id` with, as far as this device knows. Part of the chat's history may be missing here,
    /// so an old friend can look like a new chat: `Reply.isAllowed` decides with the server's answer.
    static func replies(transaction: Transaction, accountPeerId: PeerId, id: MessageId, timestamp: Int32, inForeground: Bool) -> [Reply] {
        guard AstraLocalBusiness.isLocal(transaction: transaction, accountPeerId: accountPeerId) else {
            return []
        }
        let peerId = id.peerId
        guard peerId.namespace == Namespaces.Peer.CloudUser, peerId != accountPeerId, id.namespace == Namespaces.Message.Cloud else {
            return []
        }
        // Telegram's own account writes login codes there.
        guard let user = transaction.getPeer(peerId) as? TelegramUser, user.botInfo == nil, !user.isDeleted, !user.flags.contains(.isSupport), peerId.id._internalGetInt64Value() != 777000 else {
            return []
        }
        if let cachedData = transaction.getPeerCachedData(peerId: peerId) as? CachedUserData, cachedData.isBlocked {
            return []
        }
        guard let message = transaction.getMessage(id), message.flags.contains(.Incoming), message.author?.id == peerId, !message.media.contains(where: { $0 is TelegramMediaAction }) else {
            return []
        }

        let greeting: TelegramBusinessGreetingMessage? = AstraLocalBusiness.shown(over: nil, field: .greeting, accountPeerId: accountPeerId)
        let away: TelegramBusinessAwayMessage? = AstraLocalBusiness.shown(over: nil, field: .away, accountPeerId: accountPeerId)
        if greeting == nil && away == nil {
            return []
        }

        var isAnswered = false
        var previousTimestamp: Int32?
        for namespace in [Namespaces.Message.Cloud, Namespaces.Message.Local] {
            transaction.scanTopMessages(peerId: peerId, namespace: namespace, limit: 100, { other in
                if other.id == id {
                    return true
                }
                if other.index > message.index {
                    if !other.flags.contains(.Incoming) {
                        isAnswered = true
                    }
                } else if self.isConversation(other) {
                    previousTimestamp = max(previousTimestamp ?? 0, other.timestamp)
                }
                return true
            })
        }
        if isAnswered {
            return []
        }

        let isContact = transaction.isPeerContact(peerId: peerId)
        let age = timestamp - message.timestamp
        var result: [Reply] = []
        if let greeting, AstraLocalQuickReplies.isLocal(greeting.shortcutId), age <= self.maxAge(.greeting) {
            let quietSince = message.timestamp - Int32(clamping: greeting.inactivityDays * 24 * 60 * 60)
            let wasQuiet = (previousTimestamp ?? 0) < quietSince && (self.lastSent(.greeting, accountPeerId: accountPeerId, peerId: peerId) ?? 0) < quietSince
            if wasQuiet {
                result.append(Reply(kind: .greeting, shortcutId: greeting.shortcutId, messageId: id, quietSince: quietSince, recipients: greeting.recipients, isContact: isContact))
            }
        }
        if let away, AstraLocalQuickReplies.isLocal(away.shortcutId), age <= self.maxAge(.away), !(away.sendWhenOffline && inForeground) {
            let hours: TelegramBusinessHours? = AstraLocalBusiness.shown(over: nil, field: .hours, accountPeerId: accountPeerId)
            let isPaused = self.lastSent(.away, accountPeerId: accountPeerId, peerId: peerId).flatMap { timestamp - $0 < self.awayPause } ?? false
            if !isPaused && self.isAway(away.schedule, hours: hours, at: timestamp) {
                result.append(Reply(kind: .away, shortcutId: away.shortcutId, messageId: id, quietSince: nil, recipients: away.recipients, isContact: isContact))
            }
        }
        return result
    }

    /// The messages of `reply`, which counts as sent from here on.
    static func take(transaction: Transaction, accountPeerId: PeerId, reply: Reply, timestamp: Int32) -> [EnqueueMessage] {
        let messages = AstraLocalQuickReplies.messagesToSend(transaction: transaction, accountPeerId: accountPeerId, shortcutId: reply.shortcutId)
        if !messages.isEmpty {
            self.markSent(reply.kind, accountPeerId: accountPeerId, peerId: reply.messageId.peerId, at: timestamp)
        }
        return messages
    }

    // MARK: Sending

    private let disposable = MetaDisposable()

    init(account: Account) {
        // The state manager's signals keep the account only weakly, and so does this.
        self.disposable.set((account.stateManager.astraIncomingMessageIds
        |> mapToQueue { [weak account] ids -> Signal<Never, NoError> in
            guard let account else {
                return .complete()
            }
            return AstraLocalAutoReplies.answer(account: account, ids: ids)
        }).start())
    }

    deinit {
        self.disposable.dispose()
    }

    private static func answer(account: Account, ids: [MessageId]) -> Signal<Never, NoError> {
        // An album or several messages at once are one arrival: the first of them is answered.
        var first: [PeerId: MessageId] = [:]
        for id in ids where id.peerId.namespace == Namespaces.Peer.CloudUser {
            if let current = first[id.peerId], current.id <= id.id {
                continue
            }
            first[id.peerId] = id
        }
        guard !first.isEmpty, AstraGramSettings.current.localPremium else {
            return .complete()
        }
        let accountPeerId = account.peerId
        let postbox = account.postbox
        return account.applicationInForeground.get()
        |> SwiftSignalKit.take(1)
        |> mapToSignal { inForeground -> Signal<[Reply], NoError> in
            return postbox.transaction { transaction -> [Reply] in
                let timestamp = Int32(Date().timeIntervalSince1970)
                return first.values.sorted().flatMap { id in
                    return self.replies(transaction: transaction, accountPeerId: accountPeerId, id: id, timestamp: timestamp, inForeground: inForeground)
                }
            }
        }
        |> mapToSignal { [weak account] replies -> Signal<Never, NoError> in
            guard let account else {
                return .complete()
            }
            var result: Signal<Never, NoError> = .complete()
            for reply in replies {
                result = result |> then(self.send(account: account, reply: reply))
            }
            return result
        }
    }

    private static func send(account: Account, reply: Reply) -> Signal<Never, NoError> {
        let accountPeerId = account.peerId
        let peerId = reply.messageId.peerId
        return self.isAllowed(account: account, reply: reply)
        |> mapToSignal { isAllowed -> Signal<Never, NoError> in
            guard isAllowed else {
                return .complete()
            }
            return account.postbox.transaction { transaction -> [EnqueueMessage] in
                guard AstraLocalBusiness.isLocal(transaction: transaction, accountPeerId: accountPeerId) else {
                    return []
                }
                return self.take(transaction: transaction, accountPeerId: accountPeerId, reply: reply, timestamp: Int32(Date().timeIntervalSince1970))
            }
            |> mapToSignal { messages -> Signal<Never, NoError> in
                if messages.isEmpty {
                    return .complete()
                }
                // With "Send via schedule" the reply does not show the account online either.
                return astraEnqueueMessagesViaSchedule(account: account, peerId: peerId, messages: messages)
                |> ignoreValues
            }
        }
    }

    /// Asks the server for the message before the answered one. No answer means that nothing is sent.
    private static func isAllowed(account: Account, reply: Reply) -> Signal<Bool, NoError> {
        return account.postbox.transaction { transaction -> Api.InputPeer? in
            return transaction.getPeer(reply.messageId.peerId).flatMap(apiInputPeer)
        }
        |> mapToSignal { inputPeer -> Signal<Bool, NoError> in
            guard let inputPeer else {
                return .single(false)
            }
            return account.network.request(Api.functions.messages.getHistory(peer: inputPeer, offsetId: reply.messageId.id, offsetDate: 0, addOffset: 0, limit: 1, maxId: 0, minId: 0, hash: 0))
            |> map { result -> Bool in
                let messages: [Api.Message]
                switch result {
                case let .messages(data):
                    messages = data.messages
                case let .messagesSlice(data):
                    messages = data.messages
                case .channelMessages, .messagesNotModified:
                    return false
                }
                let previousTimestamp = messages.compactMap { message -> Int32? in
                    if case let .messageService(data) = message, case .messageActionContactSignUp = data.action {
                        return nil
                    }
                    return message.timestamp
                }.max()
                return reply.isAllowed(previousTimestamp: previousTimestamp)
            }
            |> `catch` { _ -> Signal<Bool, NoError> in
                return .single(false)
            }
            |> timeout(20.0, queue: Queue.concurrentDefaultQueue(), alternate: .single(false))
        }
    }
}
