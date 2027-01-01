import Foundation
import Postbox
import SwiftSignalKit

/// One line of the Money screen's history.
public struct AstraGramOperation: Codable, Equatable {
    public enum Kind: String, Codable {
        case topUp
        case sent
        case received
    }

    public var kind: Kind
    /// In nanograms.
    public var amount: Int64
    public var date: Int32
    /// The other person's Telegram ID (nil for a top-up).
    public var user: Int64?
    /// A stake on a dice (`sent`) or what it brought (`topUp`). Apart from `kind`, whose new values versions up to 1.0.127
    /// could not read.
    public var isDice: Bool?
    /// The own income moved to the wallet (`topUp`).
    public var isWithdrawal: Bool?
    /// What the sender wrote with a transfer.
    public var comment: String?

    public init(kind: Kind, amount: Int64, date: Int32, user: Int64? = nil, isDice: Bool? = nil, isWithdrawal: Bool? = nil, comment: String? = nil) {
        self.isDice = isDice
        self.isWithdrawal = isWithdrawal
        self.comment = comment
        self.kind = kind
        self.amount = amount
        self.date = date
        self.user = user
    }
}

/// A transfer to the account, as the server keeps it.
public struct AstraIncomingGram: Codable, Equatable {
    public var id: Int64
    public var from: Int64
    /// In nanograms.
    public var amount: Int64
    public var date: Int32

    public init(id: Int64, from: Int64, amount: Int64, date: Int32) {
        self.id = id
        self.from = from
        self.amount = amount
        self.date = date
    }
}

/// A transfer taken off the balance whose answer has not come yet.
public struct AstraPendingGram: Codable, Equatable {
    /// The app's own ID of it: the server makes one transfer for it, however often it is asked.
    public var key: String
    public var to: Int64
    /// In nanograms.
    public var amount: Int64
    public var comment: String?
    public var date: Int32

    public init(key: String, to: Int64, amount: Int64, comment: String?, date: Int32) {
        self.key = key
        self.to = to
        self.amount = amount
        self.comment = comment
        self.date = date
    }
}

/// AstraGram: play Gram one user sends another from the Money screen. No money: only the balance each of them set for
/// their own profile (`AstraOwnProfileValues.wallet`) changes. The sender's app sends a plain text message that says so,
/// with the transfer's ID and amount in invisible characters; AstraGram draws it as Telegram's transfer card with
/// AstraGram's name where a real one has the wallet's address.
public enum AstraGramTransfer {
    /// What a drawn transfer has as its address. No real wallet address is this, so it also tells such a card from
    /// Telegram's: the card, its tap and its menu look at it.
    public static let address = "AstraGram"

    /// The line above the card, in place of Telegram's.
    public static func serviceText(amount: String, isIncoming: Bool, peerName: String, isRussian: Bool) -> String {
        if isRussian {
            return isIncoming ? "\(peerName): вам \(amount) в AstraGram. Это игровые Gram" : "\(peerName): вы отправили \(amount) в AstraGram"
        } else {
            return isIncoming ? "\(peerName) sent you \(amount) in AstraGram. This is play Gram" : "You sent \(peerName) \(amount) in AstraGram"
        }
    }

    /// Around the numbers; other characters than those of a gift, a streak restore and the badge, so they never mix.
    private static let mark: [Unicode.Scalar] = ["\u{2063}", "\u{2062}", "\u{2064}"]
    private static let digits: [Unicode.Scalar] = ["\u{200B}", "\u{200C}", "\u{2060}", "\u{2061}"]

    static let maxAmount: Int64 = AstraOwnProfile.maxGrams * 1_000_000_000 + 999_999_999

    private static func hidden(_ value: Int64) -> [Unicode.Scalar] {
        var value = UInt64(bitPattern: value)
        var encoded: [Unicode.Scalar] = []
        repeat {
            encoded.insert(AstraGramTransfer.digits[Int(value % 4)], at: 0)
            value /= 4
        } while value > 0
        return encoded
    }

    /// As long as a comment gets.
    public static let maxCommentLength = 120

