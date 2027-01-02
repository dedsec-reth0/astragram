import Foundation

/// AstraGram: whether this recorder works in this run of the app. On an iPhone 16 Pro Max (1.0.143) it came to record
/// slowly and then showed an empty circle while the file went on, until the app was opened anew: after such a take the
/// next ones are recorded by the recorder before it.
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

    /// Whether a part of `duration` seconds was shown badly: the GPU gave up on its pictures, or fewer than half of the
    /// frames that a camera gave were drawn, or that camera itself gave under 12 a second.
    static func isBad(duration: Double, delivered: Int, drawn: Int, gpuErrors: Int) -> Bool {
        guard duration >= 1.0 else {
            return false
        }
        return gpuErrors > 0 || drawn * 2 < delivered || Double(delivered) / duration < 12.0
    }
}
