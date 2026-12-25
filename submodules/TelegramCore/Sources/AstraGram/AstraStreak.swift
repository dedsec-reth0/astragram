import Foundation
import Postbox
import SwiftSignalKit
internal import sqlcipher

/// AstraGram "Streak" (огонёк) with one person in a private chat.
///
/// The rules:
/// - A day counts when each of the two sent at least `messagesPerDay` messages that day (service messages do not count).
/// - The streak is the number of counted days in a row, up to today (or up to yesterday while today is not done yet).
/// - A missed day can be restored during the day after it, at most `restoresPerWeek` times in a calendar week
///   (Monday to Sunday). A day that is neither done nor restored by then ends the streak, and it starts over.
///   One missed day that ended a streak can still be brought back from the streak page within `lateRestoreDays`.
/// - A streak starts on the day it is turned on; earlier messages do not count.
///
/// - A day that is over and counted stays counted, whatever happens to its messages later (`AstraStreakSavedDay`).
///
/// Everything is counted on this device from the messages of the chat, so it works with someone who does not use
/// AstraGram. A restore is also sent to the chat as a message with an invisible mark, so that another AstraGram on the
/// other side counts the same restore.
public struct AstraStreakState: Equatable {
    public var count: Int
    public var todayMine: Int
    public var todayTheirs: Int
    public var todayDone: Bool
    public var restoresLeft: Int
    /// Yesterday, when it was missed and can still be restored.
    public var restorableDay: Int32?
    /// The streak a restore would save (shown while `restorableDay` is set).
    public var lostCount: Int
    public var today: Int32
    public var startDay: Int32
    /// The chat's older messages are still being loaded and can make the count grow: it is not final yet.
    public var isLoadingHistory: Bool
    /// Set when a day missed in the last week (not yesterday, which `restorableDay` is for) ended a run of days.
    public var lastBreak: AstraStreakBreak?
    /// Yesterday was missed after a run of days, and the week's restores are used up: the streak starts over.
    public var isOutOfRestores: Bool

    public init(count: Int, todayMine: Int, todayTheirs: Int, todayDone: Bool, restoresLeft: Int, restorableDay: Int32?, lostCount: Int, today: Int32, startDay: Int32, isLoadingHistory: Bool = false, lastBreak: AstraStreakBreak? = nil, isOutOfRestores: Bool = false) {
        self.lastBreak = lastBreak
        self.isOutOfRestores = isOutOfRestores
        self.isLoadingHistory = isLoadingHistory
        self.count = count
        self.todayMine = todayMine
        self.todayTheirs = todayTheirs
        self.todayDone = todayDone
        self.restoresLeft = restoresLeft
        self.restorableDay = restorableDay
        self.lostCount = lostCount
        self.today = today
        self.startDay = startDay
    }

    /// The number shown beside the name: the saved streak while it can be restored.
    public var displayCount: Int {
        if self.restorableDay != nil {
            return max(self.count, self.lostCount)
        }
        return self.count
    }

    /// The first of the counted days in a row; nil when none is counted.
    public var firstDay: Int32? {
        if self.count <= 0 {
            return nil
        }
        return (self.todayDone ? self.today : self.today - 1) - Int32(self.count) + 1
    }
}

/// The missed day that ended the last run of days, a few days ago, and what it takes to bring that run back.
public struct AstraStreakBreak: Equatable {
    public var day: Int32
    public var mine: Int
    public var theirs: Int
    /// The days in a row before the missed one.
    public var countBefore: Int
    public var canRestore: Bool
}

/// What one count of a chat found (`AstraStreak.count`).
struct AstraStreakCount {
    var state: AstraStreakState
    var gap: ClosedRange<Int32>?
    var newDays: [Int32: AstraStreakSavedDay]
    var knownBreak: Int32?
}

public enum AstraStreak {
    /// A streak broken by one missed day can be brought back this many days after it, from the streak page.
    public static let lateRestoreDays: Int32 = 7
    public static let messagesPerDay = 3
    public static let restoresPerWeek = 5
    /// 16 November 2026, when streaks appeared in AstraGram: no streak can have started before it.
    public static let firstPossibleDay: Int32 = 20773

    /// The mark of a restore message: these invisible characters on both sides of the restored day's number, written in
    /// base 4 with four other invisible characters (none of them joins with its neighbours).
    private static let restoreMark: [Unicode.Scalar] = ["\u{2062}", "\u{2063}", "\u{2064}"]
    private static let invisibleDigits: [Unicode.Scalar] = ["\u{200B}", "\u{200C}", "\u{2060}", "\u{2061}"]

