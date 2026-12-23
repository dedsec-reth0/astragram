import Foundation
import Postbox

/// AstraGram: the chats pinned above the server's limit with Local Premium. The app lets such an account pin as many
/// chats as Premium does, but the server refuses a whole pinned order that is longer than the account's real limit. The
/// server then kept an older list, or none, and the next sync wrote it over the pins of this device. Now the server gets
/// as many as it takes, and the rest ("extra pins") are remembered here and stay pinned on this device.
enum AstraLocalPins {
    /// `list` (this device's pinned chats) with the server's pins first in number and the rest apart. `serverCount` is
    /// how many the server has now: it accepted those, so a list no longer than that is never cut (a lapsed Premium).
    /// Secret chats are never the server's and count for neither.
    static func split(list: [PinnedItemId], limit: Int, serverCount: Int) -> (server: [PinnedItemId], extra: [PinnedItemId]) {
        var server: [PinnedItemId] = []
        var extra: [PinnedItemId] = []
        var count = 0
        for item in list {
            if self.isSecret(item) {
                server.append(item)
            } else if count < max(limit, serverCount) {
                count += 1
                server.append(item)
            } else {
                extra.append(item)
            }
        }
        return (server, extra)
    }

    /// The server's list with this device's extra pins after it. An extra pin no longer in `local` (unpinned, archived,
    /// the chat deleted) is dropped. `extra` is nil when none was ever recorded: a `base` over the limit was then
    /// refused by the server, so what it holds and the server does not was never the server's to remove.
    static func withExtra(server: [PinnedItemId], extra: [PinnedItemId]?, base: [PinnedItemId], local: [PinnedItemId], limit: Int) -> [PinnedItemId] {
        let known: [PinnedItemId]
        if let extra {
            known = extra
        } else {
            let cloudBase = base.filter { !self.isSecret($0) }
            known = cloudBase.count > limit ? cloudBase : []
        }
        let kept = Set(known).intersection(local).subtracting(server)
        return server + local.filter { kept.contains($0) }
    }

    /// How many chats the server lets the account pin in the folder. Nil for an account without Premium and without
    /// Local Premium: its pins are Telegram's alone.
    static func serverLimit(transaction: Transaction, accountPeerId: PeerId, groupId: PeerGroupId) -> Int? {
        guard let user = transaction.getPeer(accountPeerId) as? TelegramUser else {
            return nil
        }
        let isPremium = user.flags.contains(.isPremium)
        guard isPremium || AstraLocalPremium.isLocalOnly(user) else {
            return nil
        }
        let appConfiguration = transaction.getPreferencesEntry(key: PreferencesKeys.appConfiguration)?.get(AppConfiguration.self) ?? .defaultValue
        let limits = UserLimitsConfiguration(appConfiguration: appConfiguration, isPremium: isPremium)
        return Int(groupId == .root ? limits.maxPinnedChatCount : limits.maxArchivedPinnedChatCount)
    }

    /// `server` as this device keeps it: with the account's extra pins, if it can have any.
    static func withStoredExtra(transaction: Transaction, accountPeerId: PeerId, groupId: PeerGroupId, server: [PinnedItemId], base: [PinnedItemId], local: [PinnedItemId]) -> [PinnedItemId] {
        guard let limit = self.serverLimit(transaction: transaction, accountPeerId: accountPeerId, groupId: groupId) else {
            return server
        }
        return self.withExtra(server: server, extra: self.stored(accountPeerId: accountPeerId, groupId: groupId), base: base, local: local, limit: limit)
    }

    /// The part of `list` to send to the server; the rest is remembered as the account's extra pins.
    static func storingExtra(transaction: Transaction, accountPeerId: PeerId, groupId: PeerGroupId, list: [PinnedItemId], serverCount: Int) -> [PinnedItemId] {
        guard let limit = self.serverLimit(transaction: transaction, accountPeerId: accountPeerId, groupId: groupId) else {
            return list
        }
        let (server, extra) = self.split(list: list, limit: limit, serverCount: serverCount)
        if self.stored(accountPeerId: accountPeerId, groupId: groupId) != extra {
            let ids = extra.map { item -> Int64 in
                switch item {
                case let .peer(peerId):
                    return peerId.toInt64()
                }
            }
            UserDefaults.standard.set(ids.map { NSNumber(value: $0) }, forKey: self.key(accountPeerId: accountPeerId, groupId: groupId))
        }
        return server
    }

    static func stored(accountPeerId: PeerId, groupId: PeerGroupId) -> [PinnedItemId]? {
        guard let ids = UserDefaults.standard.array(forKey: self.key(accountPeerId: accountPeerId, groupId: groupId)) as? [NSNumber] else {
            return nil
        }
        return ids.map { .peer(PeerId($0.int64Value)) }
    }

    private static func key(accountPeerId: PeerId, groupId: PeerGroupId) -> String {
        return "astragram.localPremium.extraPins.\(accountPeerId.toInt64()).\(groupId.rawValue)"
    }

    private static func isSecret(_ item: PinnedItemId) -> Bool {
        switch item {
        case let .peer(peerId):
            return peerId.namespace == Namespaces.Peer.SecretChat
        }
    }
}
