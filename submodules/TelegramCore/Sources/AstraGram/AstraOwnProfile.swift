import Foundation
import Postbox
import SwiftSignalKit

/// The awards Telegram gives for something done, drawn on the own profile as a number (`AstraOwnProfileValues.awards`).
public enum AstraVisualAward: String, CaseIterable {
    /// The level of a boosted channel.
    case boost
    /// The place in a gift auction.
    case auction
    /// Stars won in a giveaway.
    case giveaway
    /// Months of gifted Premium.
    case premium
    /// Stars a channel earned.
    case channel
    /// Stars an affiliate program earned.
    case partner

    /// Income and prizes could deceive people: only a level and a place go to others.
    public var isShared: Bool {
        return self == .boost || self == .auction
    }

    public var maxValue: Int64 {
        switch self {
        case .boost, .auction:
            return 9999
        case .premium:
            return 120
        case .giveaway, .channel, .partner:
            return AstraOwnProfile.maxStars
        }
    }
}

/// What stands beside the name in place of the check mark: AstraGram's own signs, none of them another organization's.
public enum AstraCheckStyle: String, CaseIterable {
    case star
    case crown
    case heart
    case bolt
    case flame
    case diamond
    case moon
    case music

    /// The system symbol drawn on the badge.
    public var symbolName: String {
        switch self {
        case .star:
            return "star.fill"
        case .crown:
            return "crown.fill"
        case .heart:
            return "heart.fill"
        case .bolt:
            return "bolt.fill"
        case .flame:
            return "flame.fill"
        case .diamond:
            return "suit.diamond.fill"
        case .moon:
            return "moon.fill"
        case .music:
            return "music.note"
        }
    }
}

/// What the user set for their own profile in the menu a triple tap on their name opens. Nil: Telegram's own value.
public struct AstraOwnProfileValues: Codable, Equatable {
    /// The Stars balance shown in Settings.
    public var stars: Int64?
    /// The Gram balance shown in Settings, in nanograms.
    public var nanograms: Int64?
    /// What was "withdrawn" from that balance to `wallet`: it still counts in the lifetime total.
    public var withdrawnNanograms: Int64?
    /// The rating level shown on the profile; other AstraGram users see it too.
    public var rating: Int32?
    /// The number shown on the own profile, as typed.
    public var phone: String?
    /// The Gram Wallet balance shown under the name, in nanograms.
    public var wallet: Int64?
    /// The wallet holds only what others sent (`AstraGramTransfer`): others do not see it until the user adds to it or
    /// sets it, as nobody's profile starts to show a balance they did not ask for.
    public var isWalletPrivate: Bool?
    /// A check mark beside the name (nil: none).
    public var isChecked: Bool?
    /// Usernames shown beside the real one, without "@".
    public var usernames: [String]?
    /// Those of `usernames` that Telegram said nobody has: only these are shown to others.
    public var freeUsernames: [String]?
    /// The awards drawn on the profile, by `AstraVisualAward.rawValue`.
    public var awards: [String: Int64]?
    /// A member tag, as groups give; others see it too.
    public var tag: String?
    /// The sign drawn in place of the check mark (`AstraCheckStyle.rawValue`; nil: the check mark). Others see it too.
    public var checkStyle: String?
    /// The points shown on the made-up rating, and those the next level takes: both or neither.
    public var ratingPoints: Int64?
    public var ratingNext: Int64?
    /// A channel shown on the own profile (`PeerId.toInt64()`), and its name for the menu.
    public var channelId: Int64?
    public var channelName: String?
    /// The price shown on the made-up number, in nanotons.
    public var phonePrice: Int64?
    /// The prices shown on the own upgraded AstraGram gifts, in nanotons, by the gift's ref.
    public var giftPrices: [String: Int64]?

    public init(stars: Int64? = nil, nanograms: Int64? = nil, rating: Int32? = nil, phone: String? = nil) {
        self.stars = stars
        self.nanograms = nanograms
        self.rating = rating
        self.phone = phone
    }

    public var isEmpty: Bool {
        return self == AstraOwnProfileValues()
    }

    /// The part other AstraGram users get, besides the rating.
    public var shared: AstraSharedProfile {
        let names = (self.usernames ?? []).filter { self.freeUsernames?.contains($0) == true }
        let awards = (self.awards ?? [:]).filter { AstraVisualAward(rawValue: $0.key)?.isShared == true }
        return AstraSharedProfile(wallet: self.isWalletPrivate == true ? nil : self.wallet.flatMap { $0 > 0 ? $0 : nil }, isChecked: self.isChecked == true, usernames: names, awards: awards, tag: self.tag, checkStyle: self.checkStyle)
    }
}

/// A gift put on the play balance's card, relative to the card's size.
public struct AstraCardGift: Codable, Equatable {
    /// How the server names the gift on its owner's profile.
    public let ref: String
    public var x: Double
    public var y: Double
    public var angle: Double
    public var scale: Double
    /// The card is in this gift's color; one gift at most.
    public var isColor: Bool

    public init(ref: String, x: Double, y: Double, angle: Double, scale: Double, isColor: Bool) {
        self.ref = ref
        self.x = x
        self.y = y
        self.angle = angle
        self.scale = scale
        self.isColor = isColor
    }

