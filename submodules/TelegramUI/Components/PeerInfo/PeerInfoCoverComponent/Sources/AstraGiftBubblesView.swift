import Foundation
import UIKit
import Display
import TelegramCore
import AccountContext
import EmojiTextAttachmentView
import TextFormat

/// AstraGram: a profile's pinned gifts as jelly bubbles going round the avatar. They keep off the photo, the buttons and the
/// name: where there is less room they are smaller (`updatePath`, `updateLimits`). They can be pulled with a finger: a pulled bubble swells into a see-through lens and lets go with a spring.
/// Touching one tells the header (`touched`), which takes on the gift's colors; holding one opens it. While the
/// profile's music plays the bubbles pulse and glow on the beat, and every few bars the header moves on to the next
/// gift's colors, as a light flickering behind the avatar. A ring around the avatar glows in the bubbles' colors.
final class AstraGiftBubblesView: UIView, UIGestureRecognizerDelegate {
    struct Item {
        let id: AnyHashable
        let gift: ProfileGiftsContext.State.StarGift
    }

    private final class Bubble {
        let id: AnyHashable
        var gift: ProfileGiftsContext.State.StarGift
        let view: AstraGiftBubbleView
        /// The bubble's own resting size (they differ, as in the concept).
        /// A share of the middle size (`AstraGiftBubblesView.radius`).
        let sizeFactor: CGFloat
        var baseRadius: CGFloat {
            return AstraGiftBubblesView.radius * self.sizeFactor
        }
        /// Of a gift with a place given to it (`AstraGiftBubblesView.places`).
        var placeRadius: CGFloat?
        var restingRadius: CGFloat {
            return self.placeRadius ?? self.baseRadius
        }
        var home: CGPoint = .zero
        /// The resting place as distance and angle from the avatar: it turns slowly, so the bubbles swirl.
        var homeDistance: CGFloat = 0.0
        var homeAngle: CGFloat = 0.0
        var snapUntil: CGFloat = 0.0
        /// Its fixed place on the ring (evenly spread): the ring turns as one, so they never bunch up.
        var orbitSlot: CGFloat = 0.0
        var orbitRadius: CGFloat = 0.0
        /// The largest radius it may be drawn with where it is now: nothing covers it and it covers nothing.
        var limit: CGFloat = 0.0
        /// On the ring round the avatar: 1 is the nearest, in front of the photo, -1 the farthest, behind it.
        var depth: CGFloat = 0.0
        /// Where it was to be a moment ago, to keep up with its place on the way round.
        var lastTarget: CGPoint?
        /// Let go by a finger and flying back, over the avatar if need be.
        var isReturning = false
        /// The place given to it (`AstraGiftBubblesView.places`), from the avatar's centre.
        var rest: CGPoint = .zero
        /// Seconds on the way to the resting place; nil once there. Nothing pushes the bubble meanwhile (`step`).
        var homeTime: CGFloat?
        var inFront = false
        var position: CGPoint = .zero
        var velocity: CGPoint = .zero
        var radius: CGFloat
        var radiusVelocity: CGFloat = 0.0
        var targetRadius: CGFloat
        /// The squash of the jelly, a damped spring driven by the bubble's motion.
        var deform: CGPoint = .zero
        var deformVelocity: CGPoint = .zero
        let phase: CGFloat = CGFloat.random(in: 0.0 ..< 100.0)
        let speed: CGFloat = CGFloat.random(in: 0.6 ..< 1.1)
        /// A hair off the beat, so they do not move as one.
        var placed = false
        /// The beat's shockwave reaches it a moment later: the push it gets then, and when.
        var pendingKick: CGFloat = 0.0
        var pendingKickAt: CGFloat = .greatestFiniteMagnitude

        init(id: AnyHashable, gift: ProfileGiftsContext.State.StarGift, view: AstraGiftBubbleView, baseRadius: CGFloat) {
            self.id = id
            self.gift = gift
            self.view = view
            self.sizeFactor = baseRadius
            self.radius = 2.0
            self.targetRadius = AstraGiftBubblesView.radius * baseRadius
        }
    }

    /// The middle resting size: in the concept a bubble is about 0.4 of the avatar wide, an egg a bit taller than wide.
    static var radius: CGFloat { return AstraBubbleTuning.current.radius }
    static var eggHeight: CGFloat { return AstraBubbleTuning.current.eggHeight }
    static let pulledRadius: CGFloat = 86.0
    private static let sizeFactors: [CGFloat] = [1.25, 0.8, 1.05, 0.7, 1.15, 0.9, 0.78, 1.1, 0.85, 1.0]

    var touched: ((ProfileGiftsContext.State.StarGift) -> Void)?
    var opened: ((ProfileGiftsContext.State.StarGift) -> Void)?

    private var context: AccountContext?
    private var bubbles: [Bubble] = []
    private var avatarCenter: CGPoint = .zero
    private var avatarRadius: CGFloat = 45.0
    /// A frame round the avatar, as far as it reaches out of it: the bubbles go round the frame and pass behind it.
    var frameOutset: CGFloat = 0.0
    /// The avatar is over all the bubbles, so its frame is too.
    var isUnderAvatar: Bool = false
    private let frontAvatarMask = CAShapeLayer()
    private var area: CGRect = .zero
    /// Where the name starts: the bubbles pass above it.
    var nameTop: CGFloat?
    /// The profile is without its avatar: nothing covers the bubbles in the middle.
    var hasAvatar: Bool = true
    /// The gifts stand here, from the avatar's centre, and do not go round. Nil: they go round and find places themselves.
    var places: [(offset: CGPoint, radius: CGFloat)]?
    /// The header is not where the layout has it: the bubbles keep the way they have.
    var isScrolled: Bool = false
    /// The navigation buttons (and a side strip): the bubbles go round them.
    var keepOut: [CGRect] = []
    private var displayLink: CADisplayLink?
    private var time: CGFloat = 0.0

    private var musicPlaying = false
    private var musicTime: CGFloat = 0.0
    private var cycleIndex = 0
    private var beatEnergy: CGFloat = 0.0

    /// The screen's color, flowing slowly through the gifts' colors one after another (the header and the whole
    /// profile take it on). A touched bubble brings its color in.
    var tintChanged: ((UIColor) -> Void)?
    private var flowPosition: CGFloat = 0.0
    private var flowTarget: CGFloat?
    private var lastTint: UIColor?
    /// Seconds each gift's color stays (the change between them takes most of it).
    private static let flowPeriod: CGFloat = 3.2
    /// A snapshot of what is under the bubbles, for the lens of a pulled one.
    private var lensImage: CGImage?
    private var lensTime: CGFloat = -1.0
    private let ringContainer = CALayer()
    private let ringGlow = CAShapeLayer()
    private let ringGradient = CAGradientLayer()
    private let ringMask = CAShapeLayer()

    /// On a light profile the bubbles are clear soap bubbles; on a dark one, glowing neon jelly (as in the concept).
    private var soap = true
    private var dragged: Bubble?
    private let avatarMask = CAShapeLayer()
    /// AstraGram's own touch: on a strong beat a ripple runs out from the avatar in the carousel's tilted plane and
    /// knocks the bubbles one after another as it reaches them.
    private let shockContainer = CALayer()
    private let shockInner = CALayer()
    private let shockMask = CAShapeLayer()
    private let shockFade = CAGradientLayer()
    private var shockPool: [CAShapeLayer] = []
    private var shockIndex = 0
    private var lastShock: CGFloat = -10.0
    /// Bubbles behind the avatar (its circle cut out of them) and in front of it.
    private let backContainer = UIView()
    private let frontContainer = UIView()
    private static let orbitRadii: [CGFloat] = [1.3, 1.85, 1.5, 2.05, 1.38, 1.7, 1.95, 1.45, 1.6, 1.8]
    private weak var rotationHost: UIView?
    private var rotationRecognizer: UIPanGestureRecognizer?
    private var rotationLastX: CGFloat = 0.0
    private var rotationActive = false
    /// How far the ring of bubbles has turned.
    private var ringAngle: CGFloat = CGFloat.pi * 0.7
    /// Radians a second the bubbles keep turning after a swipe (it dies away).
    private var spin: CGFloat = 0.0
    /// The way round, from the avatar's centre, and how far along it each point is (1 is the whole way).
    private var path: [CGPoint] = []
    private var pathShares: [CGFloat] = []
    /// What the way was found for.
    private var pathKey: [CGFloat] = []
    /// The way is a ring seen a little from above: they pass in front of the photo and go back behind it.
    private var pathHasDepth = false
    /// The avatar stands in the middle: the way is a ring round it, over the photo's top too.
    private var pathIsRing = false
    /// How far from the avatar's frame the ring goes at its sides, and from the avatar's centre above and below it.
    private static let ringWidth: CGFloat = 52.0
    private static let ringTop: CGFloat = 62.0
    private static let ringBottom: CGFloat = 30.0
    /// The room the ring looks for between the avatar and the buttons.
    private static let ringRoom: CGFloat = 17.0
    /// How much bigger the nearest is than one at the side, and the farthest smaller.
    private static let depthSize: CGFloat = 0.16
    /// This far from its resting place a bubble is still on the way there.
    private static let homeTolerance: CGFloat = 4.0
    /// Seconds it may take to fly there; after that it is brought there straight.
    private static let homeTimeLimit: CGFloat = 2.0
    private var dragPoint: CGPoint = .zero
    private var dragStart: CGPoint = .zero
    private var dragMoved = false
    private var holdTimer: Foundation.Timer?
    private var disabledScrollViews: [UIScrollView] = []
    private let haptic = HapticFeedback()

    override init(frame: CGRect) {
        super.init(frame: frame)
        self.isMultipleTouchEnabled = false
        self.isExclusiveTouch = true

        self.ringGlow.fillColor = UIColor.clear.cgColor
        self.ringGlow.lineWidth = 3.0
        self.ringGlow.shadowOffset = .zero
        self.ringGlow.shadowRadius = 8.0
        self.ringGlow.shadowOpacity = 0.9
        self.ringContainer.addSublayer(self.ringGlow)
        self.ringGradient.type = .conic
        self.ringGradient.startPoint = CGPoint(x: 0.5, y: 0.5)
        self.ringGradient.endPoint = CGPoint(x: 0.5, y: 0.0)
        self.ringMask.fillColor = UIColor.clear.cgColor
        self.ringMask.strokeColor = UIColor.white.cgColor
        self.ringMask.lineWidth = 3.0
        self.ringGradient.mask = self.ringMask
        self.ringContainer.addSublayer(self.ringGradient)
        self.ringContainer.opacity = 0.0
        self.layer.addSublayer(self.ringContainer)
        for _ in 0 ..< 3 {
            let ring = CAShapeLayer()
            ring.fillColor = UIColor.clear.cgColor
            ring.strokeColor = UIColor.white.cgColor
            ring.lineWidth = 1.5
            ring.shadowColor = UIColor.white.cgColor
            ring.shadowOffset = .zero
            ring.shadowRadius = 5.0
            ring.shadowOpacity = 0.8
            ring.opacity = 0.0
            self.shockInner.addSublayer(ring)
            self.shockPool.append(ring)
        }
        // The avatar cut out of the ripple, and the ripple fading out softly above the name.
        self.shockMask.fillRule = .evenOdd
        self.shockInner.mask = self.shockMask
        self.shockFade.colors = [UIColor.white.cgColor, UIColor.white.cgColor, UIColor.white.withAlphaComponent(0.0).cgColor]
        self.shockContainer.addSublayer(self.shockInner)
        self.shockContainer.mask = self.shockFade
        self.layer.addSublayer(self.shockContainer)
        self.backContainer.isUserInteractionEnabled = false
        self.frontContainer.isUserInteractionEnabled = false
        self.addSubview(self.backContainer)
        self.addSubview(self.frontContainer)
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    deinit {
        self.displayLink?.invalidate()
        self.holdTimer?.invalidate()
    }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        self.updateDisplayLink()
    }

