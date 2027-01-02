import Foundation
import XCTest
import SwiftSignalKit
import Postbox
@testable import TelegramCore

/// AstraGram: the feed built on the device: reading it stays on the device, and News Settings choose its channels.
final class AstraLocalFeedTests: StateSyncTestCase {
    private func seedPost(_ channelId: Int64, archived: Bool = false) -> PeerId {
        let peerId = self.seedChannel(channelId, pts: 10, storedMessageId: nil)
        self.fixture.seedChat(peerId: peerId, groupId: archived ? Namespaces.PeerGroup.archive : .root)
        self.fixture.storeMessage(peerId: peerId, id: 5, timestamp: self.baseDate + Int32(channelId % 100), authorId: peerId, text: "post")
        self.fixture.seedReadState(peerId: peerId, maxIncomingReadId: 4, maxOutgoingReadId: 4, maxKnownId: 5, count: 1)
        self.fixture.removeAllHoles(peerId: peerId)
        self.fixture.transaction { transaction -> Void in
            for groupId in [PeerGroupId.root, Namespaces.PeerGroup.archive] {
                for hole in transaction.allChatListHoles(groupId: groupId) {
                    transaction.replaceChatListHole(groupId: groupId, index: hole.index, hole: nil)
                }
            }
        }
        return peerId
    }

    private func makeFeed(queue: Queue) -> LocalChannelsFeedContextImpl {
        var feed: LocalChannelsFeedContextImpl!
        queue.sync {
            feed = LocalChannelsFeedContextImpl(queue: queue, postbox: self.fixture.postbox, accountPeerId: StateSyncFixture.accountPeerId, hiddenFolderIds: .single(Set()), requestsHeld: false)
        }
        return feed
    }

    func testReadingTheFeedLeavesTheChannelUnreadAndSendsNothing() {
        self.fixture.seedAccount(state: self.state(pts: 100))
        let channel = self.seedPost(702)
        // An archive never opened is a hole the whole list waits for: give it a chat.
        let archived = self.seedPost(701, archived: true)
        let queue = Queue()
        let feed = self.makeFeed(queue: queue)
        let states = self.fixture.observe(feed.stateSignal)
        states.wait { $0.last?.entries.map(\.peerId) == [channel, archived] }
        queue.async {
            if let position = states.values.last?.entries.first?.position {
                feed.markRead(upTo: position)
            }
            feed.markAllRead()
            feed.revalidate()
            feed.loadOlder()
        }
        states.wait { $0.last?.readMaxPosition?.peerId == channel }
        // The feed's own mark is written; the channel's read state is not touched.
        Thread.sleep(forTimeInterval: 2.0)
        XCTAssertEqual(self.fixture.combinedReadState(channel)?.count, 1)
        XCTAssertEqual(self.fixture.combinedReadState(archived)?.count, 1)
        XCTAssertEqual(self.server.requestNames, [])
    }

    func testTheSourcesChooseTheChannelsAtOnce() {
        self.fixture.seedAccount(state: self.state(pts: 100))
        let a = self.seedPost(711)
        let b = self.seedPost(712)
        let archived = self.seedPost(713, archived: true)
        let data = ChatListFilterData(isShared: false, hasSharedLinks: false, categories: [], excludeMuted: false, excludeRead: false, excludeArchived: false, includePeers: ChatListFilterIncludePeers(peers: [a], pinnedPeers: []), excludePeers: [], color: nil)
        self.fixture.transaction { transaction -> Void in
            _internal_updateChatListFiltersInteractively(transaction: transaction, { filters in
                return filters + [.filter(id: 2, title: ChatFolderTitle(text: "News", entities: [], enableAnimations: true), emoticon: nil, data: data)]
            })
        }
        let queue = Queue()
        let feed = self.makeFeed(queue: queue)
        let states = self.fixture.observe(feed.stateSignal)
        func expect(_ sources: EngineLocalFeedSources, _ peers: Set<PeerId>) {
            queue.async {
                feed.setSources(sources)
            }
            states.wait { Set($0.last?.entries.map(\.peerId) ?? []) == peers }
        }
        expect(.all, [a, b, archived])
        expect(EngineLocalFeedSources(excludeArchive: true, folderIds: []), [a, b])
        expect(EngineLocalFeedSources(excludeArchive: false, folderIds: [2]), [a])
        expect(.all, [a, b, archived])
    }
}
