import XCTest
@testable import TelegramCore

/// The values a user makes up for their own profile (the triple tap menu).
final class AstraOwnProfileTests: XCTestCase {
    private func peer(_ id: Int64) -> EnginePeer.Id {
        return EnginePeer.Id(namespace: Namespaces.Peer.CloudUser, id: EnginePeer.Id.Id._internalFromInt64Value(id))
    }

    func testParsing() {
        XCTAssertEqual(AstraOwnProfile.parseStars("1 000 000"), 1_000_000)
        XCTAssertEqual(AstraOwnProfile.parseStars("0"), 0)
        for text in ["", "-5", "1.5", "abc", "1000000000000", "99999999999999999999"] {
            XCTAssertNil(AstraOwnProfile.parseStars(text), text)
        }
        XCTAssertEqual(AstraOwnProfile.parseGrams("12,5"), 12_500_000_000)
        XCTAssertEqual(AstraOwnProfile.parseGrams("0.000000001"), 1)
        XCTAssertEqual(AstraOwnProfile.parseGrams("999999999"), 999_999_999_000_000_000)
        for text in ["", ".", "5.", ".5", "1.2.3", "1.0000000001", "1000000000", "-1"] {
            XCTAssertNil(AstraOwnProfile.parseGrams(text), text)
        }
        XCTAssertEqual(AstraOwnProfile.parseRating("99"), 99)
        for text in ["", "0", "1000", "-1", "x"] {
            XCTAssertNil(AstraOwnProfile.parseRating(text), text)
        }
        XCTAssertEqual(AstraOwnProfile.parsePhone(" +7 000\n000 "), "+7 000 000")
        XCTAssertNil(AstraOwnProfile.parsePhone("  "))
        XCTAssertEqual(AstraOwnProfile.parsePhone(String(repeating: "1", count: 50))?.count, AstraOwnProfile.maxPhoneLength)
    }

    func testGramsTextReadsBack() {
        for value: Int64 in [0, 1, 1_000_000_000, 12_500_000_000, 999_999_999_999_999_999] {
            XCTAssertEqual(AstraOwnProfile.parseGrams(AstraOwnProfile.gramsText(value)), value)
        }
        XCTAssertEqual(AstraOwnProfile.gramsText(12_500_000_000), "12.5")
        XCTAssertEqual(AstraOwnProfile.gramsText(12_500_000_000, decimalSeparator: ","), "12,5")
    }

    /// A device that never set a rating must not take off the one another device set.
    func testRatingToSend() {
        let account = self.peer(987654322)
        XCTAssertTrue(AstraOwnProfile.ratingToSend(accountPeerId: account) == nil)
        AstraOwnProfile.update(accountPeerId: account, { $0.rating = 50 })
        XCTAssertTrue(AstraOwnProfile.ratingToSend(accountPeerId: account) == .some(50))
        AstraOwnProfile.update(accountPeerId: account, { $0.rating = nil })
        XCTAssertTrue(AstraOwnProfile.ratingToSend(accountPeerId: account) == .some(nil))
        AstraOwnProfile.noteRatingSent(nil, accountPeerId: account)
        XCTAssertTrue(AstraOwnProfile.ratingToSend(accountPeerId: account) == nil)
    }

    func testOthersRatings() {
        let account = self.peer(987654323)
        AstraOwnProfile.setOthersRatings([5: 10, 6: 0, 7: 5000], accountPeerId: account)
        defer {
            AstraOwnProfile.setOthersRatings([:], accountPeerId: account)
        }
        XCTAssertEqual(AstraOwnProfile.rating(peerId: self.peer(5), accountPeerId: account), 10)
        XCTAssertNil(AstraOwnProfile.rating(peerId: self.peer(6), accountPeerId: account))
        XCTAssertNil(AstraOwnProfile.rating(peerId: self.peer(7), accountPeerId: account))
        XCTAssertNil(AstraOwnProfile.rating(peerId: self.peer(5), accountPeerId: self.peer(987654324)))
        AstraOwnProfile.setOthersRating(nil, userId: 5, accountPeerId: account)
        XCTAssertNil(AstraOwnProfile.rating(peerId: self.peer(5), accountPeerId: account))
    }
}
