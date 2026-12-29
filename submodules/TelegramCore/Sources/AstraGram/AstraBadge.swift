import Foundation
import Postbox
import SwiftSignalKit

/// AstraGram: the mark of people who use AstraGram.
///
/// With "AstraGram badge" on, AstraGram tells the streak bot's server, and gets back the Telegram IDs of everyone who
/// has it on (`AstraBadgeSync` in AstraGramUI); the badge is drawn beside those users. The first versions put two
/// invisible characters (INVISIBLE SEPARATOR, INVISIBLE PLUS) at the end of the account's first name instead, but
/// Telegram drops them from names, so nobody saw the badge. A name that still has them counts too.
public enum AstraBadge {
    public static let marker = "\u{2063}\u{2064}"
    private static let markerScalars = Array("\u{2063}\u{2064}".unicodeScalars)

    /// Telegram's limit for a first name.
    public static let maxNameLength = 64

    public static func contains(_ string: String?) -> Bool {
        guard let string, !string.isEmpty else {
            return false
        }
        let scalars = Array(string.unicodeScalars)
        let count = AstraBadge.markerScalars.count
        if scalars.count < count {
            return false
        }
        for start in 0 ... (scalars.count - count) {
            if Array(scalars[start ..< start + count]) == AstraBadge.markerScalars {
                return true
            }
        }
        return false
    }

    public static func adding(to name: String) -> String {
        if AstraBadge.contains(name) {
            return name
        }
        return name + AstraBadge.marker
    }

    public static func removing(from name: String) -> String {
        var scalars = String.UnicodeScalarView()
        let all = Array(name.unicodeScalars)
        var i = 0
        let count = AstraBadge.markerScalars.count
        while i < all.count {
            if i + count <= all.count && Array(all[i ..< i + count]) == AstraBadge.markerScalars {
                i += count
                continue
            }
            scalars.append(all[i])
            i += 1
        }
        return String(scalars)
    }

    private static let usersKey = "astragram.badge.usersByAccount"

    /// The Telegram IDs of the users who show the badge, per account (each account asks the server about its own chats
    /// and contacts), as the server last gave them; kept for the next launch. A badge shows when any account has it.
    private static let usersByAccount = Atomic<[Int64: Set<Int64>]>(value: {
        var result: [Int64: Set<Int64>] = [:]
        if let stored = UserDefaults.standard.dictionary(forKey: AstraBadge.usersKey) as? [String: [NSNumber]] {
            for (account, ids) in stored {
                if let account = Int64(account) {
                    result[account] = Set(ids.map { $0.int64Value })
                }
            }
        }
        return result
    }())
    private static let users = Atomic<Set<Int64>>(value: AstraBadge.usersByAccount.with { Set($0.values.joined()) })

    /// Replaces an account's list of users who show the badge (an empty list hides the badges it gave).
    public static func setUsers(_ ids: Set<Int64>, accountPeerId: PeerId) {
        let account = accountPeerId.id._internalGetInt64Value()
        let previous = AstraBadge.users.with { $0 }
        var changed = false
        let all = AstraBadge.usersByAccount.modify { current in
            var current = current
            if current[account] != ids {
                changed = true
                if ids.isEmpty {
                    current.removeValue(forKey: account)
                } else {
                    current[account] = ids
                }
            }
            return current
        }
        if !changed {
            return
        }
        let union = Set(all.values.joined())
        let _ = AstraBadge.users.swap(union)
        var stored: [String: [NSNumber]] = [:]
        for (account, ids) in all {
            stored["\(account)"] = ids.map { NSNumber(value: $0) }
        }
        UserDefaults.standard.set(stored, forKey: AstraBadge.usersKey)
        UserDefaults.standard.removeObject(forKey: "astragram.badge.users")
        AstraMarks.changed()
        let difference = previous.symmetricDifference(union)
        if !difference.isEmpty {
            AstraBadge.changesPipe.putNext(difference)
        }
    }

    /// The answer about one person only: everyone else's badge stays as it is.
    public static func setUser(_ id: Int64, shows: Bool, accountPeerId: PeerId) {
        AstraBadge.mergeUsers(asked: [id], showing: shows ? [id] : [], accountPeerId: accountPeerId)
    }

    /// The answer about some people only: the badge of everyone not in `asked` stays as it is.
    public static func mergeUsers(asked: Set<Int64>, showing: Set<Int64>, accountPeerId: PeerId) {
        let account = accountPeerId.id._internalGetInt64Value()
        var ids = AstraBadge.usersByAccount.with { $0[account] ?? [] }
        ids.subtract(asked.subtracting([account]))
        ids.formUnion(showing)
        AstraBadge.setUsers(ids, accountPeerId: accountPeerId)
    }

    private static let changesPipe = ValuePipe<Set<Int64>>()

    /// Fires with the Telegram IDs of the people whose badge appeared or went, for rows that redraw one by one.
    public static var changes: Signal<Set<Int64>, NoError> {
        return AstraBadge.changesPipe.signal()
    }

