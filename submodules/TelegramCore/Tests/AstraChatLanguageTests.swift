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

    func testRussianSlangIsNeverAppliedToOtherCyrillicLanguages() {
        // Bulgarian «че» is "that", not Russian «что».
        let bulgarian = "Мисля, че е добре"
        XCTAssertFalse(AstraChatLanguage.isRussian(bulgarian))
        XCTAssertEqual(AstraChatLanguage.expanded(bulgarian, to: "en"), bulgarian)
        XCTAssertFalse(AstraChatLanguage.isInformal(bulgarian))
        XCTAssertEqual(AstraChatLanguage.expanded("Казах ти, че съм зает", to: "en"), "Казах ти, че съм зает")
        // The chat's detected language wins over the text itself.
        XCTAssertEqual(AstraChatLanguage.expanded("че", to: "en", fromLang: "bg"), "че")
        XCTAssertNil(AstraChatLanguage.shortReply("Че?", to: "en", fromLang: "bg"))
        XCTAssertNil(AstraChatLanguage.shortReply("хз", to: "en", fromLang: "uk"))
        XCTAssertFalse(AstraChatLanguage.isRussian("Це норм, дійсно"))
        // Russian keeps working, with or without a detected language.
        XCTAssertTrue(AstraChatLanguage.isRussian("чё щас"))
        XCTAssertTrue(AstraChatLanguage.isRussian("Объявление"))
        XCTAssertEqual(AstraChatLanguage.expanded("че делаешь", to: "en"), "что делаешь")
        XCTAssertEqual(AstraChatLanguage.expanded("че делаешь", to: "en", fromLang: "ru"), "что делаешь")
        XCTAssertEqual(AstraChatLanguage.shortReply("Че?", to: "en"), "What?")
        XCTAssertTrue(AstraChatLanguage.isInformal("че делаешь"))
        // Latin slang does not depend on the Cyrillic check.
        XCTAssertTrue(AstraChatLanguage.isInformal("wtf", fromLang: "bg"))
        XCTAssertEqual(AstraChatLanguage.shortReply("WTF", to: "ru", fromLang: "en"), "КАКОГО ХУЯ")
    }
}