    private func updateDisplayLink() {
        if self.window != nil && !self.bubbles.isEmpty {
            if self.displayLink == nil {
                let link = CADisplayLink(target: AstraDisplayLinkTarget(self), selector: #selector(AstraDisplayLinkTarget.tick(_:)))
                link.preferredFrameRateRange = CAFrameRateRange(minimum: 30.0, maximum: 60.0, preferred: 60.0)
                link.add(to: .main, forMode: .common)
                self.displayLink = link
            }
        } else {
            self.displayLink?.invalidate()
            self.displayLink = nil
        }
    }

    /// The profile's music started or stopped: the beat follows it.
    func setMusicPlaying(_ playing: Bool) {
        guard self.musicPlaying != playing else {
            return
        }
        self.musicPlaying = playing
        if playing {
            self.musicTime = 0.0
        }
        // With music the bubbles light up as neon jelly and more of them come out; without, clear soap bubbles.
        if let (context, items, homes, avatarCenter, avatarRadius, area) = self.lastUpdate {
            self.update(context: context, items: items, homes: homes, avatarCenter: avatarCenter, avatarRadius: avatarRadius, area: area)
        }
    }

    private var lastUpdate: (AccountContext, [Item], [CGPoint], CGPoint, CGFloat, CGRect)?

    /// Lays the bubbles out around `avatarCenter`, with their resting places at `homes` (as many as there are items).
    func update(context: AccountContext, items: [Item], homes: [CGPoint], avatarCenter: CGPoint, avatarRadius: CGFloat, area: CGRect) {
        self.context = context
        self.lastUpdate = (context, items, homes, avatarCenter, avatarRadius, area)
        let soap = !self.musicPlaying
        let soapChanged = self.soap != soap
        self.soap = soap
        // As the header is scrolled or pulled down they go along with it, and do not lag behind over the texts. A longer
        // way is a new layout: they fly there.
        let moved = CGPoint(x: avatarCenter.x - self.avatarCenter.x, y: avatarCenter.y - self.avatarCenter.y)
        if hypot(moved.x, moved.y) < 60.0 {
            for bubble in self.bubbles where bubble !== self.dragged {
                bubble.position.x += moved.x
                bubble.position.y += moved.y
                if let last = bubble.lastTarget {
                    bubble.lastTarget = CGPoint(x: last.x + moved.x, y: last.y + moved.y)
                }
            }
        }
        self.avatarCenter = avatarCenter
        self.avatarRadius = avatarRadius
        self.area = area

        var next: [Bubble] = []
        for (index, item) in items.enumerated() {
            guard index < homes.count else {
                break
            }
            let bubble: Bubble
            if let current = self.bubbles.first(where: { $0.id == item.id }) {
                bubble = current
                if bubble.gift != item.gift || soapChanged {
                    bubble.view.soap = soap
                    bubble.gift = item.gift
                    bubble.view.update(context: context, gift: item.gift)
                }
            } else {
                let baseRadius = AstraGiftBubblesView.sizeFactors[index % AstraGiftBubblesView.sizeFactors.count]
                let view = AstraGiftBubbleView(frame: CGRect(origin: .zero, size: CGSize(width: AstraGiftBubblesView.radius * baseRadius * 2.0, height: AstraGiftBubblesView.radius * baseRadius * 2.0 * AstraGiftBubblesView.eggHeight)))
                view.soap = soap
                view.update(context: context, gift: item.gift)
                bubble = Bubble(id: item.id, gift: item.gift, view: view, baseRadius: baseRadius)
                self.backContainer.addSubview(view)
            }
            bubble.home = homes[index]
            bubble.homeDistance = sqrt(pow(homes[index].x - avatarCenter.x, 2.0) + pow(homes[index].y - avatarCenter.y, 2.0))
            bubble.homeAngle = atan2(homes[index].y - avatarCenter.y, homes[index].x - avatarCenter.x)
            if !bubble.placed {
                bubble.placed = true
                // Out of the avatar, as Telegram's gift icons come.
                bubble.position = avatarCenter
                bubble.velocity = CGPoint(x: (homes[index].x - avatarCenter.x) * 3.0, y: (homes[index].y - avatarCenter.y) * 3.0)
                bubble.snapUntil = self.time + 1.0
            }
            next.append(bubble)
        }
        for bubble in self.bubbles where !next.contains(where: { $0 === bubble }) {
            let view = bubble.view
            UIView.animate(withDuration: 0.25, animations: {
                view.alpha = 0.0
                view.transform = CGAffineTransform(scaleX: 0.01, y: 0.01)
            }, completion: { _ in
                view.removeFromSuperview()
            })
        }
        if next.count != self.bubbles.count || next.contains(where: { bubble in !self.bubbles.contains(where: { $0 === bubble }) }) {
            // Spread evenly round the ring, turned as the ring is now (they glide to their new places).
            for (index, bubble) in next.enumerated() {
                bubble.orbitSlot = CGFloat(index) * 2.0 * .pi / CGFloat(next.count)
            }
        }
        for (index, bubble) in next.enumerated() {
            let radius = self.places.flatMap { index < $0.count ? $0[index].radius : nil }
            if bubble.placeRadius != radius {
                bubble.placeRadius = radius
                if bubble !== self.dragged {
                    bubble.targetRadius = bubble.restingRadius
                }
            }
        }
        self.bubbles = next
        self.updateOrbits()
        self.updatePath()
        self.backContainer.frame = self.bounds
        self.frontContainer.frame = self.bounds
        self.updateAvatarMask()
        self.updateShockLayers()
        self.updateRing()
        self.updateDisplayLink()
        self.layoutBubbles()
    }

    /// The ring around the avatar, in the bubbles' colors (hidden over an expanded photo).
    private func updateRing() {
        let colors = self.bubbles.map { AstraGiftBubbleView.colors(gift: $0.gift).0 }
        let visible = false && !colors.isEmpty
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        if visible {
            let radius = self.avatarRadius + 1.5
            let frame = CGRect(x: self.avatarCenter.x - radius - 20.0, y: self.avatarCenter.y - radius - 20.0, width: (radius + 20.0) * 2.0, height: (radius + 20.0) * 2.0)
            self.ringContainer.frame = frame
            let path = UIBezierPath(ovalIn: CGRect(x: 20.0, y: 20.0, width: radius * 2.0, height: radius * 2.0)).cgPath
            self.ringGlow.frame = self.ringContainer.bounds
            self.ringGlow.path = path
            self.ringGlow.strokeColor = colors[0].withAlphaComponent(0.6).cgColor
            self.ringGlow.shadowColor = colors[0].withMultipliedBrightnessBy(1.3).cgColor
            self.ringGradient.frame = self.ringContainer.bounds
            self.ringMask.frame = self.ringContainer.bounds
            self.ringMask.path = path
            var gradientColors = colors.map { $0.withMultipliedBrightnessBy(1.35).cgColor }
            if gradientColors.count == 1 {
                gradientColors.append(UIColor.white.withAlphaComponent(0.8).cgColor)
            }
            gradientColors.append(gradientColors[0])
            self.ringGradient.colors = gradientColors
            if self.ringContainer.animation(forKey: "spin") == nil {
                let spin = CABasicAnimation(keyPath: "transform.rotation.z")
                spin.fromValue = 0.0
                spin.toValue = CGFloat.pi * 2.0
                spin.duration = 9.0
                spin.repeatCount = .infinity
                self.ringGradient.add(spin, forKey: "spin")
            }
        }
        self.ringContainer.isHidden = !visible
        CATransaction.commit()
    }

    fileprivate func tick(_ link: CADisplayLink) {
        // Invisible (the header collapsed or the photo expanded): no physics and no lens capture. Time stands still
        // meanwhile, so the bubbles resume without a jump and the lens is retaken on the first visible frame.
        guard !self.isHidden, self.alpha > 0.01, self.layer.opacity > 0.01 else {
            return
        }
        let dt = CGFloat(min(1.0 / 30.0, max(1.0 / 120.0, link.targetTimestamp - link.timestamp)))
        self.time += dt
        // shortcut: the picture under the bubbles is retaken 5 times a second, not every frame (cost); a faster
        // moving header (a video avatar) shows through a little behind.
        if self.time - self.lensTime > 0.2 || self.lensImage == nil {
            self.lensTime = self.time
            self.captureLens()
            if AstraBubbleTuning.reload() {
                self.updateOrbits()
                self.updateShockLayers()
                for bubble in self.bubbles {
                    if bubble !== self.dragged {
                        bubble.targetRadius = bubble.restingRadius
                    }
                    if let context = self.context {
                        bubble.view.update(context: context, gift: bubble.gift)
                    }
                    bubble.view.setNeedsLayout()
                }
            }
        }
        self.updateBeat(dt: dt)
        self.step(dt: dt)
        self.layoutBubbles()
    }

    /// A beat of the music (found in its loudness): the bubbles jump and glow, and the ring gets a push.
    func beat(strength: CGFloat) {
        self.beatKick = max(self.beatKick, 0.55 + 0.45 * strength)
        self.spin += (self.spin >= 0.0 ? 1.0 : -1.0) * (0.35 + 0.5 * strength)
        let shock = strength > 0.3 && self.time - self.lastShock > 0.55 && self.beatEnergy > 0.2 && !self.shockPool.isEmpty && self.avatarRadius > 10.0 && self.avatarRadius < 80.0 && self.hasAvatar && self.places == nil
        // With a shockwave most of the push comes when the wave reaches each bubble.
        let now: CGFloat = shock ? (1.0 + 1.5 * strength) : (2.0 + 3.0 * strength)
        for bubble in self.bubbles where bubble !== self.dragged {
            bubble.radiusVelocity += bubble.baseRadius * now
        }
        if shock {
            self.lastShock = self.time
            self.launchShock(strength: strength)
        }
    }

    private static let shockMaxScale: CGFloat = 2.6
    private static let shockDuration: CGFloat = 0.8

    private func launchShock(strength: CGFloat) {
        let ring = self.shockPool[self.shockIndex % self.shockPool.count]
        self.shockIndex += 1
        let base = self.lastTint ?? UIColor.white
        let color = (self.soap ? base.withMultipliedBrightnessBy(1.2) : base.mixedWith(.white, alpha: 0.6)).cgColor
        let maxScale = AstraGiftBubblesView.shockMaxScale * AstraBubbleTuning.current.orbitScale
        let duration = AstraGiftBubblesView.shockDuration
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        ring.strokeColor = color
        ring.shadowColor = color
        CATransaction.commit()
        let scale = CABasicAnimation(keyPath: "transform.scale")
        scale.fromValue = 1.0
        scale.toValue = maxScale
        let opacity = CAKeyframeAnimation(keyPath: "opacity")
        opacity.values = [0.0, Float(min(1.0, 0.5 + 0.4 * strength) * self.beatEnergy), 0.0]
        opacity.keyTimes = [0.0, 0.1, 1.0]
        let width = CABasicAnimation(keyPath: "lineWidth")
        width.fromValue = 2.5 + 2.0 * strength
        width.toValue = 0.4
        let group = CAAnimationGroup()
        group.animations = [scale, opacity, width]
        group.duration = Double(duration)
        group.timingFunction = CAMediaTimingFunction(controlPoints: 0.15, 0.6, 0.35, 1.0)
        ring.add(group, forKey: "shock")
        // The wave reaches a bubble when its scaled radius passes the bubble's orbit (on the curve above, roughly).
        for bubble in self.bubbles where bubble !== self.dragged {
            let reach = max(0.0, min(1.0, (bubble.orbitRadius - self.avatarRadius) / (self.avatarRadius * (maxScale - 1.0))))
            bubble.pendingKickAt = self.time + duration * pow(reach, 1.6)
            bubble.pendingKick = bubble.baseRadius * (1.5 + 2.5 * strength)
        }
    }

    /// The ripple's rings sit on the avatar in the carousel's tilted plane; they show outside the avatar and above
    /// the name.
    private func updateShockLayers() {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        self.shockContainer.frame = self.bounds
        self.shockInner.frame = self.bounds
        self.shockMask.frame = self.bounds
        self.shockFade.frame = self.bounds
        let r = self.avatarRadius
        let height = max(1.0, self.bounds.height)
        self.shockFade.locations = [0.0, NSNumber(value: Double(min(0.98, (self.avatarCenter.y + r * 0.45) / height))), NSNumber(value: Double(min(1.0, (self.avatarCenter.y + r * 1.2) / height)))]
        let path = UIBezierPath(rect: self.bounds.insetBy(dx: -400.0, dy: -400.0))
        path.append(UIBezierPath(ovalIn: CGRect(x: self.avatarCenter.x - r, y: self.avatarCenter.y - r, width: r * 2.0, height: r * 2.0)))
        self.shockMask.path = path.cgPath
        let tilt = AstraBubbleTuning.current.orbitTilt
        let oval = UIBezierPath(ovalIn: CGRect(x: -r, y: -r * tilt, width: r * 2.0, height: r * 2.0 * tilt)).cgPath
        for ring in self.shockPool {
            ring.bounds = CGRect(x: -r, y: -r * tilt, width: r * 2.0, height: r * 2.0 * tilt)
            ring.position = self.avatarCenter
            ring.path = oval
        }
        CATransaction.commit()
    }

    /// The pulse after a beat, fading out until the next one.
    private var beatKick: CGFloat = 0.0

    private func updateBeat(dt: CGFloat) {
        if self.musicPlaying {
            self.musicTime += dt
            self.beatEnergy = min(1.0, self.beatEnergy + dt * 2.0)
        } else {
            self.beatEnergy = max(0.0, self.beatEnergy - dt * 1.5)
        }
        self.beatKick *= exp(-dt * 6.0)
        let kick = self.beatEnergy * self.beatKick
        self.ringContainer.opacity = Float(0.55 + 0.45 * kick)
    }

    /// The flowing color: it rests on each gift's color, then glides on to the next one.
    private func updateFlow(dt: CGFloat) {
        let count = self.bubbles.count
        guard count > 0 else {
            return
        }
        if let target = self.flowTarget {
            // A touched bubble: the flow hurries to its color.
            let delta = target - self.flowPosition
            if abs(delta) < 0.01 {
                self.flowPosition = target
                self.flowTarget = nil
            } else {
                self.flowPosition += delta * min(1.0, dt * 4.0)
            }
        } else if count > 1 {
            self.flowPosition += dt / AstraGiftBubblesView.flowPeriod
        }
        let whole = floor(self.flowPosition)
        let fraction = self.flowPosition - whole
        // Rest for the first half, glide (smoothly) for the second.
        let t = max(0.0, (fraction - 0.45) / 0.55)
        let eased = t * t * (3.0 - 2.0 * t)
        let index = ((Int(whole) % count) + count) % count
        let from = AstraGiftBubbleView.flowColor(gift: self.bubbles[index].gift)
        let to = AstraGiftBubbleView.flowColor(gift: self.bubbles[(index + 1) % count].gift)
        let color = from.mixedWith(to, alpha: eased)
        if let last = self.lastTint, astraColorsClose(last, color) {
            return
        }
        self.lastTint = color
        self.tintChanged?(color)
    }

    private func step(dt: CGFloat) {
        // They go round all the time, quicker with music.
        let tuning = AstraBubbleTuning.current
        if !self.rotationActive && self.dragged == nil {
            self.ringAngle += (self.musicPlaying ? tuning.orbitSpeedMusic : tuning.orbitSpeed) * dt
        }
        if abs(self.spin) > 0.25 {
            self.turn(by: self.spin * dt)
            self.spin *= exp(-dt * 2.6)
        } else {
            self.spin = 0.0
        }
        for bubble in self.bubbles {
            var force = CGPoint.zero
            if bubble === self.dragged {
                bubble.homeTime = nil
                bubble.lastTarget = nil
                // Follows the finger through a stiff spring, so it lags a little and wobbles.
                // Held above the finger, so the finger never covers it (the bigger it grows, the higher).
                let lift = self.dragMoved ? bubble.radius * AstraGiftBubblesView.eggHeight + 16.0 : 0.0
                force.x += (self.dragPoint.x - bubble.position.x) * 260.0 - bubble.velocity.x * 22.0
                force.y += (self.dragPoint.y - lift - bubble.position.y) * 260.0 - bubble.velocity.y * 22.0
            } else {
                if self.time >= bubble.pendingKickAt {
                    // The shockwave reaches it: it swells and is thrown a little outwards.
                    bubble.radiusVelocity += bubble.pendingKick
                    let dx = bubble.position.x - self.avatarCenter.x, dy = bubble.position.y - self.avatarCenter.y
                    let length = max(1.0, sqrt(dx * dx + dy * dy))
                    bubble.velocity.x += dx / length * 60.0
                    bubble.velocity.y += dy / length * 60.0
                    bubble.pendingKickAt = .greatestFiniteMagnitude
                }
                let t = self.time * bubble.speed + bubble.phase
                let target: CGPoint
                if self.places != nil {
                    target = CGPoint(x: self.avatarCenter.x + bubble.rest.x + sin(t * 0.9) * 1.5, y: self.avatarCenter.y + bubble.rest.y + sin(t * 0.7 + 1.0) * 1.5)
                    // Past the others, the buttons and the avatar: pushed by them on the way it would get stuck between
                    // them. Its place is clear of them all. A held bubble does shove the rest aside, until it is let go.
                    if self.dragged == nil && hypot(target.x - bubble.position.x, target.y - bubble.position.y) > AstraGiftBubblesView.homeTolerance {
                        let time = (bubble.homeTime ?? 0.0) + dt
                        bubble.homeTime = time
                        if time > AstraGiftBubblesView.homeTimeLimit {
                            bubble.velocity = .zero
                            bubble.position.x += (target.x - bubble.position.x) * min(1.0, dt * 6.0)
                            bubble.position.y += (target.y - bubble.position.y) * min(1.0, dt * 6.0)
                            continue
                        }
                    } else {
                        bubble.homeTime = nil
                    }
                } else {
                    // Round the avatar, all together.
                    bubble.homeTime = nil
                    let place = self.pathPoint(share: self.ringAngle / (2.0 * .pi) + bubble.orbitSlot / (2.0 * .pi))
                    bubble.depth = place.depth
                    target = CGPoint(x: self.avatarCenter.x + place.point.x + sin(t * 0.9) * 1.5, y: self.avatarCenter.y + place.point.y + sin(t * 0.7 + 1.0) * 1.5)
                }
                // Follows its place closely; let go, it flies back with a bounce.
                let snapping = self.time < bubble.snapUntil
                let pull: CGFloat = snapping ? 26.0 : 60.0
                let damping: CGFloat = snapping ? 5.5 : 14.0
                // The speed of the place itself, so that the bubble does not lag behind it. Not of a jump to another way.
                var speed = CGPoint.zero
                if !snapping, let last = bubble.lastTarget, hypot(target.x - last.x, target.y - last.y) < 30.0 {
                    speed = CGPoint(x: (target.x - last.x) / dt, y: (target.y - last.y) / dt)
                }
                bubble.lastTarget = target
                force.x += (target.x - bubble.position.x) * pull - (bubble.velocity.x - speed.x) * damping
                force.y += (target.y - bubble.position.y) * pull - (bubble.velocity.y - speed.y) * damping
            }
            bubble.velocity.x += force.x * dt
            bubble.velocity.y += force.y * dt
        }
        // A pulled bubble shoves the rest aside. In places of their own the bubbles push each other away too; on the way
        // round they are drawn smaller where they pass close by one another (`updateLimits`).
        for i in 0 ..< self.bubbles.count {
            for j in (i + 1) ..< self.bubbles.count {
                let a = self.bubbles[i], b = self.bubbles[j]
                if a.homeTime != nil || b.homeTime != nil || (self.places == nil && a !== self.dragged && b !== self.dragged) {
                    continue
                }
                let dx = b.position.x - a.position.x
                let dy = b.position.y - a.position.y
                let distance = max(0.001, sqrt(dx * dx + dy * dy))
                // As drawn: nearer ones are bigger, and the egg is a little taller than wide.
                let minDistance = (self.drawnRadius(a) + self.drawnRadius(b)) * 1.04
                if distance < minDistance {
                    let overlap = (minDistance - distance)
                    let nx = dx / distance, ny = dy / distance
                    let aWeight: CGFloat = a === self.dragged ? 0.0 : (b === self.dragged ? 1.0 : 0.5)
                    let bWeight: CGFloat = 1.0 - aWeight
                    a.velocity.x -= nx * overlap * 600.0 * aWeight * dt
                    a.velocity.y -= ny * overlap * 600.0 * aWeight * dt
                    b.velocity.x += nx * overlap * 600.0 * bWeight * dt
                    b.velocity.y += ny * overlap * 600.0 * bWeight * dt
                    // And apart at once, so they never sink into one another.
                    a.position.x -= nx * overlap * 0.8 * aWeight
                    a.position.y -= ny * overlap * 0.8 * aWeight
                    b.position.x += nx * overlap * 0.8 * bWeight
                    b.position.y += ny * overlap * 0.8 * bWeight
                    // The touching sides flatten a little.
                    a.deformVelocity.x -= nx * overlap * 0.6
                    a.deformVelocity.y -= ny * overlap * 0.6
                    b.deformVelocity.x += nx * overlap * 0.6
                    b.deformVelocity.y += ny * overlap * 0.6
                }
            }
        }
        for bubble in self.bubbles {
            bubble.position.x += bubble.velocity.x * dt
            bubble.position.y += bubble.velocity.y * dt
        }
        // Hard: whatever pulls them, no two bubbles are ever drawn one inside the other.
        for _ in 0 ..< 4 {
            for i in 0 ..< self.bubbles.count {
                for j in (i + 1) ..< self.bubbles.count {
                    let a = self.bubbles[i], b = self.bubbles[j]
                    if a.homeTime != nil || b.homeTime != nil || (self.places == nil && a !== self.dragged && b !== self.dragged) {
                        continue
                    }
                    let dx = b.position.x - a.position.x
                    let dy = b.position.y - a.position.y
                    let distance = max(0.001, sqrt(dx * dx + dy * dy))
                    let minDistance = (self.drawnRadius(a) + self.drawnRadius(b)) * 1.04
                    if distance < minDistance {
                        let overlap = minDistance - distance
                        let nx = dx / distance, ny = dy / distance
                        let aWeight: CGFloat = a === self.dragged ? 0.0 : (b === self.dragged ? 1.0 : 0.5)
                        let bWeight: CGFloat = 1.0 - aWeight
                        a.position.x -= nx * overlap * aWeight
                        a.position.y -= ny * overlap * aWeight
                        b.position.x += nx * overlap * bWeight
                        b.position.y += ny * overlap * bWeight
                    }
                }
            }
        }
        for bubble in self.bubbles {
            // Soft walls.
            if self.area.width > 0.0 && self.places != nil && bubble !== self.dragged {
                let r = bubble.radius
                if bubble.position.x < self.area.minX + r {
                    bubble.velocity.x += (self.area.minX + r - bubble.position.x) * 40.0 * dt
                }
                if bubble.position.x > self.area.maxX - r {
                    bubble.velocity.x -= (bubble.position.x - self.area.maxX + r) * 40.0 * dt
                }
                if bubble.position.y < self.area.minY + r {
                    bubble.velocity.y += (self.area.minY + r - bubble.position.y) * 40.0 * dt
                }
                if bubble.position.y > self.area.maxY - r {
                    bubble.velocity.y -= (bubble.position.y - self.area.maxY + r) * 40.0 * dt
                }
            }
            // The size springs with an overshoot: a pulled bubble swells, a released one shrinks back and jiggles.
            let radiusForce = (bubble.targetRadius - bubble.radius) * 180.0 - bubble.radiusVelocity * 11.0
            bubble.radiusVelocity += radiusForce * dt
            bubble.radius = max(1.0, bubble.radius + bubble.radiusVelocity * dt)
            // Squash and stretch along the motion, a spring that keeps wobbling after it stops.
            let speedFactor: CGFloat = 0.0006
            let target = CGPoint(x: bubble.velocity.x * speedFactor, y: bubble.velocity.y * speedFactor)
            let deformForce = CGPoint(x: (target.x - bubble.deform.x) * 220.0 - bubble.deformVelocity.x * 9.0, y: (target.y - bubble.deform.y) * 220.0 - bubble.deformVelocity.y * 9.0)
            bubble.deformVelocity.x += deformForce.x * dt
            bubble.deformVelocity.y += deformForce.y * dt
            bubble.deform.x += bubble.deformVelocity.x * dt
            bubble.deform.y += bubble.deformVelocity.y * dt
        }
        self.updateLimits(dt: dt)
    }

    /// How far `point` is from everything the bubbles keep off: the avatar with its frame, the buttons, the name, the edges.
    /// `inFront`: it passes over the photo.
    private func clearance(_ point: CGPoint, inFront: Bool) -> CGFloat {
        return max(0.0, self.room(point, inFront: inFront))
    }

    /// The same, below zero inside something.
    private func room(_ point: CGPoint, inFront: Bool) -> CGFloat {
        let bottom = min(self.area.maxY, self.nameTop ?? self.area.maxY)
        // Over the photo there is little room under the Dynamic Island, which ends a bit above the status bar's end.
        let top = self.area.minY - (self.pathIsRing ? 4.0 : 0.0)
        var result = min(point.x - self.area.minX - 2.0, self.area.maxX - 2.0 - point.x, point.y - top, bottom - point.y)
        if self.hasAvatar && !inFront {
            result = min(result, hypot(point.x - self.avatarCenter.x, point.y - self.avatarCenter.y) - self.avatarRadius - self.frameOutset)
        }
        for rect in self.keepOut {
            // The buttons are round.
            let corner = min(22.0, rect.width / 2.0, rect.height / 2.0)
            let dx = max(rect.minX + corner - point.x, 0.0, point.x - rect.maxX + corner)
            let dy = max(rect.minY + corner - point.y, 0.0, point.y - rect.maxY + corner)
            if dx > 0.0 || dy > 0.0 {
                result = min(result, hypot(dx, dy) - corner)
            } else {
                result = min(result, -min(point.x - rect.minX, rect.maxX - point.x, point.y - rect.minY, rect.maxY - point.y))
            }
        }
        return result - 2.0
    }

    /// The ring round an avatar in the middle: an oval over the photo's lower part and above its top, bent to pass between
    /// the photo and the buttons. All the bubbles are seen to go one way round. (Along two lanes at the sides, as in the free
    /// part of the header, half of them seemed to go the other way.)
    private func ringPoints(center: CGPoint, reach: CGFloat, count: Int) -> [CGPoint] {
        let coarse = 72
        var points = (0 ..< coarse).map { index -> CGPoint in
            let angle = CGFloat(index) * 2.0 * .pi / CGFloat(coarse)
            let height = sin(angle) > 0.0 ? AstraGiftBubblesView.ringBottom : AstraGiftBubblesView.ringTop
            return CGPoint(x: center.x + (reach + AstraGiftBubblesView.ringWidth) * cos(angle), y: center.y + height * sin(angle))
        }
        for _ in 0 ..< 30 {
            let moved = points.enumerated().map { index, point -> CGPoint in
                let inFront = index <= coarse / 2
                let missing = AstraGiftBubblesView.ringRoom - self.room(point, inFront: inFront)
                guard missing > 0.0 else {
                    return point
                }
                let x = self.room(CGPoint(x: point.x + 0.5, y: point.y), inFront: inFront) - self.room(CGPoint(x: point.x - 0.5, y: point.y), inFront: inFront)
                let y = self.room(CGPoint(x: point.x, y: point.y + 0.5), inFront: inFront) - self.room(CGPoint(x: point.x, y: point.y - 0.5), inFront: inFront)
                let length = hypot(x, y)
                guard length > 0.05 else {
                    return point
                }
                let distance = min(4.0, missing * 0.5)
                return CGPoint(x: point.x + x / length * distance, y: point.y + y / length * distance)
            }
            points = moved.indices.map { index in
                let before = moved[(index + coarse - 1) % coarse], point = moved[index], after = moved[(index + 1) % coarse]
                return CGPoint(x: (before.x + 2.0 * point.x + after.x) / 4.0, y: (before.y + 2.0 * point.y + after.y) / 4.0)
            }
        }
        return (0 ..< count).map { index in
            let position = CGFloat(index) * CGFloat(coarse) / CGFloat(count)
            let part = position - floor(position)
            let from = points[Int(position) % coarse], to = points[(Int(position) + 1) % coarse]
            return CGPoint(x: from.x + (to.x - from.x) * part, y: from.y + (to.y - from.y) * part)
        }
    }

    /// On the way round a bubble is never drawn over anything, nor cut by the avatar: it becomes smaller as it comes near
    /// and is gone while it passes behind the photo. Two that pass each other both make room.
    private func updateLimits(dt: CGFloat) {
        // Not under an expanded photo.
        guard self.avatarRadius > 10.0, self.avatarRadius < 80.0, self.area.width > 0.0 else {
            return
        }
        var limits = self.bubbles.map { bubble -> CGFloat in
            if self.places != nil {
                return .greatestFiniteMagnitude
            }
            return min(bubble.radius * self.depthScale(bubble), self.clearance(bubble.position, inFront: self.isPassingInFront(bubble)) / AstraGiftBubblesView.eggHeight)
        }
        if self.places == nil {
            for i in 0 ..< self.bubbles.count {
                for j in (i + 1) ..< self.bubbles.count {
                    let a = self.bubbles[i], b = self.bubbles[j]
                    if a === self.dragged || b === self.dragged || a.isReturning || b.isReturning {
                        continue
                    }
                    let sum = (limits[i] + limits[j]) * 1.22
                    let distance = hypot(a.position.x - b.position.x, a.position.y - b.position.y)
                    if sum > distance {
                        limits[i] *= distance / sum
                        limits[j] *= distance / sum
                    }
                }
            }
        }
        for (bubble, limit) in zip(self.bubbles, limits) {
            if bubble.isReturning && self.time >= bubble.snapUntil {
                bubble.isReturning = false
            }
            if self.places != nil {
                bubble.limit = .greatestFiniteMagnitude
            } else if bubble === self.dragged || bubble.isReturning {
                bubble.limit = bubble.radius * self.depthScale(bubble)
            } else {
                // Gliding there from a larger size (it was held, or stood in a place of its own).
                let current = min(bubble.limit, bubble.radius * self.depthScale(bubble))
                bubble.limit = max(min(limit, current + 150.0 * dt), current - 150.0 * dt)
            }
        }
    }

    private func isPassingInFront(_ bubble: Bubble) -> Bool {
        return self.places == nil && self.pathHasDepth && bubble.depth > 0.0
    }

    private func depthScale(_ bubble: Bubble) -> CGFloat {
        guard self.places == nil && self.pathHasDepth && bubble !== self.dragged else {
            return 1.0
        }
        return 1.0 + AstraGiftBubblesView.depthSize * bubble.depth
    }

    /// The bubbles that can be seen, for VoiceOver (`PeerInfoGiftsCoverComponent`).
    var accessibleItems: [(id: AnyHashable, gift: ProfileGiftsContext.State.StarGift, frame: CGRect)] {
        guard self.isUserInteractionEnabled, self.alpha > 0.1 else {
            return []
        }
        return self.bubbles.filter { $0.view.superview != nil && $0.view.alpha > 0.1 }.map { bubble in
            let radius = max(16.0, self.drawnRadius(bubble))
            return (bubble.id, bubble.gift, CGRect(x: bubble.position.x - radius, y: bubble.position.y - radius, width: radius * 2.0, height: radius * 2.0))
        }
    }

    private func layoutBubbles() {
        for bubble in self.bubbles {
            let view = bubble.view
            let kick = self.beatEnergy * self.beatKick
            view.bounds = CGRect(origin: .zero, size: CGSize(width: bubble.baseRadius * 2.0, height: bubble.baseRadius * 2.0 * AstraGiftBubblesView.eggHeight))
            view.center = bubble.position
            let front = bubble === self.dragged || bubble.isReturning || self.isPassingInFront(bubble)
            if front != bubble.inFront || view.superview == nil {
                bubble.inFront = front
                (front ? self.frontContainer : self.backContainer).addSubview(view)
            }
            view.alpha = bubble === self.dragged ? 1.0 : 0.91
            // Stretch along the deformation's direction, squeeze across it, keeping the area.
            let amount = min(0.16, sqrt(bubble.deform.x * bubble.deform.x + bubble.deform.y * bubble.deform.y))
            var scale = bubble.radius / bubble.baseRadius * (1.0 + 0.1 * kick) * self.depthScale(bubble)
            if bubble !== self.dragged && !bubble.isReturning && self.places == nil {
                scale = max(0.01, min(scale, bubble.limit / bubble.baseRadius / (1.0 + amount)))
                // Too small to be seen well: it fades.
                view.alpha *= max(0.0, min(1.0, (scale * bubble.baseRadius - 3.0) / 5.0))
            }
            let angle = atan2(bubble.deform.y, bubble.deform.x)
            var transform = CGAffineTransform(rotationAngle: angle)
            transform = transform.scaledBy(x: scale * (1.0 + amount), y: scale / (1.0 + amount))
            transform = transform.rotated(by: -angle)
            view.transform = transform
            let pulled: CGFloat = bubble === self.dragged ? min(1.0, max(0.0, (bubble.radius - bubble.baseRadius) / (AstraGiftBubblesView.pulledRadius - bubble.baseRadius))) : 0.0
            view.updateShape(time: self.time + bubble.phase, pulled: pulled, glow: 0.3 * self.beatEnergy + 0.7 * kick)
            if let image = self.lensImage, self.bounds.width > 0.0, self.bounds.height > 0.0 {
                // What is under the bubble, magnified as through a drop of water (more when pulled big).
                let magnification = AstraBubbleTuning.current.magnification + 0.15 * pulled
                let shown = CGSize(width: view.bounds.width * scale / magnification, height: view.bounds.height * scale / magnification)
                let size = self.bounds.size
                let rect = CGRect(x: (bubble.position.x - shown.width / 2.0) / size.width, y: (bubble.position.y - shown.height / 2.0) / size.height, width: shown.width / size.width, height: shown.height / size.height)
                view.setLens(image: image, contentsRect: rect, amount: 1.0)
            } else {
                view.setLens(image: nil, contentsRect: .zero, amount: 0.0)
            }
        }
    }

    /// The bubbles are over everything in the header but the avatar: its circle is cut out of them, so they pass
    /// behind it. A held bubble is over the avatar too.
    private func updateAvatarMask() {
        guard self.avatarRadius > 10.0, self.avatarRadius < 80.0, self.hasAvatar else {
            self.backContainer.layer.mask = nil
            self.frontContainer.layer.mask = nil
            return
        }
        let path = UIBezierPath(rect: self.bounds.insetBy(dx: -400.0, dy: -400.0))
        // A point inside the frame's outer edge: no gap shows behind the edge.
        let radius = self.avatarRadius + max(0.0, self.frameOutset - 1.0)
        path.append(UIBezierPath(ovalIn: CGRect(x: self.avatarCenter.x - radius, y: self.avatarCenter.y - radius, width: radius * 2.0, height: radius * 2.0)))
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        self.avatarMask.frame = self.bounds
        self.avatarMask.fillRule = .evenOdd
        self.avatarMask.path = path.cgPath
        if self.backContainer.layer.mask !== self.avatarMask {
            self.backContainer.layer.mask = self.avatarMask
        }
        // Where the avatar covers the bubbles in front too, they must not show between the photo and its frame.
        if self.isUnderAvatar && self.frameOutset > 0.0 {
            self.frontAvatarMask.frame = self.bounds
            self.frontAvatarMask.fillRule = .evenOdd
            self.frontAvatarMask.path = path.cgPath
            if self.frontContainer.layer.mask !== self.frontAvatarMask {
                self.frontContainer.layer.mask = self.frontAvatarMask
            }
        } else if self.frontContainer.layer.mask != nil {
            self.frontContainer.layer.mask = nil
        }
        CATransaction.commit()
    }

    private func drawnRadius(_ bubble: Bubble) -> CGFloat {
        return min(bubble.radius, bubble.limit) * (1.0 + AstraGiftBubblesView.eggHeight) / 2.0
    }

    private func updateOrbits() {
        let t = AstraBubbleTuning.current
        for (index, bubble) in self.bubbles.enumerated() {
            bubble.orbitRadius = self.avatarRadius * AstraGiftBubblesView.orbitRadii[index % AstraGiftBubblesView.orbitRadii.count] * t.orbitScale + bubble.baseRadius * 0.2 + self.frameOutset
        }
    }

    /// Finds the way round. In every column of the header there is a free stretch between the buttons and the name; there the
    /// bubbles go one way along its top and back along its bottom, behind the avatar if it stands in the middle. Beside a
    /// moved avatar or a name the way goes round the free part of the header.
    private func updatePath() {
        if let places = self.places {
            self.pathKey = []
            for (bubble, place) in zip(self.bubbles, places) {
                bubble.rest = place.offset
            }
            return
        }
        // Under 80: not the expanded photo. While the header collapses the bubbles fade where they are.
        guard !self.bubbles.isEmpty, self.avatarRadius > 10.0, self.avatarRadius < 80.0, self.area.width > 0.0, self.pathKey.isEmpty || (self.alpha > 0.95 && !self.isScrolled) else {
            return
        }
        let center = self.avatarCenter
        let area = self.area
        let bottom = min(area.maxY, self.nameTop ?? area.maxY)
        let avatarReach = self.avatarRadius + self.frameOutset
        var key: [CGFloat] = [center.x, center.y, avatarReach, self.hasAvatar ? 1.0 : 0.0, self.isUnderAvatar ? 1.0 : 0.0, CGFloat(self.bubbles.count), area.minX, area.minY, area.maxX, bottom]
        for rect in self.keepOut {
            key.append(contentsOf: [rect.minX, rect.minY, rect.maxX, rect.maxY])
        }
        key = key.map { $0.rounded() }
        guard key != self.pathKey else {
            return
        }
        self.pathKey = key
        // In the middle of the header; not under the avatar, as in Settings.
        let isCentral = self.hasAvatar && abs(center.x - area.midX) < area.width * 0.2
        self.pathHasDepth = isCentral && !self.isUnderAvatar
        self.pathIsRing = isCentral

        let step: CGFloat = 4.0
        let columnCount = max(2, Int(area.width / step) + 1)
        // The largest free stretch of each column.
        let columns = (0 ..< columnCount).map { index -> (top: CGFloat, bottom: CGFloat) in
            let x = area.minX + CGFloat(index) * step
            var free: [(top: CGFloat, bottom: CGFloat)] = [(area.minY, bottom)]
            for rect in self.keepOut where x >= rect.minX - 1.0 && x <= rect.maxX + 1.0 {
                var next: [(top: CGFloat, bottom: CGFloat)] = []
                for part in free {
                    if rect.maxY <= part.top || rect.minY >= part.bottom {
                        next.append(part)
                        continue
                    }
                    if rect.minY > part.top {
                        next.append((part.top, rect.minY))
                    }
                    if rect.maxY < part.bottom {
                        next.append((rect.maxY, part.bottom))
                    }
                }
                free = next
            }
            return free.max(by: { $0.bottom - $0.top < $1.bottom - $1.top }) ?? (0.0, 0.0)
        }
        // The widest part of the header with enough room to go there and back.
        func widest(height: CGFloat) -> Range<Int>? {
            var best: Range<Int>?
            var start: Int?
            for index in 0 ... columnCount {
                var fits = false
                if index < columnCount {
                    fits = columns[index].bottom - columns[index].top >= height
                    if self.hasAvatar && !isCentral && abs(area.minX + CGFloat(index) * step - center.x) < avatarReach + 6.0 {
                        fits = false
                    }
                }
                if fits {
                    if start == nil {
                        start = index
                    }
                } else if let from = start {
                    if index - from > (best?.count ?? 0) {
                        best = from ..< index
                    }
                    start = nil
                }
            }
            return best
        }
        var best = widest(height: isCentral ? 44.0 : 66.0) ?? 0 ..< columnCount
        // Beside a short name there is a roomy part: they do not squeeze through the strip under the name as well.
        if !isCentral, let roomy = widest(height: 96.0), CGFloat(roomy.count) * step >= 140.0 {
            best = roomy
        }
        let part = Array(columns[best])
        let count = part.count
        // A bubble is wide: it needs the room of the columns beside its own too, and no corners in the way.
        let spread = 4
        func smooth(_ values: [CGFloat]) -> [CGFloat] {
            return values.indices.map { index in
                var sum: CGFloat = 0.0
                for near in (index - spread) ... (index + spread) {
                    sum += values[max(0, min(count - 1, near))]
                }
                return sum / CGFloat(spread * 2 + 1)
            }
        }
        let tops = smooth(part.indices.map { index in
            return part[max(0, index - spread) ... min(count - 1, index + spread)].map { $0.top }.max() ?? area.minY
        })
        let bottoms = smooth(part.indices.map { index in
            return part[max(0, index - spread) ... min(count - 1, index + spread)].map { $0.bottom }.min() ?? bottom
        })
        var wantedMiddle = center.y
        if !isCentral, let tightest = part.indices.min(by: { bottoms[$0] - tops[$0] < bottoms[$1] - tops[$1] }) {
            wantedMiddle = (tops[tightest] + bottoms[tightest]) / 2.0
        }
        let minX = area.minX + CGFloat(best.lowerBound) * step
        let maxX = area.minX + CGFloat(best.upperBound - 1) * step
        let largest = AstraGiftBubblesView.radius * 1.25 * AstraGiftBubblesView.eggHeight
        // The middle between the two ways at `x`, how far each is from it, and the bubbles' reach there.
        func lane(_ x: CGFloat) -> (middle: CGFloat, half: CGFloat, reach: CGFloat) {
            let position = max(0.0, min(CGFloat(count - 1), (x - minX) / step))
            let index = Int(position)
            let next = min(count - 1, index + 1)
            let share = position - CGFloat(index)
            let top = tops[index] + (tops[next] - tops[index]) * share
            let bottom = bottoms[index] + (bottoms[next] - bottoms[index]) * share
            let height = max(1.0, bottom - top)
            let reach = min(largest, height / 4.0 - 1.0)
            let half = max(0.0, min(46.0, height / 2.0 - reach - 2.0))
            return (max(top + reach + 2.0 + half, min(bottom - reach - 2.0 - half, wantedMiddle)), half, reach)
        }
        let left = minX + min(largest, lane(minX + largest).reach) + 4.0
        let right = maxX - min(largest, lane(maxX - largest).reach) - 4.0
        let pointCount = 240
        var points: [CGPoint] = isCentral ? self.ringPoints(center: center, reach: avatarReach, count: pointCount) : (0 ..< pointCount).map { index -> CGPoint in
            let angle = CGFloat(index) * 2.0 * .pi / CGFloat(pointCount)
            let x = (left + right) / 2.0 + (right - left) / 2.0 * cos(angle)
            let place = lane(x)
            let height: CGFloat = pow(abs(sin(angle)), 0.7) * place.half
            return CGPoint(x: x, y: sin(angle) < 0.0 ? place.middle - height : place.middle + height)
        }
        for _ in 0 ..< 2 {
            points = points.indices.map { index in
                var sum = CGPoint.zero
                for near in (index - 4) ... (index + 4) {
                    let point = points[(near + pointCount) % pointCount]
                    sum.x += point.x
                    sum.y += point.y
                }
                return CGPoint(x: sum.x / 9.0, y: sum.y / 9.0)
            }
        }
        // They hurry where they are not seen: behind the avatar.
        var lengths: [CGFloat] = points.indices.map { index in
            let next = points[(index + 1) % pointCount]
            return max(0.001, hypot(next.x - points[index].x, next.y - points[index].y))
        }
        let isSeen = points.indices.map { self.clearance(points[$0], inFront: self.pathHasDepth && $0 < pointCount / 2) / AstraGiftBubblesView.eggHeight >= 9.0 }
        if let firstSeen = isSeen.firstIndex(of: true) {
            var hidden: [Int] = []
            for offset in 0 ... pointCount {
                let index = (firstSeen + offset) % pointCount
                if offset < pointCount && !isSeen[index] {
                    hidden.append(index)
                } else if !hidden.isEmpty {
                    let share = min(1.0, 30.0 / hidden.reduce(0.0, { $0 + lengths[$1] }))
                    for index in hidden {
                        lengths[index] *= share
                    }
                    hidden = []
                }
            }
        }
        let total = lengths.reduce(0.0, +)
        var shares: [CGFloat] = []
        var passed: CGFloat = 0.0
        for length in lengths {
            shares.append(passed / total)
            passed += length
        }
        self.path = points.map { CGPoint(x: $0.x - center.x, y: $0.y - center.y) }
        self.pathShares = shares
    }

    /// The point `share` of the way round (whole turns do not matter).
    private func pathPoint(share: CGFloat) -> (point: CGPoint, depth: CGFloat) {
        guard self.path.count > 1 else {
            return (.zero, 0.0)
        }
        let share = share - floor(share)
        var low = 0
        var high = self.path.count
        while high - low > 1 {
            let middle = (low + high) / 2
            if self.pathShares[middle] <= share {
                low = middle
            } else {
                high = middle
            }
        }
        let next = (low + 1) % self.path.count
        let end = next == 0 ? 1.0 : self.pathShares[next]
        let part = max(0.0, min(1.0, (share - self.pathShares[low]) / max(0.000001, end - self.pathShares[low])))
        let from = self.path[low], to = self.path[next]
        let depth = sin((CGFloat(low) + part) * 2.0 * .pi / CGFloat(self.path.count))
        return (CGPoint(x: from.x + (to.x - from.x) * part, y: from.y + (to.y - from.y) * part), depth)
    }

    /// Turns all the bubbles around the avatar by `angle`.
    private func turn(by angle: CGFloat) {
        self.ringAngle += angle
    }

    /// A sideways swipe around the avatar turns the bubbles (`host`: the header's view, which gets the gesture).
    func attachRotation(to host: UIView) {
        guard self.rotationHost !== host else {
            return
        }
        if let recognizer = self.rotationRecognizer {
            self.rotationHost?.removeGestureRecognizer(recognizer)
        }
        let recognizer = UIPanGestureRecognizer(target: self, action: #selector(self.rotationPan(_:)))
        recognizer.delegate = self
        host.addGestureRecognizer(recognizer)
        self.rotationHost = host
        self.rotationRecognizer = recognizer
        // No swipe back from inside the bubbles' ring: it turns them.
        host.interactiveTransitionGestureRecognizerTest = { [weak self, weak host] point in
            guard let self, let host else {
                return false
            }
            return self.isInRotationZone(host.convert(point, to: self))
        }
    }

    private func isInRotationZone(_ point: CGPoint) -> Bool {
        guard !self.bubbles.isEmpty, self.places == nil, self.window != nil, !self.isHidden, self.alpha > 0.5, self.layer.opacity > 0.5, self.avatarRadius > 10.0, self.avatarRadius < 80.0 else {
            return false
        }
        let dx = point.x - self.avatarCenter.x, dy = point.y - self.avatarCenter.y
        // Anywhere in the header around the avatar, but not on it (a swipe there goes through its photos).
        return (!self.hasAvatar || dx * dx + dy * dy > self.avatarRadius * self.avatarRadius) && abs(dy) < self.avatarRadius * 2.6
    }

    func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer, shouldRecognizeSimultaneouslyWith otherGestureRecognizer: UIGestureRecognizer) -> Bool {
        // The profile's scroll view would otherwise take the touch first; it is held still while the ring turns.
        return gestureRecognizer === self.rotationRecognizer
    }

    override func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
        guard gestureRecognizer === self.rotationRecognizer, let recognizer = self.rotationRecognizer else {
            return super.gestureRecognizerShouldBegin(gestureRecognizer)
        }
        guard self.dragged == nil, self.isInRotationZone(recognizer.location(in: self)) else {
            return false
        }
        let velocity = recognizer.velocity(in: self)
        return abs(velocity.x) > abs(velocity.y) * 1.2
    }

