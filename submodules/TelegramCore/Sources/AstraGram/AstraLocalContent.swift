import Foundation
import Postbox
import SwiftSignalKit

/// AstraGram: Premium emoji and checklists sent with Local Premium. The server takes out the custom emoji of an account
/// without Premium, leaving the ordinary ones they stand for, and refuses its checklists. The message is sent in the form
/// the server takes (a checklist as a plain list), and this attribute keeps on the device what it was sent as:
/// `AstraLocalContent.version` puts that back over every server copy whose text is still the one sent.
public final class AstraLocalContentMessageAttribute: MessageAttribute {
    let accountPeerId: PeerId
    /// The text the server has.
    let text: String
    /// The custom emoji in `text`.
    let emoji: [MessageTextEntity]
    let todo: TelegramMediaTodo?

    public var associatedMediaIds: [MediaId] {
        return TextEntitiesMessageAttribute(entities: self.emoji).associatedMediaIds
    }

    init(accountPeerId: PeerId, text: String, emoji: [MessageTextEntity], todo: TelegramMediaTodo?) {
        self.accountPeerId = accountPeerId
        self.text = text
        self.emoji = emoji
        self.todo = todo
    }

    required public init(decoder: PostboxDecoder) {
        self.accountPeerId = PeerId(decoder.decodeInt64ForKey("ap", orElse: 0))
        self.text = decoder.decodeStringForKey("t", orElse: "")
        self.emoji = decoder.decodeObjectArrayWithDecoderForKey("e")
        self.todo = decoder.decodeObjectForKey("td", decoder: { TelegramMediaTodo(decoder: $0) }) as? TelegramMediaTodo
    }

    public func encode(_ encoder: PostboxEncoder) {
        encoder.encodeInt64(self.accountPeerId.toInt64(), forKey: "ap")
        encoder.encodeString(self.text, forKey: "t")
        encoder.encodeObjectArray(self.emoji, forKey: "e")
        if let todo = self.todo {
            encoder.encodeObject(todo, forKey: "td")
        }
    }

    func withUpdated(todo: TelegramMediaTodo) -> AstraLocalContentMessageAttribute {
        return AstraLocalContentMessageAttribute(accountPeerId: self.accountPeerId, text: self.text, emoji: self.emoji, todo: todo)
    }
}

enum AstraLocalContent {
    private static func isLocal(transaction: Transaction, accountPeerId: PeerId) -> Bool {
        return AstraLocalReactions.isLocal(transaction: transaction, accountPeerId: accountPeerId)
    }

    // MARK: Sending

    /// A checklist as the people in the chat get it. What is done is not in it, so checking an item changes nothing for them.
    static func plainText(_ todo: TelegramMediaTodo) -> String {
        return ([todo.text] + todo.items.map { "• \($0.text)" }).joined(separator: "\n")
    }

    private static func emoji(in attributes: [MessageAttribute]) -> [MessageTextEntity] {
        return attributes.flatMap { ($0 as? TextEntitiesMessageAttribute)?.entities ?? [] }.filter { entity in
            if case .CustomEmoji = entity.type {
                return true
            }
            return false
        }
    }

    private static func content(accountPeerId: PeerId, text: String, attributes: [MessageAttribute], media: [Media]) -> AstraLocalContentMessageAttribute? {
        if let todo = media.first as? TelegramMediaTodo {
            return AstraLocalContentMessageAttribute(accountPeerId: accountPeerId, text: self.plainText(todo), emoji: [], todo: todo)
        }
        let emoji = self.emoji(in: attributes)
        return emoji.isEmpty ? nil : AstraLocalContentMessageAttribute(accountPeerId: accountPeerId, text: text, emoji: emoji, todo: nil)
    }

