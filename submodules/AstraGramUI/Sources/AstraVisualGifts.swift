import Foundation
import UIKit
import SwiftSignalKit
import TelegramCore
import AccountContext

/// A visual gift one AstraGram user gave another (`AstraVisualGifts`), as the server keeps it.
public struct AstraReceivedGift: Codable, Equatable {
    /// The server's ID: the recipient takes the gift off with it.
    public var id: Int64
    public var gift: Int64
    /// The giver's Telegram ID (0: an anonymous giver, for anyone but the recipient).
    public var from: Int64
    public var date: Int32
    /// What the giver wrote with the gift.
    public var text: String? = nil
    /// The giver's name is kept from everyone but the recipient.
    public var anonymous: Bool? = nil
    /// What the recipient set on it.
    public var meta: AstraGiftMeta? = nil
    /// This account gave it and may take it back, as the server says (nil from a server that cannot take gifts back).
    public var canTakeBack: Bool? = nil
}

/// The look a visual gift was upgraded to, as Telegram's unique gifts have: the names of a model, a pattern and a
/// backdrop from Telegram's list for the gift, and AstraGram's own number for it.
public struct AstraUniqueLook: Codable, Equatable {
    public var number: Int32
    public var model: String
    public var pattern: String
    public var backdrop: String
}

/// What a visual gift's owner set on it, as on Telegram's own gifts.
public struct AstraGiftMeta: Codable, Equatable {
    /// When it was pinned to the top of the profile (pinned gifts go in that order); nil: not pinned.
    public var pinnedAt: Int32?
    /// Shown to its owner only.
    public var hidden: Bool?
    public var unique: AstraUniqueLook?

    public var isPinned: Bool {
        return (self.pinnedAt ?? 0) > 0
    }

    public var isHidden: Bool {
        return self.hidden == true
    }
}

/// The visual gift someone wears as their status.
public struct AstraWornGift: Codable, Equatable {
    public var ref: String
    public var gift: Int64
    public var unique: AstraUniqueLook?
}

/// AstraGram: visual gifts. In the gift shop a user puts any of Telegram's gifts on their profile, or gives one to
/// someone, without buying it. The gifts are drawn only in AstraGram, with an "AstraGram" ribbon so nobody takes them
/// for bought ones: on the user's own profile at once, and on other AstraGram users' profiles through the streak bot's
/// server, which hands an app the lists of the people in its own chats and contacts only (as with the AstraGram badge).
public enum AstraVisualGifts {
    /// The most gifts one profile shows (the server keeps as many).
    public static let maxGifts = 100

    /// One visual gift on a profile: put there by its owner (`received` nil) or given by someone.
    public struct Entry: Equatable {
        public var gift: Int64
        public var date: Int32
        public var received: AstraReceivedGift?
        public var meta: AstraGiftMeta = AstraGiftMeta()
        /// The own upgraded gift still shows who gave it, when and with what words; here so that a change redraws the lists.
        public var keepsOriginalInfo = false

        /// How the server names this gift on its owner's profile.
        public var ref: String {
            if let received = self.received {
                return "r\(received.id)"
            }
            return "o\(self.gift)"
        }
    }

    /// The most visual gifts pinned to the top of a profile, as in Telegram (the server allows as many).
    public static let maxPinned = 6

    private static let refreshInterval: Double = 30.0 * 60.0
    private static var timers: [EnginePeer.Id: SwiftSignalKit.Timer] = [:]
    /// The account (session) each timer was started for: a new login of the same account gets a new one.
    private static var timerAccountIds: [EnginePeer.Id: ObjectIdentifier] = [:]
    private static let changedPromise = ValuePromise<Int>(0, ignoreRepeated: true)
    private static var revision = 0

    private static func mineKey(_ accountPeerId: EnginePeer.Id) -> String {
        return "astra.visualGifts.mine.\(accountPeerId.toInt64())"
    }

    /// When each of the account's own gifts was put on (shown on the gift's screen).
    private static func mineDatesKey(_ accountPeerId: EnginePeer.Id) -> String {
        return "astra.visualGifts.mineDates.\(accountPeerId.toInt64())"
    }

    /// Set while the account's own list has changed and the server has not taken it yet.
    private static func unsentKey(_ accountPeerId: EnginePeer.Id) -> String {
        return "astra.visualGifts.unsent.\(accountPeerId.toInt64())"
    }

    /// Set once the server has taken (or handed over) this account's list. A list from before that (version 1.0.26 kept
    /// lists the server never got) counts as unsent.
    private static func syncedKey(_ accountPeerId: EnginePeer.Id) -> String {
        return "astra.visualGifts.synced.\(accountPeerId.toInt64())"
    }

    private static func mergeKey(_ accountPeerId: EnginePeer.Id) -> String {
        return "astra.visualGifts.mergeAfterLink.\(accountPeerId.toInt64())"
    }

    /// After the account connects with a new token, the next server list is merged with the gifts on this device rather
    /// than taken over them (bug: gifts vanished after reconnecting, as the server had deleted them on the unlink and
    /// sent back an empty list, which then replaced the device's). Merged, not sent as they are, so a device with an
    /// older list does not take off what another device of the account put on meanwhile.
    static func markUnsentAfterLink(accountPeerId: EnginePeer.Id) {
        if !AstraVisualGifts.mine(accountPeerId: accountPeerId).isEmpty {
            UserDefaults.standard.set(true, forKey: AstraVisualGifts.mergeKey(accountPeerId))
        }
    }

    private static func isUnsent(_ accountPeerId: EnginePeer.Id) -> Bool {
        if UserDefaults.standard.bool(forKey: AstraVisualGifts.unsentKey(accountPeerId)) {
            return true
        }
        return !UserDefaults.standard.bool(forKey: AstraVisualGifts.syncedKey(accountPeerId)) && !AstraVisualGifts.mine(accountPeerId: accountPeerId).isEmpty
    }

    private static func othersKey(_ accountPeerId: EnginePeer.Id) -> String {
        return "astra.visualGifts.others.\(accountPeerId.toInt64())"
    }

    private static func othersDateKey(_ accountPeerId: EnginePeer.Id) -> String {
        return "astra.visualGifts.othersDate.\(accountPeerId.toInt64())"
    }

    private static func receivedKey(_ accountPeerId: EnginePeer.Id) -> String {
        return "astra.visualGifts.received.\(accountPeerId.toInt64())"
    }

    private static func mineReceivedKey(_ accountPeerId: EnginePeer.Id) -> String {
        return "astra.visualGifts.mineReceived.\(accountPeerId.toInt64())"
    }

    private static func mineMetaKey(_ accountPeerId: EnginePeer.Id) -> String {
        return "astra.visualGifts.mineMeta.\(accountPeerId.toInt64())"
    }

    private static func othersMetaKey(_ accountPeerId: EnginePeer.Id) -> String {
        return "astra.visualGifts.othersMeta.\(accountPeerId.toInt64())"
    }

    private static func wornKey(_ accountPeerId: EnginePeer.Id) -> String {
        return "astra.visualGifts.worn.\(accountPeerId.toInt64())"
    }

    /// What the account set on its own gifts, by gift ID.
    private static func mineMeta(accountPeerId: EnginePeer.Id) -> [String: AstraGiftMeta] {
        return AstraVisualGifts.decode([String: AstraGiftMeta].self, key: AstraVisualGifts.mineMetaKey(accountPeerId)) ?? [:]
    }

    /// What other people set on their own gifts, by Telegram ID and gift ID.
    private static func othersMeta(accountPeerId: EnginePeer.Id) -> [String: [String: AstraGiftMeta]] {
        return AstraVisualGifts.decode([String: [String: AstraGiftMeta]].self, key: AstraVisualGifts.othersMetaKey(accountPeerId)) ?? [:]
    }

    /// The gifts worn as a status, by Telegram ID.
    public static func worn(accountPeerId: EnginePeer.Id) -> [Int64: AstraWornGift] {
        let stored = AstraVisualGifts.decode([String: AstraWornGift].self, key: AstraVisualGifts.wornKey(accountPeerId)) ?? [:]
        var result: [Int64: AstraWornGift] = [:]
        for (user, gift) in stored {
            if let user = Int64(user) {
                result[user] = gift
            }
        }
        return result
    }

    /// The account's own gifts, in the order they were put on.
    public static func mine(accountPeerId: EnginePeer.Id) -> [Int64] {
        let stored = UserDefaults.standard.stringArray(forKey: AstraVisualGifts.mineKey(accountPeerId)) ?? []
        return stored.compactMap { Int64($0) }
    }

    private static func mineDates(accountPeerId: EnginePeer.Id) -> [String: Int32] {
        return (UserDefaults.standard.dictionary(forKey: AstraVisualGifts.mineDatesKey(accountPeerId)) as? [String: NSNumber] ?? [:]).mapValues { $0.int32Value }
    }

    /// The other people's own gifts this account last got from the server, by their Telegram ID.
    private static func others(accountPeerId: EnginePeer.Id) -> [Int64: [Int64]] {
        guard let stored = UserDefaults.standard.dictionary(forKey: AstraVisualGifts.othersKey(accountPeerId)) as? [String: [String]] else {
            return [:]
        }
        var result: [Int64: [Int64]] = [:]
        for (user, gifts) in stored {
            if let user = Int64(user) {
                result[user] = gifts.compactMap { Int64($0) }
            }
        }
        return result
    }

    private static func decode<T: Decodable>(_ type: T.Type, key: String) -> T? {
        guard let data = UserDefaults.standard.data(forKey: key) else {
            return nil
        }
        return try? JSONDecoder().decode(type, from: data)
    }

    private static func encode<T: Encodable>(_ value: T, key: String) {
        if let data = try? JSONEncoder().encode(value) {
            UserDefaults.standard.set(data, forKey: key)
        }
    }

    /// The gifts others gave the people this account knows, by their Telegram ID.
    private static func received(accountPeerId: EnginePeer.Id) -> [Int64: [AstraReceivedGift]] {
        let stored = AstraVisualGifts.decode([String: [AstraReceivedGift]].self, key: AstraVisualGifts.receivedKey(accountPeerId)) ?? [:]
        var result: [Int64: [AstraReceivedGift]] = [:]
        for (user, gifts) in stored {
            if let user = Int64(user) {
                result[user] = gifts
            }
        }
        return result
    }

    /// The gifts others gave this account.
    private static func mineReceived(accountPeerId: EnginePeer.Id) -> [AstraReceivedGift] {
        return AstraVisualGifts.decode([AstraReceivedGift].self, key: AstraVisualGifts.mineReceivedKey(accountPeerId)) ?? []
    }

    /// Stores what the server says about the gifts given to this account. A gift card in a chat is shown only for a
    /// gift the server confirms as given by that chat's author, so pasted text cannot pass for a gift.
    private static func storeMineReceived(_ list: [AstraReceivedGift], accountPeerId: EnginePeer.Id) {
        AstraVisualGifts.encode(list, key: AstraVisualGifts.mineReceivedKey(accountPeerId))
        AstraVisualGifts.confirmGiftCards(list, accountPeerId: accountPeerId)
    }

    private static func confirmGiftCards(_ list: [AstraReceivedGift], accountPeerId: EnginePeer.Id) {
        AstraGiftMessage.setConfirmed(list.map { (from: $0.from, gift: $0.gift) }, accountPeerId: accountPeerId)
    }

    /// The accounts asked for in the last 15 seconds.
    private static var cardChecks = Set<EnginePeer.Id>()

    /// A gift message came whose gift this account does not know of yet: the server is asked for the account's gifts
    /// (nobody else's), or a real gift would show as text until the next half-hourly refresh. Many such messages at once
    /// (someone pasting them) make one request in 15 seconds.
    static func checkGiftCards(context: AccountContext) {
        let accountPeerId = context.account.peerId
        guard AstraStreakBot.isLinked(accountPeerId: accountPeerId), AstraVisualGifts.cardChecks.insert(accountPeerId).inserted else {
            return
        }
        // A moment later, with the other messages of the same screen.
        Queue.mainQueue().after(1.0, {
            let _ = AstraGiftMessage.takeMissedCheck(accountPeerId: accountPeerId)
            let ownChanges = AstraVisualGifts.ownChanges[accountPeerId]
            AstraStreakBot.visualGifts(accountPeerId: accountPeerId, set: nil, check: [], completion: { result in
                Queue.mainQueue().async {
                    if let result, result.status == 200 {
                        AstraVisualGifts.storeOwn(result, context: context, replaceLooks: false, isOwnCurrent: ownChanges == AstraVisualGifts.ownChanges[accountPeerId])
                    }
                }
            })
        })
        Queue.mainQueue().after(15.0, {
            AstraVisualGifts.cardChecks.remove(accountPeerId)
            if AstraGiftMessage.takeMissedCheck(accountPeerId: accountPeerId) {
                AstraVisualGifts.checkGiftCards(context: context)
            }
        })
    }

    /// How many times each account's own gifts were changed from this device (when a change starts and when it is
    /// answered). A refresh asked before a change and answered after it brings the gifts as they were before.
    private static var ownChanges: [EnginePeer.Id: Int] = [:]

    private static func noteOwnChange(_ accountPeerId: EnginePeer.Id) {
        AstraVisualGifts.ownChanges[accountPeerId, default: 0] += 1
    }

    private static func changed() {
        AstraVisualGifts.revision += 1
        AstraVisualGifts.changedPromise.set(AstraVisualGifts.revision)
    }

    /// The visual gifts of `peerId` as this account sees them, newest given first, then the ones put on by the owner.
    public static func entries(accountPeerId: EnginePeer.Id, peerId: EnginePeer.Id) -> [Entry] {
        guard peerId.namespace == Namespaces.Peer.CloudUser else {
            return []
        }
        let own: [Int64]
        let given: [AstraReceivedGift]
        var dates: [String: Int32] = [:]
        let ownMeta: [String: AstraGiftMeta]
        if peerId == accountPeerId {
            own = AstraVisualGifts.mine(accountPeerId: accountPeerId)
            given = AstraVisualGifts.mineReceived(accountPeerId: accountPeerId)
            dates = AstraVisualGifts.mineDates(accountPeerId: accountPeerId)
            ownMeta = AstraVisualGifts.mineMeta(accountPeerId: accountPeerId)
        } else {
            let user = peerId.id._internalGetInt64Value()
            own = AstraVisualGifts.others(accountPeerId: accountPeerId)[user] ?? []
            given = AstraVisualGifts.received(accountPeerId: accountPeerId)[user] ?? []
            let date = (UserDefaults.standard.dictionary(forKey: AstraVisualGifts.othersDateKey(accountPeerId))?["\(user)"] as? NSNumber)?.int32Value ?? 0
            for id in own {
                dates["\(id)"] = date
            }
            ownMeta = AstraVisualGifts.othersMeta(accountPeerId: accountPeerId)["\(user)"] ?? [:]
        }
        // A gift with no known date shows today's rather than 1970's (the start of the day, so it stays the same and the
        // item still matches its entry).
        let fallback = Int32(Date().timeIntervalSince1970) / 86400 * 86400
        return given.map { Entry(gift: $0.gift, date: $0.date, received: $0, meta: $0.meta ?? AstraGiftMeta()) } + own.map { Entry(gift: $0, date: (dates["\($0)"] ?? 0) > 0 ? dates["\($0)"]! : fallback, received: nil, meta: ownMeta["\($0)"] ?? AstraGiftMeta()) }
    }

    public static func hasGifts(accountPeerId: EnginePeer.Id, peerId: EnginePeer.Id) -> Bool {
        return !AstraVisualGifts.entries(accountPeerId: accountPeerId, peerId: peerId).isEmpty
    }

    public static func entriesSignal(accountPeerId: EnginePeer.Id, peerId: EnginePeer.Id) -> Signal<[Entry], NoError> {
        return AstraVisualGifts.changedPromise.get()
        |> map { _ -> [Entry] in
            var entries = AstraVisualGifts.entries(accountPeerId: accountPeerId, peerId: peerId)
            if peerId == accountPeerId {
                let refs = Set(UserDefaults.standard.stringArray(forKey: AstraVisualGifts.originalInfoKey(accountPeerId)) ?? [])
                for index in entries.indices {
                    entries[index].keepsOriginalInfo = refs.contains(entries[index].ref)
                }
            }
            return entries
        }
        |> distinctUntilChanged
    }

    /// One gift put on the account's own list or taken off it here that the server has not taken yet. Each is told on its
    /// own: a whole list would take off what another device of the account put on meanwhile.
    private struct ListChange: Codable, Equatable {
        var gift: Int64
        var isAdded: Bool
        /// What it cost, to give back when the server has no room for it.
        var price: Int64?
        /// The server was asked already, and the answer may have been lost.
        var isTried: Bool?
    }

    private static func listChangesKey(_ accountPeerId: EnginePeer.Id) -> String {
        return "astra.visualGifts.listChanges.\(accountPeerId.toInt64())"
    }

    private static func listChanges(accountPeerId: EnginePeer.Id) -> [ListChange] {
        return AstraVisualGifts.decode([ListChange].self, key: AstraVisualGifts.listChangesKey(accountPeerId)) ?? []
    }

    private static func setListChanges(_ changes: [ListChange], accountPeerId: EnginePeer.Id) {
        if changes.isEmpty {
            UserDefaults.standard.removeObject(forKey: AstraVisualGifts.listChangesKey(accountPeerId))
        } else {
            AstraVisualGifts.encode(changes, key: AstraVisualGifts.listChangesKey(accountPeerId))
        }
    }

    private static func applying(_ changes: [ListChange], to list: [Int64]) -> [Int64] {
        var list = list
        for change in changes {
            if !change.isAdded {
                list.removeAll(where: { $0 == change.gift })
            } else if !list.contains(change.gift) {
                list.append(change.gift)
            }
        }
        return list
    }

    private static func storeMine(_ list: [Int64], accountPeerId: EnginePeer.Id) {
        if list != AstraVisualGifts.mine(accountPeerId: accountPeerId) {
            UserDefaults.standard.set(list.map { "\($0)" }, forKey: AstraVisualGifts.mineKey(accountPeerId))
            AstraVisualGifts.changed()
        }
    }

