import Foundation
import UIKit
import AVFoundation
import CoreImage
import ImageIO
import SwiftSignalKit
import Display
import TelegramCore

/// AstraGram: what stands behind a profile with Plus besides its colours: a photo or a silent clip, and an effect that
/// drifts over them. Takes no touches.

extension AstraScreenEffect {
    /// The app's own effects, by the names the server keeps (`AstraPlus.effects`).
    init?(plusEffect: String) {
        switch plusEffect {
        case "snow":
            self = .snow
        case "sakura":
            self = .sakura
        case "leaves":
            self = .leaves
        case "stars":
            self = .stars
        case "hearts":
            self = .hearts
        case "fireflies":
            self = .fireflies
        default:
            return nil
        }
    }
}

public final class AstraPlusSceneView: UIView {
    private var mediaView: AstraPlusMediaView?
    private var effectView: AstraPlusEffectView?

    override public init(frame: CGRect) {
        super.init(frame: frame)

        self.isUserInteractionEnabled = false
        self.clipsToBounds = true
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    /// The account's own profile as it stood last: the size of its background, and the avatar over it. The screen that
    /// chooses the part of a background shows the same.
    public static var ownProfile: (size: CGSize, avatar: CGRect)?

    public static func isNeeded(for look: AstraPlusLook?) -> Bool {
        return look?.media != nil || look?.effect.flatMap(AstraScreenEffect.init(plusEffect:)) != nil
    }

    /// `isOnDark`: the background is dark or coloured, so white particles show on it.
    public func update(look: AstraPlusLook, isOnDark: Bool) {
        if let media = look.media {
            let view: AstraPlusMediaView
            if let current = self.mediaView {
                view = current
            } else {
                view = AstraPlusMediaView(frame: self.bounds)
                self.mediaView = view
                self.insertSubview(view, at: 0)
            }
            view.update(media: media)
        } else if let mediaView = self.mediaView {
            self.mediaView = nil
            mediaView.removeFromSuperview()
        }

        if let effect = look.effect.flatMap(AstraScreenEffect.init(plusEffect:)), !UIAccessibility.isReduceMotionEnabled {
            let view: AstraPlusEffectView
            if let current = self.effectView {
                view = current
            } else {
                view = AstraPlusEffectView(frame: self.bounds)
                self.effectView = view
                self.addSubview(view)
            }
            view.update(effect: effect, isOnDark: isOnDark)
        } else if let effectView = self.effectView {
            self.effectView = nil
            effectView.removeFromSuperview()
        }
    }

    override public func layoutSubviews() {
        super.layoutSubviews()

        self.mediaView?.frame = self.bounds
        self.effectView?.frame = self.bounds
    }
}

private final class AstraPlusEffectView: UIView {
    private let emitter = CAEmitterLayer()
    private let fade = CAGradientLayer()
    private var effect: AstraScreenEffect?
    private var isOnDark = true
    private var configuredSize = CGSize()

    override init(frame: CGRect) {
        super.init(frame: frame)

        self.isUserInteractionEnabled = false
        // The particles thin out behind the status bar, and end above the name: there they would mix with white texts.
        self.fade.colors = [UIColor(white: 1.0, alpha: 0.25).cgColor, UIColor.white.cgColor, UIColor.white.cgColor, UIColor.clear.cgColor]
        self.fade.locations = [0.1, 0.26, 0.46, 0.66]
        self.layer.mask = self.fade
        self.layer.addSublayer(self.emitter)
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    func update(effect: AstraScreenEffect, isOnDark: Bool) {
        if self.effect == effect && self.isOnDark == isOnDark {
            return
        }
        self.effect = effect
        self.isOnDark = isOnDark
        self.configuredSize = CGSize()
        self.setNeedsLayout()
    }

    override func layoutSubviews() {
        super.layoutSubviews()

        let size = self.bounds.size
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        defer {
            CATransaction.commit()
        }
        self.fade.frame = self.bounds
        self.emitter.frame = self.bounds
        // Pulling the profile changes the height all the time: the particles start anew only for a really new size.
        guard let effect = self.effect, size.width > 1.0, size.height > 1.0, self.configuredSize.width != size.width || abs(self.configuredSize.height - size.height) > 100.0 else {
            return
        }
        self.configuredSize = size
        let density = Float(min(1.0, size.width * size.height / (390.0 * 844.0) * 1.6))
        astraConfigureEmitter(self.emitter, effect: effect, size: size, density: density, particleScale: 0.9)
        if !self.isOnDark, [.snow, .stars, .fireflies].contains(effect) {
            for cell in self.emitter.emitterCells ?? [] {
                cell.color = UIColor(rgb: effect == .fireflies ? 0xE0A020 : 0x8FB4E6).cgColor
            }
        }
        // As if it had been going for a while, not from an empty sky.
        self.emitter.beginTime = CACurrentMediaTime() - CFTimeInterval(size.height / 25.0)
    }
}

private final class AstraPlayerView: UIView {
    override static var layerClass: AnyClass {
        return AVPlayerLayer.self
    }

