import Foundation
import Postbox
import SwiftSignalKit

/// AstraGram: "Telegram Business" with Local Premium. The server takes the business settings only from real Premium, so
/// what is set up in the business screens is kept on this device and put over what the server sends for the account.
/// All of it goes through `isLocal`: an account with real Premium is Telegram's alone, nothing here is read or written
/// for it.
enum AstraLocalBusiness {
    enum Field: String, CaseIterable {
        case hours
        case location
        case greeting
        case away
        case intro
        case connectedBot
    }

    /// Whether the account's business settings live on this device: Local Premium is on and the server gives no Premium.
    /// An account that is not loaded yet counts as the server's.
    static func isLocal(transaction: Transaction, accountPeerId: PeerId) -> Bool {
        guard let user = transaction.getPeer(accountPeerId) as? TelegramUser else {
            return false
        }
        return AstraLocalPremium.isLocalOnly(user)
    }

    // MARK: The settings

    private static func key(_ field: Field, _ accountPeerId: PeerId) -> String {
        return "astragram.localPremium.business.\(field.rawValue).\(accountPeerId.toInt64())"
    }

    /// Keeps `value` (nil: turned off) as the account's `field`.
    static func keep<T: Codable>(_ value: T?, field: Field, accountPeerId: PeerId) {
        let data = value.flatMap { CodableEntry($0)?.data } ?? Data()
        UserDefaults.standard.set(data, forKey: self.key(field, accountPeerId))
    }

    /// What is kept for `field`, or `server` if nothing was set up here.
    static func shown<T: Codable>(over server: T?, field: Field, accountPeerId: PeerId) -> T? {
        guard let data = UserDefaults.standard.data(forKey: self.key(field, accountPeerId)) else {
            return server
        }
        if data.isEmpty {
            return nil
        }
        return CodableEntry(data: data).get(T.self)
    }

    static func forget(accountPeerId: PeerId) {
        for field in Field.allCases {
            UserDefaults.standard.removeObject(forKey: self.key(field, accountPeerId))
        }
    }

    /// `remote` is what Telegram's own code sends after changing the cached data. With Local Premium `value` is kept
    /// here instead, and nothing is sent.
    static func apply<T: Codable>(_ value: T?, field: Field, account: Account, remote: Signal<Never, NoError>) -> Signal<Never, NoError> {
        let accountPeerId = account.peerId
        return account.postbox.transaction { transaction -> Bool in
            guard self.isLocal(transaction: transaction, accountPeerId: accountPeerId) else {
                return false
            }
            self.keep(value, field: field, accountPeerId: accountPeerId)
            return true
        }
        |> mapToSignal { kept -> Signal<Never, NoError> in
            return kept ? .complete() : remote
        }
    }

    // MARK: Links to the chat

    /// Marks a link made here, and tells such links apart: Telegram ignores a parameter it does not know.
    private static let linkParameter = "l"

    /// A link that opens the chat with `message` typed in. Telegram makes its business links only for Premium, but the
    /// text in a username's link does the same and works for everyone. Nil: the account has no username.
    static func link(username: String?, message: String, id: String) -> String? {
        guard let username, !username.isEmpty else {
            return nil
        }
        var components = URLComponents()
        components.scheme = "https"
        components.host = "t.me"
        components.path = "/\(username)"
        components.queryItems = [URLQueryItem(name: "text", value: message), URLQueryItem(name: self.linkParameter, value: id)]
        // A plus would be read as a space.
        components.percentEncodedQuery = components.percentEncodedQuery?.replacingOccurrences(of: "+", with: "%2B")
        return components.url?.absoluteString
    }

    /// The id of a link made here; nil for Telegram's own.
    static func linkId(_ url: String) -> String? {
        guard let components = URLComponents(string: url), components.host == "t.me", let items = components.queryItems, items.contains(where: { $0.name == "text" }) else {
            return nil
        }
        return items.first(where: { $0.name == self.linkParameter })?.value
    }

    /// The address a link has once its text is `message`: a link made here carries the text, Telegram's own do not change.
    static func linkUrl(_ url: String, message: String) -> String {
        guard let id = self.linkId(url), let path = URLComponents(string: url)?.path else {
            return url
        }
        return self.link(username: String(path.dropFirst()), message: message, id: id) ?? url
    }

    /// The username the server knows the account by.
    private static func username(transaction: Transaction, accountPeerId: PeerId) -> String? {
        guard let user = transaction.getPeer(accountPeerId) as? TelegramUser else {
            return nil
        }
        return user.usernames.first(where: { $0.flags.contains(.isActive) })?.username ?? user.username
    }