    /// The invisible characters of restore messages (to show such a text without them).
    public static let invisibleCharacters = CharacterSet(charactersIn: "\u{2062}\u{2063}\u{2064}\u{200B}\u{200C}\u{2060}\u{2061}")

    /// The number of the local calendar day of a moment.
    public static func dayNumber(_ timestamp: Int32) -> Int32 {
        return AstraStreakDays.dayNumber(timestamp, timeZone: TimeZone.current)
    }

    public static func today() -> Int32 {
        return AstraStreak.dayNumber(Int32(Date().timeIntervalSince1970))
    }

    /// The calendar week (Monday to Sunday) of a day; day 0 (1 January 1970) is a Thursday.
    public static func week(_ day: Int32) -> Int32 {
        let shifted = day + 3
        return shifted >= 0 ? shifted / 7 : (shifted - 6) / 7
    }

    /// The date of a day, for showing it.
    public static func date(ofDay day: Int32) -> Date {
        let utcMidday = Double(day) * 86400.0 + 43200.0
        let offset = TimeZone.current.secondsFromGMT(for: Date(timeIntervalSince1970: utcMidday))
        return Date(timeIntervalSince1970: utcMidday - Double(offset))
    }

    // MARK: Restore messages

    public static func restoreMessageText(day: Int32, isRussian: Bool) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: isRussian ? "ru_RU" : "en_US")
        formatter.setLocalizedDateFormatFromTemplate("d MMMM")
        let dateText = formatter.string(from: AstraStreak.date(ofDay: day))
        var digits: [Unicode.Scalar] = []
        var value = max(0, Int(day))
        repeat {
            digits.insert(AstraStreak.invisibleDigits[value % 4], at: 0)
            value /= 4
        } while value > 0
        var mark = String.UnicodeScalarView()
        mark.append(contentsOf: AstraStreak.restoreMark)
        mark.append(contentsOf: digits)
        mark.append(contentsOf: AstraStreak.restoreMark)
        let markText = String(mark)
        if isRussian {
            return "🔥 Восстанавливаю наш огонёк за \(dateText)\(markText)"
        } else {
            return "🔥 Restoring our streak for \(dateText)\(markText)"
        }
    }

    /// The day a restore message restores, if the text is one.
    public static func restoredDay(in text: String) -> Int32? {
        let scalars = Array(text.unicodeScalars)
        let mark = AstraStreak.restoreMark
        guard scalars.count >= mark.count * 2 + 1 else {
            return nil
        }
        var index = 0
        while index + mark.count <= scalars.count {
            if Array(scalars[index ..< index + mark.count]) == mark {
                var position = index + mark.count
                var value: Int64 = 0
                var count = 0
                while position < scalars.count, let digit = AstraStreak.invisibleDigits.firstIndex(of: scalars[position]) {
                    value = value * 4 + Int64(digit)
                    count += 1
                    position += 1
                    if count > 16 {
                        return nil
                    }
                }
                if count > 0 && position + mark.count <= scalars.count && Array(scalars[position ..< position + mark.count]) == mark {
                    return Int32(clamping: value)
                }
            }
            index += 1
        }
        return nil
    }

    // MARK: Counting

    /// The count, and the newest gap in the stored history that can still change it (nil when none can). Gaps that
    /// touch `skippedGaps` are left out: the server had nothing for them. `newDays` are the finished days to keep from
    /// now on, and `knownBreak` the newest missed day before the recent ones: with both, the next count reads only the
    /// recent days (`AstraStreakDays.isSettled`).
    static func count(postbox: Postbox, peerId: PeerId, startDay: Int32, localRestores: Set<Int32>, savedDays: [Int32: AstraStreakSavedDay] = [:], knownBreak: Int32? = nil, skippedGaps: IndexSet = IndexSet()) -> Signal<AstraStreakCount, NoError> {
        return postbox.transaction { transaction -> AstraStreakCount in
            let today = AstraStreak.today()
            let knownBreak = knownBreak.flatMap { localRestores.contains($0) ? nil : $0 }
            if AstraStreakDays.isSettled(today: today, firstDay: startDay, saved: savedDays, knownBreak: knownBreak) {
                let recent = AstraStreak.count(transaction: transaction, peerId: peerId, startDay: startDay, localRestores: localRestores, savedDays: savedDays, today: today, readFrom: max(startDay, today - AstraStreakDays.recentDays), skippedGaps: skippedGaps)
                // The missed day got its messages after all (they came late): the older days matter again.
                if recent.knownBreak == knownBreak || recent.gap != nil || knownBreak == nil {
                    return recent
                }
            }
            return AstraStreak.count(transaction: transaction, peerId: peerId, startDay: startDay, localRestores: localRestores, savedDays: savedDays, today: today, readFrom: startDay, skippedGaps: skippedGaps)
        }
    }

    private static func count(transaction: Transaction, peerId: PeerId, startDay: Int32, localRestores: Set<Int32>, savedDays: [Int32: AstraStreakSavedDay], today: Int32, readFrom: Int32, skippedGaps: IndexSet) -> AstraStreakCount {
        let timeZone = TimeZone.current
        let gap = AstraStreak.newestGap(transaction: transaction, peerId: peerId, startDay: readFrom, skippedGaps: skippedGaps)
        // The oldest day with a stored message above the gap: only the days after it are fully stored.
        var oldestDayAboveGap: Int32?
        // Without the kept days the whole streak is read, back to its first day: a cap on how far back messages are read would also
        // cap the count (a streak would stop growing at the cap).
        let firstDay = startDay
        let fromTimestamp = Int32(clamping: Int64(readFrom) * 86400 - 2 * 86400)
        var mine: [Int32: Int] = [:]
        var theirs: [Int32: Int] = [:]
        // Restores of days before the streak's first day (from an earlier streak with the same person) are not
        // part of this streak.
        var restored = localRestores.filter { $0 >= firstDay }
        var finished = Set<Int32>()
        for (day, savedDay) in savedDays where day >= firstDay {
            if savedDay.isRestored {
                restored.insert(day)
            } else {
                finished.insert(day)
            }
        }
        func messagesDone(_ day: Int32) -> Bool {
            return finished.contains(day) || ((mine[day] ?? 0) >= AstraStreak.messagesPerDay && (theirs[day] ?? 0) >= AstraStreak.messagesPerDay)
        }
        // Set when reading stopped before the first day: this day and the older ones are not fully read.
        var unreadDay: Int32?
        var chatRestores = Set<Int32>()
        // Read in pages, newest first, so a busy chat is not cut off at a fixed number of messages and loses its
        // oldest days.
        let lowerBound = MessageIndex(id: MessageId(peerId: peerId, namespace: Namespaces.Message.Cloud, id: 0), timestamp: fromTimestamp)
        var cursor = MessageIndex.upperBound(peerId: peerId, namespace: Namespaces.Message.Cloud)
        let pageSize = 2000
        reading: while true {
            let messages = transaction.getMessages(
                peerId: peerId,
                namespace: Namespaces.Message.Cloud,
                from: cursor,
                includeFrom: false,
                to: lowerBound,
                limit: pageSize
            )
            for message in messages {
                if let gap = gap, message.id.id > gap.upperBound {
                    let day = AstraStreak.dayNumber(message.timestamp)
                    oldestDayAboveGap = min(oldestDayAboveGap ?? day, day)
                }
                if message.media.contains(where: { $0 is TelegramMediaAction }) {
                    continue
                }
                if message.flags.contains(.Failed) || message.flags.contains(.Unsent) {
                    continue
                }
                // A message kept in the chat after deletion is gone for everyone else, so it must not count, or
                // this device's streak diverges from the other side's and from the bot.
                if message.astraDeletedAt != nil {
                    continue
                }
                if let day = AstraStreak.restoredDay(in: message.text) {
                    // A restore is sent the day after the missed day, or within a week of it. A mark for any other day (an old message, a
                    // forged one, a different time zone by more than a day) does not count, nor one for a day
                    // before this streak began.
                    let sentDay = AstraStreak.dayNumber(message.timestamp)
                    if day >= sentDay - AstraStreak.lateRestoreDays - 1 && day <= sentDay - 1 && day >= firstDay {
                        chatRestores.insert(day)
                    }
                    continue
                }
                let day = AstraStreakDays.countedDay(timestamp: message.timestamp, saved: savedDays, timeZone: timeZone)
                if day < firstDay {
                    continue
                }
                if message.flags.contains(.Incoming) {
                    theirs[day, default: 0] += 1
                } else {
                    mine[day, default: 0] += 1
                }
            }
            guard messages.count == pageSize, let last = messages.last else {
                break
            }
            cursor = last.index
            // Every day after the oldest one of this page is fully read (a day's restore mark is sent on a later
            // day, so it is read too). A missed day older than the last week ends the chain, so the older history
            // cannot change the count and is not read; the last week is always read, as its restores are counted.
            // The missed day's whole calendar week must be read too: restores of its earlier days share the week's
            // budget with the later ones, so an unread one could let a later restore count that should not.
            let oldestDay = AstraStreak.dayNumber(last.timestamp)
            var day = today - 8
            while day > oldestDay && day >= firstDay {
                if !messagesDone(day) && !restored.contains(day) && !chatRestores.contains(day) && AstraStreak.week(day) > AstraStreak.week(oldestDay) {
                    unreadDay = oldestDay
                    break reading
                }
                day -= 1
            }
        }
        // At most restoresPerWeek restores count in a week, whoever sent them.
        var perWeek: [Int32: Int] = [:]
        for day in restored {
            perWeek[AstraStreak.week(day), default: 0] += 1
        }
        var acceptedChatRestores = Set<Int32>()
        for day in chatRestores.sorted() where !restored.contains(day) {
            let week = AstraStreak.week(day)
            if perWeek[week, default: 0] < AstraStreak.restoresPerWeek {
                perWeek[week, default: 0] += 1
                restored.insert(day)
                acceptedChatRestores.insert(day)
            }
        }
        let state = AstraStreak.state(today: today, startDay: startDay, mine: mine, theirs: theirs, restored: restored, finished: finished)
        // A restore is kept only when its whole week was read: the week's budget decides which ones count.
        if gap != nil {
            acceptedChatRestores = Set()
        } else if let unreadDay = unreadDay {
            acceptedChatRestores = acceptedChatRestores.filter { AstraStreak.week($0) > AstraStreak.week(unreadDay) }
        }
        let newDays = AstraStreakDays.newDays(today: today, firstDay: firstDay, messagesPerDay: AstraStreak.messagesPerDay, mine: mine, theirs: theirs, chatRestores: acceptedChatRestores, saved: savedDays, timeZone: timeZone)
        // A missed day above the gap ended the streak: what the gap holds cannot change the count. The missed day
        // must be of a later week than the gap's newest day, as restores of one week share its budget.
        if gap != nil, let oldestDay = oldestDayAboveGap {
            var day = today - 8
            while day > oldestDay && day >= firstDay {
                if !messagesDone(day) && !restored.contains(day) && AstraStreak.week(day) > AstraStreak.week(oldestDay) {
                    return AstraStreakCount(state: state, gap: nil, newDays: newDays, knownBreak: nil)
                }
                day -= 1
            }
        }
        var knownBreak: Int32?
        if gap == nil {
            var day = today - AstraStreakDays.recentDays
            while day >= firstDay && (messagesDone(day) || restored.contains(day)) {
                day -= 1
            }
            if day >= firstDay && day > (unreadDay ?? Int32.min) {
                knownBreak = day
            }
        }
        return AstraStreakCount(state: state, gap: gap, newDays: newDays, knownBreak: knownBreak)
    }

    /// The newest gap in the stored history of a chat that can hold messages of a streak started on `startDay`.
    private static func newestGap(transaction: Transaction, peerId: PeerId, startDay: Int32, skippedGaps: IndexSet) -> ClosedRange<Int32>? {
        let fromTimestamp = Int32(clamping: Int64(startDay) * 86400 - 2 * 86400)
        // Message ids of a chat grow with time, so only the gaps above the newest stored message older than the streak
        // can hold its days.
        let older = transaction.getMessages(
            peerId: peerId,
            namespace: Namespaces.Message.Cloud,
            from: MessageIndex(id: MessageId(peerId: peerId, namespace: Namespaces.Message.Cloud, id: Int32.max - 1), timestamp: fromTimestamp),
            includeFrom: false,
            to: MessageIndex.lowerBound(peerId: peerId, namespace: Namespaces.Message.Cloud),
            limit: 1
        )
        let floor = older.first?.id.id ?? 0
        let holes = transaction.getHoles(peerId: peerId, namespace: Namespaces.Message.Cloud).subtracting(skippedGaps)
        guard let range = holes.rangeView.last(where: { $0.upperBound - 1 > Int(floor) }) else {
            return nil
        }
        let lower = max(Int32(clamping: range.lowerBound), floor + 1)
        let upper = Int32(clamping: range.upperBound - 1)
        return lower <= upper ? lower ... upper : nil
    }

    /// The rules, on per-day counts. `finished` are the kept days that counted by their messages.
    public static func state(today: Int32, startDay: Int32, mine: [Int32: Int], theirs: [Int32: Int], restored: Set<Int32>, finished: Set<Int32> = Set()) -> AstraStreakState {
        func messagesDone(_ day: Int32) -> Bool {
            return finished.contains(day) || (mine[day] ?? 0) >= AstraStreak.messagesPerDay && (theirs[day] ?? 0) >= AstraStreak.messagesPerDay
        }
        func done(_ day: Int32) -> Bool {
            return day >= startDay && (messagesDone(day) || restored.contains(day))
        }
        func chain(endingAt day: Int32) -> Int {
            var count = 0
            var current = day
            while done(current) {
                count += 1
                current -= 1
            }
            return count
        }
        let todayDone = done(today)
        let count = chain(endingAt: todayDone ? today : today - 1)
        // Only restores of this streak count against the week's budget, not ones of an earlier streak with the person.
        let restoresUsed = restored.filter { $0 >= startDay && AstraStreak.week($0) == AstraStreak.week(today - 1) && !messagesDone($0) }.count
        let restoresLeft = max(0, AstraStreak.restoresPerWeek - restoresUsed)
        var restorableDay: Int32?
        var lostCount = 0
        var isOutOfRestores = false
        let yesterday = today - 1
        if !done(yesterday) && yesterday > startDay {
            let before = chain(endingAt: yesterday - 1)
            if before > 0 && restoresLeft > 0 {
                restorableDay = yesterday
                lostCount = before + (todayDone ? 1 : 0)
            } else if before > 0 {
                isOutOfRestores = true
            }
        }
        var lastBreak: AstraStreakBreak?
        let missedDay = (todayDone ? today : yesterday) - Int32(count)
        if missedDay < yesterday && missedDay >= today - AstraStreak.lateRestoreDays && missedDay > startDay {
            let countBefore = chain(endingAt: missedDay - 1)
            let usedThatWeek = restored.filter { $0 >= startDay && AstraStreak.week($0) == AstraStreak.week(missedDay) && !messagesDone($0) }.count
            lastBreak = AstraStreakBreak(day: missedDay, mine: mine[missedDay] ?? 0, theirs: theirs[missedDay] ?? 0, countBefore: countBefore, canRestore: countBefore > 0 && usedThatWeek < AstraStreak.restoresPerWeek)
        }
        return AstraStreakState(
            count: count,
            todayMine: mine[today] ?? 0,
            todayTheirs: theirs[today] ?? 0,
            todayDone: todayDone,
            restoresLeft: restoresLeft,
            restorableDay: restorableDay,
            lostCount: lostCount,
            today: today,
            startDay: startDay,
            lastBreak: lastBreak,
            isOutOfRestores: isOutOfRestores
        )
    }

    /// Counts the streak of an account's chat (for the app's modules, which do not use Postbox).
    ///
    /// The streak is counted from the messages stored on this device, so a chat whose recent history was never opened
    /// here (a new device, a fresh login) would count only the days it has. The gaps in the chat's history back to the
    /// streak's first day are loaded from the server, newest first, and the count grows as they come.
    public static func compute(account: Account, peerId: EnginePeer.Id, startDay: Int32, localRestores: Set<Int32>) -> Signal<AstraStreakState, NoError> {
        let store = AstraMessageStore.forAccount(account)
        return AstraStreak.compute(
            postbox: account.postbox,
            loadKey: "\(AstraStreak.cacheKey(accountPeerId: account.peerId, peerId: peerId)):\(startDay)",
            peerId: peerId,
            startDay: startDay,
            localRestores: localRestores,
            loadGap: { gap in
                let direction: MessageHistoryViewRelativeHoleDirection = .range(
                    start: MessageId(peerId: peerId, namespace: Namespaces.Message.Cloud, id: gap.upperBound),
                    end: MessageId(peerId: peerId, namespace: Namespaces.Message.Cloud, id: gap.lowerBound - 1)
                )
                return fetchMessageHistoryHole(accountPeerId: account.peerId, source: .network(account.network), postbox: account.postbox, peerInput: .direct(peerId: peerId, threadId: nil), namespace: Namespaces.Message.Cloud, direction: direction, space: .everywhere, count: 100)
                |> map { $0 != nil }
            },
            savedDays: store.streakDays(peerId: peerId),
            saveDays: { days in
                store.addStreakDays(peerId: peerId, days: days)
            }
        )
    }

    private static let loadLock = NSLock()
    /// When the history of a streak was last loaded to the end, by account, chat and start day.
    private static var lastLoad: [String: Double] = [:]
    /// The newest missed day before the recent ones, by the same key (`AstraStreakCount.knownBreak`). Only for this run
    /// of the app: a new one looks once more.
    private static var knownBreaks: [String: Int32] = [:]
    private static let loadInterval: Double = 5.0 * 60.0
    /// Pages of 100 messages loaded between two counts.
    static let pagesPerCount = 10
    /// Enough for 2000 messages a day over a hundred days; what is left is loaded after `loadInterval`.
    private static let maxPages = 2000

    /// `loadGap` asks the server for a page of the gap, newest first; false when it did not answer. `savedDays` are the finished
    /// days kept so far, and `saveDays` gets the ones to add.
    static func compute(postbox: Postbox, loadKey: String, peerId: PeerId, startDay: Int32, localRestores: Set<Int32>, loadGap: @escaping (ClosedRange<Int32>) -> Signal<Bool, NoError>, savedDays: Signal<[Int32: AstraStreakSavedDay], NoError> = .single([:]), saveDays: @escaping ([Int32: AstraStreakSavedDay]) -> Void = { _ in }) -> Signal<AstraStreakState, NoError> {
        let isDue: () -> Bool = {
            AstraStreak.loadLock.lock()
            defer {
                AstraStreak.loadLock.unlock()
            }
            guard let last = AstraStreak.lastLoad[loadKey] else {
                return true
            }
            return CFAbsoluteTimeGetCurrent() - last > AstraStreak.loadInterval
        }
        // Noted only once the load ended by itself. A load cut short (a new message in the chat starts the count
        // again) goes on at once from where it stopped, instead of leaving a short count for minutes.
        let finished: () -> Void = {
            AstraStreak.loadLock.lock()
            AstraStreak.lastLoad[loadKey] = CFAbsoluteTimeGetCurrent()
            AstraStreak.loadLock.unlock()
        }

        func pages(_ remaining: Int, skipped: IndexSet, previous: ClosedRange<Int32>?) -> Signal<(skipped: IndexSet, failed: Bool), NoError> {
            if remaining <= 0 {
                return .single((skipped, false))
            }
            return postbox.transaction { transaction -> ClosedRange<Int32>? in
                return AstraStreak.newestGap(transaction: transaction, peerId: peerId, startDay: startDay, skippedGaps: skipped)
            }
            |> mapToSignal { gap -> Signal<(skipped: IndexSet, failed: Bool), NoError> in
                guard let gap = gap else {
                    return .single((skipped, false))
                }
                if gap == previous {
                    // The server closed nothing of it: the older gaps are loaded without it.
                    var skipped = skipped
                    skipped.insert(integersIn: Int(gap.lowerBound) ... Int(gap.upperBound))
                    return pages(remaining - 1, skipped: skipped, previous: nil)
                }
                return loadGap(gap)
                |> take(1)
                |> mapToSignal { answered -> Signal<(skipped: IndexSet, failed: Bool), NoError> in
                    if !answered {
                        return .single((skipped, true))
                    }
                    return pages(remaining - 1, skipped: skipped, previous: gap)
                }
            }
        }

        func count(saved: [Int32: AstraStreakSavedDay], skipped: IndexSet) -> Signal<AstraStreakCount, NoError> {
            return deferred { () -> Signal<AstraStreakCount, NoError> in
                AstraStreak.loadLock.lock()
                let knownBreak = AstraStreak.knownBreaks[loadKey]
                AstraStreak.loadLock.unlock()
                return AstraStreak.count(postbox: postbox, peerId: peerId, startDay: startDay, localRestores: localRestores, savedDays: saved, knownBreak: knownBreak, skippedGaps: skipped)
            }
            |> beforeNext { count -> Void in
                AstraStreak.loadLock.lock()
                AstraStreak.knownBreaks[loadKey] = count.knownBreak
                AstraStreak.loadLock.unlock()
                if !count.newDays.isEmpty {
                    saveDays(count.newDays)
                }
            }
        }

        func step(_ remaining: Int, saved: [Int32: AstraStreakSavedDay], skipped: IndexSet, failed: Bool) -> Signal<AstraStreakState, NoError> {
            return count(saved: saved, skipped: skipped)
            |> mapToSignal { result -> Signal<AstraStreakState, NoError> in
                let state = result.state
                let saved = saved.merging(result.newDays, uniquingKeysWith: { current, _ in current })
                if result.gap == nil || failed || remaining <= 0 {
                    finished()
                    return .single(state)
                }
                var loadingState = state
                loadingState.isLoadingHistory = true
                return .single(loadingState) |> then(
                    pages(min(remaining, AstraStreak.pagesPerCount), skipped: skipped, previous: nil)
                    |> mapToSignal { result -> Signal<AstraStreakState, NoError> in
                        return step(remaining - AstraStreak.pagesPerCount, saved: saved, skipped: result.skipped, failed: result.failed)
                    }
                )
            }
        }

        return savedDays
        |> take(1)
        |> mapToSignal { saved -> Signal<AstraStreakState, NoError> in
            if isDue() {
                return step(AstraStreak.maxPages, saved: saved, skipped: IndexSet(), failed: false)
            } else {
                return count(saved: saved, skipped: IndexSet())
                |> map { $0.state }
            }
        }
    }

    /// The id of the newest message of each chat; changes when a chat gets a message.
    public static func topMessageIds(account: Account, peerIds: [EnginePeer.Id]) -> Signal<[EnginePeer.Id: Int32], NoError> {
        if peerIds.isEmpty {
            return .single([:])
        }
        let key: PostboxViewKey = .topChatMessage(peerIds: peerIds)
        return account.postbox.combinedView(keys: [key])
        |> map { views -> [EnginePeer.Id: Int32] in
            var result: [EnginePeer.Id: Int32] = [:]
            if let view = views.views[key] as? TopChatMessageView {
                for (peerId, message) in view.messages {
                    result[peerId] = message.id.id
                }
            }
            return result
        }
        |> distinctUntilChanged
    }

    // MARK: The values shown in the chat list

    private static let cache = Atomic<[String: AstraStreakState]>(value: [:])
    private static let updatesPipe = ValuePipe<Void>()

    private static func cacheKey(accountPeerId: PeerId, peerId: PeerId) -> String {
        return "\(accountPeerId.toInt64()):\(peerId.toInt64())"
    }

    public static func cached(accountPeerId: PeerId, peerId: PeerId) -> AstraStreakState? {
        return AstraStreak.cache.with { $0[AstraStreak.cacheKey(accountPeerId: accountPeerId, peerId: peerId)] }
    }

    public static func setCached(accountPeerId: PeerId, peerId: PeerId, state: AstraStreakState?) {
        let key = AstraStreak.cacheKey(accountPeerId: accountPeerId, peerId: peerId)
        var changed = false
        let _ = AstraStreak.cache.modify { cache in
            var cache = cache
            if cache[key] != state {
                changed = true
                cache[key] = state
            }
            return cache
        }
        if changed {
            AstraStreak.updatesPipe.putNext(Void())
            AstraMarks.changed()
        }
    }

    /// Fires when a shown value changes.
    public static var updates: Signal<Void, NoError> {
        return AstraStreak.updatesPipe.signal()
    }
}

