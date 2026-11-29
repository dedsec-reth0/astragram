import Foundation
import UIKit
import CoreMotion
import TelegramCore

/// The physics behind the chat effects: each particle is a layer moved every frame by gravity, air drag and a sway of
/// its own. Gravity follows the phone's tilt, so snow falls toward whichever edge is down; a shake throws everything
/// about; a tap pushes the particles away from the finger; and snow, petals and leaves land on the input panel and lie
/// there for a few seconds before they melt away.
private enum AstraMotionKind {
    case fall
    case rise
    case twinkle
    case wander
}

private struct AstraParticleStyle {
    var images: [CGImage]
    /// On-screen width in points.
    var size: CGFloat
    var sizeRange: CGFloat
    var weight: Int
    /// The speed the particle settles at under gravity, in points per second.
    var terminal: CGFloat
    /// How far it sways sideways (points per second of sideways speed).
    var flutter: CGFloat
    var spin: CGFloat
    var spinRange: CGFloat
    var alpha: CGFloat
}

private struct AstraEffectSpec {
    var kind: AstraMotionKind
    var styles: [AstraParticleStyle]
    /// How many particles a full phone screen holds at the medium amount.
    var count: Int
    /// Whether particles come to rest on the ground (the top of the input panel).
    var settles: Bool
    /// A steady sideways wind, in points per second.
    var wind: CGFloat
}

private final class AstraParticle {
    let layer = CALayer()
    var style = 0
    var position = CGPoint()
    var velocity = CGVector()
    var angle: CGFloat = 0.0
    var spin: CGFloat = 0.0
    var size: CGFloat = 10.0
    var phase: CGFloat = 0.0
    var swayFrequency: CGFloat = 1.0
    var terminal: CGFloat = 40.0
    var flutter: CGFloat = 10.0
    var alpha: CGFloat = 1.0
    var age: CGFloat = 0.0
    var life: CGFloat = 4.0
    var settled = false
    var settledTime: CGFloat = 0.0
    var restDepth: CGFloat = 0.0
}

private var astraTintedImageCache: [String: CGImage] = [:]

/// `image` (white, drawn at 3x) recolored to `color`; emoji images are used as they are.
private func astraTinted(_ image: CGImage?, _ color: UIColor, key: String) -> CGImage? {
    guard let image else {
        return nil
    }
    if let cached = astraTintedImageCache[key] {
        return cached
    }
    let size = CGSize(width: CGFloat(image.width) / 3.0, height: CGFloat(image.height) / 3.0)
    let format = UIGraphicsImageRendererFormat()
    format.scale = 3.0
    format.opaque = false
    let result = UIGraphicsImageRenderer(size: size, format: format).image { context in
        UIImage(cgImage: image, scale: 3.0, orientation: .up).draw(in: CGRect(origin: .zero, size: size))
        context.cgContext.setBlendMode(.sourceIn)
        context.cgContext.setFillColor(color.withAlphaComponent(1.0).cgColor)
        context.cgContext.fill(CGRect(origin: .zero, size: size))
    }.cgImage
    if let result {
        astraTintedImageCache[key] = result
    }
    return result
}

private func astraRGB(_ rgb: UInt32) -> UIColor {
    return UIColor(red: CGFloat((rgb >> 16) & 0xff) / 255.0, green: CGFloat((rgb >> 8) & 0xff) / 255.0, blue: CGFloat(rgb & 0xff) / 255.0, alpha: 1.0)
}

