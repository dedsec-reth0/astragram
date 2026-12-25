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

    // MARK: Kept days

    /// A chat whose whole streak is stored, without gaps.
    private func seedWholeStreak(_ id: Int64, without missedDay: Int32? = nil) -> PeerId {
        let peerId = self.seedUserChat(id)
        self.fixture.transaction { transaction -> Void in
            for day in self.startDay ... AstraStreak.today() where day != missedDay {
                let _ = transaction.addMessages(self.messages(peerId: peerId, day: day), location: .Random)
            }
            transaction.removeHole(peerId: peerId, threadId: nil, namespace: Namespaces.Message.Cloud, space: .everywhere, range: 1 ... (Int32.max - 1))
        }
        return peerId
    }

    private func count(_ peerId: PeerId, key: String, saved: Atomic<[Int32: AstraStreakSavedDay]>, restores: Set<Int32> = []) -> AstraStreakState? {
        return self.states(AstraStreak.compute(postbox: self.fixture.postbox, loadKey: key, peerId: peerId, startDay: self.startDay, localRestores: restores, loadGap: { _ in .single(false) }, savedDays: .single(saved.with { $0 }), saveDays: { days in
            let _ = saved.modify { $0.merging(days, uniquingKeysWith: { current, _ in current }) }
        })).last
    }

    private func remove(_ peerId: PeerId, days: ClosedRange<Int32>) {
        self.fixture.transaction { transaction -> Void in
            let ids = days.flatMap { day in self.messages(peerId: peerId, day: day).compactMap { $0.index?.id } }
            transaction.deleteMessages(ids, forEachMedia: { _ in })
        }
    }

    /// An install from before the kept days: the first count reads everything and keeps the finished days, and the
    /// streak then outlives its messages.
    func testFinishedDaysStayWhenTheirMessagesAreGone() {
        let peerId = self.seedWholeStreak(706)
        let today = AstraStreak.today()
        let saved = Atomic<[Int32: AstraStreakSavedDay]>(value: [:])
        XCTAssertEqual(self.count(peerId, key: "test:706", saved: saved)?.count, Int(self.days))
        XCTAssertEqual(Set(saved.with { $0 }.keys), Set(self.startDay ..< today))
        self.remove(peerId, days: self.startDay ... (today - 2))
        XCTAssertEqual(self.count(peerId, key: "test:706", saved: saved)?.count, Int(self.days))
        // Today is not over: without its messages it does not count.
        self.remove(peerId, days: today ... today)
        XCTAssertEqual(self.count(peerId, key: "test:706", saved: saved)?.count, Int(self.days) - 1)
    }

    func testADayDeletedBeforeItWasCountedIsNotKept() {
        let peerId = self.seedWholeStreak(707)
        let deletedDay = AstraStreak.today() - 3
        self.remove(peerId, days: deletedDay ... deletedDay)
        let saved = Atomic<[Int32: AstraStreakSavedDay]>(value: [:])
        XCTAssertEqual(self.count(peerId, key: "test:707", saved: saved)?.count, 3)
        XCTAssertNil(saved.with { $0 }[deletedDay])
    }

    func testAnOldMissedDayIsLookedAtAgainOnceItIsRestored() {
        let missedDay = AstraStreak.today() - 20
        let peerId = self.seedWholeStreak(708, without: missedDay)
        let saved = Atomic<[Int32: AstraStreakSavedDay]>(value: [:])
        XCTAssertEqual(self.count(peerId, key: "test:708", saved: saved)?.count, 20)
        XCTAssertEqual(self.count(peerId, key: "test:708", saved: saved)?.count, 20)
        XCTAssertEqual(self.count(peerId, key: "test:708", saved: saved, restores: [missedDay])?.count, Int(self.days))
    }

    func testOnlyRecentDaysAreReadOnceTheOlderOnesAreKept() {
        let kept = AstraStreakSavedDay(isRestored: false, end: 0)
        var saved: [Int32: AstraStreakSavedDay] = [:]
        for day in Int32(20775) ... 20799 {
            saved[day] = kept
        }
        XCTAssertFalse(AstraStreakDays.isSettled(today: 20809, firstDay: 20775, saved: [:], knownBreak: nil))
        XCTAssertTrue(AstraStreakDays.isSettled(today: 20809, firstDay: 20775, saved: saved, knownBreak: nil))
        XCTAssertFalse(AstraStreakDays.isSettled(today: 20809, firstDay: 20773, saved: saved, knownBreak: nil))
        XCTAssertTrue(AstraStreakDays.isSettled(today: 20809, firstDay: 20773, saved: saved, knownBreak: 20774))
        saved[20790] = nil
        XCTAssertFalse(AstraStreakDays.isSettled(today: 20809, firstDay: 20775, saved: saved, knownBreak: nil))
    }

    func testOnlyFinishedDaysOfBothAreKept() {
        let zone = TimeZone(secondsFromGMT: 3 * 3600)!
        let kept = AstraStreakDays.newDays(today: 20809, firstDay: 20800, messagesPerDay: 3, mine: [20799: 9, 20805: 3, 20806: 3, 20809: 3], theirs: [20799: 9, 20805: 3, 20806: 2, 20809: 3], chatRestores: [20806], saved: [:], timeZone: zone)
        let end: (Int32) -> Int32 = { ($0 + 1) * 86400 - 3 * 3600 }
        XCTAssertEqual(kept, [20805: AstraStreakSavedDay(isRestored: false, end: end(20805)), 20806: AstraStreakSavedDay(isRestored: true, end: end(20806))])
    }

    /// 23:00 in Moscow is 05:00 of the next day in Tokyo: the evening stays in the day it finished, and does not make
    /// the new day too. A trip west changes nothing.
    func testAKeptDayStaysTheSameInAnotherTimeZone() {
        let moscow = TimeZone(identifier: "Europe/Moscow")!
        let tokyo = TimeZone(identifier: "Asia/Tokyo")!
        let day: Int32 = 20805
        let evening = AstraStreakDays.end(ofDay: day, timeZone: moscow) - 3600
        XCTAssertEqual(AstraStreakDays.dayNumber(evening, timeZone: moscow), day)
        XCTAssertEqual(AstraStreakDays.countedDay(timestamp: evening, saved: [:], timeZone: tokyo), day + 1)
        let saved = AstraStreakDays.newDays(today: day + 1, firstDay: day, messagesPerDay: 3, mine: [day: 3], theirs: [day: 3], chatRestores: [], saved: [:], timeZone: moscow)
        XCTAssertEqual(AstraStreakDays.countedDay(timestamp: evening, saved: saved, timeZone: tokyo), day)
        XCTAssertEqual(AstraStreakDays.countedDay(timestamp: evening + 3600, saved: saved, timeZone: tokyo), day + 1)
        XCTAssertEqual(AstraStreakDays.countedDay(timestamp: evening, saved: saved, timeZone: TimeZone(identifier: "America/New_York")!), day)
        // The messages by the new clock no longer make the day, and it still counts.
        XCTAssertEqual(AstraStreak.state(today: day + 1, startDay: day, mine: [:], theirs: [:], restored: [], finished: Set(saved.keys)).count, 1)
    }

    func testNoRestoresLeftIsSaid() {
        // 20801 is a Monday: the week's five restores are 20801 ... 20805, and 20806 was missed too.
        var mine: [Int32: Int] = [:]
        for day in Int32(20790) ... 20800 {
            mine[day] = 3
        }
        let state = AstraStreak.state(today: 20807, startDay: 20785, mine: mine, theirs: mine, restored: Set(20801 ... 20805))
        XCTAssertNil(state.restorableDay)
        XCTAssertEqual(state.restoresLeft, 0)
        XCTAssertTrue(state.isOutOfRestores)
    }
}
