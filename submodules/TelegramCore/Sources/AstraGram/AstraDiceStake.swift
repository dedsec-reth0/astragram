import Foundation
import Postbox
import SwiftSignalKit

/// AstraGram: the play Gram put on a 🎲. The dice itself is an ordinary one, rolled by Telegram's server and seen by the
/// others without any stake; the stake is only this device's, and so is what it brought.
public final class AstraDiceStakeMessageAttribute: MessageAttribute {
    let accountPeerId: PeerId
    /// Tells the stakes apart, so that none is counted twice.
    let id: Int64
    /// In nanograms.
    let stake: Int64
    /// What came back, in nanograms; nil while the dice rolls.
    let payout: Int64?

    /// A stake for a message about to be sent.
    public convenience init(accountPeerId: PeerId, stake: Int64) {
        self.init(accountPeerId: accountPeerId, id: Int64.random(in: 1 ... Int64.max), stake: stake, payout: nil)
    }

    init(accountPeerId: PeerId, id: Int64, stake: Int64, payout: Int64?) {
        self.accountPeerId = accountPeerId
        self.id = id
        self.stake = stake
        self.payout = payout
    }

    required public init(decoder: PostboxDecoder) {
        self.accountPeerId = PeerId(decoder.decodeInt64ForKey("ap", orElse: 0))
        self.id = decoder.decodeInt64ForKey("id", orElse: 0)
        self.stake = decoder.decodeInt64ForKey("s", orElse: 0)
        self.payout = decoder.decodeOptionalInt64ForKey("p")
    }

    public func encode(_ encoder: PostboxEncoder) {
        encoder.encodeInt64(self.accountPeerId.toInt64(), forKey: "ap")
        encoder.encodeInt64(self.id, forKey: "id")
        encoder.encodeInt64(self.stake, forKey: "s")
        if let payout = self.payout {
            encoder.encodeInt64(payout, forKey: "p")
        } else {
            encoder.encodeNil(forKey: "p")
        }
    }

    func withPayout(_ payout: Int64) -> AstraDiceStakeMessageAttribute {
        return AstraDiceStakeMessageAttribute(accountPeerId: self.accountPeerId, id: self.id, stake: self.stake, payout: payout)
    }
}

public enum AstraDiceStake {
    /// What a stake brings for 1 to 6 and for the third six in a row, in thousandths: Telegram's own defaults.
    static let returns: [Int64] = [0, 300, 600, 1300, 1600, 2000, 20000]
    private static let maxSettled = 200

    struct State: Codable, Equatable {
        /// The last stake, which the next roll starts from.
        var stake: Int64 = 0
        /// The sixes in a row with that stake.
        var sixes: Int32 = 0
        /// The stakes already counted, newest first, with what they brought.
        var settled: [Settled] = []
        /// The stakes sent and not counted yet. Optional: a state from before 1.0.138 has none.
        var waiting: [Waiting]?
    }

    struct Waiting: Codable, Equatable {
        let id: Int64
        let stake: Int64
        let date: Int32
    }

    struct Settled: Codable, Equatable {
        let id: Int64
        let payout: Int64
    }

    private static let lock = NSLock()

    private static func key(_ accountPeerId: PeerId) -> String {
        return "astragram.diceStake.\(accountPeerId.toInt64())"
    }

    static func state(_ accountPeerId: PeerId) -> State {
        guard let data = UserDefaults.standard.data(forKey: AstraDiceStake.key(accountPeerId)), let state = try? JSONDecoder().decode(State.self, from: data) else {
            return State()
        }
        return state
    }

    private static func store(_ state: State, accountPeerId: PeerId) {
        if let data = try? JSONEncoder().encode(state) {
            UserDefaults.standard.set(data, forKey: AstraDiceStake.key(accountPeerId))
        }
    }

    // MARK: The stakes on their way

    /// A dice that did not get its value in a day is not waited for.
    private static let waitingTime: Int32 = 24 * 60 * 60

    static func waiting(_ state: State, now: Int32) -> [Waiting] {
        return (state.waiting ?? []).filter { now - $0.date < AstraDiceStake.waitingTime }
    }

    /// What of `balance` is not on a dice still on its way.
    static func available(_ state: State, balance: Int64, now: Int32) -> Int64 {
        return AstraDiceStake.waiting(state, now: now).reduce(max(0, balance), { max(0, $0 - $1.stake) })
    }

    /// The own Gram a new stake can take.
    public static func available(accountPeerId: PeerId) -> Int64 {
        return AstraDiceStake.available(AstraDiceStake.state(accountPeerId), balance: AstraOwnProfile.values(accountPeerId: accountPeerId).wallet ?? 0, now: Int32(Date().timeIntervalSince1970))
    }