/// The particle sizes match what the emitter version showed: the image's pixel width times the old cell scale.
private func astraEffectSpec(_ effect: AstraScreenEffect, sizeScale s: CGFloat) -> AstraEffectSpec? {
    func tinted(_ image: CGImage?, _ name: String, _ colors: [UInt32]) -> [CGImage] {
        return colors.compactMap { astraTinted(image, astraRGB($0), key: "\(name)-\($0)") }
    }
    func px(_ image: CGImage?) -> CGFloat {
        return CGFloat(image?.width ?? 60)
    }
    switch effect.resolved {
    case .snow:
        let crystal = AstraParticleImages.crystal, flake = AstraParticleImages.snowflake
        return AstraEffectSpec(kind: .fall, styles: [
            AstraParticleStyle(images: tinted(flake, "flake", [0xffffff]), size: px(flake) * 0.15 * s, sizeRange: px(flake) * 0.06 * s, weight: 5, terminal: 28.0, flutter: 8.0, spin: 0.0, spinRange: 0.0, alpha: 0.5),
            AstraParticleStyle(images: tinted(flake, "flake", [0xffffff]), size: px(flake) * 0.3 * s, sizeRange: px(flake) * 0.12 * s, weight: 4, terminal: 44.0, flutter: 12.0, spin: 0.0, spinRange: 0.0, alpha: 0.9),
            AstraParticleStyle(images: tinted(crystal, "crystal", [0xffffff]), size: px(crystal) * 0.42 * s, sizeRange: px(crystal) * 0.12 * s, weight: 2, terminal: 56.0, flutter: 16.0, spin: 0.25, spinRange: 0.9, alpha: 0.95)
        ], count: 90, settles: true, wind: 4.0)
    case .sakura:
        let petal = AstraParticleImages.petal
        return AstraEffectSpec(kind: .fall, styles: [
            AstraParticleStyle(images: tinted(petal, "petal", [0xffc4d6, 0xff9ebb, 0xffe0ea, 0xffb3c9]), size: px(petal) * 0.36 * s, sizeRange: px(petal) * 0.12 * s, weight: 1, terminal: 50.0, flutter: 34.0, spin: 1.1, spinRange: 2.6, alpha: 0.95)
        ], count: 38, settles: true, wind: 12.0)
    case .leaves:
        let leaf = AstraParticleImages.leaf
        return AstraEffectSpec(kind: .fall, styles: [
            AstraParticleStyle(images: tinted(leaf, "leaf", [0xe5622a, 0xf2a93b, 0xc1392b, 0xd98e32]), size: px(leaf) * 0.4 * s, sizeRange: px(leaf) * 0.12 * s, weight: 1, terminal: 58.0, flutter: 40.0, spin: 1.0, spinRange: 3.0, alpha: 0.97)
        ], count: 28, settles: true, wind: -14.0)
    case .stars:
        let sparkle = AstraParticleImages.sparkle
        return AstraEffectSpec(kind: .twinkle, styles: [
            AstraParticleStyle(images: tinted(sparkle, "sparkle", [0xffffff, 0xfff2c4, 0xcfe3ff]), size: px(sparkle) * 0.38 * s, sizeRange: px(sparkle) * 0.16 * s, weight: 1, terminal: 0.0, flutter: 0.0, spin: 0.4, spinRange: 0.8, alpha: 0.95)
        ], count: 18, settles: false, wind: 0.0)
    case .hearts:
        let heart = AstraParticleImages.heart
        return AstraEffectSpec(kind: .rise, styles: [
            AstraParticleStyle(images: tinted(heart, "heart", [0xff4f81, 0xff8fb1, 0xe0245e]), size: px(heart) * 0.38 * s, sizeRange: px(heart) * 0.14 * s, weight: 1, terminal: 46.0, flutter: 14.0, spin: 0.0, spinRange: 0.8, alpha: 0.9)
        ], count: 24, settles: false, wind: 0.0)
    case .fireflies:
        let glow = AstraParticleImages.glow
        return AstraEffectSpec(kind: .wander, styles: [
            AstraParticleStyle(images: tinted(glow, "glow", [0xfff3a3, 0xd9ff8a, 0xffd36e]), size: px(glow) * 0.4 * s, sizeRange: px(glow) * 0.18 * s, weight: 1, terminal: 18.0, flutter: 22.0, spin: 0.0, spinRange: 0.0, alpha: 0.95)
        ], count: 22, settles: false, wind: 0.0)
    case .custom:
        let settings = AstraGramSettings.current
        let symbolScale = CGFloat(max(30, min(300, settings.customEffectSize))) / 100.0
        let speed = CGFloat(max(20, min(300, settings.customEffectSpeed))) / 100.0
        let wind = CGFloat(max(-100, min(100, settings.customEffectWind))) / 100.0
        let images = astraCustomEffectSymbols(settings.customEffectSymbols).compactMap { astraSymbolImage($0) }
        let width = CGFloat(images.first?.width ?? 128)
        return AstraEffectSpec(kind: settings.customEffectRise ? .rise : .fall, styles: [
            AstraParticleStyle(images: images, size: width * 0.3 * symbolScale * s, sizeRange: width * 0.1 * symbolScale * s, weight: 1, terminal: 50.0 * speed, flutter: 14.0 * speed, spin: settings.customEffectSpin ? 0.8 : 0.0, spinRange: settings.customEffectSpin ? 2.0 : 0.0, alpha: 1.0)
        ], count: 34, settles: !settings.customEffectRise, wind: 60.0 * wind)
    case .off, .auto:
        return nil
    }
}

