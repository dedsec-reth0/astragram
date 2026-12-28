import Foundation
import Postbox
import SwiftSignalKit

/// The frame of an avatar with AstraGram Plus: a ring of these colours that turns slowly.
public enum AstraPlusFrame: String, CaseIterable {
    case gold
    case neon
    case ice
    case fire
    case rainbow

    public var colors: [UInt32] {
        switch self {
        case .gold:
            return [0xFFD76A, 0xB8791A, 0xFFF3C4, 0xD9A036]
        case .neon:
            return [0xFF2FD0, 0x7A3CFF, 0x22E1FF, 0x7A3CFF]
        case .ice:
            return [0xE4FAFF, 0x6CC8FF, 0xFFFFFF, 0x3D8BFF]
        case .fire:
            return [0xFFD23F, 0xFF7A18, 0xE4002B, 0xFF7A18]
        case .rainbow:
            return [0xFF4D4D, 0xFFB03A, 0x4CD964, 0x34AADC, 0x8E5CF7]
        }
    }
}

/// The colours behind a profile's name with AstraGram Plus. All dark enough for white texts.
public enum AstraPlusBackground: String, CaseIterable {
    case sunset
    case ocean
    case aurora
    case night
    case rose

    /// The middle's colour, and the edges', which the rest of the profile takes.
    public var colors: (inner: UInt32, outer: UInt32) {
        switch self {
        case .sunset:
            return (0xE8683F, 0x8C2A52)
        case .ocean:
            return (0x2C8FD6, 0x12487F)
        case .aurora:
            return (0x1FA98A, 0x14525F)
        case .night:
            return (0x5A4FC4, 0x221D4E)
        case .rose:
            return (0xD6588C, 0x7A2A66)
        }
    }
}

/// The two or three colours a name runs through with AstraGram Plus.
public enum AstraPlusNameColors: String, CaseIterable {
    case gold
    case candy
    case sea
    case fire
    case mint
    case rainbow

    public var colors: [Int32] {
        switch self {
        case .gold:
            return [0xFFD76A, 0xE09A2B, 0xFFE9A8]
        case .candy:
            return [0xFF6FB5, 0xB07BFF]
        case .sea:
            return [0x4FE3FF, 0x5B8CFF]
        case .fire:
            return [0xFFC93C, 0xFF5B4A]
        case .mint:
            return [0x7CF5C0, 0x2FC7B8]
        case .rainbow:
            return [0xFF7A7A, 0xFFD25A, 0x6FB7FF]
        }
    }
}

/// How AstraGram Plus dresses one person's profile, as the server gave it.
public struct AstraPlusLook: Codable, Equatable {
    public var name: [Int32]?
    public var badge: String?
    public var frame: String?
    public var background: String?
    /// The personal AstraGram number.
    public var number: Int32?
    /// Connected before Plus went on sale. Free, and it does not mean Plus.
    public var isFirst: Bool?

    public init(name: [Int32]? = nil, badge: String? = nil, frame: String? = nil, background: String? = nil, number: Int32? = nil, isFirst: Bool? = nil) {
        self.name = name
        self.badge = badge
        self.frame = frame
        self.background = background
        self.number = number
        self.isFirst = isFirst
    }

    public var isEmpty: Bool {
        return self == AstraPlusLook()
    }

    public var frameStyle: AstraPlusFrame? {
        return self.frame.flatMap(AstraPlusFrame.init(rawValue:))
    }

    public var backgroundStyle: AstraPlusBackground? {
        return self.background.flatMap(AstraPlusBackground.init(rawValue:))
    }

    public var hasBadge: Bool {
        return self.badge == AstraPlus.badge
    }
}

/// AstraGram Plus: a profile's look its owner paid for. The server decides who has it and gives out the looks (as it does
/// gifts), so nothing here can turn it on.
public enum AstraPlus {
    /// The only badge so far.
    public static let badge = "plus"
    public static let maxNumber: Int32 = 999999

    private static let looksKey = "astragram.plus.looks"

    /// By account, then by Telegram ID, as `AstraOwnProfile`'s: each account asks only about the people in its own chats.
    /// The account's own look is here too.
    private static let looks = Atomic<[String: [String: AstraPlusLook]]>(value: {
        guard let data = UserDefaults.standard.data(forKey: AstraPlus.looksKey), let stored = try? JSONDecoder().decode([String: [String: AstraPlusLook]].self, from: data) else {
            return [:]
        }
        return stored
    }())

    private static func offeredKey(_ accountPeerId: PeerId) -> String {
        return "astragram.plus.offered.\(accountPeerId.toInt64())"
    }

    /// Whether the settings show Plus: it is on sale, or the account has it.
    public static func isOffered(accountPeerId: PeerId) -> Bool {
        return UserDefaults.standard.bool(forKey: AstraPlus.offeredKey(accountPeerId))
    }

    public static func setOffered(_ value: Bool, accountPeerId: PeerId) {
        if value == AstraPlus.isOffered(accountPeerId: accountPeerId) {
            return
        }
        UserDefaults.standard.set(value, forKey: AstraPlus.offeredKey(accountPeerId))
        AstraOwnProfile.notifyChanged()
    }

    public static func look(peerId: PeerId, accountPeerId: PeerId) -> AstraPlusLook? {
        guard peerId.namespace == Namespaces.Peer.CloudUser else {
            return nil
        }
        return AstraPlus.looks.with { $0["\(accountPeerId.toInt64())"]?["\(peerId.id._internalGetInt64Value())"] }
    }

    private static func update(accountPeerId: PeerId, _ f: (inout [String: AstraPlusLook]) -> Void) {
        let key = "\(accountPeerId.toInt64())"
        var changed = false
        let updated = AstraPlus.looks.modify { current in
            let previous = current[key] ?? [:]
            var list = previous
            f(&list)
            changed = list != previous
            var current = current
            current[key] = list.isEmpty ? nil : list
            return current
        }
        if !changed {
            return
        }
        if let data = try? JSONEncoder().encode(updated) {
            UserDefaults.standard.set(data, forKey: AstraPlus.looksKey)
        }
        AstraOwnProfile.notifyChanged()
    }

    private static func valid(_ look: AstraPlusLook?) -> AstraPlusLook? {
        guard var look, !look.isEmpty else {
            return nil
        }
        if let name = look.name, !(2 ... 3).contains(name.count) || !name.allSatisfy({ $0 >= 0 && $0 <= 0xFFFFFF }) {
            look.name = nil
        }
        if let number = look.number, number < 1 || number > AstraPlus.maxNumber {
            look.number = nil
        }
        return look.isEmpty ? nil : look
    }

    /// Everybody `accountPeerId` asked the server about: who is not in `looks` has none. The account's own stays when
    /// another account's connection asked (`isOwn` false).
    public static func setLooks(_ looks: [Int64: AstraPlusLook], isOwn: Bool, accountPeerId: PeerId) {
        let ownKey = "\(accountPeerId.id._internalGetInt64Value())"
        AstraPlus.update(accountPeerId: accountPeerId, { list in
            let own = list[ownKey]
            list = [:]
            for (user, look) in looks {
                list["\(user)"] = AstraPlus.valid(look)
            }
            if !isOwn {
                list[ownKey] = own
            }
        })
    }

    /// The answer about one person only.
    public static func setLook(_ look: AstraPlusLook?, userId: Int64, accountPeerId: PeerId) {
        AstraPlus.update(accountPeerId: accountPeerId, { list in
            list["\(userId)"] = AstraPlus.valid(look)
        })
    }
}
