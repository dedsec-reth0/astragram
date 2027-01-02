import Foundation
import XCTest
import SwiftSignalKit
@testable import Postbox

/// Per-peer storage statistics: every peer that references an item must be
/// credited with the item's size exactly once, so that the debit applied to every
/// referencing peer on removal brings the peer back to what its other items sum to.
final class StorageBoxPeerStatsTests: XCTestCase {
    private let contentType: UInt8 = 3

    private var basePath: String!
    private var storageBox: StorageBox!

    override func setUp() {
        super.setUp()
        self.basePath = NSTemporaryDirectory() + "StorageBoxPeerStatsTests-" + UUID().uuidString
        try? FileManager.default.createDirectory(atPath: self.basePath, withIntermediateDirectories: true)
        self.storageBox = StorageBox(logger: StorageBox.Logger(impl: { _ in }), basePath: self.basePath, isMainProcess: true)
    }

    override func tearDown() {
        self.storageBox = nil
        let _ = try? FileManager.default.removeItem(atPath: self.basePath)
        super.tearDown()
    }

    // MARK: - Helpers

    private func peer(_ id: Int64) -> PeerId {
        return PeerId(namespace: PeerId.Namespace._internalFromInt32Value(0), id: PeerId.Id._internalFromInt64Value(id))
    }

    private func reference(_ peerId: PeerId, message: Int32) -> StorageBox.Reference {
        return StorageBox.Reference(peerId: peerId.toInt64(), messageNamespace: 0, messageId: message)
    }

    private func itemId(_ name: String) -> Data {
        return name.data(using: .utf8)!
    }

    /// Mirrors MediaBox: the reference is registered without a size, and the size
    /// arrives separately once the file is complete.
    private func download(_ item: String, by peerId: PeerId, message: Int32, size: Int64) {
        self.storageBox.add(reference: self.reference(peerId, message: message), to: self.itemId(item), contentType: self.contentType)
        self.storageBox.update(id: self.itemId(item), size: size)
    }

    private func peerSize(_ peerId: PeerId) -> Int64 {
        let stats = self.allStats()
        return stats.peers[peerId]?.contentTypes[self.contentType]?.size ?? 0
    }

    private func allStats() -> StorageBox.AllStats {
        let expectation = self.expectation(description: "stats")
        var result: StorageBox.AllStats?
        let disposable = self.storageBox.getAllStats().start(next: { stats in
            result = stats
            expectation.fulfill()
        })
        self.wait(for: [expectation], timeout: 5.0)
        disposable.dispose()
        return result!
    }

    // MARK: - Tests

    func testPeerReferencingAnAlreadyStoredItemIsCreditedWithItsSize() {
        let first = self.peer(1)
        let second = self.peer(2)

        self.download("shared", by: first, message: 10, size: 5_000)
        self.storageBox.add(reference: self.reference(second, message: 20), to: self.itemId("shared"), contentType: self.contentType)

        XCTAssertEqual(self.peerSize(first), 5_000)
        XCTAssertEqual(self.peerSize(second), 5_000)
    }

    func testRemovingASharedItemLeavesEachPeerWithItsOwnItems() {
        let first = self.peer(1)
        let second = self.peer(2)

        self.download("own-of-first", by: first, message: 10, size: 10_000)
        self.download("own-of-second", by: second, message: 20, size: 7_000)
        self.download("shared", by: first, message: 11, size: 5_000)
        self.storageBox.add(reference: self.reference(second, message: 21), to: self.itemId("shared"), contentType: self.contentType)

        self.storageBox.remove(ids: [self.itemId("shared")])

        XCTAssertEqual(self.peerSize(first), 10_000)
        XCTAssertEqual(self.peerSize(second), 7_000)
    }

    func testSamePeerReferencingAnItemFromASecondMessageIsNotCreditedTwice() {
        let peer = self.peer(1)

        self.download("shared", by: peer, message: 10, size: 5_000)
        self.storageBox.add(reference: self.reference(peer, message: 11), to: self.itemId("shared"), contentType: self.contentType)

        XCTAssertEqual(self.peerSize(peer), 5_000)
    }

