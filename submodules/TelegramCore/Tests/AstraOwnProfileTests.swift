import XCTest
@testable import TelegramCore

/// The values a user makes up for their own profile (the triple tap menu).
final class AstraOwnProfileTests: XCTestCase {
    private func peer(_ id: Int64) -> EnginePeer.Id {
        return EnginePeer.Id(namespace: Namespaces.Peer.CloudUser, id: EnginePeer.Id.Id._internalFromInt64Value(id))
    }

    /// One's own made-up values carry no mark unless asked for; other people's do unless turned off.
    func testMarkDefaults() throws {
        XCTAssertFalse(AstraGramSettingsValues.default.showOwnVisualMarks)
        XCTAssertTrue(AstraGramSettingsValues.default.showOthersVisualMarks)
        // Settings saved before the two existed.
        var stored = try XCTUnwrap(JSONSerialization.jsonObject(with: JSONEncoder().encode(AstraGramSettingsValues.default)) as? [String: Any])
        stored["showOwnVisualMarks"] = nil
        stored["showOthersVisualMarks"] = nil
        let decoded = try JSONDecoder().decode(AstraGramSettingsValues.self, from: JSONSerialization.data(withJSONObject: stored))
        XCTAssertFalse(decoded.showOwnVisualMarks)
        XCTAssertTrue(decoded.showOthersVisualMarks)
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

    func testProgressChannelAndNumber() {
        XCTAssertEqual(AstraOwnProfile.parseProgress("62711/90000")?.points, 62711)
        XCTAssertEqual(AstraOwnProfile.parseProgress("62 711 / 90 000")?.next, 90000)
        for text in ["", "5", "5/5", "6/5", "1/2/3", "a/5"] {
            XCTAssertNil(AstraOwnProfile.parseProgress(text), text)
        }
        for text in ["@durov", "durov", "https://t.me/durov", "t.me/durov/12", "https://t.me/durov?boost"] {
            XCTAssertEqual(AstraOwnProfile.parseChannel(text), "durov", text)
        }
        XCTAssertNil(AstraOwnProfile.parseChannel("https://t.me/+abc"))
        XCTAssertNil(AstraOwnProfile.parseChannel(""))
        XCTAssertEqual(AstraOwnProfile.parseGiftNumber("#777"), 777)
        XCTAssertEqual(AstraOwnProfile.parseGiftNumber("1000000"), 1_000_000)
        for text in ["0", "1000001", "#", "-1"] {
            XCTAssertNil(AstraOwnProfile.parseGiftNumber(text), text)
        }
        XCTAssertEqual([1, 77, 777, 7777].map { AstraOwnProfile.giftNumberPrice($0) }, [10_000, 5_000, 2_500, 500])
    }

    /// A price always names AstraGram, and the user's progress is drawn as typed.
    func testPriceAndProgress() {
        XCTAssertEqual(AstraOwnProfile.priceText(4_100_000_000_000, groupingSeparator: " ", decimalSeparator: ","), "4 100 TON · AstraGram")
        XCTAssertEqual(AstraOwnProfile.groupedGramsText(1_234_567_500_000_000, groupingSeparator: " ", decimalSeparator: ","), "1 234 567,5")
        XCTAssertEqual(AstraOwnProfile.groupedGramsText(100_000_000_000, groupingSeparator: " ", decimalSeparator: ","), "100")
        let rating = AstraOwnProfile.starRating(level: 5, progress: (62711, 90000))
        XCTAssertEqual(rating.stars, 62711)
        XCTAssertEqual(rating.nextLevelStars, 90000)
    }

    func testCheckStyleIsSharedOnlyWithACheck() {
        var values = AstraOwnProfileValues()
        values.checkStyle = "crown"
        XCTAssertNil(values.shared.checkStyle)
        values.isChecked = true
        XCTAssertEqual(values.shared.checkStyle, "crown")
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

    func testUsernames() {
        XCTAssertEqual(AstraOwnProfile.parseUsernames("@monk, Astra_1  monk"), ["monk", "Astra_1"])
        for text in ["", "abc", "1abcd", "имя_имя", "a b", "aaaa bbbb cccc dddd eeee ffff"] {
            XCTAssertNil(AstraOwnProfile.parseUsernames(text), text)
        }
    }

    /// A name somebody has, or one not checked yet, stays on this device.
    func testOnlyFreeUsernamesAreShared() {
        let account = self.peer(987654325)
        defer {
            AstraOwnProfile.update(accountPeerId: account, { $0 = AstraOwnProfileValues() })
            AstraOwnProfile.noteProfileSent(AstraSharedProfile(), accountPeerId: account)
        }
        XCTAssertNil(AstraOwnProfile.profileToSend(accountPeerId: account))
        AstraOwnProfile.update(accountPeerId: account, { $0.usernames = ["monk", "free_name"] })
        XCTAssertNil(AstraOwnProfile.profileToSend(accountPeerId: account))
        AstraOwnProfile.update(accountPeerId: account, { $0.freeUsernames = ["free_name"] })
        XCTAssertEqual(AstraOwnProfile.profileToSend(accountPeerId: account), AstraSharedProfile(usernames: ["free_name"]))
        XCTAssertEqual(AstraOwnProfile.drawn(peerId: account, accountPeerId: account).usernames, ["monk", "free_name"])
        AstraOwnProfile.update(accountPeerId: account, { $0 = AstraOwnProfileValues() })
        // Taken off: the server is told once.
        XCTAssertEqual(AstraOwnProfile.profileToSend(accountPeerId: account), AstraSharedProfile())
        AstraOwnProfile.noteProfileSent(AstraSharedProfile(), accountPeerId: account)
        XCTAssertNil(AstraOwnProfile.profileToSend(accountPeerId: account))
    }

    /// A name taken since is no longer shared, one freed since is, and one not checked this time stays as it was.
    func testFreeUsernamesAfterACheck() {
        XCTAssertEqual(AstraOwnProfile.freeUsernames(names: ["aaaa", "bbbb", "cccc", "dddd"], known: ["aaaa", "cccc"], isFree: [false, true, nil, nil]), ["bbbb", "cccc"])
        XCTAssertNil(AstraOwnProfile.freeUsernames(names: ["aaaa"], known: ["aaaa"], isFree: [false]))
        XCTAssertNil(AstraOwnProfile.freeUsernames(names: ["aaaa"], known: nil, isFree: [nil]))
    }

    /// A visual withdrawal adds up, and never past what a wallet can hold.
    func testAddingGrams() {
        let gram: Int64 = 1_000_000_000
        XCTAssertEqual(AstraOwnProfile.addingGrams(0, 5 * gram), 5 * gram)
        XCTAssertEqual(AstraOwnProfile.addingGrams(2 * gram, 3 * gram), 5 * gram)
        XCTAssertEqual(AstraOwnProfile.addingGrams(AstraOwnProfile.maxGrams * gram, gram), AstraOwnProfile.maxGrams * gram)
        XCTAssertEqual(AstraOwnProfile.addingGrams(Int64.max, Int64.max), AstraOwnProfile.maxGrams * gram)
    }

    /// Income and prizes stay on this device; a level, a place and a tag go to others.
    func testSharedAwards() {
        let account = self.peer(987654327)
        defer {
            AstraOwnProfile.update(accountPeerId: account, { $0 = AstraOwnProfileValues() })
            AstraOwnProfile.noteProfileSent(AstraSharedProfile(), accountPeerId: account)
        }
        AstraOwnProfile.update(accountPeerId: account, { $0.awards = ["channel": 5000, "premium": 12] })
        XCTAssertNil(AstraOwnProfile.profileToSend(accountPeerId: account))
        AstraOwnProfile.update(accountPeerId: account, {
            $0.awards?["boost"] = 7
            $0.tag = "Hero"
        })
        XCTAssertEqual(AstraOwnProfile.profileToSend(accountPeerId: account), AstraSharedProfile(awards: ["boost": 7], tag: "Hero"))
        XCTAssertEqual(AstraOwnProfile.drawn(peerId: account, accountPeerId: account).awards?.count, 3)

        XCTAssertEqual(AstraOwnProfile.parseAward("120", .premium), 120)
        for text in ["0", "121", "-1", "1.5", "x"] {
            XCTAssertNil(AstraOwnProfile.parseAward(text, .premium), text)
        }
        XCTAssertEqual(AstraOwnProfile.parseTag("  a\nb "), "a b")
        XCTAssertNil(AstraOwnProfile.parseTag(" \n"))

        // A server's answer is cut to what may be shared.
        AstraOwnProfile.setOthersProfiles([5: AstraSharedProfile(awards: ["boost": 3, "channel": 9, "auction": 0])], accountPeerId: account)
        XCTAssertEqual(AstraOwnProfile.drawn(peerId: self.peer(5), accountPeerId: account), AstraSharedProfile(awards: ["boost": 3]))
        AstraOwnProfile.setOthersProfiles([:], accountPeerId: account)
    }

    func testGramsKeypad() {
        func type(_ keys: String) -> String {
            return keys.reduce("", { AstraOwnProfile.gramsInput($0, adding: String($1)) })
        }
        XCTAssertEqual(type("8555"), "8555")
        XCTAssertEqual(type("007"), "7")
        XCTAssertEqual(type(",5"), "0.5")
        XCTAssertEqual(type("1,2,3"), "1.23")
        XCTAssertEqual(type("0.0000000019"), "0.000000001")
        XCTAssertEqual(type("9999999999"), "999999999")
        XCTAssertEqual(AstraOwnProfile.typedGrams(""), 0)
        XCTAssertEqual(AstraOwnProfile.typedGrams("5."), 5_000_000_000)
        XCTAssertEqual(AstraOwnProfile.typedGrams("12.5"), 12_500_000_000)
        XCTAssertEqual(AstraOwnProfile.gramsInputText("", groupingSeparator: " ", decimalSeparator: ","), "0")
        XCTAssertEqual(AstraOwnProfile.gramsInputText("8555.50", groupingSeparator: " ", decimalSeparator: ","), "8 555,50")
        XCTAssertEqual(AstraOwnProfile.gramsInputText("8.", groupingSeparator: " ", decimalSeparator: ","), "8,")
    }

    func testOthersProfiles() {
        let account = self.peer(987654326)
        AstraOwnProfile.setOthersProfiles([5: AstraSharedProfile(wallet: 1_000_000_000, isChecked: true, usernames: ["free_name", "x"]), 6: AstraSharedProfile(wallet: -1)], accountPeerId: account)
        defer {
            AstraOwnProfile.setOthersProfiles([:], accountPeerId: account)
        }
        XCTAssertEqual(AstraOwnProfile.drawn(peerId: self.peer(5), accountPeerId: account), AstraSharedProfile(wallet: 1_000_000_000, isChecked: true, usernames: ["free_name"]))
        XCTAssertTrue(AstraOwnProfile.drawn(peerId: self.peer(6), accountPeerId: account).isEmpty)
        AstraOwnProfile.setOthersProfile(nil, userId: 5, accountPeerId: account)
        XCTAssertTrue(AstraOwnProfile.drawn(peerId: self.peer(5), accountPeerId: account).isEmpty)
    }

    func testCardGifts() {
        let account = self.peer(987654327)
        func gift(_ ref: String, x: Double = 0.5, y: Double = 0.3, scale: Double = 0.75, isColor: Bool = false) -> AstraCardGift {
            return AstraCardGift(ref: ref, x: x, y: y, angle: 0.1, scale: scale, isColor: isColor)
        }
        defer {
            AstraOwnProfile.setOthersProfiles([:], accountPeerId: account)
            AstraOwnProfile.update(accountPeerId: account, { $0 = AstraOwnProfileValues() })
            AstraOwnProfile.noteProfileSent(AstraSharedProfile(), accountPeerId: account)
            AstraOwnProfile.setCardGifts([], accountPeerId: account)
        }
        // A gift left where 1.0.133 put it moves clear of the amount; one the user placed or resized stays.
        AstraOwnProfile.setCardGifts([gift("o1", y: 0.64, scale: 0.9), gift("o2", y: 0.64, scale: 1.0), gift("o3", y: 0.18, scale: 0.9)], accountPeerId: account)
        let own = [gift("o1", y: AstraCardGift.rowY, scale: AstraCardGift.newScale), gift("o2", y: 0.64, scale: 1.0), gift("o3", y: 0.18, scale: 0.9)]
        XCTAssertEqual(AstraOwnProfile.cardGifts(accountPeerId: account), own)
        // Others get the card only with the balance on it.
        AstraOwnProfile.update(accountPeerId: account, { $0.isChecked = true })
        XCTAssertNil(AstraOwnProfile.profileToSend(accountPeerId: account)?.card)
        AstraOwnProfile.update(accountPeerId: account, { $0.wallet = 5 })
        XCTAssertEqual(AstraOwnProfile.profileToSend(accountPeerId: account)?.card, own)

        let given = [gift("o1", isColor: true), gift("o1"), gift("r2", x: 3.0), gift("r3", scale: 9.0, isColor: true)]
        AstraOwnProfile.setOthersProfiles([5: AstraSharedProfile(wallet: 5, card: given), 6: AstraSharedProfile(wallet: 5, card: []), 7: AstraSharedProfile(wallet: 5)], accountPeerId: account)
        XCTAssertEqual(AstraOwnProfile.drawn(peerId: self.peer(5), accountPeerId: account).card, [gift("o1", isColor: true), gift("r3", scale: 1.1)])
        XCTAssertEqual(AstraOwnProfile.drawn(peerId: self.peer(6), accountPeerId: account).card, [])
        XCTAssertNil(AstraOwnProfile.drawn(peerId: self.peer(7), accountPeerId: account).card)
    }

    /// A hidden or replaced real number is never what the own screens copy.
    func testRealPhoneStaysHidden() {
        func copied(_ custom: String?, _ isHidden: Bool, real: String? = "123") -> String? {
            return AstraOwnProfile.phoneToCopy(real: real, custom: custom, isHidden: isHidden, format: { "+" + $0 })
        }
        XCTAssertEqual(copied(nil, false), "+123")
        XCTAssertNil(copied(nil, true))
        XCTAssertNil(copied(nil, false, real: ""))
        XCTAssertEqual(copied("+888 1", false), "+888 1")
        XCTAssertEqual(copied("+888 1", true), "+888 1")
        XCTAssertFalse(AstraOwnProfile.hidesRealPhone(custom: nil, isHidden: false))
        XCTAssertTrue(AstraOwnProfile.hidesRealPhone(custom: nil, isHidden: true))
        XCTAssertTrue(AstraOwnProfile.hidesRealPhone(custom: "+888 1", isHidden: false))
    }
}
