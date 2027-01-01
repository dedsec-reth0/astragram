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
    case rose
    case emerald
    case galaxy
    /// A bright point with a tail; the rest of the ring is clear.
    case comet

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
        case .rose:
            return [0xFFD1E0, 0xFF6F9F, 0xFFF0F5, 0xE8407C]
        case .emerald:
            return [0xB6FFD8, 0x17B978, 0xE9FFF4, 0x0B7A55]
        case .galaxy:
            return [0x2B1B6B, 0xB04DFF, 0x4DA3FF, 0xFF8AE2]
        case .comet:
            return [0x7A3CFF, 0x22E1FF, 0xFFFFFF]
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

/// Which part of a background shows. The same on every screen, whatever its size.
public struct AstraPlusCrop: Codable, Equatable {
    public static let maxZoom: Double = 4.0
    public static let standard = AstraPlusCrop(zoom: 1.0, x: 0.5, y: 0.5)

    /// 1: the picture just fills the space. Less: it is smaller, down to all of it.
    public var zoom: Double
    /// Where the picture stands: 0 is its start at the space's start, 1 its end at the end.
    public var x: Double
    public var y: Double

    public init(zoom: Double, x: Double, y: Double) {
        self.zoom = zoom
        self.x = x
        self.y = y
    }

    /// The server keeps thousandths; nil for what it does not take.
    public init?(thousandths zoom: Int, _ x: Int, _ y: Int) {
        guard (10 ... 5000).contains(zoom), (0 ... 1000).contains(x), (0 ... 1000).contains(y) else {
            return nil
        }
        self.init(zoom: Double(zoom) / 1000.0, x: Double(x) / 1000.0, y: Double(y) / 1000.0)
    }

    public var thousandths: (zoom: Int, x: Int, y: Int) {
        return (Int((self.zoom * 1000.0).rounded()), Int((self.x * 1000.0).rounded()), Int((self.y * 1000.0).rounded()))
    }
}

/// A photo or a silent clip behind the profile. The server keeps the file under `id` and never changes it.
public struct AstraPlusMedia: Codable, Equatable {
    public enum Kind: String, Codable {
        case photo
        case video
    }

    public var id: String
    public var kind: Kind
    /// Its main colour, dark enough for white texts: the rest of the profile takes it.
    public var color: Int32
    /// Nil: it fills the space from the middle.
    public var crop: AstraPlusCrop?

    public init?(id: String, kind: Kind, color: Int32, crop: AstraPlusCrop? = nil) {
        // The id is a part of a web address and of a file's name.
        guard id.count == 32, id.allSatisfy({ "0123456789abcdef".contains($0) }), color >= 0, color <= 0xFFFFFF else {
            return nil
        }
        self.id = id
        self.kind = kind
        self.color = color
        self.crop = crop
    }
}

/// How AstraGram Plus dresses one person's profile, as the server gave it.
public struct AstraPlusLook: Codable, Equatable {
    public var name: [Int32]?
    public var badge: String?
    public var frame: String?
    public var background: String?
    /// A background colour of the owner's own.
    public var tint: Int32?
    /// Comes before `background` and `tint`.
    public var media: AstraPlusMedia?
    /// What drifts over the background (`AstraPlus.effects`).
    public var effect: String?
    /// Where the avatar, the gifts and the name stand, and how the name is written.
    public var layout: AstraPlusLayout?
    /// The personal AstraGram number.
    public var number: Int32?
    /// Connected before Plus went on sale. Free, and it does not mean Plus.
    public var isFirst: Bool?

    public init(name: [Int32]? = nil, badge: String? = nil, frame: String? = nil, background: String? = nil, tint: Int32? = nil, media: AstraPlusMedia? = nil, effect: String? = nil, layout: AstraPlusLayout? = nil, number: Int32? = nil, isFirst: Bool? = nil) {
        self.name = name
        self.badge = badge
        self.frame = frame
        self.background = background
        self.tint = tint
        self.media = media
        self.effect = effect
        self.layout = layout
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

    /// The middle's colour and the edges' of whatever background there is.
    public var backgroundColors: (inner: UInt32, outer: UInt32)? {
        if let media = self.media {
            let color = UInt32(bitPattern: media.color)
            return (AstraPlus.scaled(color, by: 1.35), color)
        }
        if let tint = self.tint {
            let inner = AstraPlus.darkened(UInt32(bitPattern: tint), maxLuminance: 0.42)
            return (inner, AstraPlus.scaled(inner, by: 0.5))
        }
        return self.backgroundStyle?.colors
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

    public static let effects = ["snow", "sakura", "leaves", "stars", "hearts", "fireflies"]

    /// `color` with every part multiplied, up to white.
    public static func scaled(_ color: UInt32, by factor: Double) -> UInt32 {
        func part(_ shift: UInt32) -> UInt32 {
            return UInt32(max(0.0, min(255.0, Double((color >> shift) & 0xFF) * factor))) << shift
        }
        return part(16) | part(8) | part(0)
    }

    /// `color`, made darker where white texts would not read on it.
    public static func darkened(_ color: UInt32, maxLuminance: Double) -> UInt32 {
        let luminance = (0.299 * Double((color >> 16) & 0xFF) + 0.587 * Double((color >> 8) & 0xFF) + 0.114 * Double(color & 0xFF)) / 255.0
        return luminance <= maxLuminance ? color : AstraPlus.scaled(color, by: maxLuminance / luminance)
    }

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

    private static func activeKey(_ accountPeerId: PeerId) -> String {
        return "astragram.plus.until.\(accountPeerId.toInt64())"
    }

    /// Whether the account had Plus running now when the server was last asked; `AstraPlus.look` cannot tell, since the
    /// owner may wear nothing.
    public static func isActive(accountPeerId: PeerId) -> Bool {
        return UserDefaults.standard.double(forKey: AstraPlus.activeKey(accountPeerId)) > Date().timeIntervalSince1970
    }

    /// `until`: nil without Plus. Plus for good is asked about again in a month, as everything else the server may change.
    public static func setActive(until: Int32?, isForever: Bool, accountPeerId: PeerId) {
        let key = AstraPlus.activeKey(accountPeerId)
        if isForever {
            UserDefaults.standard.set(Date().timeIntervalSince1970 + 30.0 * 86400.0, forKey: key)
        } else if let until {
            UserDefaults.standard.set(Double(until), forKey: key)
        } else {
            UserDefaults.standard.removeObject(forKey: key)
        }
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
        // The chat list shows the badge and the name's colours.
        AstraMarks.changed()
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
        if let tint = look.tint, tint < 0 || tint > 0xFFFFFF {
            look.tint = nil
        }
        if look.layout?.isEmpty == true {
            look.layout = nil
        }
        return look.isEmpty ? nil : look
    }

    /// Everybody `accountPeerId` asked the server about: who is not in `looks` has none. The account's own stays when
    /// another account's connection asked (`isOwn` false).
    public static func setLooks(_ looks: [Int64: AstraPlusLook], isOwn: Bool, keeping: Set<Int64> = [], accountPeerId: PeerId) {
        let ownKey = "\(accountPeerId.id._internalGetInt64Value())"
        AstraPlus.update(accountPeerId: accountPeerId, { list in
            let own = list[ownKey]
            list = list.filter { keeping.contains(Int64($0.key) ?? 0) }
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