    @objc private func rotationPan(_ recognizer: UIPanGestureRecognizer) {
        let point = recognizer.location(in: self)
        switch recognizer.state {
        case .began:
            self.rotationActive = true
            self.rotationLastX = point.x
            self.spin = 0.0
            self.setScrollingEnabled(false)
            self.haptic.impact(.light)
        case .changed:
            // Sideways: the near side of the ring follows the finger (right swipe, they go right in front).
            let delta = point.x - self.rotationLastX
            self.rotationLastX = point.x
            self.turn(by: -delta / max(30.0, self.avatarRadius * 1.6))
        case .ended, .cancelled:
            self.rotationActive = false
            self.setScrollingEnabled(true)
            let velocity = recognizer.velocity(in: self)
            // Let go, it keeps turning and slows down.
            self.spin = max(-4.0, min(4.0, -velocity.x / max(30.0, self.avatarRadius * 1.6)))
        default:
            break
        }
    }

    private func bubble(at point: CGPoint) -> Bubble? {
        for bubble in self.bubbles.reversed() {
            let radius = min(bubble.radius, bubble.limit)
            if radius < 6.0 {
                continue
            }
            let dx = point.x - bubble.position.x
            let dy = (point.y - bubble.position.y) / AstraGiftBubblesView.eggHeight
            if dx * dx + dy * dy <= (radius + 8.0) * (radius + 8.0) {
                return bubble
            }
        }
        return nil
    }

