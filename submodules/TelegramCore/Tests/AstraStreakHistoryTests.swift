import XCTest
import Postbox
import SwiftSignalKit
@testable import TelegramCore

/// A streak is counted from the stored messages, so a new install has to load the chat's history to count all of it.
final class AstraStreakHistoryTests: StateSyncTestCase {
    private let days: Int32 = 34
    private var startDay: Int32 {
        return AstraStreak.today() - self.days + 1
    }

    /// Three messages from each side on the given day; ids grow with the days, ten a day.
    private func messages(peerId: PeerId, day: Int32) -> [StoreMessage] {
        // Midday of the local day: `date(ofDay:)`.
        let midday = Int32(AstraStreak.date(ofDay: day).timeIntervalSince1970)
        let firstId = (day - self.startDay) * 10 + 11
        return (0 ..< Int32(6)).map { index -> StoreMessage in
            let incoming = index % 2 == 0
            return StoreMessage(id: MessageId(peerId: peerId, namespace: Namespaces.Message.Cloud, id: firstId + index), customStableId: nil, globallyUniqueId: nil, groupingKey: nil, threadId: nil, timestamp: midday + index, flags: incoming ? [.Incoming] : [], tags: [], globalTags: [], localTags: [], forwardInfo: nil, authorId: incoming ? peerId : StateSyncFixture.accountPeerId, text: "m", attributes: [], media: [])
        }
    }

    /// The last two days are stored, everything older is a gap.
    private func seedNewInstall(_ id: Int64) -> (peerId: PeerId, gapEnd: Int32) {
        let peerId = self.seedUserChat(id)
        let today = AstraStreak.today()
        let stored = self.messages(peerId: peerId, day: today - 1) + self.messages(peerId: peerId, day: today)
        let gapEnd = stored[0].index!.id.id - 1
        self.fixture.transaction { transaction -> Void in
            let _ = transaction.addMessages(stored, location: .Random)
            transaction.removeHole(peerId: peerId, threadId: nil, namespace: Namespaces.Message.Cloud, space: .everywhere, range: 1 ... (Int32.max - 1))
            transaction.addHole(peerId: peerId, threadId: nil, namespace: Namespaces.Message.Cloud, space: .everywhere, range: 1 ... gapEnd)
        }
        return (peerId, gapEnd)
    }

    /// Serves the newest missing day of a gap, or closes the whole gap below the streak's first day.
    private func server(peerId: PeerId, missedDay: Int32? = nil, stuckIds: ClosedRange<Int32>? = nil, asked: Atomic<Int>) -> (ClosedRange<Int32>) -> Signal<Bool, NoError> {
        return { gap in
            let _ = asked.modify { $0 + 1 }
            if let stuckIds = stuckIds, gap.upperBound <= stuckIds.upperBound && gap.upperBound >= stuckIds.lowerBound {
                return .single(true)
            }
            return self.fixture.postbox.transaction { transaction -> Bool in
                let day = self.startDay + (gap.upperBound - 1) / 10 - 1
                if day < self.startDay {
                    transaction.removeHole(peerId: peerId, threadId: nil, namespace: Namespaces.Message.Cloud, space: .everywhere, range: gap)
                    return true
                }
                if day != missedDay {
                    let _ = transaction.addMessages(self.messages(peerId: peerId, day: day), location: .Random)
                }
                let lower = max(gap.lowerBound, (day - self.startDay) * 10 + 11)
                transaction.removeHole(peerId: peerId, threadId: nil, namespace: Namespaces.Message.Cloud, space: .everywhere, range: lower ... gap.upperBound)
                return true
            }
        }
    }

    private func states(_ signal: Signal<AstraStreakState, NoError>) -> [AstraStreakState] {
        let result = Atomic<[AstraStreakState]>(value: [])
        let done = DispatchSemaphore(value: 0)
        let disposable = signal.start(next: { state in
            let _ = result.modify { $0 + [state] }
        }, completed: {
            done.signal()
        })
        XCTAssertEqual(done.wait(timeout: .now() + 30.0), .success)
        disposable.dispose()
        return result.with { $0 }
    }

    func testNewInstallLoadsTheWholeStreak() {
        let (peerId, _) = self.seedNewInstall(701)
        let asked = Atomic<Int>(value: 0)
        let states = self.states(AstraStreak.compute(postbox: self.fixture.postbox, loadKey: "test:701", peerId: peerId, startDay: self.startDay, localRestores: [], loadGap: self.server(peerId: peerId, asked: asked)))
        XCTAssertEqual(states.first?.count, 2)
        XCTAssertEqual(states.first?.isLoadingHistory, true)
        XCTAssertEqual(states.last?.count, Int(self.days))
        XCTAssertEqual(states.last?.isLoadingHistory, false)
        XCTAssertEqual(states.last?.firstDay, self.startDay)
    }

