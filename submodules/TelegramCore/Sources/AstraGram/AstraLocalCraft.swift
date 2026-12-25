import Foundation
import SwiftSignalKit

/// Crafting of AstraGram's visual gifts on Telegram's own crafting screen: where its gifts come from and what crafts
/// them, in place of Telegram's server (`CraftGiftsContext`).
public final class AstraLocalCraft {
    /// The account's upgraded visual gifts, each with a reference `craft` takes.
    public let gifts: Signal<[ProfileGiftsContext.State.StarGift], NoError>
    /// The first of the gifts gets a crafted model, with luck; the others are used up.
    public let craft: ([StarGiftReference]) -> Signal<ProfileGiftsContext.State.StarGift, CraftStarGiftError>
    /// The attributes of a gift, its models marked as crafted where a craft of it can give them.
    public let attributes: (StarGift.UniqueGift) -> Signal<[StarGift.UniqueGift.Attribute], NoError>
    /// AstraGram's catalog by ID, which also has the gifts Telegram's own no longer lists (they are crafted too).
    public let catalog: Signal<[Int64: StarGift.Gift], NoError>
    /// How many gifts a craft takes at least.
    public let minGifts: Int
    /// What each gift added to the first gives, in thousandths.
    private let addedPermille: Int32

    public init(gifts: Signal<[ProfileGiftsContext.State.StarGift], NoError>, craft: @escaping ([StarGiftReference]) -> Signal<ProfileGiftsContext.State.StarGift, CraftStarGiftError>, attributes: @escaping (StarGift.UniqueGift) -> Signal<[StarGift.UniqueGift.Attribute], NoError>, catalog: Signal<[Int64: StarGift.Gift], NoError>, minGifts: Int, addedPermille: Int32) {
        self.gifts = gifts
        self.craft = craft
        self.attributes = attributes
        self.catalog = catalog
        self.minGifts = minGifts
        self.addedPermille = addedPermille
    }

    /// What the gift in `slot` adds to the chance: the first, which is the one that changes, adds nothing.
    public func chancePermille(slot: Int32) -> Int32 {
        return slot == 0 ? 0 : self.addedPermille
    }
}

public extension StarGift.UniqueGift {
    /// The gift as the crafting screen needs it: told apart by `slug`, with its part of the chance.
    func astraForCraft(slug: String? = nil, chancePermille: Int32?) -> StarGift.UniqueGift {
        return StarGift.UniqueGift(
            id: self.id,
            giftId: self.giftId,
            title: self.title,
            number: self.number,
            slug: slug ?? self.slug,
            owner: self.owner,
            attributes: self.attributes,
            availability: self.availability,
            giftAddress: self.giftAddress,
            resellAmounts: self.resellAmounts,
            resellForTonOnly: self.resellForTonOnly,
            releasedBy: self.releasedBy,
            valueAmount: self.valueAmount,
            valueCurrency: self.valueCurrency,
            valueUsdAmount: self.valueUsdAmount,
            flags: self.flags,
            themePeerId: self.themePeerId,
            peerColor: self.peerColor,
            hostPeerId: self.hostPeerId,
            minOfferStars: self.minOfferStars,
            minOfferNanotons: self.minOfferNanotons,
            feeBps: self.feeBps,
            craftChancePermille: chancePermille
        )
    }
}
