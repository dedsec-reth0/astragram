import Foundation
import XCTest
import SwiftSignalKit
import Postbox
import TelegramApi
@testable import TelegramCore

/// AstraGram: a chat-list page that lists the pinned chats, stored while a pinned-chats entry is queued for the folder.
/// The page takes the pinning index off the chats it lists before it writes the server's pinned list. The merge read the
/// local list after that, empty, as the user having unpinned every chat: the pins vanished, and the entry's sync then
/// sent the empty list to the server.
final class PinnedChatsPageTests: StateSyncTestCase {
    private let hole = ChatListHole(index: MessageIndex(id: MessageId(peerId: PeerId(namespace: Namespaces.Peer.Empty, id: PeerId.Id._internalFromInt64Value(0)), namespace: Namespaces.Message.Cloud, id: 1), timestamp: Int32.max - 1))

    private func seedChats(_ ids: [Int64]) -> [PeerId] {
        self.fixture.seedAccount(state: AuthorizedAccountState.State(pts: 100, qts: 5, date: self.baseDate, seq: 10))
        return ids.map { id in
            let peerId = self.seedUserChat(id)
            self.fixture.storeMessage(peerId: peerId, id: Int32(id), timestamp: self.baseDate, authorId: peerId, text: "m")
            return peerId
        }
    }

    /// Stores a first page of the main list that names `server` as pinned and `archived` as chats of the archive.
    private func storePage(server: [PeerId], archived: [PeerId] = []) {
        var folders: [PeerId: PeerGroupId] = [:]
        for peerId in server {
            folders[peerId] = .root
        }
        for peerId in archived {
            folders[peerId] = Namespaces.PeerGroup.archive
        }
        let page = FetchedChatList(chatPeerIds: server, peers: AccumulatedPeers(), notificationSettings: [:], ttlPeriods: [:], viewForumAsMessages: [:], readStates: [:], mentionTagSummaries: [:], reactionTagSummaries: [:], pollVoteTagSummaries: [:], channelStates: [:], storeMessages: [], topMessageIds: [:], lowerNonPinnedIndex: nil, pinnedItemIds: server, folderSummaries: [:], peerGroupIds: folders, threadInfos: [:], inputStates: [])
        self.fixture.transaction { transaction -> Void in
            writeFetchedChatListPage(transaction: transaction, accountPeerId: StateSyncFixture.accountPeerId, groupId: .root, hole: self.hole, fetchedChats: page, additionalPeers: AccumulatedPeers(), additionalMessages: [], fetchStartedAt: FetchedAnswerAge.now(), folderChangeMark: transaction.chatListFolderChangeMark(), pinnedWriteMark: nil, writesChannelStates: true)
        }
    }

    private func pin(_ peerIds: [PeerId], queueing: Bool) {
        self.fixture.transaction { transaction -> Void in
            if queueing {
                addSynchronizePinnedChatsOperation(transaction: transaction, groupId: .root)
            }
            transaction.setPinnedItemIds(groupId: .root, itemIds: peerIds.map(PinnedItemId.peer))
        }
    }

    private func pinned() -> [PeerId] {
        return (self.fixture.transaction { transaction -> [PeerId] in
            return transaction.getPinnedItemIds(groupId: .root).map { item -> PeerId in
                switch item {
                case let .peer(peerId):
                    return peerId
                }
            }
        }) ?? []
    }

    /// The server's word to read the pinned chats again (`updatePinnedDialogs`) is queued, with nothing changed here.
    func testAPageKeepsThePinsWhileTheirSyncIsQueued() {
        let chats = self.seedChats([201, 202, 203])
        self.pin(chats, queueing: false)
        self.fixture.transaction { transaction -> Void in
            addSynchronizePinnedChatsOperation(transaction: transaction, groupId: .root)
        }
        self.storePage(server: chats)
        XCTAssertEqual(self.pinned(), chats)
    }

    func testAPageKeepsAQueuedPinAndAQueuedUnpin() {
        let chats = self.seedChats([201, 202, 203])
        self.pin([chats[0], chats[1]], queueing: false)
        self.pin([chats[2], chats[0]], queueing: true)
        self.storePage(server: [chats[0], chats[1]])
        XCTAssertEqual(self.pinned(), [chats[2], chats[0]])
    }

