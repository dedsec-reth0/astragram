import Foundation
import Postbox
import SwiftSignalKit

/// Brings back view-once media that expired here although it was to be kept.
///
/// Until 1.0.96 a history fill or an account reset stored the server's copy of an opened view-once message, which has no
/// media, over the kept one. The message then says that its photo or video expired, but the file usually stays in the
/// media cache, and the cache's index knows which message each file was downloaded for. This finds those files and gives
/// the messages their media again. It deletes nothing, and downloads nothing: the server no longer has the media.
public enum AstraViewOnceRestore {
    public struct Result: Equatable {
        /// Messages whose media is back.
        public var restored: Int
        /// Messages with expired media the cache's index names whose file could not be read.
        public var unreadable: Int
    }

    /// A media file by its resource id, for the kinds of files a view-once message is made of.
    enum File: Equatable {
        case photo(datacenterId: Int32, photoId: Int64, sizeSpec: String)
        case document(datacenterId: Int, fileId: Int64)

        init?(resourceId: String) {
            func numbers(_ prefix: String, count: Int) -> [Substring]? {
                guard resourceId.hasPrefix(prefix) else {
                    return nil
                }
                // Ids may be negative, so the separators cannot simply be split at: "2--123-y".
                var parts: [Substring] = []
                var rest = resourceId.dropFirst(prefix.count)
                while parts.count < count - 1 {
                    guard let first = rest.first, let separator = rest.dropFirst(first == "-" ? 1 : 0).firstIndex(of: "-") else {
                        return nil
                    }
                    parts.append(rest[..<separator])
                    rest = rest[rest.index(after: separator)...]
                }
                parts.append(rest)
                return parts
            }
            if let parts = numbers("telegram-cloud-photo-size-", count: 3), let datacenterId = Int32(parts[0]), let photoId = Int64(parts[1]), !parts[2].isEmpty {
                self = .photo(datacenterId: datacenterId, photoId: photoId, sizeSpec: String(parts[2]))
            } else if let parts = numbers("telegram-cloud-document-", count: 2), let datacenterId = Int(parts[0]), let fileId = Int64(parts[1]) {
                self = .document(datacenterId: datacenterId, fileId: fileId)
            } else {
                return nil
            }
        }
    }

    private struct Candidate {
        let resourceId: MediaResourceId
        let file: File
    }

    public static func restore(account: Account) -> Signal<Result, NoError> {
        return AstraViewOnceRestore.restore(postbox: account.postbox)
    }

    static func restore(postbox: Postbox) -> Signal<Result, NoError> {
        let mediaBox = postbox.mediaBox
        return AstraViewOnceRestore.candidates(mediaBox: mediaBox, startingWith: nil, found: [:])
        |> mapToSignal { candidates -> Signal<Result, NoError> in
            return postbox.transaction { transaction -> [MessageId: TelegramMediaExpiredContentData] in
                var result: [MessageId: TelegramMediaExpiredContentData] = [:]
                for id in candidates.keys {
                    if let message = transaction.getMessage(id), let kind = AstraViewOnceRestore.expiredKind(of: message) {
                        result[id] = kind
                    }
                }
                return result
            }
            // A serial queue: on a concurrent one the completion may overtake the value, which is then lost.
            |> deliverOn(Queue(name: "AstraViewOnceRestore"))
            |> mapToSignal { expired -> Signal<Result, NoError> in
                var media: [MessageId: Media] = [:]
                for (id, kind) in expired {
                    media[id] = AstraViewOnceRestore.media(kind: kind, candidates: candidates[id] ?? [], mediaBox: mediaBox)
                }
                return postbox.transaction { transaction -> Result in
                    var restored: [Message] = []
                    for (id, media) in media {
                        // Read again: the message may have changed since.
                        guard let message = transaction.getMessage(id), AstraViewOnceRestore.expiredKind(of: message) != nil else {
                            continue
                        }
                        transaction.updateMessage(id, update: { currentMessage in
                            return .update(AstraViewOnceRestore.restoredMessage(currentMessage, media: media))
                        })
                        if let message = transaction.getMessage(id) {
                            restored.append(message)
                        }
                    }
                    AstraDeletedMediaRescue.noteKept(restored, mediaBox: mediaBox)
                    Logger.shared.log("AstraViewOnceRestore", "expired messages with cached files: \(expired.count), restored: \(restored.count)")
                    return Result(restored: restored.count, unreadable: expired.count - media.count)
                }
            }
        }
    }