    /// Puts a gift bought for `price` on the account's profile, and tells the server.
    static func addMine(context: AccountContext, gift: Int64, price: Int64) {
        let accountPeerId = context.account.peerId
        var dates = AstraVisualGifts.mineDates(accountPeerId: accountPeerId)
        dates["\(gift)"] = Int32(Date().timeIntervalSince1970)
        UserDefaults.standard.set(dates.mapValues { NSNumber(value: $0) }, forKey: AstraVisualGifts.mineDatesKey(accountPeerId))
        AstraVisualGifts.changeMine(context: context, ListChange(gift: gift, isAdded: true, price: price))
    }

    /// Takes one of the account's own gifts off its profile.
    static func removeMine(context: AccountContext, gift: Int64) {
        AstraVisualGifts.changeMine(context: context, ListChange(gift: gift, isAdded: false))
    }

    private static func changeMine(context: AccountContext, _ change: ListChange) {
        let accountPeerId = context.account.peerId
        AstraVisualGifts.noteOwnChange(accountPeerId)
        AstraVisualGifts.setListChanges(AstraVisualGifts.listChanges(accountPeerId: accountPeerId) + [change], accountPeerId: accountPeerId)
        AstraVisualGifts.storeMine(AstraVisualGifts.applying([change], to: AstraVisualGifts.mine(accountPeerId: accountPeerId)), accountPeerId: accountPeerId)
        AstraVisualGifts.sendMine(context: context, completion: { sent in
            if !sent {
                // Right after connecting, the server may not know the token yet: one more try soon, then every half hour.
                Queue.mainQueue().after(30.0, {
                    AstraVisualGifts.refresh(context: context, sendMine: false, completion: { _ in })
                })
            }
        })
    }

    /// Who waits for the end of the sending under way, by account.
    private static var listWaiters: [EnginePeer.Id: [(Bool) -> Void]] = [:]

    /// Tells the server the waiting changes of the own list, one after another (main queue); true when none is left.
    private static func sendMine(context: AccountContext, completion: @escaping (Bool) -> Void) {
        let accountPeerId = context.account.peerId
        guard !AstraVisualGifts.listChanges(accountPeerId: accountPeerId).isEmpty || AstraVisualGifts.isUnsent(accountPeerId) || UserDefaults.standard.bool(forKey: AstraVisualGifts.mergeKey(accountPeerId)) else {
            completion(true)
            return
        }
        guard AstraStreakBot.isAvailable, AstraStreakBot.isLinked(accountPeerId: accountPeerId) else {
            completion(false)
            return
        }
        if AstraVisualGifts.listWaiters[accountPeerId] != nil {
            AstraVisualGifts.listWaiters[accountPeerId]?.append(completion)
            return
        }
        AstraVisualGifts.listWaiters[accountPeerId] = [completion]

        // Bought here while another device already had the same: one more of the kind.
        var others: [ListChange] = []

        func finish(_ sent: Bool) {
            for waiter in AstraVisualGifts.listWaiters.removeValue(forKey: accountPeerId) ?? [] {
                waiter(sent)
            }
            for item in others {
                AstraVisualGifts.addAnother(context: context, gift: item.gift, completion: { result in
                    switch result {
                    case .done:
                        break
                    case .limit:
                        AstraVisualGifts.returnStars(context: context, item, isFull: true)
                    default:
                        AstraVisualGifts.returnStars(context: context, item, isFull: false)
                    }
                })
            }
        }
        func ask(_ change: AstraStreakBot.VisualGiftsChange, completion: @escaping (AstraStreakBot.VisualGiftsResult?) -> Void) {
            AstraVisualGifts.noteOwnChange(accountPeerId)
            AstraStreakBot.visualGifts(accountPeerId: accountPeerId, change: change, check: [], completion: { result in
                Queue.mainQueue().async {
                    AstraVisualGifts.noteOwnChange(accountPeerId)
                    completion(result)
                }
            })
        }
        func drop(_ count: Int) {
            AstraVisualGifts.setListChanges(Array(AstraVisualGifts.listChanges(accountPeerId: accountPeerId).dropFirst(count)), accountPeerId: accountPeerId)
        }
        func replaceList(_ list: [Int64], completion: @escaping () -> Void) {
            var change = AstraStreakBot.VisualGiftsChange()
            change.set = Array(list.prefix(AstraVisualGifts.maxGifts))
            ask(change, completion: { result in
                guard let result, result.status == 200 else {
                    finish(false)
                    return
                }
                completion()
                AstraVisualGifts.storeOwn(result, context: context, replaceLooks: false)
                next()
            })
        }
        func next() {
            let isUnsent = AstraVisualGifts.isUnsent(accountPeerId)
            if isUnsent || UserDefaults.standard.bool(forKey: AstraVisualGifts.mergeKey(accountPeerId)) {
                // A list from a version that sent it whole, or one the server lost: it is put together with the server's.
                // After a new connection only a server with none gets it, before any change: the answer to a change would
                // have that one gift and take the others off here.
                ask(AstraStreakBot.VisualGiftsChange(), completion: { result in
                    guard let result, result.status == 200, let server = result.mine else {
                        finish(false)
                        return
                    }
                    let added = Set(AstraVisualGifts.listChanges(accountPeerId: accountPeerId).filter { $0.isAdded }.map { $0.gift })
                    let missing = isUnsent || server.isEmpty ? AstraVisualGifts.mine(accountPeerId: accountPeerId).filter { !server.contains($0) && !added.contains($0) } : []
                    let taken: () -> Void = {
                        UserDefaults.standard.removeObject(forKey: AstraVisualGifts.unsentKey(accountPeerId))
                        UserDefaults.standard.removeObject(forKey: AstraVisualGifts.mergeKey(accountPeerId))
                        UserDefaults.standard.set(true, forKey: AstraVisualGifts.syncedKey(accountPeerId))
                    }
                    if missing.isEmpty || server.count >= AstraVisualGifts.maxGifts {
                        taken()
                        AstraVisualGifts.storeOwn(result, context: context, replaceLooks: false)
                        next()
                    } else {
                        replaceList(server + missing, completion: taken)
                    }
                })
                return
            }
            var changes = AstraVisualGifts.listChanges(accountPeerId: accountPeerId)
            guard let item = changes.first else {
                finish(true)
                return
            }
            changes[0].isTried = true
            AstraVisualGifts.setListChanges(changes, accountPeerId: accountPeerId)
            var change = AstraStreakBot.VisualGiftsChange()
            change.own = (gift: item.gift, isAdded: item.isAdded)
            ask(change, completion: { result in
                guard let result else {
                    finish(false)
                    return
                }
                guard result.status == 200 else {
                    // The list is full.
                    drop(1)
                    if item.isAdded {
                        AstraVisualGifts.storeMine(AstraVisualGifts.mine(accountPeerId: accountPeerId).filter { $0 != item.gift }, accountPeerId: accountPeerId)
                        AstraVisualGifts.returnStars(context: context, item, isFull: true)
                    }
                    next()
                    return
                }
                guard let isChanged = result.ownChanged else {
                    // A server before `own` did nothing: its list with the changes goes back whole.
                    let waiting = AstraVisualGifts.listChanges(accountPeerId: accountPeerId)
                    guard let server = result.mine else {
                        finish(false)
                        return
                    }
                    replaceList(AstraVisualGifts.applying(waiting, to: server), completion: { drop(waiting.count) })
                    return
                }
                drop(1)
                if item.isAdded && !isChanged && item.isTried != true {
                    others.append(item)
                }
                AstraVisualGifts.storeOwn(result, context: context, replaceLooks: false)
                next()
            })
        }
        next()
    }

    /// The server did not take a gift that was paid for; `isFull`: the profile has no room.
    private static func returnStars(context: AccountContext, _ item: ListChange, isFull: Bool) {
        guard let price = item.price, price > 0 else {
            return
        }
        let accountPeerId = context.account.peerId
        AstraVisualStars.giveBack(price, accountPeerId: accountPeerId)
        astraNoteStars(.returned, price, gift: AstraGiftMessage.gift(id: item.gift)?.title, giftId: item.gift, accountPeerId: accountPeerId)
        let isRussian = context.sharedContext.currentPresentationData.with { $0 }.strings.baseLanguageCode.astraUsesRussianTexts
        if isFull {
            astraSay(context: context, isRussian ? "В профиле нет места для нового подарка, звёзды вернулись" : "No room on the profile for the new gift, the stars are back")
            return
        }
        astraSay(context: context, isRussian ? "Не получилось купить, звёзды вернулись. Проверьте интернет и попробуйте ещё раз" : "Couldn't buy it, the stars are back. Check the connection and try again")
    }

    /// A gift bought anew is not the one of the same kind that was given away: neither its date nor its words, price or
    /// place on the card.
    static func forgetGone(accountPeerId: EnginePeer.Id, gift: Int64) {
        guard !AstraVisualGifts.mine(accountPeerId: accountPeerId).contains(gift) else {
            return
        }
        var dates = AstraVisualGifts.mineDates(accountPeerId: accountPeerId)
        dates["\(gift)"] = nil
        UserDefaults.standard.set(dates.mapValues { NSNumber(value: $0) }, forKey: AstraVisualGifts.mineDatesKey(accountPeerId))
        let ref = "o\(gift)"
        AstraVisualGifts.setKeepsOriginalInfo(accountPeerId: accountPeerId, ref: ref, keeps: false)
        AstraOwnProfile.update(accountPeerId: accountPeerId, { values in
            if var prices = values.giftPrices, prices.removeValue(forKey: ref) != nil {
                values.giftPrices = prices.isEmpty ? nil : prices
            }
        })
        AstraCardGifts.forget(ref, accountPeerId: accountPeerId)
    }

    enum GiveResult {
        case given
        /// Today's gifts are used up, or the recipient's profile has no room (from this account or at all).
        case limit
        case failed
    }

    /// Gives `gift` to `to`: it shows on their profile in AstraGram, from this account.
    static func give(context: AccountContext, to: EnginePeer.Id, gift: Int64, text caption: String = "", anonymous: Bool = false, completion: @escaping (GiveResult) -> Void) {
        let accountPeerId = context.account.peerId
        var change = AstraStreakBot.VisualGiftsChange()
        change.send = (to: to.id._internalGetInt64Value(), gift: gift, text: caption, anonymous: anonymous)
        let check = AstraVisualGifts.givenCheck(context: context, to: to, gift: gift, anonymous: anonymous)
        AstraStreakBot.visualGifts(accountPeerId: accountPeerId, change: change, check: [to.id._internalGetInt64Value()], completion: { result in
            Queue.mainQueue().async {
                guard let result = result else {
                    check { found in
                        guard let found else {
                            completion(.failed)
                            return
                        }
                        AstraVisualGifts.sendGiftMessage(context: context, to: to, gift: gift, text: caption)
                        var received = AstraVisualGifts.received(accountPeerId: accountPeerId)
                        for (user, gifts) in found.received {
                            received[user] = gifts
                        }
                        AstraVisualGifts.storeReceived(received, accountPeerId: accountPeerId)
                        completion(.given)
                    }
                    return
                }
                if result.status == 429 {
                    completion(.limit)
                    return
                }
                guard result.sent != nil else {
                    completion(.failed)
                    return
                }
                // A message in the chat, as Telegram sends for a real gift.
                AstraVisualGifts.sendGiftMessage(context: context, to: to, gift: gift, text: caption)
                // The recipient's profile shows it at once.
                var received = AstraVisualGifts.received(accountPeerId: accountPeerId)
                for (user, gifts) in result.received {
                    received[user] = gifts
                }
                AstraVisualGifts.storeReceived(received, accountPeerId: accountPeerId)
                completion(.given)
            }
        })
    }

    /// Puts one more gift of a kind the account has on its profile: such a gift is kept as one given by the account itself.
    static func addAnother(context: AccountContext, gift: Int64, completion: @escaping (ChangeResult) -> Void) {
        var change = AstraStreakBot.VisualGiftsChange()
        change.send = (to: context.account.peerId.id._internalGetInt64Value(), gift: gift, text: "", anonymous: false)
        let check = AstraVisualGifts.givenCheck(context: context, to: context.account.peerId, gift: gift, anonymous: false)
        AstraVisualGifts.change(context: context, change, completion: { result, answer in
            if case .done = result, answer?.sent == nil {
                completion(.failed)
            } else if case .failed = result {
                check { found in
                    guard let found else {
                        completion(.failed)
                        return
                    }
                    AstraVisualGifts.storeOwn(found, context: context, replaceLooks: false)
                    completion(.done)
                }
            } else {
                completion(result)
            }
        })
    }

    /// Made before a gift is given, and called when no answer came: asks the server whether it took the gift all the
    /// same (the answer was lost on the way), before the stars go back. Gets the server's answer when the gift is there,
    /// nil when it is not or the server cannot be reached.
    private static func givenCheck(context: AccountContext, to: EnginePeer.Id, gift: Int64, anonymous: Bool) -> (@escaping (AstraStreakBot.VisualGiftsResult?) -> Void) -> Void {
        let accountPeerId = context.account.peerId
        let own = accountPeerId.id._internalGetInt64Value()
        let user = to.id._internalGetInt64Value()
        let isOwn = to == accountPeerId
        let known = Set((isOwn ? AstraVisualGifts.mineReceived(accountPeerId: accountPeerId) : AstraVisualGifts.received(accountPeerId: accountPeerId)[user] ?? []).map { $0.id })
        // Telegram's clock, as the iPhone's may be off; a few seconds for the difference with the server's.
        let since = context.account.network.getApproximateRemoteTimestamp() - 10
        return { completion in
            Queue.mainQueue().after(2.0, {
                AstraStreakBot.visualGifts(accountPeerId: accountPeerId, set: nil, check: isOwn ? [] : [user], completion: { result in
                    Queue.mainQueue().async {
                        guard let result, result.status == 200 else {
                            completion(nil)
                            return
                        }
                        let list = isOwn ? result.mineReceived ?? [] : result.received[user] ?? []
                        // An anonymous giver is 0 for anyone but the recipient.
                        let isThere = list.contains(where: { $0.gift == gift && !known.contains($0.id) && $0.date >= since && ($0.from == own || (anonymous && $0.from == 0)) })
                        completion(isThere ? result : nil)
                    }
                })
            })
        }
    }

    enum TakeBackResult {
        case taken
        /// The recipient upgraded it: it stays theirs.
        case upgraded
        /// No longer there: the recipient took it off, passed it on, or it was taken back already.
        case gone
        case failed
    }

    /// The Stars of a gift taken back, or exchanged, whose answer has not come: kept until the server says how it went.
    private struct Return: Codable, Equatable {
        /// The server's ID of the gift.
        var id: Int64
        /// Who has it; nil: this account, which exchanges it.
        var user: Int64?
        var amount: Int64
        var title: String?
    }

    private static func returnsKey(_ accountPeerId: EnginePeer.Id) -> String {
        return "astra.visualGifts.returns.\(accountPeerId.toInt64())"
    }

    private static func returns(accountPeerId: EnginePeer.Id) -> [Return] {
        return AstraVisualGifts.decode([Return].self, key: AstraVisualGifts.returnsKey(accountPeerId)) ?? []
    }

    private static func addReturn(_ item: Return, accountPeerId: EnginePeer.Id) {
        AstraVisualGifts.encode(AstraVisualGifts.returns(accountPeerId: accountPeerId).filter { $0.id != item.id } + [item], key: AstraVisualGifts.returnsKey(accountPeerId))
    }

    @discardableResult
    private static func removeReturn(_ id: Int64, accountPeerId: EnginePeer.Id) -> Bool {
        let items = AstraVisualGifts.returns(accountPeerId: accountPeerId)
        guard items.contains(where: { $0.id == id }) else {
            return false
        }
        AstraVisualGifts.encode(items.filter { $0.id != id }, key: AstraVisualGifts.returnsKey(accountPeerId))
        return true
    }

    /// The gifts being asked about now, by the server's ID.
    private static var returnsInFlight = Set<Int64>()

    private static func payReturn(_ item: Return, accountPeerId: EnginePeer.Id) {
        if item.user == nil {
            AstraChatTheme.removeGift(ref: "r\(item.id)", accountPeerId: accountPeerId)
        }
        guard item.amount > 0 else {
            return
        }
        AstraVisualStars.giveBack(item.amount, accountPeerId: accountPeerId)
        astraNoteStars(.returned, item.amount, user: item.user.map { EnginePeer.Id(namespace: Namespaces.Peer.CloudUser, id: EnginePeer.Id.Id._internalFromInt64Value($0)) }, gift: item.title, isExchange: item.user == nil ? true : nil, accountPeerId: accountPeerId)
    }

    /// Takes back a gift this account gave `peerId` (the server lets only the giver): it leaves their profile, and its
    /// visual stars come back.
    static func takeBack(context: AccountContext, peerId: EnginePeer.Id, received: AstraReceivedGift, completion: @escaping (TakeBackResult) -> Void) {
        let accountPeerId = context.account.peerId
        // Without Telegram's catalog the gift's price is not known, and no Stars would come back.
        guard let gift = AstraGiftMessage.gift(id: received.gift) else {
            completion(.failed)
            return
        }
        let item = Return(id: received.id, user: peerId.id._internalGetInt64Value(), amount: gift.price, title: gift.title)
        AstraVisualGifts.takeBack(context: context, item, completion: { result in
            if let result {
                completion(result)
                return
            }
            // Asked once more: the answer may have been lost on the way.
            Queue.mainQueue().after(3.0, {
                guard AstraStreakBot.api(accountPeerId: accountPeerId) >= 2 else {
                    completion(.failed)
                    return
                }
                AstraVisualGifts.takeBack(context: context, item, completion: { completion($0 ?? .failed) })
            })
        })
    }

