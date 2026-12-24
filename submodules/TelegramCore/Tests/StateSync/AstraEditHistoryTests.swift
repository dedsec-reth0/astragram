import Foundation
import XCTest
import SwiftSignalKit
import Postbox
import TelegramApi
@testable import TelegramCore

private let getHistory = "messages.getHistory"
private let getMessages = "messages.getMessages"

/// AstraGram's edit history: the version an edit replaces is kept, whichever way the edit arrives, and is what the chat
/// shows above the edited text. Helpers are in HistoryFillReconciliationTests.swift.
final class AstraEditHistoryTests: StateSyncTestCase {
    override func setUpWithError() throws {
        try super.setUpWithError()
        // The store opens only with the account's key, which the fixture's Postbox does not pass on.
        AstraMessageStore.setEncryptionParameters(ValueBoxEncryptionParameters(
            forceEncryptionIfNoSet: false,
            key: ValueBoxEncryptionParameters.Key(data: Data(count: 32))!,
            salt: ValueBoxEncryptionParameters.Salt(data: Data(count: 16))!
        ))
    }

    private func previousText(_ peerId: PeerId, _ id: MessageId.Id) -> String? {
        guard let message = self.fixture.message(self.messageId(peerId, id)) else {
            XCTFail("message \(id) is not stored")
            return nil
        }
        return AstraMessageStore.forMediaBoxBasePath(self.fixture.postbox.mediaBox.basePath).previousText(message: message)?.text
    }

    private func fill(_ peerId: PeerId, text: String, editDate: Int32?) {
        self.addHistoryFillHole(peerId)
        let answer = StateSyncApi.messages([
            StateSyncApi.privateMessage(id: 10, peerUserId: 500, fromUserId: 500, date: self.baseDate + 10, text: text, editDate: editDate)
        ])
        self.server.always(getHistory, { _ in .result(answer) })
        self.server.always(getMessages, { _ in .result(answer) })
        let _ = self.runHistoryFill(peerInput: .direct(peerId: peerId, threadId: nil), direction: self.downwardFillDirection(peerId))
        XCTAssertEqual(self.fixture.message(self.messageId(peerId, 10))?.text, text, "precondition: the fill stored its answer")
    }

    /// An edit made while the app was away comes with a history fill, not as an update.
    func testAnEditAHistoryFillBringsKeepsTheOldText() {
        self.fixture.seedAccount(state: self.state(pts: 100))
        let peerId = self.seedUserChat(500)
        self.storeHistoryFillMessages(peerId: peerId, ids: [10], text: "first")
        XCTAssertNil(self.previousText(peerId, 10))

        self.fill(peerId, text: "second", editDate: self.baseDate + 100)
        XCTAssertEqual(self.previousText(peerId, 10), "first")

        // The text before the last edit, not the first one.
        self.fill(peerId, text: "third", editDate: self.baseDate + 200)
        XCTAssertEqual(self.previousText(peerId, 10), "second")

        // The same edit again adds nothing.
        self.fill(peerId, text: "third", editDate: self.baseDate + 200)
        XCTAssertEqual(self.previousText(peerId, 10), "second")
    }
}