    /// View-once media opened before 1.0.96 was only in the media cache, which "Clear Cache" empties. Puts what is still
    /// there into the kept folder, once for each account.
    static func keepCachedOnce(postbox: Postbox) -> Signal<Void, NoError> {
        let mediaBox = postbox.mediaBox
        let account = URL(fileURLWithPath: mediaBox.basePath).deletingLastPathComponent().deletingLastPathComponent().lastPathComponent
        let defaultsKey = "astragram.viewOnceKept.v1.\(account)"
        if UserDefaults.standard.bool(forKey: defaultsKey) || !AstraGramSettings.current.keepSelfDestructingMedia {
            return .complete()
        }
        return AstraViewOnceRestore.keepCached(postbox: postbox)
        |> afterCompleted {
            UserDefaults.standard.set(true, forKey: defaultsKey)
        }
    }

    static func keepCached(postbox: Postbox) -> Signal<Void, NoError> {
        let mediaBox = postbox.mediaBox
        return AstraViewOnceRestore.candidates(mediaBox: mediaBox, startingWith: nil, found: [:])
        |> mapToSignal { candidates -> Signal<Void, NoError> in
            return postbox.transaction { transaction -> Void in
                var messages: [Message] = []
                for (id, files) in candidates {
                    guard let message = transaction.getMessage(id), message.containsSecretMedia, AstraSelfDestructingMedia.keepsMedia(of: message) else {
                        continue
                    }
                    // Only files that are here: nothing is downloaded for this.
                    let needed = AstraDeletedMediaRescue.resources(media: message.media).map { $0.1.id }
                    if needed.contains(where: { id in files.contains(where: { $0.resourceId == id }) && mediaBox.completedResourceStoragePath(id: id) != nil }) {
                        messages.append(message)
                    }
                }
                AstraDeletedMediaRescue.noteKept(messages, mediaBox: mediaBox)
            }
        }
    }

    /// The photos and documents in the media cache's index by the message they were downloaded for.
    private static func candidates(mediaBox: MediaBox, startingWith startId: Data?, found: [MessageId: [Candidate]]) -> Signal<[MessageId: [Candidate]], NoError> {
        return mediaBox.storageBox.enumerateItems(startingWith: startId, limit: 1000)
        |> mapToSignal { ids, nextId -> Signal<[MessageId: [Candidate]], NoError> in
            let files = ids.filter { id in
                return String(data: id, encoding: .utf8).flatMap(File.init(resourceId:)) != nil
            }
            return mediaBox.storageBox.get(ids: files)
            |> mapToSignal { entries -> Signal<[MessageId: [Candidate]], NoError> in
                var found = found
                for entry in entries {
                    guard let string = String(data: entry.id, encoding: .utf8), let file = File(resourceId: string) else {
                        continue
                    }
                    for reference in entry.references where reference.messageId != 0 && Int32(reference.messageNamespace) == Namespaces.Message.Cloud {
                        let id = MessageId(peerId: PeerId(reference.peerId), namespace: Namespaces.Message.Cloud, id: reference.messageId)
                        found[id, default: []].append(Candidate(resourceId: MediaResourceId(string), file: file))
                    }
                }
                if let nextId {
                    return AstraViewOnceRestore.candidates(mediaBox: mediaBox, startingWith: nextId, found: found)
                }
                return .single(found)
            }
        }
    }

    static func expiredKind(of message: Message) -> TelegramMediaExpiredContentData? {
        guard message.flags.contains(.Incoming), message.id.peerId.namespace != Namespaces.Peer.SecretChat else {
            return nil
        }
        for media in message.media {
            if let media = media as? TelegramMediaExpiredContent {
                return media.data
            }
        }
        return nil
    }

    /// The message with its media back, as view-once media that was not opened: it shows and opens as such, and "Burn
    /// now" works.
    static func restoredMessage(_ message: Message, media: Media) -> StoreMessage {
        var attributes = message.attributes.filter { !($0 is AutoclearTimeoutMessageAttribute) }
        attributes.append(AutoclearTimeoutMessageAttribute(timeout: viewOnceTimeout, countdownBeginTime: nil))
        let updatedMedia = message.media.map { $0 is TelegramMediaExpiredContent ? media : $0 }
        let (mediaTags, _) = tagsForStoreMessage(incoming: true, attributes: attributes, media: updatedMedia, textEntities: nil, isPinned: false)
        return StoreMessage(id: message.id, customStableId: nil, globallyUniqueId: message.globallyUniqueId, groupingKey: message.groupingKey, threadId: message.threadId, timestamp: message.timestamp, flags: StoreMessageFlags(message.flags), tags: message.tags.union(mediaTags), globalTags: message.globalTags, localTags: message.localTags, forwardInfo: message.forwardInfo.flatMap(StoreMessageForwardInfo.init), authorId: message.author?.id, text: message.text, attributes: attributes, media: updatedMedia)
    }

