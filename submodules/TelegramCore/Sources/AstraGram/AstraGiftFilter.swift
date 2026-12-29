import Foundation

public extension ProfileGiftsContext.Filters {
    /// AstraGram: whether a gift this device adds to a profile (an AstraGram one) belongs to what the filter shows. The
    /// server filters Telegram's own gifts; nobody but this device can filter these.
    func astraIncludes(_ gift: ProfileGiftsContext.State.StarGift) -> Bool {
        let kind: ProfileGiftsContext.Filters
        switch gift.gift {
        case .unique:
            kind = .unique
        case let .generic(gift):
            if gift.availability == nil {
                kind = .unlimited
            } else {
                kind = gift.upgradeStars != nil ? .limitedUpgradable : .limitedNonUpgradable
            }
        }
        return self.astraIncludes(kind: kind, isDisplayed: gift.savedToProfile)
    }

    internal func astraIncludes(kind: ProfileGiftsContext.Filters, isDisplayed: Bool) -> Bool {
        // What only Telegram's gifts can be: listed for TON, or colouring a name.
        if self.contains(.onTonSale) || self.contains(.peerColor) {
            return false
        }
        return self.contains(kind) && self.contains(isDisplayed ? .displayed : .hidden)
    }
}