    var playerLayer: AVPlayerLayer {
        return self.layer as! AVPlayerLayer
    }
}

/// Where a picture of `content` size stands in `size`, by what its owner chose. Never leaves the space without a part of it.
func astraPlusCropRect(content: CGSize, in size: CGSize, crop: AstraPlusCrop) -> CGRect {
    guard content.width > 0.0, content.height > 0.0, size.width > 0.0, size.height > 0.0 else {
        return CGRect(origin: CGPoint(), size: size)
    }
    let zoom = max(astraPlusMinZoom(content: content, in: size), min(CGFloat(AstraPlusCrop.maxZoom), CGFloat(crop.zoom)))
    let scale = max(size.width / content.width, size.height / content.height) * zoom
    let scaled = CGSize(width: content.width * scale, height: content.height * scale)
    return CGRect(origin: CGPoint(x: (size.width - scaled.width) * CGFloat(crop.x), y: (size.height - scaled.height) * CGFloat(crop.y)), size: scaled)
}

/// The zoom that shows all of the picture.
func astraPlusMinZoom(content: CGSize, in size: CGSize) -> CGFloat {
    let sides = [size.width / max(1.0, content.width), size.height / max(1.0, content.height)]
    return sides.min()! / max(0.0001, sides.max()!)
}

/// A photo, or a clip that plays round and round without sound (its file has none).
final class AstraPlusMediaView: UIView {
    /// Behind a picture smaller than the space: its own blurred copy.
    private let backdropView = UIImageView()
    private let imageView = UIImageView()
    private let playerView = AstraPlayerView()
    private let shade = CAGradientLayer()
    /// Behind a chat's messages: dimmed the same all over, and still in Low Power Mode.
    private let isInChat: Bool
    private var player: AVQueuePlayer?
    private var looper: AVPlayerLooper?
    private var media: AstraPlusMedia?
    private var path: String?
    private let fileDisposable = MetaDisposable()
    private var observers: [NSObjectProtocol] = []

    /// Of the photo or the clip, once its file is here.
    private(set) var contentSize: CGSize?
    var contentSizeUpdated: (() -> Void)?

    init(frame: CGRect, isInChat: Bool = false) {
        self.isInChat = isInChat
        super.init(frame: frame)

        self.isUserInteractionEnabled = false
        self.clipsToBounds = true
        self.backdropView.contentMode = .scaleAspectFill
        self.backdropView.clipsToBounds = true
        self.imageView.contentMode = .scaleAspectFill
        self.imageView.clipsToBounds = true
        self.playerView.playerLayer.videoGravity = .resizeAspectFill
        self.addSubview(self.backdropView)
        self.addSubview(self.imageView)
        self.addSubview(self.playerView)
        self.layer.addSublayer(self.shade)

        for name in [UIApplication.didBecomeActiveNotification, UIAccessibility.reduceMotionStatusDidChangeNotification, .NSProcessInfoPowerStateDidChange] {
            self.observers.append(NotificationCenter.default.addObserver(forName: name, object: nil, queue: .main, using: { [weak self] _ in
                self?.updatePlayback()
            }))
        }
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    deinit {
        for observer in self.observers {
            NotificationCenter.default.removeObserver(observer)
        }
        self.fileDisposable.dispose()
    }

    func update(media: AstraPlusMedia) {
        if self.media == media {
            return
        }
        let isSameFile = self.media?.id == media.id
        self.media = media

        // The texts are white, and the bottom goes over into the profile's colour.
        let color = UIColor(rgb: UInt32(bitPattern: media.color))
        self.backgroundColor = color
        self.shade.colors = [UIColor(white: 0.0, alpha: 0.28).cgColor, UIColor(white: 0.0, alpha: 0.12).cgColor, color.withAlphaComponent(0.55).cgColor, color.cgColor]
        self.shade.locations = [0.0, 0.35, 0.78, 1.0]
        if self.isInChat {
            self.shade.colors = [UIColor(white: 0.0, alpha: 0.24).cgColor, UIColor(white: 0.0, alpha: 0.24).cgColor]
            self.shade.locations = nil
        }
        if isSameFile {
            self.updateBackdrop()
            self.setNeedsLayout()
            return
        }

        self.path = nil
        self.contentSize = nil
        self.backdropView.image = nil
        self.player?.pause()
        self.looper = nil
        self.player = nil
        self.playerView.playerLayer.player = nil
        self.imageView.image = nil
        self.fileDisposable.set((AstraPlusMediaStore.file(media)
        |> mapToSignal { path -> Signal<(String, UIImage?, CGSize?), NoError> in
            guard media.kind == .photo else {
                let track = AVURLAsset(url: URL(fileURLWithPath: path)).tracks(withMediaType: .video).first
                let size = track.map { CGRect(origin: CGPoint(), size: $0.naturalSize).applying($0.preferredTransform).size }
                return .single((path, nil, size))
            }
            let image = UIImage(contentsOfFile: path)?.preparingForDisplay()
            return .single((path, image, image?.size))
        }
        |> deliverOnMainQueue).start(next: { [weak self] path, image, size in
            guard let self, self.media?.id == media.id else {
                return
            }
            self.path = path
            self.contentSize = size
            self.updateBackdrop()
            self.setNeedsLayout()
            self.contentSizeUpdated?()
            if media.kind == .photo {
                self.imageView.image = image
            } else {
                self.play(path: path)
            }
        }))
    }

    /// Made only for a picture that leaves a part of the space free.
    private func updateBackdrop() {
        guard let media = self.media, let path = self.path, (media.crop?.zoom ?? 1.0) < 1.0, self.backdropView.image == nil else {
            return
        }
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let image = astraPlusBackdrop(path: path, kind: media.kind)
            DispatchQueue.main.async {
                if let self, self.media?.id == media.id {
                    self.backdropView.image = image
                }
            }
        }
    }

