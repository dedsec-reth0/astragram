import Foundation
import Postbox
import SwiftSignalKit

/// AstraGram: a gift worn beside a name has no page on t.me, so its slug is empty. Where only a slug is passed on, this one
/// names the wearer; Telegram's never look so.
public enum AstraWornGiftSlug {
    private static let prefix = "astra-worn:"

    public static func make(peerId: PeerId) -> String {
        return "\(AstraWornGiftSlug.prefix)\(peerId.toInt64())"
    }

    public static func peerId(_ slug: String) -> PeerId? {
        guard slug.hasPrefix(AstraWornGiftSlug.prefix) else {
            return nil
        }
        return Int64(slug.dropFirst(AstraWornGiftSlug.prefix.count)).map { PeerId($0) }
    }
}

/// AstraGram: the chat message of a visual gift (AstraGram's gift shop). The giver's app sends a plain text message
/// with the gift's ID hidden in invisible characters; AstraGram draws such a message as Telegram's gift card, other
/// apps show the text.
public enum AstraGiftMessage {
    /// Around the gift ID; other characters than a streak restore's mark, so the two never mix.
    private static let mark: [Unicode.Scalar] = ["\u{2064}", "\u{2062}", "\u{2063}"]
    private static let digits: [Unicode.Scalar] = ["\u{200B}", "\u{200C}", "\u{2060}", "\u{2061}"]

    /// Telegram's gift catalog by ID, as the app last loaded it (AstraGramUI keeps it filled).
    private static let catalog = Atomic<[Int64: StarGift.Gift]>(value: [:])

    public static func setCatalog(_ gifts: [Int64: StarGift.Gift]) {
        let _ = AstraGiftMessage.catalog.swap(gifts)
    }

    public static func gift(id: Int64) -> StarGift.Gift? {
        return AstraGiftMessage.catalog.with { $0[id] }
    }

    /// The app's language, which may differ from the iPhone's (AstraGramUI keeps it set; the iPhone's until then).
    private static let isRussian = Atomic<Bool>(value: Locale.preferredLanguages.first?.astraUsesRussianTexts ?? true)

    public static func setIsRussian(_ isRussian: Bool) {
        let _ = AstraGiftMessage.isRussian.swap(isRussian)
    }

    /// The text of the card. The note always shows, after the giver's own words too: without it the card looks like a
    /// gift bought on Telegram. It stands in place of Telegram's "add it to your profile, make it collectible", as the
    /// gift is already on the profile and has nothing to convert.
    static func cardText(caption: String, isRussian: Bool) -> String {
        let note = isRussian ? "Подарок AstraGram: он уже в профиле, его видят пользователи AstraGram" : "An AstraGram gift: it is on the profile already, and AstraGram users see it"
        return caption.isEmpty ? note : "\(caption)\n\n\(note)"
    }

    /// The line above the card, in place of Telegram's, which names a price in real Stars.
    public static func serviceText(isRussian: Bool) -> String {
        return isRussian ? "Подарок AstraGram" : "AstraGram gift"
    }

    public static func text(giftId: Int64, title: String, isRussian: Bool) -> String {
        var scalars = String.UnicodeScalarView()
        scalars.append(contentsOf: AstraGiftMessage.mark)
        var value = UInt64(bitPattern: giftId)
        var encoded: [Unicode.Scalar] = []
        repeat {
            encoded.insert(AstraGiftMessage.digits[Int(value % 4)], at: 0)
            value /= 4
        } while value > 0
        scalars.append(contentsOf: encoded)
        scalars.append(contentsOf: AstraGiftMessage.mark)
        let hidden = String(scalars)
        if isRussian {
            return "🎁 Дарю тебе «\(title)» в AstraGram\(hidden)\nПодарок виден в профиле в AstraGram"
        } else {
            return "🎁 A gift for you in AstraGram: \"\(title)\"\(hidden)\nThe gift shows on the profile in AstraGram"
        }
    }