    private static func media(kind: TelegramMediaExpiredContentData, candidates: [Candidate], mediaBox: MediaBox) -> Media? {
        // The largest file first: a photo is cached in several sizes.
        let files = candidates.compactMap { candidate -> (candidate: Candidate, path: String, size: Int64)? in
            guard let path = mediaBox.completedResourceStoragePath(id: candidate.resourceId), let size = MediaBoxContent.contentSize(path: path), size > 0 else {
                return nil
            }
            return (candidate, path, size)
        }.sorted(by: { $0.size > $1.size })

        for (candidate, path, size) in files {
            let read: (Int64, Int64) -> Data? = { offset, count in
                return MediaBoxContent.read(path: path, offset: offset, count: count)
            }
            switch (kind, candidate.file) {
            case let (.image, .photo(datacenterId, photoId, sizeSpec)):
                guard size <= 32 * 1024 * 1024, let data = MediaBoxContent.read(path: path), let dimensions = AstraMediaFileInfo.jpegDimensions(data) else {
                    continue
                }
                let resource = CloudPhotoSizeMediaResource(datacenterId: datacenterId, photoId: photoId, accessHash: 0, sizeSpec: sizeSpec, size: size, fileReference: nil)
                return TelegramMediaImage(imageId: MediaId(namespace: Namespaces.Media.CloudImage, id: photoId), representations: [TelegramMediaImageRepresentation(dimensions: dimensions, resource: resource, progressiveSizes: [], immediateThumbnailData: nil)], immediateThumbnailData: nil, reference: nil, partialReference: nil, flags: [])
            case let (.voiceMessage, .document(datacenterId, fileId)):
                guard let duration = AstraMediaFileInfo.oggOpusDuration(size: size, read: read) else {
                    continue
                }
                return AstraViewOnceRestore.file(datacenterId: datacenterId, fileId: fileId, size: size, mimeType: "audio/ogg", attributes: [.Audio(isVoice: true, duration: Int(duration.rounded()), title: nil, performer: nil, waveform: nil)])
            case let (.videoMessage, .document(datacenterId, fileId)), let (.file, .document(datacenterId, fileId)):
                guard let video = AstraMediaFileInfo.mp4Video(size: size, read: read) else {
                    continue
                }
                let flags: TelegramMediaVideoFlags = kind == .videoMessage ? [.instantRoundVideo] : [.supportsStreaming]
                return AstraViewOnceRestore.file(datacenterId: datacenterId, fileId: fileId, size: size, mimeType: "video/mp4", attributes: [.Video(duration: video.duration, size: video.dimensions, flags: flags, preloadSize: nil, coverTime: nil, videoCodec: nil)])
            default:
                continue
            }
        }
        return nil
    }

    private static func file(datacenterId: Int, fileId: Int64, size: Int64, mimeType: String, attributes: [TelegramMediaFileAttribute]) -> TelegramMediaFile {
        let resource = CloudDocumentMediaResource(datacenterId: datacenterId, fileId: fileId, accessHash: 0, size: size, fileReference: nil, fileName: nil)
        return TelegramMediaFile(fileId: MediaId(namespace: Namespaces.Media.CloudFile, id: fileId), partialReference: nil, resource: resource, previewRepresentations: [], videoThumbnails: [], immediateThumbnailData: nil, mimeType: mimeType, size: size, attributes: attributes, alternativeRepresentations: [])
    }
}

/// What a message says about its media file, read from the file itself.
enum AstraMediaFileInfo {
    private static func bigEndian(_ data: Data, _ offset: Int, _ count: Int) -> UInt64? {
        guard offset >= 0, offset + count <= data.count else {
            return nil
        }
        var result: UInt64 = 0
        for i in 0 ..< count {
            result = (result << 8) | UInt64(data[data.startIndex + offset + i])
        }
        return result
    }