    /// Nil: no answer. The Stars then wait in `returns`.
    private static func takeBack(context: AccountContext, _ item: Return, completion: @escaping (TakeBackResult?) -> Void) {
        let accountPeerId = context.account.peerId
        guard let user = item.user, AstraVisualGifts.returnsInFlight.insert(item.id).inserted else {
            completion(.failed)
            return
        }
        var change = AstraStreakBot.VisualGiftsChange()
        change.takeBack = item.id
        change.isTakeBackRepeated = AstraVisualGifts.returns(accountPeerId: accountPeerId).contains(where: { $0.id == item.id })
        // Before the request: the app may be closed while it waits.
        AstraVisualGifts.addReturn(item, accountPeerId: accountPeerId)
        AstraStreakBot.visualGifts(accountPeerId: accountPeerId, change: change, check: [], completion: { result in
            Queue.mainQueue().async {
                AstraVisualGifts.returnsInFlight.remove(item.id)
                guard let result else {
                    completion(nil)
                    return
                }
                let isTaken = result.takenBack == item.id
                // Refused for now (too many requests): what came of an earlier request is still not known.
                if isTaken || result.status == 400 || result.status == 409 || !change.isTakeBackRepeated {
                    AstraVisualGifts.removeReturn(item.id, accountPeerId: accountPeerId)
                }
                guard isTaken || result.status == 400 else {
                    completion(result.status == 409 ? .upgraded : .failed)
                    return
                }
                var all = AstraVisualGifts.received(accountPeerId: accountPeerId)
                all[user] = (all[user] ?? []).filter { $0.id != item.id }
                AstraVisualGifts.storeReceived(all, accountPeerId: accountPeerId)
                if isTaken {
                    AstraVisualGifts.payReturn(item, accountPeerId: accountPeerId)
                }
                // The recipient may have worn it.
                AstraVisualGifts.refresh(context: context, sendMine: false, completion: { _ in })
                completion(isTaken ? .taken : .gone)
            }
        })
    }

    /// Exchanges a gift given to this account for visual stars: the gift goes, `amount` comes.
    static func convertReceived(context: AccountContext, id: Int64, amount: Int64, title: String?, completion: @escaping (Bool) -> Void) {
        let accountPeerId = context.account.peerId
        guard AstraVisualGifts.returnsInFlight.insert(id).inserted else {
            completion(false)
            return
        }
        let item = Return(id: id, user: nil, amount: amount, title: title)
        AstraVisualGifts.addReturn(item, accountPeerId: accountPeerId)
        AstraVisualGifts.hide(context: context, id: id, completion: { isGone in
            AstraVisualGifts.returnsInFlight.remove(id)
            // Without an answer `settleReturns` finds out.
            if isGone != nil, AstraVisualGifts.removeReturn(id, accountPeerId: accountPeerId), isGone == true {
                AstraVisualGifts.payReturn(item, accountPeerId: accountPeerId)
            }
            completion(isGone == true)
        })
    }

    /// A refresh says how the changes without an answer went. `asked`: the people it was about.
    private static func settleReturns(context: AccountContext, result: AstraStreakBot.VisualGiftsResult, asked: Set<Int64>, isOwnCurrent: Bool) {
        let accountPeerId = context.account.peerId
        for item in AstraVisualGifts.returns(accountPeerId: accountPeerId) where !AstraVisualGifts.returnsInFlight.contains(item.id) {
            if let user = item.user {
                // Still there: it was not taken back, and is not without the user. Gone: the server knows by whom.
                if result.api >= 2, asked.contains(user), !(result.received[user] ?? []).contains(where: { $0.id == item.id }) {
                    AstraVisualGifts.takeBack(context: context, item, completion: { _ in })
                }
            } else if isOwnCurrent, let list = result.mineReceived {
                AstraVisualGifts.removeReturn(item.id, accountPeerId: accountPeerId)
                if !list.contains(where: { $0.id == item.id }) {
                    AstraVisualGifts.payReturn(item, accountPeerId: accountPeerId)
                }
            }
        }
    }

    /// No answer came to a change of the account's own gifts: asks what it has now. Nil: no answer again.
    private static func checkOwn(context: AccountContext, completion: @escaping (AstraStreakBot.VisualGiftsResult?) -> Void) {
        let accountPeerId = context.account.peerId
        Queue.mainQueue().after(2.0, {
            let ownChanges = AstraVisualGifts.ownChanges[accountPeerId]
            AstraStreakBot.visualGifts(accountPeerId: accountPeerId, set: nil, check: [], completion: { result in
                Queue.mainQueue().async {
                    guard let result, result.status == 200, result.isOwn else {
                        completion(nil)
                        return
                    }
                    AstraVisualGifts.storeOwn(result, context: context, replaceLooks: false, isOwnCurrent: ownChanges == AstraVisualGifts.ownChanges[accountPeerId])
                    completion(result)
                }
            })
        })
    }

    private static func has(_ entry: Entry, in result: AstraStreakBot.VisualGiftsResult) -> Bool {
        if let received = entry.received {
            return result.mineReceived?.contains(where: { $0.id == received.id }) == true
        }
        return result.mine?.contains(entry.gift) == true
    }

    private static func look(of entry: Entry, in result: AstraStreakBot.VisualGiftsResult) -> AstraUniqueLook? {
        if let received = entry.received {
            return result.mineReceived?.first(where: { $0.id == received.id })?.meta?.unique
        }
        return result.mineMeta?[entry.gift]?.unique
    }

    /// The gift of a gift message this account sent to `peerId`, while it can be taken back: the message does not name
    /// it, so it is the one of that kind given at the message's time.
    static func givenGift(accountPeerId: EnginePeer.Id, peerId: EnginePeer.Id, gift: Int64, date: Int32) -> AstraReceivedGift? {
        func distance(_ item: AstraReceivedGift) -> Int64 {
            return abs(Int64(item.date) - Int64(date))
        }
        return AstraVisualGifts.entries(accountPeerId: accountPeerId, peerId: peerId).compactMap { $0.received }.filter { $0.canTakeBack == true && $0.gift == gift && distance($0) <= 600 }.min(by: { distance($0) < distance($1) })
    }

    /// The own gift that a gift message from `from` (nil: an anonymous giver) is about: of that kind, given at the
    /// message's time.
    public static func receivedGiftRef(accountPeerId: EnginePeer.Id, from: EnginePeer.Id?, gift: Int64, date: Int32) -> String? {
        func distance(_ entry: Entry) -> Int64 {
            return abs(Int64(entry.date) - Int64(date))
        }
        return AstraVisualGifts.entries(accountPeerId: accountPeerId, peerId: accountPeerId).filter { entry in
            guard let received = entry.received, entry.gift == gift, distance(entry) <= 600 else {
                return false
            }
            return from == nil || received.from == 0 || received.from == from?.id._internalGetInt64Value()
        }.min(by: { distance($0) < distance($1) })?.ref
    }

    /// Takes a gift someone gave this account off its profile.
    static func hideReceived(context: AccountContext, id: Int64, completion: @escaping (Bool) -> Void) {
        AstraVisualGifts.hide(context: context, id: id, completion: { completion($0 == true) })
    }

    /// True: the gift is gone; false: it is still there; nil: no answer.
    private static func hide(context: AccountContext, id: Int64, completion: @escaping (Bool?) -> Void) {
        let accountPeerId = context.account.peerId
        let current = AstraVisualGifts.mineReceived(accountPeerId: accountPeerId)
        AstraVisualGifts.noteOwnChange(accountPeerId)
        AstraVisualGifts.storeMineReceived(current.filter { $0.id != id }, accountPeerId: accountPeerId)
        AstraVisualGifts.changed()
        // Still on the server: it comes back to its place.
        let putBack: () -> Void = {
            var list = AstraVisualGifts.mineReceived(accountPeerId: accountPeerId)
            if let index = current.firstIndex(where: { $0.id == id }), !list.contains(where: { $0.id == id }) {
                list.insert(current[index], at: min(index, list.count))
                AstraVisualGifts.storeMineReceived(list, accountPeerId: accountPeerId)
                AstraVisualGifts.changed()
            }
        }
        AstraStreakBot.visualGifts(accountPeerId: accountPeerId, set: nil, hide: [id], check: [], completion: { result in
            Queue.mainQueue().async {
                AstraVisualGifts.noteOwnChange(accountPeerId)
                guard let result else {
                    AstraVisualGifts.checkOwn(context: context, completion: { result in
                        let isGone = result?.mineReceived.map { list in !list.contains(where: { $0.id == id }) }
                        if isGone != true {
                            putBack()
                        }
                        completion(isGone)
                    })
                    return
                }
                guard result.status == 200 else {
                    putBack()
                    completion(false)
                    return
                }
                if let mineReceived = result.mineReceived {
                    AstraVisualGifts.storeMineReceived(mineReceived, accountPeerId: accountPeerId)
                    AstraVisualGifts.changed()
                }
                completion(true)
            }
        })
    }

    /// Stores what an answer says about the account's own gifts and about the gifts worn as a status.
    /// `replaceLooks`: whether the answer's Premium looks replace the account's list. Only a refresh asks about the
    /// people in the chats; the answer to a change (`check: []`) would empty the list and take everyone's look off.
    /// `isOwnCurrent`: false when the account's own gifts were changed after the answer was asked for: what it says of
    /// them is old.
    private static func storeOwn(_ result: AstraStreakBot.VisualGiftsResult, context: AccountContext, replaceLooks: Bool, isOwnCurrent: Bool = true) {
        let accountPeerId = context.account.peerId
        let ownId = accountPeerId.id._internalGetInt64Value()
        let waiting = AstraVisualGifts.listChanges(accountPeerId: accountPeerId)
        if isOwnCurrent, let server = result.mine, !AstraVisualGifts.isUnsent(accountPeerId) {
            UserDefaults.standard.set(true, forKey: AstraVisualGifts.syncedKey(accountPeerId))
            let isMerged = UserDefaults.standard.bool(forKey: AstraVisualGifts.mergeKey(accountPeerId))
            UserDefaults.standard.removeObject(forKey: AstraVisualGifts.mergeKey(accountPeerId))
            if isMerged && server.isEmpty && !AstraVisualGifts.mine(accountPeerId: accountPeerId).isEmpty {
                // The first list after a new connection: the server deleted it on the last disconnect, and gets it back.
                UserDefaults.standard.set(true, forKey: AstraVisualGifts.unsentKey(accountPeerId))
                AstraVisualGifts.sendMine(context: context, completion: { _ in })
            } else {
                // Another device of this account may have changed it; what waits here stays on top.
                AstraVisualGifts.storeMine(AstraVisualGifts.applying(waiting, to: server), accountPeerId: accountPeerId)
            }
        }
        if isOwnCurrent, let mineReceived = result.mineReceived, mineReceived != AstraVisualGifts.mineReceived(accountPeerId: accountPeerId) {
            AstraVisualGifts.storeMineReceived(mineReceived, accountPeerId: accountPeerId)
            AstraVisualGifts.changed()
        }
        if isOwnCurrent, let mineMeta = result.mineMeta {
            // What is set on a gift taken off here is not that of the next one of the kind.
            let removed = Set(waiting.filter { !$0.isAdded }.map { $0.gift })
            let stored = Dictionary(uniqueKeysWithValues: mineMeta.filter { !removed.contains($0.key) }.map { ("\($0.key)", $0.value) })
            if stored != AstraVisualGifts.mineMeta(accountPeerId: accountPeerId) {
                AstraVisualGifts.encode(stored, key: AstraVisualGifts.mineMetaKey(accountPeerId))
                AstraVisualGifts.changed()
            }
        }
        if var worn = result.worn {
            if !replaceLooks {
                // The answer to a change names only the account's own worn gift: the others' stay.
                let own = accountPeerId.id._internalGetInt64Value()
                worn = AstraVisualGifts.worn(accountPeerId: accountPeerId).filter { $0.key != own }.merging(worn, uniquingKeysWith: { _, new in new })
            }
            if !isOwnCurrent {
                let own = accountPeerId.id._internalGetInt64Value()
                worn[own] = AstraVisualGifts.worn(accountPeerId: accountPeerId)[own]
            }
            let stored = Dictionary(uniqueKeysWithValues: worn.map { ("\($0.key)", $0.value) })
            if worn != AstraVisualGifts.worn(accountPeerId: accountPeerId) {
                AstraVisualGifts.encode(stored, key: AstraVisualGifts.wornKey(accountPeerId))
                AstraVisualGifts.changed()
            }
            AstraVisualGifts.applyWorn(context: context)
        }
        AstraVisualGifts.prepareCounting(accountPeerId)
        var isRatingSent = false
        var isProfileSent = false
        var isWalletRestored = false
        if result.isOwn, let ratings = result.ratings, let profiles = result.profiles, let premiumLooks = result.premiumLooks {
            if !AstraOwnProfile.isRestored(accountPeerId: accountPeerId) {
                isWalletRestored = AstraOwnProfile.restore(rating: ratings[ownId], profile: profiles[ownId], accountPeerId: accountPeerId)
                if let look = premiumLooks[ownId], AstraGramTransfer.isNew(accountPeerId: accountPeerId) {
                    AstraVisualGifts.restoreLook(look, context: context)
                }
                isRatingSent = true
                isProfileSent = true
            }
            let lost = AstraOwnProfile.noteAnswer(hasRating: ratings[ownId] != nil, hasProfile: profiles[ownId] != nil, accountPeerId: accountPeerId)
            isRatingSent = isRatingSent || lost.rating
            isProfileSent = isProfileSent || lost.profile
        }
        if let gramIn = result.gramIn, AstraGramTransfer.takeIncoming(gramIn, seen: result.gramSeen, isWalletRestored: isWalletRestored, accountPeerId: accountPeerId) {
            isProfileSent = true
        }
        // Only what was changed here.
        if isRatingSent {
            AstraVisualGifts.sendRating(context: context)
        }
        if isProfileSent {
            AstraVisualGifts.sendProfile(context: context)
        }
        if replaceLooks, let premiumLooks = result.premiumLooks {
            let _ = AstraPremiumLooks.update(premiumLooks, keeping: result.unanswered, account: context.account).start()
        }
        if replaceLooks, let ratings = result.ratings {
            AstraOwnProfile.setOthersRatings(ratings, keeping: result.unanswered, accountPeerId: accountPeerId)
        }
        if replaceLooks, let profiles = result.profiles {
            AstraOwnProfile.setOthersProfiles(profiles, keeping: result.unanswered, accountPeerId: accountPeerId)
        }
        if replaceLooks, let plus = result.plus {
            AstraPlus.setLooks(plus, isOwn: result.isOwn, keeping: result.unanswered, accountPeerId: accountPeerId)
        }
        if result.isOwn {
            AstraVisualGifts.settleGrams(context: context, api: result.api)
        }
        if let plusOffered = result.plusOffered {
            AstraPlus.setOffered(plusOffered, accountPeerId: accountPeerId)
        }
    }

    /// Decided before the server's first answer is stored: whether this installation is older than it.
    private static func prepareCounting(_ accountPeerId: EnginePeer.Id) {
        let keys = [AstraVisualGifts.othersDateKey(accountPeerId), AstraVisualGifts.mineKey(accountPeerId), AstraVisualGifts.mineReceivedKey(accountPeerId)]
        AstraGramTransfer.prepareCounting(isExisting: keys.contains(where: { UserDefaults.standard.object(forKey: $0) != nil }), accountPeerId: accountPeerId)
    }

    /// The Local Premium look the account has on another device, on a new installation with none. It turns Local Premium on,
    /// unless another account on this device was there without it.
    private static func restoreLook(_ look: AstraPremiumLooks.Look, context: AccountContext) {
        let accountPeerId = context.account.peerId
        let _ = (combineLatest(
            context.engine.data.get(TelegramEngine.EngineData.Item.Peer.Peer(id: accountPeerId)),
            context.sharedContext.activeAccountContexts |> take(1)
        )
        |> take(1)
        |> deliverOnMainQueue).start(next: { peer, active in
            guard case let .user(user)? = peer, AstraLocalPremium.sharedLook(account: user) == nil, AstraGramSettings.current.localPremium || active.accounts.count <= 1 else {
                return
            }
            let transferred = AstraTransferAccount(look: AstraTransferLook(status: look.status, statusUntil: look.statusUntil, nameColor: look.nameColor, backgroundEmoji: look.backgroundEmoji, profileColor: look.profileColor, profileBackgroundEmoji: look.profileBackgroundEmoji), isLookKept: true)
            let _ = AstraDeviceTransfer.replaceLook(with: transferred, account: context.account).start()
        })
    }

    enum ChangeResult {
        case done
        /// Today's gifts are used up, or the recipient's profile has no room (from this account or at all).
        case limit
        /// `maxPinned` gifts are pinned already.
        case pinLimit
        /// The server answered that it cannot be done: the gift is no longer there.
        case rejected
        case failed
    }

    /// Sends one change of the account's own gifts and stores the answer.
    private static func change(context: AccountContext, _ change: AstraStreakBot.VisualGiftsChange, completion: @escaping (ChangeResult, AstraStreakBot.VisualGiftsResult?) -> Void) {
        // What the server has not taken yet goes first: a gift it does not know cannot be upgraded, crafted, pinned or
        // passed on.
        AstraVisualGifts.sendMine(context: context, completion: { sent in
            guard sent else {
                completion(.failed, nil)
                return
            }
            AstraVisualGifts.sendChange(context: context, change, completion: completion)
        })
    }

    private static func sendChange(context: AccountContext, _ change: AstraStreakBot.VisualGiftsChange, completion: @escaping (ChangeResult, AstraStreakBot.VisualGiftsResult?) -> Void) {
        let accountPeerId = context.account.peerId
        AstraVisualGifts.noteOwnChange(accountPeerId)
        let ownChanges = AstraVisualGifts.ownChanges[accountPeerId]
        AstraStreakBot.visualGifts(accountPeerId: accountPeerId, change: change, check: [], completion: { result in
            Queue.mainQueue().async {
                let isListCurrent = ownChanges == AstraVisualGifts.ownChanges[accountPeerId]
                AstraVisualGifts.noteOwnChange(accountPeerId)
                guard var result else {
                    completion(.failed, nil)
                    return
                }
                switch result.status {
                case 200:
                    if !isListCurrent {
                        result.mine = nil
                    }
                    AstraVisualGifts.storeOwn(result, context: context, replaceLooks: false)
                    completion(.done, result)
                case 429:
                    completion(.limit, nil)
                case 409:
                    completion(.pinLimit, nil)
                case 400:
                    completion(.rejected, nil)
                default:
                    completion(.failed, nil)
                }
            }
        })
    }

