import Foundation
import Postbox
import SwiftSignalKit

/// The Local Premium look in a transfer file, under the names `AstraLocalPremium.sharedLook` gives.
public struct AstraTransferLook: Equatable {
    /// The emoji status, and when it ends.
    public var status: Int64?
    public var statusUntil: Int32?
    public var nameColor: Int32?
    public var backgroundEmoji: Int64?
    public var profileColor: Int32?
    public var profileBackgroundEmoji: Int64?

    public init(status: Int64? = nil, statusUntil: Int32? = nil, nameColor: Int32? = nil, backgroundEmoji: Int64? = nil, profileColor: Int32? = nil, profileBackgroundEmoji: Int64? = nil) {
        self.status = status
        self.statusUntil = statusUntil
        self.nameColor = nameColor
        self.backgroundEmoji = backgroundEmoji
        self.profileColor = profileColor
        self.profileBackgroundEmoji = profileBackgroundEmoji
    }
}

/// What a transfer file carries of one account. Nil: the file says nothing about it, and this device's own stays.
public struct AstraTransferAccount: Equatable {
    public var own: AstraOwnProfileValues?
    /// Newest first, as the two histories are kept.
    public var stars: [AstraStarsOperation]?
    public var gram: [AstraGramOperation]?
    public var lastIncomingId: Int64?
    public var look: AstraTransferLook?
    /// Local Premium was on where the file comes from.
    public var isLookKept: Bool
    /// The gifts on the balance's card.
    public var card: [AstraCardGift]?
    /// The AstraGram gifts in Telegram's gift collections: the refs, in order, by the collection's ID.
    public var collections: [String: [String]]?

    public init(own: AstraOwnProfileValues? = nil, stars: [AstraStarsOperation]? = nil, gram: [AstraGramOperation]? = nil, lastIncomingId: Int64? = nil, look: AstraTransferLook? = nil, isLookKept: Bool = false, card: [AstraCardGift]? = nil, collections: [String: [String]]? = nil) {
        self.own = own
        self.stars = stars
        self.gram = gram
        self.lastIncomingId = lastIncomingId
        self.look = look
        self.isLookKept = isLookKept
        self.card = card
        self.collections = collections
    }
}

/// Which installation made a transfer file, and when.
public struct AstraTransferOrigin: Equatable {
    public var device: String
    /// "ios" or "android".
    public var platform: String
    public var date: Int32?

    public init(device: String, platform: String, date: Int32?) {
        self.device = device
        self.platform = platform
        self.date = date
    }
}

/// AstraGram: the settings and the made-up profile from one of the user's devices to another, as a file in their own Saved
/// Messages. AstraGram's server never gets it. The file is a settings backup (`AstraBackup`) with two more objects,
/// "transfer" and "account", which are written and read here; the Android app has the same.
public enum AstraDeviceTransfer {
    public static let fileName = "AstraGram-transfer.json"
    /// A larger file is not taken, nor sent.
    public static let maxFileSize: Int64 = 4 * 1024 * 1024

    /// Telegram's IDs of people and channels fit in these; `PeerId` traps on much larger ones.
    private static let maxUserId: Int64 = 0xff_ffff_ffff
    private static let maxChannelId: Int64 = 999_999_999_999
    private static let maxNameLength = 128
    private static let maxGiftPrices = 1000
    private static let maxCollections = 200
    /// No account has more AstraGram gifts: 100 of its own and as many as others may give.
    private static let maxCollectionGifts = 2000

    /// The transfer file `message` carries, when the account itself put it in its Saved Messages: nothing forwarded there,
    /// from anybody, is taken.
    public static func file(in message: EngineMessage, accountPeerId: PeerId) -> TelegramMediaFile? {
        let message = message._asMessage()
        guard message.id.peerId == accountPeerId, message.id.namespace == Namespaces.Message.Cloud, message.author?.id == accountPeerId, message.forwardInfo == nil else {
            return nil
        }
        for media in message.media {
            if let file = media as? TelegramMediaFile, file.fileName == AstraDeviceTransfer.fileName, let size = file.size, size > 0, size < AstraDeviceTransfer.maxFileSize {
                return file
            }
        }
        return nil
    }

