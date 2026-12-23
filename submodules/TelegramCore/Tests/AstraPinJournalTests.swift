import XCTest
import Postbox
@testable import TelegramCore

/// The journal of what changed the pinned chats: counts for every change, the old order for one the user did not make.
final class AstraPinJournalTests: XCTestCase {
    private let account = PeerId(namespace: Namespaces.Peer.CloudUser, id: PeerId.Id._internalFromInt64Value(424_242))

    override func setUp() {
        super.setUp()
        self.clear()
    }

    override func tearDown() {
        self.clear()
        super.tearDown()
    }

    private func clear() {
        UserDefaults.standard.removeObject(forKey: AstraPinJournal.key(accountPeerId: self.account, groupId: .root))
    }

    private func pins(_ ids: [Int64]) -> [PinnedItemId] {
        return ids.map { .peer(PeerId(namespace: Namespaces.Peer.CloudUser, id: PeerId.Id._internalFromInt64Value($0))) }
    }

    private func change(_ source: AstraPinJournal.Source, _ before: [Int64], _ after: [Int64]) {
        AstraPinJournal.changed(accountPeerId: self.account, groupId: .root, source: source, before: self.pins(before), after: self.pins(after))
    }

    private func entries(_ name: String) -> [[String: Any]] {
        return UserDefaults.standard.dictionary(forKey: AstraPinJournal.key(accountPeerId: self.account, groupId: .root))?[name] as? [[String: Any]] ?? []
    }

    private func sources(_ name: String) -> [String] {
        return self.entries(name).compactMap { $0["source"] as? String }
    }

    /// Pins taken off without the user keep the whole order they had; the user's own changes keep counts only.
    func testOnlyALossWithoutTheUserKeepsTheOrder() {
        self.change(.user, [], [1])
        self.change(.user, [1], [])
        XCTAssertEqual(self.sources("lost"), [])
        self.change(.user, [], [3, 1, 2])
        self.change(.sync, [3, 1, 2], [])
        XCTAssertEqual(self.sources("lost"), ["sync"])
        XCTAssertEqual((self.entries("lost").first?["ids"] as? [NSNumber])?.map { $0.int64Value }, [3, 1, 2])
        XCTAssertEqual(self.entries("log").last?["before"] as? Int, 3)
        XCTAssertEqual(self.entries("log").last?["after"] as? Int, 0)
        XCTAssertNil(self.entries("log").last?["ids"])
    }

    /// The same number of pins with one replaced is a loss too; a new order is none.
    func testAReplacedPinIsALossAndANewOrderIsNot() {
        self.change(.update, [1, 2], [2, 1])
        XCTAssertEqual(self.sources("lost"), [])
        self.change(.update, [2, 1], [2, 3])
        XCTAssertEqual(self.sources("lost"), ["update"])
    }

    /// A change by something that writes no entry shows at the next look, with the order it lost.
    func testAChangeNotedByNobodyShows() {
        AstraPinJournal.checkLast(accountPeerId: self.account, groupId: .root, current: self.pins([1, 2]))
        XCTAssertEqual(self.sources("log"), [])
        AstraPinJournal.checkLast(accountPeerId: self.account, groupId: .root, current: self.pins([]))
        XCTAssertEqual(self.sources("lost"), ["other"])
        XCTAssertEqual((self.entries("lost").first?["ids"] as? [NSNumber])?.count, 2)
    }

    func testTheServersAnswerIsNoted() {
        AstraPinJournal.sent(accountPeerId: self.account, groupId: .root, serverCount: 5, sentCount: 7)
        AstraPinJournal.answered(accountPeerId: self.account, groupId: .root, sentCount: 7, accepted: false)
        XCTAssertEqual(self.sources("log"), ["send", "answer"])
        XCTAssertEqual(self.entries("log").last?["result"] as? String, "refused")
    }

    /// The journal stays small, and everyday entries do not push a loss out.
    func testTheSizeIsLimited() {
        self.change(.sync, [1, 2], [])
        for _ in 0 ..< AstraPinJournal.maxEntries {
            self.change(.user, [], [1])
            self.change(.user, [1], [])
        }
        XCTAssertEqual(self.entries("log").count, AstraPinJournal.maxEntries)
        XCTAssertEqual(self.sources("lost"), ["sync"])
        for _ in 0 ..< AstraPinJournal.maxLost + 5 {
            self.change(.page, [1, 2], [])
        }
        XCTAssertEqual(self.entries("lost").count, AstraPinJournal.maxLost)
    }
}
