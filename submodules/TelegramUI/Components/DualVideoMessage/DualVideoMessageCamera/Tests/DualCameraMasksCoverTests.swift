import CoreImage
import CoreVideo
import XCTest
@testable import DualVideoMessageCamera

/// AstraGram: the masks that hide the face never let the picture through while no face is found.
final class DualCameraMasksCoverTests: XCTestCase {
    func testCoversUntilFoundThenEasesOff() {
        var cover = DualCameraFaceCover()
        XCTAssertEqual(cover.amount(at: 0.0, seenAt: nil), 1.0)
        XCTAssertEqual(cover.amount(at: 0.1, seenAt: nil), 1.0)
        XCTAssertEqual(cover.amount(at: 0.2, seenAt: 0.18), 1.0)
        let half = cover.amount(at: 0.325, seenAt: 0.3)
        XCTAssertEqual(half, 0.5, accuracy: 0.01)
        XCTAssertEqual(cover.amount(at: 0.5, seenAt: 0.48), 0.0)
    }

    func testCoversAtOnceWhenLost() {
        var cover = DualCameraFaceCover()
        _ = cover.amount(at: 0.0, seenAt: 0.0)
        XCTAssertEqual(cover.amount(at: 1.0, seenAt: 0.99), 0.0)
        XCTAssertEqual(cover.amount(at: 1.15, seenAt: 0.99), 0.0, "waiting for an answer is not a lost face")
        XCTAssertEqual(cover.amount(at: 1.16, seenAt: nil), 1.0, "no face in the last frame looked at")
        _ = cover.amount(at: 1.17, seenAt: 1.17)
        XCTAssertEqual(cover.amount(at: 1.2, seenAt: 0.99), 1.0)
        XCTAssertEqual(cover.amount(at: 1.3, seenAt: 1.3), 1.0, "found again: from the full cover")
    }

    func testFrameWithoutFaceIsCoveredFromTheFirst() throws {
        let (buffer, image) = try self.stripes()
        for mask in [DualCameraMask.incognito, .blur] {
            let masks = DualCameraMasks()
            masks.mask = mask
            for time in [10.0, 10.033, 10.4, 11.0] {
                let output = masks.apply(to: image, pixelBuffer: buffer, orientation: .up, time: time, isVisible: { true })
                XCTAssertEqual(output.extent, image.extent)
                let details = self.details(output)
                XCTAssertGreaterThanOrEqual(details, 0)
                XCTAssertLessThanOrEqual(details, 10, "\(mask) at \(time)")
            }
        }
    }

    func testOtherMasksLeaveAFrameWithoutFaceAsItIs() throws {
        let (buffer, image) = try self.stripes()
        for mask in [DualCameraMask.none, .beauty, .meme] {
            let masks = DualCameraMasks()
            masks.mask = mask
            XCTAssertGreaterThan(self.details(masks.apply(to: image, pixelBuffer: buffer, orientation: .up, time: 10.0, isVisible: { true })), 45, "\(mask)")
        }
    }

    func testSamplesAreEveryMaskOnTheWholePicture() {
        let image = CIImage(color: .gray).cropped(to: CGRect(x: 0.0, y: 0.0, width: 144.0, height: 192.0))
        let samples = DualCameraMasks.samples(on: image)
        XCTAssertGreaterThanOrEqual(samples.count, 9)
        for sample in samples {
            XCTAssertEqual(sample.extent, image.extent)
            XCTAssertFalse(sample === image)
        }
    }

    func testSwitchingToAHidingMaskIsNotAMix() throws {
        let (buffer, image) = try self.stripes()
        let masks = DualCameraMasks()
        masks.mask = .meme
        _ = masks.apply(to: image, pixelBuffer: buffer, orientation: .up, time: 10.0, isVisible: { true })
        _ = masks.apply(to: image, pixelBuffer: buffer, orientation: .up, time: 11.0, isVisible: { true })
        masks.mask = .blur
        XCTAssertLessThan(self.details(masks.apply(to: image, pixelBuffer: buffer, orientation: .up, time: 11.033, isVisible: { true })), 10)
    }

    /// Black and white stripes, 8 pixels each: a face's detail, and no face.
    private func stripes() throws -> (CVPixelBuffer, CIImage) {
        var bytes = [UInt8](repeating: 255, count: 400 * 400 * 4)
        for index in 0 ..< 400 * 400 where (index % 400 / 8) % 2 == 0 {
            bytes.replaceSubrange(index * 4 ..< index * 4 + 3, with: [0, 0, 0])
        }
        let image = CIImage(bitmapData: Data(bytes), bytesPerRow: 400 * 4, size: CGSize(width: 400.0, height: 400.0), format: .RGBA8, colorSpace: CGColorSpaceCreateDeviceRGB())
        let details = self.details(image)
        if details < 0 {
            throw XCTSkip("Core Image draws nothing here (a simulator without Metal); the file also builds as a Mac test")
        }
        XCTAssertGreaterThan(details, 45, "the measure sees the stripes")
        var buffer: CVPixelBuffer?
        CVPixelBufferCreate(nil, 400, 400, kCVPixelFormatType_32BGRA, [kCVPixelBufferIOSurfacePropertiesKey: [:]] as CFDictionary, &buffer)
        return (try XCTUnwrap(buffer), image)
    }

    /// The sharp steps along the middle row: 49 in the stripes, at most 9 in blocks of 40 pixels, none in a blur; -1 if
    /// Core Image draws nothing.
    private func details(_ image: CIImage) -> Int {
        guard let picture = CIContext().createCGImage(image, from: CGRect(x: 0.0, y: 200.0, width: 400.0, height: 1.0)) else {
            return -1
        }
        var bytes = [UInt8](repeating: 0, count: 400 * 4)
        bytes.withUnsafeMutableBytes { bytes in
            let context = CGContext(data: bytes.baseAddress, width: 400, height: 1, bitsPerComponent: 8, bytesPerRow: 400 * 4, space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
            context?.draw(picture, in: CGRect(x: 0.0, y: 0.0, width: 400.0, height: 1.0))
        }
        return (1 ..< 400).filter { abs(Int(bytes[$0 * 4]) - Int(bytes[($0 - 1) * 4])) > 20 }.count
    }
}
