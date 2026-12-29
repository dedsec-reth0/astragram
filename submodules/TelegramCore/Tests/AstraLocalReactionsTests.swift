import Foundation
import XCTest
import Postbox
import SwiftSignalKit
@testable import TelegramCore

/// Premium reactions and Saved Messages tags with Local Premium: kept on the device without real Premium, left to
/// Telegram with it.
final class AstraLocalReactionsTests: XCTestCase {
    private var postbox: Postbox!
    private var directory: URL!
    private var hadLocalPremium = false
    private let accountPeerId = PeerId(namespace: Namespaces.Peer.CloudUser, id: PeerId.Id._internalFromInt64Value(987654413))

    override func setUpWithError() throws {
        initializeAccountManagement()
        self.hadLocalPremium = AstraGramSettings.current.localPremium
        AstraLocalPremium.registerAccount(self.accountPeerId)
        self.directory = FileManager.default.temporaryDirectory.appendingPathComponent("astra-reactions-tests-" + UUID().uuidString)
        let encryption = ValueBoxEncryptionParameters(forceEncryptionIfNoSet: false, key: try XCTUnwrap(.init(data: Data(count: 32))), salt: try XCTUnwrap(.init(data: Data(count: 16))))
        let opened = try self.value(openPostbox(basePath: self.directory.path, seedConfiguration: telegramPostboxSeedConfiguration, encryptionParameters: encryption, timestampForAbsoluteTimeBasedOperations: Int32(Date().timeIntervalSince1970), isMainProcess: true, isTemporary: false, isReadOnly: false, useCopy: false, useCaches: true, removeDatabaseOnError: false)
            |> filter { result in
                if case .upgrading = result { return false }
                return true
            })
        guard case let .postbox(postbox) = opened else {
            throw NSError(domain: "AstraLocalReactionsTests", code: 1)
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

    private func noteOnServer(premium: Bool) {
        AstraLocalPremium.noteServerPremium(.user(TelegramUser(id: self.accountPeerId, accessHash: nil, firstName: "Ivan", lastName: nil, username: nil, phone: nil, photo: [], botInfo: nil, restrictionInfo: nil, flags: premium ? [.isPremium] : [], emojiStatus: nil, usernames: [], storiesHidden: nil, nameColor: nil, backgroundEmojiId: nil, profileColor: nil, profileBackgroundEmojiId: nil, subscriberCount: nil, verificationIconFileId: nil)))
    }

    private var messageId: MessageId {
        return MessageId(peerId: self.accountPeerId, namespace: Namespaces.Message.Cloud, id: 10)
    }

    private func store(text: String, attributes: [MessageAttribute]) throws {
        let message = StoreMessage(id: self.messageId, customStableId: nil, globallyUniqueId: nil, groupingKey: nil, threadId: nil, timestamp: 1000, flags: [], tags: [], globalTags: [], localTags: [], forwardInfo: nil, authorId: self.accountPeerId, text: text, attributes: attributes, media: [])
        let _ = try self.value(self.postbox.transaction { transaction in
            let _ = transaction.addMessages([message], location: .Random)
        })
    }

    private func pending(_ reactions: [MessageReaction.Reaction], isTags: Bool, isLocal: Bool = false) -> PendingReactionsMessageAttribute {
        return PendingReactionsMessageAttribute(accountPeerId: self.accountPeerId, reactions: reactions.map { PendingReactionsMessageAttribute.PendingReaction(value: $0, sendAsPeerId: nil) }, isLarge: false, storeAsRecentlyUsed: false, isTags: isTags, isLocal: isLocal)
    }

    private func markKept(_ reactions: [MessageReaction.Reaction]) throws -> Bool {
        let accountPeerId = self.accountPeerId
        let messageId = self.messageId
        return try self.value(self.postbox.transaction { AstraLocalReactions.markKept(transaction: $0, accountPeerId: accountPeerId, messageId: messageId, reactions: reactions) })
    }

    private func message() throws -> Message {
        let messageId = self.messageId
        return try XCTUnwrap(try self.value(self.postbox.transaction { transaction -> Message? in transaction.getMessage(messageId) }))
    }

    func testWhatTakesPremium() {
        XCTAssertFalse(AstraLocalReactions.needPremium([], isTags: true))
        XCTAssertFalse(AstraLocalReactions.needPremium([.builtin("a")], isTags: false))
        XCTAssertTrue(AstraLocalReactions.needPremium([.builtin("a")], isTags: true))
        XCTAssertTrue(AstraLocalReactions.needPremium([.custom(1)], isTags: false))
        XCTAssertTrue(AstraLocalReactions.needPremium([.builtin("a"), .builtin("b")], isTags: false))
        XCTAssertEqual(AstraLocalReactions.accepted([.builtin("a"), .builtin("b"), .custom(1)], isTags: false), .builtin("b"))
        XCTAssertNil(AstraLocalReactions.accepted([.custom(1)], isTags: false))
        XCTAssertNil(AstraLocalReactions.accepted([.builtin("a")], isTags: true))
    }

    /// A tag the server refused stays, also after the server sends the message again, and is found by the tag's filter.
    func testTagOutlivesServerCopy() throws {
        AstraGramSettings.update { $0.localPremium = true }
        self.noteOnServer(premium: false)
        try self.storeAccount(premium: false)
        try self.store(text: "note", attributes: [self.pending([.custom(5)], isTags: true)])
        XCTAssertTrue(try self.markKept([.custom(5)]))
        try self.store(text: "note, edited", attributes: [])
        let message = try self.message()
        XCTAssertEqual(message.text, "note, edited")
        XCTAssertEqual(message.effectiveReactions(isTags: true)?.map(\.value), [.custom(5)])
        XCTAssertEqual(message.customTags, [ReactionsMessageAttribute.messageTag(reaction: .custom(5))])

        // Local Premium off: the message is as the server has it.
        AstraGramSettings.update { $0.localPremium = false }
        XCTAssertNil(mergedMessageReactions(attributes: message.attributes, isTags: true))
        try self.store(text: "note", attributes: [])
        XCTAssertEqual(try self.message().customTags, [])
    }

    /// Another person's reaction arrives over the kept one: both are there.
    func testKeptReactionOverServerOnes() throws {
        AstraGramSettings.update { $0.localPremium = true }
        self.noteOnServer(premium: false)
        try self.storeAccount(premium: false)
        try self.store(text: "hi", attributes: [self.pending([.custom(5)], isTags: false)])
        XCTAssertTrue(try self.markKept([.custom(5)]))
        try self.store(text: "hi", attributes: [ReactionsMessageAttribute(canViewList: false, isTags: false, reactions: [MessageReaction(value: .builtin("a"), count: 1, chosenOrder: nil)], recentPeers: [], topPeers: [])])
        XCTAssertEqual(try self.message().effectiveReactions(isTags: false)?.map(\.value), [.builtin("a"), .custom(5)])
    }

    /// Real Premium: nothing is kept here, and what was kept before is not shown.
    func testRealPremiumIsTelegrams() throws {
        AstraGramSettings.update { $0.localPremium = true }
        self.noteOnServer(premium: true)
        defer { self.noteOnServer(premium: false) }
        try self.storeAccount(premium: true)
        try self.store(text: "note", attributes: [self.pending([.custom(5)], isTags: true)])
        XCTAssertFalse(try self.markKept([.custom(5)]))
        XCTAssertFalse(AstraLocalReactions.isShown(self.pending([.custom(5)], isTags: true, isLocal: true)))
        XCTAssertTrue(AstraLocalReactions.isShown(self.pending([.custom(5)], isTags: true)))
        let accountPeerId = self.accountPeerId
        let tags = try self.value(self.postbox.transaction { transaction -> [SavedMessageTags.Tag] in
            _internal_setSavedMessageTags(transaction: transaction, savedMessageTags: SavedMessageTags(hash: 0, tags: [SavedMessageTags.Tag(reaction: .custom(5), title: "mine", count: 1)]))
            return AstraLocalReactions.mergedTags(transaction: transaction, accountPeerId: accountPeerId, server: [])
        })
        XCTAssertEqual(tags, [])
    }

    /// An ordinary reaction the server refused is taken away, as in Telegram.
    func testOrdinaryReactionIsNotKept() throws {
        AstraGramSettings.update { $0.localPremium = true }
        self.noteOnServer(premium: false)
        try self.storeAccount(premium: false)
        try self.store(text: "hi", attributes: [self.pending([.builtin("a")], isTags: false)])
        XCTAssertFalse(try self.markKept([.builtin("a")]))
    }
}
