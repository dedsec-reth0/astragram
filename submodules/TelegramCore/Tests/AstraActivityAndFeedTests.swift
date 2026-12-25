import XCTest
import Postbox
@testable import TelegramCore

final class AstraActivityAndFeedTests: StateSyncTestCase {
    private let now: Int32 = 1_798_500_000

    func testHiddenPeerBadgeSubtractsOnlyItsOwnRootMessages() {
        let visible = self.seedUserChat(601)
        let hidden = self.seedUserChat(602)
        let muted = self.seedUserChat(603)
        let archived = self.seedUserChat(604)
        self.fixture.seedChat(peerId: archived, groupId: Namespaces.PeerGroup.archive)
        for (index, peer) in [visible, hidden, muted, archived].enumerated() {
            let count = Int32(index + 2)
            self.fixture.storeMessage(peerId: peer, id: count, timestamp: self.baseDate, authorId: peer, text: "unread")
            self.fixture.seedReadState(peerId: peer, maxIncomingReadId: 0, maxOutgoingReadId: 0, maxKnownId: count, count: count)
        }
        self.fixture.transaction { transaction -> Void in
            transaction.updateCurrentPeerNotificationSettings([muted: TelegramPeerNotificationSettings.defaultSettings.withUpdatedMuteState(.muted(until: Int32.max))])
        }
        func snapshot(excluding ids: Set<PeerId>) -> [Int32] {
            guard let total = self.fixture.wait(astraAdjustedReadCounters(postbox: self.fixture.postbox, excluding: ids)) else {
                return []
            }
            return [
                total.count(for: .raw, in: .chats, with: .all),
                total.count(for: .raw, in: .messages, with: .all),
                total.count(for: .filtered, in: .chats, with: .all),
                total.count(for: .filtered, in: .messages, with: .all)
            ]
        }
        XCTAssertEqual(snapshot(excluding: []), [3, 9, 2, 5])
        XCTAssertEqual(snapshot(excluding: [archived, muted]), [2, 5, 2, 5])
        XCTAssertEqual(snapshot(excluding: [hidden]), [2, 6, 1, 2])
        XCTAssertEqual(snapshot(excluding: [hidden, muted, archived]), [1, 2, 1, 2])
        XCTAssertEqual(snapshot(excluding: [visible, hidden, muted, archived]), [0, 0, 0, 0])
        XCTAssertEqual(snapshot(excluding: []), [3, 9, 2, 5])
    }

    func testHidingAManualUnreadMarkLeavesVisibleMessagesIntact() {
        let visible = self.seedUserChat(611)
        let hidden = self.seedUserChat(612)
        for peer in [visible, hidden] {
            self.fixture.storeMessage(peerId: peer, id: 2, timestamp: self.baseDate, authorId: peer, text: "unread")
        }
        self.fixture.seedReadState(peerId: visible, maxIncomingReadId: 0, maxOutgoingReadId: 0, maxKnownId: 2, count: 2)
        self.fixture.transaction { transaction -> Void in
            let mark = PeerReadState.idBased(maxIncomingReadId: 2, maxOutgoingReadId: 0, maxKnownId: 2, count: 0, markedUnread: true)
            transaction.resetIncomingReadStates([hidden: [Namespaces.Message.Cloud: mark]])
        }
        let total = self.fixture.wait(astraAdjustedReadCounters(postbox: self.fixture.postbox, excluding: [hidden]))
        XCTAssertEqual(total?.count(for: .filtered, in: .chats, with: .all), 1)
        XCTAssertEqual(total?.count(for: .filtered, in: .messages, with: .all), 2)
        XCTAssertTrue(self.fixture.combinedReadState(hidden)?.markedUnread == true)
    }

