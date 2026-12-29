import Foundation

public extension ProfileGiftsContext.Filters {
    /// AstraGram: whether a gift this device adds to a profile (an AstraGram one) belongs to what the filter shows. The
    /// server filters Telegram's own gifts; nobody but this device can filter these.
    func astraIncludes(_ gift: ProfileGiftsContext.State.StarGift) -> Bool {
        if self == .All {
            return true
        }
        // What only Telegram's gifts can be: listed for TON, or colouring a name.
        if self.contains(.onTonSale) || self.contains(.peerColor) {
            return false
        }
        guard self.contains(gift.savedToProfile ? .displayed : .hidden) else {
            return false
        }
        switch gift.gift {
        case .unique:
            return self.contains(.unique)
        case let .generic(gift):
            if gift.availability == nil {
                return self.contains(.unlimited)
            }
            return self.contains(gift.upgradeStars != nil ? .limitedUpgradable : .limitedNonUpgradable)
        }
    }
}
