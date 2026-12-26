import Foundation
import XCTest
import SwiftSignalKit
import Postbox
import TelegramApi
@testable import TelegramCore

/// AstraGram's hidden events: reactions taken back, former names and a deleted chat, as the updates bring them.
final class AstraHiddenEventsTests: StateSyncTestCase {
    override func setUpWithError() throws {
        try super.setUpWithError()
        // The store opens only with the account's key, which the fixture's Postbox does not pass on.
        AstraMessageStore.setEncryptionParameters(ValueBoxEncryptionParameters(
            forceEncryptionIfNoSet: false,
            key: ValueBoxEncryptionParameters.Key(data: Data(count: 32))!,
            salt: ValueBoxEncryptionParameters.Salt(data: Data(count: 16))!
        ))
        AstraHiddenEvents.register(accountPeerId: StateSyncFixture.accountPeerId, mediaBox: self.fixture.postbox.mediaBox)
    }

    override func tearDown() {
        StateSyncFixture.setAntiDelete(false)
        super.tearDown()
    }

    private func events(_ peerId: PeerId) -> [AstraHiddenEvent] {
        let expectation = self.expectation(description: "events")
        var result: [AstraHiddenEvent] = []
        let _ = AstraMessageStore.forMediaBoxBasePath(self.fixture.postbox.mediaBox.basePath).hiddenEvents(peerId: peerId).start(next: { events in
            result = events
            expectation.fulfill()
        })
        self.wait(for: [expectation], timeout: 10.0)
        return result
    }

    private func push(_ updates: [Api.Update], users: [Api.User] = []) {
        self.server.push(StateSyncApi.updates(updates, users: users, date: self.baseDate + 10, seq: 0))
        self.drainOperationQueue()
    }

    private func reactions(userId: Int64, msgId: Int32, _ emoji: [String], total: Int32? = nil) -> Api.Update {
        let recent: [Api.MessagePeerReaction] = emoji.map { .messagePeerReaction(.init(flags: 0, peerId: StateSyncApi.peerUser(userId), date: self.baseDate + 5, reaction: .reactionEmoji(.init(emoticon: $0)))) }
        let results: [Api.ReactionCount] = emoji.map { .reactionCount(.init(flags: 0, chosenOrder: nil, reaction: .reactionEmoji(.init(emoticon: $0)), count: total ?? 1)) }
        return .updateMessageReactions(.init(flags: 0, peer: StateSyncApi.peerUser(userId), msgId: msgId, topMsgId: nil, savedPeerId: nil, reactions: .messageReactions(.init(flags: 1 << 1, results: results, recentReactions: recent, topReactors: nil))))
    }

    func testAReactionTakenBackAndOneReplacedAreKept() {
        let peerId = self.seedUserChat(500)
        self.storeHistoryFillMessages(peerId: peerId, ids: [10, 11], text: "hello")
        self.launchIdle()

        self.push([self.reactions(userId: 500, msgId: 10, ["👍"]), self.reactions(userId: 500, msgId: 11, ["👍"])])
        XCTAssertEqual(self.events(peerId), [])

        self.push([self.reactions(userId: 500, msgId: 10, [])])
        var events = self.events(peerId)
        XCTAssertEqual(events.map { $0.kind }, [.reactionRemoved])
        XCTAssertEqual(events.first?.oldValue, "👍")
        XCTAssertEqual(events.first?.newValue, "")
        XCTAssertEqual(events.first?.detail, "hello")
        XCTAssertEqual(events.first?.messageId, self.messageId(peerId, 10))

        self.push([self.reactions(userId: 500, msgId: 11, ["🔥"])])
        events = self.events(peerId)
        XCTAssertEqual(events.count, 2)
        XCTAssertEqual(events.last?.newValue, "🔥")
    }

