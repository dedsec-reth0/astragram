import XCTest
@testable import TelegramCore

final class AstraDoubleBottomTests: XCTestCase {
    func testTextComesBackWithEverySalt() {
        for secret in ["Встречаемся в 9 у моста", "Meet me at 9", "Ключ под ковриком 🔑", "ё№«»…—", "a", "строка\nи ещё одна"] {
            for salt in UInt8.min ... UInt8.max {
                let tail = AstraDoubleBottom.tail(secret: secret, salt: salt) ?? ""
                XCTAssertEqual(AstraDoubleBottom.secret(in: "купи хлеб" + tail), secret)
            }
        }
    }

    func testOnlyTheCoverIsVisible() {
        let tail = AstraDoubleBottom.tail(secret: "секрет") ?? ""
        XCTAssertFalse(tail.isEmpty)
        XCTAssertEqual(AstraDoubleBottom.visible("купи хлеб" + tail), "купи хлеб")
        // One more character on the screen would show.
        XCTAssertEqual(("купи хлеб" + tail).count, "купи хлеб".count)
    }

    func testEditedMessageKeepsIt() {
        let tail = AstraDoubleBottom.tail(secret: "секрет") ?? ""
        XCTAssertEqual(AstraDoubleBottom.secret(in: "купи хлеб" + tail + " и молоко"), "секрет")
    }

    func testOrdinaryTextHasNone() {
        for text in ["", "купи хлеб", "❤️ 👨‍👩‍👧 🏴󠁧󠁢󠁥󠁮󠁧󠁿", "葛\u{E0100}城市", "\u{E0101}\u{E0100}\u{E0100}\u{E0100}\u{E0100}\u{E0100}"] {
            XCTAssertNil(AstraDoubleBottom.secret(in: text))
            XCTAssertEqual(AstraDoubleBottom.visible(text), text)
        }
    }

    func testCutTextIsNotRead() {
        let tail = AstraDoubleBottom.tail(secret: "Встречаемся в 9 у моста") ?? ""
        XCTAssertNil(AstraDoubleBottom.secret(in: "купи хлеб" + String(String.UnicodeScalarView(tail.unicodeScalars.dropLast(3)))))
    }

    func testLength() {
        XCTAssertNil(AstraDoubleBottom.tail(secret: " \n"))
        let long = AstraDoubleBottom.tail(secret: String(repeating: "Привет ", count: 215)) ?? ""
        XCTAssertTrue(AstraDoubleBottom.fits(cover: "купи хлеб", tail: long))
        let tooLong = AstraDoubleBottom.tail(secret: String(repeating: "Привет ", count: 400)) ?? ""
        XCTAssertFalse(AstraDoubleBottom.fits(cover: "купи хлеб", tail: tooLong))
    }
}
