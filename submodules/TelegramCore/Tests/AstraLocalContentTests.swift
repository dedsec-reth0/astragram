import Foundation
import XCTest
import Postbox
import SwiftSignalKit
@testable import TelegramCore

/// Premium emoji and checklists sent with Local Premium: the server gets the form it takes, the device keeps the original.
/// With real Premium they are Telegram's.
final class AstraLocalContentTests: XCTestCase {
    private var postbox: Postbox!
    private var directory: URL!
    private var hadLocalPremium = false
    private let accountPeerId = PeerId(namespace: Namespaces.Peer.CloudUser, id: PeerId.Id._internalFromInt64Value(987654414))

    override func setUpWithError() throws {
        initializeAccountManagement()
        self.hadLocalPremium = AstraGramSettings.current.localPremium
        AstraLocalPremium.registerAccount(self.accountPeerId)
        self.directory = FileManager.default.temporaryDirectory.appendingPathComponent("astra-content-tests-" + UUID().uuidString)
        let encryption = ValueBoxEncryptionParameters(forceEncryptionIfNoSet: false, key: try XCTUnwrap(.init(data: Data(count: 32))), salt: try XCTUnwrap(.init(data: Data(count: 16))))
        let opened = try self.value(openPostbox(basePath: self.directory.path, seedConfiguration: telegramPostboxSeedConfiguration, encryptionParameters: encryption, timestampForAbsoluteTimeBasedOperations: Int32(Date().timeIntervalSince1970), isMainProcess: true, isTemporary: false, isReadOnly: false, useCopy: false, useCaches: true, removeDatabaseOnError: false)
            |> filter { result in
                if case .upgrading = result { return false }
                return true
            })
        guard case let .postbox(postbox) = opened else {
            throw NSError(domain: "AstraLocalContentTests", code: 1)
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

    private func message() throws -> Message {
        let messageId = self.messageId
        return try XCTUnwrap(try self.value(self.postbox.transaction { transaction -> Message? in transaction.getMessage(messageId) }))
    }

    private let emoji = MessageTextEntity(range: 3 ..< 5, type: .CustomEmoji(stickerPack: nil, fileId: 7))
    private let todo = TelegramMediaTodo(flags: [], text: "Shop", textEntities: [], items: [TelegramMediaTodo.Item(text: "milk", entities: [], id: 1), TelegramMediaTodo.Item(text: "bread", entities: [], id: 2)])

    private func outgoing(text: String, attributes: [MessageAttribute], media: [Media]) -> StoreMessage {
        return StoreMessage(id: self.messageId, customStableId: nil, globallyUniqueId: nil, groupingKey: nil, threadId: nil, timestamp: 1000, flags: [], tags: [], globalTags: [], localTags: [], forwardInfo: nil, authorId: self.accountPeerId, text: text, attributes: attributes, media: media)
    }

    private func send(_ message: StoreMessage) throws -> StoreMessage {
        let accountPeerId = self.accountPeerId
        return try self.value(self.postbox.transaction { transaction -> StoreMessage in
            let prepared = AstraLocalContent.prepared(transaction: transaction, accountPeerId: accountPeerId, messages: [message])
            let _ = transaction.addMessages(prepared, location: .Random)
            return prepared[0]
        })
    }

    private func setUp(realPremium: Bool) throws {
        AstraGramSettings.update { $0.localPremium = true }
        self.noteOnServer(premium: realPremium)
        try self.storeAccount(premium: realPremium)
    }

    func testEmojiOutlivesServerCopy() throws {
        try self.setUp(realPremium: false)
        let _ = try self.send(self.outgoing(text: "hi 😀", attributes: [TextEntitiesMessageAttribute(entities: [self.emoji])], media: []))
        try self.store(text: "hi 😀", attributes: [TextEntitiesMessageAttribute(entities: [MessageTextEntity(range: 0 ..< 2, type: .Bold)])])
        XCTAssertEqual(try self.message().textEntitiesAttribute?.entities, [MessageTextEntity(range: 0 ..< 2, type: .Bold), self.emoji])

        // The text was changed on another device: the emoji's place in it is not known.
        try self.store(text: "hello", attributes: [])
        XCTAssertNil(try self.message().textEntitiesAttribute)
    }

    func testChecklist() throws {
        try self.setUp(realPremium: false)
        let sent = try self.send(self.outgoing(text: "", attributes: [], media: [self.todo]))
        XCTAssertEqual(AstraLocalContent.listText(attributes: sent.attributes), "Shop\n• milk\n• bread")
        try self.store(text: "Shop\n• milk\n• bread", attributes: [])
        XCTAssertEqual(try self.message().text, "")
        XCTAssertEqual(try self.message().media.first as? TelegramMediaTodo, self.todo)

        // Checked off, and still so after another copy from the server.
        let messageId = self.messageId
        let accountPeerId = self.accountPeerId
        let completion = TelegramMediaTodo.Completion(id: 1, date: 5, completedBy: accountPeerId)
        XCTAssertTrue(try self.value(self.postbox.transaction { transaction in
            AstraLocalContent.updateTodo(transaction: transaction, messageId: messageId, { $0.withUpdated(completions: [completion]) })
        }))
        try self.store(text: "Shop\n• milk\n• bread", attributes: [])
        XCTAssertEqual((try self.message().media.first as? TelegramMediaTodo)?.completions, [completion])

        // The editor returns the items alone: what is left of them stays checked off.
        let edited = TelegramMediaTodo(flags: [], text: "Shop 2", textEntities: [], items: [self.todo.items[0], TelegramMediaTodo.Item(text: "eggs", entities: [], id: 3)])
        XCTAssertTrue(try self.value(self.postbox.transaction { transaction in
            AstraLocalContent.beginEdit(transaction: transaction, accountPeerId: accountPeerId, messageId: messageId, text: "", media: .update(.standalone(media: edited)), entities: nil) != nil
        }))
        try self.store(text: "Shop 2\n• milk\n• eggs", attributes: [])
        let _ = try self.value(self.postbox.transaction { AstraLocalContent.endEdit(transaction: $0, messageId: messageId, unchanged: false) })
        XCTAssertEqual(try self.message().media.first as? TelegramMediaTodo, edited.withUpdated(completions: [completion]))
    }

    /// An edit's answer brings the new text while the message still has the old content.
    func testEdit() throws {
        try self.setUp(realPremium: false)
        let _ = try self.send(self.outgoing(text: "hi 😀", attributes: [TextEntitiesMessageAttribute(entities: [self.emoji])], media: []))
        let messageId = self.messageId
        let accountPeerId = self.accountPeerId
        let moved = MessageTextEntity(range: 4 ..< 6, type: .CustomEmoji(stickerPack: nil, fileId: 7))
        let edit = try self.value(self.postbox.transaction { transaction in
            AstraLocalContent.beginEdit(transaction: transaction, accountPeerId: accountPeerId, messageId: messageId, text: "hey 😀", media: .keep, entities: TextEntitiesMessageAttribute(entities: [moved]))
        })
        XCTAssertEqual(edit?.text, "hey 😀")
        try self.store(text: "hey 😀", attributes: [])
        let _ = try self.value(self.postbox.transaction { AstraLocalContent.endEdit(transaction: $0, messageId: messageId, unchanged: false) })
        XCTAssertEqual(try self.message().textEntitiesAttribute?.entities, [moved])

        // The custom emoji is replaced by the ordinary one: the text is the same, so nothing changed for the server.
        let _ = try self.value(self.postbox.transaction { transaction in
            let _ = AstraLocalContent.beginEdit(transaction: transaction, accountPeerId: accountPeerId, messageId: messageId, text: "hey 😀", media: .keep, entities: nil)
            AstraLocalContent.endEdit(transaction: transaction, messageId: messageId, unchanged: true)
        })
        try self.store(text: "hey 😀", attributes: [])
        XCTAssertEqual(try self.message().textEntitiesAttribute?.entities ?? [], [])
    }

    /// The server sends a scheduled message as a new one, and tells of the scheduled one's removal before or after it.
    func testScheduledMessageKeepsContent() throws {
        try self.setUp(realPremium: false)
        let scheduledId = MessageId(peerId: self.accountPeerId, namespace: Namespaces.Message.ScheduledCloud, id: 3)
        let accountPeerId = self.accountPeerId
        for removedFirst in [false, true] {
            let _ = try self.value(self.postbox.transaction { transaction in
                let scheduled = StoreMessage(id: scheduledId, customStableId: nil, globallyUniqueId: nil, groupingKey: nil, threadId: nil, timestamp: 1000, flags: [], tags: [], globalTags: [], localTags: [], forwardInfo: nil, authorId: accountPeerId, text: "hi 😀", attributes: [TextEntitiesMessageAttribute(entities: [self.emoji])], media: [])
                let _ = transaction.addMessages(AstraLocalContent.prepared(transaction: transaction, accountPeerId: accountPeerId, messages: [scheduled]), location: .Random)
                if removedFirst {
                    AstraLocalContent.noteScheduledRemoval(transaction: transaction, ids: [scheduledId])
                    transaction.deleteMessages([scheduledId], forEachMedia: nil)
                }
                let sent = AstraLocalContent.sentFromSchedule(transaction: transaction, messages: [self.outgoing(text: "hi 😀", attributes: [], media: []), self.outgoing(text: "other", attributes: [], media: [])])
                XCTAssertEqual((sent[0].attributes.first(where: { $0 is TextEntitiesMessageAttribute }) as? TextEntitiesMessageAttribute)?.entities, [self.emoji])
                XCTAssertTrue(sent[1].attributes.isEmpty)
                transaction.deleteMessages([scheduledId], forEachMedia: nil)
                // Used once.
                XCTAssertTrue(AstraLocalContent.sentFromSchedule(transaction: transaction, messages: [self.outgoing(text: "hi 😀", attributes: [], media: [])])[0].attributes.isEmpty)
            })
        }
    }

    func testRealPremiumIsTelegrams() throws {
        try self.setUp(realPremium: true)
        defer { self.noteOnServer(premium: false) }
        let sent = try self.send(self.outgoing(text: "", attributes: [], media: [self.todo]))
        XCTAssertFalse(sent.attributes.contains(where: { $0 is AstraLocalContentMessageAttribute }))
        XCTAssertNil(AstraLocalContent.listText(attributes: sent.attributes))
        let messageId = self.messageId
        let accountPeerId = self.accountPeerId
        XCTAssertFalse(try self.value(self.postbox.transaction { transaction -> Bool in
            let edit = AstraLocalContent.beginEdit(transaction: transaction, accountPeerId: accountPeerId, messageId: messageId, text: "hi 😀", media: .keep, entities: TextEntitiesMessageAttribute(entities: [self.emoji]))
            return edit != nil || AstraLocalContent.updateTodo(transaction: transaction, messageId: messageId, { $0 })
        }))
    }
}
