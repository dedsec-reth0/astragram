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
