import Foundation

/// Word suggestions for the AstraGram keyboard from its own frequency lists (`AstraKeyboardWordLists`), for languages
/// where iOS has no completion data.
enum AstraKeyboardWords {
    private static var cache: [String: [String]] = [:]
    private static var lowerCache: [String: [String]] = [:]

    private static func lowered(_ words: [String]) -> [String] {
        let key = words.first.map { "\($0)\(words.count)" } ?? ""
        if let cached = lowerCache[key] {
            return cached
        }
        let lower = words.map { $0.lowercased() }
        lowerCache[key] = lower
        return lower
    }

    /// The language's words, most common first; empty when there is no list for it.
    static func words(for language: String) -> [String] {
        if let cached = cache[language] {
            return cached
        }
        let words = AstraKeyboardWordLists.lists[language].map { $0.split(separator: " ").map(String.init) } ?? []
        cache[language] = words
        return words
    }

    /// The most common words that start with what was typed (case ignored), the typed word itself left out.
    static func completions(of typed: String, in words: [String], limit: Int) -> [String] {
        let prefix = typed.lowercased()
        var result: [String] = []
        let lowerWords = self.lowered(words)
        for (index, lower) in lowerWords.enumerated() {
            let word = words[index]
            if lower.count > prefix.count && lower.hasPrefix(prefix) {
                result.append(word)
                if result.count >= limit {
                    break
                }
            }
        }
        return result
    }

    /// Likely intended words for a misspelled one: same first letter, one edit away (two for longer words), the
    /// closest and then the most common first. "превет" → "привет".
    static func corrections(of typed: String, in words: [String], limit: Int) -> [String] {
        let source = Array(typed.lowercased())
        guard let first = source.first, source.count >= 2 else {
            return []
        }
        let maxDistance = source.count >= 6 ? 2 : 1
        var byDistance: [[String]] = Array(repeating: [], count: maxDistance + 1)
        let lowerWords = self.lowered(words)
        for (index, lower) in lowerWords.enumerated() {
            guard lower.first == first else {
                continue
            }
            let word = words[index]
            let target = Array(lower)
            guard abs(target.count - source.count) <= maxDistance, target != source else {
                continue
            }
            if let distance = self.distance(source, target, limit: maxDistance) {
                byDistance[distance].append(word)
                if distance == 1 && byDistance[1].count >= limit {
                    break
                }
            }
        }
        return Array(byDistance.joined().prefix(limit))
    }

    /// Edit distance with adjacent swaps counted as one edit, or nil when it exceeds `limit`.
    private static func distance(_ a: [Character], _ b: [Character], limit: Int) -> Int? {
        let n = a.count
        let m = b.count
        var previous2 = [Int](repeating: 0, count: m + 1)
        var previous = Array(0 ... m)
        var current = [Int](repeating: 0, count: m + 1)
        for i in 1 ... n {
            current[0] = i
            var rowMin = current[0]
            for j in 1 ... m {
                let cost = a[i - 1] == b[j - 1] ? 0 : 1
                var value = min(previous[j] + 1, current[j - 1] + 1, previous[j - 1] + cost)
                if i > 1 && j > 1 && a[i - 1] == b[j - 2] && a[i - 2] == b[j - 1] {
                    value = min(value, previous2[j - 2] + 1)
                }
                current[j] = value
                rowMin = min(rowMin, value)
            }
            if rowMin > limit {
                return nil
            }
            previous2 = previous
            previous = current
        }
        let result = previous[m]
        return result <= limit ? result : nil
    }
}
