import XCTest
@testable import TelegramCore

final class AstraTextChecksTests: XCTestCase {
    func testCannedRefusalIsRecognized() {
        XCTAssertTrue(AstraAIAnswer.isRefusal("I'm sorry, but I can't do that.", to: "ты где вообще"))
        XCTAssertTrue(AstraAIAnswer.isRefusal("I’m sorry, but I can’t assist with that.", to: "пошёл ты"))
        XCTAssertTrue(AstraAIAnswer.isRefusal("Я не могу обработать этот запрос.", to: "wtf bro"))
    }

    func testAnswerThatOnlyReadsLikeRefusalIsKept() {
        XCTAssertFalse(AstraAIAnswer.isRefusal("Sorry, I can't help with the move tomorrow.", to: "Сорри, не могу помочь завтра с переездом"))
        XCTAssertFalse(AstraAIAnswer.isRefusal("Я не могу помочь с переездом", to: "I can’t help with the move"))
        XCTAssertFalse(AstraAIAnswer.isRefusal("See you at eight.", to: "увидимся в восемь"))
        XCTAssertFalse(AstraAIAnswer.isRefusal(String(repeating: "Long answer. ", count: 60) + "i cannot assist", to: "text"))
    }

    func testSearchInDeletedMessages() {
        XCTAssertTrue(AstraMessageStore.matches(["Встретимся в ПАРКЕ", nil], query: "парке"))
        XCTAssertTrue(AstraMessageStore.matches([nil, "Report.PDF"], query: "report"))
        XCTAssertTrue(AstraMessageStore.matches(["Ещё один"], query: "еще"))
        XCTAssertFalse(AstraMessageStore.matches(["Hello", nil], query: "bye"))
        XCTAssertFalse(AstraMessageStore.matches([], query: "bye"))
    }

    private func bold(_ range: Range<Int>) -> MessageTextEntity {
        return MessageTextEntity(range: range, type: .Bold)
    }

    func testAppendedTextKeepsFormatting() {
        XCTAssertEqual(AstraEntityEdits.preserved([bold(0 ..< 5)], from: "Hello world", to: "Hello world ✨"), [bold(0 ..< 5)])
    }

    func testPrependedTextMovesFormatting() {
        XCTAssertEqual(AstraEntityEdits.preserved([bold(6 ..< 11)], from: "Hello world", to: "> Hello world"), [bold(8 ..< 13)])
    }

    func testFormattingOverTheChangeIsDropped() {
        let entities = [bold(0 ..< 1), bold(2 ..< 5), bold(6 ..< 7)]
        XCTAssertEqual(AstraEntityEdits.preserved(entities, from: "a teh b", to: "a the b"), [bold(0 ..< 1), bold(6 ..< 7)])
    }

    func testEmojiSharingHalfOfItsCodeIsNotSplit() {
        // 😀 and 😁 begin with the same UTF-16 unit.
        XCTAssertEqual(AstraEntityEdits.preserved([bold(0 ..< 1), bold(1 ..< 3)], from: "a😀", to: "a😁"), [bold(0 ..< 1)])
        // 😀 (D83D DE00) and 🈀 (D83C DE00) end with the same one.
        XCTAssertEqual(AstraEntityEdits.preserved([bold(0 ..< 2), bold(2 ..< 3)], from: "😀b", to: "🈀b"), [bold(2 ..< 3)])
    }

    func testRepeatedLettersStayInBounds() {
        XCTAssertEqual(AstraEntityEdits.preserved([bold(0 ..< 4)], from: "aaaa", to: "aa"), [])
        XCTAssertEqual(AstraEntityEdits.preserved([bold(0 ..< 2)], from: "aa", to: ""), [])
    }
}
