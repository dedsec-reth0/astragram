import Foundation
import Postbox

/// Keeps self-destructing and view-once media of cloud chats viewable after it is opened.
///
/// Telegram expires such media locally: opening it starts the countdown of its `AutoclearTimeoutMessageAttribute`
/// (for view-once media the countdown ends immediately), and `managedAutoremoveMessageOperations` then replaces the
/// media with `TelegramMediaExpiredContent`. Whether the server (and so the sender) learns that the media was opened
/// is a separate request, which ghost mode suppresses. With this option the local countdown is never started, so the
/// media stays in the chat and can be opened again, and nothing changes for the sender beyond what ghost mode allows.
///
/// Secret chats are not affected: their messages are deleted on both sides by the secret chat protocol.
enum AstraSelfDestructingMedia {
    static func keepsMedia(of message: Message) -> Bool {
        if message.id.peerId.namespace == Namespaces.Peer.SecretChat {
            return false
        }
        if !message.flags.contains(.Incoming) {
            return false
        }
        return AstraGramSettings.current.keepSelfDestructingMedia
    }

    /// Whether `message` is self-destructing or view-once media. Opening it is reported to the sender even in ghost
    /// mode, so for them it looks viewed as usual while AstraGram keeps it on this device.
    static func isSelfDestructing(_ message: Message) -> Bool {
        return message.containsSecretMedia
    }

    /// The attributes with the self-destruct countdown of `message` stopped (the timeout itself is kept, so the media is
    /// still shown and opened as self-destructing).
    static func attributesWithoutCountdown(_ attributes: [MessageAttribute]) -> [MessageAttribute] {
        return attributes.map { attribute -> MessageAttribute in
            if let attribute = attribute as? AutoclearTimeoutMessageAttribute, attribute.countdownBeginTime != nil {
                return AutoclearTimeoutMessageAttribute(timeout: attribute.timeout, countdownBeginTime: nil)
            }
            return attribute
        }
    }

    /// The version of the server's copy `message` to store over `stored`. Once the media was opened the server's copy of the
    /// message has none, and every history fill, account reset or edit brings that copy; the kept media stays in it.
    static func version(of message: StoreMessage, over stored: () -> Message?) -> StoreMessage {
        guard message.media.contains(where: { $0 is TelegramMediaExpiredContent }), let stored = stored(), stored.containsSecretMedia, AstraSelfDestructingMedia.keepsMedia(of: stored) else {
            return message
        }
        var attributes = message.attributes.filter { !($0 is AutoclearTimeoutMessageAttribute) }
        attributes.append(contentsOf: AstraSelfDestructingMedia.attributesWithoutCountdown(stored.attributes.filter { $0 is AutoclearTimeoutMessageAttribute }))
        let (mediaTags, _) = tagsForStoreMessage(incoming: true, attributes: attributes, media: stored.media, textEntities: nil, isPinned: false)
        return StoreMessage(id: message.id, customStableId: message.customStableId, globallyUniqueId: message.globallyUniqueId, groupingKey: message.groupingKey, threadId: message.threadId, timestamp: message.timestamp, flags: message.flags, tags: message.tags.union(mediaTags), globalTags: message.globalTags, localTags: message.localTags, forwardInfo: message.forwardInfo, authorId: message.authorId, text: message.text, attributes: attributes, media: stored.media)
    }
}
