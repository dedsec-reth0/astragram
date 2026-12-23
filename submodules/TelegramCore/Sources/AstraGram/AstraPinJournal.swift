import Foundation
import Postbox
import SwiftSignalKit

/// AstraGram: what changed the pinned chats of an account's folder, kept on this device to find out why pins vanish.
/// It works with the app's logs off, holds no titles and no texts, has a fixed size and is sent nowhere. It only
/// watches: no sync reads it. `AstraPinHistory` shows it to the user.
///
/// It is in the app's defaults (Library/Preferences), under `astragram.pinJournal.<account>.<folder>`:
/// - `log`: the latest changes: `t` (unix time), `source`, `before` and `after` (how many were pinned), for a server's
///   answer also `result`;
/// - `lost`: the same for changes that took pins off without the user, with `ids`: the whole order before;
/// - `last`: the order after the latest change.
public enum AstraPinJournal {
    public enum Source: String {
        /// The user pinned, unpinned or moved a chat on this device.
        case user
        /// The user brought lost pins back (`AstraPinHistory`).
        case restore
        /// A page of the chat list.
        case page
        /// The server's update (a chat pinned, unpinned or moved elsewhere).
        case update
        /// An account reset.
        case reset
        /// The pinned chats' sync wrote what it merged with the server's list (`before`: the list it replaced).
        case sync
        /// The order went out to the server (`before`: how many the server had, `after`: how many were sent).
        case send
        /// The server's answer to that order, in `result`.
        case answer
        /// The list was not what the latest entry left: something not named here changed it since.
        case other
    }

    static let maxEntries = 100
    static let maxLost = 20
    /// Above any account's real limit; keeps a broken list from growing the journal.
    static let maxIds = 200

    /// `after` replaced `before` in the folder.
    static func changed(accountPeerId: PeerId, groupId: PeerGroupId, source: Source, before: [PinnedItemId], after: [PinnedItemId]) {
        self.checkLast(accountPeerId: accountPeerId, groupId: groupId, current: before)
        if before != after {
            self.write(accountPeerId: accountPeerId, groupId: groupId, source: source, before: before, after: after)
        }
    }

    /// Notes a change made by something that writes no entry of its own (a chat archived, left or deleted). The first
    /// call only remembers the order.
    static func checkLast(accountPeerId: PeerId, groupId: PeerGroupId, current: [PinnedItemId]) {
        let key = self.key(accountPeerId: accountPeerId, groupId: groupId)
        guard let last = UserDefaults.standard.dictionary(forKey: key)?["last"] as? [NSNumber] else {
            UserDefaults.standard.set((UserDefaults.standard.dictionary(forKey: key) ?? [:]).merging(["last": self.ids(current)], uniquingKeysWith: { $1 }), forKey: key)
            return
        }
        if last != self.ids(current) {
            self.write(accountPeerId: accountPeerId, groupId: groupId, source: .other, before: last.map { .peer(PeerId($0.int64Value)) }, after: current)
        }
    }

    /// At the account's launch: remembers the order it starts with, or notes that it changed while nothing was noted.
    static func checkAtLaunch(postbox: Postbox, accountPeerId: PeerId) -> Signal<Void, NoError> {
        return postbox.transaction { transaction -> Void in
            for groupId in [PeerGroupId.root, Namespaces.PeerGroup.archive] {
                self.checkLast(accountPeerId: accountPeerId, groupId: groupId, current: transaction.getPinnedItemIds(groupId: groupId))
            }
        }
    }

    static func sent(accountPeerId: PeerId, groupId: PeerGroupId, serverCount: Int, sentCount: Int) {
        self.append(accountPeerId: accountPeerId, groupId: groupId, entry: self.entry(source: .send, before: serverCount, after: sentCount))
    }

    static func answered(accountPeerId: PeerId, groupId: PeerGroupId, sentCount: Int, accepted: Bool) {
        var entry = self.entry(source: .answer, before: sentCount, after: sentCount)
        entry["result"] = accepted ? "accepted" : "refused"
        self.append(accountPeerId: accountPeerId, groupId: groupId, entry: entry)
    }

    private static func write(accountPeerId: PeerId, groupId: PeerGroupId, source: Source, before: [PinnedItemId], after: [PinnedItemId]) {
        let entry = self.entry(source: source, before: before.count, after: after.count)
        var lost: [String: Any]?
        if source != .user && !Set(before).isSubset(of: Set(after)) {
            var value = entry
            value["ids"] = self.ids(before)
            lost = value
        }
        self.append(accountPeerId: accountPeerId, groupId: groupId, entry: entry, lost: lost, last: self.ids(after))
    }

    private static func entry(source: Source, before: Int, after: Int) -> [String: Any] {
        return ["t": Int(Date().timeIntervalSince1970), "source": source.rawValue, "before": before, "after": after]
    }

    private static func append(accountPeerId: PeerId, groupId: PeerGroupId, entry: [String: Any], lost: [String: Any]? = nil, last: [NSNumber]? = nil) {
        // One account's folder is written only inside its Postbox's transactions, one at a time.
        let key = self.key(accountPeerId: accountPeerId, groupId: groupId)
        var journal = UserDefaults.standard.dictionary(forKey: key) ?? [:]
        journal["log"] = Array(((journal["log"] as? [[String: Any]] ?? []) + [entry]).suffix(self.maxEntries))
        if let lost {
            journal["lost"] = Array(((journal["lost"] as? [[String: Any]] ?? []) + [lost]).suffix(self.maxLost))
        }
        if let last {
            journal["last"] = last
        }
        UserDefaults.standard.set(journal, forKey: key)
    }

    private static func ids(_ itemIds: [PinnedItemId]) -> [NSNumber] {
        return itemIds.prefix(self.maxIds).map { item in
            switch item {
            case let .peer(peerId):
                return NSNumber(value: peerId.toInt64())
            }
        }
    }

    static func key(accountPeerId: PeerId, groupId: PeerGroupId) -> String {
        return "astragram.pinJournal.\(accountPeerId.toInt64()).\(groupId.rawValue)"
    }
}
