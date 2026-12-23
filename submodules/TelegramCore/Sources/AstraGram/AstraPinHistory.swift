import Foundation
import Postbox
import SwiftSignalKit

/// AstraGram: `AstraPinJournal` as the "Pin History" screen shows it, and the way back for lost pins.
public enum AstraPinHistory {
    public struct Entry: Equatable {
        public let timestamp: Int32
        public let group: EngineChatList.Group
        public let source: AstraPinJournal.Source
        public let before: Int
        public let after: Int
        /// The server's answer to a sent order.
        public let accepted: Bool?
        /// For a loss: the whole order before it.
        public let peerIds: [EnginePeer.Id]
    }

    public struct Restored: Equatable {
        /// The chats that come back, in their old order.
        public let peerIds: [EnginePeer.Id]
        /// Lost chats that are pinned already.
        public let alreadyPinned: Int
        /// Lost chats that are no longer in the folder's chat list.
        public let missing: Int
        /// Lost chats the account's limit leaves no room for.
        public let overLimit: Int
    }

    /// Both folders' changes and losses, the newest first.
    public static func entries(accountPeerId: EnginePeer.Id) -> (log: [Entry], lost: [Entry]) {
        var log: [Entry] = []
        var lost: [Entry] = []
        for group in [EngineChatList.Group.root, .archive] {
            let journal = UserDefaults.standard.dictionary(forKey: AstraPinJournal.key(accountPeerId: accountPeerId, groupId: group._asGroup())) ?? [:]
            log.append(contentsOf: self.parse(journal["log"], group: group))
            lost.append(contentsOf: self.parse(journal["lost"], group: group))
        }
        // Newest first within a second too: the journal appends.
        let newestFirst: ([Entry]) -> [Entry] = { entries in
            return entries.enumerated().sorted { ($0.element.timestamp, $0.offset) > ($1.element.timestamp, $1.offset) }.map { $0.element }
        }
        return (newestFirst(log), newestFirst(lost))
    }

    private static func parse(_ value: Any?, group: EngineChatList.Group) -> [Entry] {
        return (value as? [[String: Any]] ?? []).compactMap { entry -> Entry? in
            guard let timestamp = entry["t"] as? Int, let source = (entry["source"] as? String).flatMap(AstraPinJournal.Source.init(rawValue:)), let before = entry["before"] as? Int, let after = entry["after"] as? Int else {
                return nil
            }
            return Entry(timestamp: Int32(clamping: timestamp), group: group, source: source, before: before, after: after, accepted: (entry["result"] as? String).map { $0 == "accepted" }, peerIds: (entry["ids"] as? [NSNumber] ?? []).map { PeerId($0.int64Value) })
        }
    }

    /// What `restore` would bring back now. Changes nothing.
    public static func preview(account: Account, entry: Entry) -> Signal<Restored, NoError> {
        let accountPeerId = account.peerId
        return account.postbox.transaction { transaction -> Restored in
            return self.plan(transaction: transaction, accountPeerId: accountPeerId, groupId: entry.group._asGroup(), lost: entry.peerIds.map { .peer($0) }).restored
        }
    }

    /// Pins the entry's lost chats again, the way the user pins a chat; what is pinned now stays.
    public static func restore(account: Account, entry: Entry) -> Signal<Restored, NoError> {
        let accountPeerId = account.peerId
        return account.postbox.transaction { transaction -> Restored in
            return self.restore(transaction: transaction, accountPeerId: accountPeerId, groupId: entry.group._asGroup(), lost: entry.peerIds.map { .peer($0) })
        }
    }

    static func restore(transaction: Transaction, accountPeerId: PeerId, groupId: PeerGroupId, lost: [PinnedItemId]) -> Restored {
        let current = transaction.getPinnedItemIds(groupId: groupId)
        let (itemIds, restored) = self.plan(transaction: transaction, accountPeerId: accountPeerId, groupId: groupId, lost: lost)
        if itemIds != current {
            // Queued first, as `_internal_toggleItemPinned` does: the entry keeps the order from before the change.
            addSynchronizePinnedChatsOperation(transaction: transaction, groupId: groupId)
            transaction.setPinnedItemIds(groupId: groupId, itemIds: itemIds)
            AstraPinJournal.changed(accountPeerId: accountPeerId, groupId: groupId, source: .restore, before: current, after: itemIds)
        }
        return restored
    }

    private static func plan(transaction: Transaction, accountPeerId: PeerId, groupId: PeerGroupId, lost: [PinnedItemId]) -> (itemIds: [PinnedItemId], restored: Restored) {
        // The limit `_internal_toggleItemPinned` pins by.
        let appConfiguration = transaction.getPreferencesEntry(key: PreferencesKeys.appConfiguration)?.get(AppConfiguration.self) ?? .defaultValue
        let limits = UserLimitsConfiguration(appConfiguration: appConfiguration, isPremium: transaction.getPeer(accountPeerId)?.isPremium ?? false)
        return self.merged(current: transaction.getPinnedItemIds(groupId: groupId), lost: lost, limit: Int(groupId == .root ? limits.maxPinnedChatCount : limits.maxArchivedPinnedChatCount), isInList: { item in
            switch item {
            case let .peer(peerId):
                if let community = transaction.getPeer(peerId) as? TelegramCommunity, community.collapsedInDialogs != true {
                    return false
                }
                // Pinning a chat of another folder would move it to this one.
                return transaction.getPeerChatListIndex(peerId)?.0 == groupId
            }
        })
    }

    /// `current` with the chats of `lost` it does not have, each next to its neighbour in the old order. Nothing of
    /// `current` goes or changes its order. The limit is counted apart for secret chats, as for a single pin.
    static func merged(current: [PinnedItemId], lost: [PinnedItemId], limit: Int, isInList: (PinnedItemId) -> Bool) -> (itemIds: [PinnedItemId], restored: Restored) {
        var result = current
        var peerIds: [PeerId] = []
        var alreadyPinned = 0
        var missing = 0
        var overLimit = 0
        for (index, item) in lost.enumerated() {
            let peerId: PeerId
            switch item {
            case let .peer(id):
                peerId = id
            }
            if result.contains(item) {
                alreadyPinned += 1
                continue
            }
            if !isInList(item) {
                missing += 1
                continue
            }
            let isSecret = peerId.namespace == Namespaces.Peer.SecretChat
            let sameKind = result.filter { other in
                switch other {
                case let .peer(otherId):
                    return (otherId.namespace == Namespaces.Peer.SecretChat) == isSecret
                }
            }
            if sameKind.count >= limit {
                overLimit += 1
                continue
            }
            if let previous = lost[..<index].reversed().lazy.compactMap({ result.firstIndex(of: $0) }).first {
                result.insert(item, at: previous + 1)
            } else if let next = lost[(index + 1)...].lazy.compactMap({ result.firstIndex(of: $0) }).first {
                result.insert(item, at: next)
            } else {
                result.append(item)
            }
            peerIds.append(peerId)
        }
        return (result, Restored(peerIds: peerIds, alreadyPinned: alreadyPinned, missing: missing, overLimit: overLimit))
    }
}
