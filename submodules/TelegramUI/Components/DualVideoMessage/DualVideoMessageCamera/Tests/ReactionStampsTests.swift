import CoreImage
import DualRoundVideoModel
import Metal
import XCTest
@testable import DualVideoMessageCamera

/// AstraGram: a reaction is in the recorded picture while it is seen, and the picture is left alone otherwise.
@available(iOS 17.0, *)
final class ReactionStampsTests: XCTestCase {
    private let picture = CIImage(color: .gray).cropped(to: CGRect(x: 0.0, y: 0.0, width: 480.0, height: 640.0))

    /// How many pixels differ from the grey picture.
    private func changedPixels(of image: CIImage) throws -> Int {
        func pixels(_ image: CIImage) -> [UInt8] {
            var pixels = [UInt8](repeating: 0, count: 480 * 640 * 4)
            CIContext().render(image, toBitmap: &pixels, rowBytes: 480 * 4, bounds: self.picture.extent, format: .RGBA8, colorSpace: CGColorSpace(name: CGColorSpace.sRGB))
            return pixels
        }
        let before = pixels(self.picture)
        if before[0] == 0 {
            throw XCTSkip("Core Image draws nothing here (a simulator without Metal)")
        }
        let after = pixels(image)
        return stride(from: 0, to: before.count, by: 4).filter({ abs(Int(before[$0]) - Int(after[$0])) > 8 }).count
    }

    func testDrawnWhileSeen() throws {
        let stamps = ReactionStamps()
        // (Not an emoji's picture: a new simulator may have no font for it.)
        stamps.add(CIImage(color: .white).cropped(to: CGRect(x: 0.0, y: 0.0, width: 320.0, height: 320.0)), time: 10.0)
        let stamped = stamps.apply(to: self.picture, at: 11.0)
        XCTAssertEqual(stamped.extent, self.picture.extent)
        let changed = try self.changedPixels(of: stamped)
        XCTAssertGreaterThan(changed, 1000)
    }

    func testPictureItselfOtherwise() {
        let stamps = ReactionStamps()
        XCTAssertTrue(stamps.apply(to: self.picture, at: 1.0) === self.picture)
        stamps.add(DualRoundVideoReaction(kind: .laugh, time: 10.0, position: .zero))
        XCTAssertTrue(stamps.apply(to: self.picture, at: 10.01 + ReactionStamps.duration) === self.picture)
    }

    func testEveryOfferedSignHasAPicture() {
        for kind in DualRoundVideoReaction.Kind.offered {
            XCTAssertNotNil(ReactionStamps.picture(of: kind))
        }
    }

    func testSlowTakes() {
        XCTAssertFalse(DualRoundVideoHealth.isSlow(duration: 5.0, delivered: 150, drawn: 148))
        // The screen opened slowly and the take ended at once.
        XCTAssertFalse(DualRoundVideoHealth.isSlow(duration: 1.0, delivered: 31, drawn: 13))
        XCTAssertTrue(DualRoundVideoHealth.isSlow(duration: 5.0, delivered: 150, drawn: 60))
        XCTAssertTrue(DualRoundVideoHealth.isSlow(duration: 5.0, delivered: 30, drawn: 30))
    }

    func testTheOtherRecorderTakesOver() {
        func note(_ duration: Double, _ delivered: Int, _ drawn: Int, _ gpuErrors: Int = 0) -> Bool {
            DualRoundVideoHealth.note(duration: duration, delivered: delivered, drawn: drawn, gpuErrors: gpuErrors)
            return DualRoundVideoHealth.hasFailed
        }
        defer { DualRoundVideoHealth.reset() }
        DualRoundVideoHealth.reset()
        XCTAssertFalse(note(1.0, 31, 0))
        // One slow take, a good one, a slow one: not in a row.
        XCTAssertFalse(note(5.0, 150, 60))
        XCTAssertFalse(note(5.0, 150, 148))
        XCTAssertFalse(note(5.0, 150, 60))
        // A short one between two slow ones says nothing.
        XCTAssertFalse(note(1.0, 30, 30))
        XCTAssertTrue(note(5.0, 150, 60))
        DualRoundVideoHealth.reset()
        XCTAssertTrue(note(5.0, 150, 0))
        DualRoundVideoHealth.reset()
        XCTAssertTrue(note(1.5, 45, 44, 1))
    }

    /// The GPU's errors count, but not those of an app that was left during the take.
    func testErrorsOfALeftAppDoNotCount() {
        let stats = DualRoundVideoRecordingStats()
        stats.beginPart()
        stats.previewFailed(code: Int(MTLCommandBufferError.Code.notPermitted.rawValue))
        XCTAssertEqual(stats.health().gpuErrors, 0)
        stats.previewFailed(code: Int(MTLCommandBufferError.Code.timeout.rawValue))
        XCTAssertEqual(stats.health().gpuErrors, 1)
    }
}