    /// Changes what is set on one of the account's gifts at once on this device, then on the server.
    private static func updateMetaLocally(accountPeerId: EnginePeer.Id, entry: Entry, _ f: (inout AstraGiftMeta) -> Void) {
        if let received = entry.received {
            var list = AstraVisualGifts.mineReceived(accountPeerId: accountPeerId)
            if let index = list.firstIndex(where: { $0.id == received.id }) {
                var meta = list[index].meta ?? AstraGiftMeta()
                f(&meta)
                list[index].meta = meta
                AstraVisualGifts.storeMineReceived(list, accountPeerId: accountPeerId)
            }
        } else {
            var all = AstraVisualGifts.mineMeta(accountPeerId: accountPeerId)
            var meta = all["\(entry.gift)"] ?? AstraGiftMeta()
            f(&meta)
            all["\(entry.gift)"] = meta
            AstraVisualGifts.encode(all, key: AstraVisualGifts.mineMetaKey(accountPeerId))
        }
        AstraVisualGifts.changed()
    }

    /// What is set on one of the account's gifts now, to put back when the server does not take a change (`entry` may be
    /// older: a gift's screen keeps it).
    private static func currentMeta(context: AccountContext, entry: Entry) -> AstraGiftMeta {
        let accountPeerId = context.account.peerId
        return AstraVisualGifts.entries(accountPeerId: accountPeerId, peerId: accountPeerId).first(where: { $0.ref == entry.ref })?.meta ?? entry.meta
    }

    /// Gives one of the account's upgraded gifts the number the user picked; `.pinLimit`: another gift of the kind has it.
    static func setNumber(context: AccountContext, entry: Entry, number: Int32, completion: @escaping (ChangeResult) -> Void) {
        var change = AstraStreakBot.VisualGiftsChange()
        change.number = (ref: entry.ref, n: number)
        AstraVisualGifts.change(context: context, change, completion: { result, answer in
            if case .failed = result {
                // The answer may have been lost on the way.
                AstraVisualGifts.checkOwn(context: context, completion: { found in
                    completion(found.flatMap { AstraVisualGifts.look(of: entry, in: $0) }?.number == number ? .done : .failed)
                })
                return
            }
            guard case .done = result else {
                completion(result)
                return
            }
            // A server before this feature answers without the new look.
            guard let look = answer?.upgraded, look.number == number else {
                completion(.failed)
                return
            }
            AstraVisualGifts.updateMetaLocally(accountPeerId: context.account.peerId, entry: entry, { meta in
                meta.unique = look
            })
            completion(.done)
        })
    }

    /// Whether AstraGram is seen at `peerId`'s, to draw a transfer there; nil without an answer.
    static func gramReaches(context: AccountContext, peerId: EnginePeer.Id, completion: @escaping (Bool?) -> Void) {
        var change = AstraStreakBot.VisualGiftsChange()
        change.gramTo = peerId.id._internalGetInt64Value()
        AstraStreakBot.visualGifts(accountPeerId: context.account.peerId, change: change, check: [], completion: { result in
            Queue.mainQueue().async {
                completion(result?.status == 200 ? result?.gramReaches : nil)
            }
        })
    }

    enum GramResult {
        case sent
        /// The day's transfers are used up; the Gram is back.
        case limit
        /// Not made; the Gram is back.
        case failed
        /// No answer: it is asked again until there is one (`settleGrams`).
        case unknown
    }

    private static var gramsInFlight = Set<String>()
    private static var gramChecks = Set<EnginePeer.Id>()

    /// Makes a transfer taken off the balance (`AstraGramTransfer.begin`), and its message. Asked again, the server makes
    /// it once.
    static func sendGram(context: AccountContext, pending: AstraPendingGram, completion: @escaping (GramResult) -> Void) {
        let accountPeerId = context.account.peerId
        guard AstraVisualGifts.gramsInFlight.insert(pending.key).inserted else {
            return
        }
        var change = AstraStreakBot.VisualGiftsChange()
        change.gram = (to: pending.to, amount: pending.amount, key: pending.key)
        let ownChanges = AstraVisualGifts.ownChanges[accountPeerId]
        AstraStreakBot.visualGifts(accountPeerId: accountPeerId, change: change, check: [], completion: { result in
            Queue.mainQueue().async {
                AstraVisualGifts.gramsInFlight.remove(pending.key)
                guard let result else {
                    // Not connected, or disconnected meanwhile: nobody will ask for it again with this key.
                    if !AstraStreakBot.isLinked(accountPeerId: accountPeerId) {
                        AstraGramTransfer.cancel(pending.key, accountPeerId: accountPeerId)
                        completion(.failed)
                    } else {
                        completion(.unknown)
                    }
                    return
                }
                let outcome: GramResult
                if result.status == 200, let id = result.gram {
                    if AstraGramTransfer.finish(pending.key, accountPeerId: accountPeerId) {
                        astraSendGramMessage(context: context, pending, id: id)
                        AstraVisualGifts.sendProfile(context: context)
                    }
                    outcome = .sent
                } else if result.status == 409 {
                    // The server made a transfer with this key: it counts as sent, without the message that needs its ID.
                    let _ = AstraGramTransfer.finish(pending.key, accountPeerId: accountPeerId)
                    outcome = .sent
                } else {
                    AstraGramTransfer.cancel(pending.key, accountPeerId: accountPeerId)
                    AstraVisualGifts.sendProfile(context: context)
                    outcome = result.status == 429 ? .limit : .failed
                }
                if result.status == 200 {
                    AstraVisualGifts.storeOwn(result, context: context, replaceLooks: false, isOwnCurrent: ownChanges == AstraVisualGifts.ownChanges[accountPeerId])
                }
                completion(outcome)
            }
        })
    }

    /// The account is disconnected and the server deletes its transfers with their keys: asked again after a new
    /// connection, it would make a second one. Those without an answer come back; one under way waits for its answer.
    static func giveBackGrams(accountPeerId: EnginePeer.Id) {
        for pending in AstraGramTransfer.pending(accountPeerId: accountPeerId) where !AstraVisualGifts.gramsInFlight.contains(pending.key) {
            AstraGramTransfer.cancel(pending.key, accountPeerId: accountPeerId)
        }
    }

    /// Finds out how the transfers without an answer went. `api`: of the server's last answer, nil to ask for one. Only a
    /// server that knows a transfer's key may be asked for it again: an older one would make a second.
    static func settleGrams(context: AccountContext, api: Int? = nil) {
        let accountPeerId = context.account.peerId
        let waiting = AstraGramTransfer.pending(accountPeerId: accountPeerId).filter { !AstraVisualGifts.gramsInFlight.contains($0.key) }
        guard !waiting.isEmpty else {
            return
        }
        let strings = AstraStrings(context.sharedContext.currentPresentationData.with { $0 }.strings)
        guard let api else {
            guard AstraVisualGifts.gramChecks.insert(accountPeerId).inserted else {
                return
            }
            AstraStreakBot.visualGifts(accountPeerId: accountPeerId, set: nil, check: [], completion: { result in
                Queue.mainQueue().async {
                    AstraVisualGifts.gramChecks.remove(accountPeerId)
                    if let result, result.status == 200, result.isOwn {
                        AstraVisualGifts.settleGrams(context: context, api: result.api)
                    }
                }
            })
            return
        }
        guard api >= 2 else {
            for pending in waiting {
                AstraGramTransfer.cancel(pending.key, accountPeerId: accountPeerId)
            }
            AstraVisualGifts.sendProfile(context: context)
            astraToast(context: context, strings.moneyFailed)
            return
        }
        for pending in waiting {
            AstraVisualGifts.sendGram(context: context, pending: pending, completion: { result in
                switch result {
                case .limit:
                    astraToast(context: context, strings.moneyLimit)
                case .failed:
                    astraToast(context: context, strings.moneyFailed)
                case .sent, .unknown:
                    break
                }
            })
        }
    }

    /// Pins a gift to the top of the account's profile, or unpins it.
    static func setPinned(context: AccountContext, entry: Entry, pinned: Bool, completion: @escaping (ChangeResult) -> Void) {
        let pinnedCount = AstraVisualGifts.entries(accountPeerId: context.account.peerId, peerId: context.account.peerId).filter { $0.meta.isPinned && $0.ref != entry.ref }.count
        if pinned && pinnedCount >= AstraVisualGifts.maxPinned {
            completion(.pinLimit)
            return
        }
        let previous = AstraVisualGifts.currentMeta(context: context, entry: entry)
        AstraVisualGifts.updateMetaLocally(accountPeerId: context.account.peerId, entry: entry, { meta in
            meta.pinnedAt = pinned ? Int32(Date().timeIntervalSince1970) : nil
        })
        var change = AstraStreakBot.VisualGiftsChange()
        change.meta = [(ref: entry.ref, pinned: pinned, hidden: nil)]
        AstraVisualGifts.change(context: context, change, completion: { result, _ in
            if case .done = result {
            } else {
                AstraVisualGifts.updateMetaLocally(accountPeerId: context.account.peerId, entry: entry, { $0.pinnedAt = previous.pinnedAt })
            }
            completion(result)
        })
    }

    /// Puts the account's pinned gifts in the order of `items`.
    static func setPinnedOrder(context: AccountContext, items: [ProfileGiftsContext.State.StarGift], completion: @escaping (ChangeResult) -> Void) {
        let accountPeerId = context.account.peerId
        AstraVisualGifts.setPinnedOrder(context: context, entries: items.compactMap { AstraVisualGifts.entry(accountPeerId: accountPeerId, peerId: accountPeerId, item: $0) }.filter { $0.meta.isPinned }, completion: completion)
    }

    private static func setPinnedOrder(context: AccountContext, entries: [Entry], completion: @escaping (ChangeResult) -> Void) {
        let accountPeerId = context.account.peerId
        let current = entries.sorted(by: { ($0.meta.pinnedAt ?? 0) < ($1.meta.pinnedAt ?? 0) })
        guard entries.count > 1, entries.map({ $0.ref }) != current.map({ $0.ref }) else {
            completion(.done)
            return
        }
        let start = Int32(Date().timeIntervalSince1970) - Int32(entries.count)
        for (index, entry) in entries.enumerated() {
            AstraVisualGifts.updateMetaLocally(accountPeerId: accountPeerId, entry: entry, { $0.pinnedAt = start + Int32(index) })
        }
        var change = AstraStreakBot.VisualGiftsChange()
        change.pinOrder = entries.map { $0.ref }
        AstraVisualGifts.change(context: context, change, completion: { result, _ in
            if case .done = result {
            } else {
                for entry in entries {
                    AstraVisualGifts.updateMetaLocally(accountPeerId: accountPeerId, entry: entry, { $0.pinnedAt = entry.meta.pinnedAt })
                }
            }
            completion(result)
        })
    }

    /// The account's pinned gifts, in their order.
    static func pinnedEntries(accountPeerId: EnginePeer.Id) -> [Entry] {
        return AstraVisualGifts.entries(accountPeerId: accountPeerId, peerId: accountPeerId).filter { $0.meta.isPinned }.sorted(by: { ($0.meta.pinnedAt ?? 0) < ($1.meta.pinnedAt ?? 0) })
    }

    /// `refs` with `new` in the place of `old`; what is no longer pinned is left out.
    static func pinnedOrder(_ refs: [String], replacing old: String, with new: String) -> [String] {
        return refs.filter { $0 != new }.map { $0 == old ? new : $0 }
    }

    /// Pins `entry` in the place of the pinned `old`, which comes off. When the pin is not taken, `old` goes back.
    static func replacePinned(context: AccountContext, old: Entry, with entry: Entry, completion: @escaping (ChangeResult) -> Void) {
        let accountPeerId = context.account.peerId
        let order = AstraVisualGifts.pinnedOrder(AstraVisualGifts.pinnedEntries(accountPeerId: accountPeerId).map { $0.ref }, replacing: old.ref, with: entry.ref)
        let restore: ([String]) -> [Entry] = { refs in
            let pinned = AstraVisualGifts.pinnedEntries(accountPeerId: accountPeerId)
            return refs.compactMap { ref in pinned.first(where: { $0.ref == ref }) }
        }
        AstraVisualGifts.setPinned(context: context, entry: old, pinned: false, completion: { result in
            guard case .done = result else {
                completion(result)
                return
            }
            AstraVisualGifts.setPinned(context: context, entry: entry, pinned: true, completion: { result in
                guard case .done = result else {
                    AstraVisualGifts.setPinned(context: context, entry: old, pinned: true, completion: { _ in
                        completion(result)
                    })
                    return
                }
                // Pinned already: a failed order only leaves it the last.
                AstraVisualGifts.setPinnedOrder(context: context, entries: restore(order), completion: { _ in
                    completion(.done)
                })
            })
        })
    }

    // MARK: Collections

    private static func collectionsKey(_ accountPeerId: EnginePeer.Id) -> String {
        return "astra.visualGifts.collections.\(accountPeerId.toInt64())"
    }

    /// The account's AstraGram gifts in its Telegram gift collections: the refs, in order, by the collection's ID. Kept on
    /// this device: Telegram's servers do not know these gifts.
    private static func collections(accountPeerId: EnginePeer.Id) -> [String: [String]] {
        return AstraVisualGifts.decode([String: [String]].self, key: AstraVisualGifts.collectionsKey(accountPeerId)) ?? [:]
    }

    static func collectionRefs(accountPeerId: EnginePeer.Id, collectionId: Int32) -> Signal<[String], NoError> {
        return AstraVisualGifts.changedPromise.get()
        |> map { _ -> [String] in
            return AstraVisualGifts.collections(accountPeerId: accountPeerId)["\(collectionId)"] ?? []
        }
        |> distinctUntilChanged
    }

    /// Whether one of the account's own gifts is in a collection.
    public static func isInCollection(accountPeerId: EnginePeer.Id, item: ProfileGiftsContext.State.StarGift, collectionId: Int32) -> Bool {
        guard let refs = AstraVisualGifts.collections(accountPeerId: accountPeerId)["\(collectionId)"], let entry = AstraVisualGifts.entry(accountPeerId: accountPeerId, peerId: accountPeerId, item: item) else {
            return false
        }
        return refs.contains(entry.ref)
    }

    /// Adds the account's own gifts to a collection, or takes them out.
    public static func setInCollection(accountPeerId: EnginePeer.Id, items: [ProfileGiftsContext.State.StarGift], collectionId: Int32, added: Bool) {
        let changed = items.compactMap { AstraVisualGifts.entry(accountPeerId: accountPeerId, peerId: accountPeerId, item: $0)?.ref }
        AstraVisualGifts.updateCollection(accountPeerId: accountPeerId, collectionId: collectionId, { refs in
            let rest = refs.filter { !changed.contains($0) }
            return added ? changed + rest : rest
        })
    }

    /// Puts a collection's AstraGram gifts in the order of `items`.
    public static func setCollectionOrder(accountPeerId: EnginePeer.Id, items: [ProfileGiftsContext.State.StarGift], collectionId: Int32) {
        let order = items.compactMap { AstraVisualGifts.entry(accountPeerId: accountPeerId, peerId: accountPeerId, item: $0)?.ref }
        AstraVisualGifts.updateCollection(accountPeerId: accountPeerId, collectionId: collectionId, { refs in
            return order + refs.filter { !order.contains($0) }
        })
    }

    public static func removeCollection(accountPeerId: EnginePeer.Id, collectionId: Int32) {
        AstraVisualGifts.updateCollection(accountPeerId: accountPeerId, collectionId: collectionId, { _ in [] })
    }

    private static func updateCollection(accountPeerId: EnginePeer.Id, collectionId: Int32, _ f: ([String]) -> [String]) {
        var all = AstraVisualGifts.collections(accountPeerId: accountPeerId)
        // A gift that is gone leaves its collections: its ref can come back with another gift of the kind.
        let existing = Set(AstraVisualGifts.entries(accountPeerId: accountPeerId, peerId: accountPeerId).map { $0.ref })
        let refs = f(all["\(collectionId)"] ?? []).filter { existing.contains($0) }
        all["\(collectionId)"] = refs.isEmpty ? nil : refs
        AstraVisualGifts.encode(all, key: AstraVisualGifts.collectionsKey(accountPeerId))
        AstraVisualGifts.changed()
    }

    /// Hides a gift from everyone but the account (it stays on the profile for the account), or shows it again.
    static func setHidden(context: AccountContext, entry: Entry, hidden: Bool, completion: @escaping (ChangeResult) -> Void) {
        let previous = AstraVisualGifts.currentMeta(context: context, entry: entry)
        AstraVisualGifts.updateMetaLocally(accountPeerId: context.account.peerId, entry: entry, { meta in
            meta.hidden = hidden ? true : nil
            if hidden {
                meta.pinnedAt = nil
            }
        })
        var change = AstraStreakBot.VisualGiftsChange()
        change.meta = [(ref: entry.ref, pinned: nil, hidden: hidden)]
        AstraVisualGifts.change(context: context, change, completion: { result, _ in
            if case .done = result {
            } else {
                AstraVisualGifts.updateMetaLocally(accountPeerId: context.account.peerId, entry: entry, { meta in
                    meta.hidden = previous.hidden
                    meta.pinnedAt = previous.pinnedAt
                })
            }
            completion(result)
        })
    }

    enum UpgradeResult {
        case upgraded(AstraUniqueLook)
        /// Telegram has no unique versions of this gift.
        case notUpgradable
        /// The account no longer has the gift.
        case gone
        /// Too many changes in a row.
        case busy
        case failed
    }

