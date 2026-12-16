import XCTest
@testable import TelegramCore

final class AstraChatLanguageTests: XCTestCase {
    func testShortRepliesKeepRegisterAndDecoration() {
        XCTAssertEqual(AstraChatLanguage.shortReply("🤔 WTF?!", to: "ru"), "🤔 КАКОГО ХУЯ?!")
        XCTAssertEqual(AstraChatLanguage.shortReply("Иди на хуй!", to: "en"), "Fuck off!")
        XCTAssertEqual(AstraChatLanguage.shortReply("хз", to: "fr"), "jsp")
        XCTAssertEqual(AstraChatLanguage.shortReply("I don’t give a fuck.", to: "ru"), "Мне похуй.")
        XCTAssertNil(AstraChatLanguage.shortReply("I was quoting WTF in a sentence.", to: "ru"))
        XCTAssertNil(AstraChatLanguage.shortReply("хз", to: "ru"))
    }

    func testContextExpansionLeavesLinksAndUsernamesIntact() {
        XCTAssertEqual(AstraChatLanguage.expanded("Кинь пж, спс!", to: "en"), "Кинь пожалуйста, спасибо!")
        XCTAssertEqual(AstraChatLanguage.expanded("idk yet", to: "ru"), "I don't know yet")
        for text in ["https://example.test/idk", "ask @idk", "www.example.test/wtf"] {
            XCTAssertEqual(AstraChatLanguage.expanded(text, to: "ru"), text)
        }
        XCTAssertEqual(AstraChatLanguage.expanded("чё щас", to: "ru"), "чё щас")
    }
}

