import Foundation
import Postbox
import SwiftSignalKit

/// AstraGram: visual gifts worn as a status. An AstraGram user can wear one of their AstraGram gifts beside their name;
/// other AstraGram apps learn it from the streak bot's server and show it in place of the user's Telegram emoji status,
/// on this device only. Everyone without AstraGram keeps seeing the user's own Telegram status, which the server never
/// gets. The status the server sends is kept (`realStatus`), so taking the gift off brings it back at once.
public enum AstraWornGifts {
    private struct Stored: Codable {
        var worn: [String: PeerEmojiStatus]
        /// The status the server last sent for each user wearing a gift (nil: none).
        var real: [String: StoredStatus]
        /// What each account's storage was last drawn with, by account: every account has a storage of its own, so a
        /// gift taken off has to be taken off in each (nil: saved before this was kept).
        var applied: [String: [String: PeerEmojiStatus]]?
    }

    private struct StoredStatus: Codable {
        var status: PeerEmojiStatus?
    }

    private static let storageKey = "astragram.wornGifts"

    private static let state = Atomic<Stored>(value: AstraWornGifts.load())

    private static func load() -> Stored {
        if let data = UserDefaults.standard.data(forKey: AstraWornGifts.storageKey), let stored = try? JSONDecoder().decode(Stored.self, from: data) {
            return stored
        }
        return Stored(worn: [:], real: [:])
    }

    private static func save(_ stored: Stored) {
        if let data = try? JSONEncoder().encode(stored) {
            UserDefaults.standard.set(data, forKey: AstraWornGifts.storageKey)
        }
    }

    /// An account of this device picked a Telegram emoji status itself (by its peer id). AstraGram takes off the gift
    /// the account wears on its server, so the status picked is what everyone sees.
    public static let ownStatusPicked = ValuePipe<PeerId>()

    /// Called when the account picks an emoji status: a worn gift would show in its place on this device and hide the
    /// pick, so it stops showing at once, and `ownStatusPicked` tells AstraGram to take it off on the server.
    static func ownStatusWillChange(accountPeerId: PeerId) {
        let key = "\(accountPeerId.id._internalGetInt64Value())"
        guard AstraWornGifts.state.with({ $0.worn[key] != nil }) else {
            return
        }
        let updated = AstraWornGifts.state.modify { current in
            var current = current
            current.worn[key] = nil
            current.applied?[key]?[key] = nil
            // Another account's storage may still show the gift: it needs the status to put back.
            if !(current.applied ?? [:]).values.contains(where: { $0[key] != nil }) {
                current.real[key] = nil
            }
            return current
        }
        AstraWornGifts.save(updated)
        AstraWornGifts.ownStatusPicked.putNext(accountPeerId)
    }

    /// The status the user's gift shows as, when they wear one.
    public static func wornStatus(userId: Int64) -> PeerEmojiStatus? {
        return AstraWornGifts.state.with { $0.worn["\(userId)"] }
    }

    /// The user's own Telegram status (what people without AstraGram see), when they wear a gift: `.some(nil)` is no
    /// status; nil when they wear none or the server has not sent it yet.
    public static func realStatus(userId: Int64) -> PeerEmojiStatus?? {
        return AstraWornGifts.state.with { state -> PeerEmojiStatus?? in
            guard state.worn["\(userId)"] != nil else {
                return nil
            }
            return state.real["\(userId)"].map { $0.status }
        }
    }

    /// `user` as AstraGram shows it: with their worn gift as the status (the server's status kept aside).
    static func applying(_ user: TelegramUser) -> TelegramUser {
        let key = "\(user.id.id._internalGetInt64Value())"
        guard let worn = AstraWornGifts.state.with({ $0.worn[key] }) else {
            return user
        }
        if user.emojiStatus != worn {
            let changed = AstraWornGifts.state.modify { current in
                var current = current
                current.real[key] = StoredStatus(status: user.emojiStatus)
                return current
            }
            AstraWornGifts.save(changed)
            return user.withUpdatedEmojiStatus(worn)
        }
        return user
    }

