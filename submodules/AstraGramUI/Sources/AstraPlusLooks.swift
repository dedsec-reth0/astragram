import Foundation
import UIKit
import Display
import TelegramCore
import AccountContext
import EmojiStatusComponent

/// AstraGram: Plus's drawings, shared by the Plus screen's preview and the profiles.

/// A frame's colours all the way round: the first one again at the end, so the ring has no seam.
func astraPlusFrameColors(_ style: AstraPlusFrame) -> [UIColor] {
    let colors = style.colors.map { UIColor(rgb: $0) }
    if style == .comet {
        // The tail grows to a bright head, and the head ends at once.
        return [colors[0].withAlphaComponent(0.0), colors[0].withAlphaComponent(0.15), colors[1].withAlphaComponent(0.8), colors[2], colors[0].withAlphaComponent(0.0)]
    }
    return colors + colors.prefix(1)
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
            self.gradientLayer.colors = astraPlusFrameColors(style).map { $0.cgColor }
            self.gradientLayer.locations = style == .comet ? [0.0, 0.45, 0.75, 0.97, 1.0] : nil
            self.gradientLayer.removeAnimation(forKey: "turn")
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
        animation.duration = self.current == .comet ? 2.6 : 9.0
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

/// Said before the account is disconnected from the server: the payments of Plus are Telegram's and go on. Empty without Plus.
func astraPlusKeepsText(accountPeerId: EnginePeer.Id, isRussian: Bool) -> String {
    guard AstraPlus.isActive(accountPeerId: accountPeerId) else {
        return ""
    }
    return isRussian
        ? "\n\nМесячная подписка AstraGram Plus не отменится и продолжит списывать звёзды. Отключите её заранее на экране AstraGram Plus или в Telegram: «Мои звёзды»."
        : "\n\nA monthly AstraGram Plus subscription is not canceled and keeps taking Stars. Turn it off first on the AstraGram Plus screen or in Telegram: My Stars."
}

// MARK: - The name

/// The font a name is written in, sized so that all of them look about as big as the usual one of `size`.
public func astraPlusFont(_ font: AstraPlusLayout.Font, size: CGFloat) -> UIFont {
    switch font {
    case .wide:
        if #available(iOS 16.0, *) {
            return UIFont.systemFont(ofSize: size * 0.86, weight: .bold, width: .expanded)
        }
        return Font.bold(size)
    case .poster:
        if #available(iOS 16.0, *) {
            return UIFont.systemFont(ofSize: size * 1.16, weight: .black, width: .compressed)
        }
        return Font.with(size: size, weight: .heavy)
    case .hand:
        return UIFont(name: "AstraHand-Regular", size: size * 1.24) ?? Font.with(size: size, design: .round, weight: .semibold)
    case .book:
        return Font.with(size: size, design: .serif, weight: .semibold, traits: .italic)
    case .pixel:
        return UIFont(name: "AstraPixel-Regular", size: size * 0.66) ?? Font.with(size: size, design: .monospace, weight: .bold)
    }
}