    /// The messages about to be stored for sending. With real Premium, and in a secret chat, they stay as they are.
    static func prepared(transaction: Transaction, accountPeerId: PeerId, messages: [StoreMessage]) -> [StoreMessage] {
        guard self.isLocal(transaction: transaction, accountPeerId: accountPeerId) else {
            return messages
        }
        return messages.map { message -> StoreMessage in
            if message.id.peerId.namespace == Namespaces.Peer.SecretChat {
                return message
            }
            var attributes = message.attributes.filter { !($0 is AstraLocalContentMessageAttribute) }
            if let content = self.content(accountPeerId: accountPeerId, text: message.text, attributes: attributes, media: message.media) {
                attributes.append(content)
            } else if attributes.count == message.attributes.count {
                return message
            }
            return message.withUpdatedAttributes(attributes)
        }
    }

    private static func stored(_ attributes: [MessageAttribute]) -> AstraLocalContentMessageAttribute? {
        return attributes.first(where: { $0 is AstraLocalContentMessageAttribute }) as? AstraLocalContentMessageAttribute
    }

    /// The plain list to send for a checklist the server would refuse; nil: the message is sent as it is.
    static func listText(attributes: [MessageAttribute]) -> String? {
        guard let content = self.stored(attributes), content.todo != nil else {
            return nil
        }
        return content.text
    }

    /// Whether the server would refuse a message with `effect`: it takes Premium. The message goes without it, and it plays
    /// on this device (`version` keeps it).
    static func keepsEffect(_ effect: EffectMessageAttribute, transaction: Transaction, accountPeerId: PeerId) -> Bool {
        guard self.isLocal(transaction: transaction, accountPeerId: accountPeerId) else {
            return false
        }
        return _internal_cachedAvailableMessageEffects(transaction: transaction)?.messageEffects.first(where: { $0.id == effect.id })?.isPremium ?? false
    }

    /// `message` with the effect `stored` was sent with: the server's copy has every effect the server knows of.
    private static func withKeptEffect(_ message: StoreMessage, over stored: () -> Message?) -> StoreMessage {
        guard AstraGramSettings.current.localPremium, !message.flags.contains(.Incoming), let authorId = message.authorId, AstraLocalPremium.keepsLocal(accountPeerId: authorId), !message.attributes.contains(where: { $0 is EffectMessageAttribute }) else {
            return message
        }
        guard let effect = stored()?.attributes.first(where: { $0 is EffectMessageAttribute }) else {
            return message
        }
        return message.withUpdatedAttributes(message.attributes + [effect])
    }

    // MARK: The server's copies

    /// The edits under way, by message: an edit's answer brings the new text before the message has its new attribute.
    private static let edits = Atomic<[MessageId: AstraLocalContentMessageAttribute]>(value: [:])

    private static func applying(_ content: AstraLocalContentMessageAttribute, to message: StoreMessage) -> StoreMessage {
        var attributes = message.attributes.filter { !($0 is AstraLocalContentMessageAttribute) }
        var text = message.text
        var media = message.media
        if let todo = content.todo {
            attributes.removeAll(where: { $0 is TextEntitiesMessageAttribute })
            text = ""
            media = [todo]
        } else if !content.emoji.isEmpty {
            var entities = attributes.flatMap { ($0 as? TextEntitiesMessageAttribute)?.entities ?? [] }
            for entity in content.emoji where !entities.contains(entity) {
                entities.append(entity)
            }
            attributes.removeAll(where: { $0 is TextEntitiesMessageAttribute })
            attributes.append(TextEntitiesMessageAttribute(entities: entities))
        }
        attributes.append(content)
        return StoreMessage(id: message.id, customStableId: message.customStableId, globallyUniqueId: message.globallyUniqueId, groupingKey: message.groupingKey, threadId: message.threadId, timestamp: message.timestamp, flags: message.flags, tags: message.tags, globalTags: message.globalTags, localTags: message.localTags, forwardInfo: message.forwardInfo, authorId: message.authorId, text: text, attributes: attributes, media: media)
    }