    /// A typed comment on one line, without the characters that carry the transfer; nil when nothing is left.
    public static func comment(_ text: String) -> String? {
        let hidden = AstraGramTransfer.mark + AstraGramTransfer.digits
        var scalars = String.UnicodeScalarView()
        scalars.append(contentsOf: text.unicodeScalars.filter { !hidden.contains($0) })
        let words = String(scalars).components(separatedBy: .whitespacesAndNewlines).filter { !$0.isEmpty }
        let comment = String(words.joined(separator: " ").prefix(AstraGramTransfer.maxCommentLength)).trimmingCharacters(in: .whitespaces)
        return comment.isEmpty ? nil : comment
    }

    /// The comment a transfer's message carries: what follows the last mark, when that is not the one after the amount.
    /// By scalars, as `reference`: a search by characters misses a mark beside some digits in a text that came from
    /// Objective-C, as a stored message's does.
    static func commentText(in text: String) -> String? {
        let mark = AstraGramTransfer.mark
        let scalars = Array(text.unicodeScalars)
        var ends: [Int] = []
        var index = 0
        while index + mark.count <= scalars.count {
            if Array(scalars[index ..< index + mark.count]) == mark {
                index += mark.count
                ends.append(index)
            } else {
                index += 1
            }
        }
        guard ends.count == 4 else {
            return nil
        }
        var comment = String.UnicodeScalarView()
        comment.append(contentsOf: scalars[ends[3]...])
        return AstraGramTransfer.comment(String(comment))
    }

    /// The message's text, which other apps show: it says itself that this is no money. A comment stands under that, after
    /// a mark of its own.
    public static func text(id: Int64, amount: Int64, comment: String?, isRussian: Bool) -> String {
        let text = AstraGramTransfer.text(id: id, amount: amount, isRussian: isRussian)
        guard let comment = comment.flatMap({ AstraGramTransfer.comment($0) }) else {
            return text
        }
        return text + String(String.UnicodeScalarView(AstraGramTransfer.mark)) + "\n\n" + comment
    }

    /// The same without a comment.
    static func text(id: Int64, amount: Int64, isRussian: Bool) -> String {
        var scalars = String.UnicodeScalarView()
        scalars.append(contentsOf: AstraGramTransfer.mark)
        scalars.append(contentsOf: AstraGramTransfer.hidden(id))
        scalars.append(contentsOf: AstraGramTransfer.mark)
        scalars.append(contentsOf: AstraGramTransfer.hidden(amount))
        scalars.append(contentsOf: AstraGramTransfer.mark)
        let hidden = String(scalars)
        let sum = AstraOwnProfile.groupedGramsText(amount, groupingSeparator: "\u{00A0}", decimalSeparator: isRussian ? "," : ".")
        if isRussian {
            return "💎 Перевод \(sum) Gram в AstraGram\(hidden)\nЭто игровые Gram из AstraGram, не деньги"
        } else {
            return "💎 \(sum) Gram sent in AstraGram\(hidden)\nThis is play Gram from AstraGram, not money"
        }
    }

    /// The transfer a message's text carries.
    public static func reference(in text: String) -> (id: Int64, amount: Int64)? {
        let mark = AstraGramTransfer.mark
        guard text.unicodeScalars.contains(mark[0]) else {
            return nil
        }
        let scalars = Array(text.unicodeScalars)
        func isMark(at index: Int) -> Bool {
            return index + mark.count <= scalars.count && Array(scalars[index ..< index + mark.count]) == mark
        }
        func number(from start: Int) -> (value: Int64, end: Int)? {
            var position = start
            var value: UInt64 = 0
            while position < scalars.count, let digit = AstraGramTransfer.digits.firstIndex(of: scalars[position]) {
                if position - start >= 32 {
                    return nil
                }
                value = value &* 4 &+ UInt64(digit)
                position += 1
            }
            guard position > start, value <= UInt64(Int64.max) else {
                return nil
            }
            return (Int64(value), position)
        }
        guard scalars.count >= mark.count * 3 else {
            return nil
        }
        for index in 0 ... scalars.count - mark.count where isMark(at: index) {
            guard let id = number(from: index + mark.count), isMark(at: id.end), let amount = number(from: id.end + mark.count), isMark(at: amount.end) else {
                continue
            }
            guard id.value > 0, amount.value > 0, amount.value <= AstraGramTransfer.maxAmount else {
                return nil
            }
            return (id.value, amount.value)
        }
        return nil
    }