private final class AstraDisplayLinkTarget: NSObject {
    weak var simulation: AstraEffectSimulation?

    @objc func tick(_ link: CADisplayLink) {
        self.simulation?.tick(link)
    }
}

/// Runs the particles of one effect inside `hostLayer`.
final class AstraEffectSimulation {
    private let hostLayer: CALayer
    private var spec: AstraEffectSpec?
    private var particles: [AstraParticle] = []
    private var size = CGSize()
    private var displayLink: CADisplayLink?
    private let motion = CMMotionManager()
    private var lastTimestamp: CFTimeInterval = 0.0
    private var time: CGFloat = 0.0
    /// The unit vector gravity pulls along, in screen coordinates (down is +y).
    private var gravity = CGVector(dx: 0.0, dy: 1.0)
    private var pendingShake = CGVector()
    /// The distance from the bottom edge to the ground the particles land on.
    var groundInset: CGFloat = 0.0
    var isRunning: Bool {
        return self.displayLink != nil
    }

    init(hostLayer: CALayer) {
        self.hostLayer = hostLayer
    }

    deinit {
        self.displayLink?.invalidate()
        self.motion.stopDeviceMotionUpdates()
    }

    /// Sets the effect, the amount (a multiplier of the medium count) and the area, and fills the area at once.
    func configure(effect: AstraScreenEffect, density: CGFloat, sizeScale: CGFloat, size: CGSize) {
        for particle in self.particles {
            particle.layer.removeFromSuperlayer()
        }
        self.particles = []
        self.size = size
        guard size.width > 1.0, size.height > 1.0, let spec = astraEffectSpec(effect, sizeScale: sizeScale), !spec.styles.isEmpty else {
            self.spec = nil
            self.stop()
            return
        }
        self.spec = spec
        let area = (size.width * size.height) / (393.0 * 852.0)
        let count = max(4, min(220, Int((CGFloat(spec.count) * density * max(0.3, area)).rounded())))
        let totalWeight = spec.styles.reduce(0) { $0 + max(1, $1.weight) }
        var styleIndices: [Int] = []
        for (index, style) in spec.styles.enumerated() {
            let share = Int((CGFloat(count) * CGFloat(max(1, style.weight)) / CGFloat(totalWeight)).rounded())
            styleIndices += Array(repeating: index, count: max(1, share))
        }
        // Smaller (farther) particles first, so bigger ones are drawn in front.
        styleIndices.sort { spec.styles[$0].size < spec.styles[$1].size }
        for styleIndex in styleIndices {
            let particle = AstraParticle()
            particle.style = styleIndex
            particle.layer.contentsGravity = .resizeAspect
            particle.layer.actions = ["position": NSNull(), "bounds": NSNull(), "transform": NSNull(), "opacity": NSNull(), "contents": NSNull()]
            self.reset(particle, spec: spec, anywhere: true)
            self.hostLayer.addSublayer(particle.layer)
            self.particles.append(particle)
        }
        self.render()
    }