// MARK: - Storage

extension AstraMessageStore {
    func createStreakTables() {
        self.execute("CREATE TABLE IF NOT EXISTS streaks (peer_id INTEGER PRIMARY KEY, start_day INTEGER NOT NULL)")
        self.execute("CREATE TABLE IF NOT EXISTS streak_restores (peer_id INTEGER NOT NULL, day INTEGER NOT NULL, PRIMARY KEY(peer_id, day))")
        self.execute("CREATE TABLE IF NOT EXISTS streak_days (peer_id INTEGER NOT NULL, day INTEGER NOT NULL, restored INTEGER NOT NULL, end_time INTEGER NOT NULL, PRIMARY KEY(peer_id, day))")
    }

    /// The finished days of a streak that counted (`AstraStreakSavedDay`).
    func streakDays(peerId: PeerId) -> Signal<[Int32: AstraStreakSavedDay], NoError> {
        return Signal { subscriber in
            self.queue.async {
                var result: [Int32: AstraStreakSavedDay] = [:]
                if let statement = self.prepare("SELECT day, restored, end_time FROM streak_days WHERE peer_id = ?") {
                    sqlite3_bind_int64(statement, 1, peerId.toInt64())
                    while sqlite3_step(statement) == SQLITE_ROW {
                        result[sqlite3_column_int(statement, 0)] = AstraStreakSavedDay(isRestored: sqlite3_column_int(statement, 1) != 0, end: sqlite3_column_int(statement, 2))
                    }
                    sqlite3_finalize(statement)
                }
                subscriber.putNext(result)
                subscriber.putCompletion()
            }
            return EmptyDisposable
        }
    }

