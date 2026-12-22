import Foundation
import XCTest
import SwiftSignalKit
import Postbox
import TelegramApi
@testable import TelegramCore

private let getHistory = "messages.getHistory"
private let getMessages = "messages.getMessages"

/// History fills with AstraGram's anti-delete on: what the server no longer has stays in the chat marked as deleted, and
/// the fill still closes its hole. Helpers are in HistoryFillReconciliationTests.swift.
final class AstraAntiDeleteFillTests: StateSyncTestCase {
    override func setUpWithError() throws {
        try super.setUpWithError()
        StateSyncFixture.setAntiDelete(true)
    }

    override func tearDown() {
        StateSyncFixture.setAntiDelete(false)
        super.tearDown()
    }

    private func isKept(_ peerId: PeerId, _ id: MessageId.Id) -> Bool {
        return self.fixture.message(self.messageId(peerId, id))?.astraDeletedAt != nil
    }

    /// A kept message is settled: no hole is opened over it again, or the open chat would load without end.
    func testKeptMessagesLeaveNoHole() {
        self.fixture.seedAccount(state: self.state(pts: 100))
        let peerId = self.seedUserChat(500)
        self.storeHistoryFillMessages(peerId: peerId, ids: [10, 11])
        self.addHistoryFillHole(peerId)
        self.server.always(getHistory, { _ in .result(StateSyncApi.messages([])) })
        self.server.always(getMessages, { _ in .result(StateSyncApi.messages([])) })

        let result = self.runHistoryFill(peerInput: .direct(peerId: peerId, threadId: nil), direction: self.downwardFillDirection(peerId))

        XCTAssertEqual(self.server.requestNames, [getHistory, getMessages])
        XCTAssertEqual(result?.removedIndices, IndexSet(integersIn: 1 ... Int(Int32.max - 1)))
        XCTAssertEqual(self.fixture.holes(peerId: peerId), IndexSet())
        XCTAssertTrue(self.isKept(peerId, 10))
        XCTAssertTrue(self.isKept(peerId, 11))
    }

    /// More kept messages at the edge than a round reads: the stored messages behind them are still confirmed.
    func testKeptMessagesDoNotHideTheCandidatesBehindThem() {
        self.fixture.seedAccount(state: self.state(pts: 100))
        let peerId = self.seedUserChat(500)
        self.storeHistoryFillMessages(peerId: peerId, ids: Array(1 ... 450))
        self.addHistoryFillHole(peerId)
        self.server.always(getHistory, { _ in .result(StateSyncApi.messages([])) })
        self.server.always(getMessages, { _ in .result(StateSyncApi.messages([])) })

        // Each fill starts from the top again, over what the ones before it kept.
        for _ in 0 ..< 3 {
            let _ = self.runHistoryFill(peerInput: .direct(peerId: peerId, threadId: nil), direction: self.downwardFillDirection(peerId))
        }

        XCTAssertEqual(self.server.requestNames, [getHistory, getMessages, getHistory, getMessages, getHistory, getMessages])
        XCTAssertEqual(self.fixture.holes(peerId: peerId), IndexSet())
        for id: MessageId.Id in [1, 50, 51, 250, 251, 450] {
            XCTAssertTrue(self.isKept(peerId, id), "\(id)")
        }
    }
}
