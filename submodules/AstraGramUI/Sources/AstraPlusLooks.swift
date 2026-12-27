import Foundation
import UIKit
import Display
import TelegramCore
import AccountContext

/// AstraGram: Plus's drawings, shared by the Plus screen's preview and the profiles.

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

/// The ring of an avatar's frame. It turns slowly unless the system asks for less motion.
public final class AstraPlusFrameView: UIView {
    /// How far the ring stands from the avatar's edge.
    public static let outset: CGFloat = 6.0
    private static let lineWidth: CGFloat = 3.0

    private let gradientLayer = CAGradientLayer()
    private let ringLayer = CAShapeLayer()
    private var current: AstraPlusFrame?

    override public init(frame: CGRect) {
        super.init(frame: frame)

        self.isUserInteractionEnabled = false
        self.gradientLayer.type = .conic
        self.gradientLayer.startPoint = CGPoint(x: 0.5, y: 0.5)
        self.gradientLayer.endPoint = CGPoint(x: 0.5, y: 0.0)
        self.ringLayer.fillColor = nil
        self.ringLayer.strokeColor = UIColor.white.cgColor
        self.ringLayer.lineWidth = AstraPlusFrameView.lineWidth
        self.gradientLayer.mask = self.ringLayer
        self.layer.addSublayer(self.gradientLayer)
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override public func didMoveToWindow() {
        super.didMoveToWindow()

        // A layer outside a window loses its animations.
        self.updateMotion()
    }

    public func update(style: AstraPlusFrame) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        if self.current != style {
            self.current = style
            // The first colour again at the end, so the ring has no seam.
            let colors = style.colors + style.colors.prefix(1)
            self.gradientLayer.colors = colors.map { UIColor(rgb: $0).cgColor }
        }
        if self.gradientLayer.bounds.size != self.bounds.size {
            self.gradientLayer.bounds = CGRect(origin: CGPoint(), size: self.bounds.size)
            self.gradientLayer.position = CGPoint(x: self.bounds.midX, y: self.bounds.midY)
            self.ringLayer.frame = self.gradientLayer.bounds
            let inset = AstraPlusFrameView.lineWidth / 2.0
            self.ringLayer.path = UIBezierPath(ovalIn: self.gradientLayer.bounds.insetBy(dx: inset, dy: inset)).cgPath
        }
        CATransaction.commit()
        self.updateMotion()
    }

    private func updateMotion() {
        guard self.window != nil, !UIAccessibility.isReduceMotionEnabled else {
            self.gradientLayer.removeAnimation(forKey: "turn")
            return
        }
        if self.gradientLayer.animation(forKey: "turn") != nil {
            return
        }
        let animation = CABasicAnimation(keyPath: "transform.rotation.z")
        animation.fromValue = 0.0
        animation.toValue = 2.0 * CGFloat.pi
        animation.duration = 9.0
        animation.repeatCount = .infinity
        animation.isRemovedOnCompletion = false
        self.gradientLayer.add(animation, forKey: "turn")
    }
}

/// The badge swells a little every few seconds. Only the drawn layer moves, not its frame.
public func astraUpdatePlusBadgeMotion(_ layer: CALayer, isOn: Bool) {
    guard isOn, !UIAccessibility.isReduceMotionEnabled else {
        layer.removeAnimation(forKey: "astraPlus")
        return
    }
    if layer.animation(forKey: "astraPlus") != nil {
        return
    }
    let animation = CAKeyframeAnimation(keyPath: "transform.scale")
    animation.values = [1.0, 1.18, 0.96, 1.0, 1.0]
    animation.keyTimes = [0.0, 0.05, 0.1, 0.15, 1.0]
    animation.duration = 4.0
    animation.repeatCount = .infinity
    animation.isRemovedOnCompletion = false
    layer.add(animation, forKey: "astraPlus")
}

/// A tap on something Plus draws: the Plus screen where it is offered, or a word about it.
public func astraOpenPlusMark(context: AccountContext, push: (ViewController) -> Void) {
    if AstraPlus.isOffered(accountPeerId: context.account.peerId) {
        push(astraPlusController(context: context))
    } else {
        astraToast(context: context, AstraStrings(context.sharedContext.currentPresentationData.with { $0 }.strings).plusHas)
    }
}