    /// As many as Telegram's wallet takes.
    public static let limit = 10
    /// The sizes Telegram's wallet lets a gift have on its card.
    public static let scales: ClosedRange<Double> = 32.0 / 83.4 ... 1.1

    /// A server's list, down to what the app would have let its owner set.
    static func valid(_ gifts: [AstraCardGift]) -> [AstraCardGift] {
        var refs = Set<String>()
        var hasColor = false
        return Array(gifts.filter { gift in
            return (0.0 ... 1.0).contains(gift.x) && (0.0 ... 1.0).contains(gift.y) && gift.angle.isFinite && gift.scale > 0.0 && gift.scale.isFinite && refs.insert(gift.ref).inserted
        }.prefix(AstraCardGift.limit)).map { gift in
            var gift = gift
            gift.scale = min(AstraCardGift.scales.upperBound, max(AstraCardGift.scales.lowerBound, gift.scale))
            gift.isColor = gift.isColor && !hasColor
            hasColor = hasColor || gift.isColor
            return gift
        }
    }

    /// 1.0.133 put a gift under the balance too large: a tall one touched the amount. One left there is moved clear of it.
    static func clearOfBalance(_ gift: AstraCardGift) -> AstraCardGift {
        guard gift.y == 0.64, gift.scale == 0.9 else {
            return gift
        }
        var gift = gift
        gift.y = AstraCardGift.rowY
        gift.scale = AstraCardGift.newScale
        return gift
    }

    /// The middle of the room between the balance and the name, and the size that fits there.
    public static let rowY = 0.67
    public static let newScale = 0.75
}

/// A gift on somebody's card with the gift itself.
public struct AstraPlacedGift: Equatable {
    public let place: AstraCardGift
    public let gift: StarGift.UniqueGift

    public init(place: AstraCardGift, gift: StarGift.UniqueGift) {
        self.place = place
        self.gift = gift
    }
}

/// What a person drew on their own profile, as other AstraGram users get it from the server. Always shown as visual.
public struct AstraSharedProfile: Codable, Equatable {
    public var wallet: Int64?
    public var isChecked: Bool
    public var usernames: [String]
    /// By `AstraVisualAward.rawValue`; nil when there are none.
    public var awards: [String: Int64]?
    public var tag: String?
    /// The sign in place of the check mark (`AstraCheckStyle.rawValue`); nil without one.
    public var checkStyle: String?
    /// The gifts on the wallet's card, only beside a wallet; nil from an app that does not tell (before 1.0.135).
    public var card: [AstraCardGift]?

    public init(wallet: Int64? = nil, isChecked: Bool = false, usernames: [String] = [], awards: [String: Int64] = [:], tag: String? = nil, checkStyle: String? = nil, card: [AstraCardGift]? = nil) {
        self.wallet = wallet
        self.isChecked = isChecked
        self.checkStyle = isChecked ? checkStyle : nil
        self.usernames = usernames
        self.awards = awards.isEmpty ? nil : awards
        self.tag = tag
        self.card = wallet != nil ? card : nil
    }

    public var isEmpty: Bool {
        return self.wallet == nil && !self.isChecked && self.usernames.isEmpty && self.awards == nil && self.tag == nil
    }
}

/// AstraGram: balances, a rating, a number, a check mark and usernames the user made up for their own profile. Only drawn:
/// nothing that spends, buys or signs in on Telegram reads them (AstraGram's visual gifts take their price from the Stars). The Stars and Gram balances and the number never go to other people or
/// AstraGram's server (a made-up balance or somebody else's number could deceive people): only a file the user sends to their
/// own Saved Messages for another device has them (`AstraDeviceTransfer`). The rating, the wallet, the check mark and the
/// usernames nobody has go to the streak bot's server, for other AstraGram users, whose apps call them visual in words and
/// draw the check mark in a colour Telegram does not use. Each is drawn with `mark` where the settings ask for it: by
/// default on other people's values, not on one's own. A tap on one always says what it is.
public enum AstraOwnProfile {
    /// The link behind a play balance's QR code. Only the username Telegram gave: a made-up one may be somebody else's.
    public static func profileLink(_ peer: EnginePeer) -> String? {
        guard let name = peer.addressName, !name.isEmpty else {
            return nil
        }
        return "https://t.me/\(name)"
    }

    /// Follows every made-up value on screen (a text character, not an emoji).
    public static let mark = "\u{270E}"

    /// Whether made-up values carry the mark: one's own and other people's have a setting each.
    public static func showsMark(isOwn: Bool) -> Bool {
        let settings = AstraGramSettings.current
        return isOwn ? settings.showOwnVisualMarks : settings.showOthersVisualMarks
    }

    /// What goes right after a made-up value: a space and the mark, or nothing.
    public static func markSuffix(isOwn: Bool) -> String {
        return AstraOwnProfile.showsMark(isOwn: isOwn) ? " \(AstraOwnProfile.mark)" : ""
    }

    /// The screens that show made-up values draw them again (the mark's settings, or what the Money screen lists, changed).
    static func redraw() {
        AstraOwnProfile.changesPipe.putNext(Void())
    }

    public static let maxStars: Int64 = 999_999_999_999
    public static let maxGrams: Int64 = 999_999_999
    public static let maxRating: Int32 = 999
    public static let maxPhoneLength = 32
    public static let maxUsernames = 5
    /// As long as Telegram's own member tags.
    public static let maxTagLength = 16

