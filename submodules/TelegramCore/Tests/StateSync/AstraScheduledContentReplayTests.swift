import Foundation
import XCTest
import SwiftSignalKit
import Postbox
@testable import TelegramCore

/// AstraGram: a checklist sent with Local Premium through "Send via schedule", as the server's updates come: its copy of
/// the scheduled message, then the message sent in its place and the scheduled one's removal.
final class AstraScheduledContentReplayTests: StateSyncTestCase {
    private func replay(_ body: (inout AccountMutableState) -> Void) {
        let accountState = self.state(pts: 100)
        self.fixture.seedAccount(state: accountState)
        let initialState = AccountInitialState(state: accountState, peerIds: Set(), peerIdsRequiringLocalChatState: Set(), channelStates: [:], peerChatInfos: [:], locallyGeneratedMessageTimestamps: [:], channelsToPollExplicitely: Set())
        var state = AccountMutableState(initialState: initialState, initialPeers: [:], initialReferencedReplyMessageIds: ReferencedReplyMessageIds(), initialReferencedGeneralMessageIds: Set(), initialStoredMessages: Set(), initialStoredStories: [:], initialReadInboxMaxIds: [:], storedMessagesByPeerIdAndTimestamp: [:], initialSentScheduledMessageIds: Set())
        body(&state)
        let finalState = AccountFinalState(state: state, shouldPoll: false, incomplete: false, discard: false)
        let replayer = FinalStateReplayer(accountManager: self.fixture.accountManager, postbox: self.fixture.postbox, accountPeerId: StateSyncFixture.accountPeerId, encryptionProvider: UnusedEncryptionProvider(), auxiliaryMethods: StateSyncFixture.makeAuxiliaryMethods(), messagesRemovedContext: MessagesRemovedContext())
        let applied = self.fixture.transaction { transaction -> Bool in
            return replayer.applyReplay(finalState, policy: .verified, removePossiblyDeliveredMessagesUniqueIds: [:], transaction: transaction) != nil
        }
        XCTAssertEqual(applied, true)
    }

    func testChecklistSentViaScheduleStaysAChecklist() {
        let accountPeerId = StateSyncFixture.accountPeerId
        let hadLocalPremium = AstraGramSettings.current.localPremium
        defer { AstraGramSettings.update { $0.localPremium = hadLocalPremium } }
        AstraGramSettings.update { $0.localPremium = true }
        AstraLocalPremium.registerAccount(accountPeerId)

        let scheduledId = MessageId(peerId: accountPeerId, namespace: Namespaces.Message.ScheduledCloud, id: 3)
        let sentId = MessageId(peerId: accountPeerId, namespace: Namespaces.Message.Cloud, id: 11)
        let todo = TelegramMediaTodo(flags: [], text: "Shop", textEntities: [], items: [TelegramMediaTodo.Item(text: "milk", entities: [], id: 1)])
        let message: (MessageId, String, [Media]) -> StoreMessage = { id, text, media in
            return StoreMessage(id: id, customStableId: nil, globallyUniqueId: nil, groupingKey: nil, threadId: nil, timestamp: self.baseDate, flags: [], tags: [], globalTags: [], localTags: [], forwardInfo: nil, authorId: accountPeerId, text: text, attributes: [], media: media)
        }
        self.fixture.seedAccount(state: self.state(pts: 100))
        let _ = self.fixture.transaction { transaction in
            let _ = transaction.addMessages(AstraLocalContent.prepared(transaction: transaction, accountPeerId: accountPeerId, messages: [message(scheduledId, "", [todo])]), location: .Random)
        }

        self.replay { $0.addScheduledMessages([message(scheduledId, "Shop\n• milk", [])]) }
        XCTAssertEqual(self.fixture.message(scheduledId)?.media.first as? TelegramMediaTodo, todo)

        self.replay { state in
            state.addMessages([message(sentId, "Shop\n• milk", [])], location: .InOrder)
            state.deleteMessages([scheduledId])
        }
        XCTAssertNil(self.fixture.message(scheduledId))
        XCTAssertEqual(self.fixture.message(sentId)?.media.first as? TelegramMediaTodo, todo)
        XCTAssertEqual(self.fixture.message(sentId)?.text, "")
    }
}
