import Foundation
import Postbox
import SwiftSignalKit
internal import TelegramApi

/// AstraGram: custom emoji reactions, several reactions on one message and tags in Saved Messages with Local Premium.
/// They are sent as Telegram sends them. When the server refuses, which it does without Premium, the ones that take
/// Premium stay on this device as a `PendingReactionsMessageAttribute` with `isLocal`, and the server gets the one
/// ordinary reaction it accepts. An account with real Premium never gets here (`isLocal`).
enum AstraLocalReactions {
    static func isLocal(transaction: Transaction, accountPeerId: PeerId) -> Bool {
        guard let user = transaction.getPeer(accountPeerId) as? TelegramUser else {
            return false
        }
        return AstraLocalPremium.isLocalOnly(user)
    }

    /// Whether `attribute` takes part in the message's reactions. Telegram's own always do; the ones
    /// kept here do while Local Premium is on and the account has no real Premium.
    static func isShown(_ attribute: PendingReactionsMessageAttribute) -> Bool {
        guard attribute.isLocal else {
            return true
        }
        guard let accountPeerId = attribute.accountPeerId else {
            return false
        }
        return AstraLocalPremium.applies(to: accountPeerId) && !AstraLocalPremium.isPremiumOnServer(isPremium: true, accountPeerId: accountPeerId)
    }

    /// Whether the server takes `reactions` only from Premium.
    static func needPremium(_ reactions: [MessageReaction.Reaction], isTags: Bool) -> Bool {
        if reactions.isEmpty {
            return false
        }
        if isTags || reactions.count > 1 {
            return true
        }
        return reactions.contains(where: { reaction in
            if case .custom = reaction {
                return true
            }
            return false
        })
    }

    /// The part of `reactions` the server takes from everyone: the last ordinary one; nil for tags.
    static func accepted(_ reactions: [MessageReaction.Reaction], isTags: Bool) -> MessageReaction.Reaction? {
        if isTags {
            return nil
        }
        return reactions.last(where: { reaction in
            if case .builtin = reaction {
                return true
            }
            return false
        })
    }

    /// Puts the reactions kept on this device back into `updated`, a new version of the message, unless it brings its own.
    static func keep(previous: [MessageAttribute], in updated: inout [MessageAttribute]) {
        for attribute in previous {
            guard let attribute = attribute as? PendingReactionsMessageAttribute, attribute.isLocal else {
                continue
            }
            if self.isShown(attribute), !updated.contains(where: { $0 is PendingReactionsMessageAttribute }) {
                updated.append(attribute)
            }
            return
        }
    }

    /// The server's tags with the names and tags of this device added.
    static func mergedTags(transaction: Transaction, accountPeerId: PeerId, server: [SavedMessageTags.Tag]) -> [SavedMessageTags.Tag] {
        guard self.isLocal(transaction: transaction, accountPeerId: accountPeerId), let current = _internal_savedMessageTags(transaction: transaction) else {
            return server
        }
        var result = server
        for tag in current.tags {
            if let index = result.firstIndex(where: { $0.reaction == tag.reaction }) {
                if result[index].title == nil {
                    result[index] = SavedMessageTags.Tag(reaction: tag.reaction, title: tag.title, count: result[index].count)
                }
            } else if tag.title != nil {
                result.append(tag)
            }
        }
        return result
    }

    private struct Refused {
        let peer: Peer
        let reactions: [MessageReaction.Reaction]
        let attribute: PendingReactionsMessageAttribute
    }

    /// Marks the message's pending reactions as kept on this device. False: they are not to be kept, and Telegram's own
    /// code takes them away.
    static func markKept(transaction: Transaction, accountPeerId: PeerId, messageId: MessageId, reactions: [MessageReaction.Reaction]) -> Bool {
        guard self.isLocal(transaction: transaction, accountPeerId: accountPeerId), let message = transaction.getMessage(messageId) else {
            return false
        }
        guard let pending = message.attributes.first(where: { $0 is PendingReactionsMessageAttribute }) as? PendingReactionsMessageAttribute else {
            return false
        }
        let values = pending.reactions.map(\.value)
        guard values == reactions, self.needPremium(values, isTags: pending.isTags) else {
            return false
        }
        transaction.setPendingMessageAction(type: .updateReaction, id: messageId, action: nil)
        transaction.updateMessage(messageId, update: { currentMessage in
            var attributes = currentMessage.attributes
            attributes.removeAll(where: { $0 is PendingReactionsMessageAttribute })
            attributes.append(PendingReactionsMessageAttribute(accountPeerId: pending.accountPeerId ?? accountPeerId, reactions: pending.reactions, isLarge: false, storeAsRecentlyUsed: false, isTags: pending.isTags, isLocal: true))
            return .update(StoreMessage(updating: currentMessage, attributes: attributes, tags: currentMessage.tags))
        })
        return true
    }

    /// The server refused the message's reactions. True: they stay on this device.
    static func keepRefused(postbox: Postbox, network: Network, stateManager: AccountStateManager, messageId: MessageId) -> Signal<Bool, NoError> {
        let accountPeerId = stateManager.accountPeerId
        return postbox.transaction { transaction -> Refused? in
            guard messageId.namespace == Namespaces.Message.Cloud, self.isLocal(transaction: transaction, accountPeerId: accountPeerId) else {
                return nil
            }
            guard let peer = transaction.getPeer(messageId.peerId), let message = transaction.getMessage(messageId) else {
                return nil
            }
            guard let attribute = message.attributes.first(where: { $0 is PendingReactionsMessageAttribute }) as? PendingReactionsMessageAttribute else {
                return nil
            }
            let reactions = attribute.reactions.map(\.value)
            guard self.needPremium(reactions, isTags: attribute.isTags) else {
                return nil
            }
            return Refused(peer: peer, reactions: reactions, attribute: attribute)
        }
        |> mapToSignal { refused -> Signal<Bool, NoError> in
            guard let refused else {
                return .single(false)
            }
            // The others see the ordinary reaction among them, if there is one, and none that was replaced.
            let updates: Signal<Api.Updates?, NoError>
            if !refused.attribute.isTags, let inputPeer = apiInputPeer(refused.peer) {
                let accepted = self.accepted(refused.reactions, isTags: false)
                updates = network.request(Api.functions.messages.sendReaction(flags: accepted != nil ? (1 << 0) : 0, peer: inputPeer, msgId: messageId.id, reaction: accepted.map { [$0.apiReaction] }))
                |> map(Optional.init)
                |> `catch` { _ -> Signal<Api.Updates?, NoError> in
                    return .single(nil)
                }
            } else {
                updates = .single(nil)
            }
            return updates
            |> mapToSignal { updates -> Signal<Bool, NoError> in
                return postbox.transaction { transaction -> Bool in
                    let kept = self.markKept(transaction: transaction, accountPeerId: accountPeerId, messageId: messageId, reactions: refused.reactions)
                    if let updates {
                        stateManager.addUpdates(updates)
                    }
                    return kept
                }
            }
        }
    }
}