    // MARK: Writing

    public static func originObject(_ origin: AstraTransferOrigin) -> [String: Any] {
        var object: [String: Any] = ["device": origin.device, "platform": origin.platform]
        if let date = origin.date {
            object["date"] = NSNumber(value: date)
        }
        return object
    }

    /// What this device keeps for the account. `look` is `AstraLocalPremium.sharedLook`. People and channels hidden with
    /// either passcode are not named.
    public static func accountObject(accountPeerId: PeerId, look: [String: Any]?, collections: [String: [String]]? = nil) -> [String: Any] {
        AstraGramTransfer.settle(accountPeerId: accountPeerId)
        let gram = AstraGramTransfer.stored(accountPeerId)
        let account = AstraTransferAccount(
            own: AstraOwnProfile.values(accountPeerId: accountPeerId),
            stars: AstraStarsHistory.operations(accountPeerId: accountPeerId),
            gram: gram.operations,
            lastIncomingId: gram.lastIncomingId,
            look: look.map { AstraDeviceTransfer.readLook($0, now: 0) },
            isLookKept: AstraGramSettings.current.localPremium,
            card: AstraOwnProfile.cardGiftsToTransfer(accountPeerId: accountPeerId),
            collections: collections
        )
        return AstraDeviceTransfer.object(account, accountPeerId: accountPeerId, isHidden: { peerId in
            return AstraHiddenChats.isHiddenByAnyPasscode(peerId.toInt64(), accountPeerId: accountPeerId.toInt64())
        })
    }

    static func object(_ account: AstraTransferAccount, accountPeerId: PeerId, isHidden: (PeerId) -> Bool) -> [String: Any] {
        func shownUser(_ user: Int64?) -> Int64? {
            guard let user, user > 0, user <= AstraDeviceTransfer.maxUserId else {
                return nil
            }
            return isHidden(PeerId(namespace: Namespaces.Peer.CloudUser, id: PeerId.Id._internalFromInt64Value(user))) ? nil : user
        }

        var object: [String: Any] = [
            "id": "\(accountPeerId.id._internalGetInt64Value())",
            "lookKept": account.isLookKept
        ]
        if var own = account.own {
            let channel = own.channelId.map { PeerId($0) }
            own.channelId = nil
            if let channel, channel.namespace == Namespaces.Peer.CloudChannel, !isHidden(channel) {
                own.channelId = channel.id._internalGetInt64Value()
            } else {
                own.channelName = nil
            }
            object["own"] = AstraDeviceTransfer.json(own) ?? [String: Any]()
        }
        if let stars = account.stars {
            object["stars"] = AstraDeviceTransfer.json(stars.map { operation -> AstraStarsOperation in
                var operation = operation
                operation.user = shownUser(operation.user)
                return operation
            }) ?? [Any]()
        }
        if account.gram != nil || account.lastIncomingId != nil {
            var gram: [String: Any] = [:]
            if let operations = account.gram {
                gram["operations"] = AstraDeviceTransfer.json(operations.map { operation -> AstraGramOperation in
                    var operation = operation
                    operation.user = shownUser(operation.user)
                    return operation
                }) ?? [Any]()
            }
            if let lastIncomingId = account.lastIncomingId {
                gram["lastIncomingId"] = NSNumber(value: lastIncomingId)
            }
            object["gram"] = gram
        }
        if let card = account.card {
            // As the server has it.
            object["card"] = card.map { gift -> [String: Any] in
                return ["ref": gift.ref, "x": gift.x, "y": gift.y, "angle": gift.angle, "scale": gift.scale, "color": gift.isColor]
            }
        }
        if let collections = account.collections {
            object["collections"] = collections
        }
        if let look = account.look {
            var value: [String: Any] = [:]
            if let status = look.status {
                value["status"] = "\(status)"
                if let until = look.statusUntil {
                    value["statusUntil"] = NSNumber(value: until)
                }
            }
            if let nameColor = look.nameColor {
                value["nameColor"] = NSNumber(value: nameColor)
            }
            if let id = look.backgroundEmoji {
                value["backgroundEmoji"] = "\(id)"
            }
            if let profileColor = look.profileColor {
                value["profileColor"] = NSNumber(value: profileColor)
            }
            if let id = look.profileBackgroundEmoji {
                value["profileBackgroundEmoji"] = "\(id)"
            }
            object["look"] = value
        }
        return object
    }