    private static let nanogramsPerGram: Int64 = 1_000_000_000

    /// The sum of two made-up Gram amounts (in nanograms), no more than one can be.
    public static func addingGrams(_ lhs: Int64, _ rhs: Int64) -> Int64 {
        let limit = AstraOwnProfile.maxGrams * AstraOwnProfile.nanogramsPerGram
        return min(limit, min(limit, lhs) + min(limit, rhs))
    }

    /// Those of `names` nobody has, after asking Telegram about each (`isFree`, in their order; nil: no clear answer,
    /// which leaves what was `known` before). Nil when there are none.
    public static func freeUsernames(names: [String], known: [String]?, isFree: [Bool?]) -> [String]? {
        let free = zip(names, isFree).filter { name, isFree in isFree ?? (known?.contains(name) == true) }.map { $0.0 }
        return free.isEmpty ? nil : free
    }

    private static let changesPipe = ValuePipe<Void>()

    /// Fires after the own values or the other people's ratings change.
    public static var changes: Signal<Void, NoError> {
        return AstraOwnProfile.changesPipe.signal()
    }

    /// Something else a profile is drawn with changed (`AstraPlus`).
    static func notifyChanged() {
        AstraOwnProfile.changesPipe.putNext(Void())
    }

    // MARK: The own values

    private static let cached = Atomic<[PeerId: AstraOwnProfileValues]>(value: [:])

    private static func valuesKey(_ accountPeerId: PeerId) -> String {
        return "astragram.ownProfile.\(accountPeerId.toInt64())"
    }

    public static func values(accountPeerId: PeerId) -> AstraOwnProfileValues {
        if let values = AstraOwnProfile.cached.with({ $0[accountPeerId] }) {
            return values
        }
        var values = AstraOwnProfileValues()
        if let data = UserDefaults.standard.data(forKey: AstraOwnProfile.valuesKey(accountPeerId)), let stored = try? JSONDecoder().decode(AstraOwnProfileValues.self, from: data) {
            values = stored
        }
        let _ = AstraOwnProfile.cached.modify { current in
            var current = current
            current[accountPeerId] = values
            return current
        }
        return values
    }

    /// Whether the account's real number stays off its own screens and links: the user put another in its place, or hid it.
    public static func hidesRealPhone(accountPeerId: PeerId) -> Bool {
        return AstraOwnProfile.hidesRealPhone(custom: AstraOwnProfile.values(accountPeerId: accountPeerId).phone, isHidden: AstraGramSettings.current.hideOwnPhone)
    }

    static func hidesRealPhone(custom: String?, isHidden: Bool) -> Bool {
        return custom != nil || isHidden
    }

    /// The number the account's own screens copy: the made-up one as typed, else the real one unless it is hidden.
    public static func phoneToCopy(real: String?, accountPeerId: PeerId, format: (String) -> String) -> String? {
        return AstraOwnProfile.phoneToCopy(real: real, custom: AstraOwnProfile.values(accountPeerId: accountPeerId).phone, isHidden: AstraGramSettings.current.hideOwnPhone, format: format)
    }

    static func phoneToCopy(real: String?, custom: String?, isHidden: Bool, format: (String) -> String) -> String? {
        if let custom {
            return custom
        }
        guard !isHidden, let real, !real.isEmpty else {
            return nil
        }
        return format(real)
    }

    public static func update(accountPeerId: PeerId, _ f: (inout AstraOwnProfileValues) -> Void) {
        let previous = AstraOwnProfile.values(accountPeerId: accountPeerId)
        var values = previous
        f(&values)
        if values.wallet == nil {
            values.isWalletPrivate = nil
        }
        if values == previous {
            return
        }
        AstraOwnProfile.prepareToSend(accountPeerId: accountPeerId)
        if values.isEmpty {
            UserDefaults.standard.removeObject(forKey: AstraOwnProfile.valuesKey(accountPeerId))
        } else if let data = try? JSONEncoder().encode(values) {
            UserDefaults.standard.set(data, forKey: AstraOwnProfile.valuesKey(accountPeerId))
        }
        let _ = AstraOwnProfile.cached.modify { current in
            var current = current
            current[accountPeerId] = values
            return current
        }
        AstraOwnProfile.changesPipe.putNext(Void())
    }

    /// What Telegram's rating card needs around a made-up level: points inside that level. Telegram does not publish the
    /// points each level takes, so these are only a picture. `progress` is the user's own ("62711 of 90000").
    public static func starRating(level: Int32, progress: (points: Int64, next: Int64)? = nil) -> TelegramStarRating {
        if let progress {
            return TelegramStarRating(level: level, currentLevelStars: 0, stars: progress.points, nextLevelStars: progress.next)
        }
        func points(_ level: Int64) -> Int64 {
            return 500 * level * (level - 1)
        }
        let current = points(Int64(level))
        let next = points(Int64(level) + 1)
        return TelegramStarRating(level: level, currentLevelStars: current, stars: current + (next - current) * 2 / 5, nextLevelStars: next)
    }

    /// The user's own progress of the made-up rating; nil without one.
    public static func ratingProgress(accountPeerId: PeerId) -> (points: Int64, next: Int64)? {
        let values = AstraOwnProfile.values(accountPeerId: accountPeerId)
        guard values.rating != nil, let points = values.ratingPoints, let next = values.ratingNext, points >= 0, next > points else {
            return nil
        }
        return (points, next)
    }

