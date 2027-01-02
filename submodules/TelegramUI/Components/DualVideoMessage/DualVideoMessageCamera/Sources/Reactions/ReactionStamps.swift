import CoreImage
import DualRoundVideoModel
import Foundation
import UIKit

/// AstraGram: the reactions drawn into the recorded picture. Telegram plays a reaction only on the recording screen and
/// the message has no place for it, so nobody saw it afterwards; in the picture everybody does, in any Telegram app.
@available(iOS 17.0, *)
final class ReactionStamps {
    /// How long one is seen, in seconds.
    static let duration = 2.2
    private static let side = 320

    private let lock = NSLock()
    private var items: [(time: Double, picture: CIImage)] = []

    /// Main queue; its time is the cameras' clock's.
    func add(_ reaction: DualRoundVideoReaction) {
        guard let picture = Self.picture(of: reaction.kind) else {
            return
        }
        self.lock.lock()
        self.items.append((reaction.time, picture))
        self.lock.unlock()
    }

    /// Capture queue: `image` itself while there is nothing to draw on it.
    func apply(to image: CIImage, at time: Double) -> CIImage {
        self.lock.lock()
        self.items.removeAll(where: { time - $0.time >= Self.duration })
        let items = self.items
        self.lock.unlock()

        var result = image
        for item in items {
            guard let look = Self.look(at: time - item.time) else {
                continue
            }
            let extent = image.extent
            // The circle shows about the picture's middle square.
            let square = min(extent.width, extent.height)
            let size = square * 0.34 * look.scale
            let scale = size / CGFloat(Self.side)
            let center = CGPoint(x: extent.midX, y: extent.midY + square * look.height)
            let stamp = item.picture
                .applyingFilter("CIColorMatrix", parameters: [
                    "inputRVector": CIVector(x: look.alpha, y: 0.0, z: 0.0, w: 0.0),
                    "inputGVector": CIVector(x: 0.0, y: look.alpha, z: 0.0, w: 0.0),
                    "inputBVector": CIVector(x: 0.0, y: 0.0, z: look.alpha, w: 0.0),
                    "inputAVector": CIVector(x: 0.0, y: 0.0, z: 0.0, w: look.alpha)
                ])
                .transformed(by: CGAffineTransform(translationX: center.x - size / 2.0, y: center.y - size / 2.0).scaledBy(x: scale, y: scale))
            result = stamp.composited(over: result)
        }
        return items.isEmpty ? image : result.cropped(to: image.extent)
    }

    /// `elapsed` seconds after it was shown: it pops up in the lower part of the circle, rises and fades. `height` is from
    /// the middle up, in the circle's sizes. nil before and after.
    static func look(at elapsed: Double) -> (scale: CGFloat, height: CGFloat, alpha: CGFloat)? {
        guard elapsed >= 0.0, elapsed < self.duration else {
            return nil
        }
        let pop = min(elapsed / 0.25, 1.0)
        let settle = min(max((elapsed - 0.25) / 0.15, 0.0), 1.0)
        let scale = 0.2 + 0.95 * pop - 0.15 * settle
        let rise = elapsed / self.duration
        let fade = min(max((self.duration - elapsed) / 0.4, 0.0), 1.0)
        return (CGFloat(scale), CGFloat(-0.24 + 0.3 * rise * rise), CGFloat(fade))
    }

    /// The emoji as a picture, upright in Core Image's coordinates.
    static func picture(of kind: DualRoundVideoReaction.Kind) -> CIImage? {
        let side = CGFloat(self.side)
        return CameraLastFrames.plain(width: self.side, height: self.side, draw: { context in
            context.translateBy(x: 0.0, y: side)
            context.scaleBy(x: 1.0, y: -1.0)
            UIGraphicsPushContext(context)
            let text = NSAttributedString(string: kind.emoji, attributes: [.font: UIFont.systemFont(ofSize: side * 0.8)])
            let size = text.size()
            text.draw(at: CGPoint(x: (side - size.width) / 2.0, y: (side - size.height) / 2.0))
            UIGraphicsPopContext()
        })
    }
}
