import CoreGraphics
import XCTest
@testable import DualVideoMessageCamera

/// AstraGram: the strip's small pictures never hold the cameras' queue.
final class RecordingStripTests: XCTestCase {
    private let image: CGImage = {
        let context = CGContext(data: nil, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        return context.makeImage()!
    }()

    private func finish(_ strip: RecordingStrip) -> [Double] {
        var times: [Double] = []
        let done = self.expectation(description: "finished")
        strip.finish {
            times = $0.map(\.time)
            done.fulfill()
        }
        self.wait(for: [done], timeout: 5.0)
        return times
    }

    func testASlowPictureHoldsNobody() {
        let strip = RecordingStrip()
        let gate = DispatchSemaphore(value: 0)
        let start = Date()
        strip.take(at: 0.0) {
            gate.wait()
            return self.image
        }
        // The camera goes on: what is due meanwhile is left out.
        strip.take(at: 1.0) { self.image }
        XCTAssertLessThan(Date().timeIntervalSince(start), 0.5)
        gate.signal()
        XCTAssertEqual(self.finish(strip), [0.0])
    }

    func testAPartStartsAnew() {
        let strip = RecordingStrip()
        strip.take(at: 10.0) { self.image }
        XCTAssertEqual(self.finish(strip), [10.0])
        strip.take(at: 0.0) { self.image }
        XCTAssertEqual(self.finish(strip), [0.0])
        XCTAssertEqual(self.finish(strip), [])
    }

    func testALongPartHasFewPictures() {
        let strip = RecordingStrip()
        var last = -1.0
        for frame in 0 ..< 60 * 4 {
            let time = Double(frame) * 0.25
            let drawn = DispatchSemaphore(value: 0)
            var isTaken = false
            strip.take(at: time) {
                isTaken = true
                drawn.signal()
                return self.image
            }
            _ = drawn.wait(timeout: .now() + 0.02)
            Thread.sleep(forTimeInterval: 0.002)
            if isTaken {
                last = time
            }
        }
        let times = self.finish(strip)
        XCTAssertLessThanOrEqual(times.count, RecordingStrip.limit)
        XCTAssertGreaterThan(times.count, 8)
        XCTAssertEqual(times.first, 0.0)
        XCTAssertGreaterThan(last, 50.0)
    }
}