    func testActivityExpiresAndNeverReplacesAnExactStatus() {
        let cases: [(EnginePeer.Presence.Status, Int32)] = [
            (.recently(isHidden: true), 3),
            (.recently(isHidden: false), 3),
            (.lastWeek(isHidden: true), 7),
            (.lastMonth(isHidden: false), 30)
        ]
        for (status, days) in cases {
            let window = days * 86400
            for age: Int32 in [-1, 0, 30, 31, 300, window - 1, window, window + 1] {
                let timestamp = self.now - age
                let presence = EnginePeer.Presence(status: status, lastActivity: timestamp)
                var isRecently = false
                if case .recently = status { isRecently = true }
                // Stock Telegram: "online" for 30 seconds after the last activity of a hidden "recently".
                if isRecently && age <= 30 {
                    XCTAssertEqual(presence.stockOnlineUntil(at: self.now), timestamp + 30)
                    XCTAssertEqual(presence.nextStatusRefresh(at: self.now), Double(30 - age + 1))
                } else {
                    XCTAssertNil(presence.stockOnlineUntil(at: self.now))
                }
                if isRecently && age < 0 {
                    XCTAssertNil(presence.observedActivity(at: self.now))
                } else if (0 ..< window).contains(age) {
                    XCTAssertEqual(presence.observedActivity(at: self.now), timestamp)
                    let interval = presence.nextStatusRefresh(at: self.now)
                    XCTAssertGreaterThan(interval, 0)
                    XCTAssertLessThanOrEqual(interval, Double(window - age))
                } else {
                    XCTAssertNil(presence.observedActivity(at: self.now))
                    XCTAssertFalse(presence.nextStatusRefresh(at: self.now).isFinite)
                }
            }
        }
        let online = EnginePeer.Presence(status: .present(until: self.now + 35), lastActivity: self.now)
        XCTAssertNil(online.observedActivity(at: self.now))
        XCTAssertNil(online.stockOnlineUntil(at: self.now))
        XCTAssertEqual(online.nextStatusRefresh(at: self.now), 36)
        XCTAssertNil(EnginePeer.Presence(status: .longTimeAgo, lastActivity: self.now).observedActivity(at: self.now))
        XCTAssertNil(EnginePeer.Presence(status: .recently(isHidden: true), lastActivity: 0).observedActivity(at: self.now))
    }

    func testChatHeaderShowsObservedActivityOnlyWhenTheTimeIsHidden() {
        let hidden = EnginePeer.Presence(status: .recently(isHidden: true), lastActivity: self.now - 300)
        XCTAssertEqual(hidden.astraChatHeaderPresence(at: self.now, showsObserved: true).status, .present(until: self.now - 300))
        XCTAssertEqual(hidden.astraChatHeaderPresence(at: self.now, showsObserved: false), hidden)
        // The header counts minutes, so it redraws within one.
        XCTAssertLessThanOrEqual(hidden.astraChatHeaderPresence(at: self.now, showsObserved: true).nextStatusRefresh(at: self.now), 60)

        for presence in [
            EnginePeer.Presence(status: .recently(isHidden: true), lastActivity: self.now - 10),
            EnginePeer.Presence(status: .recently(isHidden: true), lastActivity: 0),
            EnginePeer.Presence(status: .recently(isHidden: true), lastActivity: self.now - 4 * 86400),
            EnginePeer.Presence(status: .present(until: self.now - 900), lastActivity: self.now - 300),
            EnginePeer.Presence(status: .present(until: self.now + 35), lastActivity: self.now - 300),
            EnginePeer.Presence(status: .longTimeAgo, lastActivity: self.now - 300)
        ] {
            XCTAssertEqual(presence.astraChatHeaderPresence(at: self.now, showsObserved: true), presence)
        }

        // A week-hidden status, seen this very second: never "online".
        let justNow = EnginePeer.Presence(status: .lastWeek(isHidden: true), lastActivity: self.now)
        XCTAssertEqual(justNow.astraChatHeaderPresence(at: self.now, showsObserved: true).status, .present(until: self.now - 1))
    }

    private func post(_ channel: Int64, _ time: Int32, album: Int64? = nil) -> FeedPageMessage {
        let peer = PeerId(namespace: Namespaces.Peer.CloudChannel, id: PeerId.Id._internalFromInt64Value(channel))
        return FeedPageMessage(id: MessageId(peerId: peer, namespace: Namespaces.Message.Cloud, id: time), timestamp: time, groupingKey: album)
    }

    func testUnopenedSubscriptionsBoundThePageAndKeepItsOrder() {
        let channels = (1 ... 85).map { self.post(Int64($0), Int32(200 - $0)) }
        for loaded in [40, 80, 85] {
            var next: EngineFeedPosition?
            if loaded < channels.count {
                let post = channels[loaded]
                next = EngineFeedPosition(date: post.timestamp, peerId: post.id.peerId, id: post.id.id)
            }
            var lists = channels.prefix(loaded).map { ([$0], true) }
            lists[0].0.append(self.post(1, 5))
            let page = mergeLocalFeedPage(lists, nextChannel: next)
            XCTAssertEqual(page.loadChannelsFirst, next != nil)
            XCTAssertEqual(page.entries.count, loaded + (next == nil ? 1 : 0))
            XCTAssertEqual(page.entries.prefix(loaded).map(\.position.date), channels.prefix(loaded).map(\.timestamp))
        }
    }