    /// Makes a link here (`url` nil) or changes the one with `url`. Nil: the account's links are the server's.
    static func updateLink(transaction: Transaction, accountPeerId: PeerId, url: String?, message: String, entities: [MessageTextEntity], title: String?) -> Result<TelegramBusinessChatLinks.Link, AddBusinessChatLinkError>? {
        guard self.isLocal(transaction: transaction, accountPeerId: accountPeerId) else {
            return nil
        }
        let id: String
        if let url {
            guard let currentId = self.linkId(url) else {
                return nil
            }
            id = currentId
        } else {
            id = String(UInt32.random(in: 1 ... UInt32.max), radix: 36)
        }
        guard let updatedUrl = self.link(username: self.username(transaction: transaction, accountPeerId: accountPeerId), message: message, id: id) else {
            return .failure(.usernameRequired)
        }
        let link = TelegramBusinessChatLinks.Link(url: updatedUrl, message: message, entities: entities, title: title, viewCount: 0)
        _internal_updateBusinessChatLinks(transaction: transaction, { list in
            var list = list
            if let index = list.firstIndex(where: { self.linkId($0.url) == id }) {
                list[index] = link
            } else {
                list.append(link)
            }
            return list
        })
        return .success(link)
    }

    /// The links the server sent, with the ones made here after them.
    static func mergedLinks(server: [TelegramBusinessChatLinks.Link], current: [TelegramBusinessChatLinks.Link]) -> [TelegramBusinessChatLinks.Link] {
        return server + current.filter { self.linkId($0.url) != nil }
    }
}

/// AstraGram: quick replies with Local Premium. The server stores them only for real Premium, so here they are the
/// account's own messages in the same place of the database, under ids that the server never gives.
enum AstraLocalQuickReplies {
    /// Telegram counts an account's quick replies and their messages from 1.
    static let firstId: Int32 = 1_000_000_000

    static func isLocal(_ shortcutId: Int32) -> Bool {
        return shortcutId >= self.firstId
    }

    static func isLocal(_ message: Message) -> Bool {
        return message.id.namespace == Namespaces.Message.QuickReplyCloud && message.id.id >= self.firstId
    }

    private static func state(_ transaction: Transaction) -> QuickReplyMessageShortcutsState {
        return transaction.getPreferencesEntry(key: PreferencesKeys.shortcutMessages())?.get(QuickReplyMessageShortcutsState.self) ?? QuickReplyMessageShortcutsState(shortcuts: [])
    }

    /// `messages` being sent, with the quick replies among them stored as already saved ones when they are kept here.
    static func settled(transaction: Transaction, accountPeerId: PeerId, messages: [StoreMessage]) -> [StoreMessage] {
        guard messages.contains(where: { $0.attributes.contains(where: { $0 is OutgoingQuickReplyMessageAttribute }) }) else {
            return messages
        }
        guard AstraLocalBusiness.isLocal(transaction: transaction, accountPeerId: accountPeerId) else {
            return messages
        }

        var state = self.state(transaction)
        var nextMessageId = max(self.firstId, (transaction.getTopPeerMessageId(peerId: accountPeerId, namespace: Namespaces.Message.QuickReplyCloud)?.id ?? 0) + 1)
        let timestamp = Int32(Date().timeIntervalSince1970)

        let result = messages.map { message -> StoreMessage in
            guard case let .Partial(peerId, _) = message.id, peerId == accountPeerId, let reply = message.attributes.first(where: { $0 is OutgoingQuickReplyMessageAttribute }) as? OutgoingQuickReplyMessageAttribute else {
                return message
            }
            let shortcutId: Int32
            if let threadId = message.threadId {
                shortcutId = Int32(clamping: threadId)
                // A quick reply of the server's (an account whose Premium ended): not ours to add to.
                if !self.isLocal(shortcutId) {
                    return message
                }
            } else if let current = state.shortcuts.first(where: { $0.shortcut == reply.shortcut }) {
                shortcutId = current.id
                if !self.isLocal(shortcutId) {
                    return message
                }
            } else {
                shortcutId = max(self.firstId, (state.shortcuts.map(\.id).max() ?? 0) + 1)
            }
            if !state.shortcuts.contains(where: { $0.id == shortcutId }) {
                state.shortcuts.append(QuickReplyMessageShortcut(id: shortcutId, shortcut: reply.shortcut))
            }

            let id = MessageId(peerId: accountPeerId, namespace: Namespaces.Message.QuickReplyCloud, id: nextMessageId)
            nextMessageId += 1
            // `OutgoingMessageInfoAttribute` stays: the chat clears its input field when a message with its `correlationId` appears.
            let attributes = message.attributes.filter { !($0 is OutgoingQuickReplyMessageAttribute) }
            return StoreMessage(id: id, customStableId: nil, globallyUniqueId: message.globallyUniqueId, groupingKey: message.groupingKey, threadId: Int64(shortcutId), timestamp: timestamp, flags: [], tags: message.tags, globalTags: message.globalTags, localTags: message.localTags, forwardInfo: message.forwardInfo, authorId: message.authorId, text: message.text, attributes: attributes, media: message.media)
        }
        transaction.setPreferencesEntry(key: PreferencesKeys.shortcutMessages(), value: PreferencesEntry(state))
        return result
    }

