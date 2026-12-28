import Foundation
import UIKit
import AVFoundation
import ImageIO
import Photos
import SwiftSignalKit
import TelegramCore

/// The files of Plus backgrounds, by the ids the server gives them. In the caches folder: iOS may clear it, and then a file
/// is downloaded again.
enum AstraPlusMediaStore {
    private static let queue = Queue(name: "AstraPlusMedia", qos: .userInitiated)
    private static let maxFiles = 60

    private static let folder: URL = {
        let folder = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0].appendingPathComponent("astragram-plus-media", isDirectory: true)
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        return folder
    }()

    static func url(id: String, kind: AstraPlusMedia.Kind) -> URL {
        return AstraPlusMediaStore.folder.appendingPathComponent("\(id).\(kind == .photo ? "jpg" : "mp4")")
    }

    /// The path of the file, downloaded first when it is not here. Says nothing if that fails: the profile's colour stays.
    static func file(_ media: AstraPlusMedia) -> Signal<String, NoError> {
        return Signal { subscriber in
            let url = AstraPlusMediaStore.url(id: media.id, kind: media.kind)
            if FileManager.default.fileExists(atPath: url.path) {
                try? FileManager.default.setAttributes([.modificationDate: Date()], ofItemAtPath: url.path)
                subscriber.putNext(url.path)
                subscriber.putCompletion()
                return EmptyDisposable
            }
            guard let source = AstraStreakBot.plusMediaURL(id: media.id) else {
                subscriber.putCompletion()
                return EmptyDisposable
            }
            let task = URLSession.shared.downloadTask(with: source, completionHandler: { location, response, _ in
                if let location, (response as? HTTPURLResponse)?.statusCode == 200 {
                    // Another view may have put the same file here meanwhile.
                    try? FileManager.default.moveItem(at: location, to: url)
                    if FileManager.default.fileExists(atPath: url.path) {
                        AstraPlusMediaStore.trim()
                        subscriber.putNext(url.path)
                    }
                }
                subscriber.putCompletion()
            })
            task.resume()
            return ActionDisposable {
                task.cancel()
            }
        }
        |> runOn(AstraPlusMediaStore.queue)
    }

    /// The device's own file under the id the server has given it, so that it is not downloaded back.
    static func rename(_ media: AstraPlusMedia, to uploaded: AstraPlusMedia) {
        try? FileManager.default.copyItem(at: AstraPlusMediaStore.url(id: media.id, kind: media.kind), to: AstraPlusMediaStore.url(id: uploaded.id, kind: uploaded.kind))
        AstraPlusMediaStore.trim()
    }

    /// Keeps the files used last.
    private static func trim() {
        AstraPlusMediaStore.queue.async {
            guard let files = try? FileManager.default.contentsOfDirectory(at: AstraPlusMediaStore.folder, includingPropertiesForKeys: [.contentModificationDateKey]), files.count > AstraPlusMediaStore.maxFiles else {
                return
            }
            func date(_ url: URL) -> Date {
                return (try? url.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate ?? .distantPast
            }
            for file in files.sorted(by: { date($0) > date($1) }).dropFirst(AstraPlusMediaStore.maxFiles) {
                try? FileManager.default.removeItem(at: file)
            }
        }
    }
}

/// Makes a background of something from the photo library: small enough to send, and without sound.
enum AstraPlusMediaMaker {
    private static let queue = Queue(name: "AstraPlusMediaMaker", qos: .userInitiated)
    private static let maxSide: CGFloat = 1280.0
    private static let maxVideoSide: CGFloat = 960.0
    private static let maxDuration: Double = 10.0
    /// The server takes 8 MB.
    private static let maxBytes = 8 * 1024 * 1024

    /// The completion comes on the main queue; nil: it could not be read.
    static func make(asset: PHAsset, completion: @escaping (AstraPlusMedia?) -> Void) {
        let done: (AstraPlusMedia?) -> Void = { media in
            Queue.mainQueue().async {
                completion(media)
            }
        }
        if asset.mediaType == .video {
            let options = PHVideoRequestOptions()
            options.isNetworkAccessAllowed = true
            options.deliveryMode = .highQualityFormat
            PHImageManager.default().requestAVAsset(forVideo: asset, options: options, resultHandler: { video, _, _ in
                guard let video else {
                    done(nil)
                    return
                }
                AstraPlusMediaMaker.queue.async {
                    AstraPlusMediaMaker.makeVideo(video, completion: done)
                }
            })
            return
        }
        let options = PHImageRequestOptions()
        options.isNetworkAccessAllowed = true
        options.deliveryMode = .highQualityFormat
        options.version = asset.playbackStyle == .imageAnimated ? .original : .current
        PHImageManager.default().requestImageDataAndOrientation(for: asset, options: options, resultHandler: { data, _, _, _ in
            guard let data else {
                done(nil)
                return
            }
            AstraPlusMediaMaker.queue.async {
                guard let source = CGImageSourceCreateWithData(data as CFData, nil) else {
                    done(nil)
                    return
                }
                if asset.playbackStyle == .imageAnimated && CGImageSourceGetCount(source) > 1 {
                    AstraPlusMediaMaker.makeAnimation(source, completion: done)
                } else {
                    done(AstraPlusMediaMaker.makePhoto(source))
                }
            }
        })
    }

