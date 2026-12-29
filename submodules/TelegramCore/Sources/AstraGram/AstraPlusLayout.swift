import Foundation

/// Where the parts of a profile with AstraGram Plus stand. Nil, or a word this version does not know: as Telegram has it.
public struct AstraPlusLayout: Codable, Equatable {
    public enum Avatar: String, CaseIterable {
        case left
        case right
        case hidden = "none"
    }

    /// Without a word the gifts go round the avatar.
    public enum Gifts: String, CaseIterable {
        case row
        case one
        case hidden = "none"
    }

    /// Of a name that stands without an avatar.
    public enum Side: String, CaseIterable {
        case left
        case right
    }

    public enum Font: String, CaseIterable {
        case wide
        case poster
        case hand
        case book
        case pixel
    }

    /// How the name comes when the profile is opened.
    public enum Entrance: String, CaseIterable {
        case type
        case up
        case drop
    }

    public var avatar: String?
    public var gifts: String?
    public var name: String?
    public var font: String?
    public var entrance: String?

    public init(avatar: Avatar? = nil, gifts: Gifts? = nil, name: Side? = nil, font: Font? = nil, entrance: Entrance? = nil) {
        self.avatar = avatar?.rawValue
        self.gifts = gifts?.rawValue
        self.name = name?.rawValue
        self.font = font?.rawValue
        self.entrance = entrance?.rawValue
    }

    /// The server's words.
    public init?(words: [String: Any]?) {
        guard let words else {
            return nil
        }
        self.avatar = words["avatar"] as? String
        self.gifts = words["gifts"] as? String
        self.name = words["name"] as? String
        self.font = words["font"] as? String
        self.entrance = words["entrance"] as? String
        if self.isEmpty {
            return nil
        }
    }

    public var words: [String: String] {
        var words: [String: String] = [:]
        words["avatar"] = self.avatar
        words["gifts"] = self.gifts
        words["name"] = self.name
        words["font"] = self.font
        words["entrance"] = self.entrance
        return words
    }

    public var isEmpty: Bool {
        return self.words.isEmpty
    }

    public var avatarStyle: Avatar? {
        return self.avatar.flatMap(Avatar.init(rawValue:))
    }

    public var giftsStyle: Gifts? {
        return self.gifts.flatMap(Gifts.init(rawValue:))
    }

    public var nameSide: Side? {
        return self.name.flatMap(Side.init(rawValue:))
    }

    public var fontStyle: Font? {
        return self.font.flatMap(Font.init(rawValue:))
    }

    public var entranceStyle: Entrance? {
        return self.entrance.flatMap(Entrance.init(rawValue:))
    }
}

/// The places a layout gives in a header `minX ... maxX` wide whose avatar would stand in the middle with its centre at
/// `avatarY`. The profile's header and the settings' example use the same. Sizes are for an avatar of 100 points.
public struct AstraPlusHeaderPlaces: Equatable {
    /// The line of the name at its usual size, and of the text under it.
    public static let nameHeight: CGFloat = 34.0
    public static let textHeight: CGFloat = 20.0
    /// The gifts' own places: no bubble there is larger than this many points across.
    private static let rowPitch: CGFloat = 46.0

    public let avatarCenter: CGPoint
    public let isAvatarHidden: Bool
    public let nameScale: CGFloat
    public let nameY: CGFloat
    public let textY: CGFloat
    /// The bottom of the usual header's texts: what stands under them does not move.
    public let bottom: CGFloat
    private let side: AstraPlusLayout.Side?
    private let textMinX: CGFloat
    private let textMaxX: CGFloat
    private let minX: CGFloat
    private let maxX: CGFloat
    private let avatarY: CGFloat

