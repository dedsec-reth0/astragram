import XCTest
@testable import TelegramCore

/// AstraGram gifts as they are drawn: a worn one beside a name, and the chat card of a given one.
final class AstraGiftDisplayTests: XCTestCase {
    private let own = PeerEmojiStatus(content: .emoji(fileId: 1), expirationDate: nil)
    private let gift = PeerEmojiStatus(content: .emoji(fileId: 2), expirationDate: nil)
    private let otherGift = PeerEmojiStatus(content: .emoji(fileId: 3), expirationDate: nil)

    func testWearingKeepsTelegramsStatus() {
        XCTAssertEqual(AstraWornGifts.redraw(stored: self.own, new: self.gift, previous: nil, shown: nil), .wear(self.gift, keepsStored: true))
        XCTAssertEqual(AstraWornGifts.redraw(stored: nil, new: self.gift, previous: nil, shown: nil), .wear(self.gift, keepsStored: true))
        XCTAssertEqual(AstraWornGifts.redraw(stored: self.gift, new: self.gift, previous: nil, shown: nil), .keep)
    }

    /// A gift's own status is never kept as the one Telegram sent.
    func testSwitchingGifts() {
        XCTAssertEqual(AstraWornGifts.redraw(stored: self.gift, new: self.otherGift, previous: self.gift, shown: nil), .wear(self.otherGift, keepsStored: false))
        XCTAssertEqual(AstraWornGifts.redraw(stored: self.gift, new: self.otherGift, previous: nil, shown: self.gift), .wear(self.otherGift, keepsStored: false))
    }

    /// The second account of a device takes the gift off too, after the first one did (nothing is `shown` any more).
    func testTakingOffInEachAccount() {
        XCTAssertEqual(AstraWornGifts.redraw(stored: self.gift, new: nil, previous: self.gift, shown: self.gift), .takeOff)
        XCTAssertEqual(AstraWornGifts.redraw(stored: self.gift, new: nil, previous: self.gift, shown: nil), .takeOff)
        // Telegram sent another status meanwhile.
        XCTAssertEqual(AstraWornGifts.redraw(stored: self.own, new: nil, previous: self.gift, shown: self.gift), .keep)
        XCTAssertEqual(AstraWornGifts.redraw(stored: nil, new: nil, previous: nil, shown: nil), .keep)
    }

    /// The card always says that it is an AstraGram gift, with the giver's words too.
    func testCardText() {
        for isRussian in [true, false] {
            let note = AstraGiftMessage.cardText(caption: "", isRussian: isRussian)
            XCTAssertTrue(note.contains("AstraGram"))
            XCTAssertEqual(AstraGiftMessage.cardText(caption: "Hi", isRussian: isRussian), "Hi\n\n\(note)")
            for text in [note, AstraGiftMessage.serviceText(isRussian: isRussian)] {
                XCTAssertFalse(text.lowercased().contains("визуал"))
                XCTAssertFalse(text.lowercased().contains("visual"))
            }
        }
    }
}