    /// As at an account reset: the later archive wins over a queued pin.
    func testAPageDropsAQueuedPinOfAChatItPlacesInTheArchive() {
        let chats = self.seedChats([201, 202])
        self.pin([chats[0]], queueing: false)
        self.pin([chats[1], chats[0]], queueing: true)
        self.storePage(server: [chats[0]], archived: [chats[1]])
        XCTAssertEqual(self.pinned(), [chats[0]])
    }

    func testAPageWithNothingQueuedStoresTheServersPins() {
        let chats = self.seedChats([201, 202])
        self.pin([chats[0]], queueing: false)
        self.storePage(server: [chats[1]])
        XCTAssertEqual(self.pinned(), [chats[1]])
    }

    /// `AstraPinJournal` names the page that took a pin off and keeps the order it replaced.
    func testAPageThatTakesAPinOffIsInTheJournal() {
        let key = AstraPinJournal.key(accountPeerId: StateSyncFixture.accountPeerId, groupId: .root)
        UserDefaults.standard.removeObject(forKey: key)
        defer {
            UserDefaults.standard.removeObject(forKey: key)
        }
        let chats = self.seedChats([201, 202])
        self.pin(chats, queueing: false)
        self.storePage(server: [chats[1]])
        let lost = UserDefaults.standard.dictionary(forKey: key)?["lost"] as? [[String: Any]] ?? []
        XCTAssertEqual(lost.compactMap { $0["source"] as? String }, ["page"])
        XCTAssertEqual((lost.first?["ids"] as? [NSNumber])?.map { $0.int64Value }, chats.map { $0.toInt64() })
    }

    /// "Restore Pins" pins what a page took off, leaves out a chat now in the archive, and queues the sync.
    func testLostPinsAreRestoredFromTheJournal() {
        let accountPeerId = StateSyncFixture.accountPeerId
        let key = AstraPinJournal.key(accountPeerId: accountPeerId, groupId: .root)
        UserDefaults.standard.removeObject(forKey: key)
        defer {
            UserDefaults.standard.removeObject(forKey: key)
        }
        let chats = self.seedChats([201, 202, 203])
        self.pin(chats, queueing: false)
        AstraPinJournal.checkLast(accountPeerId: accountPeerId, groupId: .root, current: chats.map(PinnedItemId.peer))
        self.storePage(server: [chats[1]], archived: [chats[2]])
        XCTAssertEqual(self.pinned(), [chats[1]])
        // The page's own entry leaves out the chat it archived; the one before it keeps the whole order.
        guard let entry = AstraPinHistory.entries(accountPeerId: accountPeerId).lost.first(where: { $0.peerIds == chats }) else {
            return XCTFail("the whole order is not in the journal")
        }
        let restored = self.fixture.transaction { transaction -> AstraPinHistory.Restored in
            return AstraPinHistory.restore(transaction: transaction, accountPeerId: accountPeerId, groupId: .root, lost: entry.peerIds.map { .peer($0) })
        }
        XCTAssertEqual(restored, AstraPinHistory.Restored(peerIds: [chats[0]], alreadyPinned: 1, missing: 1, overLimit: 0))
        XCTAssertEqual(self.pinned(), [chats[0], chats[1]])
        XCTAssertEqual(AstraPinHistory.entries(accountPeerId: accountPeerId).log.first?.source, .restore)
        // With the sync queued, a page of the server's older list keeps the restored pin.
        self.storePage(server: [chats[1]])
        XCTAssertEqual(self.pinned(), [chats[0], chats[1]])
    }

    /// Every pin taken off by the user still reaches the server as an empty list.
    func testUnpinningEveryChatReachesTheServer() throws {
        let world = TruthWorld(seed: 1, initialMessagesPerChat: 3 ... 8, baseDate: self.baseDate, shape: TruthShape.small.withOutbox)
        let driver = try TruthSessionDriver(world: world, ptsTotalLimit: 10, seed: 1, chatList: false)
        driver.run([.pinLocally(.user(201)), .pinLocally(.user(202))])
        driver.converge()
        XCTAssertEqual(world.pinned, [.user(202), .user(201)], "the pins did not reach the server")
        driver.run([.pinLocally(.user(201)), .pinLocally(.user(202))])
        driver.converge()
        XCTAssertEqual(world.pinned, [], "the unpins did not reach the server")
        XCTAssertEqual(driver.compare(), [])
        XCTAssertTrue(driver.close(), "the Postbox outlived the session")
    }
}
