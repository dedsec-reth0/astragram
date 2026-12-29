import Foundation
import Postbox
import SwiftSignalKit

/// AstraGram: the Stars of the user's own balance (`AstraOwnProfileValues.stars`) given to a message as a paid reaction.
/// They never go to the server, and only this device shows them.
final class AstraOwnStarsReactionMessageAttribute: MessageAttribute {
    let accountPeerId: PeerId
    /// 0 for a reaction taken back: Postbox puts the attribute of the stored message back when a new version has none.
    let count: Int32
    let privacy: TelegramPaidReactionPrivacy

    var associatedPeerIds: [PeerId] {
        return [self.accountPeerId]
    }

    init(accountPeerId: PeerId, count: Int32, privacy: TelegramPaidReactionPrivacy) {
        self.accountPeerId = accountPeerId
        self.count = count
        self.privacy = privacy
    }

    required init(decoder: PostboxDecoder) {
        self.accountPeerId = PeerId(decoder.decodeInt64ForKey("ap", orElse: 0))
        self.count = decoder.decodeInt32ForKey("cnt", orElse: 0)
        self.privacy = decoder.decode(TelegramPaidReactionPrivacy.self, forKey: "priv") ?? .default
    }

    func encode(_ encoder: PostboxEncoder) {
        encoder.encodeInt64(self.accountPeerId.toInt64(), forKey: "ap")
        encoder.encodeInt32(self.count, forKey: "cnt")
        encoder.encode(self.privacy, forKey: "priv")
    }
}

enum AstraOwnStarsReaction {
    static func attribute(in attributes: [MessageAttribute]) -> AstraOwnStarsReactionMessageAttribute? {
        return attributes.first(where: { $0 is AstraOwnStarsReactionMessageAttribute }) as? AstraOwnStarsReactionMessageAttribute
    }

    /// The attributes without the own Stars, for reactions about to be stored as the server's.
    static func without(_ attributes: [MessageAttribute]) -> [MessageAttribute] {
        return attributes.filter { !($0 is AstraOwnStarsReactionMessageAttribute) }
    }

    /// The Stars being sent to the server together with the own ones, as `mergedMessageReactions` adds them.
    static func merged(_ pending: PendingStarsReactionsMessageAttribute?, own: AstraOwnStarsReactionMessageAttribute?) -> PendingStarsReactionsMessageAttribute? {
        guard let own, own.count > 0 else {
            return pending
        }
        return PendingStarsReactionsMessageAttribute(accountPeerId: own.accountPeerId, count: (pending?.count ?? 0) + own.count, privacy: pending?.privacy ?? own.privacy)
    }

    /// Puts the own Stars back into `updated`, a new version of the message.
    static func keep(previous: [MessageAttribute], in updated: inout [MessageAttribute]) {
        if let attribute = self.attribute(in: previous), self.attribute(in: updated) == nil {
            updated.append(attribute)
        }
    }

    /// Adds `count` (below zero: takes back) to the message's own Stars. Returns the privacy they are given with.
    static func add(_ count: Int32, privacy: TelegramPaidReactionPrivacy?, messageId: MessageId, accountPeerId: PeerId, transaction: Transaction) -> TelegramPaidReactionPrivacy {
        var result = privacy ?? _internal_getStarsReactionDefaultPrivacy(transaction: transaction)
        if let privacy {
            _internal_setStarsReactionDefaultPrivacy(privacy: privacy, transaction: transaction)
        }
        transaction.updateMessage(messageId, update: { currentMessage in
            let current = self.attribute(in: currentMessage.attributes)
            if privacy == nil, let current, current.count > 0 {
                result = current.privacy
            }
            let updated = AstraOwnStarsReactionMessageAttribute(accountPeerId: accountPeerId, count: max(0, (current?.count ?? 0) + count), privacy: result)
            return .update(StoreMessage(updating: currentMessage, attributes: self.without(currentMessage.attributes) + [updated], tags: currentMessage.tags))
        })
        return result
    }
}

public extension TelegramEngine.Messages {
    /// Gives `count` of the user's own Stars to the message; a `count` below zero takes them back.
    func astraAddOwnStarsReaction(id: EngineMessage.Id, count: Int, privacy: TelegramPaidReactionPrivacy?) -> Signal<TelegramPaidReactionPrivacy, NoError> {
        let accountPeerId = self.account.peerId
        return self.account.postbox.transaction { transaction -> TelegramPaidReactionPrivacy in
            return AstraOwnStarsReaction.add(Int32(clamping: count), privacy: privacy, messageId: id, accountPeerId: accountPeerId, transaction: transaction)
        }
    }
}