    private func play(path: String) {
        let player = AVQueuePlayer()
        player.isMuted = true
        player.preventsDisplaySleepDuringVideoPlayback = false
        player.allowsExternalPlayback = false
        self.looper = AVPlayerLooper(player: player, templateItem: AVPlayerItem(url: URL(fileURLWithPath: path)))
        self.player = player
        self.playerView.playerLayer.player = player
        self.updatePlayback()
    }

    private func updatePlayback() {
        guard let player = self.player else {
            return
        }
        // Asked for less motion, the clip stands on its first frame.
        if self.window != nil && !UIAccessibility.isReduceMotionEnabled && !(self.isInChat && ProcessInfo.processInfo.isLowPowerModeEnabled) {
            player.play()
        } else {
            player.pause()
        }
    }

    override func didMoveToWindow() {
        super.didMoveToWindow()

        self.updatePlayback()
    }

    override func layoutSubviews() {
        super.layoutSubviews()

        CATransaction.begin()
        CATransaction.setDisableActions(true)
        let crop = self.media?.crop ?? .standard
        let contentFrame = self.contentSize.map { astraPlusCropRect(content: $0, in: self.bounds.size, crop: crop) } ?? self.bounds
        self.backdropView.frame = self.bounds
        self.backdropView.isHidden = crop.zoom >= 1.0
        self.imageView.frame = contentFrame
        self.playerView.frame = contentFrame
        self.shade.frame = self.bounds
        CATransaction.commit()
    }
}

private func astraPlusBackdrop(path: String, kind: AstraPlusMedia.Kind) -> UIImage? {
    let side: CGFloat = 96.0
    let small: CGImage?
    if kind == .photo {
        small = CGImageSourceCreateWithURL(URL(fileURLWithPath: path) as CFURL, nil).flatMap { source in
            return CGImageSourceCreateThumbnailAtIndex(source, 0, [
                kCGImageSourceCreateThumbnailFromImageAlways: true,
                kCGImageSourceCreateThumbnailWithTransform: true,
                kCGImageSourceThumbnailMaxPixelSize: side
            ] as CFDictionary)
        }
    } else {
        let generator = AVAssetImageGenerator(asset: AVURLAsset(url: URL(fileURLWithPath: path)))
        generator.appliesPreferredTrackTransform = true
        generator.maximumSize = CGSize(width: side, height: side)
        small = try? generator.copyCGImage(at: .zero, actualTime: nil)
    }
    guard let small else {
        return nil
    }
    let image = CIImage(cgImage: small)
    let blurred = image.clampedToExtent().applyingFilter("CIGaussianBlur", parameters: [kCIInputRadiusKey: 7.0])
    return CIContext().createCGImage(blurred, from: image.extent).map { UIImage(cgImage: $0) }
}
