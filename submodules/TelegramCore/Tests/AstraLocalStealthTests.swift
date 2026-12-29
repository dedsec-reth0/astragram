import Foundation
import XCTest
import Postbox
import SwiftSignalKit
@testable import TelegramCore

/// The stories' stealth mode with Local Premium: this device's without real Premium, the server's alone with it.
final class AstraLocalStealthTests: XCTestCase {
    private var postbox: Postbox!
    private var directory: URL!
    private var hadLocalPremium = false
    private let accountPeerId = PeerId(namespace: Namespaces.Peer.CloudUser, id: PeerId.Id._internalFromInt64Value(987654416))

    override func setUpWithError() throws {
        initializeAccountManagement()
        self.hadLocalPremium = AstraGramSettings.current.localPremium
        AstraLocalPremium.registerAccount(self.accountPeerId)
        self.directory = FileManager.default.temporaryDirectory.appendingPathComponent("astralocalstealthtests-" + UUID().uuidString)
        let encryption = ValueBoxEncryptionParameters(forceEncryptionIfNoSet: false, key: try XCTUnwrap(.init(data: Data(count: 32))), salt: try XCTUnwrap(.init(data: Data(count: 16))))
        let opened = try self.value(openPostbox(basePath: self.directory.path, seedConfiguration: telegramPostboxSeedConfiguration, encryptionParameters: encryption, timestampForAbsoluteTimeBasedOperations: Int32(Date().timeIntervalSince1970), isMainProcess: true, isTemporary: false, isReadOnly: false, useCopy: false, useCaches: true, removeDatabaseOnError: false)
            |> filter { result in
                if case .upgrading = result { return false }
                return true
            })
        guard case let .postbox(postbox) = opened else {
            throw NSError(domain: "AstraLocalStealthTests", code: 1)
        }
        self.postbox = postbox
    }

    override func tearDownWithError() throws {
        let hadLocalPremium = self.hadLocalPremium
        AstraGramSettings.update { $0.localPremium = hadLocalPremium }
        AstraLocalStealth.reset(accountPeerId: self.accountPeerId)
        if let postbox = self.postbox {
            let _ = try self.value(postbox.transaction { _ in })
            let _ = try self.value(postbox.mediaBox.storageBox.all())
            let _ = try self.value(postbox.mediaBox.cacheStorageBox.all())
            postbox.mediaBox.dataQueue.sync {}
        }
        self.postbox = nil
        Postbox.sharedQueue.sync {}
        if let directory = self.directory {
            try? FileManager.default.removeItem(at: directory)
        }
    }

    private func value<T>(_ signal: Signal<T, NoError>, file: StaticString = #filePath, line: UInt = #line) throws -> T {
        let completed = expectation(description: "signal completed")
        let result = Atomic<T?>(value: nil)
        let disposable = (signal |> take(1)).start(next: { value in
            let _ = result.swap(value)
        }, completed: { completed.fulfill() })
        defer { disposable.dispose() }
        wait(for: [completed], timeout: 15)
        return try XCTUnwrap(result.with { $0 }, file: file, line: line)
    }

    private func storeAccount(premium: Bool, username: String? = "ivan") throws {
        let user = TelegramUser(id: self.accountPeerId, accessHash: nil, firstName: "Ivan", lastName: nil, username: username, phone: nil, photo: [], botInfo: nil, restrictionInfo: nil, flags: premium ? [.isPremium] : [], emojiStatus: nil, usernames: [], storiesHidden: nil, nameColor: nil, backgroundEmojiId: nil, profileColor: nil, profileBackgroundEmojiId: nil, subscriberCount: nil, verificationIconFileId: nil)
        let _ = try self.value(self.postbox.transaction { transaction in
            transaction.updatePeersInternal([user], update: { _, updated in updated })
        })
    }

    private let authorId = PeerId(namespace: Namespaces.Peer.CloudUser, id: PeerId.Id._internalFromInt64Value(7))

    private func state(over server: Stories.StealthModeState, now: Int32) throws -> Stories.StealthModeState {
        let accountPeerId = self.accountPeerId
        return try self.value(self.postbox.transaction { AstraLocalStealth.state(over: server, transaction: $0, accountPeerId: accountPeerId, now: now) })
    }

    func testStealthOfLocalPremium() throws {
        AstraGramSettings.update { $0.localPremium = true }
        try self.storeAccount(premium: false)
        let none = Stories.StealthModeState(activeUntilTimestamp: nil, cooldownUntilTimestamp: nil)
        XCTAssertEqual(try self.state(over: none, now: 1000), none)
        XCTAssertFalse(AstraLocalStealth.hidesView(of: self.authorId, accountPeerId: self.accountPeerId, now: 1000))

        let on = AstraLocalStealth.enable(accountPeerId: self.accountPeerId, period: 1500, cooldown: 10800, now: 1000)
        XCTAssertEqual(on, Stories.StealthModeState(activeUntilTimestamp: 2500, cooldownUntilTimestamp: 11800))
        XCTAssertEqual(try self.state(over: none, now: 1100), on, "the server's answer knows nothing of it")
        XCTAssertTrue(AstraLocalStealth.hidesView(of: self.authorId, accountPeerId: self.accountPeerId, now: 1100))
        // Another view of the same author would report the hidden ones too, so none is while their stories last.
        XCTAssertTrue(AstraLocalStealth.hidesView(of: self.authorId, accountPeerId: self.accountPeerId, now: 3000))
        XCTAssertFalse(AstraLocalStealth.hidesView(of: self.accountPeerId, accountPeerId: self.accountPeerId, now: 3000))
        XCTAssertFalse(AstraLocalStealth.hidesView(of: self.authorId, accountPeerId: self.accountPeerId, now: 1100 + 2 * 24 * 60 * 60))
        XCTAssertEqual(try self.state(over: none, now: 11800), none)
    }

    func testRealPremiumHasTheServers() throws {
        AstraGramSettings.update { $0.localPremium = true }
        try self.storeAccount(premium: true)
        let _ = AstraLocalStealth.enable(accountPeerId: self.accountPeerId, period: 1500, cooldown: 10800, now: 1000)
        let server = Stories.StealthModeState(activeUntilTimestamp: 5, cooldownUntilTimestamp: 6)
        XCTAssertEqual(try self.state(over: server, now: 1100), server)
    }
}