    /// A transfer's message with Telegram's transfer action in place of its text; nil for any other message. Anyone can
    /// paste such a text, so an incoming one is drawn only when the server has the transfer from its author, with the
    /// server's amount. The author's own copy always is.
    static func displayed(_ message: Message, accountPeerId: PeerId) -> Message? {
        guard message.media.isEmpty, !message.text.isEmpty, message.forwardInfo == nil, message.id.peerId.namespace == Namespaces.Peer.CloudUser, message.id.peerId != accountPeerId, let reference = AstraGramTransfer.reference(in: message.text) else {
            return nil
        }
        var amount = reference.amount
        if message.effectivelyIncoming(accountPeerId) {
            guard let author = message.author?.id, author.namespace == Namespaces.Peer.CloudUser else {
                return nil
            }
            guard let transfer = AstraGramTransfer.stored(accountPeerId).incoming.first(where: { $0.id == reference.id && $0.from == author.id._internalGetInt64Value() }) else {
                AstraGiftMessage.askOnce(message.id, accountPeerId: accountPeerId)
                return nil
            }
            amount = transfer.amount
        }
        let action = TelegramMediaAction(action: .gramTransfer(
            amount: amount,
            peerAddress: AstraGramTransfer.address,
            transactionId: "",
            comment: AstraGramTransfer.commentText(in: message.text),
            commentEncrypted: false,
            onrampProviderName: nil
        ))
        return message.withUpdatedText("").withUpdatedMedia([action])
    }

    // MARK: The history

    struct Stored: Codable, Equatable {
        /// Newest first.
        var operations: [AstraGramOperation] = []
        /// The transfers to the account the server last gave.
        var incoming: [AstraIncomingGram] = []
        /// The newest transfer already counted. Stays when the user takes the balance off, so none is counted twice.
        var lastIncomingId: Int64 = 0
        /// Received while the account had no balance, as versions up to 1.0.101 kept it: `settle` puts it on the balance.
        var waiting: Int64 = 0
        /// Whether transfers are counted here yet; false: a new installation that waits for the server's first answer, which
        /// says what the account's other devices counted. Nil (until `prepareCounting`) counts, as versions up to 1.0.137.
        var isCounting: Bool?
        var pending: [AstraPendingGram]?
    }

    static let maxOperations = 200
    private static let maxIncoming = 200
    private static let cached = Atomic<[PeerId: Stored]>(value: [:])

    private static func key(_ accountPeerId: PeerId) -> String {
        return "astragram.gramTransfers.\(accountPeerId.toInt64())"
    }

    static func stored(_ accountPeerId: PeerId) -> Stored {
        if let stored = AstraGramTransfer.cached.with({ $0[accountPeerId] }) {
            return stored
        }
        var stored = Stored()
        if let data = UserDefaults.standard.data(forKey: AstraGramTransfer.key(accountPeerId)), let value = try? JSONDecoder().decode(Stored.self, from: data) {
            stored = value
        }
        let _ = AstraGramTransfer.cached.modify { all in
            var all = all
            all[accountPeerId] = stored
            return all
        }
        return stored
    }

    private static func store(_ stored: Stored, accountPeerId: PeerId) {
        var stored = stored
        stored.operations = Array(stored.operations.prefix(AstraGramTransfer.maxOperations))
        stored.incoming = Array(stored.incoming.prefix(AstraGramTransfer.maxIncoming))
        let _ = AstraGramTransfer.cached.modify { all in
            var all = all
            all[accountPeerId] = stored
            return all
        }
        if let data = try? JSONEncoder().encode(stored) {
            UserDefaults.standard.set(data, forKey: AstraGramTransfer.key(accountPeerId))
        }
    }