    /// The newest gift not upgraded yet, among those of `known`, but for `ref`.
    static func nextToUpgrade(_ entries: [Entry], after ref: String, known: Set<Int64>) -> Entry? {
        return entries.filter { $0.ref != ref && $0.meta.unique == nil && known.contains($0.gift) }.max(by: { $0.date < $1.date })
    }

    /// Upgrades a gift to a unique one: a model, a pattern and a backdrop picked from Telegram's list for the gift, each
    /// as often as on Telegram (by its rarity); the server numbers it.
    /// The admin's own pick of a unique look (model, pattern, backdrop, number), applied even to an upgraded gift.
    static func upgradeChosen(context: AccountContext, entry: Entry, model: String, pattern: String, backdrop: String, number: Int32?, completion: @escaping (UpgradeResult) -> Void) {
        var change = AstraStreakBot.VisualGiftsChange()
        change.upgrade = (ref: entry.ref, model: model, pattern: pattern, backdrop: backdrop)
        change.upgradeNumber = number
        AstraVisualGifts.change(context: context, change, completion: { result, answer in
            if case .done = result, let look = answer?.upgraded {
                AstraVisualGifts.updateMetaLocally(accountPeerId: context.account.peerId, entry: entry, { meta in
                    meta.unique = look
                })
                completion(.upgraded(look))
            } else {
                completion(.failed)
            }
        })
    }

    /// The account of AstraGram's admin (the streak bot's owner): may pick every part of an upgrade. The id is kept
    /// out of the source as a sum of parts (it is still derivable from the binary; this only keeps it out of a code search).
    private static let adminAccountId: Int64 = 800_000_000 + 80_000_000 + 7_000_000 + 825_713

    public static func isAdmin(_ accountPeerId: EnginePeer.Id) -> Bool {
        return accountPeerId.namespace == Namespaces.Peer.CloudUser && accountPeerId.id._internalGetInt64Value() == AstraVisualGifts.adminAccountId
    }

    static func upgrade(context: AccountContext, entry: Entry, completion: @escaping (UpgradeResult) -> Void) {
        let _ = (AstraVisualGifts.attributes(context: context, giftIds: [entry.gift])
        |> take(1)
        |> deliverOnMainQueue).start(next: { attributes in
            let attributes = attributes[entry.gift] ?? []
            // How often Telegram gives each: its chance in thousandths, or a share for the named rarities.
            func weight(_ rarity: StarGift.UniqueGift.Attribute.Rarity) -> Int32 {
                switch rarity {
                case let .permille(value):
                    return max(1, value)
                case .uncommon:
                    return 50
                case .rare:
                    return 20
                case .epic:
                    return 8
                case .legendary:
                    return 3
                }
            }
            func pick(_ type: StarGift.UniqueGift.Attribute.AttributeType) -> String? {
                var items: [(name: String, weight: Int32)] = []
                for attribute in attributes where attribute.attributeType == type {
                    switch attribute {
                    case let .model(name, _, rarity, crafted):
                        // A crafted model comes only from crafting, never from an upgrade.
                        if !crafted {
                            items.append((name, weight(rarity)))
                        }
                    case let .pattern(name, _, rarity):
                        items.append((name, weight(rarity)))
                    case let .backdrop(name, _, _, _, _, _, rarity):
                        items.append((name, weight(rarity)))
                    case .originalInfo:
                        break
                    }
                }
                let total = items.reduce(0) { $0 + Int($1.weight) }
                guard total > 0 else {
                    return nil
                }
                var roll = Int.random(in: 0 ..< total)
                for item in items {
                    roll -= Int(item.weight)
                    if roll < 0 {
                        return item.name
                    }
                }
                return items.last?.name
            }
            guard let model = pick(.model), let pattern = pick(.pattern), let backdrop = pick(.backdrop) else {
                completion(.notUpgradable)
                return
            }
            var change = AstraStreakBot.VisualGiftsChange()
            change.upgrade = (ref: entry.ref, model: model, pattern: pattern, backdrop: backdrop)
            AstraVisualGifts.change(context: context, change, completion: { result, answer in
                if case .done = result, let look = answer?.upgraded {
                    AstraVisualGifts.updateMetaLocally(accountPeerId: context.account.peerId, entry: entry, { meta in
                        meta.unique = look
                    })
                    completion(.upgraded(look))
                } else if case .rejected = result {
                    completion(.gone)
                } else if case .limit = result {
                    completion(.busy)
                } else {
                    // The answer may have been lost on the way.
                    AstraVisualGifts.checkOwn(context: context, completion: { found in
                        if let look = found.flatMap({ AstraVisualGifts.look(of: entry, in: $0) }) {
                            completion(.upgraded(look))
                        } else {
                            completion(.failed)
                        }
                    })
                }
            })
        })
    }

    /// The most gifts one craft takes (as on Telegram).
    static let maxCraftGifts = 4

    /// The least: AstraGram's own rule.
    static let minCraftGifts = 3

    /// What each gift added to the first gives, in thousandths (as on Telegram). The server rolls the same chance.
    static let craftAddedPermille: Int32 = 250

    /// The models a craft of a gift that looks as `current` can give: those only crafting gives, or, when Telegram has
    /// none of this gift, the rarest quarter of its usual ones.
    static func craftedModels(_ attributes: [StarGift.UniqueGift.Attribute], current: String) -> [(name: String, rarity: StarGift.UniqueGift.Attribute.Rarity)] {
        var crafted: [(name: String, rarity: StarGift.UniqueGift.Attribute.Rarity)] = []
        var usual: [(name: String, rarity: StarGift.UniqueGift.Attribute.Rarity)] = []
        for attribute in attributes {
            if case let .model(name, _, rarity, isCrafted) = attribute {
                if isCrafted {
                    crafted.append((name, rarity))
                } else {
                    usual.append((name, rarity))
                }
            }
        }
        if crafted.isEmpty {
            func order(_ rarity: StarGift.UniqueGift.Attribute.Rarity) -> Int32 {
                switch rarity {
                case let .permille(value):
                    return value
                case .uncommon:
                    return 50
                case .rare:
                    return 20
                case .epic:
                    return 8
                case .legendary:
                    return 3
                }
            }
            crafted = Array(usual.sorted(by: { order($0.rarity) < order($1.rarity) }).prefix(max(3, usual.count / 4)))
        }
        // A lucky craft always changes the model, where there is another.
        let others = crafted.filter { $0.name != current }
        return others.isEmpty ? crafted : others
    }

    enum CraftResult {
        case crafted(AstraUniqueLook, rarity: StarGift.UniqueGift.Attribute.Rarity)
        /// Every gift put in is used up.
        case unlucky
        /// Telegram's list of the gift's models did not come.
        case notCraftable
        case failed
    }

    /// Crafts `entry` (an upgraded gift) with `others`: with luck it gets a model only crafting gives, and keeps the
    /// pattern and the backdrop of one of the gifts put in. The others are used up, and on failure `entry` too.
    static func craft(context: AccountContext, entry: Entry, others: [Entry], completion: @escaping (CraftResult) -> Void) {
        let accountPeerId = context.account.peerId
        guard let look = entry.meta.unique, others.count + 1 >= AstraVisualGifts.minCraftGifts, others.count < AstraVisualGifts.maxCraftGifts else {
            completion(.failed)
            return
        }
        let _ = (AstraVisualGifts.attributes(context: context, giftIds: [entry.gift])
        |> take(1)
        |> deliverOnMainQueue).start(next: { attributes in
            let models = AstraVisualGifts.craftedModels(attributes[entry.gift] ?? [], current: look.model)
            // The rarer, the less often, in the proportions the names suggest.
            func weight(_ rarity: StarGift.UniqueGift.Attribute.Rarity) -> Int {
                switch rarity {
                case let .permille(value):
                    return max(1, Int(value))
                case .uncommon:
                    return 50
                case .rare:
                    return 20
                case .epic:
                    return 8
                case .legendary:
                    return 3
                }
            }
            var roll = Int.random(in: 0 ..< max(1, models.reduce(0) { $0 + weight($1.rarity) }))
            var picked = models.last
            for model in models {
                roll -= weight(model.rarity)
                if roll < 0 {
                    picked = model
                    break
                }
            }
            guard let picked else {
                completion(.notCraftable)
                return
            }
            // Patterns and backdrops belong to a gift: only gifts of the same kind can pass theirs on, as often as on
            // Telegram (the crafting screen shows these chances). Otherwise one of the gift's own comes at random.
            let looks = [look] + others.filter { $0.gift == entry.gift }.compactMap { $0.meta.unique }
            let permilles = AstraVisualGifts.craftAttributePermilles(context: context, count: others.count + 1)
            func passedOn(_ names: [String], all: [String]) -> String? {
                var counts: [(name: String, count: Int)] = []
                for name in names {
                    if let index = counts.firstIndex(where: { $0.name == name }) {
                        counts[index].count += 1
                    } else {
                        counts.append((name, 1))
                    }
                }
                var roll = Int32.random(in: 0 ..< 1000)
                for item in counts {
                    roll -= item.count <= permilles.count ? permilles[item.count - 1] : 1000
                    if roll < 0 {
                        return item.name
                    }
                }
                return all.randomElement() ?? names.first
            }
            var allPatterns: [String] = []
            var allBackdrops: [String] = []
            for attribute in attributes[entry.gift] ?? [] {
                switch attribute {
                case let .pattern(name, _, _):
                    allPatterns.append(name)
                case let .backdrop(name, _, _, _, _, _, _):
                    allBackdrops.append(name)
                default:
                    break
                }
            }
            var change = AstraStreakBot.VisualGiftsChange()
            change.craft = (refs: [entry.ref] + others.map { $0.ref }, model: picked.name, pattern: passedOn(looks.map { $0.pattern }, all: allPatterns) ?? look.pattern, backdrop: passedOn(looks.map { $0.backdrop }, all: allBackdrops) ?? look.backdrop)
            AstraVisualGifts.change(context: context, change, completion: { result, answer in
                if case .failed = result {
                    // The answer may have been lost on the way: then the gifts put in are gone.
                    AstraVisualGifts.checkOwn(context: context, completion: { found in
                        guard let found, !others.contains(where: { AstraVisualGifts.has($0, in: found) }) else {
                            completion(.failed)
                            return
                        }
                        if !AstraVisualGifts.has(entry, in: found) {
                            completion(.unlucky)
                        } else if let crafted = AstraVisualGifts.look(of: entry, in: found) {
                            completion(.crafted(crafted, rarity: picked.rarity))
                        } else {
                            completion(.failed)
                        }
                    })
                    return
                }
                guard case .done = result, let crafted = answer?.crafted else {
                    completion(.failed)
                    return
                }
                let used = crafted == nil ? [entry] + others : others
                let usedOwn = Set(used.filter { $0.received == nil }.map { $0.gift })
                AstraVisualGifts.storeMine(AstraVisualGifts.mine(accountPeerId: accountPeerId).filter { !usedOwn.contains($0) }, accountPeerId: accountPeerId)
                if let crafted {
                    AstraVisualGifts.updateMetaLocally(accountPeerId: accountPeerId, entry: entry, { meta in
                        meta.unique = crafted
                    })
                }
                AstraVisualGifts.changed()
                AstraVisualGifts.refresh(context: context, sendMine: false, completion: { _ in })
                if let crafted {
                    completion(.crafted(crafted, rarity: picked.rarity))
                } else {
                    completion(.unlucky)
                }
            })
        })
    }

    /// Telegram's chances, in thousandths, that a craft of `count` gifts keeps an attribute one of them has, two of them
    /// have, and so on (`GiftCraftConfiguration`).
    private static func craftAttributePermilles(context: AccountContext, count: Int) -> [Int32] {
        var table: [[Int32]] = [[90], [80, 200], [70, 190, 460], [60, 180, 450, 1000]]
        if let value = context.currentAppConfiguration.with({ $0 }).data?["stargifts_craft_attribute_permilles"] as? [[Double]] {
            table = value.map { $0.map { Int32($0) } }
        }
        return count > 0 && count <= table.count ? table[count - 1] : []
    }

    /// How the crafting screen names a gift, in place of a Telegram slug.
    static func craftSlug(_ entry: Entry) -> String {
        return "astra-\(entry.ref)"
    }

    /// The account's visual gifts for Telegram's crafting screen.
    static func localCraft(context: AccountContext) -> AstraLocalCraft {
        let accountPeerId = context.account.peerId
        let catalog = AstraGiftCatalog.gifts(context: context)
        |> filter { $0 != nil }
        |> take(1)
        |> map { gifts -> [Int64: StarGift.Gift] in
            var result: [Int64: StarGift.Gift] = [:]
            for gift in gifts ?? [] {
                if case let .generic(gift) = gift {
                    result[gift.id] = gift
                }
            }
            return result
        }
        let gifts = AstraVisualGifts.entriesSignal(accountPeerId: accountPeerId, peerId: accountPeerId)
        |> take(1)
        |> mapToSignal { entries -> Signal<[ProfileGiftsContext.State.StarGift], NoError> in
            let entries = entries.filter { $0.meta.unique != nil }
            return combineLatest(AstraVisualGifts.attributes(context: context, giftIds: Set(entries.map { $0.gift })), catalog)
            |> map { attributes, catalog -> [ProfileGiftsContext.State.StarGift] in
                return entries.compactMap { entry -> ProfileGiftsContext.State.StarGift? in
                    guard let gift = catalog[entry.gift], let look = entry.meta.unique, let unique = AstraVisualGifts.uniqueGift(gift: gift, look: look, attributes: attributes[entry.gift] ?? [], ownerPeerId: accountPeerId) else {
                        return nil
                    }
                    let slug = AstraVisualGifts.craftSlug(entry)
                    return AstraVisualGifts.item(gift: gift, entry: entry, fromPeer: nil, unique: unique.astraForCraft(slug: slug, chancePermille: AstraVisualGifts.craftAddedPermille), reference: .slug(slug: slug))
                }
            }
        }
        return AstraLocalCraft(
            gifts: gifts,
            craft: { references in
                return Signal<ProfileGiftsContext.State.StarGift, CraftStarGiftError> { subscriber in
                    let entries = AstraVisualGifts.entries(accountPeerId: accountPeerId, peerId: accountPeerId)
                    let picked = references.compactMap { reference -> Entry? in
                        guard case let .slug(slug) = reference else {
                            return nil
                        }
                        return entries.first(where: { AstraVisualGifts.craftSlug($0) == slug })
                    }
                    guard let first = picked.first, picked.count == references.count, picked.count > 1 else {
                        subscriber.putError(.generic)
                        return EmptyDisposable
                    }
                    let disposable = MetaDisposable()
                    AstraVisualGifts.craft(context: context, entry: first, others: Array(picked.dropFirst()), completion: { result in
                        switch result {
                        case let .crafted(look, _):
                            disposable.set(combineLatest(AstraVisualGifts.attributes(context: context, giftIds: [first.gift]), catalog).start(next: { attributes, catalog in
                                var updated = first
                                updated.meta.unique = look
                                guard let gift = catalog[first.gift], let unique = AstraVisualGifts.uniqueGift(gift: gift, look: look, attributes: attributes[first.gift] ?? [], ownerPeerId: accountPeerId) else {
                                    subscriber.putError(.generic)
                                    return
                                }
                                subscriber.putNext(AstraVisualGifts.item(gift: gift, entry: updated, fromPeer: nil, unique: unique))
                                subscriber.putCompletion()
                            }))
                        case .unlucky:
                            subscriber.putError(.craftFailed)
                        case .notCraftable:
                            subscriber.putError(.unavailable)
                        case .failed:
                            subscriber.putError(.generic)
                        }
                    })
                    return disposable
                }
                |> runOn(Queue.mainQueue())
            },
            attributes: { gift in
                var current = ""
                for attribute in gift.attributes {
                    if case let .model(name, _, _, _) = attribute {
                        current = name
                    }
                }
                return AstraVisualGifts.attributes(context: context, giftIds: [gift.giftId])
                |> map { attributes in
                    let attributes = attributes[gift.giftId] ?? []
                    let names = Set(AstraVisualGifts.craftedModels(attributes, current: current).map { $0.name })
                    return attributes.map { attribute in
                        if case let .model(name, file, rarity, crafted) = attribute {
                            return .model(name: name, file: file, rarity: rarity, crafted: crafted || names.contains(name))
                        }
                        return attribute
                    }
                }
            },
            catalog: catalog,
            minGifts: AstraVisualGifts.minCraftGifts,
            addedPermille: AstraVisualGifts.craftAddedPermille
        )
    }

    /// Passes a gift on to `to`: it leaves the account's profile, with its upgrade, and a message goes to the chat.
    static func transfer(context: AccountContext, entry: Entry, to: EnginePeer.Id, text: String, anonymous: Bool, completion: @escaping (ChangeResult) -> Void) {
        let accountPeerId = context.account.peerId
        var change = AstraStreakBot.VisualGiftsChange()
        change.transfer = (ref: entry.ref, to: to.id._internalGetInt64Value(), text: text, anonymous: anonymous)
        let check = AstraVisualGifts.givenCheck(context: context, to: to, gift: entry.gift, anonymous: anonymous)
        let done: () -> Void = {
            if entry.received == nil {
                // An own gift: the list without it (the server took it off already).
                AstraVisualGifts.storeMine(AstraVisualGifts.mine(accountPeerId: accountPeerId).filter { $0 != entry.gift }, accountPeerId: accountPeerId)
            }
            AstraVisualGifts.sendGiftMessage(context: context, to: to, gift: entry.gift, text: text)
            AstraVisualGifts.refresh(context: context, sendMine: false, completion: { _ in })
        }
        AstraVisualGifts.change(context: context, change, completion: { result, _ in
            if case .done = result {
                done()
            } else if case .failed = result {
                // The answer may have been lost on the way.
                check { found in
                    guard let found, !AstraVisualGifts.has(entry, in: found) else {
                        completion(.failed)
                        return
                    }
                    done()
                    completion(.done)
                }
                return
            }
            completion(result)
        })
    }