    /// Nil: the parts stand as usual. `nameWidth` is the name's with its icons at the usual size. `lift`: how far up a name
    /// without an avatar may go.
    public init?(layout: AstraPlusLayout?, minX: CGFloat, maxX: CGFloat, avatarY: CGFloat, nameWidth: CGFloat, hasGifts: Bool, lift: CGFloat = 40.0) {
        guard let layout, let avatar = layout.avatarStyle else {
            return nil
        }
        self.minX = minX
        self.maxX = maxX
        self.avatarY = avatarY
        self.bottom = avatarY + 114.0
        let margin: CGFloat = 20.0
        // Between the avatar's centre and the header's edge, with room for its frame.
        let avatarInset: CGFloat = 72.0
        switch avatar {
        case .hidden:
            self.isAvatarHidden = true
            self.avatarCenter = CGPoint(x: (minX + maxX) / 2.0, y: avatarY)
            self.side = layout.nameSide
            self.textMinX = minX + margin
            self.textMaxX = maxX - margin
            self.nameScale = AstraPlusHeaderPlaces.scale(nameWidth: nameWidth, available: maxX - minX - margin * 2.0, max: 1.43)
            self.nameY = avatarY + 76.0 - min(lift, hasGifts ? 8.0 : 40.0)
        case .left, .right:
            self.isAvatarHidden = false
            self.avatarCenter = CGPoint(x: avatar == .left ? minX + avatarInset : maxX - avatarInset, y: avatarY + 40.0)
            self.side = avatar == .left ? .left : .right
            let textInset = avatarInset + 50.0 + 20.0
            self.textMinX = minX + (avatar == .left ? textInset : 16.0)
            self.textMaxX = maxX - (avatar == .left ? 16.0 : textInset)
            self.nameScale = AstraPlusHeaderPlaces.scale(nameWidth: nameWidth, available: self.textMaxX - self.textMinX, max: 1.0)
            // The gifts stand under the texts, else the texts are level with the avatar.
            self.nameY = avatarY + (hasGifts ? 10.0 : 29.0)
        }
        self.textY = self.nameY + AstraPlusHeaderPlaces.nameHeight / 2.0 * self.nameScale + 1.0 + AstraPlusHeaderPlaces.textHeight / 2.0
    }

    private static func scale(nameWidth: CGFloat, available: CGFloat, max maxScale: CGFloat) -> CGFloat {
        return min(maxScale, max(0.5, available / max(1.0, nameWidth)))
    }

    /// The middle of a line `width` wide on the name's side.
    public func centerX(width: CGFloat) -> CGFloat {
        switch self.side {
        case .left:
            return self.textMinX + width / 2.0
        case .right:
            return self.textMaxX - width / 2.0
        case nil:
            return (self.textMinX + self.textMaxX) / 2.0
        }
    }

    /// How much a line `width` wide shrinks to fit beside the avatar.
    public func fit(width: CGFloat) -> CGFloat {
        return min(1.0, (self.textMaxX - self.textMinX) / max(1.0, width))
    }

    /// What the gifts keep off.
    public func textRect(nameWidth: CGFloat, textWidth: CGFloat) -> CGRect {
        let width = max(nameWidth * self.nameScale, textWidth * self.fit(width: textWidth))
        let top = self.nameY - AstraPlusHeaderPlaces.nameHeight / 2.0 * self.nameScale
        // Nothing fits between a name without an avatar and what stands under it.
        let bottom = self.isAvatarHidden ? self.avatarY + 1000.0 : self.textY + AstraPlusHeaderPlaces.textHeight / 2.0
        return CGRect(x: self.centerX(width: width) - width / 2.0, y: top, width: width, height: bottom - top)
    }

    /// Where the gifts in a row, or the one gift, stand: their middles and radii. Nil: they go round the avatar.
    public static func gifts(_ style: AstraPlusLayout.Gifts?, places: AstraPlusHeaderPlaces?, count: Int, minX: CGFloat, maxX: CGFloat, avatarY: CGFloat) -> [(center: CGPoint, radius: CGFloat)]? {
        guard let style, count > 0 else {
            return nil
        }
        let middle = (minX + maxX) / 2.0
        switch style {
        case .hidden:
            return []
        case .one:
            guard let places else {
                // Under the buttons in the corner.
                return [(CGPoint(x: middle + 100.0, y: avatarY + 22.0), 30.0)]
            }
            if places.isAvatarHidden {
                return [(CGPoint(x: middle, y: avatarY - 6.0), 36.0)]
            }
            return [(CGPoint(x: places.centerX(width: 56.0), y: avatarY + 83.0), 28.0)]
        case .row:
            guard let places else {
                // Half of them on each side of the avatar, the first ones nearest to it.
                let first: CGFloat = 50.0 + 6.0 + 8.0 + 19.0
                let perSide = (count + 1) / 2
                let room = middle - minX - first - 24.0
                let pitch = perSide > 1 ? min(rowPitch, room / CGFloat(perSide - 1)) : rowPitch
                return (0 ..< count).map { index in
                    let distance = first + CGFloat(index / 2) * pitch
                    return (CGPoint(x: middle + (index % 2 == 0 ? -distance : distance), y: avatarY + 6.0), min(19.0, pitch / 2.25))
                }
            }
            let available = places.textMaxX - places.textMinX
            let pitch = min(rowPitch, available / CGFloat(count))
            let width = pitch * CGFloat(count)
            let start = places.centerX(width: width) - width / 2.0 + pitch / 2.0
            let y = places.isAvatarHidden ? avatarY - 1.0 : avatarY + 76.0
            return (0 ..< count).map { index in
                return (CGPoint(x: start + CGFloat(index) * pitch, y: y), min(places.isAvatarHidden ? 20.0 : 18.0, pitch / 2.25))
            }
        }
    }
}