    /// The gift ID a message text carries, if it is a visual gift message.
    public static func giftId(in text: String) -> Int64? {
        let scalars = Array(text.unicodeScalars)
        let mark = AstraGiftMessage.mark
        var index = 0
        while index + mark.count <= scalars.count {
            if Array(scalars[index ..< index + mark.count]) == mark {
                var position = index + mark.count
                var value: UInt64 = 0
                var count = 0
                while position < scalars.count, let digit = AstraGiftMessage.digits.firstIndex(of: scalars[position]) {
                    value = value &* 4 &+ UInt64(digit)
                    count += 1
                    position += 1
                    if count > 32 {
                        return nil
                    }
                }
                if count > 0 && position + mark.count <= scalars.count && Array(scalars[position ..< position + mark.count]) == mark {
                    return Int64(bitPattern: value)
                }
            }
            index += 1
        }
        return nil
    }

    private struct Confirmed {
        /// "giver:gift" of the gifts the server says were given to the account.
        var gifts = Set<String>()
        /// The messages the server was already asked about.
        var asked = Set<MessageId>()
        var isCheckMissed = false
    }

    /// By account: several on one device each have their own gifts.
    private static let confirmed = Atomic<[PeerId: Confirmed]>(value: [:])
    private static let confirmedPipe = ValuePipe<PeerId>()
    private static let checksPipe = ValuePipe<PeerId>()

    /// The accounts whose confirmed gifts changed: their gift messages are drawn again.
    public static var confirmedChanges: Signal<PeerId, NoError> {
        return AstraGiftMessage.confirmedPipe.signal()
    }

    /// The accounts that got a gift message the server has not confirmed yet (AstraGramUI asks it).
    public static var checks: Signal<PeerId, NoError> {
        return AstraGiftMessage.checksPipe.signal()
    }

    /// What the server says was given to `accountPeerId`, and by whom (AstraGramUI keeps it filled).
    public static func setConfirmed(_ gifts: [(from: Int64, gift: Int64)], accountPeerId: PeerId) {
        let keys = Set(gifts.filter { $0.from != 0 }.map { "\($0.from):\($0.gift)" })
        var isChanged = false
        let _ = AstraGiftMessage.confirmed.modify { all in
            var all = all
            isChanged = (all[accountPeerId]?.gifts ?? Set()) != keys
            all[accountPeerId, default: Confirmed()].gifts = keys
            return all
        }
        if isChanged {
            AstraGiftMessage.confirmedPipe.putNext(accountPeerId)
        }
    }

    /// Whether a message asked for a check since the last call.
    public static func takeMissedCheck(accountPeerId: PeerId) -> Bool {
        var result = false
        let _ = AstraGiftMessage.confirmed.modify { all in
            var all = all
            result = all[accountPeerId]?.isCheckMissed ?? false
            all[accountPeerId]?.isCheckMissed = false
            return all
        }
        return result
    }

    /// Whether the server confirms that the author of an incoming message gave `gift` to this account. Asks for a check
    /// of a message seen for the first time.
    private static func isConfirmed(_ message: Message, gift: Int64, accountPeerId: PeerId) -> Bool {
        guard let author = message.author?.id, author.namespace == Namespaces.Peer.CloudUser else {
            return false
        }
        let key = "\(author.id._internalGetInt64Value()):\(gift)"
        var isConfirmed = false
        var needsCheck = false
        let _ = AstraGiftMessage.confirmed.modify { all in
            var all = all
            isConfirmed = all[accountPeerId]?.gifts.contains(key) ?? false
            if !isConfirmed {
                needsCheck = all[accountPeerId, default: Confirmed()].asked.insert(message.id).inserted
                if needsCheck {
                    all[accountPeerId]?.isCheckMissed = true
                }
            }
            return all
        }
        if needsCheck {
            AstraGiftMessage.checksPipe.putNext(accountPeerId)
        }
        return isConfirmed
    }