    /// Wears a gift as the status AstraGram shows beside the account's name, or takes it off (nil).
    static func wear(context: AccountContext, entry: Entry?, completion: @escaping (ChangeResult) -> Void) {
        var change = AstraStreakBot.VisualGiftsChange()
        change.wear = .some(entry?.ref)
        AstraVisualGifts.change(context: context, change, completion: { result, _ in completion(result) })
    }

    /// The gift the account wears, if any.
    static func wornEntry(context: AccountContext) -> Entry? {
        let accountPeerId = context.account.peerId
        guard let worn = AstraVisualGifts.worn(accountPeerId: accountPeerId)[accountPeerId.id._internalGetInt64Value()] else {
            return nil
        }
        return AstraVisualGifts.entries(accountPeerId: accountPeerId, peerId: accountPeerId).first(where: { $0.ref == worn.ref })
    }

    /// The message a gift sends to the chat, as Telegram sends for a real gift: AstraGram draws it as a gift card, other
    /// apps show its text (with the caption).
    private static func sendGiftMessage(context: AccountContext, to: EnginePeer.Id, gift: Int64, text caption: String) {
        guard let item = AstraGiftMessage.gift(id: gift) else {
            return
        }
        let isRussian = context.sharedContext.currentPresentationData.with { $0 }.strings.baseLanguageCode.astraUsesRussianTexts
        var text = AstraGiftMessage.text(giftId: gift, title: item.title ?? (isRussian ? "подарок" : "gift"), isRussian: isRussian)
        if !caption.isEmpty {
            text += "\n\n" + caption
        }
        let _ = enqueueMessages(account: context.account, peerId: to, messages: [.message(text: text, attributes: [], inlineStickers: [:], mediaReference: nil, threadId: nil, replyToMessageId: nil, replyToStoryId: nil, localGroupingKey: nil, correlationId: nil, bubbleUpEmojiOrStickersets: [])]).startStandalone()
    }

    /// Telegram has no unique versions of some gifts (`AstraGiftCatalog.hasNoUniqueVersions`). AstraGram's have the
    /// gift's own animation in other colours for models and take the patterns and backdrops of another gift, `donor`: the same one on every device, so
    /// that all of them draw one look.
    private static func ordinaryAttributes(models: [StarGift.UniqueGift.Attribute], donor: [StarGift.UniqueGift.Attribute]) -> [StarGift.UniqueGift.Attribute] {
        let looks = donor.filter { attribute in
            switch attribute {
            case .pattern, .backdrop:
                return true
            case .model, .originalInfo:
                return false
            }
        }
        return looks.isEmpty ? [] : models + looks
    }

    /// The variants an upgrade spins through: Telegram's preview, or some of AstraGram's own ones for a gift
    /// Telegram does not upgrade.
    static func upgradePreview(context: AccountContext, gift: StarGift.Gift) -> Signal<StarGiftUpgradePreview?, NoError> {
        guard gift.upgradeStars == nil else {
            return context.engine.payments.starGiftUpgradePreview(giftId: gift.id)
        }
        return AstraVisualGifts.attributes(context: context, giftIds: [gift.id], waitsForModels: true)
        |> take(1)
        |> map { attributes -> StarGiftUpgradePreview? in
            let all = attributes[gift.id] ?? []
            func some(_ type: StarGift.UniqueGift.Attribute.AttributeType) -> [StarGift.UniqueGift.Attribute] {
                return Array(all.filter { $0.attributeType == type }.shuffled().prefix(12))
            }
            let patterns = some(.pattern)
            let backdrops = some(.backdrop)
            // The spin picks a different one each time: it needs two at least.
            guard patterns.count > 1, backdrops.count > 1 else {
                return nil
            }
            return StarGiftUpgradePreview(attributes: some(.model) + patterns + backdrops, prices: [], nextPrices: [])
        }
    }

    /// Telegram's unique-gift attributes of each of `giftIds` (cached by Telegram's own code). The models
    /// AstraGram makes itself (`AstraGiftModels`) come later in a second value, or in the first with `waitsForModels`.
    static func attributes(context: AccountContext, giftIds: Set<Int64>, waitsForModels: Bool = false) -> Signal<[Int64: [StarGift.UniqueGift.Attribute]], NoError> {
        if giftIds.isEmpty {
            return .single([:])
        }
        return AstraGiftCatalog.gifts(context: context)
        |> filter { $0 != nil }
        |> take(1)
        |> mapToSignal { catalog -> Signal<[(Int64, [StarGift.UniqueGift.Attribute])], NoError> in
            var notUpgraded: [Int64: StarGift.Gift] = [:]
            var donor: Int64?
            for item in catalog ?? [] {
                guard case let .generic(gift) = item else {
                    continue
                }
                if gift.upgradeStars != nil {
                    donor = min(donor ?? gift.id, gift.id)
                } else {
                    notUpgraded[gift.id] = gift
                }
            }
            return combineLatest(giftIds.map { id -> Signal<(Int64, [StarGift.UniqueGift.Attribute]), NoError> in
                let telegrams = context.engine.payments.getStarGiftUpgradeAttributes(giftId: id)
                |> take(1)
                |> map { $0 ?? [] }
                guard let gift = notUpgraded[id], let donor else {
                    return telegrams
                    |> map { (id, $0) }
                }
                let donorAttributes = context.engine.payments.getStarGiftUpgradeAttributes(giftId: donor)
                |> take(1)
                let own = combineLatest(AstraGiftModels.models(context: context, gift: gift, waits: waitsForModels), donorAttributes)
                |> map { models, donor in
                    return AstraVisualGifts.ordinaryAttributes(models: models, donor: donor ?? [])
                }
                if AstraGiftCatalog.hasNoUniqueVersions(gift) {
                    return own
                    |> map { (id, $0) }
                }
                // A named gift with no upgrade price: some have unique versions, sold ready-made.
                return telegrams
                |> mapToSignal { attributes -> Signal<[StarGift.UniqueGift.Attribute], NoError> in
                    return attributes.isEmpty ? own : .single(attributes)
                }
                |> map { (id, $0) }
            })
        }
        |> map { list -> [Int64: [StarGift.UniqueGift.Attribute]] in
            return Dictionary(list, uniquingKeysWith: { lhs, _ in lhs })
        }
    }

    /// The unique gift a visual gift was upgraded to, drawn as Telegram draws one; nil when Telegram's list no longer
    /// has its attributes.
    static func uniqueGift(gift: StarGift.Gift, look: AstraUniqueLook, attributes: [StarGift.UniqueGift.Attribute], ownerPeerId: EnginePeer.Id?) -> StarGift.UniqueGift? {
        var model: StarGift.UniqueGift.Attribute?
        var pattern: StarGift.UniqueGift.Attribute?
        var backdrop: StarGift.UniqueGift.Attribute?
        for attribute in attributes {
            switch attribute {
            case let .model(name, _, _, _) where name == look.model:
                model = attribute
            case let .pattern(name, _, _) where name == look.pattern:
                pattern = attribute
            case let .backdrop(name, _, _, _, _, _, _) where name == look.backdrop:
                backdrop = attribute
            default:
                break
            }
        }
        guard let model, let pattern, let backdrop else {
            return nil
        }
        // A stable ID of its own, never one of Telegram's.
        let id = Int64(bitPattern: UInt64(bitPattern: gift.id) &* 31 &+ UInt64(look.number)) | Int64.min
        return StarGift.UniqueGift(
            id: id,
            giftId: gift.id,
            title: gift.title ?? "Gift",
            number: look.number,
            slug: "",
            owner: ownerPeerId.map { .peerId($0) } ?? .name(""),
            attributes: [model, pattern, backdrop],
            availability: StarGift.UniqueGift.Availability(issued: look.number, total: gift.availability?.total ?? max(look.number, 1)),
            giftAddress: nil,
            resellAmounts: nil,
            resellForTonOnly: false,
            releasedBy: nil,
            valueAmount: nil,
            valueCurrency: nil,
            valueUsdAmount: nil,
            flags: [],
            themePeerId: nil,
            peerColor: nil,
            hostPeerId: nil,
            minOfferStars: nil,
            craftChancePermille: nil
        )
    }

    /// The worn gifts of all the accounts on this device (each account learns the people in its own chats).
    private static var wornByAccount: [EnginePeer.Id: [Int64: AstraWornGift]] = [:]

    /// Shows the worn gifts beside the names: the unique ones with their backdrop, as Telegram shows a worn
    /// collectible; the others as their sticker.
    static func applyWorn(context: AccountContext) {
        let accountPeerId = context.account.peerId
        AstraVisualGifts.wornByAccount[accountPeerId] = AstraVisualGifts.worn(accountPeerId: accountPeerId)
        var all: [Int64: AstraWornGift] = [:]
        for (_, worn) in AstraVisualGifts.wornByAccount {
            all.merge(worn, uniquingKeysWith: { lhs, _ in lhs })
        }
        // Each account of this device knows best what it wears itself: another one may still remember a gift taken off.
        for (account, worn) in AstraVisualGifts.wornByAccount {
            let own = account.id._internalGetInt64Value()
            all[own] = worn[own]
        }
        let uniqueIds = Set(all.values.filter { $0.unique != nil }.map { $0.gift })
        let catalog = AstraGiftCatalog.gifts(context: context)
        |> filter { $0 != nil }
        |> take(1)
        let _ = (combineLatest(catalog, AstraVisualGifts.attributes(context: context, giftIds: uniqueIds))
        |> take(1)
        |> mapToSignal { catalog, attributes -> Signal<Never, NoError> in
            var gifts: [Int64: StarGift.Gift] = [:]
            for gift in catalog ?? [] {
                if case let .generic(gift) = gift {
                    gifts[gift.id] = gift
                }
            }
            var statuses: [Int64: PeerEmojiStatus] = [:]
            for (user, worn) in all {
                guard let gift = gifts[worn.gift] else {
                    continue
                }
                if let look = worn.unique, let unique = AstraVisualGifts.uniqueGift(gift: gift, look: look, attributes: attributes[worn.gift] ?? [], ownerPeerId: nil) {
                    var modelFile: Int64?
                    var patternFile: Int64?
                    var colors: (Int32, Int32, Int32, Int32)?
                    for attribute in unique.attributes {
                        switch attribute {
                        case let .model(_, file, _, _):
                            // A name's status draws Telegram's files only: a model made here stays the gift's own there.
                            modelFile = file.fileId.namespace == Namespaces.Media.LocalFile ? gift.file.fileId.id : file.fileId.id
                        case let .pattern(_, file, _):
                            patternFile = file.fileId.id
                        case let .backdrop(_, _, innerColor, outerColor, patternColor, textColor, _):
                            colors = (innerColor, outerColor, patternColor, textColor)
                        default:
                            break
                        }
                    }
                    if let modelFile, let patternFile, let colors {
                        statuses[user] = PeerEmojiStatus(content: .starGift(id: unique.id, fileId: modelFile, title: "\(unique.title) #\(unique.number)", slug: "", patternFileId: patternFile, innerColor: colors.0, outerColor: colors.1, patternColor: colors.2, textColor: colors.3), expirationDate: nil)
                        continue
                    }
                }
                statuses[user] = PeerEmojiStatus(content: .emoji(fileId: gift.file.fileId.id), expirationDate: nil)
            }
            return AstraWornGifts.update(statuses, account: context.account)
        }).start()
    }

    private static func storeReceived(_ received: [Int64: [AstraReceivedGift]], accountPeerId: EnginePeer.Id) {
        var stored: [String: [AstraReceivedGift]] = [:]
        for (user, gifts) in received where !gifts.isEmpty {
            stored["\(user)"] = gifts
        }
        if AstraVisualGifts.received(accountPeerId: accountPeerId) != received.filter({ !$0.value.isEmpty }) {
            AstraVisualGifts.encode(stored, key: AstraVisualGifts.receivedKey(accountPeerId))
            AstraVisualGifts.changed()
        }
    }

    private static var lastRefresh: [EnginePeer.Id: Double] = [:]

    /// People whose profile was opened but who are not in the account's chats or contacts: asked about too.
    static var extraLookups: [EnginePeer.Id: Set<Int64>] = [:]
    private static var lastLookup: [EnginePeer.Id: CFAbsoluteTime] = [:]

    /// A profile was opened: its gifts and look are asked for now (at most every 20 s per person), so a person met
    /// in a group shows their AstraGram profile too. Only this person is asked about: asking about everyone in the
    /// chats again (as before) made the profile wait for the chat list and for several calls one after another, and
    /// spent the account's hourly allowance of lookups, which the badge shares.
    public static func lookUp(context: AccountContext, peerId: EnginePeer.Id) {
        guard peerId.namespace == Namespaces.Peer.CloudUser, peerId != context.account.peerId else {
            return
        }
        let now = CFAbsoluteTimeGetCurrent()
        if let last = AstraVisualGifts.lastLookup[peerId], now - last < 20.0 {
            return
        }
        AstraVisualGifts.lastLookup[peerId] = now
        let accountPeerId = context.account.peerId
        var extra = AstraVisualGifts.extraLookups[accountPeerId] ?? Set()
        extra.insert(peerId.id._internalGetInt64Value())
        if extra.count > 200 {
            extra = Set(extra.suffix(200))
        }
        AstraVisualGifts.extraLookups[accountPeerId] = extra
        let user = peerId.id._internalGetInt64Value()
        AstraStreakBot.visualGifts(accountPeerId: accountPeerId, set: nil, check: [user], completion: { result in
            Queue.mainQueue().async {
                guard let result, result.status == 200 else {
                    // Not answered: the next opening asks again at once.
                    AstraVisualGifts.lastLookup[peerId] = nil
                    return
                }
                AstraVisualGifts.storeOne(result, user: user, context: context)
            }
        })
    }

    private static var lastOwnLookup: [EnginePeer.Id: CFAbsoluteTime] = [:]
    private static var activeObserver: NSObjectProtocol?

    /// The account's own Plus look as others see it: asked for when the own profile or the settings are opened and when the
    /// app comes back, since it changes without this device too (a background taken down, another device).
    public static func lookUpOwnPlus(context: AccountContext) {
        let accountPeerId = context.account.peerId
        let now = CFAbsoluteTimeGetCurrent()
        guard AstraPlus.look(peerId: accountPeerId, accountPeerId: accountPeerId) != nil, AstraStreakBot.isLinked(accountPeerId: accountPeerId), now - (AstraVisualGifts.lastOwnLookup[accountPeerId] ?? 0.0) >= 5.0 else {
            return
        }
        AstraVisualGifts.lastOwnLookup[accountPeerId] = now
        let before = AstraPlus.look(peerId: accountPeerId, accountPeerId: accountPeerId)
        AstraStreakBot.visualGifts(accountPeerId: accountPeerId, set: nil, check: [], completion: { result in
            Queue.mainQueue().async {
                // Changed here meanwhile: the answer is older than that.
                guard let result, result.status == 200, result.isOwn, let plus = result.plus, AstraPlus.look(peerId: accountPeerId, accountPeerId: accountPeerId) == before else {
                    return
                }
                let user = accountPeerId.id._internalGetInt64Value()
                AstraPlus.setLook(plus[user], userId: user, accountPeerId: accountPeerId)
            }
        })
    }

    /// Stores the answer about one person beside what is known of the others.
    private static func storeOne(_ result: AstraStreakBot.VisualGiftsResult, user: Int64, context: AccountContext) {
        let accountPeerId = context.account.peerId
        let key = "\(user)"
        // The date goes first: the change below makes the profile read both.
        var dates = UserDefaults.standard.dictionary(forKey: AstraVisualGifts.othersDateKey(accountPeerId)) ?? [:]
        dates[key] = result.usersDate[user].map { NSNumber(value: $0) }
        UserDefaults.standard.set(dates, forKey: AstraVisualGifts.othersDateKey(accountPeerId))

        var metas = AstraVisualGifts.othersMeta(accountPeerId: accountPeerId)
        var meta: [String: AstraGiftMeta] = [:]
        for (gift, value) in result.usersMeta[user] ?? [:] {
            meta["\(gift)"] = value
        }
        let metaChanged = (metas[key] ?? [:]) != meta
        if metaChanged {
            metas[key] = meta.isEmpty ? nil : meta
            AstraVisualGifts.encode(metas, key: AstraVisualGifts.othersMetaKey(accountPeerId))
        }

        var others = AstraVisualGifts.others(accountPeerId: accountPeerId)
        let gifts = result.users[user] ?? []
        let giftsChanged = (others[user] ?? []) != gifts
        if giftsChanged {
            others[user] = gifts.isEmpty ? nil : gifts
            var stored: [String: [String]] = [:]
            for (other, list) in others {
                stored["\(other)"] = list.map { "\($0)" }
            }
            UserDefaults.standard.set(stored, forKey: AstraVisualGifts.othersKey(accountPeerId))
        }
        if metaChanged || giftsChanged {
            AstraVisualGifts.changed()
        }

        var received = AstraVisualGifts.received(accountPeerId: accountPeerId)
        received[user] = result.received[user]
        AstraVisualGifts.storeReceived(received, accountPeerId: accountPeerId)

        if let worn = result.worn {
            var stored = AstraVisualGifts.worn(accountPeerId: accountPeerId)
            if stored[user] != worn[user] {
                stored[user] = worn[user]
                AstraVisualGifts.encode(Dictionary(uniqueKeysWithValues: stored.map { ("\($0.key)", $0.value) }), key: AstraVisualGifts.wornKey(accountPeerId))
                AstraVisualGifts.changed()
                AstraVisualGifts.applyWorn(context: context)
            }
        }
        if let looks = result.premiumLooks {
            let _ = AstraPremiumLooks.update(userId: user, look: looks[user], account: context.account).start()
        }
        if let ratings = result.ratings {
            AstraOwnProfile.setOthersRating(ratings[user], userId: user, accountPeerId: accountPeerId)
        }
        if let profiles = result.profiles {
            AstraOwnProfile.setOthersProfile(profiles[user], userId: user, accountPeerId: accountPeerId)
        }
        if let plus = result.plus {
            AstraPlus.setLook(plus[user], userId: user, accountPeerId: accountPeerId)
        }
        if let badges = result.badges, AstraGramSettings.current.astraBadge {
            AstraBadge.setUser(user, shows: badges.contains(user), accountPeerId: accountPeerId)
        }
    }

