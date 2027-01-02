import CoreImage
import DualRoundVideoModel
import XCTest
@testable import DualVideoMessageCamera

/// AstraGram: a reaction is in the recorded picture while it is seen, and the picture is left alone otherwise.
@available(iOS 17.0, *)
final class ReactionStampsTests: XCTestCase {
    private let picture = CIImage(color: .black).cropped(to: CGRect(x: 0.0, y: 0.0, width: 480.0, height: 640.0))

    private func brightness(of image: CIImage) -> Int {
        var pixels = [UInt8](repeating: 0, count: 480 * 640 * 4)
        CIContext().render(image, toBitmap: &pixels, rowBytes: 480 * 4, bounds: self.picture.extent, format: .RGBA8, colorSpace: CGColorSpace(name: CGColorSpace.sRGB))
        return stride(from: 0, to: pixels.count, by: 4).reduce(0) { $0 + Int(pixels[$1]) }
    }

    func testDrawnWhileSeen() {
        let stamps = ReactionStamps()
        stamps.add(DualRoundVideoReaction(kind: .like, time: 10.0, position: .zero))
        let stamped = stamps.apply(to: self.picture, at: 11.0)
        XCTAssertEqual(stamped.extent, self.picture.extent)
        XCTAssertGreaterThan(self.brightness(of: stamped), 100_000)
    }

    func testPictureItselfOtherwise() {
        let stamps = ReactionStamps()
        XCTAssertTrue(stamps.apply(to: self.picture, at: 1.0) === self.picture)
        stamps.add(DualRoundVideoReaction(kind: .laugh, time: 10.0, position: .zero))
        XCTAssertTrue(stamps.apply(to: self.picture, at: 10.0 + ReactionStamps.duration) === self.picture)
    }

    func testEveryOfferedSignHasAPicture() {
        for kind in DualRoundVideoReaction.Kind.offered {
            XCTAssertNotNil(ReactionStamps.picture(of: kind))
        }
    }

    func testBadTakes() {
        XCTAssertFalse(DualRoundVideoHealth.isBad(duration: 5.0, delivered: 150, drawn: 148, gpuErrors: 0))
        XCTAssertFalse(DualRoundVideoHealth.isBad(duration: 0.5, delivered: 15, drawn: 0, gpuErrors: 0))
        XCTAssertTrue(DualRoundVideoHealth.isBad(duration: 5.0, delivered: 150, drawn: 0, gpuErrors: 0))
        XCTAssertTrue(DualRoundVideoHealth.isBad(duration: 5.0, delivered: 150, drawn: 150, gpuErrors: 1))
        XCTAssertTrue(DualRoundVideoHealth.isBad(duration: 5.0, delivered: 30, drawn: 30, gpuErrors: 0))
    }
}