    static func jpegDimensions(_ data: Data) -> PixelDimensions? {
        guard bigEndian(data, 0, 2) == 0xffd8 else {
            return nil
        }
        var offset = 2
        while let marker = bigEndian(data, offset, 2) {
            guard marker >> 8 == 0xff else {
                return nil
            }
            let type = marker & 0xff
            if type == 0xff {
                // Padding before a marker.
                offset += 1
                continue
            }
            guard let length = bigEndian(data, offset + 2, 2), length >= 2 else {
                return nil
            }
            // The start of a frame, any but the Huffman, arithmetic and JPEG-extension segments of the same range.
            if (0xc0 ... 0xcf).contains(type) && type != 0xc4 && type != 0xc8 && type != 0xcc {
                guard let height = bigEndian(data, offset + 5, 2), let width = bigEndian(data, offset + 7, 2), width > 0, height > 0 else {
                    return nil
                }
                return PixelDimensions(width: Int32(width), height: Int32(height))
            }
            if type == 0xda {
                return nil
            }
            offset += 2 + Int(length)
        }
        return nil
    }

    /// Seconds in an Ogg Opus file (48000 samples each): the position its last page ends at.
    static func oggOpusDuration(size: Int64, read: (Int64, Int64) -> Data?) -> Double? {
        let pageMark = Data("OggS".utf8)
        guard size > 27, read(0, 4) == pageMark else {
            return nil
        }
        // A page takes at most 65307 bytes, so the last one starts in these.
        let tailSize = min(size, 65307)
        guard let tail = read(size - tailSize, tailSize), let page = tail.range(of: pageMark, options: .backwards) else {
            return nil
        }
        let start = page.lowerBound - tail.startIndex
        guard let position = bigEndian(tail, start + 6, 8)?.byteSwapped, position > 0, position < 48000 * 60 * 60 * 24 else {
            return nil
        }
        return Double(position) / 48000.0
    }

    static func mp4Video(size: Int64, read: (Int64, Int64) -> Data?) -> (duration: Double, dimensions: PixelDimensions)? {
        guard let start = read(4, 4), start == Data("ftyp".utf8) else {
            return nil
        }
        // The movie box, found by its header among the file's top boxes: the media data itself is not read.
        var offset: Int64 = 0
        var movie: Data?
        while offset + 8 <= size, let header = read(offset, min(16, size - offset)), let shortSize = bigEndian(header, 0, 4) {
            var boxSize = shortSize
            var headerSize: Int64 = 8
            if shortSize == 1 {
                guard let longSize = bigEndian(header, 8, 8) else {
                    return nil
                }
                boxSize = longSize
                headerSize = 16
            } else if shortSize == 0 {
                boxSize = UInt64(size - offset)
            }
            guard boxSize >= UInt64(headerSize), boxSize <= UInt64(size - offset) else {
                return nil
            }
            if header.dropFirst(4).prefix(4) == Data("moov".utf8) {
                guard boxSize <= 32 * 1024 * 1024 else {
                    return nil
                }
                movie = read(offset + headerSize, Int64(boxSize) - headerSize)
                break
            }
            offset += Int64(boxSize)
        }
        guard let movie, let movieHeader = AstraMediaFileInfo.boxes(movie).first(where: { $0.type == "mvhd" })?.content else {
            return nil
        }
        let isLong = bigEndian(movieHeader, 0, 1) == 1
        guard let timescale = bigEndian(movieHeader, isLong ? 20 : 12, 4), timescale > 0, let duration = isLong ? bigEndian(movieHeader, 24, 8) : bigEndian(movieHeader, 16, 4) else {
            return nil
        }
        for track in AstraMediaFileInfo.boxes(movie) where track.type == "trak" {
            guard let header = AstraMediaFileInfo.boxes(track.content).first(where: { $0.type == "tkhd" })?.content else {
                continue
            }
            // After the matrix, as 16.16 numbers; zero for a sound track. The matrix of a track turned by 90 degrees has
            // no scale on its diagonal.
            let matrix = bigEndian(header, 0, 1) == 1 ? 52 : 40
            guard let scale = bigEndian(header, matrix, 4), let width = bigEndian(header, matrix + 36, 4).map({ Int32($0 >> 16) }), let height = bigEndian(header, matrix + 40, 4).map({ Int32($0 >> 16) }), width > 0, height > 0 else {
                continue
            }
            let isTurned = scale == 0
            return (Double(duration) / Double(timescale), PixelDimensions(width: isTurned ? height : width, height: isTurned ? width : height))
        }
        return nil
    }

    private static func boxes(_ data: Data) -> [(type: String, content: Data)] {
        var result: [(type: String, content: Data)] = []
        var offset = 0
        while let size = bigEndian(data, offset, 4), size >= 8, size <= UInt64(data.count - offset) {
            let start = data.startIndex + offset
            result.append((String(decoding: data[(start + 4) ..< (start + 8)], as: UTF8.self), Data(data[(start + 8) ..< (start + Int(size))])))
            offset += Int(size)
        }
        return result
    }
}