    /// The channel the user put on the own profile; nil without one.
    public static func channelId(accountPeerId: PeerId) -> PeerId? {
        return AstraOwnProfile.values(accountPeerId: accountPeerId).channelId.map { PeerId($0) }
    }

    /// A made-up price as it is shown: always with AstraGram's name, so nobody can pass it for a real offer.
    public static func priceText(_ nanotons: Int64, groupingSeparator: String, decimalSeparator: String) -> String {
        return "\(AstraOwnProfile.groupedGramsText(nanotons, groupingSeparator: groupingSeparator, decimalSeparator: decimalSeparator)) TON · AstraGram"
    }

    // MARK: The own values on the server

    private static func ratingValue(_ rating: Int32?) -> String {
        return rating.map { "\($0)" } ?? ""
    }

    private static func profileValue(_ profile: AstraSharedProfile) -> String {
        guard !profile.isEmpty else {
            return ""
        }
        let encoder = JSONEncoder()
        encoder.outputFormatting = .sortedKeys
        return (try? encoder.encode(profile)).map { String(decoding: $0, as: UTF8.self) } ?? ""
    }

    private static func sharedProfile(accountPeerId: PeerId) -> AstraSharedProfile {
        var profile = AstraOwnProfile.values(accountPeerId: accountPeerId).shared
        // Nobody touched the card on this device: the server keeps the one from another.
        if profile.wallet != nil, UserDefaults.standard.object(forKey: AstraOwnProfile.cardGiftsKey(accountPeerId)) != nil, !UserDefaults.standard.bool(forKey: AstraOwnProfile.cardRestoredKey(accountPeerId)) {
            profile.card = AstraOwnProfile.cardGifts(accountPeerId: accountPeerId)
        }
        return profile
    }

    /// Versions up to 1.0.137 set these while the server could hold a value of this device.
    private static func wasSent(_ kind: AstraSentValues.Kind, accountPeerId: PeerId) -> Bool {
        return UserDefaults.standard.bool(forKey: "astragram.ownProfile.\(kind.rawValue)Sent.\(accountPeerId.toInt64())")
    }

    /// Called before every change of what others see.
    private static func prepareToSend(accountPeerId: PeerId) {
        // Taken off on the earlier version, and the server had not heard of it.
        for (kind, isEmpty) in [(AstraSentValues.Kind.rating, AstraOwnProfile.values(accountPeerId: accountPeerId).rating == nil), (AstraSentValues.Kind.profile, AstraOwnProfile.sharedProfile(accountPeerId: accountPeerId).isEmpty)] {
            if isEmpty && AstraOwnProfile.wasSent(kind, accountPeerId: accountPeerId) {
                AstraSentValues.prepareUnknown(kind, accountPeerId: accountPeerId)
            }
        }
        AstraSentValues.prepare(.rating, value: AstraOwnProfile.ratingValue(AstraOwnProfile.values(accountPeerId: accountPeerId).rating), accountPeerId: accountPeerId)
        AstraSentValues.prepare(.profile, value: AstraOwnProfile.profileValue(AstraOwnProfile.sharedProfile(accountPeerId: accountPeerId)), accountPeerId: accountPeerId)
    }

    /// What the server should be told; nil: nothing (the rating was not changed on this device since the server took it);
    /// `.some(nil)`: the rating was taken off.
    public static func ratingToSend(accountPeerId: PeerId) -> Int32?? {
        AstraOwnProfile.prepareToSend(accountPeerId: accountPeerId)
        let rating = AstraOwnProfile.values(accountPeerId: accountPeerId).rating
        guard AstraSentValues.isChanged(.rating, value: AstraOwnProfile.ratingValue(rating), accountPeerId: accountPeerId) else {
            return nil
        }
        return .some(rating)
    }

    public static func noteRatingSent(_ rating: Int32?, accountPeerId: PeerId) {
        AstraSentValues.noteTaken(.rating, value: AstraOwnProfile.ratingValue(rating), accountPeerId: accountPeerId)
    }

    /// The rest others see, as `ratingToSend`; an empty one: it was taken off.
    public static func profileToSend(accountPeerId: PeerId) -> AstraSharedProfile? {
        AstraOwnProfile.prepareToSend(accountPeerId: accountPeerId)
        let profile = AstraOwnProfile.sharedProfile(accountPeerId: accountPeerId)
        return AstraSentValues.isChanged(.profile, value: AstraOwnProfile.profileValue(profile), accountPeerId: accountPeerId) ? profile : nil
    }

    public static func noteProfileSent(_ profile: AstraSharedProfile, accountPeerId: PeerId) {
        AstraSentValues.noteTaken(.profile, value: AstraOwnProfile.profileValue(profile), accountPeerId: accountPeerId)
    }

    /// The server's answer to the account's own connection: whether the rating and the profile set here are to be sent after
    /// all (`AstraSentValues.isLost`).
    public static func noteAnswer(hasRating: Bool, hasProfile: Bool, accountPeerId: PeerId) -> (rating: Bool, profile: Bool) {
        return (
            AstraSentValues.isLost(.rating, value: AstraOwnProfile.ratingValue(AstraOwnProfile.values(accountPeerId: accountPeerId).rating), isOnServer: hasRating, accountPeerId: accountPeerId),
            AstraSentValues.isLost(.profile, value: AstraOwnProfile.profileValue(AstraOwnProfile.sharedProfile(accountPeerId: accountPeerId)), isOnServer: hasProfile, accountPeerId: accountPeerId)
        )
    }