    func testACutShortLoadGoesOnAtOnce() {
        let (peerId, _) = self.seedNewInstall(702)
        let asked = Atomic<Int>(value: 0)
        let load = self.server(peerId: peerId, asked: asked)
        func compute() -> Signal<AstraStreakState, NoError> {
            return AstraStreak.compute(postbox: self.fixture.postbox, loadKey: "test:702", peerId: peerId, startDay: self.startDay, localRestores: [], loadGap: load)
        }
        // A new message in the chat starts the count again before the first load ended.
        XCTAssertEqual(self.fixture.wait(compute())?.isLoadingHistory, true)
        XCTAssertEqual(self.states(compute()).last?.count, Int(self.days))
    }

    func testLoadingStopsAtAMissedDay() {
        let (peerId, _) = self.seedNewInstall(703)
        let asked = Atomic<Int>(value: 0)
        let missedDay = AstraStreak.today() - 9
        let states = self.states(AstraStreak.compute(postbox: self.fixture.postbox, loadKey: "test:703", peerId: peerId, startDay: self.startDay, localRestores: [], loadGap: self.server(peerId: peerId, missedDay: missedDay, asked: asked)))
        XCTAssertEqual(states.last?.count, 9)
        XCTAssertEqual(states.last?.isLoadingHistory, false)
        XCTAssertLessThan(asked.with { $0 }, Int(self.days) - 2)
    }

    func testAGapTheServerCannotFillDoesNotHideOlderDays() {
        let (peerId, gapEnd) = self.seedNewInstall(704)
        // The ids between two days: no messages there, and the server never closes them.
        let stuck: ClosedRange<Int32> = (gapEnd - 1) ... gapEnd
        self.fixture.transaction { transaction -> Void in
            transaction.removeHole(peerId: peerId, threadId: nil, namespace: Namespaces.Message.Cloud, space: .everywhere, range: (gapEnd - 2) ... (gapEnd - 2))
        }
        let asked = Atomic<Int>(value: 0)
        let states = self.states(AstraStreak.compute(postbox: self.fixture.postbox, loadKey: "test:704", peerId: peerId, startDay: self.startDay, localRestores: [], loadGap: self.server(peerId: peerId, stuckIds: stuck, asked: asked)))
        XCTAssertEqual(states.last?.count, Int(self.days))
        XCTAssertEqual(states.last?.isLoadingHistory, false)
    }

    func testAnEarlierFirstDayIsFoundWhenTheStartWasReplaced() {
        let (peerId, _) = self.seedNewInstall(705)
        let asked = Atomic<Int>(value: 0)
        let load = self.server(peerId: peerId, asked: asked)
        let replaced = AstraStreak.today() - 1
        XCTAssertEqual(self.states(AstraStreak.compute(postbox: self.fixture.postbox, loadKey: "test:705:a", peerId: peerId, startDay: replaced, localRestores: [], loadGap: load)).last?.count, 2)
        let whole = self.states(AstraStreak.compute(postbox: self.fixture.postbox, loadKey: "test:705:b", peerId: peerId, startDay: self.startDay - 3, localRestores: [], loadGap: load)).last
        XCTAssertEqual(whole?.count, Int(self.days))
        XCTAssertEqual(whole?.firstDay, self.startDay)
    }

    func testOneMissedDayCanBeBroughtBackWithinAWeek() {
        let today: Int32 = 20809
        var mine: [Int32: Int] = [:]
        for day in 20775 ... today where day != 20807 {
            mine[day] = 3
        }
        var theirs = mine
        theirs[20807] = 1
        let broken = AstraStreak.state(today: today, startDay: 20773, mine: mine, theirs: theirs, restored: [])
        XCTAssertEqual(broken.count, 2)
        XCTAssertNil(broken.restorableDay)
        XCTAssertEqual(broken.lastBreak, AstraStreakBreak(day: 20807, mine: 0, theirs: 1, countBefore: 32, canRestore: true))
        let restored = AstraStreak.state(today: today, startDay: 20775, mine: mine, theirs: theirs, restored: [20807])
        XCTAssertEqual(restored.count, 35)
        XCTAssertNil(restored.lastBreak)
        // Later than a week after the missed day it stays lost.
        XCTAssertNil(AstraStreak.state(today: 20815, startDay: 20773, mine: mine, theirs: theirs, restored: []).lastBreak)
    }
}
