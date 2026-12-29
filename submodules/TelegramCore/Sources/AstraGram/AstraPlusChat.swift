import Foundation
import Postbox
import SwiftSignalKit

/// What AstraGram Plus does in its owner's chats, besides the profile.
public struct AstraPlusChat: Codable, Equatable {
    public static let maxWords = 3
    public static let maxWordLength = 24

    /// Whose chats the profile's photo or video stands behind the messages of.
    public enum Background: String, CaseIterable {
        /// The owner sees it, in their own chats.
        case own
        /// The people the owner talks to are offered it too.
        case shared
    }

    /// A word that bursts into an emoji when the owner writes it. The names are the server's.
    public struct Word: Codable, Equatable {
        public var w: String
        public var e: String

        /// Nil for what the server does not take.
        public init?(word: String, emoji: String) {
            let word = word.trimmingCharacters(in: .whitespacesAndNewlines)
            let isLetter: (Character?) -> Bool = { $0.map { $0.isLetter || $0.isNumber } ?? false }
            guard word.utf16.count >= 2, word.utf16.count <= AstraPlusChat.maxWordLength, isLetter(word.first), isLetter(word.last), word.allSatisfy({ isLetter($0) || " '’-".contains($0) }) else {
                return nil
            }
            guard emoji.count == 1, emoji.utf16.count <= 14, let first = emoji.unicodeScalars.first, first.properties.isEmoji, first.value > 0xFF else {
                return nil
            }
            self.w = word
            self.e = emoji
        }
    }

    public var background: String?
    public var words: [Word]?

    public init(background: Background? = nil, words: [Word] = []) {
        self.background = background?.rawValue
        self.words = words.isEmpty ? nil : words
    }

    /// The server's object.
    public init?(object: [String: Any]?) {
        guard let object else {
            return nil
        }
        self.background = object["background"] as? String
        let words = (object["words"] as? [[String: Any]] ?? []).compactMap { item -> Word? in
            guard let word = item["w"] as? String, let emoji = item["e"] as? String else {
                return nil
            }
            return Word(word: word, emoji: emoji)
        }
        self.words = words.isEmpty ? nil : Array(words.prefix(AstraPlusChat.maxWords))
        if self.isEmpty {
            return nil
        }
    }

    public var object: [String: Any] {
        var object: [String: Any] = [:]
        object["background"] = self.background
        object["words"] = self.words?.map { ["w": $0.w, "e": $0.e] }
        return object
    }

    public var isEmpty: Bool {
        return self.background == nil && self.words == nil
    }

    public var backgroundStyle: Background? {
        return self.background.flatMap(Background.init(rawValue:))
    }

    private static func words(of text: String) -> String {
        // Every run of anything that is not a letter or a number becomes one space, so words are compared whole.
        let simple = text.lowercased().replacingOccurrences(of: "ё", with: "е")
        return simple.split(whereSeparator: { !$0.isLetter && !$0.isNumber }).joined(separator: " ")
    }

    /// The emoji of the first of the words that `text` has.
    public func burst(in text: String) -> String? {
        guard let words = self.words, !text.isEmpty else {
            return nil
        }
        let text = " \(AstraPlusChat.words(of: String(text.prefix(1000)))) "
        return words.first(where: { word in
            let word = AstraPlusChat.words(of: word.w)
            return !word.isEmpty && text.contains(" \(word) ")
        })?.e
    }
}

/// Which photo or video stands behind a chat's messages: the account's own, or the one of the person the chat is with.
/// Somebody else's shows only after this device's user agreed to it.
public enum AstraPlusChatBackground {
    public struct Shown: Equatable {
        public var media: AstraPlusMedia
        /// It belongs to the person the chat is with: it comes before the chat's own wallpaper.
        public var isPeers: Bool
    }

    private struct Answer: Codable, Equatable {
        /// Nil: asked, but not answered.
        var isAllowed: Bool?
        var asked: Int
        /// The day of the last question.
        var day: Int
    }

    /// A question left without an answer comes back on another day, at most this many times in all.
    private static let maxQuestions = 3

    private static let cached = Atomic<[PeerId: [String: Answer]]>(value: [:])
    private static let changesPipe = ValuePipe<Void>()

    private static func key(_ accountPeerId: PeerId) -> String {
        return "astragram.plus.chatBackgrounds.\(accountPeerId.toInt64())"
    }

