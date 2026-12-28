import Foundation
import UIKit
import AVFoundation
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
        // The particles thin out towards the bottom, where the background ends.
        self.fade.colors = [UIColor.white.cgColor, UIColor.white.cgColor, UIColor.clear.cgColor]
        self.fade.locations = [0.0, 0.78, 1.0]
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

/// A photo, or a clip that plays round and round without sound (its file has none).
private final class AstraPlusMediaView: UIView {
    private let imageView = UIImageView()
    private let playerView = AstraPlayerView()
    private let shade = CAGradientLayer()
    private var player: AVQueuePlayer?
    private var looper: AVPlayerLooper?
    private var media: AstraPlusMedia?
    private let fileDisposable = MetaDisposable()
    private var observers: [NSObjectProtocol] = []

    override init(frame: CGRect) {
        super.init(frame: frame)

        self.isUserInteractionEnabled = false
        self.imageView.contentMode = .scaleAspectFill
        self.imageView.clipsToBounds = true
        self.playerView.playerLayer.videoGravity = .resizeAspectFill
        self.addSubview(self.imageView)
        self.addSubview(self.playerView)
        self.layer.addSublayer(self.shade)

        for name in [UIApplication.didBecomeActiveNotification, UIAccessibility.reduceMotionStatusDidChangeNotification] {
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
        if isSameFile {
            return
        }

        self.player?.pause()
        self.looper = nil
        self.player = nil
        self.playerView.playerLayer.player = nil
        self.imageView.image = nil
        self.fileDisposable.set((AstraPlusMediaStore.file(media)
        |> mapToSignal { path -> Signal<(String, UIImage?), NoError> in
            guard media.kind == .photo else {
                return .single((path, nil))
            }
            return .single((path, UIImage(contentsOfFile: path)?.preparingForDisplay()))
        }
        |> deliverOnMainQueue).start(next: { [weak self] path, image in
            guard let self, self.media?.id == media.id else {
                return
            }
            if media.kind == .photo {
                self.imageView.image = image
            } else {
                self.play(path: path)
            }
        }))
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
        if self.window != nil && !UIAccessibility.isReduceMotionEnabled {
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
        self.imageView.frame = self.bounds
        self.playerView.frame = self.bounds
        self.shade.frame = self.bounds
        CATransaction.commit()
    }
}
