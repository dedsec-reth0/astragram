import Foundation
import Postbox
import SwiftSignalKit

/// Messages hidden on this device with "Hide message" in the message menu. Kept in the app's own defaults.
public enum AstraHiddenMessages {
    private static let defaultsKey = "ayugram.hiddenMessages.v1"
    private static let ids = Atomic<Set<String>>(value: Set(UserDefaults.standard.stringArray(forKey: AstraHiddenMessages.defaultsKey) ?? []))

    /// Private chats and basic groups number their messages per account, so the account is a part of the key. Messages
    /// hidden by 1.0.137 and older have a key without it, which counts in every account.
    private static func key(_ id: MessageId, accountPeerId: PeerId?) -> String {
        let key = "\(id.peerId.toInt64()):\(id.namespace):\(id.id)"
        return accountPeerId.map { "\($0.toInt64())|\(key)" } ?? key
    }

    /// Without an account: whether the message is hidden in any.
    public static func contains(_ id: MessageId, accountPeerId: PeerId?) -> Bool {
        return AstraHiddenMessages.ids.with { ids -> Bool in
            if ids.isEmpty {
                return false
            }
            let key = AstraHiddenMessages.key(id, accountPeerId: nil)
            if ids.contains(key) {
                return true
            }
            guard let accountPeerId = accountPeerId else {
                return ids.contains(where: { $0.hasSuffix("|" + key) })
            }
            return ids.contains(AstraHiddenMessages.key(id, accountPeerId: accountPeerId))
        }
    }

    public static var count: Int {
        return AstraHiddenMessages.ids.with { $0.count }
    }

    fileprivate static func add(_ id: MessageId, accountPeerId: PeerId) {
        let updated = AstraHiddenMessages.ids.modify { current in
            var current = current
            current.insert(AstraHiddenMessages.key(id, accountPeerId: accountPeerId))
            return current
        }
        UserDefaults.standard.set(Array(updated), forKey: AstraHiddenMessages.defaultsKey)
    }

    /// Shows every hidden message again (they reappear when their chats are next updated or reopened).
    public static func removeAll() {
        let _ = AstraHiddenMessages.ids.swap(Set())
        UserDefaults.standard.removeObject(forKey: AstraHiddenMessages.defaultsKey)
    }
}

/// AstraGram's message menu actions that need TelegramCore internals.
public enum AstraMessageActions {
    /// "Read until here": marks the chat read up to `index`, and sends the read receipt even in ghost mode. With
    /// `threadId` (the open topic or a post's comments) only that thread is read.
    public static func readUntil(account: Account, index: MessageIndex, threadId: Int64?) -> Signal<Void, NoError> {
        guard let stateManager = account.stateManager else {
            return .complete()
        }
        if let threadId = threadId, index.id.namespace == Namespaces.Message.Cloud, index.id.peerId != account.peerId {
            return account.postbox.transaction { transaction -> Void in
                AstraGhostMode.readThread(transaction: transaction, stateManager: stateManager, index: index, threadId: threadId)
            }
        }
        return _internal_applyMaxReadIndexInteractively(postbox: account.postbox, stateManager: stateManager, index: index)
        |> afterCompleted {
            if AstraGramSettings.current.hideReadReceipts {
                // Only up to `index`: the local read mark is often further and must not be sent.
                AstraGhostMode.pushReadReceipt(account: account, index: index)
            }
        }
    }

    /// "Hide message": hides the messages (one, or an album) on this device only.
    public static func hideLocally(account: Account, ids: [MessageId]) -> Signal<Void, NoError> {
        for id in ids {
            AstraHiddenMessages.add(id, accountPeerId: account.peerId)
        }
        // Rewriting the messages unchanged makes open chats rebuild their history, which now leaves them out.
        return account.postbox.transaction { transaction -> Void in
            for id in ids {
                transaction.updateMessage(id, update: { currentMessage in
                    let storeForwardInfo = currentMessage.forwardInfo.flatMap(StoreMessageForwardInfo.init)
                    return .update(StoreMessage(id: currentMessage.id, customStableId: nil, globallyUniqueId: currentMessage.globallyUniqueId, groupingKey: currentMessage.groupingKey, threadId: currentMessage.threadId, timestamp: currentMessage.timestamp, flags: StoreMessageFlags(currentMessage.flags), tags: currentMessage.tags, globalTags: currentMessage.globalTags, localTags: currentMessage.localTags, forwardInfo: storeForwardInfo, authorId: currentMessage.author?.id, text: currentMessage.text, attributes: currentMessage.attributes, media: currentMessage.media))
                })
            }
        }
    }