    /// The server names only some of those who reacted: one missing from the list may still be there.
    func testAnIncompleteListProvesNothing() {
        let other = StateSyncFixture.userPeerId(501)
        func recent(_ peerId: PeerId, isMy: Bool = false) -> ReactionsMessageAttribute.RecentPeer {
            return ReactionsMessageAttribute.RecentPeer(value: .builtin("👍"), isLarge: false, isUnseen: false, isMy: isMy, peerId: peerId, timestamp: nil)
        }
        func attribute(_ count: Int32, _ peers: [ReactionsMessageAttribute.RecentPeer]) -> ReactionsMessageAttribute {
            return ReactionsMessageAttribute(canViewList: true, isTags: false, reactions: count == 0 ? [] : [MessageReaction(value: .builtin("👍"), count: count, chosenOrder: nil)], recentPeers: peers, topPeers: [])
        }
        let account = StateSyncFixture.accountPeerId
        let user = StateSyncFixture.userPeerId(500)
        XCTAssertEqual(AstraHiddenEvents.removedReactions(previous: attribute(3, [recent(user)]), updated: attribute(3, [recent(other)]), accountPeerId: account).count, 0)
        XCTAssertEqual(AstraHiddenEvents.removedReactions(previous: attribute(2, [recent(user), recent(other)]), updated: attribute(1, [recent(other)]), accountPeerId: account).map { $0.peerId }, [user])
        // The account's own reaction is no secret.
        XCTAssertEqual(AstraHiddenEvents.removedReactions(previous: attribute(1, [recent(account, isMy: true)]), updated: nil, accountPeerId: account).count, 0)
    }

    func testAFormerNameIsKeptAndAContactsIsNot() {
        let peerId = self.seedUserChat(500)
        self.storeHistoryFillMessages(peerId: peerId, ids: [10])
        // Without a chat nothing is kept.
        let stranger = StateSyncFixture.userPeerId(501)
        self.fixture.seedPeers([StateSyncFixture.makeUser(id: stranger, accessHash: 1, firstName: "Old")])
        self.launchIdle()

        func rename(_ id: PeerId, _ name: String) {
            self.fixture.transaction { transaction -> Void in
                updatePeers(transaction: transaction, accountPeerId: StateSyncFixture.accountPeerId, peers: AccumulatedPeers(users: [StateSyncApi.user(id: id.id._internalGetInt64Value(), firstName: name)]))
            }
        }
        rename(peerId, "New")
        rename(stranger, "New")
        XCTAssertEqual(self.events(peerId).map { $0.kind }, [.profileChanged])
        XCTAssertEqual(self.events(peerId).first?.oldValue, "U500")
        XCTAssertEqual(self.events(stranger), [])

        // The same user again changes nothing.
        rename(peerId, "New")
        XCTAssertEqual(self.events(peerId).count, 1)

        // The name the user gave a contact goes when the contact does: nobody changed a name.
        AstraHiddenEvents.noteContactsRemoved([peerId])
        rename(peerId, "Own Name")
        XCTAssertEqual(self.events(peerId).count, 1)
    }

    func testAChatDeletedAtOnceIsOneEvent() {
        StateSyncFixture.setAntiDelete(true)
        let peerId = self.seedUserChat(500)
        self.storeHistoryFillMessages(peerId: peerId, ids: [10, 11, 12, 13])
        self.launchIdle()

        func delete(_ ids: [Int32]) {
            self.fixture.transaction { transaction -> Void in
                let mediaBox = self.fixture.postbox.mediaBox
                let deleted = ids.map { self.messageId(peerId, $0) }
                let removed = AstraAntiDelete.interceptReceivedDeletion(transaction: transaction, mediaBox: mediaBox, ids: deleted)
                AstraHiddenEvents.recordChatDeletion(transaction: transaction, mediaBox: mediaBox, deleted: deleted, removed: removed)
            }
        }
        delete([10])
        XCTAssertEqual(self.events(peerId), [])
        delete([11, 12, 13])
        XCTAssertEqual(self.events(peerId).map { $0.kind }, [.chatDeleted])
    }
}