    override func point(inside point: CGPoint, with event: UIEvent?) -> Bool {
        if self.dragged != nil {
            return true
        }
        // Behind the avatar a bubble cannot be touched: the avatar takes the touch.
        let dx = point.x - self.avatarCenter.x, dy = point.y - self.avatarCenter.y
        if self.hasAvatar && dx * dx + dy * dy < self.avatarRadius * self.avatarRadius {
            return false
        }
        return self.bubble(at: point) != nil
    }

    private func setScrollingEnabled(_ enabled: Bool) {
        if enabled {
            for scrollView in self.disabledScrollViews {
                scrollView.panGestureRecognizer.isEnabled = true
            }
            self.disabledScrollViews.removeAll()
        } else {
            var view = self.superview
            while let current = view {
                if let scrollView = current as? UIScrollView, scrollView.panGestureRecognizer.isEnabled {
                    scrollView.panGestureRecognizer.isEnabled = false
                    self.disabledScrollViews.append(scrollView)
                }
                view = current.superview
            }
            // The profile's scroll view is a sibling of the header under the rotation host, not an ancestor.
            if let host = self.rotationHost {
                for case let scrollView as UIScrollView in host.subviews where scrollView.panGestureRecognizer.isEnabled {
                    scrollView.panGestureRecognizer.isEnabled = false
                    self.disabledScrollViews.append(scrollView)
                }
            }
        }
    }

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent?) {
        guard let touch = touches.first, let bubble = self.bubble(at: touch.location(in: self)) else {
            super.touchesBegan(touches, with: event)
            return
        }
        self.dragged = bubble
        self.dragPoint = touch.location(in: self)
        self.dragStart = self.dragPoint
        self.dragMoved = false
        self.frontContainer.addSubview(bubble.view)
        bubble.inFront = true
        // The bubbles live behind the avatar and the name; a held one comes over everything.
        self.updateAvatarMask()
        self.setScrollingEnabled(false)
        self.touched?(bubble.gift)
        bubble.targetRadius = bubble.restingRadius * 1.25
        self.haptic.impact(.light)
        self.holdTimer?.invalidate()
        self.holdTimer = Foundation.Timer.scheduledTimer(withTimeInterval: 0.55, repeats: false, block: { [weak self] _ in
            guard let self, let dragged = self.dragged, !self.dragMoved else {
                return
            }
            let gift = dragged.gift
            self.release()
            self.haptic.impact(.medium)
            self.opened?(gift)
        })
    }

    override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent?) {
        guard let touch = touches.first, let bubble = self.dragged else {
            super.touchesMoved(touches, with: event)
            return
        }
        self.dragPoint = touch.location(in: self)
        let dx = self.dragPoint.x - self.dragStart.x
        let dy = self.dragPoint.y - self.dragStart.y
        if !self.dragMoved && dx * dx + dy * dy > 36.0 {
            self.dragMoved = true
            self.holdTimer?.invalidate()
            bubble.targetRadius = AstraGiftBubblesView.pulledRadius
            self.haptic.impact(.soft)
        }
    }

    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent?) {
        guard self.dragged != nil else {
            super.touchesEnded(touches, with: event)
            return
        }
        self.release()
    }

    override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent?) {
        guard self.dragged != nil else {
            super.touchesCancelled(touches, with: event)
            return
        }
        self.release()
    }

    private func release() {
        self.holdTimer?.invalidate()
        self.holdTimer = nil
        if let bubble = self.dragged {
            bubble.targetRadius = bubble.restingRadius
            bubble.snapUntil = self.time + 1.1
            bubble.isReturning = true
            if !self.dragMoved {
                // A tap: a little jelly bounce.
                bubble.radiusVelocity -= 50.0
            }
        }
        self.dragged = nil
        self.setScrollingEnabled(true)
        // Back behind the avatar once it has shrunk and flown back.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.45, execute: { [weak self] in
            self?.updateAvatarMask()
        })
    }

    /// The header under the bubbles (without them), which each bubble shows through itself, refracted.
    private func captureLens() {
        guard let cover = self.superview, let host = cover.superview, self.window != nil, self.bounds.width > 0.0, self.bounds.height > 0.0 else {
            return
        }
        let rect = self.convert(self.bounds, to: host)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1.5
        format.opaque = false
        // Hidden and shown again within this frame: nothing flickers, the picture just leaves the bubbles out.
        cover.isHidden = true
        let image = UIGraphicsImageRenderer(bounds: rect, format: format).image { context in
            host.layer.render(in: context.cgContext)
        }
        cover.isHidden = false
        self.lensImage = image.cgImage
    }
}