    private static func restoredKey(_ accountPeerId: PeerId) -> String {
        return "astragram.ownProfile.restored.\(accountPeerId.toInt64())"
    }

    /// Whether this device has heard from the server what the account's other devices set. Until then nothing of the own
    /// values is sent: it would take the place of theirs.
    public static func isRestored(accountPeerId: PeerId) -> Bool {
        return UserDefaults.standard.bool(forKey: AstraOwnProfile.restoredKey(accountPeerId))
    }

    static func noteRestored(accountPeerId: PeerId) {
        UserDefaults.standard.set(true, forKey: AstraOwnProfile.restoredKey(accountPeerId))
    }

    /// The server's first answer on this device (a new or reinstalled app): what the account set on another device is taken
    /// over where nothing is set here. What this device shared before stays its own. True when the balance came from there.
    public static func restore(rating: Int32?, profile: AstraSharedProfile?, accountPeerId: PeerId) -> Bool {
        guard !AstraOwnProfile.isRestored(accountPeerId: accountPeerId) else {
            return false
        }
        AstraOwnProfile.noteRestored(accountPeerId: accountPeerId)
        let previous = AstraOwnProfile.values(accountPeerId: accountPeerId)
        if let rating, AstraOwnProfile.isValid(rating: rating), previous.rating == nil, !AstraOwnProfile.wasSent(.rating, accountPeerId: accountPeerId) {
            AstraOwnProfile.update(accountPeerId: accountPeerId, { $0.rating = rating })
            AstraOwnProfile.noteRatingSent(rating, accountPeerId: accountPeerId)
        }
        guard let profile = AstraOwnProfile.valid(profile), !AstraOwnProfile.wasSent(.profile, accountPeerId: accountPeerId) else {
            return false
        }
        let wasEmpty = AstraOwnProfile.sharedProfile(accountPeerId: accountPeerId).isEmpty
        if let card = profile.card, !card.isEmpty, UserDefaults.standard.object(forKey: AstraOwnProfile.cardGiftsKey(accountPeerId)) == nil, let data = try? JSONEncoder().encode(card) {
            UserDefaults.standard.set(true, forKey: AstraOwnProfile.cardRestoredKey(accountPeerId))
            UserDefaults.standard.set(data, forKey: AstraOwnProfile.cardGiftsKey(accountPeerId))
        }
        AstraOwnProfile.update(accountPeerId: accountPeerId, { values in
            if values.wallet == nil {
                values.wallet = profile.wallet
            }
            if values.isChecked == nil && profile.isChecked {
                values.isChecked = true
                values.checkStyle = profile.checkStyle
            }
            if values.usernames == nil && !profile.usernames.isEmpty {
                values.usernames = profile.usernames
                values.freeUsernames = profile.usernames
            }
            if values.tag == nil {
                values.tag = profile.tag
            }
            if let awards = profile.awards {
                values.awards = awards.merging(values.awards ?? [:], uniquingKeysWith: { _, own in own })
            }
        })
        if wasEmpty {
            // The server has it already.
            AstraOwnProfile.noteProfileSent(AstraOwnProfile.sharedProfile(accountPeerId: accountPeerId), accountPeerId: accountPeerId)
        }
        return previous.wallet == nil && profile.wallet != nil
    }

    private static func cardGiftsKey(_ accountPeerId: PeerId) -> String {
        return "astragram.moneyCardGifts.\(accountPeerId.toInt64())"
    }

    /// Set while the card is as it came from the server, not moved here: it is not sent back.
    private static func cardRestoredKey(_ accountPeerId: PeerId) -> String {
        return "astragram.moneyCardGifts.restored.\(accountPeerId.toInt64())"
    }

    /// The card for a transfer file; nil when nothing was ever put on it here.
    static func cardGiftsToTransfer(accountPeerId: PeerId) -> [AstraCardGift]? {
        return UserDefaults.standard.object(forKey: AstraOwnProfile.cardGiftsKey(accountPeerId)) == nil ? nil : AstraOwnProfile.cardGifts(accountPeerId: accountPeerId)
    }

    /// The gifts the user put on the own balance's card.
    public static func cardGifts(accountPeerId: PeerId) -> [AstraCardGift] {
        guard let data = UserDefaults.standard.data(forKey: AstraOwnProfile.cardGiftsKey(accountPeerId)), let gifts = try? JSONDecoder().decode([AstraCardGift].self, from: data) else {
            return []
        }
        return gifts.map(AstraCardGift.clearOfBalance)
    }

    public static func setCardGifts(_ gifts: [AstraCardGift], accountPeerId: PeerId) {
        AstraOwnProfile.prepareToSend(accountPeerId: accountPeerId)
        if let data = try? JSONEncoder().encode(gifts) {
            UserDefaults.standard.removeObject(forKey: AstraOwnProfile.cardRestoredKey(accountPeerId))
            UserDefaults.standard.set(data, forKey: AstraOwnProfile.cardGiftsKey(accountPeerId))
        }
    }