    private static func json<T: Encodable>(_ value: T) -> Any? {
        guard let data = try? JSONEncoder().encode(value) else {
            return nil
        }
        return try? JSONSerialization.jsonObject(with: data)
    }

    // MARK: Reading

    /// A whole number, written as one or as decimal text.
    static func number(_ value: Any?) -> Int64? {
        if let text = value as? String {
            return Int64(text)
        }
        guard let number = value as? NSNumber, CFGetTypeID(number) != CFBooleanGetTypeID() else {
            return nil
        }
        return Int64(exactly: number)
    }

    private static func number(_ value: Any?, in range: ClosedRange<Int64>) -> Int64? {
        return AstraDeviceTransfer.number(value).flatMap { range.contains($0) ? $0 : nil }
    }

    private static func int32(_ value: Any?, in range: ClosedRange<Int32>) -> Int32? {
        return AstraDeviceTransfer.number(value, in: Int64(range.lowerBound) ... Int64(range.upperBound)).map { Int32($0) }
    }

    private static func isTrue(_ value: Any?) -> Bool {
        guard let number = value as? NSNumber, CFGetTypeID(number) == CFBooleanGetTypeID() else {
            return false
        }
        return number.boolValue
    }

    /// One line of text, cut to `limit`; nil when nothing is left.
    private static func line(_ value: Any?, limit: Int) -> String? {
        guard let text = value as? String else {
            return nil
        }
        let line = text.components(separatedBy: .newlines).joined(separator: " ").trimmingCharacters(in: .whitespaces)
        return line.isEmpty ? nil : String(line.prefix(limit))
    }

    /// Any document or custom emoji: an ID may be negative, but not 0.
    private static func documentId(_ value: Any?) -> Int64? {
        return AstraDeviceTransfer.number(value).flatMap { $0 != 0 ? $0 : nil }
    }

    /// The "transfer" object; nil when it names no device.
    public static func readOrigin(_ value: Any?) -> AstraTransferOrigin? {
        guard let object = value as? [String: Any], let device = object["device"] as? String, !device.isEmpty else {
            return nil
        }
        return AstraTransferOrigin(device: device, platform: object["platform"] as? String ?? "", date: AstraDeviceTransfer.int32(object["date"], in: 1 ... Int32.max))
    }

    /// The "account" object, down to what the user could have set by hand here; nil when it is of another account. An emoji
    /// status that ended before `now` is dropped.
    public static func readAccount(_ value: Any?, accountPeerId: PeerId, now: Int32) -> AstraTransferAccount? {
        guard let object = value as? [String: Any], let id = AstraDeviceTransfer.number(object["id"]), id == accountPeerId.id._internalGetInt64Value(), accountPeerId.namespace == Namespaces.Peer.CloudUser else {
            return nil
        }
        let gram = object["gram"] as? [String: Any]
        return AstraTransferAccount(
            own: (object["own"] as? [String: Any]).map { AstraDeviceTransfer.readOwn($0) },
            stars: (object["stars"] as? [Any]).map { Array($0.compactMap { AstraDeviceTransfer.readStars($0) }.prefix(AstraStarsHistory.maxOperations)) },
            gram: (gram?["operations"] as? [Any]).map { Array($0.compactMap { AstraDeviceTransfer.readGram($0) }.prefix(AstraGramTransfer.maxOperations)) },
            lastIncomingId: AstraDeviceTransfer.number(gram?["lastIncomingId"], in: 0 ... Int64.max),
            look: (object["look"] as? [String: Any]).map { AstraDeviceTransfer.readLook($0, now: now) },
            isLookKept: AstraDeviceTransfer.isTrue(object["lookKept"]),
            card: (object["card"] as? [Any]).map { AstraCardGift.valid($0.compactMap { AstraDeviceTransfer.readCardGift($0) }) },
            collections: (object["collections"] as? [String: Any]).map { AstraDeviceTransfer.readCollections($0) }
        )
    }

