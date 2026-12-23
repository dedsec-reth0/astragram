import XCTest
import Postbox
@testable import TelegramCore

/// The chats pinned above the server's limit with Local Premium: the server gets as many as it takes, the rest stay on
/// this device through every sync.
final class AstraLocalPinsTests: XCTestCase {
    private func pins(_ ids: ClosedRange<Int64>) -> [PinnedItemId] {
        return ids.map { self.pin($0) }
    }

    private func pin(_ id: Int64, namespace: PeerId.Namespace = Namespaces.Peer.CloudUser) -> PinnedItemId {
        return .peer(PeerId(namespace: namespace, id: PeerId.Id._internalFromInt64Value(id)))
    }

    /// Seven chats pinned at once: the server refused all seven and kept none, and its empty list then unpinned them all.
    func testPinsAboveTheLimitSurviveTheNextSync() {
        let local = self.pins(1 ... 7)
        let (server, extra) = AstraLocalPins.split(list: local, limit: 5, serverCount: 0)
        XCTAssertEqual(server, self.pins(1 ... 5))
        XCTAssertEqual(extra, self.pins(6 ... 7))
        XCTAssertEqual(AstraLocalPins.withExtra(server: server, extra: extra, base: local, local: local, limit: 5), local)
    }

    /// Pins refused before this was recorded are kept too.
    func testPinsRefusedBeforeAreKept() {
        let local = self.pins(1 ... 7)
        XCTAssertEqual(AstraLocalPins.withExtra(server: [], extra: nil, base: local, local: local, limit: 5), local)
    }

    /// A chat unpinned on another device goes, within the limit and above it.
    func testAChatUnpinnedElsewhereGoes() {
        XCTAssertEqual(AstraLocalPins.withExtra(server: self.pins(1 ... 2), extra: nil, base: self.pins(1 ... 3), local: self.pins(1 ... 3), limit: 5), self.pins(1 ... 2))
        XCTAssertEqual(AstraLocalPins.withExtra(server: self.pins(1 ... 4), extra: self.pins(6 ... 7), base: self.pins(1 ... 7), local: self.pins(1 ... 7), limit: 5), self.pins(1 ... 4) + self.pins(6 ... 7))
    }

    /// An extra pin taken off on this device, or pinned by the server since, is not added again.
    func testAnExtraPinIsNotAddedTwiceOrBack() {
        XCTAssertEqual(AstraLocalPins.withExtra(server: self.pins(1 ... 5), extra: self.pins(6 ... 7), base: self.pins(1 ... 7), local: self.pins(1 ... 6), limit: 5), self.pins(1 ... 6))
        XCTAssertEqual(AstraLocalPins.withExtra(server: self.pins(2 ... 6), extra: self.pins(6 ... 7), base: self.pins(1 ... 7), local: self.pins(1 ... 7), limit: 5), self.pins(2 ... 7))
    }

    /// What the server already holds is never cut, and secret chats count for nothing.
    func testTheServersOwnPinsAreNeverCut() {
        XCTAssertEqual(AstraLocalPins.split(list: self.pins(1 ... 8), limit: 5, serverCount: 8).extra, [])
        let secret = self.pin(9, namespace: Namespaces.Peer.SecretChat)
        let (server, extra) = AstraLocalPins.split(list: [secret] + self.pins(1 ... 6), limit: 5, serverCount: 0)
        XCTAssertEqual(server, [secret] + self.pins(1 ... 5))
        XCTAssertEqual(extra, [self.pin(6)])
    }
}