    private static func newId() -> String {
        return UUID().uuidString.replacingOccurrences(of: "-", with: "").lowercased()
    }

    private static func image(_ source: CGImageSource, index: Int, maxSide: CGFloat) -> CGImage? {
        // The orientation is applied here as well.
        return CGImageSourceCreateThumbnailAtIndex(source, index, [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: maxSide
        ] as CFDictionary)
    }

    private static func makePhoto(_ source: CGImageSource) -> AstraPlusMedia? {
        guard let image = AstraPlusMediaMaker.image(source, index: 0, maxSide: AstraPlusMediaMaker.maxSide), let data = UIImage(cgImage: image).jpegData(compressionQuality: 0.82), data.count <= AstraPlusMediaMaker.maxBytes else {
            return nil
        }
        guard let media = AstraPlusMedia(id: AstraPlusMediaMaker.newId(), kind: .photo, color: AstraPlusMediaMaker.color(of: image)) else {
            return nil
        }
        do {
            try data.write(to: AstraPlusMediaStore.url(id: media.id, kind: .photo), options: .atomic)
            return media
        } catch {
            return nil
        }
    }

    private static func makeVideo(_ video: AVAsset, completion: @escaping (AstraPlusMedia?) -> Void) {
        let composition = AVMutableComposition()
        // The picture only: the sound is left behind.
        guard let source = video.tracks(withMediaType: .video).first, let track = composition.addMutableTrack(withMediaType: .video, preferredTrackID: kCMPersistentTrackID_Invalid) else {
            completion(nil)
            return
        }
        let start = source.timeRange.start
        let duration = CMTimeMinimum(source.timeRange.duration, CMTime(seconds: AstraPlusMediaMaker.maxDuration, preferredTimescale: 600))
        do {
            try track.insertTimeRange(CMTimeRange(start: start, duration: duration), of: source, at: .zero)
        } catch {
            completion(nil)
            return
        }
        track.preferredTransform = source.preferredTransform
        AstraPlusMediaMaker.export(composition, presets: [AVAssetExportPreset960x540, AVAssetExportPreset640x480], completion: completion)
    }

    /// Tries the presets one after another until the file is small enough.
    private static func export(_ asset: AVAsset, presets: [String], completion: @escaping (AstraPlusMedia?) -> Void) {
        guard let preset = presets.first, let session = AVAssetExportSession(asset: asset, presetName: preset) else {
            completion(nil)
            return
        }
        let id = AstraPlusMediaMaker.newId()
        let url = AstraPlusMediaStore.url(id: id, kind: .video)
        session.outputURL = url
        session.outputFileType = .mp4
        session.shouldOptimizeForNetworkUse = true
        session.exportAsynchronously(completionHandler: {
            if session.status == .completed, let media = AstraPlusMediaMaker.finishVideo(id: id, url: url) {
                completion(media)
            } else {
                try? FileManager.default.removeItem(at: url)
                AstraPlusMediaMaker.export(asset, presets: Array(presets.dropFirst()), completion: completion)
            }
        })
    }

    private static func finishVideo(id: String, url: URL) -> AstraPlusMedia? {
        guard let size = (try? url.resourceValues(forKeys: [.fileSizeKey]))?.fileSize, size > 0, size <= AstraPlusMediaMaker.maxBytes else {
            return nil
        }
        let generator = AVAssetImageGenerator(asset: AVURLAsset(url: url))
        generator.maximumSize = CGSize(width: 64.0, height: 64.0)
        guard let frame = try? generator.copyCGImage(at: .zero, actualTime: nil) else {
            return nil
        }
        return AstraPlusMedia(id: id, kind: .video, color: AstraPlusMediaMaker.color(of: frame))
    }