    /// "o" and a gift's ID, or "r" and the server's ID of a given one.
    private static func ref(_ value: Any?) -> String? {
        guard let ref = value as? String, let kind = ref.first, kind == "o" || kind == "r", let id = Int64(ref.dropFirst()), id != 0, ref == "\(kind)\(id)" else {
            return nil
        }
        return ref
    }

    private static func readCardGift(_ value: Any) -> AstraCardGift? {
        guard let object = value as? [String: Any], let ref = AstraDeviceTransfer.ref(object["ref"]), let x = (object["x"] as? NSNumber)?.doubleValue, let y = (object["y"] as? NSNumber)?.doubleValue, let angle = (object["angle"] as? NSNumber)?.doubleValue, let scale = (object["scale"] as? NSNumber)?.doubleValue else {
            return nil
        }
        return AstraCardGift(ref: ref, x: x, y: y, angle: angle, scale: scale, isColor: AstraDeviceTransfer.isTrue(object["color"]))
    }

    private static func readCollections(_ object: [String: Any]) -> [String: [String]] {
        var result: [String: [String]] = [:]
        for (id, value) in object {
            guard result.count < AstraDeviceTransfer.maxCollections, let number = Int32(id), number > 0, "\(number)" == id else {
                continue
            }
            var seen = Set<String>()
            let refs = (value as? [Any] ?? []).compactMap { AstraDeviceTransfer.ref($0) }.filter { seen.insert($0).inserted }
            if !refs.isEmpty {
                result[id] = Array(refs.prefix(AstraDeviceTransfer.maxCollectionGifts))
            }
        }
        return result
    }

    private static func readOwn(_ object: [String: Any]) -> AstraOwnProfileValues {
        let grams: ClosedRange<Int64> = 0 ... AstraGramTransfer.maxAmount
        var values = AstraOwnProfileValues()
        values.stars = AstraDeviceTransfer.number(object["stars"], in: 0 ... AstraOwnProfile.maxStars)
        values.nanograms = AstraDeviceTransfer.number(object["nanograms"], in: grams)
        values.withdrawnNanograms = AstraDeviceTransfer.number(object["withdrawnNanograms"], in: grams)
        values.rating = AstraDeviceTransfer.int32(object["rating"], in: 1 ... AstraOwnProfile.maxRating)
        values.phone = (object["phone"] as? String).flatMap { AstraOwnProfile.parsePhone($0) }
        values.wallet = AstraDeviceTransfer.number(object["wallet"], in: grams)
        if values.wallet != nil && AstraDeviceTransfer.isTrue(object["isWalletPrivate"]) {
            values.isWalletPrivate = true
        }
        if AstraDeviceTransfer.isTrue(object["isChecked"]) {
            values.isChecked = true
            values.checkStyle = (object["checkStyle"] as? String).flatMap { AstraCheckStyle(rawValue: $0)?.rawValue }
        }
        var usernames: [String] = []
        for case let name as String in object["usernames"] as? [Any] ?? [] {
            if usernames.count < AstraOwnProfile.maxUsernames, AstraOwnProfile.isUsername(name), !usernames.contains(where: { $0.lowercased() == name.lowercased() }) {
                usernames.append(name)
            }
        }
        values.usernames = usernames.isEmpty ? nil : usernames
        let known = Set((object["freeUsernames"] as? [Any] ?? []).compactMap { $0 as? String })
        let free = usernames.filter { known.contains($0) }
        values.freeUsernames = free.isEmpty ? nil : free
        var awards: [String: Int64] = [:]
        for (key, value) in object["awards"] as? [String: Any] ?? [:] {
            if let award = AstraVisualAward(rawValue: key), let value = AstraDeviceTransfer.number(value, in: 1 ... award.maxValue) {
                awards[key] = value
            }
        }
        values.awards = awards.isEmpty ? nil : awards
        values.tag = (object["tag"] as? String).flatMap { AstraOwnProfile.parseTag($0) }
        // Both or neither.
        if let points = AstraDeviceTransfer.number(object["ratingPoints"], in: 0 ... AstraOwnProfile.maxStars), let next = AstraDeviceTransfer.number(object["ratingNext"], in: 0 ... AstraOwnProfile.maxStars), next > points {
            values.ratingPoints = points
            values.ratingNext = next
        }
        // The plain ID, which both platforms know, not `PeerId.toInt64()`.
        if let channel = AstraDeviceTransfer.number(object["channelId"], in: 1 ... AstraDeviceTransfer.maxChannelId) {
            values.channelId = PeerId(namespace: Namespaces.Peer.CloudChannel, id: PeerId.Id._internalFromInt64Value(channel)).toInt64()
            values.channelName = AstraDeviceTransfer.line(object["channelName"], limit: AstraDeviceTransfer.maxNameLength)
        }
        values.phonePrice = AstraDeviceTransfer.number(object["phonePrice"], in: 1 ... AstraGramTransfer.maxAmount)
        var prices: [String: Int64] = [:]
        for (ref, value) in object["giftPrices"] as? [String: Any] ?? [:] {
            if !ref.isEmpty, ref.count <= AstraDeviceTransfer.maxNameLength, prices.count < AstraDeviceTransfer.maxGiftPrices, let price = AstraDeviceTransfer.number(value, in: 1 ... AstraGramTransfer.maxAmount) {
                prices[ref] = price
            }
        }
        values.giftPrices = prices.isEmpty ? nil : prices
        return values
    }