    /// What is drawn beside these people's names changed in another way (`AstraPlus.setMarks`).
    static func notifyChanged(_ ids: Set<Int64>) {
        AstraBadge.changesPipe.putNext(ids)
    }

    // MARK: People seen

    /// Everyone whose name is drawn where a badge can be (a group's messages, its members, a search, a chat's title) is
    /// asked about, not only the chats and contacts. Drawing only notes the person here; `AstraBadgeSync` asks the
    /// server. Off until `setNotesSeen(true)`, so an extension, which never asks, keeps nothing.
    private final class SeenPeople {
        var isEnabled = false
        /// When each person was last asked about.
        var asked: [Int64: Double] = [:]
        var pending = Set<Int64>()
    }
    private static let seen = Atomic<SeenPeople>(value: SeenPeople())
    private static let seenPipe = ValuePipe<Void>()
    private static let seenInterval: Double = 30.0 * 60.0
    private static let seenRetryInterval: Double = 5.0 * 60.0
    private static let maxPendingSeen = 2000

    /// Fires when there is someone to ask about after there was nobody. On any queue.
    public static var seenUpdates: Signal<Void, NoError> {
        return AstraBadge.seenPipe.signal()
    }

    /// Starts or stops noting the people seen; whoever was noted before is forgotten.
    public static func setNotesSeen(_ value: Bool) {
        AstraBadge.seen.with { seen in
            seen.isEnabled = value
            seen.asked.removeAll()
            seen.pending.removeAll()
        }
    }

    /// The people waiting to be asked about are dropped: they were seen in another account.
    public static func dropPendingSeen() {
        AstraBadge.seen.with { seen in
            seen.pending.removeAll()
        }
    }

    /// Takes up to `count` people to ask about now.
    public static func takeSeen(count: Int) -> [Int64] {
        let now = CFAbsoluteTimeGetCurrent()
        return AstraBadge.seen.with { seen -> [Int64] in
            let result = Array(seen.pending.prefix(count))
            for id in result {
                seen.pending.remove(id)
                seen.asked[id] = now
            }
            return result
        }
    }

    public static var hasPendingSeen: Bool {
        return AstraBadge.seen.with { !$0.pending.isEmpty }
    }

    /// The server answered about these people another way: they need no question of their own for a while.
    public static func markSeenAsked(_ ids: Set<Int64>) {
        let now = CFAbsoluteTimeGetCurrent()
        AstraBadge.seen.with { seen in
            guard seen.isEnabled else {
                return
            }
            seen.pending.subtract(ids)
            for id in ids {
                seen.asked[id] = now
            }
        }
    }

    /// The server did not answer about these people: the next time they are drawn after a few minutes asks again.
    public static func seenFailed(_ ids: [Int64]) {
        let time = CFAbsoluteTimeGetCurrent() - AstraBadge.seenInterval + AstraBadge.seenRetryInterval
        AstraBadge.seen.with { seen in
            for id in ids where seen.asked[id] != nil {
                seen.asked[id] = time
            }
        }
    }

    private static func noteSeen(_ id: Int64) {
        let isFirst = AstraBadge.seen.with { seen -> Bool in
            guard seen.isEnabled, !seen.pending.contains(id), seen.pending.count < AstraBadge.maxPendingSeen else {
                return false
            }
            if let last = seen.asked[id], abs(CFAbsoluteTimeGetCurrent() - last) < AstraBadge.seenInterval {
                return false
            }
            seen.pending.insert(id)
            return seen.pending.count == 1
        }
        if isFirst {
            AstraBadge.seenPipe.putNext(Void())
        }
    }

    static func isAstraGramUser(_ peer: Peer) -> Bool {
        guard let user = peer as? TelegramUser, user.botInfo == nil else {
            return false
        }
        let id = user.id.id._internalGetInt64Value()
        AstraBadge.noteSeen(id)
        if AstraBadge.users.with({ $0.contains(id) }) {
            return true
        }
        return AstraBadge.contains(user.firstName) || AstraBadge.contains(user.lastName)
    }
}

/// AstraGram: the marks drawn beside names that come from outside the peer itself (the AstraGram badge, the streak
/// count). They change without the peer changing, so lists that show them redraw when `revision` moves.
public enum AstraMarks {
    private static let revisionValue = Atomic<Int>(value: 0)
    private static let pipe = ValuePipe<Int>()

    public static var revision: Int {
        return AstraMarks.revisionValue.with { $0 }
    }

    /// Fires with the new revision whenever a mark changes.
    public static var updates: Signal<Int, NoError> {
        return AstraMarks.pipe.signal()
    }

    public static func changed() {
        let revision = AstraMarks.revisionValue.modify { $0 + 1 }
        AstraMarks.pipe.putNext(revision)
    }
}

public extension Peer {
    /// Whether this user has the AstraGram mark in their name (see `AstraBadge`).
    var astraUsesAstraGram: Bool {
        return AstraBadge.isAstraGramUser(self)
    }
}

public extension EnginePeer {
    /// Whether this user has the AstraGram mark in their name (see `AstraBadge`).
    var astraUsesAstraGram: Bool {
        return AstraBadge.isAstraGramUser(self._asPeer())
    }
}
