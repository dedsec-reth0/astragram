import XCTest
@testable import TranslateUI

/// The detection the News feed uses; the chats' own stays as it was.
final class TranslationLanguageDetectionTests: XCTestCase {
    // Short Russian replies the recognizer takes for Bulgarian, Kazakh or Ukrainian (0.5-0.9 on its own).
    private let shortRussian = ["Да", "Ага", "Норм", "Привет", "Го", "Супер", "Канал", "Стрим", "Проект", "Завтра", "Мем", "Кек", "Ору", "Пон", "Ясно"]

    func testLettersRuleOutLanguagesThatCannotWriteThem() {
        let russian = ruledOutCyrillicLanguages(sample: "Это очень интересная новость про выборы")
        XCTAssertTrue(russian.isSuperset(of: ["uk", "bg", "be", "kk"]))
        XCTAssertFalse(russian.contains("ru"))
        // One quoted Russian word in a longer Ukrainian text does not rule Ukrainian out.
        let ukrainian = ruledOutCyrillicLanguages(sample: "Сьогодні ми говорили про те що буде далі і всі погодилися що треба чекати ще тиждень а він сказав вы")
        XCTAssertFalse(ukrainian.contains("uk"))
    }

    func testSampleLeavesOutWhatIsNotLanguage() {
        XCTAssertEqual(translationLanguageSample(text: "Привет 👋 @user смотри https://x.com/a?b=1 и t.me/chan/12, м'ята! 123"), "Привет смотри и м'ята")
    }

    func testSampleRemovesEntitiesByUTF16Ranges() {
        let text = "😀😀 Привет https://a.b"
        let link = (text as NSString).range(of: "https://a.b")
        XCTAssertEqual(translationLanguageSample(text: text, removing: [link.location ..< link.location + link.length]), "Привет")
    }

    func testChatOfShortRussianRepliesIsRussian() {
        let samples = self.shortRussian.map { translationLanguageHypotheses(text: $0) }
        XCTAssertEqual(aggregatedTranslationLanguage(samples, supported: Set(supportedTranslationLanguages), userLanguages: ["ru"]), "ru")
    }

    func testLongMessagesOutweighShortOnes() {
        let samples = (self.shortRussian + ["Сәлем, қалайсың? Ертең кездесеміз ба?", "Рахмет, бәрі жақсы, мен үйге келдім"]).map { translationLanguageHypotheses(text: $0) }
        XCTAssertEqual(aggregatedTranslationLanguage(samples, supported: Set(supportedTranslationLanguages), userLanguages: ["ru"]), "kk")
    }

    func testShortConfusionResolvesOnlyWithinAGroup() {
        XCTAssertEqual(translationLanguageResolvingShortConfusion("bg", userLanguages: ["ru", "en"]), "ru")
        XCTAssertEqual(translationLanguageResolvingShortConfusion("es", userLanguages: ["ru", "en"]), "es")
        XCTAssertEqual(translationLanguageResolvingShortConfusion("bg", userLanguages: ["en"]), "bg")
    }
}