    private static func readStars(_ value: Any) -> AstraStarsOperation? {
        guard let object = value as? [String: Any], let kind = (object["kind"] as? String).flatMap({ AstraStarsOperation.Kind(rawValue: $0) }), let amount = AstraDeviceTransfer.number(object["amount"], in: 1 ... AstraOwnProfile.maxStars), let date = AstraDeviceTransfer.int32(object["date"], in: 1 ... Int32.max) else {
            return nil
        }
        var operation = AstraStarsOperation(
            kind: kind,
            amount: amount,
            date: date,
            user: AstraDeviceTransfer.number(object["user"], in: 1 ... AstraDeviceTransfer.maxUserId),
            gift: AstraDeviceTransfer.line(object["gift"], limit: AstraDeviceTransfer.maxNameLength),
            isReaction: AstraDeviceTransfer.isTrue(object["isReaction"]) ? true : nil,
            giftId: AstraDeviceTransfer.documentId(object["giftId"]),
            isExchange: AstraDeviceTransfer.isTrue(object["isExchange"]) ? true : nil
        )
        operation.id = AstraDeviceTransfer.line(object["id"], limit: AstraDeviceTransfer.maxNameLength)
        return operation
    }

    private static func readGram(_ value: Any) -> AstraGramOperation? {
        guard let object = value as? [String: Any], let kind = (object["kind"] as? String).flatMap({ AstraGramOperation.Kind(rawValue: $0) }), let amount = AstraDeviceTransfer.number(object["amount"], in: 1 ... AstraGramTransfer.maxAmount), let date = AstraDeviceTransfer.int32(object["date"], in: 1 ... Int32.max) else {
            return nil
        }
        return AstraGramOperation(
            kind: kind,
            amount: amount,
            date: date,
            user: AstraDeviceTransfer.number(object["user"], in: 1 ... AstraDeviceTransfer.maxUserId),
            isDice: AstraDeviceTransfer.isTrue(object["isDice"]) ? true : nil,
            isWithdrawal: AstraDeviceTransfer.isTrue(object["isWithdrawal"]) ? true : nil,
            comment: (object["comment"] as? String).flatMap { AstraGramTransfer.comment($0) }
        )
    }

