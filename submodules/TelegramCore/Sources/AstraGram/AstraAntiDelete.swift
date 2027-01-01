import Foundation
import Postbox

/// Applies a deletion the notification service extension received while the app was not running, through
/// anti-delete like any received deletion. Returns the ids that were actually deleted.
public func astraApplyReceivedDeletionInExtension(transaction: Transaction, mediaBox: MediaBox, ids: [MessageId]) -> [MessageId] {
    AstraGramSettings.reload()
    let remaining = AstraAntiDelete.interceptReceivedDeletion(transaction: transaction, mediaBox: mediaBox, ids: ids)
    if !remaining.isEmpty {
        _internal_deleteMessages(transaction: transaction, mediaBox: mediaBox, ids: remaining, deleteMedia: true)
    }
    return remaining
}

/// Anti-delete and edit history: the hooks the update replay and the history confirmation call.
///
/// Only deletions that come from the server pass through here (updates, getDifference, history fills that found a
/// stored message gone). Deleting messages yourself (`deleteMessagesInteractively`) does not, so your own deletions
/// still delete.
enum AstraAntiDelete {
    private static func shouldHandle(_ message: Message, settings: AstraGramSettingsValues) -> Bool {
        guard message.id.namespace == Namespaces.Message.Cloud else {
            return false
        }
        // "Also in channels" covers broadcast channels only; supergroups are chats.
        if !settings.saveDeletedInChannels, let channel = message.peers[message.id.peerId] as? TelegramChannel, case .broadcast = channel.info {
            return false
        }
        return true
    }

    /// Whether the message is kept in the chat as deleted. Such a message no longer exists on the server, so history
    /// synchronization must not treat it as a stored message the server lost.
    static func isKept(transaction: Transaction, id: MessageId) -> Bool {
        return transaction.getMessage(id)?.astraDeletedAt != nil
    }

    /// For history validation, which found `id` gone on the server: keeps it in the chat as deleted when anti-delete
    /// wants that (or already did), and marks it validated at `channelPts` so validation does not ask again. Returns
    /// false when the message must be deleted as usual.
    static func keepOnValidation(transaction: Transaction, mediaBox: MediaBox, id: MessageId, channelPts: Int32?) -> Bool {
        if !AstraAntiDelete.interceptReceivedDeletion(transaction: transaction, mediaBox: mediaBox, ids: [id]).isEmpty {
            return false
        }
        guard transaction.getMessage(id) != nil else {
            return true
        }
        if let channelPts = channelPts {
            transaction.updateMessage(id, update: { currentMessage in
                let storeForwardInfo = currentMessage.forwardInfo.flatMap(StoreMessageForwardInfo.init)
                var attributes = currentMessage.attributes.filter { !($0 is ChannelMessageStateVersionAttribute) }
                attributes.append(ChannelMessageStateVersionAttribute(pts: channelPts))
                return .update(StoreMessage(id: currentMessage.id, customStableId: nil, globallyUniqueId: currentMessage.globallyUniqueId, groupingKey: currentMessage.groupingKey, threadId: currentMessage.threadId, timestamp: currentMessage.timestamp, flags: StoreMessageFlags(currentMessage.flags), tags: currentMessage.tags, globalTags: currentMessage.globalTags, localTags: currentMessage.localTags, forwardInfo: storeForwardInfo, authorId: currentMessage.author?.id, text: currentMessage.text, attributes: attributes, media: currentMessage.media))
            })
        }
        return true
    }

    private static func isService(_ message: Message) -> Bool {
        return message.media.contains(where: { $0 is TelegramMediaAction })
    }

    /// Saves the messages about to be deleted and, when "keep in chat" is on, marks them deleted instead of
    /// deleting them. Returns the ids that must still be deleted.
    static func interceptReceivedDeletion(transaction: Transaction, mediaBox: MediaBox, ids: [MessageId]) -> [MessageId] {
        let settings = AstraGramSettings.current
        if !settings.saveDeletedMessages && !settings.keepDeletedMessagesInChat {
            return ids
        }
        let now = Int32(Date().timeIntervalSince1970)
        var snapshots: [AstraMessageSnapshot] = []
        var remaining: [MessageId] = []
        var kept: [Message] = []
        // Only in the log of deleted messages: their photos and videos are kept as well, for the log.
        var savedOnly: [Message] = []
        for id in ids {
            guard let message = transaction.getMessage(id), AstraAntiDelete.shouldHandle(message, settings: settings) else {
                remaining.append(id)
                continue
            }
            if message.astraDeletedAt != nil {
                // Already kept as deleted: a repeated deletion of it changes nothing.
                continue
            }
            if settings.saveDeletedMessages {
                snapshots.append(AstraMessageSnapshot(message: message))
            }
            if settings.keepDeletedMessagesInChat && !AstraAntiDelete.isService(message) {
                kept.append(message)
                transaction.updateMessage(id, update: { currentMessage in
                    let storeForwardInfo = currentMessage.forwardInfo.flatMap(StoreMessageForwardInfo.init)
                    // The chat's auto-delete timer has nothing left to delete on the server; here it would remove the
                    // message that was just kept.
                    var attributes = currentMessage.attributes.filter { !($0 is AutoremoveTimeoutMessageAttribute) }
                    attributes.append(AstraDeletedMessageAttribute(deletedAt: now))
                    // The server no longer has it: it is no longer pinned. No unseen mention, reaction or poll vote badge
                    // leads to it either: a message with the attribute above counts in none (`messageCounterKinds`).
                    var tags = currentMessage.tags
                    tags.remove(.pinned)
                    return .update(StoreMessage(id: currentMessage.id, customStableId: nil, globallyUniqueId: currentMessage.globallyUniqueId, groupingKey: currentMessage.groupingKey, threadId: currentMessage.threadId, timestamp: currentMessage.timestamp, flags: StoreMessageFlags(currentMessage.flags), tags: tags, globalTags: currentMessage.globalTags, localTags: currentMessage.localTags, forwardInfo: storeForwardInfo, authorId: currentMessage.author?.id, text: currentMessage.text, attributes: attributes, media: currentMessage.media))
                })
            } else {
                if settings.saveDeletedMessages && !settings.keepDeletedMessagesInChat {
                    savedOnly.append(message)
                }
                remaining.append(id)
            }
        }
        if !snapshots.isEmpty {
            AstraMessageStore.forMediaBoxBasePath(mediaBox.basePath).saveDeleted(snapshots, deletedAt: now)
        }
        AstraDeletedMediaRescue.noteKept(kept + savedOnly, mediaBox: mediaBox)
        return remaining
    }

