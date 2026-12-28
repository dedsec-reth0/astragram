import Foundation
import XCTest
@testable import ChatInputDictationEngine

/// AstraGram: the speech tinyasr's whole-file pass left out of a message, found and heard again.
final class MessageGapFillerTests: XCTestCase {
    private static let rate = 16000

    private func word(_ text: String, _ start: Double, _ end: Double) -> TinyASRWord {
        return TinyASRWord(text: text, start: start, end: end)
    }

    /// Quiet noise with a loud tone (what `SpeechTrim` keeps) in `loud`, seconds.
    private func audio(duration: Double, loud: [Range<Double>]) -> [Float] {
        return (0 ..< Int(duration * Double(MessageGapFillerTests.rate))).map { index in
            let time = Double(index) / Double(MessageGapFillerTests.rate)
            let amplitude = loud.contains(where: { $0.contains(time) }) ? 0.2 : 0.0005
            return Float(amplitude * sin(time * 2.0 * Double.pi * 300.0))
        }
    }

    func testAGapNeedsSpeechAndLength() {
        let words = [self.word("раз", 0.0, 1.0), self.word("два", 5.0, 6.0), self.word("три", 6.5, 7.0)]
        // 4 s without words that hold 3 s of speech, 0.5 s that is a pause, 3 s of silence at the end.
        XCTAssertEqual(MessageGapFiller.gaps(words: words, speech: [0.0 ..< 1.0, 1.5 ..< 4.5, 5.0 ..< 7.0], duration: 10.0), [1.0 ..< 5.0])
        XCTAssertEqual(MessageGapFiller.gaps(words: words, speech: [0.0 ..< 1.0, 5.0 ..< 7.0], duration: 10.0), [])
        // The end counts too, and so does a message without a word.
        XCTAssertEqual(MessageGapFiller.gaps(words: words, speech: [0.0 ..< 10.0], duration: 10.0), [1.0 ..< 5.0, 7.0 ..< 10.0])
        XCTAssertEqual(MessageGapFiller.gaps(words: [], speech: [1.0 ..< 2.0], duration: 3.0), [0.0 ..< 3.0])
    }

    func testTheSpeechLeftOutIsWritten() {
        // Quiet for more than a tenth of it: `SpeechTrim` takes the 10th-percentile level for silence.
        let samples = self.audio(duration: 13.0, loud: [0.5 ..< 11.5])
        let words = [self.word("Сначала", 0.5, 1.5), self.word("говорили", 1.5, 3.0), self.word("закончили.", 9.0, 11.5)]
        var pieces: [Int] = []
        let result = MessageGapFiller.fill(words: words, samples: samples, sampleRate: MessageGapFillerTests.rate, decode: { piece, _ in
            pieces.append(piece.count)
            // From 0 s (3 s before the gap), after half a second of silence.
            return [self.word("Говорили", 2.0, 3.5), self.word("Потом", 3.6, 5.5), self.word("долго...", 5.5, 9.4), self.word("закончили", 9.5, 11.0)]
        })
        XCTAssertEqual(TinyASRWord.joinedText(result), "Сначала говорили потом долго закончили.")
        XCTAssertEqual(result.map(\.start), result.map(\.start).sorted())
        XCTAssertEqual(result[2].start, 3.1, accuracy: 0.01)
        // One attempt is enough: 0 s to 10.5 s with half a second of silence on each side.
        XCTAssertEqual(pieces, [Int(11.5 * Double(MessageGapFillerTests.rate))])
    }

    /// A stretch still without words is tried without what came before it, then with the narrowest beam.
    func testAnEmptyStretchIsTriedThreeWays() {
        let samples = self.audio(duration: 6.0, loud: [0.5 ..< 5.5])
        var beams: [UInt32?] = []
        let result = MessageGapFiller.fill(words: [], samples: samples, sampleRate: MessageGapFillerTests.rate, decode: { _, beam in
            beams.append(beam)
            return beam == 1 ? [self.word("Привет.", 1.0, 6.0)] : []
        })
        XCTAssertEqual(beams, [nil, nil, 1])
        XCTAssertEqual(TinyASRWord.joinedText(result), "Привет.")
    }

