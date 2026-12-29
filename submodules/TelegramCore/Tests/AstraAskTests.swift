import XCTest
@testable import TelegramCore

final class AstraAskTests: XCTestCase {
    private func score(_ question: String, _ text: String, in title: String = "") -> Double {
        return AstraAskQuestion(question).inside(title: title).answer(in: text)?.score ?? 0.0
    }

    private func span(_ question: String, _ text: String, in title: String = "") -> String? {
        return AstraAskQuestion(question).inside(title: title).answer(in: text)?.span
    }

    func testNamesAreFoundInAnyCase() {
        let question = AstraAskQuestion("Когда у Вани день рождения?")
        XCTAssertTrue(question.isNamed("Ваня Петров"))
        XCTAssertFalse(question.isNamed("Ванесса"))
        XCTAssertFalse(question.isNamed("Рождественские скидки"))
        XCTAssertTrue(AstraAskQuestion("адрес Андрея").isNamed("Андрей"))
        XCTAssertTrue(AstraAskQuestion("что писала Оле").isNamed("Оля"))
        XCTAssertTrue(AstraAskQuestion("where does John live").isNamed("John Smith"))
    }

    func testBirthday() {
        let question = "Когда у Вани день рождения?"
        XCTAssertEqual(span(question, "у меня др 14 марта, приходи", in: "Ваня"), "14 марта")
        XCTAssertEqual(span(question, "Днюха 03.08, не забудь", in: "Ваня"), "03.08")
        XCTAssertGreaterThan(score(question, "у меня др 14 марта, приходи", in: "Ваня"), score(question, "подарок на день рождения купил?", in: "Ваня"))
        XCTAssertEqual(score(question, "купи хлеб 14 марта", in: "Ваня"), 0.0)
    }

    func testWish() {
        let question = AstraAskQuestion("когда у Вани день рождения")
        XCTAssertTrue(question.isWish("С днём рождения!!! 🎂"))
        XCTAssertTrue(question.isWish("Бро, с др тебя"))
        XCTAssertFalse(question.isWish("Скоро у меня день рождения"))
        XCTAssertFalse(question.isWish("С прошедшим днём рождения"))
        XCTAssertFalse(AstraAskQuestion("где адрес").isWish("С днём рождения"))
    }

    func testPlace() {
        XCTAssertEqual(span("где тот адрес?", "записывай: ул. Ленина 5, кв 12, код 34"), "ул. Ленина 5, кв 12")
        XCTAssertNotNil(span("где тот адрес?", "12 rue de Rivoli, Paris"))
        XCTAssertNotNil(span("what's the address", "Come to 221 Baker Street"))
        XCTAssertEqual(score("где тот адрес?", "я уже дома"), 0.0)
    }

    func testOtherShapes() {
        XCTAssertEqual(span("какой пароль от вайфая", "wifi пароль: kot12345"), "kot12345")
        XCTAssertEqual(span("какой пароль от вайфая", "пароль от вайфая kot12345"), "kot12345")
        XCTAssertEqual(span("какой пароль от вайфая", "пароль от нашего вайфая: kotik"), "kotik")
        XCTAssertEqual(span("какой пароль от вайфая", "вайфай дома kot12345, записывай"), "kot12345")
        XCTAssertNil(span("какой пароль от вайфая", "вайфай опять не работает"))
        XCTAssertEqual(span("what is the wifi password", "wifi password is hunter22"), "hunter22")
        XCTAssertEqual(span("номер телефона мастера", "мастер, вот его +33 6 12 34 56 78"), "+33 6 12 34 56 78")
        XCTAssertEqual(span("сколько стоит ремонт", "ремонт выйдет 350 евро"), "350 евро")
        XCTAssertEqual(span("во сколько встреча", "встреча в 19:30 у метро"), "19:30")
        XCTAssertEqual(span("ссылка на билеты", "билеты тут https://example.com/a?b=1"), "https://example.com/a?b=1")
    }

    func testEndingsDoNotMatter() {
        XCTAssertGreaterThan(score("что там с паспортом", "паспорта готовы"), 0.0)
        XCTAssertEqual(score("что там с паспортом", "купи хлеб"), 0.0)
    }

    func testTheQuestionItselfIsNoAnswer() {
        XCTAssertEqual(score("когда концерт", "Когда концерт?"), 0.0)
        XCTAssertGreaterThan(score("когда концерт", "концерт 5 мая"), score("когда концерт", "а концерт когда вообще?"))
    }

    func testQueries() {
        XCTAssertEqual(AstraAskQuestion("Когда у Вани день рождения?").inside(title: "Ваня").queries.first, "день рождения")
        XCTAssertTrue(AstraAskQuestion("где тот адрес?").queries.contains("адрес"))
        XCTAssertLessThanOrEqual(AstraAskQuestion("какой пароль от вайфая в новой квартире у бабушки на даче").queries.count, 6)
        XCTAssertTrue(AstraAskQuestion("").isEmpty)
        XCTAssertTrue(AstraAskQuestion("а что").isEmpty)
    }
}