    /// The first call for a message asks the server for what was sent to the account (`checks`); the later ones do nothing.
    static func askOnce(_ id: MessageId, accountPeerId: PeerId) {
        var needsCheck = false
        let _ = AstraGiftMessage.confirmed.modify { all in
            var all = all
            needsCheck = all[accountPeerId, default: Confirmed()].asked.insert(id).inserted
            if needsCheck {
                all[accountPeerId]?.isCheckMissed = true
            }
            return all
        }
        if needsCheck {
            AstraGiftMessage.checksPipe.putNext(accountPeerId)
        }
    }

    /// The account's messages waiting for a confirmation are drawn again.
    static func noteConfirmed(accountPeerId: PeerId) {
        AstraGiftMessage.confirmedPipe.putNext(accountPeerId)
    }

    /// A visual gift message as a gift action (for drawing it as a gift card); nil for any other message.
    /// The text alone proves nothing, anyone can paste it: an incoming message is drawn so only when the server confirms
    /// that its author gave the gift. The author's own copy always is.
    /// A play Gram transfer is drawn here too (`AstraGramTransfer`), and a dice with a stake (`AstraDiceStake`).
    public static func displayed(_ message: Message, accountPeerId: PeerId) -> Message? {
        if let transfer = AstraGramTransfer.displayed(message, accountPeerId: accountPeerId) {
            return transfer
        }
        if let dice = AstraDiceStake.displayed(message, accountPeerId: accountPeerId) {
            return dice
        }
        guard message.media.isEmpty, !message.text.isEmpty, message.forwardInfo == nil, let id = AstraGiftMessage.giftId(in: message.text), let gift = AstraGiftMessage.gift(id: id) else {
            return nil
        }
        if message.effectivelyIncoming(accountPeerId), !AstraGiftMessage.isConfirmed(message, gift: id, accountPeerId: accountPeerId) {
            let _ = AstraGiftMessage.displayedIds.modify { $0.subtracting([message.id]) }
            return nil
        }
        let isRussian = AstraGiftMessage.isRussian.with { $0 }
        // The giver's own words: the sending app puts them after the fixed second line, as "\n\n" + caption. The
        // second line has a single line break, so the first blank line after the hidden mark starts the caption.
        var caption = ""
        if let markEnd = message.text.range(of: String(String.UnicodeScalarView(AstraGiftMessage.mark)), options: .backwards)?.upperBound, let separator = message.text.range(of: "\n\n", range: markEnd ..< message.text.endIndex) {
            caption = String(message.text[separator.upperBound...]).trimmingCharacters(in: .whitespacesAndNewlines)
        }
        let action = TelegramMediaAction(action: .starGift(
            gift: .generic(gift),
            convertStars: nil,
            text: AstraGiftMessage.cardText(caption: caption, isRussian: isRussian),
            entities: nil,
            nameHidden: false,
            savedToProfile: true,
            converted: false,
            upgraded: false,
            canUpgrade: false,
            upgradeStars: nil,
            isRefunded: false,
            isPrepaidUpgrade: false,
            upgradeMessageId: nil,
            peerId: nil,
            senderId: nil,
            savedId: nil,
            prepaidUpgradeHash: nil,
            giftMessageId: nil,
            upgradeSeparate: false,
            isAuctionAcquired: false,
            toPeerId: nil,
            number: nil
        ))
        let _ = AstraGiftMessage.displayedIds.modify { ids in
            var ids = ids
            ids.insert(message.id)
            return ids
        }
        return message.withUpdatedText("").withUpdatedMedia([action])
    }

    private static let displayedIds = Atomic<Set<MessageId>>(value: Set())

    /// Whether a message drawn as a gift card is a visual gift message (its tap opens AstraGram's gift screen).
    public static func isDisplayedGiftMessage(_ id: MessageId) -> Bool {
        return AstraGiftMessage.displayedIds.with { $0.contains(id) }
    }

    /// Whether a message is a visual gift message (drawn as a gift card) or a play Gram transfer.
    public static func isGiftMessage(_ message: Message) -> Bool {
        return message.media.isEmpty && (AstraGiftMessage.giftId(in: message.text) != nil || AstraGramTransfer.reference(in: message.text) != nil)
    }
}
