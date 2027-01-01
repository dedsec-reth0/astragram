import Foundation
import XCTest
import Postbox
import SwiftSignalKit
@testable import TelegramCore

/// What Telegram's screens take from the user's own balance: a dice's stake and a paid reaction.
final class AstraOwnBalanceTests: XCTestCase {
    private var postbox: Postbox!
    private var directory: URL!
    private var hadLocalPremium = false
    private let accountPeerId = PeerId(namespace: Namespaces.Peer.CloudUser, id: PeerId.Id._internalFromInt64Value(987654417))

    override func setUpWithError() throws {
        initializeAccountManagement()
        self.hadLocalPremium = AstraGramSettings.current.localPremium
        AstraLocalPremium.registerAccount(self.accountPeerId)
        self.directory = FileManager.default.temporaryDirectory.appendingPathComponent("astraownbalancetests-" + UUID().uuidString)
        let encryption = ValueBoxEncryptionParameters(forceEncryptionIfNoSet: false, key: try XCTUnwrap(.init(data: Data(count: 32))), salt: try XCTUnwrap(.init(data: Data(count: 16))))
        let opened = try self.value(openPostbox(basePath: self.directory.path, seedConfiguration: telegramPostboxSeedConfiguration, encryptionParameters: encryption, timestampForAbsoluteTimeBasedOperations: Int32(Date().timeIntervalSince1970), isMainProcess: true, isTemporary: false, isReadOnly: false, useCopy: false, useCaches: true, removeDatabaseOnError: false)
            |> filter { result in
                if case .upgrading = result { return false }
                return true
            })
        guard case let .postbox(postbox) = opened else {
            throw NSError(domain: "AstraOwnBalanceTests", code: 1)
        }
        self.postbox = postbox
    }

