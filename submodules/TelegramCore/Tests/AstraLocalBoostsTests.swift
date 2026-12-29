import Foundation
import XCTest
import Postbox
import SwiftSignalKit
@testable import TelegramCore

/// The boosts Premium gives, with Local Premium: on this device without real Premium, the server's alone with it.
final class AstraLocalBoostsTests: XCTestCase {
    private var postbox: Postbox!
    private var directory: URL!
    private var hadLocalPremium = false
    private let accountPeerId = PeerId(namespace: Namespaces.Peer.CloudUser, id: PeerId.Id._internalFromInt64Value(987654415))

    override func setUpWithError() throws {
        initializeAccountManagement()
        self.hadLocalPremium = AstraGramSettings.current.localPremium
        AstraLocalPremium.registerAccount(self.accountPeerId)
        self.directory = FileManager.default.temporaryDirectory.appendingPathComponent("astra-boosts-tests-" + UUID().uuidString)
        let encryption = ValueBoxEncryptionParameters(forceEncryptionIfNoSet: false, key: try XCTUnwrap(.init(data: Data(count: 32))), salt: try XCTUnwrap(.init(data: Data(count: 16))))
        let opened = try self.value(openPostbox(basePath: self.directory.path, seedConfiguration: telegramPostboxSeedConfiguration, encryptionParameters: encryption, timestampForAbsoluteTimeBasedOperations: Int32(Date().timeIntervalSince1970), isMainProcess: true, isTemporary: false, isReadOnly: false, useCopy: false, useCaches: true, removeDatabaseOnError: false)
            |> filter { result in
                if case .upgrading = result { return false }
                return true
            })
        guard case let .postbox(postbox) = opened else {
            throw NSError(domain: "AstraLocalBoostsTests", code: 1)
        }
        self.postbox = postbox
    }

    override func tearDownWithError() throws {
        let hadLocalPremium = self.hadLocalPremium
        AstraGramSettings.update { $0.localPremium = hadLocalPremium }
        AstraLocalBoosts.forget(accountPeerId: self.accountPeerId)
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

    private let channelId = PeerId(namespace: Namespaces.Peer.CloudChannel, id: PeerId.Id._internalFromInt64Value(5))

    private func status(over server: MyBoostStatus?, now: Int32) throws -> MyBoostStatus? {
        let accountPeerId = self.accountPeerId
        return try self.value(self.postbox.transaction { AstraLocalBoosts.status(over: server, transaction: $0, accountPeerId: accountPeerId, now: now) })
    }

    func testBoostsOfLocalPremium() throws {
        AstraGramSettings.update { $0.localPremium = true }
        try self.storeAccount(premium: false)
        XCTAssertEqual(try self.status(over: nil, now: 1000)?.boosts.count, 4)
        AstraLocalBoosts.assign([], to: self.channelId, accountPeerId: self.accountPeerId, now: 1000)
        AstraLocalBoosts.assign([AstraLocalBoosts.firstSlot + 2, 3], to: self.channelId, accountPeerId: self.accountPeerId, now: 1000)
        XCTAssertEqual(AstraLocalBoosts.count(peerId: self.channelId, accountPeerId: self.accountPeerId), 2, "a slot of the server is not kept here")
        XCTAssertEqual(try self.status(over: nil, now: 1100)?.boosts.map { $0.cooldownUntil != nil }, [true, false, true, false])
        XCTAssertEqual(try self.status(over: nil, now: 1000 + 86400)?.boosts.filter { $0.cooldownUntil != nil }.count, 0)
    }

    func testRealPremiumHasItsOwn() throws {
        AstraGramSettings.update { $0.localPremium = true }
        try self.storeAccount(premium: true)
        AstraLocalBoosts.assign([], to: self.channelId, accountPeerId: self.accountPeerId, now: 1000)
        let own = MyBoostStatus(boosts: [MyBoostStatus.Boost(slot: 1, peer: nil, date: 1, expires: 2, cooldownUntil: nil)])
        XCTAssertEqual(try self.status(over: own, now: 1000), own)
        XCTAssertNil(try self.status(over: nil, now: 1000))
    }

    func testLevels() {
        let empty = ChannelBoostStatus(level: 0, boosts: 0, giftBoosts: nil, currentLevelBoosts: 0, nextLevelBoosts: 1, premiumAudience: nil, url: "", prepaidGiveaways: [], boostedByMe: false)
        XCTAssertEqual(AstraLocalBoosts.adding(0, to: empty), empty)
        let boosted = AstraLocalBoosts.adding(1, to: empty)
        XCTAssertEqual([boosted.level, boosted.boosts, boosted.currentLevelBoosts, boosted.nextLevelBoosts ?? 0], [1, 1, 1, 2])
        XCTAssertTrue(boosted.boostedByMe)
        let high = ChannelBoostStatus(level: 5, boosts: 100, giftBoosts: nil, currentLevelBoosts: 90, nextLevelBoosts: 150, premiumAudience: nil, url: "", prepaidGiveaways: [], boostedByMe: false)
        XCTAssertEqual(AstraLocalBoosts.adding(4, to: high).level, 5)
    }
}