    /// The version of the server's copy `message` to store over `stored`: with what the message was sent as, unless its
    /// text was changed elsewhere, Local Premium was turned off or the account got real Premium.
    static func version(of message: StoreMessage, over stored: () -> Message?) -> StoreMessage {
        let message = AstraDiceStake.withKeptStake(self.withKeptEffect(message, over: stored), over: stored)
        guard AstraGramSettings.current.localPremium, !message.text.isEmpty, let content = stored().flatMap({ self.stored($0.attributes) }), AstraLocalPremium.keepsLocal(accountPeerId: content.accountPeerId) else {
            return message
        }
        var candidates = [content]
        if case let .Id(id) = message.id, let edit = self.edits.with({ $0[id] }) {
            candidates.insert(edit, at: 0)
        }
        guard let used = candidates.first(where: { $0.text == message.text }) else {
            return message
        }
        if used.todo != nil, message.media.contains(where: { !($0 is TelegramMediaWebpage) }) {
            return message
        }
        return self.applying(used, to: message)
    }

    // MARK: Scheduled messages

    /// What the scheduled messages removed lately were sent as: the removal may come before the message sent in their place.
    private static let removedScheduled = Atomic<[(peerId: PeerId, content: AstraLocalContentMessageAttribute, date: Double)]>(value: [])

    static func noteScheduledRemoval(transaction: Transaction, ids: [MessageId]) {
        AstraDiceStake.noteScheduledRemoval(transaction: transaction, ids: ids)
        for id in ids where id.namespace == Namespaces.Message.ScheduledCloud {
            guard let message = transaction.getMessage(id), let content = self.stored(message.attributes) else {
                continue
            }
            let date = CFAbsoluteTimeGetCurrent()
            let _ = self.removedScheduled.modify { removed in
                return removed.filter { date - $0.date < 60.0 } + [(peerId: id.peerId, content: content, date: date)]
            }
        }
    }

    /// The server sends a scheduled message as a new one ("Send via schedule" sends all of them so): the account's new
    /// messages with what their scheduled originals were sent as.
    static func sentFromSchedule(transaction: Transaction, messages: [StoreMessage]) -> [StoreMessage] {
        let messages = AstraDiceStake.sentFromSchedule(transaction: transaction, messages: messages)
        guard AstraGramSettings.current.localPremium else {
            return messages
        }
        var used = Set<MessageId>()
        return messages.map { message -> StoreMessage in
            guard case let .Id(id) = message.id, id.namespace == Namespaces.Message.Cloud, !message.flags.contains(.Incoming), !message.text.isEmpty, !message.media.contains(where: { !($0 is TelegramMediaWebpage) }), !transaction.messageExists(id: id) else {
                return message
            }
            var scheduled: (id: MessageId, timestamp: Int32, content: AstraLocalContentMessageAttribute)?
            transaction.withAllMessages(peerId: id.peerId, namespace: Namespaces.Message.ScheduledCloud, { candidate in
                if let content = self.stored(candidate.attributes), content.text == message.text, !used.contains(candidate.id), candidate.timestamp < scheduled?.timestamp ?? Int32.max {
                    scheduled = (candidate.id, candidate.timestamp, content)
                }
                return true
            })
            var content = scheduled?.content
            if let scheduled {
                used.insert(scheduled.id)
            } else {
                let date = CFAbsoluteTimeGetCurrent()
                let _ = self.removedScheduled.modify { removed in
                    var removed = removed
                    if let index = removed.firstIndex(where: { $0.peerId == id.peerId && $0.content.text == message.text && date - $0.date < 60.0 }) {
                        content = removed.remove(at: index).content
                    }
                    return removed
                }
            }
            guard let content, AstraLocalPremium.keepsLocal(accountPeerId: content.accountPeerId) else {
                return message
            }
            return self.applying(content, to: message)
        }
    }

    // MARK: Editing

    struct Edit {
        let text: String
        let media: RequestEditMessageMedia
        let entities: TextEntitiesMessageAttribute?
    }