    override func tearDownWithError() throws {
        let hadLocalPremium = self.hadLocalPremium
        AstraGramSettings.update { $0.localPremium = hadLocalPremium }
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

    private let chatId = PeerId(namespace: Namespaces.Peer.CloudUser, id: PeerId.Id._internalFromInt64Value(8))
    private let gram: Int64 = 1_000_000_000

    private func message(namespace: Int32 = Namespaces.Message.Cloud, attributes: [MessageAttribute], media: [Media]) -> StoreMessage {
        return StoreMessage(id: MessageId(peerId: self.chatId, namespace: namespace, id: 1), customStableId: nil, globallyUniqueId: nil, groupingKey: nil, threadId: nil, timestamp: 100, flags: [], tags: [], globalTags: [], localTags: [], forwardInfo: nil, authorId: self.accountPeerId, text: "", attributes: attributes, media: media)
    }

    private func stored(_ message: StoreMessage) throws -> Message {
        return try XCTUnwrap(try self.value(self.postbox.transaction { transaction -> Message? in
            let _ = transaction.addMessages([message], location: .UpperHistoryBlock)
            guard case let .Id(id) = message.id else {
                return nil
            }
            return transaction.getMessage(id)
        }))
    }

    // MARK: The dice

    /// A stake on a dice still on its way cannot be put again, for a day at most.
    func testStakesOnTheWay() {
        var state = AstraDiceStake.State()
        state.waiting = [AstraDiceStake.Waiting(id: 1, stake: 30, date: 1000), AstraDiceStake.Waiting(id: 2, stake: 50, date: 2000)]
        XCTAssertEqual(AstraDiceStake.available(state, balance: 100, now: 2000), 20)
        XCTAssertEqual(AstraDiceStake.available(state, balance: 60, now: 2000), 0)
        XCTAssertEqual(AstraDiceStake.available(state, balance: 100, now: 1000 + 86400), 50)
        XCTAssertEqual(AstraDiceStake.rolled(state, id: 2, stake: 50, value: 1).state.waiting?.map { $0.id }, [1])
    }

    /// An emoji status that has ended is not drawn.
    func testEndedStatus() {
        let status = PeerEmojiStatus(content: .emoji(fileId: 5), expirationDate: 100)
        XCTAssertEqual(AstraLocalPremium.current(status, now: 50), status)
        XCTAssertNil(AstraLocalPremium.current(status, now: 100))
        let endless = PeerEmojiStatus(content: .emoji(fileId: 5), expirationDate: nil)
        XCTAssertEqual(AstraLocalPremium.current(endless, now: Int32.max), endless)
        XCTAssertNil(AstraLocalPremium.current(nil, now: 0))
    }

    func testReturns() {
        func payout(_ value: Int32) -> Int64 {
            return AstraDiceStake.rolled(AstraDiceStake.State(), id: 1, stake: self.gram, value: value).payout
        }
        XCTAssertEqual((1 ... 6).map { payout(Int32($0)) }, [0, 300_000_000, 600_000_000, 1_300_000_000, 1_600_000_000, 2_000_000_000])
        XCTAssertEqual(AstraDiceStake.rolled(AstraDiceStake.State(), id: 1, stake: 1001, value: 4).payout, 1301)
        let most = AstraGramTransfer.maxAmount
        var state = AstraDiceStake.State()
        state.stake = most
        state.sixes = 2
        XCTAssertEqual(AstraDiceStake.rolled(state, id: 1, stake: most, value: 6).payout, most, "no overflow")
    }

    func testThreeSixes() {
        func payouts(_ rolls: [(stake: Int64, value: Int32)]) -> [Int64] {
            var state = AstraDiceStake.State()
            return rolls.enumerated().map { index, roll in
                let result = AstraDiceStake.rolled(state, id: Int64(index), stake: roll.stake, value: roll.value)
                state = result.state
                return result.payout / 1000
            }
        }
        XCTAssertEqual(payouts([(1000, 6), (1000, 6), (1000, 6), (1000, 6)]), [2, 2, 20, 2])
        XCTAssertEqual(payouts([(1000, 6), (1000, 6), (1000, 2), (1000, 6)]), [2, 2, 0, 2])
        XCTAssertEqual(payouts([(1000, 6), (1000, 6), (2000, 6)]), [2, 2, 4], "another stake starts the row again")
    }

    func testStakeIsKeptAndCountedOnce() throws {
        AstraGramTransfer.reset(accountPeerId: self.accountPeerId)
        AstraOwnProfile.update(accountPeerId: self.accountPeerId, { $0.wallet = 10 * self.gram })
        defer {
            AstraOwnProfile.update(accountPeerId: self.accountPeerId, { $0.wallet = nil })
            AstraGramTransfer.reset(accountPeerId: self.accountPeerId)
        }
        try self.storeAccount(premium: true)
        let sent = try self.stored(self.message(namespace: Namespaces.Message.Local, attributes: [AstraDiceStakeMessageAttribute(accountPeerId: self.accountPeerId, stake: self.gram)], media: [TelegramMediaDice(emoji: "🎲")]))
        XCTAssertEqual((AstraGiftMessage.displayed(sent, accountPeerId: self.accountPeerId)?.media.first as? TelegramMediaDice)?.tonAmount, self.gram)
        XCTAssertNil(AstraGiftMessage.displayed(sent, accountPeerId: self.chatId))

        let server = self.message(attributes: [], media: [TelegramMediaDice(emoji: "🎲", value: 4)])
        let first = try self.stored(AstraLocalContent.version(of: server, over: { sent }))
        let _ = AstraLocalContent.version(of: server, over: { sent })
        let _ = AstraLocalContent.version(of: server, over: { first })
        let counted = expectation(description: "counted")
        Queue.mainQueue().async { counted.fulfill() }
        wait(for: [counted], timeout: 5)

        XCTAssertNil((first.media.first as? TelegramMediaDice)?.tonAmount, "the stored dice stays Telegram's")
        let dice = try XCTUnwrap(AstraGiftMessage.displayed(first, accountPeerId: self.accountPeerId)?.media.first as? TelegramMediaDice)
        XCTAssertEqual(dice.tonAmount, self.gram)
        XCTAssertEqual(dice.value, 4)
        XCTAssertEqual(dice.gameOutcome?.tonAmount, 1_300_000_000)
        XCTAssertEqual(AstraOwnProfile.values(accountPeerId: self.accountPeerId).wallet, 10_300_000_000)
        let operations = AstraGramTransfer.operations(accountPeerId: self.accountPeerId)
        XCTAssertEqual(operations.map { $0.kind }, [.topUp, .sent])
        XCTAssertEqual(operations.map { $0.isDice }, [true, true])
        XCTAssertEqual(AstraDiceStake.info(accountPeerId: self.accountPeerId).previousStake, self.gram)
    }

    /// "Send via schedule": the scheduled dice is stored first, then a new message comes, before or after its removal.
    func testStakeComesThroughTheSchedule() throws {
        AstraGramTransfer.reset(accountPeerId: self.accountPeerId)
        AstraOwnProfile.update(accountPeerId: self.accountPeerId, { $0.wallet = 10 * self.gram })
        defer {
            AstraOwnProfile.update(accountPeerId: self.accountPeerId, { $0.wallet = nil })
            AstraGramTransfer.reset(accountPeerId: self.accountPeerId)
        }
        try self.storeAccount(premium: true)
        let rolled = self.message(attributes: [], media: [TelegramMediaDice(emoji: "🎲", value: 6)])
        for removedFirst in [false, true] {
            let scheduled = self.message(namespace: Namespaces.Message.ScheduledCloud, attributes: [AstraDiceStakeMessageAttribute(accountPeerId: self.accountPeerId, stake: self.gram)], media: [TelegramMediaDice(emoji: "🎲", value: 2)])
            let stored = try self.stored(AstraLocalContent.version(of: scheduled, over: { nil }))
            XCTAssertNil(AstraGiftMessage.displayed(stored, accountPeerId: self.accountPeerId))
            let payouts = try self.value(self.postbox.transaction { transaction -> [Int64?] in
                func payout() -> Int64? {
                    let sent = AstraLocalContent.sentFromSchedule(transaction: transaction, messages: [rolled])[0]
                    return (sent.attributes.first(where: { $0 is AstraDiceStakeMessageAttribute }) as? AstraDiceStakeMessageAttribute)?.payout
                }
                if removedFirst {
                    AstraLocalContent.noteScheduledRemoval(transaction: transaction, ids: [stored.id])
                    transaction.deleteMessages([stored.id], forEachMedia: nil)
                }
                let first = payout()
                // The next dice has no stake of its own.
                let second = payout()
                transaction.deleteMessages([stored.id], forEachMedia: nil)
                return [first, second]
            })
            XCTAssertEqual(payouts, [2_000_000_000, nil], "removed first: \(removedFirst)")
        }
    }

    func testDiceWithoutAStakeIsTelegrams() throws {
        let plain = try self.stored(self.message(attributes: [], media: [TelegramMediaDice(emoji: "🎲", value: 4)]))
        XCTAssertNil(AstraGiftMessage.displayed(plain, accountPeerId: self.accountPeerId))
    }

    // MARK: The paid reaction

    private func addStars(_ count: Int32, privacy: TelegramPaidReactionPrivacy? = nil) throws {
        let accountPeerId = self.accountPeerId
        let id = MessageId(peerId: self.chatId, namespace: Namespaces.Message.Cloud, id: 1)
        let _ = try self.value(self.postbox.transaction { AstraOwnStarsReaction.add(count, privacy: privacy, messageId: id, accountPeerId: accountPeerId, transaction: $0) })
    }

    private func stars() throws -> (all: Int32, mine: Int32)? {
        let id = MessageId(peerId: self.chatId, namespace: Namespaces.Message.Cloud, id: 1)
        let message = try XCTUnwrap(try self.value(self.postbox.transaction { $0.getMessage(id) }))
        guard let merged = mergedMessageReactions(attributes: message.attributes, isTags: false), let reaction = merged.reactions.first(where: { $0.value == .stars }) else {
            return nil
        }
        return (reaction.count, merged.topPeers.first(where: { $0.isMy })?.count ?? 0)
    }

    private func serverReactions(stars: Int32) -> ReactionsMessageAttribute {
        return ReactionsMessageAttribute(canViewList: false, isTags: false, reactions: [MessageReaction(value: .stars, count: stars, chosenOrder: nil)], recentPeers: [], topPeers: [])
    }

    func testOwnStarsStayOverTheServersCopies() throws {
        try self.storeAccount(premium: true)
        let _ = try self.stored(self.message(attributes: [self.serverReactions(stars: 7)], media: []))
        try self.addStars(5)
        try self.addStars(3)
        XCTAssertEqual(try self.stars()?.all, 15)
        XCTAssertEqual(try self.stars()?.mine, 8)

        let update = self.message(attributes: [self.serverReactions(stars: 9)], media: [])
        let _ = try self.value(self.postbox.transaction { transaction in
            transaction.updateMessage(MessageId(peerId: update.id.peerId, namespace: Namespaces.Message.Cloud, id: 1), update: { _ in .update(update) })
        })
        XCTAssertEqual(try self.stars()?.all, 17)

        // Taken back, they do not return with the stored message's attributes.
        try self.addStars(-8)
        XCTAssertEqual(try self.stars()?.all, 9)
        XCTAssertEqual(try self.stars()?.mine, 0)
    }

    func testStarsHistoryOfReactions() {
        AstraStarsHistory.reset(accountPeerId: self.accountPeerId)
        defer {
            AstraStarsHistory.reset(accountPeerId: self.accountPeerId)
        }
        for amount in [5, 3] {
            AstraStarsHistory.note(AstraStarsOperation(kind: .reduced, amount: Int64(amount), date: 1, isReaction: true), accountPeerId: self.accountPeerId)
        }
        AstraStarsHistory.note(AstraStarsOperation(kind: .bought, amount: 50, date: 2), accountPeerId: self.accountPeerId)
        AstraStarsHistory.removeReaction(amount: 4, accountPeerId: self.accountPeerId)
        XCTAssertEqual(AstraStarsHistory.operations(accountPeerId: self.accountPeerId).map { $0.amount }, [50, 4])
    }

    // MARK: Limits and links

    func testServerLimits() {
        let ordinary = EngineConfiguration.UserLimits.defaultValue
        XCTAssertEqual(ordinary.withServerLimits(of: ordinary), ordinary)
    }

    func testProfileLink() throws {
        try self.storeAccount(premium: false, username: "ivan")
        let accountPeerId = self.accountPeerId
        let peer = try XCTUnwrap(try self.value(self.postbox.transaction { $0.getPeer(accountPeerId) }))
        XCTAssertEqual(AstraOwnProfile.profileLink(EnginePeer(peer)), "https://t.me/ivan")
        try self.storeAccount(premium: false, username: nil)
        let nameless = try XCTUnwrap(try self.value(self.postbox.transaction { $0.getPeer(accountPeerId) }))
        XCTAssertNil(AstraOwnProfile.profileLink(EnginePeer(nameless)))
    }
}
