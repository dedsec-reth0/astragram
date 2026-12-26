import Foundation
import XCTest
import SwiftSignalKit
import Postbox
import TelegramApi
@testable import TelegramCore

private let getHistory = "messages.getHistory"
private let getMessages = "messages.getMessages"

/// AstraGram: opened view-once media stays when the server's copy of its message comes without it, and media lost that way
/// comes back from the media cache. Helpers are in HistoryFillReconciliationTests.swift.
final class AstraViewOnceTests: StateSyncTestCase {
    private let photoResource = CloudPhotoSizeMediaResource(datacenterId: 2, photoId: -77, accessHash: 1, sizeSpec: "y", size: 21, fileReference: nil)

    /// A JPEG up to its frame header: 640 by 480.
    private let jpeg = Data([0xff, 0xd8, 0xff, 0xe0, 0x00, 0x04, 0x00, 0x00, 0xff, 0xc0, 0x00, 0x0b, 0x08, 0x01, 0xe0, 0x02, 0x80, 0x01, 0x01, 0x11, 0x00])

    private func storeViewOncePhoto(_ peerId: PeerId) {
        let image = TelegramMediaImage(imageId: MediaId(namespace: Namespaces.Media.CloudImage, id: -77), representations: [TelegramMediaImageRepresentation(dimensions: PixelDimensions(width: 640, height: 480), resource: self.photoResource, progressiveSizes: [], immediateThumbnailData: nil)], immediateThumbnailData: nil, reference: nil, partialReference: nil, flags: [])
        self.store(peerId, attributes: [AutoclearTimeoutMessageAttribute(timeout: viewOnceTimeout, countdownBeginTime: nil)], media: [image])
    }

    private func store(_ peerId: PeerId, attributes: [MessageAttribute], media: [Media]) {
        let message = StoreMessage(id: self.messageId(peerId, 10), customStableId: nil, globallyUniqueId: nil, groupingKey: nil, threadId: nil, timestamp: self.baseDate + 10, flags: [.Incoming], tags: [], globalTags: [], localTags: [], forwardInfo: nil, authorId: peerId, text: "", attributes: attributes, media: media)
        self.fixture.transaction { transaction -> Void in
            let _ = transaction.addMessages([message], location: .Random)
        }
    }

    func testAHistoryFillKeepsOpenedViewOnceMedia() {
        self.fixture.seedAccount(state: self.state(pts: 100))
        let peerId = self.seedUserChat(500)
        self.storeViewOncePhoto(peerId)

        self.addHistoryFillHole(peerId)
        let answer = StateSyncApi.messages([
            StateSyncApi.privateMessage(id: 10, peerUserId: 500, fromUserId: 500, date: self.baseDate + 10, text: "", media: .messageMediaPhoto(.init(flags: 1 << 2, photo: nil, ttlSeconds: viewOnceTimeout, video: nil)))
        ])
        self.server.always(getHistory, { _ in .result(answer) })
        self.server.always(getMessages, { _ in .result(answer) })
        let _ = self.runHistoryFill(peerInput: .direct(peerId: peerId, threadId: nil), direction: self.downwardFillDirection(peerId))

        let message = self.fixture.message(self.messageId(peerId, 10))
        XCTAssertTrue(message?.media.first is TelegramMediaImage)
        XCTAssertEqual(message?.containsSecretMedia, true)
    }

    func testExpiredMediaStillExpiresOverOrdinaryMessages() {
        self.fixture.seedAccount(state: self.state(pts: 100))
        let peerId = self.seedUserChat(500)
        self.store(peerId, attributes: [], media: [])
        self.store(peerId, attributes: [], media: [TelegramMediaExpiredContent(data: .image)])
        XCTAssertTrue(self.fixture.message(self.messageId(peerId, 10))?.media.first is TelegramMediaExpiredContent)
    }

    func testRestoreFindsTheCachedPhotoOfAnExpiredMessage() {
        self.fixture.seedAccount(state: self.state(pts: 100))
        let peerId = self.seedUserChat(500)
        self.store(peerId, attributes: [], media: [TelegramMediaExpiredContent(data: .image)])

        let mediaBox = self.fixture.postbox.mediaBox
        mediaBox.storeResourceData(self.photoResource.id, data: self.jpeg, synchronous: true)
        mediaBox.storageBox.add(reference: StorageBox.Reference(peerId: peerId.toInt64(), messageNamespace: UInt8(Namespaces.Message.Cloud), messageId: 10), to: Data(self.photoResource.id.stringRepresentation.utf8), contentType: MediaResourceUserContentType.image.rawValue)

        XCTAssertEqual(self.restore(), AstraViewOnceRestore.Result(restored: 1, unreadable: 0))
        let message = self.fixture.message(self.messageId(peerId, 10))
        let image = message?.media.first as? TelegramMediaImage
        XCTAssertEqual(image?.representations.first?.resource.id, self.photoResource.id)
        XCTAssertEqual(image?.representations.first?.dimensions, PixelDimensions(width: 640, height: 480))
        XCTAssertEqual(message?.containsSecretMedia, true)

        // Nothing is left to restore.
        XCTAssertEqual(self.restore(), AstraViewOnceRestore.Result(restored: 0, unreadable: 0))
    }