    /// What to send for an edit of the message, whose content is then kept here; nil: the edit is Telegram's alone.
    static func beginEdit(transaction: Transaction, accountPeerId: PeerId, messageId: MessageId, text: String, media: RequestEditMessageMedia, entities: TextEntitiesMessageAttribute?) -> Edit? {
        guard messageId.peerId.namespace != Namespaces.Peer.SecretChat, self.isLocal(transaction: transaction, accountPeerId: accountPeerId), let message = transaction.getMessage(messageId) else {
            return nil
        }
        let current = self.stored(message.attributes)
        var result = Edit(text: text, media: media, entities: entities)
        let content: AstraLocalContentMessageAttribute
        if let currentTodo = current?.todo {
            // A checklist the server has as a list.
            guard case let .update(reference) = media, var todo = reference.media as? TelegramMediaTodo else {
                return nil
            }
            // AstraGram: the editor gives the items without what is done; with Telegram's own checklists the server keeps that.
            todo = todo.withUpdated(completions: currentTodo.completions.filter { completion in todo.items.contains(where: { $0.id == completion.id }) })
            content = AstraLocalContentMessageAttribute(accountPeerId: accountPeerId, text: self.plainText(todo), emoji: [], todo: todo)
            result = Edit(text: content.text, media: .keep, entities: nil)
        } else if let updated = self.content(accountPeerId: accountPeerId, text: text, attributes: entities.map { [$0] } ?? [], media: []) {
            content = updated
        } else if current != nil {
            content = AstraLocalContentMessageAttribute(accountPeerId: accountPeerId, text: text, emoji: [], todo: nil)
        } else {
            return nil
        }
        if current == nil {
            // `version` looks at the messages that have the attribute.
            transaction.updateMessage(messageId, update: { currentMessage in
                return .update(StoreMessage(updating: currentMessage, attributes: currentMessage.attributes + [AstraLocalContentMessageAttribute(accountPeerId: accountPeerId, text: currentMessage.text, emoji: [], todo: nil)], tags: currentMessage.tags))
            })
        }
        let _ = self.edits.modify { edits in
            var edits = edits
            edits[messageId] = content
            return edits
        }
        return result
    }

    /// The edit is over. `unchanged`: for the server nothing changed, because only the emoji did.
    static func endEdit(transaction: Transaction, messageId: MessageId, unchanged: Bool) {
        let content = self.edits.with { $0[messageId] }
        let _ = self.edits.modify { edits in
            var edits = edits
            edits.removeValue(forKey: messageId)
            return edits
        }
        guard unchanged, let content else {
            return
        }
        transaction.updateMessage(messageId, update: { currentMessage in
            var attributes = currentMessage.attributes
            // The emoji taken out by the edit are not in `content`.
            for i in 0 ..< attributes.count {
                if let attribute = attributes[i] as? TextEntitiesMessageAttribute {
                    attributes[i] = TextEntitiesMessageAttribute(entities: attribute.entities.filter { entity in
                        if case .CustomEmoji = entity.type {
                            return false
                        }
                        return true
                    })
                }
            }
            return .update(self.applying(content, to: StoreMessage(updating: currentMessage, attributes: attributes, tags: currentMessage.tags)))
        })
    }

    // MARK: Checklists

    /// Changes a checklist kept on this device. False: the message is not one.
    static func updateTodo(transaction: Transaction, messageId: MessageId, _ f: (TelegramMediaTodo) -> TelegramMediaTodo) -> Bool {
        guard let message = transaction.getMessage(messageId), let content = self.stored(message.attributes), let todo = content.todo, message.media.contains(where: { $0 is TelegramMediaTodo }) else {
            return false
        }
        let updated = content.withUpdated(todo: f(todo))
        transaction.updateMessage(messageId, update: { currentMessage in
            return .update(self.applying(updated, to: StoreMessage(updating: currentMessage, attributes: currentMessage.attributes, tags: currentMessage.tags)))
        })
        return true
    }

    static func localTodo(transaction: Transaction, messageId: MessageId) -> TelegramMediaTodo? {
        guard let message = transaction.getMessage(messageId), message.media.contains(where: { $0 is TelegramMediaTodo }) else {
            return nil
        }
        return self.stored(message.attributes)?.todo
    }
}