    /// A stake for a dice that is sent now: it is held until the dice is rolled or deleted.
    public static func send(stake: Int64, accountPeerId: PeerId) -> AstraDiceStakeMessageAttribute {
        let attribute = AstraDiceStakeMessageAttribute(accountPeerId: accountPeerId, stake: stake)
        let now = Int32(Date().timeIntervalSince1970)
        AstraDiceStake.lock.lock()
        var state = AstraDiceStake.state(accountPeerId)
        state.waiting = AstraDiceStake.waiting(state, now: now) + [Waiting(id: attribute.id, stake: stake, date: now)]
        AstraDiceStake.store(state, accountPeerId: accountPeerId)
        AstraDiceStake.lock.unlock()
        return attribute
    }

    /// Dice not sent yet are deleted: their stakes are free again.
    static func noteLocalRemoval(transaction: Transaction, ids: [MessageId]) {
        for id in ids where id.namespace == Namespaces.Message.Local || id.namespace == Namespaces.Message.ScheduledLocal {
            if let attribute = transaction.getMessage(id).flatMap({ AstraDiceStake.stored($0.attributes) }) {
                AstraDiceStake.release(attribute)
            }
        }
    }

    private static func release(_ attribute: AstraDiceStakeMessageAttribute) {
        AstraDiceStake.lock.lock()
        var state = AstraDiceStake.state(attribute.accountPeerId)
        if let waiting = state.waiting, waiting.contains(where: { $0.id == attribute.id }) {
            state.waiting = waiting.filter { $0.id != attribute.id }
            AstraDiceStake.store(state, accountPeerId: attribute.accountPeerId)
        }
        AstraDiceStake.lock.unlock()
    }

    // MARK: The roll

    /// The state after a roll of `value`, and what the stake brought. Three sixes in a row, or another stake, start the
    /// row again.
    static func rolled(_ state: State, id: Int64, stake: Int64, value: Int32) -> (state: State, payout: Int64) {
        var state = state
        var sixes = state.stake == stake ? state.sixes : 0
        var returned = AstraDiceStake.returns[Int(max(1, min(6, value))) - 1]
        if value == 6 {
            sixes += 1
            if sixes >= 3 {
                returned = AstraDiceStake.returns[6]
                sixes = 0
            }
        } else {
            sixes = 0
        }
        // A stake near the largest balance would not fit once multiplied.
        let (whole, overflow) = (stake / 1000).multipliedReportingOverflow(by: returned)
        let payout = overflow ? AstraGramTransfer.maxAmount : min(AstraGramTransfer.maxAmount, whole + min(Int64.max - whole, stake % 1000 * returned / 1000))
        state.stake = stake
        state.sixes = sixes
        state.settled = Array(([Settled(id: id, payout: payout)] + state.settled).prefix(AstraDiceStake.maxSettled))
        state.waiting = state.waiting?.filter { $0.id != id }
        return (state, payout)
    }

    /// Counts the stake once, whatever number of copies of the message come.
    private static func settle(_ attribute: AstraDiceStakeMessageAttribute, value: Int32, date: Int32) -> Int64 {
        AstraDiceStake.lock.lock()
        let current = AstraDiceStake.state(attribute.accountPeerId)
        if let settled = current.settled.first(where: { $0.id == attribute.id }) {
            AstraDiceStake.lock.unlock()
            return settled.payout
        }
        let (state, payout) = AstraDiceStake.rolled(current, id: attribute.id, stake: attribute.stake, value: value)
        AstraDiceStake.store(state, accountPeerId: attribute.accountPeerId)
        AstraDiceStake.lock.unlock()
        // The balance is the main queue's.
        Queue.mainQueue().async {
            AstraGramTransfer.noteRoll(stake: attribute.stake, payout: payout, date: date, accountPeerId: attribute.accountPeerId)
        }
        return payout
    }

    private static func stored(_ attributes: [MessageAttribute]) -> AstraDiceStakeMessageAttribute? {
        return attributes.first(where: { $0 is AstraDiceStakeMessageAttribute }) as? AstraDiceStakeMessageAttribute
    }

    /// `message`, a server's copy, with the stake `stored` was sent with.
    static func withKeptStake(_ message: StoreMessage, over stored: () -> Message?) -> StoreMessage {
        guard !message.flags.contains(.Incoming), let dice = message.media.first as? TelegramMediaDice, let attribute = AstraDiceStake.stored(message.attributes) ?? stored().flatMap({ AstraDiceStake.stored($0.attributes) }) else {
            return message
        }
        var kept = attribute
        if kept.payout == nil, let value = dice.value, value > 0, case let .Id(id) = message.id, !Namespaces.Message.allScheduled.contains(id.namespace) {
            kept = kept.withPayout(AstraDiceStake.settle(attribute, value: value, date: message.timestamp))
        }
        return message.withUpdatedAttributes(message.attributes.filter { !($0 is AstraDiceStakeMessageAttribute) } + [kept])
    }

    // MARK: Scheduled messages