    /// Tells the server the rating the account set for itself, right after a change; one that does not get there goes
    /// with the next refresh.
    static func sendRating(context: AccountContext) {
        let accountPeerId = context.account.peerId
        guard AstraOwnProfile.isRestored(accountPeerId: accountPeerId), AstraStreakBot.isAvailable, AstraStreakBot.isLinked(accountPeerId: accountPeerId), let rating = AstraOwnProfile.ratingToSend(accountPeerId: accountPeerId) else {
            return
        }
        AstraStreakBot.visualGifts(accountPeerId: accountPeerId, set: nil, rating: .some(rating), check: [], completion: { result in
            AstraVisualGifts.noteRatingTaken(result, rating: rating, accountPeerId: accountPeerId)
        })
    }

    /// A server that knows ratings answers with them: only then has it taken the one sent.
    private static func noteRatingTaken(_ result: AstraStreakBot.VisualGiftsResult?, rating: Int32?, accountPeerId: EnginePeer.Id) {
        if let result, result.status == 200, result.isOwn, result.ratings != nil {
            AstraOwnProfile.noteRatingSent(rating, accountPeerId: accountPeerId)
        }
    }

    /// The same for the wallet, the check mark and the usernames drawn on the account's profile.
    static func sendProfile(context: AccountContext) {
        let accountPeerId = context.account.peerId
        guard AstraOwnProfile.isRestored(accountPeerId: accountPeerId), AstraStreakBot.isAvailable, AstraStreakBot.isLinked(accountPeerId: accountPeerId), let profile = AstraOwnProfile.profileToSend(accountPeerId: accountPeerId) else {
            return
        }
        AstraStreakBot.visualGifts(accountPeerId: accountPeerId, set: nil, profile: profile, check: [], completion: { result in
            AstraVisualGifts.noteProfileTaken(result, profile: profile, accountPeerId: accountPeerId)
        })
    }

    private static func noteProfileTaken(_ result: AstraStreakBot.VisualGiftsResult?, profile: AstraSharedProfile, accountPeerId: EnginePeer.Id) {
        if let result, result.status == 200, result.isOwn, result.profiles != nil {
            AstraOwnProfile.noteProfileSent(profile, accountPeerId: accountPeerId)
        }
    }

    /// The Local Premium look, when the server lost it.
    private static func sendLook(context: AccountContext, look: [String: Any]?) {
        let accountPeerId = context.account.peerId
        guard let change = AstraLocalPremium.lookToSend(look, accountPeerId: accountPeerId) else {
            return
        }
        AstraStreakBot.visualGifts(accountPeerId: accountPeerId, set: nil, premiumLook: .some(change), check: [], completion: { result in
            AstraVisualGifts.noteLookTaken(result, look: look, accountPeerId: accountPeerId)
        })
    }

    private static func noteLookTaken(_ result: AstraStreakBot.VisualGiftsResult?, look: [String: Any]?, accountPeerId: EnginePeer.Id) {
        if let result, result.status == 200, result.isOwn, result.premiumLooks != nil {
            AstraLocalPremium.noteLookSent(look, accountPeerId: accountPeerId)
        }
    }

    /// The server answers about at most `checkBatch` people a call (MAX_GIFT_CHECK in the worker): the people are asked
    /// about in batches, one after another, and the answers are put together. The account's own list and look go with
    /// the first call only. The people of a batch that failed are `unanswered`: what is known of them stays.
    private static let checkBatch = 300

    private static func visualGiftsInBatches(accountPeerId: EnginePeer.Id, premiumLook: [String: Any]??, rating: Int32??, profile: AstraSharedProfile?, gramSeen: Int64?, check: [Int64], completion: @escaping (AstraStreakBot.VisualGiftsResult?) -> Void) {
        var batches: [[Int64]] = stride(from: 0, to: check.count, by: AstraVisualGifts.checkBatch).map { Array(check[$0 ..< min($0 + AstraVisualGifts.checkBatch, check.count)]) }
        if batches.isEmpty {
            batches = [[]]
        }
        var merged: AstraStreakBot.VisualGiftsResult?
        func step(_ index: Int) {
            let first = index == 0
            AstraStreakBot.visualGifts(accountPeerId: accountPeerId, set: nil, premiumLook: first ? premiumLook : nil, rating: first ? rating : nil, profile: first ? profile : nil, gramSeen: first ? gramSeen : nil, check: batches[index], completion: { result in
                Queue.mainQueue().async {
                    guard let result, result.status == 200 else {
                        if var merged {
                            merged.unanswered = Set(batches[index...].joined())
                            completion(merged)
                        } else if result?.status == 429 && !check.isEmpty {
                            // The hour's checks are used up: the account's own part goes alone.
                            AstraStreakBot.visualGifts(accountPeerId: accountPeerId, set: nil, premiumLook: premiumLook, rating: rating, profile: profile, gramSeen: gramSeen, check: [], completion: { result in
                                var result = result
                                result?.unanswered = Set(check)
                                completion(result)
                            })
                        } else {
                            completion(result)
                        }
                        return
                    }
                    if var current = merged {
                        current.users.merge(result.users, uniquingKeysWith: { _, new in new })
                        current.usersDate.merge(result.usersDate, uniquingKeysWith: { _, new in new })
                        current.usersMeta.merge(result.usersMeta, uniquingKeysWith: { _, new in new })
                        current.received.merge(result.received, uniquingKeysWith: { _, new in new })
                        if let worn = result.worn {
                            current.worn = (current.worn ?? [:]).merging(worn, uniquingKeysWith: { _, new in new })
                        }
                        if let looks = result.premiumLooks {
                            current.premiumLooks = (current.premiumLooks ?? [:]).merging(looks, uniquingKeysWith: { _, new in new })
                        }
                        if let ratings = result.ratings {
                            current.ratings = (current.ratings ?? [:]).merging(ratings, uniquingKeysWith: { _, new in new })
                        }
                        if let profiles = result.profiles {
                            current.profiles = (current.profiles ?? [:]).merging(profiles, uniquingKeysWith: { _, new in new })
                        }
                        if let plus = result.plus {
                            current.plus = (current.plus ?? [:]).merging(plus, uniquingKeysWith: { _, new in new })
                        }
                        merged = current
                    } else {
                        merged = result
                    }
                    if index + 1 < batches.count {
                        step(index + 1)
                    } else {
                        completion(merged)
                    }
                }
            })
        }
        step(0)
    }

    /// Asks again when the last answer is more than a minute old: on an account switch, and when a profile is opened.
    static func refreshIfStale(context: AccountContext) {
        let peerId = context.account.peerId
        let now = CFAbsoluteTimeGetCurrent()
        if let last = AstraVisualGifts.lastRefresh[peerId], now - last < 60.0 {
            return
        }
        AstraVisualGifts.lastRefresh[peerId] = now
        AstraVisualGifts.refresh(context: context, sendMine: false, completion: { _ in })
    }

    /// Keeps the other people's gifts up to date while the app runs: at launch and every half hour, when the streak bot
    /// is connected (the shop connects it; it is never connected only for this).
    private static var catalogDisposable: Disposable?
    /// The account `catalogDisposable` was started for.
    private static var catalogAccountId: ObjectIdentifier?
    private static var languageDisposable: Disposable?

    /// Drops what `start` keeps for an account no longer on this device; without it the half-hourly requests went on
    /// after a logout.
    private static func stop(peerId: EnginePeer.Id, accountId: ObjectIdentifier) {
        if AstraVisualGifts.timerAccountIds[peerId] == accountId {
            AstraVisualGifts.timers[peerId]?.invalidate()
            AstraVisualGifts.timers[peerId] = nil
            AstraVisualGifts.timerAccountIds[peerId] = nil
            AstraVisualGifts.lastRefresh[peerId] = nil
        }
        if let listener = AstraVisualGifts.ownStatusListeners[peerId], listener.account == accountId {
            listener.disposable.dispose()
            AstraVisualGifts.ownStatusListeners[peerId] = nil
        }
        if AstraVisualGifts.catalogAccountId == accountId {
            // The next account shown starts it again.
            AstraVisualGifts.catalogDisposable?.dispose()
            AstraVisualGifts.catalogDisposable = nil
            AstraVisualGifts.catalogAccountId = nil
        }
    }

    /// The half-hourly refresh, or the end of it once the account has left this device.
    private static func timerFired(context: AccountContext) {
        let accountId = ObjectIdentifier(context.account)
        let _ = (context.sharedContext.activeAccountContexts
        |> take(1)
        |> deliverOnMainQueue).start(next: { active in
            guard active.accounts.contains(where: { ObjectIdentifier($0.1.account) == accountId }) else {
                AstraVisualGifts.stop(peerId: context.account.peerId, accountId: accountId)
                return
            }
            AstraVisualGifts.refresh(context: context, sendMine: false, completion: { _ in })
            astraRecheckVisualUsernames(context: context)
        })
    }

    /// The listener for a status picked in Telegram, per account, and the account object it was made for.
    private static var ownStatusListeners: [EnginePeer.Id: (account: ObjectIdentifier, disposable: Disposable)] = [:]

    static func start(context: AccountContext) {
        let peerId = context.account.peerId
        AstraVisualGifts.prepareCounting(peerId)
        if !AstraGramTransfer.isNew(accountPeerId: peerId) {
            // Before the look can be changed here: what there is now counts as sent.
            let _ = (context.engine.data.get(TelegramEngine.EngineData.Item.Peer.Peer(id: peerId))
            |> deliverOnMainQueue).start(next: { peer in
                if case let .user(user)? = peer {
                    AstraLocalPremium.prepareLook(AstraLocalPremium.sharedLook(account: user), accountPeerId: peerId)
                }
            })
        }
        // For the account shown last.
        if let activeObserver = AstraVisualGifts.activeObserver {
            NotificationCenter.default.removeObserver(activeObserver)
        }
        AstraVisualGifts.activeObserver = NotificationCenter.default.addObserver(forName: UIApplication.didBecomeActiveNotification, object: nil, queue: .main, using: { [weak context] _ in
            if let context {
                AstraVisualGifts.lookUpOwnPlus(context: context)
                AstraVisualGifts.settleGrams(context: context)
            }
        })
        if AstraVisualGifts.ownStatusListeners[peerId]?.account != ObjectIdentifier(context.account) {
            // The gifts given to the account as last known, until the server answers.
            AstraVisualGifts.confirmGiftCards(AstraVisualGifts.mineReceived(accountPeerId: peerId), accountPeerId: peerId)
            let cards = (AstraGiftMessage.checks
            |> filter { $0 == peerId }
            |> deliverOnMainQueue).start(next: { [weak context] _ in
                if let context {
                    AstraVisualGifts.checkGiftCards(context: context)
                }
            })
            // A new login of the same account replaces the listener holding the old context.
            AstraVisualGifts.ownStatusListeners[peerId]?.disposable.dispose()
            // Picking a Telegram emoji status takes off the AstraGram gift worn in its place (bug report #7: the gift
            // kept covering every status picked until it was taken off by hand).
            let disposable = (AstraWornGifts.ownStatusPicked.signal()
            |> filter { $0 == peerId }
            |> deliverOnMainQueue).start(next: { [weak context] _ in
                guard let context else {
                    return
                }
                AstraVisualGifts.wear(context: context, entry: nil, completion: { _ in })
            })
            // A transfer without an answer is asked again as soon as the connection is back, as its message promises.
            let online = (context.account.networkState
            |> map { state -> Bool in
                if case .online = state {
                    return true
                } else {
                    return false
                }
            }
            |> distinctUntilChanged
            |> filter { $0 }
            |> deliverOnMainQueue).start(next: { [weak context] _ in
                if let context {
                    AstraVisualGifts.settleGrams(context: context)
                }
            })
            AstraVisualGifts.ownStatusListeners[peerId] = (ObjectIdentifier(context.account), ActionDisposable {
                online.dispose()
                disposable.dispose()
                cards.dispose()
            })
        }
        if AstraVisualGifts.languageDisposable == nil {
            // The gift cards in chats speak the app's language, which may not be the iPhone's.
            AstraVisualGifts.languageDisposable = context.sharedContext.presentationData.start(next: { presentationData in
                AstraGiftMessage.setIsRussian(presentationData.strings.baseLanguageCode.astraUsesRussianTexts)
            })
        }
        astraRecheckVisualUsernames(context: context)
        if AstraVisualGifts.catalogDisposable == nil {
            AstraVisualGifts.catalogAccountId = ObjectIdentifier(context.account)
            // The catalog for drawing gift messages in chats (AstraGiftMessage), kept as the app refreshes it.
            AstraVisualGifts.catalogDisposable = AstraGiftCatalog.gifts(context: context).start(next: { gifts in
                var result: [Int64: StarGift.Gift] = [:]
                for gift in gifts ?? [] {
                    if case let .generic(gift) = gift {
                        result[gift.id] = gift
                    }
                }
                if !result.isEmpty {
                    AstraGiftMessage.setCatalog(result)
                }
            })
        }
        if let existing = AstraVisualGifts.timers[peerId] {
            if AstraVisualGifts.timerAccountIds[peerId] == ObjectIdentifier(context.account) {
                AstraVisualGifts.refreshIfStale(context: context)
                return
            }
            // A new login of the same account: the timer holding the old, logged-out context goes.
            existing.invalidate()
            AstraVisualGifts.timers[peerId] = nil
            AstraVisualGifts.lastRefresh[peerId] = nil
        }
        AstraVisualGifts.timerAccountIds[peerId] = ObjectIdentifier(context.account)
        // Play Gram an older version kept waiting for a first top-up.
        AstraGramTransfer.settle(accountPeerId: peerId)
        // The gifts worn as a status, as last known, until the server answers.
        AstraVisualGifts.applyWorn(context: context)
        let timer = SwiftSignalKit.Timer(timeout: AstraVisualGifts.refreshInterval, repeat: true, completion: { [weak context] in
            guard let context else {
                AstraVisualGifts.timers[peerId]?.invalidate()
                AstraVisualGifts.timers[peerId] = nil
                return
            }
            AstraVisualGifts.timerFired(context: context)
        }, queue: Queue.mainQueue())
        AstraVisualGifts.timers[peerId] = timer
        timer.start()
        Queue.mainQueue().after(5.0, {
            AstraVisualGifts.refreshIfStale(context: context)
        })
    }

    /// Asks the server for the gifts of the people in the chat list and contacts; `completion` says whether the server
    /// answered. Changes of the account's own list the server has not taken yet go before it, `sendMine` or not.
    static func refresh(context: AccountContext, sendMine: Bool, completion: @escaping (Bool) -> Void) {
        let accountPeerId = context.account.peerId
        guard AstraStreakBot.isAvailable, AstraStreakBot.tokenForLookup(accountPeerId: accountPeerId) != nil else {
            completion(false)
            return
        }
        AstraVisualGifts.prepareCounting(accountPeerId)
        AstraVisualGifts.sendMine(context: context, completion: { sent in
            AstraVisualGifts.ask(context: context, completion: { answered in
                completion(answered && (sent || !sendMine))
            })
        })
    }

    private static func ask(context: AccountContext, completion: @escaping (Bool) -> Void) {
        let accountPeerId = context.account.peerId
        let account = context.engine.data.get(TelegramEngine.EngineData.Item.Peer.Peer(id: accountPeerId))
        let _ = (combineLatest(AstraBadgeSync.candidates(context: context) |> take(1), account) |> deliverOnMainQueue).start(next: { candidates, account in
            // Opened profiles of people outside the chats and contacts go along (AstraVisualGifts.lookUp).
            var check = candidates
            for id in AstraVisualGifts.extraLookups[accountPeerId] ?? [] where !check.contains(id) {
                check.append(id)
            }
            let ownChanges = AstraVisualGifts.ownChanges[accountPeerId]
            // What the account set for itself goes along when it was changed here, and only after the server told what there
            // is from another device.
            let isRestored = AstraOwnProfile.isRestored(accountPeerId: accountPeerId)
            var isLookKnown = false
            var look: [String: Any]?
            if isRestored, case let .user(user)? = account {
                isLookKnown = true
                look = AstraLocalPremium.sharedLook(account: user)
            }
            let premiumLook: [String: Any]?? = isLookKnown ? AstraLocalPremium.lookToSend(look, accountPeerId: accountPeerId) : nil
            let rating: Int32?? = isRestored ? AstraOwnProfile.ratingToSend(accountPeerId: accountPeerId) : nil
            let profile = isRestored ? AstraOwnProfile.profileToSend(accountPeerId: accountPeerId) : nil
            let gramSeen = AstraGramTransfer.countedId(accountPeerId: accountPeerId)
            // Opened profiles first, so they are always in the answer.
            let extra = AstraVisualGifts.extraLookups[accountPeerId] ?? []
            check = check.filter { extra.contains($0) } + check.filter { !extra.contains($0) }
            AstraVisualGifts.visualGiftsInBatches(accountPeerId: accountPeerId, premiumLook: premiumLook, rating: rating, profile: profile, gramSeen: gramSeen, check: check, completion: { result in
                Queue.mainQueue().async {
                    guard var result = result, result.status == 200 else {
                        completion(false)
                        return
                    }
                    let asked = Set(check).subtracting(result.unanswered)
                    AstraVisualGifts.keepUnanswered(&result, accountPeerId: accountPeerId)
                    if premiumLook != nil {
                        AstraVisualGifts.noteLookTaken(result, look: look, accountPeerId: accountPeerId)
                    }
                    if let rating {
                        AstraVisualGifts.noteRatingTaken(result, rating: rating, accountPeerId: accountPeerId)
                    }
                    if let profile {
                        AstraVisualGifts.noteProfileTaken(result, profile: profile, accountPeerId: accountPeerId)
                    }
                    var stored: [String: [String]] = [:]
                    for (user, gifts) in result.users where !gifts.isEmpty {
                        stored["\(user)"] = gifts.map { "\($0)" }
                    }
                    let previous = AstraVisualGifts.others(accountPeerId: accountPeerId)
                    UserDefaults.standard.set(Dictionary(uniqueKeysWithValues: result.usersDate.map { ("\($0.key)", NSNumber(value: $0.value)) }), forKey: AstraVisualGifts.othersDateKey(accountPeerId))
                    if previous != result.users.filter({ !$0.value.isEmpty }) {
                        UserDefaults.standard.set(stored, forKey: AstraVisualGifts.othersKey(accountPeerId))
                        AstraVisualGifts.changed()
                    }
                    AstraVisualGifts.storeReceived(result.received, accountPeerId: accountPeerId)
                    var othersMeta: [String: [String: AstraGiftMeta]] = [:]
                    for (user, meta) in result.usersMeta where !meta.isEmpty {
                        othersMeta["\(user)"] = Dictionary(uniqueKeysWithValues: meta.map { ("\($0.key)", $0.value) })
                    }
                    if othersMeta != AstraVisualGifts.othersMeta(accountPeerId: accountPeerId) {
                        AstraVisualGifts.encode(othersMeta, key: AstraVisualGifts.othersMetaKey(accountPeerId))
                        AstraVisualGifts.changed()
                    }
                    // A gift bought while the server was being asked is not in the answer, and must not go with it.
                    let isOwnCurrent = ownChanges == AstraVisualGifts.ownChanges[accountPeerId]
                    AstraVisualGifts.storeOwn(result, context: context, replaceLooks: true, isOwnCurrent: isOwnCurrent)
                    AstraVisualGifts.settleReturns(context: context, result: result, asked: asked, isOwnCurrent: isOwnCurrent)
                    if isLookKnown, result.isOwn, let looks = result.premiumLooks, AstraLocalPremium.noteAnswer(hasLook: looks[accountPeerId.id._internalGetInt64Value()] != nil, look: look, accountPeerId: accountPeerId) {
                        AstraVisualGifts.sendLook(context: context, look: look)
                    }
                    completion(true)
                }
            })
        })
    }

