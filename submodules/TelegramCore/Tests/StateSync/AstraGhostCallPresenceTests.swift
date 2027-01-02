import Foundation
import XCTest
import SwiftSignalKit
import TelegramApi
@testable import TelegramCore

/// AstraGram ghost mode during a call: a call keeps the app running in the background, and its audio session keeps
/// the network alive, but with "hide online status" on nothing may report the account online.
final class AstraGhostCallPresenceTests: StateSyncTestCase {
    private var hidden = false
    private var manager: AccountPresenceManager?

    override func setUpWithError() throws {
        try super.setUpWithError()
        self.hidden = AstraGramSettings.stored.hideOnlineStatus
        self.server.always("account.updateStatus", { _ in .result(Api.Bool.boolTrue) })
        self.server.always("phone.requestCall", { _ in .error(code: 400, text: "PARTICIPANT_VERSION_OUTDATED") })
        self.server.always("users.getUsers", { _ in .result([Api.User]()) })
    }

    override func tearDown() {
        self.manager = nil
        let hidden = self.hidden
        AstraGramSettings.update { $0.hideOnlineStatus = hidden }
        super.tearDown()
    }

    /// What was reported: true for "online".
    private var reports: [Bool] {
        let online = Api.functions.account.updateStatus(offline: .boolFalse).1.makeData()
        return self.server.requests.filter { $0.name == "account.updateStatus" }.map { $0.payload == online }
    }

    /// The app in front, a call, the app in the background while the call goes on, the app in front again.
    private func runCall(hidden: Bool) {
        AstraGramSettings.update { $0.hideOnlineStatus = hidden }
        let inForeground = ValuePromise<Bool>(false, ignoreRepeated: true)
        self.manager = AccountPresenceManager(shouldKeepOnlinePresence: inForeground.get(), astraOwnPresenceOnline: .never(), network: self.network)
        inForeground.set(true)
        self.settle()
        let _ = self.network.request(Api.functions.phone.requestCall(flags: 0, userId: .inputUserSelf, randomId: 1, gAHash: Buffer(data: Data(count: 32)), protocol: .phoneCallProtocol(Api.PhoneCallProtocol.Cons_phoneCallProtocol(flags: 3, minLayer: 65, maxLayer: 92, libraryVersions: ["9.0.0"])))).start()
        XCTAssertTrue(self.server.waitForRequest("phone.requestCall"))
        self.settle()
        inForeground.set(false)
        self.settle()
        inForeground.set(true)
        self.settle()
    }

    private func settle() {
        let expectation = self.expectation(description: "settled")
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.0) { expectation.fulfill() }
        self.wait(for: [expectation], timeout: 5.0)
    }

    func testACallWithTheStatusHiddenNeverReportsOnline() {
        self.runCall(hidden: true)
        XCTAssertFalse(self.reports.contains(true), "\(self.reports)")
        XCTAssertTrue(self.reports.contains(false), "starting the call is answered with \"offline\"")
    }

    /// The check above can see "online" at all.
    func testACallWithTheStatusShownReportsOnline() {
        self.runCall(hidden: false)
        XCTAssertTrue(self.reports.contains(true), "\(self.reports)")
    }
}