    private static let othersProfilesKey = "astragram.customProfiles"

    /// By account, then by the other person's Telegram ID, as `others`.
    private static let othersProfiles = Atomic<[String: [String: AstraSharedProfile]]>(value: AstraOwnProfile.loadOthersProfiles())

    private static func loadOthersProfiles() -> [String: [String: AstraSharedProfile]] {
        guard let data = UserDefaults.standard.data(forKey: AstraOwnProfile.othersProfilesKey), let stored = try? JSONDecoder().decode([String: [String: AstraSharedProfile]].self, from: data) else {
            return [:]
        }
        return stored
    }

    private static func updateOthersProfiles(accountPeerId: PeerId, _ f: ([String: AstraSharedProfile]) -> [String: AstraSharedProfile]) {
        let key = "\(accountPeerId.toInt64())"
        var changed = false
        let updated = AstraOwnProfile.othersProfiles.modify { current in
            let previous = current[key] ?? [:]
            let profiles = f(previous)
            changed = profiles != previous
            var current = current
            current[key] = profiles.isEmpty ? nil : profiles
            return current
        }
        if !changed {
            return
        }
        if let data = try? JSONEncoder().encode(updated) {
            UserDefaults.standard.set(data, forKey: AstraOwnProfile.othersProfilesKey)
        }
        AstraOwnProfile.changesPipe.putNext(Void())
    }

    /// A server's answer, down to what this app would have let its owner set; nil when nothing is left.
    private static func valid(_ profile: AstraSharedProfile?) -> AstraSharedProfile? {
        guard var profile else {
            return nil
        }
        if let wallet = profile.wallet, wallet <= 0 || wallet / AstraOwnProfile.nanogramsPerGram > AstraOwnProfile.maxGrams {
            profile.wallet = nil
        }
        profile.usernames = Array(profile.usernames.filter { AstraOwnProfile.isUsername($0) }.prefix(AstraOwnProfile.maxUsernames))
        let awards = (profile.awards ?? [:]).filter { key, value in
            guard let award = AstraVisualAward(rawValue: key), award.isShared else {
                return false
            }
            return value >= 1 && value <= award.maxValue
        }
        profile.awards = awards.isEmpty ? nil : awards
        profile.tag = profile.tag.flatMap { AstraOwnProfile.parseTag($0) }
        profile.checkStyle = profile.isChecked ? profile.checkStyle.flatMap { AstraCheckStyle(rawValue: $0)?.rawValue } : nil
        profile.card = profile.wallet != nil ? profile.card.map(AstraCardGift.valid) : nil
        return profile.isEmpty ? nil : profile
    }

    /// Everybody `accountPeerId` asked the server about: who is not in `profiles` drew nothing. `keeping`: the people the
    /// server did not answer about.
    public static func setOthersProfiles(_ profiles: [Int64: AstraSharedProfile], keeping: Set<Int64> = [], accountPeerId: PeerId) {
        AstraOwnProfile.updateOthersProfiles(accountPeerId: accountPeerId, { current in
            var result: [String: AstraSharedProfile] = current.filter { keeping.contains(Int64($0.key) ?? 0) }
            for (user, profile) in profiles {
                result["\(user)"] = AstraOwnProfile.valid(profile)
            }
            return result
        })
    }

    /// The answer about one person only.
    public static func setOthersProfile(_ profile: AstraSharedProfile?, userId: Int64, accountPeerId: PeerId) {
        AstraOwnProfile.updateOthersProfiles(accountPeerId: accountPeerId, { current in
            var current = current
            current["\(userId)"] = AstraOwnProfile.valid(profile)
            return current
        })
    }

    /// What `peerId` drew on their profile, as `accountPeerId` sees it: all of one's own, and of somebody else's what the
    /// server gave.
    public static func drawn(peerId: PeerId, accountPeerId: PeerId) -> AstraSharedProfile {
        if peerId == accountPeerId {
            let values = AstraOwnProfile.values(accountPeerId: accountPeerId)
            return AstraSharedProfile(wallet: values.wallet, isChecked: values.isChecked == true, usernames: values.usernames ?? [], awards: values.awards ?? [:], tag: values.tag, checkStyle: values.checkStyle)
        }
        guard peerId.namespace == Namespaces.Peer.CloudUser else {
            return AstraSharedProfile()
        }
        return AstraOwnProfile.othersProfiles.with { $0["\(accountPeerId.toInt64())"]?["\(peerId.id._internalGetInt64Value())"] } ?? AstraSharedProfile()
    }

    // MARK: Other people's ratings

    private static let othersKey = "astragram.customRatings"

    /// By account, then by the other person's Telegram ID: each account asks only about the people in its own chats.
    private static let others = Atomic<[String: [String: Int32]]>(value: AstraOwnProfile.loadOthers())

    private static func loadOthers() -> [String: [String: Int32]] {
        guard let data = UserDefaults.standard.data(forKey: AstraOwnProfile.othersKey), let stored = try? JSONDecoder().decode([String: [String: Int32]].self, from: data) else {
            return [:]
        }
        return stored
    }