    /// "Burn now": expires a kept self-destructing or view-once media right away, as Telegram would have.
    public static func expireSelfDestructingMedia(account: Account, id: MessageId) -> Signal<Void, NoError> {
        let mediaBox = account.postbox.mediaBox
        return account.postbox.transaction { transaction -> Void in
            // The files go as well: otherwise "Restore View-Once Media" would find them.
            if let message = transaction.getMessage(id) {
                var resourceIds: [MediaResourceId] = []
                addMessageMediaResourceIdsToRemove(message: message, resourceIds: &resourceIds)
                AstraDeletedMediaRescue.removeKept(postboxPath: URL(fileURLWithPath: mediaBox.basePath).deletingLastPathComponent().path, fileNames: Set(resourceIds.map { AstraDeletedMediaRescue.keptFileName(peerId: id.peerId, resourceId: $0) }))
                let _ = mediaBox.removeCachedResources(Array(Set(resourceIds)), force: true).startStandalone()
            }
            transaction.updateMessage(id, update: { currentMessage in
                let storeForwardInfo = currentMessage.forwardInfo.flatMap(StoreMessageForwardInfo.init)
                var updatedMedia = currentMessage.media
                for i in 0 ..< updatedMedia.count {
                    if updatedMedia[i] is TelegramMediaImage {
                        updatedMedia[i] = TelegramMediaExpiredContent(data: .image)
                    } else if let file = updatedMedia[i] as? TelegramMediaFile {
                        if file.isInstantVideo {
                            updatedMedia[i] = TelegramMediaExpiredContent(data: .videoMessage)
                        } else if file.isVoice {
                            updatedMedia[i] = TelegramMediaExpiredContent(data: .voiceMessage)
                        } else {
                            updatedMedia[i] = TelegramMediaExpiredContent(data: .file)
                        }
                    }
                }
                let updatedAttributes = currentMessage.attributes.filter { !($0 is AutoclearTimeoutMessageAttribute) }
                return .update(StoreMessage(id: currentMessage.id, customStableId: nil, globallyUniqueId: currentMessage.globallyUniqueId, groupingKey: currentMessage.groupingKey, threadId: currentMessage.threadId, timestamp: currentMessage.timestamp, flags: StoreMessageFlags(currentMessage.flags), tags: currentMessage.tags, globalTags: currentMessage.globalTags, localTags: currentMessage.localTags, forwardInfo: storeForwardInfo, authorId: currentMessage.author?.id, text: currentMessage.text, attributes: updatedAttributes, media: updatedMedia))
            })
        }
    }

    /// The newest `limit` messages of a chat, oldest first (for chat export, statistics and AI summaries). With
    /// `threadId` (a forum topic or a Saved Messages sub-chat) only that thread's messages, not the whole peer's.
    public static func recentMessages(account: Account, peerId: PeerId, threadId: Int64? = nil, limit: Int) -> Signal<[Message], NoError> {
        return account.postbox.transaction { transaction -> [Message] in
            if let threadId = threadId {
                let messages = transaction.getMessagesWithThreadId(peerId: peerId, namespace: Namespaces.Message.Cloud, threadId: threadId, from: MessageIndex.upperBound(peerId: peerId, namespace: Namespaces.Message.Cloud), includeFrom: false, to: MessageIndex.lowerBound(peerId: peerId, namespace: Namespaces.Message.Cloud), limit: limit)
                return messages.sorted(by: { $0.index < $1.index })
            }
            var messages: [Message] = []
            transaction.scanTopMessages(peerId: peerId, namespace: Namespaces.Message.Cloud, limit: limit, { message in
                messages.append(message)
                return messages.count < limit
            })
            return messages.sorted(by: { $0.index < $1.index })
        }
    }
}