private final class AstraDisplayLinkTarget: NSObject {
    private weak var view: AstraGiftBubblesView?

    init(_ view: AstraGiftBubblesView) {
        self.view = view
    }

    @objc func tick(_ link: CADisplayLink) {
        if let view = self.view {
            view.tick(link)
        } else {
            link.invalidate()
        }
    }
}

/// One jelly bubble: a wobbly egg of colored jelly with a glow around it, a gloss, a few sparkles, and the gift inside.
/// Pulled big, it thins into a see-through lens.
final class AstraGiftBubbleView: UIView {
    private let glowLayer = CAShapeLayer()
    /// Colored light the bubble throws around it (neon), stronger on the beat.
    private let spillLayer = CAGradientLayer()
    private let lensLayer = CALayer()
    private let lensMask = CAShapeLayer()
    private let bodyLayer = CAGradientLayer()
    private let bodyMask = CAShapeLayer()
    private let rimLayer = CAShapeLayer()
    /// The light inside the edge (as in glass or water held to the light): a wide soft band and a thin bright one.
    private let innerGlowLayer = CAShapeLayer()
    private let innerEdgeLayer = CAShapeLayer()
    private let innerMask = CAShapeLayer()
    private let innerContainer = CALayer()
    private let shineLayer = CAGradientLayer()
    private let specularLayer = CAGradientLayer()
    private var sparkleLayers: [CALayer] = []
    private var stickerLayer: InlineStickerItemLayer?
    private var fileId: Int64?
    private var glowColor: UIColor = .white
    var soap = false