    /// Keeps finished days. Nothing shown changes, so `changesPipe` stays quiet; and nothing is written for a streak
    /// that was turned off while it was being counted.
    func addStreakDays(peerId: PeerId, days: [Int32: AstraStreakSavedDay]) {
        self.queue.async {
            self.execute("BEGIN")
            for (day, savedDay) in days {
                if let statement = self.prepare("INSERT OR IGNORE INTO streak_days (peer_id, day, restored, end_time) SELECT ?, ?, ?, ? WHERE EXISTS (SELECT 1 FROM streaks WHERE peer_id = ?)") {
                    sqlite3_bind_int64(statement, 1, peerId.toInt64())
                    sqlite3_bind_int(statement, 2, day)
                    sqlite3_bind_int(statement, 3, savedDay.isRestored ? 1 : 0)
                    sqlite3_bind_int(statement, 4, savedDay.end)
                    sqlite3_bind_int64(statement, 5, peerId.toInt64())
                    sqlite3_step(statement)
                    sqlite3_finalize(statement)
                }
            }
            self.execute("COMMIT")
        }
    }

    /// The chats with a streak turned on, with the day each started; updates whenever the store changes.
    public func streaks() -> Signal<[PeerId: Int32], NoError> {
        let read: () -> Signal<[PeerId: Int32], NoError> = {
            return Signal { subscriber in
                self.queue.async {
                    var result: [PeerId: Int32] = [:]
                    if let statement = self.prepare("SELECT peer_id, start_day FROM streaks") {
                        while sqlite3_step(statement) == SQLITE_ROW {
                            result[PeerId(sqlite3_column_int64(statement, 0))] = sqlite3_column_int(statement, 1)
                        }
                        sqlite3_finalize(statement)
                    }
                    subscriber.putNext(result)
                    subscriber.putCompletion()
                }
                return EmptyDisposable
            }
        }
        // Saving a deleted message or an edit fires changesPipe; the start days rarely change, so only re-emit (and
        // re-run the per-streak compute downstream) when they actually do.
        return (read() |> then(self.changesPipe.signal() |> mapToSignal { _ in read() }))
        |> distinctUntilChanged
    }

