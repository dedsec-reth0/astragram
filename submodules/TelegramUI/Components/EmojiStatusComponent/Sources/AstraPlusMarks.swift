import Foundation
import UIKit
import Display
import SwiftSignalKit
import TelegramCore

/// Runs `colors` through the text, character by character. They are light, for a dark background: `brightness` deepens them.
public func astraApplyPlusColors(_ colors: [Int32], to text: NSMutableAttributedString, brightness: CGFloat = 1.0) {
    let colors = colors.map { UIColor(rgb: UInt32(bitPattern: $0)).withMultiplied(hue: 1.0, saturation: 1.0, brightness: brightness) }
    guard colors.count > 1, text.length > 0 else {
        return
    }
    let string = text.string as NSString
    var ranges: [NSRange] = []
    string.enumerateSubstrings(in: NSRange(location: 0, length: string.length), options: .byComposedCharacterSequences, using: { _, range, _, _ in
        ranges.append(range)
    })
    for (index, range) in ranges.enumerated() {
        let position = CGFloat(index) / CGFloat(max(1, ranges.count - 1)) * CGFloat(colors.count - 1)
        let first = min(colors.count - 2, Int(position))
        text.addAttribute(.foregroundColor, value: colors[first].mixedWith(colors[first + 1], alpha: position - CGFloat(first)), range: range)
    }
}

private let astraPlusBadgeColors: [Int32] = [0x8E5CF7, 0xFF5FA2, 0xFFB03A]

/// The Plus badge: a plus with a spark on a circle of the name's colours. Nothing like Telegram's own marks.
public func astraPlusBadgeImage(name: [Int32]?, size: CGFloat = 22.0) -> UIImage {
    let colors = (name ?? astraPlusBadgeColors).map { UIColor(rgb: UInt32(bitPattern: $0)) }
    // A name's colours are light, for dark backgrounds: a white plus needs them deeper.
    let fill = name == nil ? colors : colors.map { $0.withMultiplied(hue: 1.0, saturation: 1.15, brightness: 0.85) }
    return UIGraphicsImageRenderer(size: CGSize(width: size, height: size)).image { context in
        let bounds = CGRect(x: size * 0.08, y: size * 0.08, width: size * 0.84, height: size * 0.84)
        let context = context.cgContext
        context.saveGState()
        context.addEllipse(in: bounds)
        context.clip()
        if let gradient = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: fill.map { $0.cgColor } as CFArray, locations: nil) {
            context.drawLinearGradient(gradient, start: CGPoint(x: bounds.minX, y: bounds.minY), end: CGPoint(x: bounds.maxX, y: bounds.maxY), options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
        }
        context.restoreGState()
        context.setFillColor(UIColor.white.cgColor)
        let length = size * 0.44
        let width = size * 0.12
        context.addPath(UIBezierPath(roundedRect: CGRect(x: (size - length) / 2.0, y: (size - width) / 2.0, width: length, height: width), cornerRadius: width / 2.0).cgPath)
        context.addPath(UIBezierPath(roundedRect: CGRect(x: (size - width) / 2.0, y: (size - length) / 2.0, width: width, height: length), cornerRadius: width / 2.0).cgPath)
        context.fillPath()
        // The spark: a star of four rays.
        let center = CGPoint(x: size * 0.71, y: size * 0.29)
        let ray = size * 0.12
        let spark = UIBezierPath()
        spark.move(to: CGPoint(x: center.x, y: center.y - ray))
        for corner in [CGPoint(x: center.x + ray, y: center.y), CGPoint(x: center.x, y: center.y + ray), CGPoint(x: center.x - ray, y: center.y), CGPoint(x: center.x, y: center.y - ray)] {
            spark.addQuadCurve(to: corner, controlPoint: center)
        }
        context.addPath(spark.cgPath)
        context.fillPath()
    }
}

private let astraPlusBadgeImages = Atomic<[[Int32]: UIImage]>(value: [:])

public extension EmojiStatusComponent {
    /// AstraGram: the Plus badge, one image for the same colours, so that rows do not draw it again.
    static func astraPlusImage(name: [Int32]?) -> UIImage {
        let key = name ?? []
        if let image = astraPlusBadgeImages.with({ $0[key] }) {
            return image
        }
        let image = astraPlusBadgeImage(name: name, size: 20.0)
        let _ = astraPlusBadgeImages.modify { current in
            var current = current.count < 64 ? current : [:]
            current[key] = image
            return current
        }
        return image
    }
}

public extension EmojiStatusComponent.Content {
    /// AstraGram: the mark beside the name of a user who uses AstraGram: the Plus badge of those who wear it, or the
    /// star (`astraGram`). nil: the user has neither. One's own Plus only with `showsOwn`: one's own chat is Saved Messages.
    static func astraMark(peer: EnginePeer, accountPeerId: EnginePeer.Id, showsOwn: Bool = false) -> EmojiStatusComponent.Content? {
        if peer.isScam || peer.isFake {
            return nil
        }
        if showsOwn || peer.id != accountPeerId, let look = AstraPlus.nameLook(peerId: peer.id, accountPeerId: accountPeerId), look.hasBadge {
            return .astraPlus(name: look.name)
        }
        return peer.astraUsesAstraGram ? .astraGram : nil
    }

    /// AstraGram: the Plus badge.
    static func astraPlus(name: [Int32]?) -> EmojiStatusComponent.Content {
        return .image(image: EmojiStatusComponent.astraPlusImage(name: name), tintColor: nil)
    }
}

/// AstraGram: a name in a list in the colours of its owner's Plus, or as it was.
public func astraPlusTitle(_ title: NSAttributedString, peer: EnginePeer, accountPeerId: EnginePeer.Id, isDark: Bool) -> NSAttributedString {
    guard !peer.isScam, !peer.isFake, let colors = AstraPlus.nameLook(peerId: peer.id, accountPeerId: accountPeerId)?.name else {
        return title
    }
    let title = NSMutableAttributedString(attributedString: title)
    astraApplyPlusColors(colors, to: title, brightness: isDark ? 1.0 : 0.68)
    return title
}