/// Shows a name as its owner chose. `rect` is the text in `layer`; what stands beside it (the badges) comes with it.
/// Nothing moves when the system asks for less motion.
public func astraPlayNameEntrance(_ entrance: AstraPlusLayout.Entrance, on layer: CALayer, text: NSAttributedString, rect: CGRect) {
    astraStopNameEntrance(on: layer)
    guard !UIAccessibility.isReduceMotionEnabled, text.length > 0, rect.width > 1.0 else {
        return
    }
    switch entrance {
    case .up, .drop:
        let shift = CASpringAnimation(keyPath: "transform.translation.y")
        shift.fromValue = entrance == .up ? 36.0 : -70.0
        shift.toValue = 0.0
        shift.mass = 1.0
        shift.stiffness = entrance == .up ? 140.0 : 210.0
        shift.damping = entrance == .up ? 18.0 : 11.0
        shift.duration = shift.settlingDuration
        layer.add(shift, forKey: "astraEntranceShift")
        let fade = CABasicAnimation(keyPath: "opacity")
        fade.fromValue = 0.0
        fade.toValue = 1.0
        fade.duration = 0.3
        layer.add(fade, forKey: "astraEntranceFade")
    case .type:
        // Letter by letter: the widths of the text up to each.
        var widths: [CGFloat] = [0.0]
        let string = text.string as NSString
        var location = 0
        while location < string.length {
            location = NSMaxRange(string.rangeOfComposedCharacterSequence(at: location))
            widths.append(min(rect.width, text.attributedSubstring(from: NSRange(location: 0, length: location)).size().width))
        }
        // The cursor waits a moment before the first letter and after the last one.
        let letter = min(0.09, 1.5 / Double(widths.count))
        let wait = 0.35
        let duration = wait + letter * Double(widths.count)
        var times: [NSNumber] = [0.0]
        for index in 1 ..< widths.count {
            times.append(NSNumber(value: (wait + letter * Double(index - 1)) / duration))
        }
        // A discrete animation has one time more than values.
        times.append(1.0)

        // Its left edge leaves room for a mark before the name.
        let room: CGFloat = 60.0
        let mask = CALayer()
        mask.name = "astraEntrance"
        mask.backgroundColor = UIColor.white.cgColor
        mask.anchorPoint = CGPoint(x: 0.0, y: 0.5)
        mask.position = CGPoint(x: rect.minX - room, y: rect.midY)
        mask.bounds = CGRect(x: 0.0, y: 0.0, width: room + rect.width + 400.0, height: rect.height + 40.0)
        let cursor = CALayer()
        cursor.name = "astraEntranceCursor"
        cursor.backgroundColor = (text.attribute(.foregroundColor, at: 0, effectiveRange: nil) as? UIColor ?? .white).cgColor
        cursor.cornerRadius = 1.0
        cursor.bounds = CGRect(x: 0.0, y: 0.0, width: 2.5, height: rect.height * 0.76)
        cursor.position = CGPoint(x: rect.maxX + 4.0, y: rect.midY)
        cursor.opacity = 0.0

        let typed = CAKeyframeAnimation(keyPath: "bounds.size.width")
        typed.values = widths.map { NSNumber(value: Double(room + $0 + 6.0)) }
        typed.keyTimes = times
        typed.calculationMode = .discrete
        typed.duration = duration
        let moved = CAKeyframeAnimation(keyPath: "position.x")
        moved.values = widths.map { NSNumber(value: Double(rect.minX + $0 + 4.0)) }
        moved.keyTimes = times
        moved.calculationMode = .discrete
        moved.duration = duration
        let shown = CAKeyframeAnimation(keyPath: "opacity")
        shown.values = [1.0, 1.0, 0.0]
        shown.keyTimes = [0.0, 0.92, 1.0]
        shown.duration = duration

        CATransaction.begin()
        CATransaction.setDisableActions(true)
        CATransaction.setCompletionBlock({ [weak layer, weak mask, weak cursor] in
            cursor?.removeFromSuperlayer()
            if let layer, let mask, layer.mask === mask {
                layer.mask = nil
            }
        })
        layer.mask = mask
        layer.addSublayer(cursor)
        mask.add(typed, forKey: "typed")
        cursor.add(moved, forKey: "moved")
        cursor.add(shown, forKey: "shown")
        CATransaction.commit()
    }
}

/// Nothing of the name shows until `astraPlayNameEntrance` or `astraStopNameEntrance`.
public func astraPrepareNameEntrance(on layer: CALayer) {
    let mask = CALayer()
    mask.name = "astraEntrance"
    layer.mask = mask
}

public func astraStopNameEntrance(on layer: CALayer) {
    if layer.mask?.name == "astraEntrance" {
        layer.mask = nil
    }
    for sublayer in layer.sublayers ?? [] where sublayer.name == "astraEntranceCursor" {
        sublayer.removeFromSuperlayer()
    }
    layer.removeAnimation(forKey: "astraEntranceShift")
    layer.removeAnimation(forKey: "astraEntranceFade")
}