    private static func readLook(_ object: [String: Any], now: Int32) -> AstraTransferLook {
        // As many colors as the server takes.
        let colors: ClosedRange<Int32> = 0 ... 999
        var look = AstraTransferLook(
            nameColor: AstraDeviceTransfer.int32(object["nameColor"], in: colors),
            backgroundEmoji: AstraDeviceTransfer.documentId(object["backgroundEmoji"]),
            profileColor: AstraDeviceTransfer.int32(object["profileColor"], in: colors),
            profileBackgroundEmoji: AstraDeviceTransfer.documentId(object["profileBackgroundEmoji"])
        )
        let until = AstraDeviceTransfer.int32(object["statusUntil"], in: 1 ... Int32.max)
        if let status = AstraDeviceTransfer.documentId(object["status"]), until.map({ $0 > now }) ?? true {
            look.status = status
            look.statusUntil = until
        }
        return look
    }

    // MARK: Taking

    /// Puts the file's own values and histories in place of this device's (main queue).
    public static func replaceValues(with account: AstraTransferAccount, accountPeerId: PeerId) {
        // First, so that nothing kept waiting is put on the balance from the file.
        AstraGramTransfer.settle(accountPeerId: accountPeerId)
        let incoming = AstraGramTransfer.stored(accountPeerId).incoming
        if let card = account.card {
            AstraOwnProfile.setCardGifts(card, accountPeerId: accountPeerId)
        }
        if let own = account.own {
            AstraOwnProfile.update(accountPeerId: accountPeerId, { $0 = own })
            // The server's are not taken over these.
            AstraOwnProfile.noteRestored(accountPeerId: accountPeerId)
        }
        if let stars = account.stars {
            AstraStarsHistory.replace(stars, accountPeerId: accountPeerId)
        }
        // The last transfer counted belongs to the balance it was counted on: one without the other would count a transfer
        // twice or never.
        let lastIncomingId = account.own != nil ? account.lastIncomingId : nil
        AstraGramTransfer.replace(operations: account.gram, lastIncomingId: lastIncomingId, accountPeerId: accountPeerId)
        if lastIncomingId != nil {
            // Those the server gave this device after the file was made are added to the balance from the file.
            let _ = AstraGramTransfer.takeIncoming(incoming, accountPeerId: accountPeerId)
        }
        AstraOwnProfile.redraw()
    }

    /// Puts the file's look in place of this device's and turns Local Premium on, if it was on there. An account with real
    /// Premium keeps the look Telegram has for it.
    public static func replaceLook(with transferred: AstraTransferAccount, account: Account) -> Signal<Void, NoError> {
        let accountPeerId = account.peerId
        let postbox = account.postbox
        guard transferred.look != nil || transferred.isLookKept else {
            return .single(Void())
        }
        return postbox.transaction { transaction -> Bool in
            guard let user = transaction.getPeer(accountPeerId) as? TelegramUser else {
                return false
            }
            return !AstraLocalPremium.hasServerPremium(EnginePeer(user))
        }
        |> deliverOnMainQueue
        |> mapToSignal { isTaken -> Signal<Void, NoError> in
            guard isTaken else {
                return .single(Void())
            }
            var cleared: (status: Bool, colors: Bool) = (false, false)
            if let look = transferred.look {
                cleared = AstraLocalPremium.replaceLook(look, accountPeerId: accountPeerId)
            }
            if transferred.isLookKept && !AstraGramSettings.current.localPremium {
                AstraGramSettings.update { $0.localPremium = true }
            }
            let isCleared = cleared
            return postbox.transaction { transaction -> Void in
                guard var user = transaction.getPeer(accountPeerId) as? TelegramUser else {
                    return
                }
                // The stored peer still has what this device drew on it before.
                if isCleared.status {
                    user = user.withUpdatedEmojiStatus(nil)
                }
                if isCleared.colors {
                    user = user.withUpdatedBackgroundEmojiId(nil).withUpdatedProfileColor(nil).withUpdatedProfileBackgroundEmojiId(nil)
                }
                updatePeersCustom(transaction: transaction, peers: [user], update: { _, updated in updated })
            }
        }
    }
}