    /// The stakes of the scheduled dice removed lately, as `AstraLocalContent.removedScheduled` has the texts.
    private static let removedScheduled = Atomic<[(peerId: PeerId, emoji: String, attribute: AstraDiceStakeMessageAttribute, date: Double)]>(value: [])

    static func noteScheduledRemoval(transaction: Transaction, ids: [MessageId]) {
        for id in ids where id.namespace == Namespaces.Message.ScheduledCloud {
            guard let message = transaction.getMessage(id), let dice = message.media.first as? TelegramMediaDice, let attribute = AstraDiceStake.stored(message.attributes) else {
                continue
            }
            // Sent, it is counted at once.
            AstraDiceStake.release(attribute)
            let date = CFAbsoluteTimeGetCurrent()
            let _ = AstraDiceStake.removedScheduled.modify { removed in
                return removed.filter { date - $0.date < 60.0 && $0.attribute.id != attribute.id } + [(peerId: id.peerId, emoji: dice.emoji, attribute: attribute, date: date)]
            }
        }
    }

    /// The server sends a scheduled dice as a new message ("Send via schedule" sends all of them so): it gets the stake of
    /// its scheduled original, which counts from then on.
    static func sentFromSchedule(transaction: Transaction, messages: [StoreMessage]) -> [StoreMessage] {
        var used = Set<Int64>()
        return messages.map { message -> StoreMessage in
            guard case let .Id(id) = message.id, id.namespace == Namespaces.Message.Cloud, !message.flags.contains(.Incoming), message.forwardInfo == nil, let dice = message.media.first as? TelegramMediaDice, AstraDiceStake.stored(message.attributes) == nil, !transaction.messageExists(id: id) else {
                return message
            }
            var scheduled: (timestamp: Int32, attribute: AstraDiceStakeMessageAttribute)?
            transaction.withAllMessages(peerId: id.peerId, namespace: Namespaces.Message.ScheduledCloud, { candidate in
                if let candidateDice = candidate.media.first as? TelegramMediaDice, candidateDice.emoji == dice.emoji, let attribute = AstraDiceStake.stored(candidate.attributes), !used.contains(attribute.id), !AstraDiceStake.isSettled(attribute), candidate.timestamp < scheduled?.timestamp ?? Int32.max {
                    scheduled = (candidate.timestamp, attribute)
                }
                return true
            })
            var found = scheduled?.attribute
            let date = CFAbsoluteTimeGetCurrent()
            let _ = AstraDiceStake.removedScheduled.modify { removed in
                var removed = removed
                // Removed ones were sent before those still waiting.
                if let index = removed.firstIndex(where: { $0.peerId == id.peerId && $0.emoji == dice.emoji && !used.contains($0.attribute.id) && !AstraDiceStake.isSettled($0.attribute) && date - $0.date < 60.0 }) {
                    found = removed.remove(at: index).attribute
                }
                return removed
            }
            guard let found else {
                return message
            }
            used.insert(found.id)
            return AstraDiceStake.withKeptStake(message.withUpdatedAttributes(message.attributes + [found]), over: { nil })
        }
    }

    private static func isSettled(_ attribute: AstraDiceStakeMessageAttribute) -> Bool {
        return AstraDiceStake.state(attribute.accountPeerId).settled.contains(where: { $0.id == attribute.id })
    }

    /// The message as Telegram draws a dice with a stake, on the device of who staked.
    static func displayed(_ message: Message, accountPeerId: PeerId) -> Message? {
        guard let dice = message.media.first as? TelegramMediaDice, dice.tonAmount == nil, message.forwardInfo == nil, !Namespaces.Message.allScheduled.contains(message.id.namespace), let attribute = AstraDiceStake.stored(message.attributes), attribute.accountPeerId == accountPeerId else {
            return nil
        }
        let outcome = attribute.payout.map { TelegramMediaDice.GameOutcome(seed: Data(), tonAmount: $0) }
        return message.withUpdatedMedia([TelegramMediaDice(emoji: dice.emoji, tonAmount: attribute.stake, value: dice.value, gameOutcome: outcome)])
    }

    /// The game as the stake's screen wants it. The last stake is offered again as far as the balance has it.
    public static func info(accountPeerId: PeerId) -> EmojiGameInfo.Info {
        let state = AstraDiceStake.state(accountPeerId)
        return EmojiGameInfo.Info(gameHash: "", previousStake: min(state.stake, AstraDiceStake.available(accountPeerId: accountPeerId)), currentStreak: state.sixes, parameters: AstraDiceStake.returns.map { Int32($0) }, playsLeft: nil)
    }

    /// The user took every made-up value off. What was counted stays counted.
    static func reset(accountPeerId: PeerId) {
        AstraDiceStake.lock.lock()
        var state = AstraDiceStake.state(accountPeerId)
        state.stake = 0
        state.sixes = 0
        state.waiting = nil
        AstraDiceStake.store(state, accountPeerId: accountPeerId)
        AstraDiceStake.lock.unlock()
    }
}