    func start() {
        guard self.displayLink == nil, self.spec != nil else {
            return
        }
        let target = AstraDisplayLinkTarget()
        target.simulation = self
        let link = CADisplayLink(target: target, selector: #selector(AstraDisplayLinkTarget.tick(_:)))
        link.preferredFrameRateRange = CAFrameRateRange(minimum: 30.0, maximum: 60.0, preferred: 60.0)
        link.add(to: .main, forMode: .common)
        self.displayLink = link
        self.lastTimestamp = 0.0
        if self.motion.isDeviceMotionAvailable {
            self.motion.deviceMotionUpdateInterval = 1.0 / 30.0
            self.motion.startDeviceMotionUpdates(to: .main) { [weak self] data, _ in
                guard let self, let data else {
                    return
                }
                self.updateMotion(data)
            }
        }
    }

    func stop() {
        self.displayLink?.invalidate()
        self.displayLink = nil
        self.motion.stopDeviceMotionUpdates()
    }

    private func updateMotion(_ data: CMDeviceMotion) {
        // Device x points right and y up; the screen's y points down. Portrait only: the chat follows the device in
        // the other orientations, where tilt would mean something else, so it keeps plain "down" there.
        var target = CGVector(dx: CGFloat(data.gravity.x), dy: CGFloat(-data.gravity.y))
        let length = sqrt(target.dx * target.dx + target.dy * target.dy)
        if self.size.width > self.size.height {
            target = CGVector(dx: 0.0, dy: 1.0)
        } else if length < 0.3 {
            // Lying flat: pull gently back toward the bottom of the screen.
            let blend = (0.3 - length) / 0.3
            target = CGVector(dx: target.dx * (1.0 - blend), dy: target.dy * (1.0 - blend) + blend)
        }
        let norm = max(0.001, sqrt(target.dx * target.dx + target.dy * target.dy))
        let unit = CGVector(dx: target.dx / norm, dy: target.dy / norm)
        self.gravity = CGVector(dx: self.gravity.dx + (unit.dx - self.gravity.dx) * 0.2, dy: self.gravity.dy + (unit.dy - self.gravity.dy) * 0.2)
        let g = max(0.001, sqrt(self.gravity.dx * self.gravity.dx + self.gravity.dy * self.gravity.dy))
        self.gravity = CGVector(dx: self.gravity.dx / g, dy: self.gravity.dy / g)

        let shake = CGVector(dx: CGFloat(data.userAcceleration.x), dy: CGFloat(-data.userAcceleration.y))
        let shakeMagnitude = sqrt(shake.dx * shake.dx + shake.dy * shake.dy)
        if shakeMagnitude > 0.5 && self.size.width <= self.size.height {
            // The phone moves one way, the particles keep going the other.
            self.pendingShake = CGVector(dx: self.pendingShake.dx - shake.dx * 520.0, dy: self.pendingShake.dy - shake.dy * 520.0)
        }
    }

    /// A tap at `point`: particles nearby are blown away from it.
    func push(at point: CGPoint) {
        let radius: CGFloat = 120.0
        for particle in self.particles {
            let dx = particle.position.x - point.x
            let dy = particle.position.y - point.y
            let distance = sqrt(dx * dx + dy * dy)
            guard distance < radius else {
                continue
            }
            let strength = 1.0 - distance / radius
            let nx = distance > 0.5 ? dx / distance : CGFloat.random(in: -1.0 ... 1.0)
            let ny = distance > 0.5 ? dy / distance : -1.0
            particle.velocity.dx += nx * strength * 520.0
            particle.velocity.dy += ny * strength * 520.0 - strength * 120.0
            particle.spin += CGFloat.random(in: -3.0 ... 3.0) * strength
            if particle.settled {
                particle.settled = false
                particle.settledTime = 0.0
            }
        }
    }

    private var groundY: CGFloat {
        return self.size.height - max(0.0, self.groundInset)
    }

    private func reset(_ particle: AstraParticle, spec: AstraEffectSpec, anywhere: Bool) {
        let style = spec.styles[particle.style]
        particle.size = max(3.0, style.size + CGFloat.random(in: -1.0 ... 1.0) * style.sizeRange)
        if !style.images.isEmpty {
            particle.layer.contents = style.images[Int.random(in: 0 ..< style.images.count)]
        }
        particle.layer.bounds = CGRect(x: 0.0, y: 0.0, width: particle.size, height: particle.size)
        // Smaller particles are farther away: they fall slower and sway less (parallax).
        let depth = max(0.55, min(1.2, particle.size / max(1.0, style.size)))
        particle.terminal = style.terminal * depth * CGFloat.random(in: 0.8 ... 1.2)
        particle.flutter = style.flutter * CGFloat.random(in: 0.6 ... 1.3)
        particle.swayFrequency = CGFloat.random(in: 0.5 ... 1.3)
        particle.phase = CGFloat.random(in: 0.0 ... (2.0 * .pi))
        particle.spin = style.spin + CGFloat.random(in: -1.0 ... 1.0) * style.spinRange / 2.0
        particle.angle = CGFloat.random(in: 0.0 ... (2.0 * .pi))
        particle.alpha = style.alpha * CGFloat.random(in: 0.75 ... 1.0)
        particle.age = 0.0
        particle.settled = false
        particle.settledTime = 0.0
        particle.restDepth = CGFloat.random(in: 0.15 ... 0.45) * particle.size
        let margin = particle.size + 8.0
        switch spec.kind {
        case .twinkle:
            particle.life = CGFloat.random(in: 2.6 ... 4.4)
            particle.age = anywhere ? CGFloat.random(in: 0.0 ... particle.life) : 0.0
            particle.position = CGPoint(x: CGFloat.random(in: 0.0 ... self.size.width), y: CGFloat.random(in: 0.0 ... self.size.height))
            particle.velocity = CGVector()
        case .fall, .rise, .wander:
            let sign: CGFloat = spec.kind == .fall ? 1.0 : -1.0
            let pull = CGVector(dx: self.gravity.dx * sign, dy: self.gravity.dy * sign)
            particle.life = .greatestFiniteMagnitude
            if anywhere {
                particle.position = CGPoint(x: CGFloat.random(in: 0.0 ... self.size.width), y: CGFloat.random(in: 0.0 ... self.size.height))
            } else {
                // Enter from the edge the particles drift away from.
                let weights = [max(0.0, pull.dy), max(0.0, -pull.dy), max(0.0, pull.dx), max(0.0, -pull.dx)]
                let total = max(0.001, weights.reduce(0.0, +))
                var pick = CGFloat.random(in: 0.0 ... total)
                var edge = 0
                for (i, w) in weights.enumerated() {
                    if pick <= w {
                        edge = i
                        break
                    }
                    pick -= w
                }
                switch edge {
                case 0: particle.position = CGPoint(x: CGFloat.random(in: -20.0 ... self.size.width + 20.0), y: -margin)
                case 1: particle.position = CGPoint(x: CGFloat.random(in: -20.0 ... self.size.width + 20.0), y: self.size.height + margin)
                case 2: particle.position = CGPoint(x: -margin, y: CGFloat.random(in: -20.0 ... self.size.height + 20.0))
                default: particle.position = CGPoint(x: self.size.width + margin, y: CGFloat.random(in: -20.0 ... self.size.height + 20.0))
                }
            }
            particle.velocity = CGVector(dx: pull.dx * particle.terminal, dy: pull.dy * particle.terminal)
        }
    }

    fileprivate func tick(_ link: CADisplayLink) {
        let now = link.timestamp
        let dt = self.lastTimestamp == 0.0 ? 1.0 / 60.0 : CGFloat(min(1.0 / 20.0, max(0.0, now - self.lastTimestamp)))
        self.lastTimestamp = now
        self.step(dt)
        self.render()
    }

    private func step(_ dt: CGFloat) {
        guard let spec = self.spec else {
            return
        }
        self.time += dt
        var shake = self.pendingShake
        self.pendingShake = CGVector()
        let shakeLength = sqrt(shake.dx * shake.dx + shake.dy * shake.dy)
        if shakeLength > 900.0 {
            shake = CGVector(dx: shake.dx / shakeLength * 900.0, dy: shake.dy / shakeLength * 900.0)
        }
        let hasShake = shake.dx != 0.0 || shake.dy != 0.0
        let ground = self.groundY
        let width = self.size.width, height = self.size.height
        let drag = 1.0 - exp(-1.8 * dt)
        let settledLimit = Int(CGFloat(self.particles.count) * 0.35)
        var settledCount = 0
        for particle in self.particles where particle.settled {
            settledCount += 1
        }

        for particle in self.particles {
            if hasShake {
                particle.velocity.dx += shake.dx * CGFloat.random(in: 0.6 ... 1.2)
                particle.velocity.dy += shake.dy * CGFloat.random(in: 0.6 ... 1.2)
                if particle.settled {
                    particle.settled = false
                    particle.settledTime = 0.0
                    settledCount -= 1
                }
            }
            particle.angle += particle.spin * dt
            // Tap and shake spins wear off.
            let style = spec.styles[particle.style]
            particle.spin += (style.spin - particle.spin) * (1.0 - exp(-0.8 * dt))

            switch spec.kind {
            case .twinkle:
                particle.age += dt
                particle.velocity.dx *= exp(-2.5 * dt)
                particle.velocity.dy *= exp(-2.5 * dt)
                // Stars drift a little against the tilt, as if far behind the screen.
                particle.position.x += (particle.velocity.dx - self.gravity.dx * 6.0) * dt
                particle.position.y += (particle.velocity.dy - (self.gravity.dy - 1.0) * 6.0) * dt
                if particle.age >= particle.life || particle.position.x < -40.0 || particle.position.x > width + 40.0 || particle.position.y < -40.0 || particle.position.y > height + 40.0 {
                    self.reset(particle, spec: spec, anywhere: false)
                }
                continue
            case .fall, .rise, .wander:
                break
            }

            if particle.settled {
                particle.settledTime += dt
                // Lying on the ground: slide along it when the phone tilts, with friction.
                particle.velocity.dx += self.gravity.dx * 260.0 * dt
                particle.velocity.dx *= exp(-5.0 * dt)
                particle.velocity.dy = 0.0
                particle.position.x += particle.velocity.dx * dt
                particle.position.y = ground - particle.size / 2.0 + particle.restDepth
                if particle.settledTime > 6.0 || particle.position.x < -particle.size || particle.position.x > width + particle.size || self.gravity.dy < 0.2 {
                    self.reset(particle, spec: spec, anywhere: false)
                    settledCount -= 1
                }
                continue
            }

            let sign: CGFloat = spec.kind == .fall ? 1.0 : -1.0
            let pull = CGVector(dx: self.gravity.dx * sign, dy: self.gravity.dy * sign)
            // The air: a sway across the direction of fall, plus the effect's wind.
            let across = CGVector(dx: -pull.dy, dy: pull.dx)
            var sway = sin(self.time * particle.swayFrequency + particle.phase) * particle.flutter
            if spec.kind == .wander {
                sway += sin(self.time * particle.swayFrequency * 2.3 + particle.phase * 1.7) * particle.flutter * 0.7
            }
            let target = CGVector(dx: pull.dx * particle.terminal + across.dx * sway + spec.wind, dy: pull.dy * particle.terminal + across.dy * sway)
            particle.velocity.dx += (target.dx - particle.velocity.dx) * drag
            particle.velocity.dy += (target.dy - particle.velocity.dy) * drag
            let speed = sqrt(particle.velocity.dx * particle.velocity.dx + particle.velocity.dy * particle.velocity.dy)
            if speed > 1400.0 {
                particle.velocity = CGVector(dx: particle.velocity.dx / speed * 1400.0, dy: particle.velocity.dy / speed * 1400.0)
            }
            particle.position.x += particle.velocity.dx * dt
            particle.position.y += particle.velocity.dy * dt
            // Leaves and petals tip with their sway.
            if style.flutter > 25.0 {
                particle.angle += cos(self.time * particle.swayFrequency + particle.phase) * 0.9 * dt
            }

            if spec.kind == .wander {
                particle.age += dt
            }

            if spec.settles && spec.kind == .fall && self.gravity.dy > 0.55 && settledCount < settledLimit && particle.velocity.dy > 0.0 && particle.position.y + particle.size / 2.0 - particle.restDepth >= ground && particle.position.y < ground + particle.size && particle.position.x > 0.0 && particle.position.x < width {
                particle.settled = true
                particle.settledTime = 0.0
                particle.velocity = CGVector(dx: particle.velocity.dx * 0.2, dy: 0.0)
                particle.spin = 0.0
                settledCount += 1
                continue
            }

            let margin = particle.size + 60.0
            if particle.position.x < -margin || particle.position.x > width + margin || particle.position.y < -margin || particle.position.y > height + margin {
                self.reset(particle, spec: spec, anywhere: false)
            }
        }
    }

    private func render() {
        guard let spec = self.spec else {
            return
        }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        for particle in self.particles {
            particle.layer.position = particle.position
            particle.layer.setAffineTransform(CGAffineTransform(rotationAngle: particle.angle))
            var opacity = particle.alpha
            switch spec.kind {
            case .twinkle:
                opacity *= max(0.0, sin(.pi * particle.age / particle.life))
            case .wander:
                opacity *= 0.55 + 0.45 * sin(particle.age * 2.2 + particle.phase)
            case .fall, .rise:
                if particle.settled && particle.settledTime > 4.5 {
                    // Melting away.
                    opacity *= max(0.0, 1.0 - (particle.settledTime - 4.5) / 1.5)
                }
            }
            particle.layer.opacity = Float(opacity)
        }
        CATransaction.commit()
    }
}