    func testTotalIsCountedOncePerItemRegardlessOfReferencingPeers() {
        let first = self.peer(1)
        let second = self.peer(2)

        self.download("shared", by: first, message: 10, size: 5_000)
        self.storageBox.add(reference: self.reference(second, message: 20), to: self.itemId("shared"), contentType: self.contentType)

        XCTAssertEqual(self.allStats().total.contentTypes[self.contentType]?.size, 5_000)
    }

    // MARK: - Adding stored items again (the background reindex)

    private func items(_ item: String, peers: [PeerId], messagesPerPeer: Int32, size: Int64) -> [(reference: StorageBox.Reference, id: Data, contentType: UInt8, size: Int64)] {
        return peers.flatMap { peerId in
            return (1 ... messagesPerPeer).map { message in
                return (reference: self.reference(peerId, message: message), id: self.itemId(item), contentType: self.contentType, size: size)
            }
        }
    }

    func testAddingTheSameBatchAgainChangesNothing() {
        let peers = [self.peer(1), self.peer(2), self.peer(3)]
        let batch = self.items("shared", peers: peers, messagesPerPeer: 4, size: 5_000)

        self.storageBox.batchAdd(items: batch)
        self.storageBox.batchAdd(items: batch)

        for peerId in peers {
            XCTAssertEqual(self.peerSize(peerId), 5_000)
        }
        XCTAssertEqual(self.allStats().total.contentTypes[self.contentType]?.size, 5_000)
    }

    func testBatchWithANewSizeUpdatesEveryReferencingPeerOnce() {
        let first = self.peer(1)
        let second = self.peer(2)
        let third = self.peer(3)

        self.storageBox.batchAdd(items: self.items("shared", peers: [first, second], messagesPerPeer: 2, size: 5_000))
        self.storageBox.batchAdd(items: self.items("shared", peers: [second, third], messagesPerPeer: 2, size: 8_000))

        XCTAssertEqual(self.peerSize(first), 8_000)
        XCTAssertEqual(self.peerSize(second), 8_000)
        XCTAssertEqual(self.peerSize(third), 8_000)
        XCTAssertEqual(self.allStats().total.contentTypes[self.contentType]?.size, 8_000)

        self.storageBox.remove(ids: [self.itemId("shared")])

        XCTAssertEqual(self.peerSize(first), 0)
        XCTAssertEqual(self.peerSize(second), 0)
        XCTAssertEqual(self.peerSize(third), 0)
    }

    func testAPeerWhoseIdIsNextToAReferencingOneIsStillCredited() {
        self.download("shared", by: self.peer(2), message: 10, size: 5_000)
        self.storageBox.add(reference: self.reference(self.peer(1), message: 1), to: self.itemId("shared"), contentType: self.contentType)
        self.storageBox.add(reference: self.reference(self.peer(3), message: 1), to: self.itemId("shared"), contentType: self.contentType)

        XCTAssertEqual(self.peerSize(self.peer(1)), 5_000)
        XCTAssertEqual(self.peerSize(self.peer(2)), 5_000)
        XCTAssertEqual(self.peerSize(self.peer(3)), 5_000)
    }

    /// A sticker or a custom emoji is one file used by thousands of messages. iOS killed the app
    /// for the CPU time its reindex took: every reference used to read all the others. The work
    /// must grow with the number of references, not with its square, so eight times the
    /// references may take far less than the 64 times longer that a quadratic pass takes.
    func testReindexingAFileUsedInManyMessagesIsNotQuadratic() {
        func reindexTime(_ item: String, messages: Int32) -> Double {
            let batch = self.items(item, peers: [self.peer(1)], messagesPerPeer: messages, size: 5_000)
            self.storageBox.batchAdd(items: batch)
            let _ = self.allStats()

            let startTime = ProcessInfo.processInfo.systemUptime
            self.storageBox.batchAdd(items: batch)
            let _ = self.allStats()
            return ProcessInfo.processInfo.systemUptime - startTime
        }

        let small = reindexTime("small", messages: 500)
        let large = reindexTime("large", messages: 4_000)
        print("StorageBox reindex: 500 references \(small) s, 4000 references \(large) s")

        XCTAssertLessThan(large, max(small, 0.005) * 30.0)
    }
}