    /// Turns a streak on (from `startDay`) or off (nil). Turning it off forgets its restores and kept days.
    public func setStreak(peerId: PeerId, startDay: Int32?) {
        self.queue.async {
            if let startDay = startDay {
                if let statement = self.prepare("INSERT OR IGNORE INTO streaks (peer_id, start_day) VALUES (?, ?)") {
                    sqlite3_bind_int64(statement, 1, peerId.toInt64())
                    sqlite3_bind_int(statement, 2, startDay)
                    sqlite3_step(statement)
                    sqlite3_finalize(statement)
                }
            } else {
                for sql in ["DELETE FROM streaks WHERE peer_id = ?", "DELETE FROM streak_restores WHERE peer_id = ?", "DELETE FROM streak_days WHERE peer_id = ?"] {
                    if let statement = self.prepare(sql) {
                        sqlite3_bind_int64(statement, 1, peerId.toInt64())
                        sqlite3_step(statement)
                        sqlite3_finalize(statement)
                    }
                }
            }
            self.changesPipe.putNext(Void())
        }
    }

    /// Turns a streak on with exactly `startDay`, replacing the start day it already has: the account's list from the
    /// streak bot decides it, so every device counts from the same day.
    public func setStreakStartDay(peerId: PeerId, startDay: Int32) {
        self.queue.async {
            if let statement = self.prepare("INSERT INTO streaks (peer_id, start_day) VALUES (?, ?) ON CONFLICT (peer_id) DO UPDATE SET start_day = excluded.start_day") {
                sqlite3_bind_int64(statement, 1, peerId.toInt64())
                sqlite3_bind_int(statement, 2, startDay)
                sqlite3_step(statement)
                sqlite3_finalize(statement)
            }
            self.changesPipe.putNext(Void())
        }
    }

    /// The days restored on this device (requests from the bot included).
    public func streakRestores(peerId: PeerId) -> Signal<Set<Int32>, NoError> {
        return Signal { subscriber in
            self.queue.async {
                var result = Set<Int32>()
                if let statement = self.prepare("SELECT day FROM streak_restores WHERE peer_id = ?") {
                    sqlite3_bind_int64(statement, 1, peerId.toInt64())
                    while sqlite3_step(statement) == SQLITE_ROW {
                        result.insert(sqlite3_column_int(statement, 0))
                    }
                    sqlite3_finalize(statement)
                }
                subscriber.putNext(result)
                subscriber.putCompletion()
            }
            return EmptyDisposable
        }
    }

    public func addStreakRestore(peerId: PeerId, day: Int32) {
        self.queue.async {
            if let statement = self.prepare("INSERT OR IGNORE INTO streak_restores (peer_id, day) VALUES (?, ?)") {
                sqlite3_bind_int64(statement, 1, peerId.toInt64())
                sqlite3_bind_int(statement, 2, day)
                sqlite3_step(statement)
                sqlite3_finalize(statement)
            }
            self.changesPipe.putNext(Void())
        }
    }
}