    /// Changes the text of a quick reply kept here. False: it is the server's.
    static func edit(transaction: Transaction, messageId: MessageId, text: String, media: RequestEditMessageMedia, entities: TextEntitiesMessageAttribute?, richText: RichTextMessageAttribute?, webpagePreviewAttribute: WebpagePreviewMessageAttribute?, invertMediaAttribute: InvertMediaMessageAttribute?) -> Bool {
        guard let message = transaction.getMessage(messageId), self.isLocal(message) else {
            return false
        }
        transaction.updateMessage(messageId, update: { current in
            var attributes = current.attributes.filter { attribute in
                return !(attribute is TextEntitiesMessageAttribute) && !(attribute is RichTextMessageAttribute) && !(attribute is WebpagePreviewMessageAttribute) && !(attribute is InvertMediaMessageAttribute)
            }
            if let entities {
                attributes.append(entities)
            }
            if let richText {
                attributes.append(richText)
            }
            if let webpagePreviewAttribute {
                attributes.append(webpagePreviewAttribute)
            }
            if let invertMediaAttribute {
                attributes.append(invertMediaAttribute)
            }
            var updatedMedia = current.media
            if case let .update(reference) = media {
                updatedMedia = [reference.media]
            }
            return .update(StoreMessage(id: current.id, customStableId: nil, globallyUniqueId: current.globallyUniqueId, groupingKey: current.groupingKey, threadId: current.threadId, timestamp: current.timestamp, flags: StoreMessageFlags(current.flags), tags: current.tags, globalTags: current.globalTags, localTags: current.localTags, forwardInfo: current.forwardInfo.flatMap(StoreMessageForwardInfo.init), authorId: current.author?.id, text: text, attributes: attributes, media: updatedMedia))
        })
        return true
    }

    /// The messages of the quick reply `shortcutId` as new ones to send: the server cannot send what it does not have.
    static func messagesToSend(transaction: Transaction, accountPeerId: PeerId, shortcutId: Int32) -> [EnqueueMessage] {
        let namespace = Namespaces.Message.QuickReplyCloud
        let messages = transaction.getMessagesWithThreadId(peerId: accountPeerId, namespace: namespace, threadId: Int64(shortcutId), from: MessageIndex.lowerBound(peerId: accountPeerId, namespace: namespace), includeFrom: false, to: MessageIndex.upperBound(peerId: accountPeerId, namespace: namespace), limit: 100)
        var groupingKeys: [Int64: Int64] = [:]
        return messages.sorted(by: { $0.index < $1.index }).map { message -> EnqueueMessage in
            let attributes = message.attributes.filter { attribute in
                return attribute is TextEntitiesMessageAttribute || attribute is RichTextMessageAttribute || attribute is WebpagePreviewMessageAttribute || attribute is InvertMediaMessageAttribute || attribute is MediaSpoilerMessageAttribute
            }
            var groupingKey: Int64?
            if let currentKey = message.groupingKey {
                let key = groupingKeys[currentKey] ?? Int64.random(in: Int64.min ... Int64.max)
                groupingKeys[currentKey] = key
                groupingKey = key
            }
            return .message(text: message.text, attributes: attributes, inlineStickers: [:], mediaReference: message.media.first.flatMap(AnyMediaReference.standalone), threadId: nil, replyToMessageId: nil, replyToStoryId: nil, localGroupingKey: groupingKey, correlationId: nil, bubbleUpEmojiOrStickersets: [])
        }
    }
}

public extension TelegramBusinessChatLinks.Link {
    /// AstraGram: the link after an edit; the address of one kept on this device has the text in it.
    func astraEdited(message: String, entities: [MessageTextEntity], title: String?) -> TelegramBusinessChatLinks.Link {
        return TelegramBusinessChatLinks.Link(url: AstraLocalBusiness.linkUrl(self.url, message: message), message: message, entities: entities, title: title, viewCount: self.viewCount)
    }
}
