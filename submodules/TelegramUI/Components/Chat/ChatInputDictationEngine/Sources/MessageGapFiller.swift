import Foundation

/// AstraGram: finds the speech tinyasr's whole-file pass left out of a message's text and hears it again.
///
/// The pass sometimes writes nothing for seconds of clear speech in the middle or at the end of a recording (its beam
/// search settles on silence): a 27 s Russian clip lost 6 s, and 12 s once more silence followed it, while the same
/// stretch decoded alone is written in full. Very short messages came back empty the same way when their speech starts
/// or ends with the file. So the words' times are compared with the speech heard by energy (`SpeechTrim`), and each
/// stretch of speech without words is decoded again, with silence around it.
///
/// Measured on this pack (en-ru-uk, beam 4): 300 short spontaneous Russian clips (sova_rudevices), 24 empty → 8, words
/// lost 193 → 146; 20 podcast clips, 8 minutes, words lost 48 → 29 (56 → 27 with 1.5 s of silence after each).
/// Values only: `decode` runs tinyasr.
public enum MessageGapFiller {
    /// A stretch without words shorter than this (seconds) is a pause.
    public static let minimumGap = 1.0
    /// Seconds of speech, with `SpeechTrim`'s margins, a stretch needs.
    public static let minimumSpeech = 0.8
    /// Both, for a message nothing was written for.
    public static let minimumWhenEmpty = 0.3
    /// Silence put before and after what is decoded again (seconds).
    public static let padding = 0.5
    /// Seconds after the stretch decoded with it, so that its last word is whole.
    private static let trailingContext = 1.5
    /// At least this much audio (seconds) may be decoded again; a longer message, up to its own length.
    private static let minimumBudget = 60.0

    /// How a stretch is tried, in order, until its speech has words: the seconds before it decoded with it, and the beam
    /// (nil: the pass's own).
    private static let attempts: [(leadingContext: Double, beam: UInt32?)] = [(3.0, nil), (0.2, nil), (0.2, 1)]

    /// The stretches of `duration` seconds with speech and no words, in order.
    public static func gaps(words: [TinyASRWord], speech: [Range<Double>], duration: Double, minimumGap: Double = MessageGapFiller.minimumGap, minimumSpeech: Double = MessageGapFiller.minimumSpeech) -> [Range<Double>] {
        var result: [Range<Double>] = []
        var position = 0.0
        func check(until end: Double) {
            guard end - position >= minimumGap else {
                return
            }
            let heard = speech.reduce(0.0) { $0 + max(0.0, min($1.upperBound, end) - max($1.lowerBound, position)) }
            if heard >= minimumSpeech {
                result.append(position ..< end)
            }
        }
        for word in words {
            check(until: word.start)
            position = max(position, word.end)
        }
        check(until: duration)
        return result
    }

    /// `words` with what the stretches without words turn out to say. `decode`: the words of some audio with a beam (nil:
    /// the pass's own), timed from its start; nil when it is cancelled, which ends the search with what there is.
    public static func fill(words: [TinyASRWord], samples: [Float], sampleRate: Int, decode: ([Float], UInt32?) -> [TinyASRWord]?) -> [TinyASRWord] {
        let rate = Double(sampleRate)
        let duration = Double(samples.count) / rate
        let speech = SpeechTrim.keptRanges(of: samples).map { Double($0.lowerBound) / rate ..< Double($0.upperBound) / rate }
        let isEmpty = words.isEmpty
        let gaps = MessageGapFiller.gaps(words: words, speech: speech, duration: duration, minimumGap: isEmpty ? MessageGapFiller.minimumWhenEmpty : MessageGapFiller.minimumGap, minimumSpeech: isEmpty ? MessageGapFiller.minimumWhenEmpty : MessageGapFiller.minimumSpeech)
        var budget = max(MessageGapFiller.minimumBudget, duration)
        var result = words
        let silence = [Float](repeating: 0.0, count: Int(MessageGapFiller.padding * rate))
        for gap in gaps {
            var best: [TinyASRWord] = []
            var bestCovered = 0.0
            for attempt in MessageGapFiller.attempts {
                let from = max(0.0, gap.lowerBound - attempt.leadingContext)
                let to = min(duration, gap.upperBound + MessageGapFiller.trailingContext)
                guard budget >= to - from else {
                    break
                }
                budget -= to - from
                let first = min(samples.count, Int(from * rate))
                let last = min(samples.count, max(first, Int(to * rate)))
                guard let decoded = decode(silence + samples[first ..< last] + silence, attempt.beam) else {
                    return result
                }
                var found: [TinyASRWord] = []
                for var word in decoded where !word.text.isEmpty {
                    word.start = min(max(0.0, word.start - MessageGapFiller.padding) + from, duration)
                    word.end = min(max(0.0, word.end - MessageGapFiller.padding) + from, duration)
                    let middle = (word.start + word.end) / 2.0
                    // The words around the stretch are in the text already.
                    if middle > gap.lowerBound && middle < gap.upperBound {
                        word.start = max(word.start, gap.lowerBound)
                        word.end = min(word.end, gap.upperBound)
                        found.append(word)
                    }
                }
                let covered = found.reduce(0.0) { $0 + max(0.05, $1.end - $1.start) }
                if covered > bestCovered {
                    best = found
                    bestCovered = covered
                }
                if !found.isEmpty {
                    let edges = [TinyASRWord(text: "", start: 0.0, end: gap.lowerBound)] + found + [TinyASRWord(text: "", start: gap.upperBound, end: duration)]
                    if MessageGapFiller.gaps(words: edges, speech: speech, duration: duration).isEmpty {
                        break
                    }
                }
            }
            result = MessageGapFiller.insert(best, into: result, at: gap)
        }
        return result
    }

    /// `found` between the words before and after `gap`: a word repeated at either edge once, no "..." where the text goes
    /// on, and no capital the piece's own start gave it in the middle of a sentence.
    static func insert(_ found: [TinyASRWord], into words: [TinyASRWord], at gap: Range<Double>) -> [TinyASRWord] {
        let index = words.firstIndex(where: { $0.start >= gap.upperBound }) ?? words.count
        var before = Array(words[..<index])
        let after = Array(words[index...])
        var found = found
        while let first = found.first, let previous = before.last, MessageGapFiller.bare(first.text) == MessageGapFiller.bare(previous.text) {
            found.removeFirst()
        }
        while let last = found.last, let next = after.first, MessageGapFiller.bare(last.text) == MessageGapFiller.bare(next.text) {
            found.removeLast()
        }
        guard !found.isEmpty else {
            return words
        }
        if let previous = before.last {
            before[before.count - 1].text = MessageGapFiller.withoutEllipsis(previous.text)
            if let mark = before[before.count - 1].text.last, !".!?…".contains(mark) {
                let text = found[0].text
                let rest = text.dropFirst()
                // Not an abbreviation ("МГУ"), nor a lone letter (English "I").
                if !rest.isEmpty && String(rest) == rest.lowercased() {
                    found[0].text = text.prefix(1).lowercased() + rest
                }
            }
        }
        if !after.isEmpty {
            found[found.count - 1].text = MessageGapFiller.withoutEllipsis(found[found.count - 1].text)
        }
        return before + found + after
    }

    private static func withoutEllipsis(_ text: String) -> String {
        guard text.hasSuffix("..."), text.count > 3 else {
            return text
        }
        return String(text.dropLast(3))
    }

    private static func bare(_ text: String) -> String {
        return text.lowercased().trimmingCharacters(in: CharacterSet.alphanumerics.inverted)
    }
}
