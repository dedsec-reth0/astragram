import Foundation
import UIKit
import Display
import TelegramCore

/// AstraGram Plus in a chat: the photo or the clip behind the messages, and the words that burst into emoji.

/// Lies over the chat's wallpaper, under its messages. Takes no touches.
public final class AstraPlusChatBackgroundView: UIView {
    private let mediaView: AstraPlusMediaView

    override public init(frame: CGRect) {
        self.mediaView = AstraPlusMediaView(frame: CGRect(origin: CGPoint(), size: frame.size), isInChat: true)

        super.init(frame: frame)

        self.isUserInteractionEnabled = false
        self.accessibilityElementsHidden = true
        self.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        self.addSubview(self.mediaView)
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    public func update(media: AstraPlusMedia) {
        var media = media
        // The part chosen for a profile's header says nothing of a whole screen.
        media.crop = nil
        self.mediaView.update(media: media)
    }

    override public func layoutSubviews() {
        super.layoutSubviews()

        self.mediaView.frame = self.bounds
    }
}

/// A handful of emoji thrown up from the input panel: they fall, come to rest on it and fade. Goes by itself.
public final class AstraWordBurstView: UIView {
    private static let count = 22
    private static let duration: Double = 2.4
    private static let fadeDuration: Double = 0.5

    private var animator: UIDynamicAnimator?

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override public init(frame: CGRect) {
        super.init(frame: frame)

        self.isUserInteractionEnabled = false
        self.accessibilityElementsHidden = true
        self.clipsToBounds = true
    }

    /// `ground`: the distance from the bottom of `container` to the input panel's top. `isOutgoing`: from the right side,
    /// where the message stands. Nil with Reduce Motion.
    @discardableResult
    public static func show(emoji: String, in container: UIView, above sibling: UIView, ground: CGFloat, isOutgoing: Bool) -> AstraWordBurstView? {
        guard !UIAccessibility.isReduceMotionEnabled, container.window != nil, let image = astraSymbolImage(emoji) else {
            return nil
        }
        let view = AstraWordBurstView(frame: container.bounds)
        container.insertSubview(view, aboveSubview: sibling)
        view.start(image: UIImage(cgImage: image), ground: ground, isOutgoing: isOutgoing)
        return view
    }

    private func start(image: UIImage, ground: CGFloat, isOutgoing: Bool) {
        let size = self.bounds.size
        let floor = max(100.0, size.height - ground)
        let animator = UIDynamicAnimator(referenceView: self)
        let gravity = UIGravityBehavior()
        gravity.magnitude = 1.1
        let collision = UICollisionBehavior()
        // Started in one place, they would push each other apart at once.
        collision.collisionMode = .boundaries
        // The walls go on above the screen: what flies out at the top comes back.
        collision.addBoundary(withIdentifier: "floor" as NSString, from: CGPoint(x: -200.0, y: floor), to: CGPoint(x: size.width + 200.0, y: floor))
        collision.addBoundary(withIdentifier: "left" as NSString, from: CGPoint(x: 0.0, y: floor), to: CGPoint(x: 0.0, y: -size.height * 2.0))
        collision.addBoundary(withIdentifier: "right" as NSString, from: CGPoint(x: size.width, y: floor), to: CGPoint(x: size.width, y: -size.height * 2.0))
        let body = UIDynamicItemBehavior()
        body.elasticity = 0.45
        body.friction = 0.6
        body.angularResistance = 0.8

        // High enough to cross most of the screen, whatever its height.
        let lift = sqrt(max(200.0, floor * 0.75) * 2.0 * 1100.0)
        for _ in 0 ..< AstraWordBurstView.count {
            let side = CGFloat.random(in: 22.0 ... 42.0)
            let x = isOutgoing ? size.width - CGFloat.random(in: 40.0 ... 110.0) : CGFloat.random(in: 40.0 ... 110.0)
            let item = UIImageView(image: image)
            item.contentMode = .scaleAspectFit
            item.frame = CGRect(x: x - side / 2.0, y: floor - side - CGFloat.random(in: 4.0 ... 60.0), width: side, height: side)
            self.addSubview(item)
            gravity.addItem(item)
            collision.addItem(item)
            body.addItem(item)
            let across = CGFloat.random(in: -60.0 ... 260.0)
            body.addLinearVelocity(CGPoint(x: isOutgoing ? -across : across, y: -lift * CGFloat.random(in: 0.55 ... 1.0)), for: item)
            body.addAngularVelocity(CGFloat.random(in: -5.0 ... 5.0), for: item)
            // The animator owns the transform, so they only fade in.
            item.alpha = 0.0
            UIView.animate(withDuration: 0.12, animations: {
                item.alpha = 1.0
            })
        }
        animator.addBehavior(gravity)
        animator.addBehavior(collision)
        animator.addBehavior(body)
        self.animator = animator

        UIView.animate(withDuration: AstraWordBurstView.fadeDuration, delay: AstraWordBurstView.duration, options: [], animations: {
            self.alpha = 0.0
        }, completion: { [weak self] _ in
            self?.animator?.removeAllBehaviors()
            self?.animator = nil
            self?.removeFromSuperview()
        })
    }
}
