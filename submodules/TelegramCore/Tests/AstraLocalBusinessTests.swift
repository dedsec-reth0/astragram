import Foundation
import XCTest
import Postbox
import SwiftSignalKit
@testable import TelegramCore

/// "Telegram Business" with Local Premium: kept on the device without real Premium, left to Telegram with it.
final class AstraLocalBusinessTests: XCTestCase {
    private var postbox: Postbox!
    private var directory: URL!
    private var hadLocalPremium = false
    private let accountPeerId = PeerId(namespace: Namespaces.Peer.CloudUser, id: PeerId.Id._internalFromInt64Value(987654412))

    override func setUpWithError() throws {
        initializeAccountManagement()
        self.hadLocalPremium = AstraGramSettings.current.localPremium
        AstraLocalPremium.registerAccount(self.accountPeerId)
        AstraLocalBusiness.forget(accountPeerId: self.accountPeerId)
        self.directory = FileManager.default.temporaryDirectory.appendingPathComponent("astra-business-tests-" + UUID().uuidString)
        let encryption = ValueBoxEncryptionParameters(forceEncryptionIfNoSet: false, key: try XCTUnwrap(.init(data: Data(count: 32))), salt: try XCTUnwrap(.init(data: Data(count: 16))))
        let opened = try self.value(openPostbox(basePath: self.directory.path, seedConfiguration: telegramPostboxSeedConfiguration, encryptionParameters: encryption, timestampForAbsoluteTimeBasedOperations: Int32(Date().timeIntervalSince1970), isMainProcess: true, isTemporary: false, isReadOnly: false, useCopy: false, useCaches: true, removeDatabaseOnError: false)
            |> filter { result in
                if case .upgrading = result { return false }
                return true
            })
        guard case let .postbox(postbox) = opened else {
            throw NSError(domain: "AstraLocalBusinessTests", code: 1)
        }
        self.postbox = postbox
    }