    enum Redraw: Equatable {
        case keep
        /// `keepsStored`: the status in the storage is Telegram's own and is kept for later.
        case wear(PeerEmojiStatus, keepsStored: Bool)
        case takeOff
    }

    /// What to do with a user whose status in an account's storage is `stored`, when the gift they wear is now `new` and
    /// that storage was last drawn with `previous` (`shown`: what `applying` drew until now, for any account). A switch
    /// from another gift finds that gift's status stored: it is ours, and the server's status kept before stays.
    static func redraw(stored: PeerEmojiStatus?, new: PeerEmojiStatus?, previous: PeerEmojiStatus?, shown: PeerEmojiStatus?) -> Redraw {
        let isOurs = stored != nil && (stored == previous || stored == shown)
        if let new {
            return stored == new ? .keep : .wear(new, keepsStored: !isOurs)
        }
        return isOurs ? .takeOff : .keep
    }

    /// Replaces the worn statuses this device knows of with `worn` (by Telegram ID), and redraws the users in
    /// `account`'s storage whose status changed.
    public static func update(_ worn: [Int64: PeerEmojiStatus], account: Account) -> Signal<Never, NoError> {
        let new = Dictionary(uniqueKeysWithValues: worn.map { ("\($0.key)", $0.value) })
        let accountKey = "\(account.peerId.id._internalGetInt64Value())"
        var previous: [String: PeerEmojiStatus] = [:]
        var shown: [String: PeerEmojiStatus] = [:]
        var real: [String: StoredStatus] = [:]
        let updated = AstraWornGifts.state.modify { current in
            var current = current
            // An account not drawn yet since `applied` is kept: the one list there was is taken as its own.
            previous = current.applied?[accountKey] ?? current.worn
            shown = current.worn
            real = current.real
            // `applying` draws these for every account from now on, before the others' own update.
            var applied = (current.applied ?? [:]).mapValues { $0.merging(new, uniquingKeysWith: { old, _ in old }) }
            applied[accountKey] = new
            current.applied = applied
            current.worn = new
            // Another account still showing a gift taken off here needs the status to put back.
            current.real = current.real.filter { item in applied.values.contains(where: { $0[item.key] != nil }) }
            return current
        }
        // Those worn too: the account's storage may still hold statuses that were not applied yet.
        let changedIds = Set(new.keys).union(previous.keys).union(shown.keys)
        AstraWornGifts.save(updated)
        let (drawn, last, statuses) = (previous, shown, real)
        return account.postbox.transaction { transaction -> Void in
            var peers: [Peer] = []
            for key in changedIds {
                guard let id = Int64(key), let user = transaction.getPeer(PeerId(namespace: Namespaces.Peer.CloudUser, id: PeerId.Id._internalFromInt64Value(id))) as? TelegramUser else {
                    continue
                }
                switch AstraWornGifts.redraw(stored: user.emojiStatus, new: new[key], previous: drawn[key], shown: last[key]) {
                case .keep:
                    break
                case let .wear(status, keepsStored):
                    // What the server sent, kept for when the gift is taken off.
                    if keepsStored {
                        let kept = AstraWornGifts.state.modify { current in
                            var current = current
                            current.real[key] = StoredStatus(status: user.emojiStatus)
                            return current
                        }
                        AstraWornGifts.save(kept)
                    }
                    peers.append(user.withUpdatedEmojiStatus(status))
                case .takeOff:
                    // The status the server last sent comes back.
                    peers.append(user.withUpdatedEmojiStatus(statuses[key]?.status))
                }
            }
            if !peers.isEmpty {
                updatePeersCustom(transaction: transaction, peers: peers, update: { _, updated in updated })
            }
        }
        |> ignoreValues
    }
}