    /// The Money screen's history, newest first.
    public static func operations(accountPeerId: PeerId) -> [AstraGramOperation] {
        return AstraGramTransfer.stored(accountPeerId).operations
    }

    /// Puts on the balance what older versions kept waiting for a first top-up. True when there was something.
    @discardableResult
    public static func settle(accountPeerId: PeerId) -> Bool {
        var stored = AstraGramTransfer.stored(accountPeerId)
        let waiting = stored.waiting
        guard waiting > 0 else {
            return false
        }
        stored.waiting = 0
        AstraGramTransfer.store(stored, accountPeerId: accountPeerId)
        AstraGramTransfer.addReceived(waiting, accountPeerId: accountPeerId)
        return true
    }

    /// Raises the balance by what others sent. A balance that starts so is the account's own to see (`isWalletPrivate`).
    private static func addReceived(_ amount: Int64, accountPeerId: PeerId) {
        AstraOwnProfile.update(accountPeerId: accountPeerId, { values in
            if values.wallet == nil {
                values.isWalletPrivate = true
            }
            values.wallet = AstraOwnProfile.addingGrams(values.wallet ?? 0, amount)
        })
    }

    /// At launch, before the server's first answer: whether this installation counted transfers before. `isExisting`: there
    /// is anything else of the account from an earlier run.
    public static func prepareCounting(isExisting: Bool, accountPeerId: PeerId) {
        var stored = AstraGramTransfer.stored(accountPeerId)
        guard stored.isCounting == nil else {
            return
        }
        stored.isCounting = isExisting || UserDefaults.standard.object(forKey: AstraGramTransfer.key(accountPeerId)) != nil || !AstraOwnProfile.values(accountPeerId: accountPeerId).isEmpty
        AstraGramTransfer.store(stored, accountPeerId: accountPeerId)
    }

    /// A new installation that the server has not answered yet.
    public static func isNew(accountPeerId: PeerId) -> Bool {
        return AstraGramTransfer.stored(accountPeerId).isCounting == false
    }

    /// The newest transfer on this device's balance, for the server; nil when there is none.
    public static func countedId(accountPeerId: PeerId) -> Int64? {
        let stored = AstraGramTransfer.stored(accountPeerId)
        return stored.isCounting != false && stored.lastIncomingId > 0 ? stored.lastIncomingId : nil
    }

    /// Takes the server's list of transfers to the account (main queue). New ones raise the balance, also of an account
    /// that had none. True when the balance changed. `seen`: the newest one any device of the account counted (0 or nil:
    /// not known); only a new installation starts from it. `isWalletRestored`: the balance has just come from another
    /// device (`AstraOwnProfile.restore`), with what was counted there.
    public static func takeIncoming(_ transfers: [AstraIncomingGram], seen: Int64? = nil, isWalletRestored: Bool = false, accountPeerId: PeerId) -> Bool {
        let isSettled = AstraGramTransfer.settle(accountPeerId: accountPeerId)
        let transfers = transfers.filter { $0.id > 0 && $0.from > 0 && $0.amount > 0 && $0.amount <= AstraGramTransfer.maxAmount }.sorted(by: { $0.id > $1.id })
        var previous = AstraGramTransfer.stored(accountPeerId)
        if previous.isCounting == false || isWalletRestored {
            var start = seen ?? 0
            if isWalletRestored && start <= 0 {
                start = transfers.first?.id ?? 0
            }
            // Only listed.
            for transfer in transfers.reversed() where transfer.id > previous.lastIncomingId && transfer.id <= start {
                previous.operations.insert(AstraGramOperation(kind: .received, amount: transfer.amount, date: transfer.date, user: transfer.from), at: 0)
            }
            previous.lastIncomingId = max(previous.lastIncomingId, start)
            previous.isCounting = true
            AstraGramTransfer.store(previous, accountPeerId: accountPeerId)
        }
        // An answer older than one already taken.
        guard transfers != previous.incoming, (transfers.first?.id ?? 0) >= (previous.incoming.first?.id ?? 0) || transfers.isEmpty else {
            return isSettled
        }
        var stored = previous
        stored.incoming = transfers
        let new = transfers.filter { $0.id > previous.lastIncomingId }
        var sum: Int64 = 0
        for transfer in new.reversed() {
            stored.operations.insert(AstraGramOperation(kind: .received, amount: transfer.amount, date: transfer.date, user: transfer.from), at: 0)
            sum = AstraOwnProfile.addingGrams(sum, transfer.amount)
            stored.lastIncomingId = transfer.id
        }
        AstraGramTransfer.store(stored, accountPeerId: accountPeerId)
        if sum > 0 {
            AstraGramTransfer.addReceived(sum, accountPeerId: accountPeerId)
        }
        AstraGiftMessage.noteConfirmed(accountPeerId: accountPeerId)
        return sum > 0 || isSettled
    }