    private static func updateOthers(accountPeerId: PeerId, _ f: ([String: Int32]) -> [String: Int32]) {
        let key = "\(accountPeerId.toInt64())"
        var changed = false
        let updated = AstraOwnProfile.others.modify { current in
            let previous = current[key] ?? [:]
            let ratings = f(previous)
            changed = ratings != previous
            var current = current
            current[key] = ratings.isEmpty ? nil : ratings
            return current
        }
        if !changed {
            return
        }
        if let data = try? JSONEncoder().encode(updated) {
            UserDefaults.standard.set(data, forKey: AstraOwnProfile.othersKey)
        }
        AstraOwnProfile.changesPipe.putNext(Void())
    }

    private static func isValid(rating: Int32) -> Bool {
        return rating >= 1 && rating <= AstraOwnProfile.maxRating
    }

    /// Everybody `accountPeerId` asked the server about (by Telegram ID): who is not in `ratings` has none.
    public static func setOthersRatings(_ ratings: [Int64: Int32], keeping: Set<Int64> = [], accountPeerId: PeerId) {
        AstraOwnProfile.updateOthers(accountPeerId: accountPeerId, { current in
            var result: [String: Int32] = current.filter { keeping.contains(Int64($0.key) ?? 0) }
            for (user, rating) in ratings where AstraOwnProfile.isValid(rating: rating) {
                result["\(user)"] = rating
            }
            return result
        })
    }

    /// The answer about one person only.
    public static func setOthersRating(_ rating: Int32?, userId: Int64, accountPeerId: PeerId) {
        AstraOwnProfile.updateOthers(accountPeerId: accountPeerId, { current in
            var current = current
            current["\(userId)"] = rating.flatMap { AstraOwnProfile.isValid(rating: $0) ? $0 : nil }
            return current
        })
    }

    /// The made-up rating to show on `peerId`'s profile, in place of Telegram's; nil: there is none.
    public static func rating(peerId: PeerId, accountPeerId: PeerId) -> Int32? {
        if peerId == accountPeerId {
            return AstraOwnProfile.values(accountPeerId: accountPeerId).rating
        }
        guard peerId.namespace == Namespaces.Peer.CloudUser else {
            return nil
        }
        return AstraOwnProfile.others.with { $0["\(accountPeerId.toInt64())"]?["\(peerId.id._internalGetInt64Value())"] }
    }

    // MARK: What the user types

    private static func compact(_ text: String) -> String {
        return String(text.filter { !$0.isWhitespace })
    }

    private static func digits(_ text: String) -> Int64? {
        guard !text.isEmpty, text.allSatisfy({ $0.isASCII && $0.isNumber }) else {
            return nil
        }
        return Int64(text)
    }

    /// A whole number of Stars; nil when `text` is not one or is too large.
    public static func parseStars(_ text: String) -> Int64? {
        guard let value = AstraOwnProfile.digits(AstraOwnProfile.compact(text)), value <= AstraOwnProfile.maxStars else {
            return nil
        }
        return value
    }

    /// Grams, with a dot or a comma before the fraction, as nanograms.
    public static func parseGrams(_ text: String) -> Int64? {
        let parts = AstraOwnProfile.compact(text).replacingOccurrences(of: ",", with: ".").components(separatedBy: ".")
        guard parts.count <= 2, let whole = AstraOwnProfile.digits(parts[0]), whole <= AstraOwnProfile.maxGrams else {
            return nil
        }
        var fraction: Int64 = 0
        if parts.count == 2 {
            guard parts[1].count <= 9, let value = AstraOwnProfile.digits(parts[1].padding(toLength: 9, withPad: "0", startingAt: 0)), !parts[1].isEmpty else {
                return nil
            }
            fraction = value
        }
        return whole * AstraOwnProfile.nanogramsPerGram + fraction
    }

    /// `input`, what a keypad has typed so far ("." before the fraction), with one more key: a digit or any separator. A
    /// key that would make it something `parseGrams` cannot read changes nothing.
    public static func gramsInput(_ input: String, adding key: String) -> String {
        guard AstraOwnProfile.digits(key) != nil else {
            return input.contains(".") ? input : (input.isEmpty ? "0" : input) + "."
        }
        let updated = input == "0" ? key : input + key
        return AstraOwnProfile.parseGrams(updated) == nil ? input : updated
    }

    /// The sum of what `gramsInput` has typed so far; an unfinished "5." is 5.
    public static func typedGrams(_ input: String) -> Int64 {
        return AstraOwnProfile.parseGrams(input.hasSuffix(".") ? String(input.dropLast()) : input) ?? 0
    }

    /// The same as it is shown while typed: "8 555,50", and 0 for nothing.
    public static func gramsInputText(_ input: String, groupingSeparator: String, decimalSeparator: String) -> String {
        let parts = input.components(separatedBy: ".")
        let whole = AstraOwnProfile.groupedGramsText((AstraOwnProfile.digits(parts[0]) ?? 0) * AstraOwnProfile.nanogramsPerGram, groupingSeparator: groupingSeparator, decimalSeparator: decimalSeparator)
        return parts.count == 2 ? whole + decimalSeparator + parts[1] : whole
    }

    /// `nanograms` as `parseGrams` reads it back.
    public static func gramsText(_ nanograms: Int64, decimalSeparator: String = ".") -> String {
        let whole = nanograms / AstraOwnProfile.nanogramsPerGram
        var fraction = String(format: "%09lld", nanograms % AstraOwnProfile.nanogramsPerGram)
        while fraction.hasSuffix("0") {
            fraction.removeLast()
        }
        return fraction.isEmpty ? "\(whole)" : "\(whole)\(decimalSeparator)\(fraction)"
    }