    override func tearDownWithError() throws {
        let hadLocalPremium = self.hadLocalPremium
        AstraGramSettings.update { $0.localPremium = hadLocalPremium }
        AstraLocalBusiness.forget(accountPeerId: self.accountPeerId)
        AstraLocalAutoReplies.forget(accountPeerId: self.accountPeerId)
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

    private func isLocal() throws -> Bool {
        let accountPeerId = self.accountPeerId
        return try self.value(self.postbox.transaction { AstraLocalBusiness.isLocal(transaction: $0, accountPeerId: accountPeerId) })
    }

    private func quickReply(_ text: String, shortcut: String, threadId: Int64? = nil) -> StoreMessage {
        return StoreMessage(peerId: self.accountPeerId, namespace: Namespaces.Message.QuickReplyLocal, customStableId: nil, globallyUniqueId: Int64.random(in: 1 ... Int64.max), groupingKey: nil, threadId: threadId, timestamp: 0, flags: [.Unsent], tags: [], globalTags: [], localTags: [], forwardInfo: nil, authorId: self.accountPeerId, text: text, attributes: [OutgoingQuickReplyMessageAttribute(shortcut: shortcut)], media: [])
    }

    private func settle(_ messages: [StoreMessage]) throws -> [StoreMessage] {
        let accountPeerId = self.accountPeerId
        return try self.value(self.postbox.transaction { transaction -> [StoreMessage] in
            let settled = AstraLocalQuickReplies.settled(transaction: transaction, accountPeerId: accountPeerId, messages: messages)
            let _ = transaction.addMessages(settled, location: .Random)
            return settled
        })
    }

    func testOnlyWithoutRealPremium() throws {
        AstraGramSettings.update { $0.localPremium = true }
        XCTAssertFalse(try self.isLocal(), "an account that is not loaded is the server's")
        try self.storeAccount(premium: false)
        XCTAssertTrue(try self.isLocal())
        try self.storeAccount(premium: true)
        XCTAssertFalse(try self.isLocal())
        try self.storeAccount(premium: false)
        AstraGramSettings.update { $0.localPremium = false }
        XCTAssertFalse(try self.isLocal())
    }

    func testSettingsAreKept() {
        let id = self.accountPeerId
        let server = TelegramBusinessLocation(address: "Server", coordinates: nil)
        XCTAssertEqual(AstraLocalBusiness.shown(over: server, field: .location, accountPeerId: id), server)

        let location = TelegramBusinessLocation(address: "Paris", coordinates: TelegramBusinessLocation.Coordinates(latitude: 48.8, longitude: 2.3))
        AstraLocalBusiness.keep(location, field: .location, accountPeerId: id)
        XCTAssertEqual(AstraLocalBusiness.shown(over: server, field: .location, accountPeerId: id), location)

        let hours = TelegramBusinessHours(timezoneId: "Europe/Paris", weeklyTimeIntervals: [TelegramBusinessHours.WorkingTimeInterval(startMinute: 540, endMinute: 1080)])
        AstraLocalBusiness.keep(hours, field: .hours, accountPeerId: id)
        XCTAssertEqual(AstraLocalBusiness.shown(over: nil, field: .hours, accountPeerId: id), hours)

        let intro = TelegramBusinessIntro(title: "Hi", text: "Write to me", stickerFile: nil)
        AstraLocalBusiness.keep(intro, field: .intro, accountPeerId: id)
        XCTAssertEqual(AstraLocalBusiness.shown(over: nil, field: .intro, accountPeerId: id), intro)

        AstraLocalBusiness.keep(nil as TelegramBusinessLocation?, field: .location, accountPeerId: id)
        XCTAssertNil(AstraLocalBusiness.shown(over: server, field: .location, accountPeerId: id))
    }

    func testLinkOpensTheChatWithTheText() throws {
        let url = try XCTUnwrap(AstraLocalBusiness.link(username: "ivan", message: "Привет, 1+1 & 2?", id: "abc"))
        let components = try XCTUnwrap(URLComponents(string: url))
        XCTAssertEqual(components.host, "t.me")
        XCTAssertEqual(components.path, "/ivan")
        XCTAssertEqual(components.queryItems?.first(where: { $0.name == "text" })?.value, "Привет, 1+1 & 2?")
        XCTAssertFalse(url.contains("+"))
        XCTAssertEqual(AstraLocalBusiness.linkId(url), "abc")
        XCTAssertNil(AstraLocalBusiness.linkId("https://t.me/m/AbCdEf"))
        XCTAssertNil(AstraLocalBusiness.link(username: nil, message: "", id: "abc"))
    }

    func testLinksAreEditedAndSurviveTheServersList() throws {
        AstraGramSettings.update { $0.localPremium = true }
        try self.storeAccount(premium: false)
        let id = self.accountPeerId
        let links = try self.value(self.postbox.transaction { transaction -> [TelegramBusinessChatLinks.Link] in
            guard case let .success(first)? = AstraLocalBusiness.updateLink(transaction: transaction, accountPeerId: id, url: nil, message: "", entities: [], title: nil), case .success? = AstraLocalBusiness.updateLink(transaction: transaction, accountPeerId: id, url: nil, message: "", entities: [], title: nil) else {
                return []
            }
            // The chat that edits a link goes on using the url it was opened with.
            let _ = AstraLocalBusiness.updateLink(transaction: transaction, accountPeerId: id, url: first.url, message: "One", entities: [], title: nil)
            let _ = AstraLocalBusiness.updateLink(transaction: transaction, accountPeerId: id, url: first.url, message: "Two", entities: [], title: "Title")
            return transaction.getPreferencesEntry(key: PreferencesKeys.businessLinks())?.get(TelegramBusinessChatLinks.self)?.links ?? []
        })
        XCTAssertEqual(links.map(\.message), ["Two", ""])
        XCTAssertEqual(links.first?.title, "Title")

        let server = TelegramBusinessChatLinks.Link(url: "https://t.me/m/AbCdEf", message: "S", entities: [], title: nil, viewCount: 3)
        XCTAssertEqual(AstraLocalBusiness.mergedLinks(server: [server], current: [server] + links).map(\.message), ["S", "Two", ""])
    }

    func testQuickRepliesAreSaved() throws {
        AstraGramSettings.update { $0.localPremium = true }
        try self.storeAccount(premium: false)
        let first = try self.settle([self.quickReply("Hello", shortcut: "hello")])
        let shortcutId = try XCTUnwrap(first.first?.threadId)
        XCTAssertTrue(AstraLocalQuickReplies.isLocal(Int32(clamping: shortcutId)))
        XCTAssertEqual(first.first?.flags, [])
        XCTAssertEqual(try self.settle([self.quickReply("How are you?", shortcut: "hello", threadId: shortcutId)]).first?.threadId, shortcutId)
        XCTAssertNotEqual(try self.settle([self.quickReply("Bye", shortcut: "bye")]).first?.threadId, shortcutId)

        let id = self.accountPeerId
        let texts = try self.value(self.postbox.transaction { transaction -> [String] in
            return AstraLocalQuickReplies.messagesToSend(transaction: transaction, accountPeerId: id, shortcutId: Int32(clamping: shortcutId)).compactMap { message in
                guard case let .message(text, attributes, _, _, threadId, _, _, _, _, _) = message, attributes.isEmpty, threadId == nil else {
                    return nil
                }
                return text
            }
        })
        XCTAssertEqual(texts, ["Hello", "How are you?"])
    }

    func testQuickRepliesOfRealPremiumGoToTheServer() throws {
        AstraGramSettings.update { $0.localPremium = true }
        try self.storeAccount(premium: true)
        let message = try XCTUnwrap(try self.settle([self.quickReply("Hello", shortcut: "hello")]).first)
        guard case .Partial = message.id else {
            return XCTFail("must stay a message to send")
        }
        XCTAssertEqual(message.flags, [.Unsent])
        XCTAssertTrue(message.attributes.contains(where: { $0 is OutgoingQuickReplyMessageAttribute }))
        let id = self.accountPeerId
        XCTAssertTrue(try self.value(self.postbox.transaction { AstraLocalBusiness.updateLink(transaction: $0, accountPeerId: id, url: nil, message: "", entities: [], title: nil) == nil }))
    }

    // MARK: Greeting and away messages

    private let clientPeerId = PeerId(namespace: Namespaces.Peer.CloudUser, id: PeerId.Id._internalFromInt64Value(987654413))
    private let now: Int32 = 1_798_000_000

    private func recipients(_ categories: TelegramBusinessRecipients.Categories = [], exclude: Bool = true) -> TelegramBusinessRecipients {
        return TelegramBusinessRecipients(categories: categories, additionalPeers: [], excludePeers: [], exclude: exclude)
    }

    /// What is answered to a message of `clientPeerId`, with a greeting and an away message set up.
    private func replies(premium: Bool = false, isBot: Bool = false, sendWhenOffline: Bool = false, age: Int32 = 5, before: Int32? = nil, answered: Bool = false, inForeground: Bool = true) throws -> [AstraLocalAutoReplies.Reply] {
        AstraLocalAutoReplies.forget(accountPeerId: self.accountPeerId)
        AstraGramSettings.update { $0.localPremium = true }
        try self.storeAccount(premium: premium)
        let id = self.accountPeerId
        let clientId = self.clientPeerId
        let first = AstraLocalQuickReplies.firstId
        AstraLocalBusiness.keep(TelegramBusinessGreetingMessage(shortcutId: first, recipients: self.recipients(), inactivityDays: 7), field: .greeting, accountPeerId: id)
        AstraLocalBusiness.keep(TelegramBusinessAwayMessage(shortcutId: first + 1, recipients: self.recipients(), schedule: .always, sendWhenOffline: sendWhenOffline), field: .away, accountPeerId: id)

        let client = TelegramUser(id: clientId, accessHash: nil, firstName: "Client", lastName: nil, username: nil, phone: nil, photo: [], botInfo: isBot ? BotUserInfo(flags: [], inlinePlaceholder: nil) : nil, restrictionInfo: nil, flags: [], emojiStatus: nil, usernames: [], storiesHidden: nil, nameColor: nil, backgroundEmojiId: nil, profileColor: nil, profileBackgroundEmojiId: nil, subscriberCount: nil, verificationIconFileId: nil)
        func message(_ messageId: Int32, _ timestamp: Int32, incoming: Bool) -> StoreMessage {
            return StoreMessage(id: MessageId(peerId: clientId, namespace: Namespaces.Message.Cloud, id: messageId), customStableId: nil, globallyUniqueId: nil, groupingKey: nil, threadId: nil, timestamp: timestamp, flags: incoming ? [.Incoming] : [], tags: [], globalTags: [], localTags: [], forwardInfo: nil, authorId: incoming ? clientId : id, text: "Hi", attributes: [], media: [])
        }
        var messages = [message(10, self.now - age, incoming: true)]
        if let before {
            messages.append(message(9, self.now - before, incoming: true))
        }
        if answered {
            messages.append(message(11, self.now - 1, incoming: false))
        }
        let now = self.now
        return try self.value(self.postbox.transaction { transaction in
            transaction.updatePeersInternal([client], update: { _, updated in updated })
            transaction.clearHistory(clientId, threadId: nil, minTimestamp: nil, maxTimestamp: nil, namespaces: .all, forEachMedia: nil)
            let _ = transaction.addMessages(messages, location: .Random)
            return AstraLocalAutoReplies.replies(transaction: transaction, accountPeerId: id, id: MessageId(peerId: clientId, namespace: Namespaces.Message.Cloud, id: 10), timestamp: now, inForeground: inForeground)
        })
    }

    func testMessagesAreAnswered() throws {
        let day: Int32 = 24 * 60 * 60
        XCTAssertEqual(try self.replies().map(\.kind), [.greeting, .away])
        XCTAssertEqual(try self.replies(before: 8 * day).map(\.kind), [.greeting, .away])
        XCTAssertEqual(try self.replies(before: 2 * day).map(\.kind), [.away], "the chat was not quiet for 7 days")
        XCTAssertEqual(try self.replies(age: 3600).map(\.kind), [.greeting], "\"I am away\" is old news by now")
        XCTAssertEqual(try self.replies(age: 2 * day), [])
        XCTAssertEqual(try self.replies(answered: true), [])
        XCTAssertEqual(try self.replies(sendWhenOffline: true).map(\.kind), [.greeting])
        XCTAssertEqual(try self.replies(sendWhenOffline: true, inForeground: false).map(\.kind), [.greeting, .away])
        XCTAssertEqual(try self.replies(isBot: true), [])
    }

    func testRealPremiumIsAnsweredByTheServerOnly() throws {
        XCTAssertEqual(try self.replies(premium: true), [])
        AstraGramSettings.update { $0.localPremium = false }
        try self.storeAccount(premium: false)
        let id = self.accountPeerId
        let clientId = self.clientPeerId
        let now = self.now
        XCTAssertEqual(try self.value(self.postbox.transaction { AstraLocalAutoReplies.replies(transaction: $0, accountPeerId: id, id: MessageId(peerId: clientId, namespace: Namespaces.Message.Cloud, id: 10), timestamp: now, inForeground: true) }), [])
    }

    func testChatIsAnsweredOnce() throws {
        let replies = try self.replies()
        let _ = try self.settle([self.quickReply("Hello", shortcut: "hello"), self.quickReply("Away", shortcut: "away")])
        let id = self.accountPeerId
        let now = self.now
        let again = try self.value(self.postbox.transaction { transaction -> [AstraLocalAutoReplies.Reply] in
            for reply in replies {
                XCTAssertFalse(AstraLocalAutoReplies.take(transaction: transaction, accountPeerId: id, reply: reply, timestamp: now).isEmpty)
            }
            return AstraLocalAutoReplies.replies(transaction: transaction, accountPeerId: id, id: replies[0].messageId, timestamp: now + 5, inForeground: true)
        })
        XCTAssertEqual(again, [])
    }

    func testServersHistoryHasTheLastWord() {
        let reply = AstraLocalAutoReplies.Reply(kind: .greeting, shortcutId: AstraLocalQuickReplies.firstId, messageId: MessageId(peerId: self.clientPeerId, namespace: Namespaces.Message.Cloud, id: 10), quietSince: 1000, recipients: self.recipients(.newChats, exclude: false), isContact: false)
        XCTAssertTrue(reply.isAllowed(previousTimestamp: nil))
        XCTAssertFalse(reply.isAllowed(previousTimestamp: 2000), "an old friend whose history is not loaded here")
        XCTAssertFalse(reply.isAllowed(previousTimestamp: 500), "quiet, but not a new chat")
    }

    func testRecipients() {
        func includes(_ recipients: TelegramBusinessRecipients, isContact: Bool, isNewChat: Bool) -> Bool {
            return AstraLocalAutoReplies.includes(recipients, peerId: self.clientPeerId, isContact: isContact, isNewChat: isNewChat)
        }
        XCTAssertTrue(includes(self.recipients(), isContact: true, isNewChat: false))
        XCTAssertFalse(includes(self.recipients(.contacts), isContact: true, isNewChat: false))
        XCTAssertTrue(includes(self.recipients(.contacts), isContact: false, isNewChat: true))
        XCTAssertFalse(includes(self.recipients(exclude: false), isContact: true, isNewChat: true))
        XCTAssertTrue(includes(TelegramBusinessRecipients(categories: [], additionalPeers: [self.clientPeerId], excludePeers: [], exclude: false), isContact: false, isNewChat: false))
    }

    func testAwayFollowsTheSchedule() {
        typealias Interval = TelegramBusinessHours.WorkingTimeInterval
        let day = 24 * 60
        // Monday 9-18, and Sunday 22:00 to Monday 02:00.
        let hours = TelegramBusinessHours(timezoneId: "Europe/Paris", weeklyTimeIntervals: [Interval(startMinute: 9 * 60, endMinute: 18 * 60), Interval(startMinute: 6 * day + 22 * 60, endMinute: 7 * day + 2 * 60)])
        let monday: Int32 = 1_798_412_400 // 2026-12-28 00:00 in Paris
        XCTAssertTrue(AstraLocalAutoReplies.isOpen(hours, at: monday + 10 * 3600))
        XCTAssertFalse(AstraLocalAutoReplies.isOpen(hours, at: monday + 18 * 3600))
        XCTAssertTrue(AstraLocalAutoReplies.isOpen(hours, at: monday + 1 * 3600))
        XCTAssertFalse(AstraLocalAutoReplies.isOpen(hours, at: monday + 3 * 3600))
        XCTAssertFalse(AstraLocalAutoReplies.isAway(.outsideWorkingHours, hours: hours, at: monday + 10 * 3600))
        XCTAssertTrue(AstraLocalAutoReplies.isAway(.outsideWorkingHours, hours: hours, at: monday + 20 * 3600))
        XCTAssertFalse(AstraLocalAutoReplies.isAway(.outsideWorkingHours, hours: nil, at: monday))
        XCTAssertTrue(AstraLocalAutoReplies.isAway(.custom(beginTimestamp: monday, endTimestamp: monday + 60), hours: nil, at: monday))
        XCTAssertFalse(AstraLocalAutoReplies.isAway(.custom(beginTimestamp: monday, endTimestamp: monday + 60), hours: nil, at: monday + 60))
    }
}