    /// Adds `amount` to the balance, which others see from then on.
    public static func topUp(_ amount: Int64, date: Int32, accountPeerId: PeerId) {
        AstraGramTransfer.settle(accountPeerId: accountPeerId)
        var stored = AstraGramTransfer.stored(accountPeerId)
        stored.operations.insert(AstraGramOperation(kind: .topUp, amount: amount, date: date), at: 0)
        AstraGramTransfer.store(stored, accountPeerId: accountPeerId)
        AstraOwnProfile.update(accountPeerId: accountPeerId, { values in
            values.wallet = AstraOwnProfile.addingGrams(values.wallet ?? 0, amount)
            values.isWalletPrivate = nil
        })
    }

    /// Takes `amount` off the balance before a transfer is sent; false when there is not enough.
    public static func take(_ amount: Int64, accountPeerId: PeerId) -> Bool {
        guard amount > 0, let wallet = AstraOwnProfile.values(accountPeerId: accountPeerId).wallet, wallet >= amount else {
            return false
        }
        AstraOwnProfile.update(accountPeerId: accountPeerId, { $0.wallet = wallet - amount })
        return true
    }

    /// Puts back what `take` took for a transfer that was not sent.
    public static func giveBack(_ amount: Int64, accountPeerId: PeerId) {
        AstraOwnProfile.update(accountPeerId: accountPeerId, { $0.wallet = AstraOwnProfile.addingGrams($0.wallet ?? 0, amount) })
    }

    /// Takes `amount` off the balance and remembers the transfer until the server's answer; nil when there is not enough.
    public static func begin(_ amount: Int64, to user: Int64, comment: String?, date: Int32, accountPeerId: PeerId) -> AstraPendingGram? {
        let pending = AstraPendingGram(key: UUID().uuidString, to: user, amount: amount, comment: comment, date: date)
        guard AstraGramTransfer.take(amount, accountPeerId: accountPeerId) else {
            return nil
        }
        var stored = AstraGramTransfer.stored(accountPeerId)
        stored.pending = (stored.pending ?? []) + [pending]
        AstraGramTransfer.store(stored, accountPeerId: accountPeerId)
        return pending
    }

    public static func pending(accountPeerId: PeerId) -> [AstraPendingGram] {
        return AstraGramTransfer.stored(accountPeerId).pending ?? []
    }

    private static func removePending(_ key: String, accountPeerId: PeerId) -> AstraPendingGram? {
        var stored = AstraGramTransfer.stored(accountPeerId)
        guard let index = stored.pending?.firstIndex(where: { $0.key == key }), let pending = stored.pending?.remove(at: index) else {
            return nil
        }
        if stored.pending?.isEmpty == true {
            stored.pending = nil
        }
        AstraGramTransfer.store(stored, accountPeerId: accountPeerId)
        return pending
    }

    /// The server made the transfer. False when that was known already: its message is sent once.
    public static func finish(_ key: String, accountPeerId: PeerId) -> Bool {
        guard let pending = AstraGramTransfer.removePending(key, accountPeerId: accountPeerId) else {
            return false
        }
        AstraGramTransfer.noteSent(pending.amount, to: pending.to, comment: pending.comment, date: pending.date, accountPeerId: accountPeerId)
        return true
    }