    override init(frame: CGRect) {
        super.init(frame: frame)
        self.isUserInteractionEnabled = false

        self.spillLayer.type = .radial
        self.spillLayer.startPoint = CGPoint(x: 0.5, y: 0.5)
        self.spillLayer.endPoint = CGPoint(x: 1.0, y: 1.0)
        self.spillLayer.compositingFilter = "screenBlendMode"
        self.layer.addSublayer(self.spillLayer)

        self.glowLayer.fillColor = UIColor.clear.cgColor
        self.glowLayer.shadowOffset = .zero
        self.layer.addSublayer(self.glowLayer)

        self.lensLayer.mask = self.lensMask
        self.lensLayer.contentsGravity = .resize
        self.lensLayer.isHidden = true
        self.layer.addSublayer(self.lensLayer)

        // Lit from above: light at the top, deep and saturated at the bottom.
        self.bodyLayer.type = .axial
        self.bodyLayer.startPoint = CGPoint(x: 0.35, y: 0.0)
        self.bodyLayer.endPoint = CGPoint(x: 0.65, y: 1.0)
        self.bodyLayer.mask = self.bodyMask
        self.layer.addSublayer(self.bodyLayer)

        self.innerGlowLayer.fillColor = UIColor.clear.cgColor
        self.innerEdgeLayer.fillColor = UIColor.clear.cgColor
        self.innerContainer.addSublayer(self.innerGlowLayer)
        self.innerContainer.addSublayer(self.innerEdgeLayer)
        self.innerContainer.mask = self.innerMask
        self.layer.addSublayer(self.innerContainer)

        self.rimLayer.fillColor = UIColor.clear.cgColor
        self.rimLayer.strokeColor = UIColor(white: 1.0, alpha: 0.38).cgColor
        self.rimLayer.lineWidth = 1.6
        self.layer.addSublayer(self.rimLayer)

        // A broad soft highlight over the upper part, and a small sharp one in it.
        self.shineLayer.type = .radial
        self.shineLayer.colors = [UIColor(white: 1.0, alpha: 0.42).cgColor, UIColor(white: 1.0, alpha: 0.16).cgColor, UIColor(white: 1.0, alpha: 0.0).cgColor]
        self.shineLayer.locations = [0.0, 0.5, 1.0]
        self.shineLayer.startPoint = CGPoint(x: 0.5, y: 0.5)
        self.shineLayer.endPoint = CGPoint(x: 1.0, y: 1.0)
        self.layer.addSublayer(self.shineLayer)
        self.specularLayer.type = .radial
        self.specularLayer.colors = [UIColor(white: 1.0, alpha: 0.9).cgColor, UIColor(white: 1.0, alpha: 0.0).cgColor]
        self.specularLayer.startPoint = CGPoint(x: 0.5, y: 0.5)
        self.specularLayer.endPoint = CGPoint(x: 1.0, y: 1.0)
        self.layer.addSublayer(self.specularLayer)

        for i in 0 ..< 6 {
            let sparkle = CALayer()
            let side: CGFloat = i % 3 == 0 ? 2.2 : 1.5
            sparkle.bounds = CGRect(origin: .zero, size: CGSize(width: side, height: side))
            sparkle.cornerRadius = side / 2.0
            sparkle.backgroundColor = UIColor(white: 1.0, alpha: 0.75).cgColor
            let twinkle = CABasicAnimation(keyPath: "opacity")
            twinkle.fromValue = 0.15
            twinkle.toValue = 1.0
            twinkle.duration = Double.random(in: 0.8 ..< 1.6)
            twinkle.autoreverses = true
            twinkle.repeatCount = .infinity
            twinkle.beginTime = CACurrentMediaTime() + Double.random(in: 0.0 ..< 1.0)
            sparkle.add(twinkle, forKey: "twinkle")
            self.layer.addSublayer(sparkle)
            self.sparkleLayers.append(sparkle)
        }
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    /// The gift's colors: a unique gift's backdrop; a regular gift gets one of the concept's bubble colors.
    static func colors(gift: ProfileGiftsContext.State.StarGift) -> (UIColor, UIColor) {
        let palette: [(UInt32, UInt32)] = [(0xff7ac8, 0xd23a95), (0x7db1ff, 0x3d63e0), (0x63f0a8, 0x1fa66a), (0xffd25e, 0xe58a1c), (0xc68bff, 0x7a3fe0), (0x6fe6f0, 0x2a9fc0)]
        func fromPalette(_ id: Int64) -> (UIColor, UIColor) {
            let pair = palette[Int(UInt64(bitPattern: id) % UInt64(palette.count))]
            return (UIColor(rgb: pair.0), UIColor(rgb: pair.1))
        }
        switch gift.gift {
        case let .unique(unique):
            for attribute in unique.attributes {
                if case let .backdrop(_, _, innerColor, outerColor, _, _, _) = attribute {
                    let inner = UIColor(rgb: UInt32(bitPattern: innerColor))
                    var saturation: CGFloat = 0.0
                    inner.getHue(nil, saturation: &saturation, brightness: nil, alpha: nil)
                    // A grey or black backdrop would make a dull bubble: the concept's are all vivid.
                    if saturation < 0.22 {
                        return fromPalette(unique.giftId)
                    }
                    return (inner, UIColor(rgb: UInt32(bitPattern: outerColor)))
                }
            }
            return fromPalette(unique.giftId)
        case let .generic(generic):
            return fromPalette(generic.id)
        }
    }

    func update(context: AccountContext, gift: ProfileGiftsContext.State.StarGift) {
        var (inner, outer) = AstraGiftBubbleView.colors(gift: gift)
        // The concept's jelly is vivid even for a muted backdrop.
        let t = AstraBubbleTuning.current
        inner = inner.withMultiplied(hue: 1.0, saturation: t.saturation, brightness: t.brightness)
        outer = outer.withMultiplied(hue: 1.0, saturation: t.saturation * 0.96, brightness: t.brightness * 1.04)
        if self.soap {
            // Clear jelly: what is behind shows through, refracted; the color thickens toward the bottom.
            self.bodyLayer.colors = [
                inner.mixedWith(.white, alpha: t.topWhite).withAlphaComponent(t.soapTop).cgColor,
                inner.withAlphaComponent(t.soapMiddle).cgColor,
                outer.withAlphaComponent(t.soapBottom).cgColor
            ]
            self.rimLayer.strokeColor = inner.mixedWith(.white, alpha: 0.7).withAlphaComponent(t.rimAlpha).cgColor
        } else {
            // Glowing jelly, nearly solid.
            self.bodyLayer.colors = [
                inner.mixedWith(.white, alpha: t.topWhite).withAlphaComponent(t.jellyTop).cgColor,
                inner.withAlphaComponent(t.jellyMiddle).cgColor,
                outer.withAlphaComponent(t.jellyBottom).cgColor
            ]
            self.rimLayer.strokeColor = inner.mixedWith(.white, alpha: 0.55).withAlphaComponent(t.rimAlpha).cgColor
        }
        self.bodyLayer.locations = [0.0, 0.5, 1.0]
        self.innerGlowLayer.strokeColor = inner.mixedWith(.white, alpha: 0.75).withAlphaComponent(t.innerGlowAlpha).cgColor
        self.innerEdgeLayer.strokeColor = UIColor(white: 1.0, alpha: t.innerEdgeAlpha).cgColor
        self.rimLayer.lineWidth = t.rimWidth
        self.shineLayer.colors = [UIColor(white: 1.0, alpha: t.shineAlpha).cgColor, UIColor(white: 1.0, alpha: t.shineAlpha * 0.38).cgColor, UIColor(white: 1.0, alpha: 0.0).cgColor]
        self.specularLayer.colors = [UIColor(white: 1.0, alpha: t.specularAlpha).cgColor, UIColor(white: 1.0, alpha: 0.0).cgColor]
        self.spillLayer.isHidden = false
        self.glowColor = inner
        self.glowLayer.shadowColor = inner.cgColor
        // The colored light it throws on the background around it (it moves with the bubble).
        self.spillLayer.colors = [inner.withAlphaComponent(0.5).cgColor, inner.withAlphaComponent(0.22).cgColor, inner.withAlphaComponent(0.07).cgColor, inner.withAlphaComponent(0.0).cgColor]
        self.spillLayer.locations = [0.0, 0.3, 0.65, 1.0]

        var file: TelegramMediaFile?
        switch gift.gift {
        case let .generic(generic):
            file = generic.file
        case let .unique(unique):
            for attribute in unique.attributes {
                if case let .model(_, value, _, _) = attribute {
                    file = value
                }
            }
        }
        guard let file, file.fileId.id != self.fileId else {
            return
        }
        self.fileId = file.fileId.id
        self.stickerLayer?.removeFromSuperlayer()
        let layer = InlineStickerItemLayer(
            context: .account(context),
            userLocation: .other,
            attemptSynchronousLoad: false,
            emoji: ChatTextInputTextCustomEmojiAttribute(interactivelySelectedFromPackId: nil, fileId: file.fileId.id, file: file),
            file: file,
            cache: context.animationCache,
            renderer: context.animationRenderer,
            unique: true,
            placeholderColor: UIColor(white: 1.0, alpha: 0.2),
            // Sharp when the bubble is pulled to its full size.
            pointSize: CGSize(width: 96.0, height: 96.0),
            loopCount: nil
        )
        layer.isVisibleForAnimations = true
        // A dark edge around the gift, so that it stands out from a bubble of its own color.
        layer.shadowColor = UIColor.black.cgColor
        layer.shadowOffset = .zero
        layer.shadowRadius = 1.6
        layer.shadowOpacity = 0.75
        self.layer.insertSublayer(layer, above: self.innerContainer)
        self.stickerLayer = layer
        self.setNeedsLayout()
    }

    /// The wobbly egg outline in `bounds`: wider at the bottom, its edge rippling slowly.
    private func blobPath(in rect: CGRect, time: CGFloat, wobble: CGFloat) -> CGPath {
        let count = 18
        let cx = rect.midX, cy = rect.midY
        let rx = rect.width / 2.0, ry = rect.height / 2.0
        var points: [CGPoint] = []
        for i in 0 ..< count {
            let a = CGFloat(i) / CGFloat(count) * .pi * 2.0
            let ripple = 1.0 + wobble * (0.035 * sin(2.0 * a + time * 1.3) + 0.025 * sin(3.0 * a - time * 0.9 + 1.7) + 0.015 * sin(5.0 * a + time * 2.1))
            let y = sin(a)
            // An egg: the top a little narrower than the bottom.
            let eggX = 1.0 + 0.07 * y
            points.append(CGPoint(x: cx + cos(a) * rx * eggX * ripple, y: cy + sin(a) * ry * ripple))
        }
        let path = CGMutablePath()
        // Catmull-Rom through the points, closed.
        for i in 0 ..< count {
            let p0 = points[(i - 1 + count) % count], p1 = points[i], p2 = points[(i + 1) % count], p3 = points[(i + 2) % count]
            if i == 0 {
                path.move(to: p1)
            }
            let c1 = CGPoint(x: p1.x + (p2.x - p0.x) / 6.0, y: p1.y + (p2.y - p0.y) / 6.0)
            let c2 = CGPoint(x: p2.x - (p3.x - p1.x) / 6.0, y: p2.y - (p3.y - p1.y) / 6.0)
            path.addCurve(to: p2, control1: c1, control2: c2)
        }
        path.closeSubpath()
        return path
    }

    /// Redraws the outline (it ripples), the lens look when pulled and the glow on the beat.
    func updateShape(time: CGFloat, pulled: CGFloat, glow: CGFloat) {
        let bounds = self.bounds
        let t = AstraBubbleTuning.current
        let path = self.blobPath(in: bounds, time: time, wobble: 1.0 + pulled * 1.5)
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        self.glowLayer.shadowPath = path
        self.glowLayer.shadowRadius = bounds.width * t.glowRadius + glow * bounds.width * 0.25
        self.glowLayer.shadowOpacity = self.soap ? Float(0.25 + 0.3 * glow) : Float(t.glowOpacity + (1.0 - t.glowOpacity) * glow)
        self.bodyMask.path = path
        self.lensMask.path = path
        self.rimLayer.path = path
        self.innerMask.path = path
        self.innerGlowLayer.path = path
        self.innerEdgeLayer.path = path
        // Stroked on the outline and clipped to it, so only the inner half shows: a band inside the edge.
        self.innerGlowLayer.lineWidth = bounds.width * t.innerGlowWidth
        self.innerEdgeLayer.lineWidth = max(1.0, bounds.width * t.innerEdgeWidth)
        let spillBase = self.soap ? t.spillOpacity * 0.45 : t.spillOpacity
        self.spillLayer.opacity = Float(min(1.0, spillBase + (1.0 - spillBase) * glow + 0.5 * pulled))
        // Pulled big, its light floods much of the screen (as in the concept).
        let spill = bounds.width * (t.spillSize + 4.0 * pulled)
        self.spillLayer.frame = bounds.insetBy(dx: -spill, dy: -spill)
        // Pulled big, the jelly thins out: the profile shows through it, as through a lens.
        self.bodyLayer.opacity = Float(1.0 - 0.5 * pulled)
        CATransaction.commit()
    }

    /// The magnified screen inside a pulled bubble.
    func setLens(image: CGImage?, contentsRect: CGRect, amount: CGFloat) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        if let image {
            if self.lensLayer.contents == nil || (self.lensLayer.contents as! CGImage) !== image {
                self.lensLayer.contents = image
            }
            self.lensLayer.contentsRect = contentsRect
            self.lensLayer.isHidden = false
            self.lensLayer.opacity = Float(amount)
        } else if !self.lensLayer.isHidden {
            self.lensLayer.isHidden = true
            self.lensLayer.contents = nil
        }
        CATransaction.commit()
    }

