import XCTest
import Postbox
@testable import TelegramCore

/// The order "Restore Pins" leaves: the lost chats back in their old order, nothing pinned now taken off.
final class AstraPinHistoryTests: XCTestCase {
    private func pins(_ ids: [Int64], namespace: PeerId.Namespace = Namespaces.Peer.CloudUser) -> [PinnedItemId] {
        return ids.map { .peer(PeerId(namespace: namespace, id: PeerId.Id._internalFromInt64Value($0))) }
    }

    private func merged(_ current: [Int64], _ lost: [Int64], limit: Int = 10, gone: [Int64] = []) -> (itemIds: [PinnedItemId], restored: AstraPinHistory.Restored) {
        let goneItems = self.pins(gone)
        return AstraPinHistory.merged(current: self.pins(current), lost: self.pins(lost), limit: limit, isInList: { !goneItems.contains($0) })
    }

    func testAnEmptyListGetsTheOldOrder() {
        let (itemIds, restored) = self.merged([], [3, 1, 2])
        XCTAssertEqual(itemIds, self.pins([3, 1, 2]))
        XCTAssertEqual(restored.peerIds.count, 3)
    }

    func testLostChatsGoBackToTheirNeighbours() {
        XCTAssertEqual(self.merged([2, 4], [1, 2, 3, 4, 5]).itemIds, self.pins([1, 2, 3, 4, 5]))
        XCTAssertEqual(self.merged([2, 4], [1, 2, 3, 4, 5]).restored.alreadyPinned, 2)
    }

    /// Pins made since, and an order changed since, stay.
    func testWhatIsPinnedNowStaysInItsOrder() {
        XCTAssertEqual(self.merged([9], [1, 2]).itemIds, self.pins([9, 1, 2]))
        XCTAssertEqual(self.merged([4, 9, 2], [1, 2, 3, 4]).itemIds.filter { self.pins([4, 9, 2]).contains($0) }, self.pins([4, 9, 2]))
    }

    func testChatsNoLongerInTheListAreSkipped() {
        let (itemIds, restored) = self.merged([], [1, 2, 3], gone: [2])
        XCTAssertEqual(itemIds, self.pins([1, 3]))
        XCTAssertEqual(restored.missing, 1)
    }

    func testTheLimitIsKeptAndNothingIsTakenOffForIt() {
        let (itemIds, restored) = self.merged([8, 9], [1, 2, 3], limit: 4)
        XCTAssertEqual(itemIds, self.pins([8, 9, 1, 2]))
        XCTAssertEqual(restored.overLimit, 1)
        XCTAssertEqual(self.merged([7, 8, 9], [1], limit: 2).itemIds, self.pins([7, 8, 9]))
    }

    func testSecretChatsHaveTheirOwnLimit() {
        let secret = self.pins([1], namespace: Namespaces.Peer.SecretChat)
        XCTAssertEqual(AstraPinHistory.merged(current: self.pins([1, 2]), lost: secret, limit: 2, isInList: { _ in true }).itemIds, self.pins([1, 2]) + secret)
    }
}
