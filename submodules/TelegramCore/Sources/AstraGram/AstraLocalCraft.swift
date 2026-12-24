import Foundation
import SwiftSignalKit

/// Crafting of AstraGram's visual gifts on Telegram's own crafting screen: where its gifts come from and what crafts
/// them, in place of Telegram's server (`CraftGiftsContext`).
public final class AstraLocalCraft {
    /// The account's upgraded visual gifts, each with a reference `craft` takes.
    public let gifts: Signal<[ProfileGiftsContext.State.StarGift], NoError>
    /// The first of the gifts gets a crafted model, with luck; the others are used up.
    public let craft: ([StarGiftReference]) -> Signal<ProfileGiftsContext.State.StarGift, CraftStarGiftError>
    /// Whether a gift (by its catalog ID) has crafted models: only such a gift can be the first.
    public let canBeFirst: (Int64) -> Bool
    /// The chance, in thousandths, by the number of gifts put in (from none up).
    private let chances: [Int32]

    public init(gifts: Signal<[ProfileGiftsContext.State.StarGift], NoError>, craft: @escaping ([StarGiftReference]) -> Signal<ProfileGiftsContext.State.StarGift, CraftStarGiftError>, canBeFirst: @escaping (Int64) -> Bool, chances: [Int32]) {
        self.gifts = gifts
        self.craft = craft
        self.canBeFirst = canBeFirst
        self.chances = chances
    }

    /// What the gift at `position` of `count` adds to the chance, so that all of them add up to it.
    public func chancePermille(position: Int, count: Int) -> Int32 {
        guard count > 0, position >= 0, position < count else {
            return 0
        }
        let total = count < self.chances.count ? self.chances[count] : (self.chances.last ?? 0)
        // In whole percents, as the screen shows them.
        let percent = total / 10
        let share = percent / Int32(count)
        let extra = percent % Int32(count)
        return (share + (Int32(position) < extra ? 1 : 0)) * 10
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