    private static func answers(_ accountPeerId: PeerId) -> [String: Answer] {
        if let answers = AstraPlusChatBackground.cached.with({ $0[accountPeerId] }) {
            return answers
        }
        let answers = UserDefaults.standard.data(forKey: AstraPlusChatBackground.key(accountPeerId)).flatMap { try? JSONDecoder().decode([String: Answer].self, from: $0) } ?? [:]
        let _ = AstraPlusChatBackground.cached.modify { current in
            var current = current
            current[accountPeerId] = answers
            return current
        }
        return answers
    }

    private static func update(_ peerId: PeerId, accountPeerId: PeerId, _ f: (inout Answer) -> Void) {
        var answers = AstraPlusChatBackground.answers(accountPeerId)
        var answer = answers["\(peerId.toInt64())"] ?? Answer(isAllowed: nil, asked: 0, day: 0)
        f(&answer)
        answers["\(peerId.toInt64())"] = answer
        let _ = AstraPlusChatBackground.cached.modify { current in
            var current = current
            current[accountPeerId] = answers
            return current
        }
        if let data = try? JSONEncoder().encode(answers) {
            UserDefaults.standard.set(data, forKey: AstraPlusChatBackground.key(accountPeerId))
        }
        AstraPlusChatBackground.changesPipe.putNext(Void())
    }

    /// The background this person offers to the people they talk to.
    public static func offered(by peerId: PeerId, accountPeerId: PeerId) -> AstraPlusMedia? {
        guard peerId != accountPeerId, AstraGramSettings.current.showPeersPlusInChats, let look = AstraPlus.look(peerId: peerId, accountPeerId: accountPeerId), look.chat?.backgroundStyle == .shared else {
            return nil
        }
        return look.media
    }

    public static func isAllowed(peerId: PeerId, accountPeerId: PeerId) -> Bool {
        return AstraPlusChatBackground.answers(accountPeerId)["\(peerId.toInt64())"]?.isAllowed == true
    }

    public static func setAllowed(_ value: Bool, peerId: PeerId, accountPeerId: PeerId) {
        AstraPlusChatBackground.update(peerId, accountPeerId: accountPeerId, { $0.isAllowed = value })
    }

    private static var today: Int {
        return Int(Date().timeIntervalSince1970 / 86400.0)
    }

    /// Whether to ask now, on opening the chat with this person, about their background.
    public static func shouldAsk(peerId: PeerId, accountPeerId: PeerId) -> Bool {
        guard AstraPlusChatBackground.offered(by: peerId, accountPeerId: accountPeerId) != nil else {
            return false
        }
        guard let answer = AstraPlusChatBackground.answers(accountPeerId)["\(peerId.toInt64())"] else {
            return true
        }
        return answer.isAllowed == nil && answer.asked < AstraPlusChatBackground.maxQuestions && answer.day != AstraPlusChatBackground.today
    }

    public static func setAsked(peerId: PeerId, accountPeerId: PeerId) {
        AstraPlusChatBackground.update(peerId, accountPeerId: accountPeerId, {
            $0.asked += 1
            $0.day = AstraPlusChatBackground.today
        })
    }

    private static func current(peerId: PeerId, accountPeerId: PeerId) -> Shown? {
        if let media = AstraPlusChatBackground.offered(by: peerId, accountPeerId: accountPeerId), AstraPlusChatBackground.isAllowed(peerId: peerId, accountPeerId: accountPeerId) {
            return Shown(media: media, isPeers: true)
        }
        guard let look = AstraPlus.look(peerId: accountPeerId, accountPeerId: accountPeerId), look.chat?.backgroundStyle != nil, let media = look.media else {
            return nil
        }
        return Shown(media: media, isPeers: false)
    }

    /// What stands behind the messages of the chat with `peerId`, now and after every change.
    public static func shown(peerId: PeerId?, accountPeerId: PeerId) -> Signal<Shown?, NoError> {
        guard let peerId else {
            return .single(nil)
        }
        let settings = AstraGramSettings.signal
        |> map { settings -> Bool in
            return settings.showPeersPlusInChats
        }
        |> distinctUntilChanged
        let start = Signal<Void, NoError>.single(Void())
        return combineLatest(settings, start |> then(AstraOwnProfile.changes), start |> then(AstraPlusChatBackground.changesPipe.signal()))
        |> map { _, _, _ -> Shown? in
            return AstraPlusChatBackground.current(peerId: peerId, accountPeerId: accountPeerId)
        }
        |> distinctUntilChanged
    }
}
