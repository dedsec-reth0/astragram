import CoreGraphics
import Foundation

/// AstraGram: small pictures of the part being recorded, for the preview's strip of frames. Drawn on a queue of their own:
/// on the cameras' queue the first one of a turning circle held the cameras and the preview for 0.7 s while its program
/// was compiled. Thread-safe.
final class RecordingStrip {
    /// A few a second at first, fewer as it goes on, never more than `limit`.
    static let startInterval = 0.25
    static let limit = 24

    private let queue = DispatchQueue(label: "org.telegram.DualVideoMessage.strip", qos: .utility)
    private let lock = NSLock()
    private var isDrawing = false
    private var lastTime: Double?
    private var interval = RecordingStrip.startInterval
    /// (On `queue`.)
    private var pictures: [(time: Double, image: CGImage)] = []

    /// A picture `time` seconds into the part, if one is due and the one before it is done.
    func take(at time: Double, draw: @escaping () -> CGImage?) {
        self.lock.lock()
        if self.isDrawing || self.lastTime.map({ time - $0 < self.interval }) == true {
            self.lock.unlock()
            return
        }
        self.isDrawing = true
        self.lastTime = time
        self.lock.unlock()

        self.queue.async {
            let image = autoreleasepool(invoking: draw)
            if let image {
                self.pictures.append((time, image))
            }
            let isFull = self.pictures.count > Self.limit
            if isFull {
                // Every other one goes, and they are taken half as often.
                self.pictures = stride(from: 0, to: self.pictures.count, by: 2).map { self.pictures[$0] }
            }
            self.lock.lock()
            self.isDrawing = false
            if isFull {
                self.interval *= 2.0
            }
            self.lock.unlock()
        }
    }

    /// The part is over: its pictures (on the main queue), and none of them in the next one.
    func finish(_ completion: (([(time: Double, image: CGImage)]) -> Void)? = nil) {
        self.queue.async {
            let pictures = self.pictures
            self.pictures = []
            self.lock.lock()
            self.lastTime = nil
            self.interval = Self.startInterval
            self.lock.unlock()
            if let completion {
                DispatchQueue.main.async {
                    completion(pictures)
                }
            }
        }
    }
}