    func testBusyChannelAndOlderAlbums() {
        let busy = [self.post(1, 200), self.post(1, 190)]
        let album = [self.post(2, 130, album: 5), self.post(2, 129, album: 5)]
        let next = EngineFeedPosition(date: 150, peerId: self.post(3, 150).id.peerId, id: 150)
        let first = mergeLocalFeedPage([(busy, false), (album, true)], nextChannel: next)
        XCTAssertFalse(first.loadChannelsFirst)
        XCTAssertEqual(first.entries.map(\.position.date), [200, 190])
        let second = mergeLocalFeedPage([(busy, true), (album, true)], nextChannel: next)
        XCTAssertTrue(second.loadChannelsFirst)
        let last = mergeLocalFeedPage([(busy, true), (album, true), ([self.post(3, 150)], true)], nextChannel: nil)
        XCTAssertEqual(last.entries.map(\.position.date), [200, 190, 150, 130])
        XCTAssertEqual(last.entries.last?.messageIds.count, 2)
        XCTAssertTrue(mergeLocalFeedPage([], nextChannel: nil).entries.isEmpty)
    }

    func testReadReceiptWinsOverCachedHistory() {
        let peer = self.seedUserChat(551)
        let me = StateSyncFixture.accountPeerId
        let now = Int32(Date().timeIntervalSince1970)
        self.fixture.storeMessage(peerId: peer, id: 1, timestamp: now - 60, authorId: peer, text: "hello")
        self.fixture.storeMessage(peerId: peer, id: 2, timestamp: now - 30, authorId: me, text: "reply", incoming: false)
        self.fixture.storeMessage(peerId: peer, id: 3, timestamp: now - 20, authorId: peer, text: "", media: [TelegramMediaAction(action: .pinnedMessageUpdated)])
        self.fixture.transaction { transaction -> Void in
            let status = TelegramUserPresence(status: .recently(isHidden: true), lastActivity: 0)
            transaction.updatePeerPresencesInternal(presences: [peer: status], merge: { _, current in current })
            backfillChatActivity(transaction: transaction, accountPeerId: me, peerId: peer)
            XCTAssertEqual((transaction.getPeerPresence(peerId: peer) as? TelegramUserPresence)?.lastActivity, now - 60)
            updatePeerPresenceLastActivities(transaction: transaction, accountPeerId: me, activities: [peer: now - 5])
            backfillChatActivity(transaction: transaction, accountPeerId: me, peerId: peer)
            XCTAssertEqual((transaction.getPeerPresence(peerId: peer) as? TelegramUserPresence)?.lastActivity, now - 5)
        }
    }

    func testAnIncomingMessageDoesNotMoveAnExactLastSeen() {
        let peer = self.seedUserChat(555)
        let me = StateSyncFixture.accountPeerId
        self.fixture.transaction { transaction -> Void in
            transaction.updatePeerPresencesInternal(presences: [peer: TelegramUserPresence(status: .present(until: 1000), lastActivity: 0)], merge: { _, updated in
                return updated
            })
            updatePeerPresenceLastActivities(transaction: transaction, accountPeerId: me, activities: [peer: 2000])
            let presence = transaction.getPeerPresence(peerId: peer) as? TelegramUserPresence
            XCTAssertEqual(presence?.status, .present(until: 1000))
            XCTAssertEqual(presence?.lastActivity, 2000)
        }
    }

    func testMediaExportAndDeletedPhotoPrefetchRespectProtectionAndExpiry() {
        let peer = self.seedUserChat(554)
        let resource = LocalFileMediaResource(fileId: 1512)
        let photo = TelegramMediaImageRepresentation(dimensions: PixelDimensions(width: 1280, height: 960), resource: resource, progressiveSizes: [], immediateThumbnailData: nil, hasVideo: false, isPersonal: false)
        let image = TelegramMediaImage(imageId: MediaId(namespace: Namespaces.Media.CloudImage, id: 1512), representations: [photo], immediateThumbnailData: nil, reference: nil, partialReference: nil, flags: [])
        self.fixture.storeMessage(peerId: peer, id: 1, timestamp: self.baseDate, authorId: peer, text: "", media: [image])
        self.fixture.transaction { transaction -> Void in
            guard let message = transaction.getMessage(self.messageId(peer, 1)) else {
                XCTFail("Missing photo fixture")
                return
            }
            XCTAssertTrue(message.allowsAstraMediaExport)
            XCTAssertEqual(AstraDeletedMediaRescue.prefetchResources(of: message, isBroadcast: false).first?.1.id, resource.id)
            XCTAssertEqual(AstraDeletedMediaRescue.prefetchResources(of: message, isBroadcast: true).first?.1.id, resource.id)
            let protected = message.withUpdatedFlags(message.flags.union(.CopyProtected))
            XCTAssertTrue(protected.isCopyProtectedAtSource)
            let expiring = message.withUpdatedAttributes([AutoremoveTimeoutMessageAttribute(timeout: 90, countdownBeginTime: nil)])
            for unavailable in [protected, expiring] {
                XCTAssertFalse(unavailable.allowsAstraMediaExport)
                XCTAssertTrue(AstraDeletedMediaRescue.prefetchResources(of: unavailable, isBroadcast: false).isEmpty)
                XCTAssertTrue(AstraDeletedMediaRescue.prefetchResources(of: unavailable, isBroadcast: true).isEmpty)
            }
            let paid = TelegramMediaPaidContent(amount: 50, extendedMedia: [.preview(dimensions: photo.dimensions, immediateThumbnailData: nil, videoDuration: nil)])
            XCTAssertFalse(message.withUpdatedMedia([paid]).allowsAstraMediaExport)
        }
    }

