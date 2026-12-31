import Foundation
import Postbox
import SwiftSignalKit

/// One line of the history of the AstraGram Stars.
public struct AstraStarsOperation: Codable, Equatable {
    public enum Kind: String, Codable {
        /// The user raised or lowered the balance by hand.
        case topUp
        case reduced
        /// A gift bought for the own profile, and one given to a person.
        case bought
        case given
        /// A given gift taken back: its Stars returned.
        case returned
        /// A number for an upgraded gift.
        case number
    }

    public var kind: Kind
    /// Always above zero: `isIncome` tells the direction.
    public var amount: Int64
    public var date: Int32
    /// The other person's Telegram ID.
    public var user: Int64?
    /// The gift's name, where Telegram gives it one.
    public var gift: String?
    /// A paid reaction (`reduced`). Apart from `kind`, whose new values versions up to 1.0.127 could not read.
    public var isReaction: Bool?
    /// Telegram's ID of a gift bought for the own profile or given a number, to open it from the operation.
    public var giftId: Int64?
    /// A received gift exchanged for Stars (`returned`), apart from `kind` for the same reason as `isReaction`.
    public var isExchange: Bool?
    /// The operation's own number, made on this device (nil before 1.0.133).
    public var id: String?

    public init(kind: Kind, amount: Int64, date: Int32, user: Int64? = nil, gift: String? = nil, isReaction: Bool? = nil, giftId: Int64? = nil, isExchange: Bool? = nil) {
        self.isExchange = isExchange
        self.isReaction = isReaction
        self.giftId = giftId
        self.kind = kind
        self.amount = amount
        self.date = date
        self.user = user
        self.gift = gift
    }

    public var isIncome: Bool {
        switch self.kind {
        case .topUp, .returned:
            return true
        case .reduced, .bought, .given, .number:
            return false
        }
    }
}

/// AstraGram: what the AstraGram Stars (`AstraOwnProfileValues.stars`) were spent on. It is kept apart from Telegram's own
/// list of Star transactions, on this device only, and holds only what really happened in AstraGram.
public enum AstraStarsHistory {
    static let maxOperations = 200
    private static let cached = Atomic<[PeerId: [AstraStarsOperation]]>(value: [:])

    private static func key(_ accountPeerId: PeerId) -> String {
        return "astragram.starsHistory.\(accountPeerId.toInt64())"
    }

    /// Newest first.
    public static func operations(accountPeerId: PeerId) -> [AstraStarsOperation] {
        if let operations = AstraStarsHistory.cached.with({ $0[accountPeerId] }) {
            return operations
        }
        var operations: [AstraStarsOperation] = []
        if let data = UserDefaults.standard.data(forKey: AstraStarsHistory.key(accountPeerId)), let value = try? JSONDecoder().decode([AstraStarsOperation].self, from: data) {
            operations = value
        }
        let _ = AstraStarsHistory.cached.modify { all in
            var all = all
            all[accountPeerId] = operations
            return all
        }
        return operations
    }

    private static func store(_ operations: [AstraStarsOperation], accountPeerId: PeerId) {
        let _ = AstraStarsHistory.cached.modify { all in
            var all = all
            all[accountPeerId] = operations
            return all
        }
        if let data = try? JSONEncoder().encode(operations) {
            UserDefaults.standard.set(data, forKey: AstraStarsHistory.key(accountPeerId))
        }
    }

    /// What came and what went since `since`, by the operations kept.
    public static func totals(_ operations: [AstraStarsOperation], since: Int32) -> (income: Int64, spent: Int64) {
        var income: Int64 = 0
        var spent: Int64 = 0
        for operation in operations where operation.date >= since {
            if operation.isIncome {
                income = income.addingReportingOverflow(operation.amount).overflow ? .max : income + operation.amount
            } else {
                spent = spent.addingReportingOverflow(operation.amount).overflow ? .max : spent + operation.amount
            }
        }
        return (income, spent)
    }

    /// Adds an operation that went through (main queue).
    public static func note(_ operation: AstraStarsOperation, accountPeerId: PeerId) {
        guard operation.amount > 0 else {
            return
        }
        var operation = operation
        if operation.id == nil {
            operation.id = UUID().uuidString.lowercased()
        }
        let operations = [operation] + AstraStarsHistory.operations(accountPeerId: accountPeerId)
        AstraStarsHistory.store(Array(operations.prefix(AstraStarsHistory.maxOperations)), accountPeerId: accountPeerId)
        AstraOwnProfile.redraw()
    }

    /// A paid reaction was taken back: the newest ones leave the history, up to `amount` Stars.
    public static func removeReaction(amount: Int64, accountPeerId: PeerId) {
        var left = amount
        var operations = AstraStarsHistory.operations(accountPeerId: accountPeerId)
        while left > 0, let index = operations.firstIndex(where: { $0.isReaction == true }) {
            let taken = min(left, operations[index].amount)
            left -= taken
            operations[index].amount -= taken
            if operations[index].amount == 0 {
                operations.remove(at: index)
            }
        }
        AstraStarsHistory.store(operations, accountPeerId: accountPeerId)
        AstraOwnProfile.redraw()
    }

    /// The user typed a new balance.
    public static func noteBalance(from previous: Int64, to balance: Int64, date: Int32, accountPeerId: PeerId) {
        AstraStarsHistory.note(AstraStarsOperation(kind: balance > previous ? .topUp : .reduced, amount: abs(balance - previous), date: date), accountPeerId: accountPeerId)
    }

    /// The history from another device of the user (`AstraDeviceTransfer`) in place of this one's.
    static func replace(_ operations: [AstraStarsOperation], accountPeerId: PeerId) {
        AstraStarsHistory.store(Array(operations.prefix(AstraStarsHistory.maxOperations)), accountPeerId: accountPeerId)
    }

    /// The user took every made-up value off.
    public static func reset(accountPeerId: PeerId) {
        AstraStarsHistory.store([], accountPeerId: accountPeerId)
    }
}