    /// Puts what is stored of the people the server did not answer about into its answer, which replaces all of it.
    private static func keepUnanswered(_ result: inout AstraStreakBot.VisualGiftsResult, accountPeerId: EnginePeer.Id) {
        guard !result.unanswered.isEmpty else {
            return
        }
        let others = AstraVisualGifts.others(accountPeerId: accountPeerId)
        let dates = UserDefaults.standard.dictionary(forKey: AstraVisualGifts.othersDateKey(accountPeerId)) ?? [:]
        let metas = AstraVisualGifts.othersMeta(accountPeerId: accountPeerId)
        let received = AstraVisualGifts.received(accountPeerId: accountPeerId)
        let worn = AstraVisualGifts.worn(accountPeerId: accountPeerId)
        for user in result.unanswered {
            result.users[user] = others[user]
            result.usersDate[user] = (dates["\(user)"] as? NSNumber)?.int32Value
            result.received[user] = received[user]
            result.worn?[user] = worn[user]
            if let meta = metas["\(user)"] {
                var known: [Int64: AstraGiftMeta] = [:]
                for (gift, value) in meta {
                    if let gift = Int64(gift) {
                        known[gift] = value
                    }
                }
                result.usersMeta[user] = known
            }
        }
    }

    /// The gifts in collections, for a transfer file (`AstraDeviceTransfer`), and from one.
    static func collectionsToTransfer(accountPeerId: EnginePeer.Id) -> [String: [String]] {
        return AstraVisualGifts.collections(accountPeerId: accountPeerId)
    }

    static func replaceCollections(_ collections: [String: [String]], accountPeerId: EnginePeer.Id) {
        AstraVisualGifts.encode(collections, key: AstraVisualGifts.collectionsKey(accountPeerId))
        AstraVisualGifts.changed()
    }
}

public extension ProfileGiftsContext.State.StarGift {
    /// A gift from AstraGram's gift shop: not bought, drawn only in AstraGram.
    var astraIsVisual: Bool {
        return self.reference == nil && self.collectionIds == [AstraVisualGifts.marker]
    }

    /// What lists tell an AstraGram gift apart by: it has no reference on Telegram.
    var astraItemId: String {
        return "astra_\(AstraVisualGifts.giftId(of: self))_\(self.date)_\(self.fromPeer?.id.toInt64() ?? 0)"
    }
}

extension AstraVisualGifts {
    static func giftId(of item: ProfileGiftsContext.State.StarGift) -> Int64 {
        switch item.gift {
        case let .generic(gift):
            return gift.id
        case let .unique(gift):
            return gift.giftId
        }
    }

    /// Kept in a synthetic item's collections, which no real gift has (Telegram's collection IDs are positive).
    static let marker: Int32 = Int32.min + 0x4153

    private static func originalInfoKey(_ accountPeerId: EnginePeer.Id) -> String {
        return "astragram.visualGifts.originalInfo.\(accountPeerId.toInt64())"
    }

    /// The own gifts whose upgrade kept the giver's name and words ("Add sender's name" in the upgrade); this device's only.
    static func keepsOriginalInfo(accountPeerId: EnginePeer.Id, ref: String) -> Bool {
        return (UserDefaults.standard.stringArray(forKey: AstraVisualGifts.originalInfoKey(accountPeerId)) ?? []).contains(ref)
    }

    static func setKeepsOriginalInfo(accountPeerId: EnginePeer.Id, ref: String, keeps: Bool) {
        let key = AstraVisualGifts.originalInfoKey(accountPeerId)
        var refs = (UserDefaults.standard.stringArray(forKey: key) ?? []).filter { $0 != ref }
        if keeps {
            refs.append(ref)
        }
        UserDefaults.standard.set(refs, forKey: key)
        AstraVisualGifts.changed()
    }

    /// The upgraded gift with the line Telegram shows under a gift that kept its sender.
    private static func withOriginalInfo(_ unique: StarGift.UniqueGift, entry: Entry, fromPeer: EnginePeer?) -> StarGift.UniqueGift {
        guard case let .peerId(ownerPeerId) = unique.owner, (UserDefaults.standard.stringArray(forKey: AstraVisualGifts.originalInfoKey(ownerPeerId)) ?? []).contains(entry.ref) else {
            return unique
        }
        // A gift bought for oneself came from oneself; an unknown or anonymous giver is not named.
        let sender = entry.received == nil ? ownerPeerId : (entry.received?.anonymous == true ? nil : fromPeer?.id)
        return unique.withAttributes(unique.attributes + [.originalInfo(senderPeerId: sender, recipientPeerId: ownerPeerId, date: entry.date, text: entry.received?.text, entities: nil)])
    }

    static func item(gift: StarGift.Gift, entry: Entry, fromPeer: EnginePeer?, unique: StarGift.UniqueGift? = nil, reference: StarGiftReference? = nil) -> ProfileGiftsContext.State.StarGift {
        let unique = unique.map { AstraVisualGifts.withOriginalInfo($0, entry: entry, fromPeer: fromPeer) }
        return ProfileGiftsContext.State.StarGift(
            gift: unique.map { .unique($0) } ?? .generic(gift),
            reference: reference,
            fromPeer: entry.received?.anonymous == true && entry.received?.from == 0 ? nil : fromPeer,
            date: entry.date,
            text: entry.received?.text,
            entities: nil,
            nameHidden: entry.received == nil || entry.received?.anonymous == true,
            savedToProfile: !entry.meta.isHidden,
            pinnedToTop: entry.meta.isPinned,
            // What Telegram gives for the gift; only for one that someone gave, and not once it is upgraded.
            convertStars: entry.received != nil && unique == nil && gift.convertStars > 0 ? gift.convertStars : nil,
            canUpgrade: false,
            canExportDate: nil,
            upgradeStars: nil,
            transferStars: nil,
            canTransferDate: nil,
            canResaleDate: nil,
            collectionIds: [AstraVisualGifts.marker],
            prepaidUpgradeHash: nil,
            upgradeSeparate: false,
            dropOriginalDetailsStars: nil,
            number: unique?.number,
            isRefunded: false,
            canCraftAt: nil
        )
    }

    /// The entry a synthetic item of `peerId`'s profile was made from.
    public static func entry(accountPeerId: EnginePeer.Id, peerId: EnginePeer.Id, item: ProfileGiftsContext.State.StarGift) -> Entry? {
        guard item.astraIsVisual else {
            return nil
        }
        let giftId: Int64
        switch item.gift {
        case let .generic(gift):
            giftId = gift.id
        case let .unique(gift):
            giftId = gift.giftId
        }
        let entries = AstraVisualGifts.entries(accountPeerId: accountPeerId, peerId: peerId).filter { $0.gift == giftId && $0.date == item.date }
        // A giver this device does not know (or an anonymous one) has no peer: such an item matches by gift and date.
        return entries.first(where: { entry in
            if let fromPeer = item.fromPeer {
                return entry.received?.from == fromPeer.id.id._internalGetInt64Value()
            }
            return true
        })
    }
}

/// The visual gift `peerId` wears beside their name, as their profile lists it; nil when this account knows of none.
public func astraWornGiftItem(context: AccountContext, peerId: EnginePeer.Id) -> Signal<ProfileGiftsContext.State.StarGift?, NoError> {
    guard let worn = AstraVisualGifts.worn(accountPeerId: context.account.peerId)[peerId.id._internalGetInt64Value()] else {
        return .single(nil)
    }
    return astraGiftItem(context: context, peerId: peerId, ref: worn.ref)
}

/// An AstraGram gift of somebody's as Telegram's gift screen takes it; nil when this account does not know the gift.
public func astraGiftItem(context: AccountContext, peerId: EnginePeer.Id, ref: String, reference: StarGiftReference? = nil) -> Signal<ProfileGiftsContext.State.StarGift?, NoError> {
    guard let entry = AstraVisualGifts.entries(accountPeerId: context.account.peerId, peerId: peerId).first(where: { $0.ref == ref }) else {
        return .single(nil)
    }
    let giver: Signal<EnginePeer?, NoError>
    if let received = entry.received, received.from != 0 {
        giver = context.engine.data.get(TelegramEngine.EngineData.Item.Peer.Peer(id: EnginePeer.Id(namespace: Namespaces.Peer.CloudUser, id: EnginePeer.Id.Id._internalFromInt64Value(received.from))))
    } else {
        giver = .single(nil)
    }
    return combineLatest(
        AstraGiftCatalog.gifts(context: context) |> filter { $0 != nil } |> take(1),
        AstraVisualGifts.attributes(context: context, giftIds: entry.meta.unique == nil ? [] : [entry.gift], waitsForModels: true),
        giver
    )
    |> take(1)
    |> map { catalog, attributes, giver -> ProfileGiftsContext.State.StarGift? in
        for item in catalog ?? [] {
            if case let .generic(gift) = item, gift.id == entry.gift {
                let unique = entry.meta.unique.flatMap { AstraVisualGifts.uniqueGift(gift: gift, look: $0, attributes: attributes[entry.gift] ?? [], ownerPeerId: peerId) }
                return AstraVisualGifts.item(gift: gift, entry: entry, fromPeer: giver, unique: unique, reference: reference)
            }
        }
        return nil
    }
}

/// A profile's gifts with its visual gifts after the pinned ones and before the rest; a filter keeps those it asks for. A
/// collection has the visual gifts its owner put there, first; only the owner sees them in it.
public func astraVisualGiftsState(context: AccountContext, peerId: EnginePeer.Id, collectionId: Int32? = nil, state: Signal<ProfileGiftsContext.State, NoError>) -> Signal<ProfileGiftsContext.State, NoError> {
    if collectionId != nil && peerId != context.account.peerId {
        return state
    }
    let catalog = AstraGiftCatalog.gifts(context: context)
    |> map { gifts -> [Int64: StarGift.Gift] in
        var result: [Int64: StarGift.Gift] = [:]
        for gift in gifts ?? [] {
            if case let .generic(gift) = gift {
                result[gift.id] = gift
            }
        }
        return result
    }
    if peerId != context.account.peerId {
        Queue.mainQueue().async {
            AstraVisualGifts.refreshIfStale(context: context)
        }
    }
    // The givers, when this device knows them.
    var shownEntries = AstraVisualGifts.entriesSignal(accountPeerId: context.account.peerId, peerId: peerId)
    if let collectionId {
        shownEntries = combineLatest(shownEntries, AstraVisualGifts.collectionRefs(accountPeerId: context.account.peerId, collectionId: collectionId))
        |> map { entries, refs -> [AstraVisualGifts.Entry] in
            return refs.compactMap { ref in entries.first(where: { $0.ref == ref }) }
        }
    }
    let entries = shownEntries
    |> mapToSignal { entries -> Signal<([AstraVisualGifts.Entry], [EnginePeer.Id: EnginePeer]), NoError> in
        let givers = Set(entries.compactMap { $0.received.map { EnginePeer.Id(namespace: Namespaces.Peer.CloudUser, id: EnginePeer.Id.Id._internalFromInt64Value($0.from)) } })
        if givers.isEmpty {
            return .single((entries, [:]))
        }
        return context.engine.data.get(EngineDataMap(givers.map(TelegramEngine.EngineData.Item.Peer.Peer.init(id:))))
        |> map { peers -> ([AstraVisualGifts.Entry], [EnginePeer.Id: EnginePeer]) in
            var result: [EnginePeer.Id: EnginePeer] = [:]
            for (id, peer) in peers {
                if let peer {
                    result[id] = peer
                }
            }
            return (entries, result)
        }
    }
    // Telegram's attributes of the upgraded gifts, to draw them as unique ones.
    let entriesWithAttributes = entries
    |> mapToSignal { entries, peers -> Signal<([AstraVisualGifts.Entry], [EnginePeer.Id: EnginePeer], [Int64: [StarGift.UniqueGift.Attribute]]), NoError> in
        let ids = Set(entries.filter { $0.meta.unique != nil }.map { $0.gift })
        return AstraVisualGifts.attributes(context: context, giftIds: ids)
        |> map { (entries, peers, $0) }
    }
    return combineLatest(state, entriesWithAttributes, catalog)
    |> map { state, entriesAndPeers, catalog -> ProfileGiftsContext.State in
        let (entries, peers, attributes) = entriesAndPeers
        let items = entries.compactMap { entry -> ProfileGiftsContext.State.StarGift? in
            guard let gift = catalog[entry.gift] else {
                return nil
            }
            let fromPeer = entry.received.flatMap { peers[EnginePeer.Id(namespace: Namespaces.Peer.CloudUser, id: EnginePeer.Id.Id._internalFromInt64Value($0.from))] }
            let unique = entry.meta.unique.flatMap { AstraVisualGifts.uniqueGift(gift: gift, look: $0, attributes: attributes[entry.gift] ?? [], ownerPeerId: peerId) }
            return AstraVisualGifts.item(gift: gift, entry: entry, fromPeer: fromPeer, unique: unique)
        }
        if items.isEmpty {
            return state
        }
        if collectionId != nil {
            var state = state
            let shownItems = items.filter { state.filter.astraIncludes($0) }
            state.gifts = items + state.gifts
            state.filteredGifts = shownItems + state.filteredGifts
            state.count = (state.count ?? 0) + Int32(shownItems.count)
            return state
        }
        // Pinned AstraGram gifts first (in the order they were pinned), then the owner's pinned Telegram gifts, then all
        // the others together, by the date or the price as Telegram's are ordered.
        let pinnedEntries = entries.enumerated().filter { $0.element.meta.isPinned }.sorted(by: { ($0.element.meta.pinnedAt ?? 0) < ($1.element.meta.pinnedAt ?? 0) })
        let pinnedItems = pinnedEntries.compactMap { pair in items.first(where: { $0.date == pair.element.date && $0.pinnedToTop && AstraVisualGifts.giftId(of: $0) == pair.element.gift }) }
        let otherItems = items.filter { !$0.pinnedToTop }
        // Only the owner's prices are known here, in TON, so gifts with one stand over those with a price in Stars.
        let prices = peerId == context.account.peerId ? AstraOwnProfile.values(accountPeerId: peerId).giftPrices ?? [:] : [:]
        var ownPrices: [Int64: Int64] = [:]
        for entry in entries where entry.meta.unique != nil {
            if let price = prices[entry.ref] {
                // Two of a kind with one date are the same to this list: the dearer price stands for both.
                let key = entry.gift &* 31 &+ Int64(entry.date)
                ownPrices[key] = max(ownPrices[key] ?? 0, (Int64(1) << 40) + min(price, Int64(1) << 60))
            }
        }
        let sorting = state.sorting
        func ownKey(_ item: ProfileGiftsContext.State.StarGift) -> Int64 {
            guard case .value = sorting else {
                return Int64(item.date)
            }
            let giftId = AstraVisualGifts.giftId(of: item)
            if case .unique = item.gift, let price = ownPrices[giftId &* 31 &+ Int64(item.date)] {
                return price
            }
            return catalog[giftId]?.price ?? 0
        }
        func telegramKey(_ item: ProfileGiftsContext.State.StarGift) -> Int64? {
            guard case .value = sorting else {
                return Int64(item.date)
            }
            // Telegram does not say what it takes a collectible gift to be worth.
            guard case let .generic(gift) = item.gift else {
                return nil
            }
            return gift.price
        }
        func inserted(_ list: [ProfileGiftsContext.State.StarGift], filter: ProfileGiftsContext.Filters) -> [ProfileGiftsContext.State.StarGift] {
            let pinned = list.prefix(while: { $0.pinnedToTop })
            return pinnedItems.filter { filter.astraIncludes($0) } + Array(pinned) + astraMergedByKey(otherItems.filter { filter.astraIncludes($0) }, into: Array(list.dropFirst(pinned.count)), ownKey: ownKey, otherKey: telegramKey)
        }
        var state = state
        state.gifts = inserted(state.gifts, filter: .All)
        state.filteredGifts = inserted(state.filteredGifts, filter: state.filter)
        state.count = (state.count ?? 0) + Int32(items.filter { state.filter.astraIncludes($0) }.count)
        return state
    }
}