    /// The color the screen takes on for this gift: vivid, a little deep.
    static func flowColor(gift: ProfileGiftsContext.State.StarGift) -> UIColor {
        let (inner, outer) = AstraGiftBubbleView.colors(gift: gift)
        return inner.mixedWith(outer, alpha: 0.5).withMultiplied(hue: 1.0, saturation: 1.15, brightness: 1.0)
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        let bounds = self.bounds
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        self.glowLayer.frame = bounds
        self.lensLayer.frame = bounds
        self.lensMask.frame = bounds
        self.bodyLayer.frame = bounds
        self.bodyMask.frame = bounds
        self.rimLayer.frame = bounds
        self.innerContainer.frame = bounds
        self.innerMask.frame = bounds
        self.innerGlowLayer.frame = bounds
        self.innerEdgeLayer.frame = bounds
        self.shineLayer.frame = CGRect(x: bounds.width * 0.08, y: bounds.height * 0.03, width: bounds.width * 0.7, height: bounds.height * 0.46)
        self.specularLayer.frame = CGRect(x: bounds.width * 0.2, y: bounds.height * 0.12, width: bounds.width * 0.2, height: bounds.height * 0.12)
        let positions: [CGPoint] = [CGPoint(x: 0.28, y: 0.62), CGPoint(x: 0.72, y: 0.7), CGPoint(x: 0.4, y: 0.8), CGPoint(x: 0.66, y: 0.3), CGPoint(x: 0.24, y: 0.4), CGPoint(x: 0.56, y: 0.86)]
        for (i, sparkle) in self.sparkleLayers.enumerated() {
            sparkle.position = CGPoint(x: bounds.width * positions[i].x, y: bounds.height * positions[i].y)
        }
        // The gift in the middle of its bubble, about half as wide.
        let side = bounds.width * AstraBubbleTuning.current.stickerSize
        self.stickerLayer?.frame = CGRect(x: (bounds.width - side) / 2.0, y: bounds.height * 0.5 - side / 2.0, width: side, height: side)
        CATransaction.commit()
        self.updateShape(time: 0.0, pulled: 0.0, glow: 0.0)
    }
}

