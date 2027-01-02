import Foundation

/// AstraGram: whether this recorder works in this run of the app. On an iPhone 16 Pro Max (1.0.143) it came to record
/// slowly and then showed an empty circle while the file went on, until the app was opened anew: after such a take (or two
/// slow ones in a row) the next ones are recorded by the recorder before it.
public enum DualRoundVideoHealth {
    private static let lock = NSLock()
    private static var failed = false

    /// Any thread.
    public static var hasFailed: Bool {
        self.lock.lock()
        defer { self.lock.unlock() }
        return self.failed
    }

    static func fail() {
        self.lock.lock()
        self.failed = true
        self.lock.unlock()
    }

    /// Slow parts in a row.
    private static var slowParts = 0

    /// Any thread: how a part went. One that showed nothing, or whose pictures the GPU gave up on, is enough; a slow one
    /// may be the phone busy for a moment, so two in a row are.
    static func note(duration: Double, delivered: Int, drawn: Int, gpuErrors: Int) {
        let isBroken = Self.isBroken(duration: duration, drawn: drawn, gpuErrors: gpuErrors)
        let isSlow = Self.isSlow(duration: duration, delivered: delivered, drawn: drawn)
        self.lock.lock()
        defer { self.lock.unlock() }
        if isSlow {
            self.slowParts += 1
        } else if duration >= Self.judgedDuration {
            self.slowParts = 0
        }
        if isBroken || self.slowParts >= 2 {
            self.failed = true
        }
    }

    /// The screen's opening alone can take a second, when the cameras already deliver and nothing is drawn yet.
    private static let judgedDuration = 3.0

    /// The GPU gave up on a part's pictures, or none was drawn.
    static func isBroken(duration: Double, drawn: Int, gpuErrors: Int) -> Bool {
        return gpuErrors > 0 || (drawn == 0 && duration >= Self.judgedDuration)
    }

    /// Fewer than half of the frames that a camera gave were drawn, or that camera itself gave under 12 a second.
    static func isSlow(duration: Double, delivered: Int, drawn: Int) -> Bool {
        return duration >= Self.judgedDuration && (drawn * 2 < delivered || Double(delivered) / duration < 12.0)
    }

    #if DEBUG
    /// Tests: as in a new run of the app.
    static func reset() {
        self.lock.lock()
        self.failed = false
        self.slowParts = 0
        self.lock.unlock()
    }
    #endif
}