    /// The server did not make it: the Gram comes back. False when that was known already.
    @discardableResult
    public static func cancel(_ key: String, accountPeerId: PeerId) -> Bool {
        guard let pending = AstraGramTransfer.removePending(key, accountPeerId: accountPeerId) else {
            return false
        }
        // The balance may have been taken off meanwhile.
        if AstraOwnProfile.values(accountPeerId: accountPeerId).wallet != nil {
            AstraGramTransfer.giveBack(pending.amount, accountPeerId: accountPeerId)
        }
        return true
    }

    /// The server knows the key from another transfer: this one is neither repeated nor given back.
    public static func drop(_ key: String, accountPeerId: PeerId) {
        let _ = AstraGramTransfer.removePending(key, accountPeerId: accountPeerId)
    }

    public static func noteSent(_ amount: Int64, to user: Int64, comment: String?, date: Int32, accountPeerId: PeerId) {
        var stored = AstraGramTransfer.stored(accountPeerId)
        stored.operations.insert(AstraGramOperation(kind: .sent, amount: amount, date: date, user: user, comment: comment), at: 0)
        AstraGramTransfer.store(stored, accountPeerId: accountPeerId)
        AstraOwnProfile.redraw()
    }

    /// The made-up income goes to the wallet, as a withdrawal does on Telegram. What was moved; nil when there is none.
    public static func withdraw(date: Int32, accountPeerId: PeerId) -> Int64? {
        AstraGramTransfer.settle(accountPeerId: accountPeerId)
        guard let amount = AstraOwnProfile.values(accountPeerId: accountPeerId).nanograms, amount > 0 else {
            return nil
        }
        var stored = AstraGramTransfer.stored(accountPeerId)
        stored.operations.insert(AstraGramOperation(kind: .topUp, amount: amount, date: date, isWithdrawal: true), at: 0)
        AstraGramTransfer.store(stored, accountPeerId: accountPeerId)
        AstraOwnProfile.update(accountPeerId: accountPeerId, { values in
            values.nanograms = 0
            values.withdrawnNanograms = AstraOwnProfile.addingGrams(values.withdrawnNanograms ?? 0, amount)
            values.wallet = AstraOwnProfile.addingGrams(values.wallet ?? 0, amount)
            values.isWalletPrivate = nil
        })
        return amount
    }

    /// A dice with a stake was rolled (main queue): the stake leaves the balance and what it brought comes back.
    static func noteRoll(stake: Int64, payout: Int64, date: Int32, accountPeerId: PeerId) {
        var stored = AstraGramTransfer.stored(accountPeerId)
        stored.operations.insert(AstraGramOperation(kind: .sent, amount: stake, date: date, isDice: true), at: 0)
        if payout > 0 {
            stored.operations.insert(AstraGramOperation(kind: .topUp, amount: payout, date: date, isDice: true), at: 0)
        }
        AstraGramTransfer.store(stored, accountPeerId: accountPeerId)
        AstraOwnProfile.update(accountPeerId: accountPeerId, { values in
            values.wallet = AstraOwnProfile.addingGrams(max(0, (values.wallet ?? 0) - stake), payout)
        })
        AstraOwnProfile.redraw()
    }

    /// The history from another device of the user (`AstraDeviceTransfer`) in place of this one's; nil: this one's stays.
    /// With `lastIncomingId` the server's list is forgotten, so that its next answer (`takeIncoming`) is counted from there.
    static func replace(operations: [AstraGramOperation]?, lastIncomingId: Int64?, accountPeerId: PeerId) {
        var stored = AstraGramTransfer.stored(accountPeerId)
        if let operations {
            stored.operations = operations
        }
        if let lastIncomingId {
            stored.lastIncomingId = lastIncomingId
            stored.incoming = []
            stored.isCounting = true
        }
        AstraGramTransfer.store(stored, accountPeerId: accountPeerId)
    }

    /// The user took every made-up value off: the history goes too, what the server already gave stays counted.
    public static func reset(accountPeerId: PeerId) {
        var stored = AstraGramTransfer.stored(accountPeerId)
        stored.operations = []
        stored.waiting = 0
        AstraGramTransfer.store(stored, accountPeerId: accountPeerId)
        AstraDiceStake.reset(accountPeerId: accountPeerId)
    }
}
