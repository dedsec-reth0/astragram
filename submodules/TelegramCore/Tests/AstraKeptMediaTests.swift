import Foundation
import XCTest
import SwiftSignalKit
import Postbox
@testable import TelegramCore

final class AstraKeptMediaTests: XCTestCase {
    private let peerId = PeerId(namespace: Namespaces.Peer.CloudUser, id: PeerId.Id._internalFromInt64Value(1))

    private func messageId(_ id: Int32) -> MessageId {
        return MessageId(peerId: self.peerId, namespace: Namespaces.Message.Cloud, id: id)
    }

    /// Clearing the log keeps what a message still in the chat shows, also when a gone message had the same file.
    func testClearingKeepsMediaOfMessagesStillInTheChat() {
        let gone = MediaResourceId("gone")
        let shown = MediaResourceId("shown")
        let names = AstraDeletedMediaRescue.removableKeptFileNames(cleared: [
            (messageId: self.messageId(1), resourceIds: [gone, shown]),
            (messageId: self.messageId(2), resourceIds: [shown])
        ], isInChat: { $0.id == 2 })
        XCTAssertEqual(names, [AstraDeletedMediaRescue.keptFileName(peerId: self.peerId, resourceId: gone)])
    }

    func testExceptedChatsAreLeftOut() {
        XCTAssertEqual(AstraMessageStore.condition(exceptPeerIds: []), "1")
        XCTAssertEqual(AstraMessageStore.condition(exceptPeerIds: [self.peerId]), "peer_id NOT IN (\(self.peerId.toInt64()))")
    }

    func testFetchQueueRunsAFewAtATimeAndLetsGoOfFinishedOnes() {
        let queue = Queue()
        let fetches = AstraFetchQueue(queue: queue, limit: 2, timeout: 60.0)
        var started: [Int] = []
        var disposed: [Int] = []
        var finish: [Int: () -> Void] = [:]
        queue.sync {
            for i in 0 ..< 4 {
                fetches.add { done in
                    started.append(i)
                    finish[i] = done
                    return ActionDisposable {
                        disposed.append(i)
                    }
                }
            }
            XCTAssertEqual(started, [0, 1])
            finish[1]?()
            // A second report of the same download changes nothing.
            finish[1]?()
        }
        // Finishing is handled in a later turn of the queue.
        queue.sync {}
        queue.sync {
            XCTAssertEqual(started, [0, 1, 2])
            XCTAssertEqual(disposed, [1])
        }
        fetches.dispose()
        queue.sync {
            XCTAssertEqual(Set(disposed), [0, 1, 2])
            XCTAssertEqual(started, [0, 1, 2])
        }
    }

    func testFetchThatEndsAtOnceFreesItsPlace() {
        let queue = Queue()
        let fetches = AstraFetchQueue(queue: queue, limit: 1, timeout: 60.0)
        let allStarted = self.expectation(description: "all started")
        queue.sync {
            for i in 0 ..< 3 {
                fetches.add { done in
                    if i == 2 {
                        allStarted.fulfill()
                    }
                    done()
                    return EmptyDisposable
                }
            }
        }
        self.wait(for: [allStarted], timeout: 5.0)
        fetches.dispose()
    }
}
