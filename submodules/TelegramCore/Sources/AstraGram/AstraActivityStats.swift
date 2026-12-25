import Foundation
import Postbox

/// The user's own activity, counted on this device only and never sent anywhere: messages sent per account and per day,
/// and the time AstraGram was open per day. Days older than `keptDays` are dropped.
public enum AstraActivityStats {
    public struct Day: Codable, Equatable {
        public var openSeconds: Double = 0
        /// Messages sent, by account peer id.
        public var sent: [String: Int] = [:]

        public init() {
        }
    }

    static let keptDays = 60
    private static let storageKey = "astragram.activityStats"
    private static let queue = DispatchQueue(label: "org.astragram.ActivityStats")

    public static func dayKey(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd"
        return formatter.string(from: date)
    }

    private static func load() -> [String: Day] {
        guard let data = UserDefaults.standard.data(forKey: AstraActivityStats.storageKey), let days = try? JSONDecoder().decode([String: Day].self, from: data) else {
            return [:]
        }
        return days
    }

    private static func modify(_ f: (inout [String: Day]) -> Void) {
        AstraActivityStats.queue.sync {
            var days = AstraActivityStats.load()
            f(&days)
            if days.count > AstraActivityStats.keptDays {
                for key in days.keys.sorted().prefix(days.count - AstraActivityStats.keptDays) {
                    days[key] = nil
                }
            }
            if let data = try? JSONEncoder().encode(days) {
                UserDefaults.standard.set(data, forKey: AstraActivityStats.storageKey)
            }
        }
    }

    /// The stored days, by "yyyy-MM-dd".
    public static func days() -> [String: Day] {
        return AstraActivityStats.queue.sync { AstraActivityStats.load() }
    }

    static func noteSent(accountPeerId: PeerId, count: Int) {
        if count <= 0 {
            return
        }
        let key = AstraActivityStats.dayKey(Date())
        let account = "\(accountPeerId.toInt64())"
        AstraActivityStats.modify { days in
            var day = days[key] ?? Day()
            day.sent[account, default: 0] += count
            days[key] = day
        }
    }

    /// Adds time AstraGram was open, from `start` to `end`, split at midnight.
    public static func noteOpen(from start: Date, to end: Date) {
        guard end > start, end.timeIntervalSince(start) < 24 * 60 * 60 else {
            return
        }
        AstraActivityStats.modify { days in
            for (from, until) in AstraActivityStats.splitAtMidnight(from: start, to: end, calendar: Calendar.current) {
                let key = AstraActivityStats.dayKey(from)
                var day = days[key] ?? Day()
                day.openSeconds += until.timeIntervalSince(from)
                days[key] = day
            }
        }
    }

    /// The parts of `start ..< end` that lie in one day each. A day is not always 24 hours long: on the 25-hour day the
    /// clocks go back, "midnight + 24 h" is 23:00 of the same day.
    static func splitAtMidnight(from start: Date, to end: Date, calendar: Calendar) -> [(Date, Date)] {
        var result: [(Date, Date)] = []
        var from = start
        while from < end {
            var until = end
            if let nextDay = calendar.date(byAdding: .day, value: 1, to: calendar.startOfDay(for: from)) {
                let nextMidnight = calendar.startOfDay(for: nextDay)
                if nextMidnight > from {
                    until = min(end, nextMidnight)
                }
            }
            result.append((from, until))
            from = until
        }
        return result
    }

    public static func clear() {
        AstraActivityStats.queue.sync {
            UserDefaults.standard.removeObject(forKey: AstraActivityStats.storageKey)
        }
    }
}