    /// Saves messages that are deleted anyway (a history fill found them gone on the server), without keeping them.
    static func saveBeforeDeletion(transaction: Transaction, mediaBox: MediaBox, ids: [MessageId]) {
        let settings = AstraGramSettings.current
        if !settings.saveDeletedMessages {
            return
        }
        var snapshots: [AstraMessageSnapshot] = []
        var saved: [Message] = []
        for id in ids {
            if let message = transaction.getMessage(id), AstraAntiDelete.shouldHandle(message, settings: settings), message.astraDeletedAt == nil {
                snapshots.append(AstraMessageSnapshot(message: message))
                saved.append(message)
            }
        }
        if !snapshots.isEmpty {
            AstraMessageStore.forMediaBoxBasePath(mediaBox.basePath).saveDeleted(snapshots, deletedAt: Int32(Date().timeIntervalSince1970))
        }
        // Up to 1000 messages at once: what is already on the phone is kept, nothing is downloaded.
        AstraDeletedMediaRescue.noteKept(saved, mediaBox: mediaBox, fetch: false)
    }

    /// Fetched messages about to be stored over the ones already here: an edit made while the app was away arrives this
    /// way too, not only as an edit update.
    static func recordEdits(transaction: Transaction, mediaBox: MediaBox, messages: [StoreMessage]) {
        for message in messages {
            if case let .Id(id) = message.id, message.attributes.contains(where: { $0 is EditedMessageAttribute }) {
                AstraAntiDelete.recordEdit(transaction: transaction, mediaBox: mediaBox, id: id, updated: message)
            }
        }
    }

    /// Saves the current version of a message the server is about to replace with an edit.
    static func recordEdit(transaction: Transaction, mediaBox: MediaBox, id: MessageId, updated: StoreMessage) {
        let settings = AstraGramSettings.current
        guard settings.saveEditHistory, id.namespace == Namespaces.Message.Cloud, let previous = transaction.getMessage(id) else {
            return
        }
        // The emoji and the checklist kept on this device are not an edit.
        let updated = AstraLocalContent.version(of: updated, over: { previous })
        var updatedEditDate: Int32?
        for attribute in updated.attributes {
            if let attribute = attribute as? EditedMessageAttribute {
                updatedEditDate = attribute.date
            }
        }
        var previousEditDate: Int32?
        for attribute in previous.attributes {
            if let attribute = attribute as? EditedMessageAttribute {
                previousEditDate = attribute.date
            }
        }
        // Edit updates also carry view counters, reply markup and reactions: only a new edit date with changed
        // text, formatting or media is an edit worth a version. Formatting counts, because an edit may change only a
        // link's target or a spoiler, and the history keeps the entities of each version.
        // An older date is an older copy (an answer that was under way), not an edit.
        guard let editDate = updatedEditDate, editDate > (previousEditDate ?? 0) else {
            return
        }
        let previousMediaIds = previous.media.compactMap { $0.id }
        let updatedMediaIds = updated.media.compactMap { $0.id }
        var previousEntities: [MessageTextEntity] = []
        for attribute in previous.attributes {
            if let attribute = attribute as? TextEntitiesMessageAttribute {
                previousEntities = attribute.entities
            }
        }
        var updatedEntities: [MessageTextEntity] = []
        for attribute in updated.attributes {
            if let attribute = attribute as? TextEntitiesMessageAttribute {
                updatedEntities = attribute.entities
            }
        }
        if previous.text == updated.text && previousEntities == updatedEntities && previousMediaIds == updatedMediaIds {
            return
        }
        AstraMessageStore.forMediaBoxBasePath(mediaBox.basePath).saveEdit(previous: AstraMessageSnapshot(message: previous), replacedAt: editDate)
        if previousMediaIds != updatedMediaIds {
            AstraDeletedMediaRescue.noteReplaced(previous, updatedMedia: updated.media, mediaBox: mediaBox)
        }
    }
}