    func testMutedMentionsHonorAliasesAndPreviewSettings() {
        let me = StateSyncFixture.accountPeerId
        let user = StateSyncFixture.makeUser(id: me, firstName: "Alex").withUpdatedUsername("alex").withUpdatedUsernames([
            TelegramPeerUsername(flags: [.isActive], username: "active_alias"),
            TelegramPeerUsername(flags: [], username: "former_alias")
        ])
        self.fixture.seedPeers([user])
        let channel = self.seedChannel(553, pts: 1, storedMessageId: nil)
        let now = Int32(Date().timeIntervalSince1970)
        let samples: [(String, MessageTextEntityType)] = [
            ("@ALEX", .Mention), ("@Active_Alias", .Mention), ("@former_alias", .Mention),
            ("@someone_else", .Mention), ("Alex", .TextMention(peerId: me)), ("Someone", .TextMention(peerId: channel))
        ]
        let prefix = "👍 "
        let messages: [StoreMessage] = samples.enumerated().map { index, sample in
            let text = prefix + sample.0
            let entity = MessageTextEntity(range: prefix.utf16.count ..< text.utf16.count, type: sample.1)
            return StoreMessage(id: self.messageId(channel, Int32(index + 1)), customStableId: nil, globallyUniqueId: nil, groupingKey: nil, threadId: 1, timestamp: now - 60 + Int32(index), flags: [.Incoming], tags: [], globalTags: [], localTags: [], forwardInfo: nil, authorId: channel, text: text, attributes: [TextEntitiesMessageAttribute(entities: [entity])], media: [])
        }
        self.fixture.transaction { transaction -> Void in
            let _ = transaction.addMessages(messages, location: .UpperHistoryBlock)
            transaction.updateCurrentPeerNotificationSettings([channel: TelegramPeerNotificationSettings.defaultSettings.withUpdatedMuteState(.muted(until: Int32.max)).withUpdatedDisplayPreviews(.hide)])
        }
        let count = Int32(samples.count)
        self.fixture.seedReadState(peerId: channel, maxIncomingReadId: 0, maxOutgoingReadId: 0, maxKnownId: count, count: count)
        self.fixture.transaction { transaction -> Void in
            for number in 1 ... count {
                let id = self.messageId(channel, number)
                let regular = messagesForNotification(transaction: transaction, id: id, alwaysReturnMessage: false)
                let item = astraInAppNotification(transaction: transaction, accountPeerId: me, id: id, regular: regular)
                if [1, 2, 5].contains(number) {
                    XCTAssertEqual(item?.quiet, true, "mention #\(number)")
                    XCTAssertEqual(item?.displayContents, false)
                } else {
                    XCTAssertNil(item)
                }
            }
        }
    }

    func testMutedPinHasNoSoundAndDoesNotReappearAfterReading() {
        let channel = self.seedChannel(552, pts: 1, storedMessageId: nil)
        let now = Int32(Date().timeIntervalSince1970)
        self.fixture.storeMessage(peerId: channel, id: 1, timestamp: now - 40, authorId: channel, text: "ordinary message")
        self.fixture.storeMessage(peerId: channel, id: 2, timestamp: now - 10, authorId: channel, text: "", media: [TelegramMediaAction(action: .pinnedMessageUpdated)])
        self.fixture.seedReadState(peerId: channel, maxIncomingReadId: 0, maxOutgoingReadId: 0, maxKnownId: 2, count: 2)
        self.fixture.transaction { transaction -> Void in
            transaction.updateCurrentPeerNotificationSettings([channel: TelegramPeerNotificationSettings.defaultSettings.withUpdatedMuteState(.muted(until: Int32.max))])
        }
        func alert(_ number: Int32) -> AstraInAppNotification? {
            let id = self.messageId(channel, number)
            return self.fixture.transaction { transaction -> AstraInAppNotification? in
                let base = messagesForNotification(transaction: transaction, id: id, alwaysReturnMessage: false)
                XCTAssertTrue(base.messages.isEmpty)
                return astraInAppNotification(transaction: transaction, accountPeerId: StateSyncFixture.accountPeerId, id: id, regular: base)
            } ?? nil
        }
        XCTAssertNil(alert(1))
        XCTAssertEqual(alert(2)?.quiet, true)
        self.fixture.seedReadState(peerId: channel, maxIncomingReadId: 2, maxOutgoingReadId: 0, maxKnownId: 2, count: 0)
        XCTAssertNil(alert(2))
    }
}
