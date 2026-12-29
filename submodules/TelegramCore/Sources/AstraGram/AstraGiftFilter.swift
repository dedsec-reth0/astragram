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
        // What only Telegram's gifts can be: colouring a name, or listed for TON. As on the server, "On Sale" is about the
        // upgraded gifts alone and leaves the ordinary ones in the list.
        if self.contains(.peerColor) || (self.contains(.onTonSale) && kind == .unique) {
            return false
        }
        return self.contains(kind) && self.contains(isDisplayed ? .displayed : .hidden)
    }
}
