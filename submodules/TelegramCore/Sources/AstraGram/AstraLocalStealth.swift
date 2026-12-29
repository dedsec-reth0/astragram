import Foundation
import Postbox
import SwiftSignalKit

/// AstraGram: the stories' stealth mode with Local Premium. The server gives it only to real Premium, so this device keeps
/// it itself: while it is on, no view is reported. A view already reported can not be taken back, so only the next ones
/// are hidden. An account with real Premium never gets here (`AstraLocalReactions.isLocal`).
enum AstraLocalStealth {
    struct Stored: Codable, Equatable {
        var activeUntil: Int32 = 0
        var cooldownUntil: Int32 = 0
        /// The authors whose stories were seen unreported, and until when nothing is reported to them: a view of a newer
        /// story reports the older ones too.
        var hidden: [Int64: Int32] = [:]
    }

    /// How long a story can be seen at most (Premium picks up to 48 hours).
    private static let storyPeriod: Int32 = 2 * 24 * 60 * 60

    private static let cached = Atomic<[PeerId: Stored]>(value: [:])

    private static func key(_ accountPeerId: PeerId) -> String {
        return "astragram.stealthMode.\(accountPeerId.toInt64())"
    }

    static func stored(_ accountPeerId: PeerId) -> Stored {
        if let stored = self.cached.with({ $0[accountPeerId] }) {
            return stored
        }
        var stored = Stored()
        if let data = UserDefaults.standard.data(forKey: self.key(accountPeerId)), let value = try? JSONDecoder().decode(Stored.self, from: data) {
            stored = value
        }
        let _ = self.cached.modify { all in
            var all = all
            all[accountPeerId] = stored
            return all
        }
        return stored
    }

    private static func store(_ stored: Stored, accountPeerId: PeerId) {
        let _ = self.cached.modify { all in
            var all = all
            all[accountPeerId] = stored
            return all
        }
        if let data = try? JSONEncoder().encode(stored) {
            UserDefaults.standard.set(data, forKey: self.key(accountPeerId))
        }
    }

    /// Turns it on, for as long as Telegram's.
    static func enable(accountPeerId: PeerId, period: Int32, cooldown: Int32, now: Int32) -> Stories.StealthModeState {
        var stored = self.stored(accountPeerId)
        stored.activeUntil = now + period
        stored.cooldownUntil = now + max(period, cooldown)
        self.store(stored, accountPeerId: accountPeerId)
        return Stories.StealthModeState(activeUntilTimestamp: stored.activeUntil, cooldownUntilTimestamp: stored.cooldownUntil)
    }

    /// The mode to show for `server`, what the server says of it: without real Premium it knows of none.
    static func state(over server: Stories.StealthModeState, transaction: Transaction, accountPeerId: PeerId, now: Int32) -> Stories.StealthModeState {
        guard AstraLocalReactions.isLocal(transaction: transaction, accountPeerId: accountPeerId) else {
            return server
        }
        let stored = self.stored(accountPeerId)
        guard stored.cooldownUntil > now else {
            return server
        }
        return Stories.StealthModeState(activeUntilTimestamp: stored.activeUntil, cooldownUntilTimestamp: stored.cooldownUntil)
    }

    /// Whether a view of a story of `peerId` is not to be reported; it is then remembered as a hidden one.
    static func hidesView(of peerId: PeerId, accountPeerId: PeerId, now: Int32) -> Bool {
        var stored = self.stored(accountPeerId)
        if stored.activeUntil > now {
            stored.hidden = stored.hidden.filter { $0.value > now }
            stored.hidden[peerId.toInt64()] = now + self.storyPeriod
            self.store(stored, accountPeerId: accountPeerId)
            return true
        }
        return (stored.hidden[peerId.toInt64()] ?? 0) > now
    }

    static func reset(accountPeerId: PeerId) {
        self.store(Stored(), accountPeerId: accountPeerId)
    }
}