    /// A GIF as a clip: smaller, and it plays without unpacking every frame into memory.
    private static func makeAnimation(_ source: CGImageSource, completion: @escaping (AstraPlusMedia?) -> Void) {
        let id = AstraPlusMediaMaker.newId()
        let url = AstraPlusMediaStore.url(id: id, kind: .video)
        guard let first = AstraPlusMediaMaker.image(source, index: 0, maxSide: AstraPlusMediaMaker.maxVideoSide), let writer = try? AVAssetWriter(outputURL: url, fileType: .mp4) else {
            completion(nil)
            return
        }
        // H.264 takes even sides only.
        let width = max(2, first.width / 2 * 2)
        let height = max(2, first.height / 2 * 2)
        let input = AVAssetWriterInput(mediaType: .video, outputSettings: [
            AVVideoCodecKey: AVVideoCodecType.h264,
            AVVideoWidthKey: width,
            AVVideoHeightKey: height,
            AVVideoCompressionPropertiesKey: [AVVideoAverageBitRateKey: 3_000_000]
        ])
        input.expectsMediaDataInRealTime = false
        let adaptor = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: input, sourcePixelBufferAttributes: [
            kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
            kCVPixelBufferWidthKey as String: width,
            kCVPixelBufferHeightKey as String: height
        ])
        guard writer.canAdd(input) else {
            completion(nil)
            return
        }
        writer.add(input)
        guard writer.startWriting() else {
            completion(nil)
            return
        }
        writer.startSession(atSourceTime: .zero)

        var time = 0.0
        for index in 0 ..< CGImageSourceGetCount(source) where time < AstraPlusMediaMaker.maxDuration {
            while !input.isReadyForMoreMediaData && writer.status == .writing {
                usleep(5000)
            }
            guard writer.status == .writing else {
                break
            }
            autoreleasepool {
                if let frame = AstraPlusMediaMaker.image(source, index: index, maxSide: AstraPlusMediaMaker.maxVideoSide), let buffer = AstraPlusMediaMaker.pixelBuffer(frame, pool: adaptor.pixelBufferPool, width: width, height: height) {
                    adaptor.append(buffer, withPresentationTime: CMTime(seconds: time, preferredTimescale: 600))
                }
            }
            time += AstraPlusMediaMaker.frameDuration(source, index: index)
        }
        input.markAsFinished()
        guard writer.status == .writing else {
            try? FileManager.default.removeItem(at: url)
            completion(nil)
            return
        }
        // The last frame lasts as long as the GIF says.
        writer.endSession(atSourceTime: CMTime(seconds: time, preferredTimescale: 600))
        writer.finishWriting(completionHandler: {
            let media = writer.status == .completed ? AstraPlusMediaMaker.finishVideo(id: id, url: url) : nil
            if media == nil {
                try? FileManager.default.removeItem(at: url)
            }
            completion(media)
        })
    }

    private static func frameDuration(_ source: CGImageSource, index: Int) -> Double {
        let properties = CGImageSourceCopyPropertiesAtIndex(source, index, nil) as? [CFString: Any]
        let gif = properties?[kCGImagePropertyGIFDictionary] as? [CFString: Any]
        let delay = (gif?[kCGImagePropertyGIFUnclampedDelayTime] as? NSNumber)?.doubleValue ?? (gif?[kCGImagePropertyGIFDelayTime] as? NSNumber)?.doubleValue ?? 0.1
        // As browsers do: a delay too short to be meant is a tenth of a second.
        return delay < 0.011 ? 0.1 : delay
    }

    private static func pixelBuffer(_ image: CGImage, pool: CVPixelBufferPool?, width: Int, height: Int) -> CVPixelBuffer? {
        guard let pool else {
            return nil
        }
        var buffer: CVPixelBuffer?
        guard CVPixelBufferPoolCreatePixelBuffer(nil, pool, &buffer) == kCVReturnSuccess, let buffer else {
            return nil
        }
        CVPixelBufferLockBaseAddress(buffer, [])
        defer {
            CVPixelBufferUnlockBaseAddress(buffer, [])
        }
        guard let context = CGContext(data: CVPixelBufferGetBaseAddress(buffer), width: width, height: height, bitsPerComponent: 8, bytesPerRow: CVPixelBufferGetBytesPerRow(buffer), space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue) else {
            return nil
        }
        // A GIF may be see-through, and the buffer holds an older frame.
        context.setFillColor(UIColor.black.cgColor)
        context.fill(CGRect(x: 0, y: 0, width: width, height: height))
        context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
        return buffer
    }

    /// The picture's average colour, dark enough for white texts.
    private static func color(of image: CGImage) -> Int32 {
        var pixel: [UInt8] = [0, 0, 0, 0]
        let drawn = pixel.withUnsafeMutableBytes { bytes -> Bool in
            guard let context = CGContext(data: bytes.baseAddress, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4, space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else {
                return false
            }
            context.interpolationQuality = .medium
            context.draw(image, in: CGRect(x: 0, y: 0, width: 1, height: 1))
            return true
        }
        guard drawn else {
            return 0x2A2A38
        }
        let color = UInt32(pixel[0]) << 16 | UInt32(pixel[1]) << 8 | UInt32(pixel[2])
        return Int32(bitPattern: AstraPlus.darkened(color, maxLuminance: 0.28))
    }
}