    /// The same with the whole part in groups of three: "8 555.5".
    public static func groupedGramsText(_ nanograms: Int64, groupingSeparator: String, decimalSeparator: String) -> String {
        let text = AstraOwnProfile.gramsText(nanograms)
        let parts = text.components(separatedBy: ".")
        var whole = ""
        for (index, digit) in parts[0].enumerated() {
            if index > 0 && (parts[0].count - index) % 3 == 0 {
                whole += groupingSeparator
            }
            whole.append(digit)
        }
        return parts.count == 2 ? "\(whole)\(decimalSeparator)\(parts[1])" : whole
    }

    /// Points of a rating and those the next level takes, as "62711/90000"; nil when they do not fit each other.
    public static func parseProgress(_ text: String) -> (points: Int64, next: Int64)? {
        let parts = text.replacingOccurrences(of: "\\", with: "/").components(separatedBy: "/")
        guard parts.count == 2, let points = AstraOwnProfile.parseStars(parts[0]), let next = AstraOwnProfile.parseStars(parts[1]), next > points else {
            return nil
        }
        return (points, next)
    }

    /// A channel's username from "@name", "name" or a t.me link.
    public static func parseChannel(_ text: String) -> String? {
        var name = text.trimmingCharacters(in: .whitespacesAndNewlines)
        for prefix in ["https://", "http://"] where name.lowercased().hasPrefix(prefix) {
            name = String(name.dropFirst(prefix.count))
        }
        for prefix in ["t.me/", "telegram.me/"] where name.lowercased().hasPrefix(prefix) {
            name = String(name.dropFirst(prefix.count))
        }
        if name.hasPrefix("@") {
            name = String(name.dropFirst())
        }
        name = name.components(separatedBy: CharacterSet(charactersIn: "/?")).first ?? ""
        return AstraOwnProfile.isUsername(name) ? name : nil
    }

    /// The number a user picks for an upgraded AstraGram gift: "777" or "#777".
    public static let maxGiftNumber: Int32 = 1_000_000

    public static func parseGiftNumber(_ text: String) -> Int32? {
        let compact = AstraOwnProfile.compact(text)
        guard let value = AstraOwnProfile.digits(compact.hasPrefix("#") ? String(compact.dropFirst()) : compact), value >= 1, value <= Int64(AstraOwnProfile.maxGiftNumber) else {
            return nil
        }
        return Int32(value)
    }

    /// What a picked number costs in AstraGram Stars: the shorter, the more.
    public static func giftNumberPrice(_ number: Int32) -> Int64 {
        switch number {
        case ..<10:
            return 10_000
        case ..<100:
            return 5_000
        case ..<1000:
            return 2_500
        default:
            return 500
        }
    }

    /// Telegram's rule for a username, collectible ones (from 4 characters) included.
    static func isUsername(_ name: String) -> Bool {
        guard name.count >= 4, name.count <= 32, let first = name.first, first.isASCII, first.isLetter else {
            return false
        }
        return name.allSatisfy { $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "_") }
    }

    /// Usernames separated by spaces or commas, with or without "@"; nil when one is not a username or there are more than
    /// `maxUsernames`.
    public static func parseUsernames(_ text: String) -> [String]? {
        var result: [String] = []
        for part in text.components(separatedBy: CharacterSet.whitespacesAndNewlines.union(CharacterSet(charactersIn: ",;"))) where !part.isEmpty {
            let name = part.hasPrefix("@") ? String(part.dropFirst()) : part
            guard AstraOwnProfile.isUsername(name) else {
                return nil
            }
            if !result.contains(where: { $0.lowercased() == name.lowercased() }) {
                result.append(name)
            }
        }
        return result.isEmpty || result.count > AstraOwnProfile.maxUsernames ? nil : result
    }

    public static func parseRating(_ text: String) -> Int32? {
        guard let value = AstraOwnProfile.digits(AstraOwnProfile.compact(text)), value >= 1, value <= Int64(AstraOwnProfile.maxRating) else {
            return nil
        }
        return Int32(value)
    }

    /// A whole number `award` can show.
    public static func parseAward(_ text: String, _ award: AstraVisualAward) -> Int64? {
        guard let value = AstraOwnProfile.digits(AstraOwnProfile.compact(text)), value >= 1, value <= award.maxValue else {
            return nil
        }
        return value
    }

    /// A member tag: one line, cut to `maxTagLength`; nil when nothing is left.
    public static func parseTag(_ text: String) -> String? {
        let line = String(text.components(separatedBy: .newlines).joined(separator: " ").trimmingCharacters(in: .whitespaces).prefix(AstraOwnProfile.maxTagLength)).trimmingCharacters(in: .whitespaces)
        return line.isEmpty ? nil : line
    }

    /// Any text on one line, cut to `maxPhoneLength`; nil when nothing is left.
    public static func parsePhone(_ text: String) -> String? {
        let line = text.components(separatedBy: .newlines).joined(separator: " ").trimmingCharacters(in: .whitespaces)
        return line.isEmpty ? nil : String(line.prefix(AstraOwnProfile.maxPhoneLength))
    }
}
