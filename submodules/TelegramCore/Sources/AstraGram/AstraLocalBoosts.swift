import Foundation
import Postbox
import SwiftSignalKit

/// AstraGram: the four boosts that come with Premium, with Local Premium. The server gives them only to real Premium, so
/// the boosts given with them are kept on this device and added to what the server says about the channel. What a boost
/// buys on the server (the right to write in a group, a channel's look) is not touched. An account with real Premium has
/// its own boosts, and nothing here is read or written for it.
enum AstraLocalBoosts {
    struct Slot: Codable, Equatable {
        var peerId: Int64
        var date: Int32
    }

    static let slotCount = 4
    /// Over the server's slots, which are small numbers.
    static let firstSlot: Int32 = 1_000_000_000
    private static let day: Int32 = 24 * 60 * 60

    static func isLocal(_ slot: Int32) -> Bool {
        return slot >= self.firstSlot
    }

    private static func key(_ accountPeerId: PeerId) -> String {
        return "astragram.localPremium.boosts.\(accountPeerId.toInt64())"
    }

    static func slots(accountPeerId: PeerId) -> [Int32: Slot] {
        guard let data = UserDefaults.standard.data(forKey: self.key(accountPeerId)) else {
            return [:]
        }
        return (try? JSONDecoder().decode([Int32: Slot].self, from: data)) ?? [:]
    }

    static func forget(accountPeerId: PeerId) {
        UserDefaults.standard.removeObject(forKey: self.key(accountPeerId))
    }

    /// Gives the boosts of `slots` to `peerId`; with none named, the first free one.
    static func assign(_ slots: [Int32], to peerId: PeerId, accountPeerId: PeerId, now: Int32) {
        var current = self.slots(accountPeerId: accountPeerId)
        var used = slots.filter { self.isLocal($0) && $0 < self.firstSlot + Int32(self.slotCount) }
        if slots.isEmpty, let free = (0 ..< Int32(self.slotCount)).map({ self.firstSlot + $0 }).first(where: { current[$0] == nil }) {
            used = [free]
        }
        for slot in used {
            current[slot] = Slot(peerId: peerId.toInt64(), date: now)
        }
        if let data = try? JSONEncoder().encode(current) {
            UserDefaults.standard.set(data, forKey: self.key(accountPeerId))
        }
    }

    /// `server` with the boosts of this device after it.
    static func status(over server: MyBoostStatus?, transaction: Transaction, accountPeerId: PeerId, now: Int32) -> MyBoostStatus? {
        guard AstraLocalReactions.isLocal(transaction: transaction, accountPeerId: accountPeerId) else {
            return server
        }
        let slots = self.slots(accountPeerId: accountPeerId)
        var boosts = server?.boosts ?? []
        for index in 0 ..< Int32(self.slotCount) {
            let id = self.firstSlot + index
            let slot = slots[id]
            let peer = slot.flatMap { transaction.getPeer(PeerId($0.peerId)) }
            // A boost can be moved a day after it was given, as in Telegram, and lasts as long as Premium does.
            let cooldown = slot.map { $0.date + self.day }
            boosts.append(MyBoostStatus.Boost(slot: id, peer: peer.flatMap(EnginePeer.init), date: slot?.date ?? now, expires: now + 30 * self.day, cooldownUntil: cooldown.flatMap { $0 > now ? $0 : nil }))
        }
        return MyBoostStatus(boosts: boosts)
    }

    static func count(peerId: PeerId, accountPeerId: PeerId) -> Int {
        return self.slots(accountPeerId: accountPeerId).values.filter { $0.peerId == peerId.toInt64() }.count
    }

    /// `status` with `count` more boosts, and the levels they reach. How far the level after the next one is only the
    /// server knows; it is taken to be as far as the next one.
    static func adding(_ count: Int, to status: ChannelBoostStatus) -> ChannelBoostStatus {
        guard count > 0 else {
            return status
        }
        let boosts = status.boosts + count
        var level = status.level
        var current = status.currentLevelBoosts
        var next = status.nextLevelBoosts
        while let reached = next, boosts >= reached {
            level += 1
            next = reached + max(1, reached - current)
            current = reached
        }
        return ChannelBoostStatus(level: level, boosts: boosts, giftBoosts: status.giftBoosts, currentLevelBoosts: current, nextLevelBoosts: next, premiumAudience: status.premiumAudience, url: status.url, prepaidGiveaways: status.prepaidGiveaways, boostedByMe: true)
    }
}