    func testAMessageWithAllItsWordsIsNotHeardAgain() {
        let samples = self.audio(duration: 4.0, loud: [0.5 ..< 3.5])
        let words = [self.word("Всё", 0.5, 2.0), self.word("на", 2.0, 2.4), self.word("месте.", 2.4, 3.5)]
        let result = MessageGapFiller.fill(words: words, samples: samples, sampleRate: MessageGapFillerTests.rate, decode: { _, _ in
            XCTFail("nothing is missing")
            return []
        })
        XCTAssertEqual(result, words)
    }

    func testCancellingKeepsTheWords() {
        let samples = self.audio(duration: 8.0, loud: [0.5 ..< 7.5])
        let words = [self.word("Начало", 0.5, 1.5)]
        XCTAssertEqual(MessageGapFiller.fill(words: words, samples: samples, sampleRate: MessageGapFillerTests.rate, decode: { _, _ in nil }), words)
    }

    func testTheEdgesReadOn() {
        let gap = 2.0 ..< 4.0
        func text(_ before: String, _ found: [String], _ after: String?) -> String {
            let words = [self.word(before, 1.0, 2.0)] + (after.map { [self.word($0, 4.0, 5.0)] } ?? [])
            return TinyASRWord.joinedText(MessageGapFiller.insert(found.map { self.word($0, 2.5, 3.0) }, into: words, at: gap))
        }
        XCTAssertEqual(text("учится", ["Учится", "В", "МГУ..."], "сейчас"), "учится В МГУ сейчас")
        XCTAssertEqual(text("учится", ["МГУ"], "сейчас"), "учится МГУ сейчас")
        XCTAssertEqual(text("Всё.", ["Потом", "сейчас,"], "сейчас"), "Всё. Потом сейчас")
        // At the very end the pass's "..." moves with the end.
        XCTAssertEqual(text("дальше...", ["Больше..."], nil), "дальше больше...")
        XCTAssertEqual(text("раз", ["раз"], nil), "раз")
    }

    // MARK: - The language

    private let enru = TinyASRPack(name: "en-ru-uk", languages: ["en", "ru", "uk"])

    func testTheOwnLanguageCountsMore() {
        // What tinylid says of a short Russian phrase.
        let short = MessageTranscriber.weighted(["uk": 0.63, "ru": 0.30, "bg": 0.07], ownLanguages: ["ru", "en"], weight: 10.0)
        XCTAssertEqual(short.values.reduce(0.0, +), 1.0, accuracy: 0.0001)
        XCTAssertGreaterThan(short["ru"] ?? 0.0, 0.60)
        // Clear Ukrainian stays Ukrainian.
        let clear = MessageTranscriber.weighted(["uk": 0.97, "ru": 0.03], ownLanguages: ["ru", "en"], weight: 10.0)
        XCTAssertGreaterThan(clear["uk"] ?? 0.0, 0.60)
        let scores = ["uk": 0.63, "ru": 0.37]
        XCTAssertEqual(MessageTranscriber.weighted(scores, ownLanguages: [], weight: 10.0), scores)
        XCTAssertEqual(MessageTranscriber.weighted(scores, ownLanguages: ["other"], weight: 10.0), scores)
    }

    /// With no verdict (little speech, no tinylid yet) a message starts in the person's language, not the model's first.
    func testAMessageWithNoVerdictStartsInTheOwnLanguage() {
        let routing = MessageTranscriber.routing(packs: [self.enru], downloaded: [self.enru], candidates: ["ru", "en"])
        XCTAssertEqual(MessageTranscriber.decide(scores: nil, speechSeconds: 0.3, routing: routing, sureBar: 0.60), MessageTranscriber.Route(route: .pack(self.enru, languages: ["ru"]), server: nil))
    }
}
