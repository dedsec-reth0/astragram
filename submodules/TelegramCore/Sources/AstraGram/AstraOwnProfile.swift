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
        return AstraSharedProfile(wallet: self.wallet, isChecked: self.isChecked == true, usernames: names, awards: awards, tag: self.tag)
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

    public init(wallet: Int64? = nil, isChecked: Bool = false, usernames: [String] = [], awards: [String: Int64] = [:], tag: String? = nil) {
        self.wallet = wallet
        self.isChecked = isChecked
        self.usernames = usernames
        self.awards = awards.isEmpty ? nil : awards
        self.tag = tag
    }

    public var isEmpty: Bool {
        return self.wallet == nil && !self.isChecked && self.usernames.isEmpty && self.awards == nil && self.tag == nil
    }
}

/// AstraGram: balances, a rating, a number, a check mark and usernames the user made up for their own profile. Only drawn:
/// nothing that spends, buys or signs in on Telegram reads them (AstraGram's visual gifts take their price from the Stars). The Stars and Gram balances and the number never leave this device (a
/// made-up balance or somebody else's number could deceive people). The rating, the wallet, the check mark and the
/// usernames nobody has go to the streak bot's server, for other AstraGram users, whose apps call them visual in words and
/// draw the check mark in a colour Telegram does not use. Each is drawn with `mark` where the settings ask for it: by
/// default on other people's values, not on one's own. A tap on one always says what it is.
public enum AstraOwnProfile {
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

    /// The screens that show made-up values draw them again (the mark's settings changed).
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

    // MARK: The own values

    private static let cached = Atomic<[PeerId: AstraOwnProfileValues]>(value: [:])

    private static func valuesKey(_ accountPeerId: PeerId) -> String {
        return "astragram.ownProfile.\(accountPeerId.toInt64())"
    }

    /// Set while the server may hold a rating of this account that came from this device.
    private static func ratingSentKey(_ accountPeerId: PeerId) -> String {
        return "astragram.ownProfile.ratingSent.\(accountPeerId.toInt64())"
    }

    /// The same for the rest others see (`AstraSharedProfile`).
    private static func profileSentKey(_ accountPeerId: PeerId) -> String {
        return "astragram.ownProfile.profileSent.\(accountPeerId.toInt64())"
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

    public static func update(accountPeerId: PeerId, _ f: (inout AstraOwnProfileValues) -> Void) {
        let previous = AstraOwnProfile.values(accountPeerId: accountPeerId)
        var values = previous
        f(&values)
        if values == previous {
            return
        }
        if values.isEmpty {
            UserDefaults.standard.removeObject(forKey: AstraOwnProfile.valuesKey(accountPeerId))
        } else if let data = try? JSONEncoder().encode(values) {
            UserDefaults.standard.set(data, forKey: AstraOwnProfile.valuesKey(accountPeerId))
        }
        if values.rating != nil {
            UserDefaults.standard.set(true, forKey: AstraOwnProfile.ratingSentKey(accountPeerId))
        }
        if !values.shared.isEmpty {
            UserDefaults.standard.set(true, forKey: AstraOwnProfile.profileSentKey(accountPeerId))
        }
        let _ = AstraOwnProfile.cached.modify { current in
            var current = current
            current[accountPeerId] = values
            return current
        }
        AstraOwnProfile.changesPipe.putNext(Void())
    }

    /// What Telegram's rating card needs around a made-up level: points inside that level. Telegram does not publish the
    /// points each level takes, so these are only a picture.
    public static func starRating(level: Int32) -> TelegramStarRating {
        func points(_ level: Int64) -> Int64 {
            return 500 * level * (level - 1)
        }
        let current = points(Int64(level))
        let next = points(Int64(level) + 1)
        return TelegramStarRating(level: level, currentLevelStars: current, stars: current + (next - current) * 2 / 5, nextLevelStars: next)
    }

    // MARK: The rating on the server

    /// What the server should be told: nil: nothing (this device never set a rating, another one may have);
    /// `.some(nil)`: the rating was taken off.
    public static func ratingToSend(accountPeerId: PeerId) -> Int32?? {
        if let rating = AstraOwnProfile.values(accountPeerId: accountPeerId).rating {
            return .some(rating)
        }
        if UserDefaults.standard.bool(forKey: AstraOwnProfile.ratingSentKey(accountPeerId)) {
            return .some(nil)
        }
        return nil
    }

    /// The server took `rating`: one taken off is not sent again.
    public static func noteRatingSent(_ rating: Int32?, accountPeerId: PeerId) {
        if rating == nil && AstraOwnProfile.values(accountPeerId: accountPeerId).rating == nil {
            UserDefaults.standard.removeObject(forKey: AstraOwnProfile.ratingSentKey(accountPeerId))
        }
    }

    // MARK: The rest others see

    /// What the server should be told; nil: nothing (this device never drew anything others see); an empty one: it was
    /// taken off.
    public static func profileToSend(accountPeerId: PeerId) -> AstraSharedProfile? {
        let profile = AstraOwnProfile.values(accountPeerId: accountPeerId).shared
        if !profile.isEmpty || UserDefaults.standard.bool(forKey: AstraOwnProfile.profileSentKey(accountPeerId)) {
            return profile
        }
        return nil
    }

    /// The server took `profile`: one taken off is not sent again.
    public static func noteProfileSent(_ profile: AstraSharedProfile, accountPeerId: PeerId) {
        if profile.isEmpty && AstraOwnProfile.values(accountPeerId: accountPeerId).shared.isEmpty {
            UserDefaults.standard.removeObject(forKey: AstraOwnProfile.profileSentKey(accountPeerId))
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
        return profile.isEmpty ? nil : profile
    }

    /// Everybody `accountPeerId` asked the server about: who is not in `profiles` drew nothing.
    public static func setOthersProfiles(_ profiles: [Int64: AstraSharedProfile], accountPeerId: PeerId) {
        AstraOwnProfile.updateOthersProfiles(accountPeerId: accountPeerId, { _ in
            var result: [String: AstraSharedProfile] = [:]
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
            return AstraSharedProfile(wallet: values.wallet, isChecked: values.isChecked == true, usernames: values.usernames ?? [], awards: values.awards ?? [:], tag: values.tag)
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
    public static func setOthersRatings(_ ratings: [Int64: Int32], accountPeerId: PeerId) {
        AstraOwnProfile.updateOthers(accountPeerId: accountPeerId, { _ in
            var result: [String: Int32] = [:]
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

    /// `nanograms` as `parseGrams` reads it back.
    public static func gramsText(_ nanograms: Int64, decimalSeparator: String = ".") -> String {
        let whole = nanograms / AstraOwnProfile.nanogramsPerGram
        var fraction = String(format: "%09lld", nanograms % AstraOwnProfile.nanogramsPerGram)
        while fraction.hasSuffix("0") {
            fraction.removeLast()
        }
        return fraction.isEmpty ? "\(whole)" : "\(whole)\(decimalSeparator)\(fraction)"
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
