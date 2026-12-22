import XCTest
import TelegramApi
@testable import TelegramCore

/// AstraGram ghost mode: which requests are answered with "offline". "Offline" moves "last seen" to now, so a message
/// sent via schedule must not cause it by itself.
final class AstraGhostActivityTests: XCTestCase {
    private func sendMessage(scheduleDate: Int32?) -> FunctionDescription {
        let flags: Int32 = scheduleDate == nil ? 0 : (1 << 10)
        return Api.functions.messages.sendMessage(flags: flags, peer: .inputPeerSelf, replyTo: nil, message: "text", randomId: 1, replyMarkup: nil, entities: nil, scheduleDate: scheduleDate, scheduleRepeatPeriod: nil, sendAs: nil, quickReplyShortcut: nil, effect: nil, allowPaidStars: nil, suggestedPost: nil, richMessage: nil).0
    }

    func testAPlainMessageShowsTheAccountOnline() {
        XCTAssertEqual(astraRequestActivity(self.sendMessage(scheduleDate: nil)), .certain)
    }

    func testAScheduledMessageIsNotAnsweredWithOffline() {
        XCTAssertEqual(astraRequestActivity(self.sendMessage(scheduleDate: 1_800_000_000)), .possible)
    }

    func testOtherRequests() {
        XCTAssertEqual(astraRequestActivity(Api.functions.account.updateStatus(offline: .boolTrue).0), .none)
        XCTAssertEqual(astraRequestActivity(Api.functions.users.getUsers(id: [.inputUserSelf]).0), .none, "asking for the status must not cause another question")
        XCTAssertEqual(astraRequestActivity(Api.functions.messages.readHistory(peer: .inputPeerSelf, maxId: 1).0), .certain)
        XCTAssertEqual(astraRequestActivity(Api.functions.messages.getHistory(peer: .inputPeerSelf, offsetId: 0, offsetDate: 0, addOffset: 0, limit: 1, maxId: 0, minId: 0, hash: 0).0), .none)
        XCTAssertEqual(astraRequestActivity(Api.functions.messages.clearAllDrafts().0), .possible)
    }
}