    /// "Clear Cache" removes the cached file; the kept one stays.
    func testCachedViewOnceMediaIsKeptApartFromTheCache() {
        self.fixture.seedAccount(state: self.state(pts: 100))
        let peerId = self.seedUserChat(500)
        self.storeViewOncePhoto(peerId)
        let mediaBox = self.fixture.postbox.mediaBox
        mediaBox.storeResourceData(self.photoResource.id, data: self.jpeg, synchronous: true)
        mediaBox.storageBox.add(reference: StorageBox.Reference(peerId: peerId.toInt64(), messageNamespace: UInt8(Namespaces.Message.Cloud), messageId: 10), to: Data(self.photoResource.id.stringRepresentation.utf8), contentType: MediaResourceUserContentType.image.rawValue)

        let kept = self.expectation(description: "kept")
        let removed = self.expectation(description: "removed")
        let disposable = (AstraViewOnceRestore.keepCached(postbox: self.fixture.postbox)).start(completed: {
            kept.fulfill()
        })
        self.wait(for: [kept], timeout: 10.0)
        disposable.dispose()
        let removal = mediaBox.removeCachedResources([self.photoResource.id], force: true).start(completed: {
            removed.fulfill()
        })
        self.wait(for: [removed], timeout: 10.0)
        removal.dispose()

        XCTAssertNil(mediaBox.completedResourceStoragePath(id: self.photoResource.id))
        let image = self.fixture.message(self.messageId(peerId, 10))?.media.first
        XCTAssertEqual(AstraDeletedMediaRescue.availableMedia(mediaBox: mediaBox, peerId: peerId, media: [image].compactMap { $0 }).count, 1)
    }

    private func restore() -> AstraViewOnceRestore.Result? {
        let done = self.expectation(description: "restored")
        let value = Atomic<AstraViewOnceRestore.Result?>(value: nil)
        let disposable = AstraViewOnceRestore.restore(postbox: self.fixture.postbox).start(next: { result in
            let _ = value.swap(result)
            done.fulfill()
        })
        self.wait(for: [done], timeout: 10.0)
        disposable.dispose()
        return value.with { $0 }
    }

    func testResourceIds() {
        XCTAssertEqual(AstraViewOnceRestore.File(resourceId: "telegram-cloud-photo-size-2--123-y"), .photo(datacenterId: 2, photoId: -123, sizeSpec: "y"))
        XCTAssertEqual(AstraViewOnceRestore.File(resourceId: "telegram-cloud-document-4-5"), .document(datacenterId: 4, fileId: 5))
        XCTAssertNil(AstraViewOnceRestore.File(resourceId: "telegram-cloud-document-size-4-5-m"))
        XCTAssertNil(AstraViewOnceRestore.File(resourceId: "telegram-peer-photo-size-2-1-1-0-0"))
    }

    func testVoiceDuration() {
        var file = Data("OggS".utf8) + Data(count: 30)
        file += Data("OggS".utf8) + Data([0, 4]) + withUnsafeBytes(of: UInt64(48000 * 3).littleEndian, { Data($0) }) + Data(count: 20)
        XCTAssertEqual(AstraMediaFileInfo.oggOpusDuration(size: Int64(file.count), read: self.reader(file)), 3.0)
        XCTAssertNil(AstraMediaFileInfo.oggOpusDuration(size: 40, read: self.reader(Data(count: 40))))
    }

    func testVideoDurationAndSize() {
        func number(_ value: UInt32) -> Data {
            return withUnsafeBytes(of: value.bigEndian, { Data($0) })
        }
        func box(_ type: String, _ content: Data) -> Data {
            return number(UInt32(content.count + 8)) + Data(type.utf8) + content
        }
        // Turned by 90 degrees, as a phone records a portrait video.
        let matrix = [0, 0x10000, 0, UInt32(bitPattern: Int32(-0x10000)), 0, 0, 0, 0, 0x40000000].reduce(Data(), { $0 + number($1) })
        let sound = box("trak", box("tkhd", Data(count: 84)))
        let picture = box("trak", box("tkhd", Data(count: 40) + matrix + number(1280 << 16) + number(720 << 16)))
        let movie = box("moov", box("mvhd", Data(count: 12) + number(600) + number(1500) + Data(count: 80)) + sound + picture)
        let file = box("ftyp", Data(count: 8)) + box("mdat", Data(count: 100)) + movie
        let video = AstraMediaFileInfo.mp4Video(size: Int64(file.count), read: self.reader(file))
        XCTAssertEqual(video?.duration, 2.5)
        XCTAssertEqual(video?.dimensions, PixelDimensions(width: 720, height: 1280))
    }

    private func reader(_ data: Data) -> (Int64, Int64) -> Data? {
        return { offset, count in
            guard offset >= 0, offset <= Int64(data.count) else {
                return nil
            }
            return Data(data.dropFirst(Int(offset)).prefix(Int(count)))
        }
    }
}
