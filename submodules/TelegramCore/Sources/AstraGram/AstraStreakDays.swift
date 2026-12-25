import Foundation

/// A finished day of a streak, kept on this device once it counted.
///
/// A streak is counted from the stored messages, and those go: an auto-delete timer, a cleared history, a message
/// deleted a month later. A day that is over and counted stays counted. It is kept only when it counts from messages
/// that are still there for both people (and not before the day is over), so a message AstraGram kept after its
/// deletion still never makes a day by itself.
struct AstraStreakSavedDay: Equatable {
    /// The day counted through a restore, not through its messages.
    var isRestored: Bool
    /// The moment the day ended, in the time zone it was counted in.
    var end: Int32
}

/// The rules for the kept days, on plain values.
enum AstraStreakDays {
    /// Today and this many days before it are always counted from the messages: a missed day can be restored within a
    /// week, and a restore's message can come a day later in another time zone.
    static let recentDays: Int32 = 9

    static func dayNumber(_ timestamp: Int32, timeZone: TimeZone) -> Int32 {
        let offset = timeZone.secondsFromGMT(for: Date(timeIntervalSince1970: Double(timestamp)))
        let local = Int64(timestamp) + Int64(offset)
        return Int32(local >= 0 ? local / 86400 : (local - 86399) / 86400)
    }

    /// The moment a local day ends.
    static func end(ofDay day: Int32, timeZone: TimeZone) -> Int32 {
        let midnight = Int64(day + 1) * 86400
        let near = midnight - Int64(timeZone.secondsFromGMT(for: Date(timeIntervalSince1970: Double(midnight))))
        return Int32(clamping: midnight - Int64(timeZone.secondsFromGMT(for: Date(timeIntervalSince1970: Double(near)))))
    }

    /// The day a message belongs to. After a trip east, yesterday's evening falls on today by the new clock: messages
    /// that made a kept day stay in it, or they would count twice.
    static func countedDay(timestamp: Int32, saved: [Int32: AstraStreakSavedDay], timeZone: TimeZone) -> Int32 {
        let day = AstraStreakDays.dayNumber(timestamp, timeZone: timeZone)
        if let previous = saved[day - 1], timestamp < previous.end {
            return day - 1
        }
        return day
    }

    /// Whether the kept days say everything about the time before the recent days, so that only those are read:
    /// they go back to the streak's first day, or to a day already known to be missed (`knownBreak`).
    static func isSettled(today: Int32, firstDay: Int32, saved: [Int32: AstraStreakSavedDay], knownBreak: Int32?) -> Bool {
        if let knownBreak = knownBreak, knownBreak >= today - AstraStreakDays.recentDays {
            return true
        }
        var day = today - AstraStreakDays.recentDays - 1
        while day >= firstDay {
            if saved[day] == nil {
                return day == knownBreak
            }
            day -= 1
        }
        return true
    }

    /// The days to keep after a count: finished ones that counted and are not kept yet. `chatRestores` are the restores
    /// taken from the chat that counted (the ones made on this device are stored already).
    static func newDays(today: Int32, firstDay: Int32, messagesPerDay: Int, mine: [Int32: Int], theirs: [Int32: Int], chatRestores: Set<Int32>, saved: [Int32: AstraStreakSavedDay], timeZone: TimeZone) -> [Int32: AstraStreakSavedDay] {
        var result: [Int32: AstraStreakSavedDay] = [:]
        for (day, count) in mine where count >= messagesPerDay && (theirs[day] ?? 0) >= messagesPerDay {
            if day >= firstDay && day < today && saved[day] == nil {
                result[day] = AstraStreakSavedDay(isRestored: false, end: AstraStreakDays.end(ofDay: day, timeZone: timeZone))
            }
        }
        for day in chatRestores where day >= firstDay && day < today && saved[day] == nil && result[day] == nil {
            result[day] = AstraStreakSavedDay(isRestored: true, end: AstraStreakDays.end(ofDay: day, timeZone: timeZone))
        }
        return result
    }
}