/// AstraGram: the colors of a gift's bubble (the header takes them on when it is touched).
public func astraGiftBubbleColors(gift: ProfileGiftsContext.State.StarGift) -> (UIColor, UIColor) {
    return AstraGiftBubbleView.colors(gift: gift)
}

private func astraColorsClose(_ a: UIColor, _ b: UIColor) -> Bool {
    var r1: CGFloat = 0, g1: CGFloat = 0, b1: CGFloat = 0, a1: CGFloat = 0
    var r2: CGFloat = 0, g2: CGFloat = 0, b2: CGFloat = 0, a2: CGFloat = 0
    a.getRed(&r1, green: &g1, blue: &b1, alpha: &a1)
    b.getRed(&r2, green: &g2, blue: &b2, alpha: &a2)
    return abs(r1 - r2) < 0.004 && abs(g1 - g2) < 0.004 && abs(b1 - b2) < 0.004
}

/// AstraGram: the bubbles' look in numbers. A file `Library/Caches/astra-bubbles.json` in the app's sandbox (written
/// by hand on a simulator) overrides any of them and is reread while the profile is open, so the look can be tuned
/// live. On a phone the file never exists and the defaults apply.
struct AstraBubbleTuning: Codable {
    var magnification: CGFloat = 1.22
    var soapTop: CGFloat = 0.16
    var soapMiddle: CGFloat = 0.2
    var soapBottom: CGFloat = 0.42
    var jellyTop: CGFloat = 0.8
    var jellyMiddle: CGFloat = 0.88
    var jellyBottom: CGFloat = 0.94
    var topWhite: CGFloat = 0.45
    var saturation: CGFloat = 1.35
    var brightness: CGFloat = 1.25
    var innerGlowWidth: CGFloat = 0.26
    var innerGlowAlpha: CGFloat = 0.3
    var innerEdgeWidth: CGFloat = 0.07
    var innerEdgeAlpha: CGFloat = 0.45
    var rimWidth: CGFloat = 1.6
    var rimAlpha: CGFloat = 0.9
    var shineAlpha: CGFloat = 0.32
    var specularAlpha: CGFloat = 0.9
    var stickerSize: CGFloat = 0.42
    var glowRadius: CGFloat = 0.34
    var glowOpacity: CGFloat = 0.75
    var spillOpacity: CGFloat = 0.6
    var spillSize: CGFloat = 1.8
    var radius: CGFloat = 19.5
    var eggHeight: CGFloat = 1.1
    var orbitScale: CGFloat = 1.2
    var orbitTilt: CGFloat = 0.55
    var orbitSpeed: CGFloat = 0.22
    var orbitSpeedMusic: CGFloat = 0.5

    init() {
    }

    init(from decoder: Decoder) throws {
        // Any field may be left out of the file.
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let d = AstraBubbleTuning()
        func value(_ key: CodingKeys, _ fallback: CGFloat) -> CGFloat {
            return (try? container.decodeIfPresent(CGFloat.self, forKey: key)) ?? nil ?? fallback
        }
        self.magnification = value(.magnification, d.magnification)
        self.soapTop = value(.soapTop, d.soapTop)
        self.soapMiddle = value(.soapMiddle, d.soapMiddle)
        self.soapBottom = value(.soapBottom, d.soapBottom)
        self.jellyTop = value(.jellyTop, d.jellyTop)
        self.jellyMiddle = value(.jellyMiddle, d.jellyMiddle)
        self.jellyBottom = value(.jellyBottom, d.jellyBottom)
        self.topWhite = value(.topWhite, d.topWhite)
        self.saturation = value(.saturation, d.saturation)
        self.brightness = value(.brightness, d.brightness)
        self.innerGlowWidth = value(.innerGlowWidth, d.innerGlowWidth)
        self.innerGlowAlpha = value(.innerGlowAlpha, d.innerGlowAlpha)
        self.innerEdgeWidth = value(.innerEdgeWidth, d.innerEdgeWidth)
        self.innerEdgeAlpha = value(.innerEdgeAlpha, d.innerEdgeAlpha)
        self.rimWidth = value(.rimWidth, d.rimWidth)
        self.rimAlpha = value(.rimAlpha, d.rimAlpha)
        self.shineAlpha = value(.shineAlpha, d.shineAlpha)
        self.specularAlpha = value(.specularAlpha, d.specularAlpha)
        self.stickerSize = value(.stickerSize, d.stickerSize)
        self.glowRadius = value(.glowRadius, d.glowRadius)
        self.glowOpacity = value(.glowOpacity, d.glowOpacity)
        self.spillOpacity = value(.spillOpacity, d.spillOpacity)
        self.spillSize = value(.spillSize, d.spillSize)
        self.radius = value(.radius, d.radius)
        self.eggHeight = value(.eggHeight, d.eggHeight)
        self.orbitScale = value(.orbitScale, d.orbitScale)
        self.orbitTilt = value(.orbitTilt, d.orbitTilt)
        self.orbitSpeed = value(.orbitSpeed, d.orbitSpeed)
        self.orbitSpeedMusic = value(.orbitSpeedMusic, d.orbitSpeedMusic)
    }

    static var current = AstraBubbleTuning()
    private static var fileDate: Date?

    private static var url: URL? {
        return FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first?.appendingPathComponent("astra-bubbles.json")
    }

    /// Rereads the file when it changed; true when the numbers did.
    static func reload() -> Bool {
        guard let url = AstraBubbleTuning.url, let date = (try? FileManager.default.attributesOfItem(atPath: url.path))?[.modificationDate] as? Date else {
            return false
        }
        if date == AstraBubbleTuning.fileDate {
            return false
        }
        AstraBubbleTuning.fileDate = date
        guard let data = try? Data(contentsOf: url), let value = try? JSONDecoder().decode(AstraBubbleTuning.self, from: data) else {
            return false
        }
        AstraBubbleTuning.current = value
        return true
    }
}
