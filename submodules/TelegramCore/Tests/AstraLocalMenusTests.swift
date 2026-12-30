import XCTest
import SwiftSignalKit
@testable import TelegramCore

/// The history of the AstraGram Stars, and an AstraGram gift as a chat's theme.
final class AstraLocalMenusTests: XCTestCase {
    private func peer(_ id: Int64) -> EnginePeer.Id {
        return EnginePeer.Id(namespace: Namespaces.Peer.CloudUser, id: EnginePeer.Id.Id._internalFromInt64Value(id))
    }

    override func setUp() {
        super.setUp()
        let account = self.peer(987654410)
        AstraStarsHistory.reset(accountPeerId: account)
        AstraChatTheme.remove(peerId: self.peer(5), accountPeerId: account)
    }

    func testStarsHistory() {
        let account = self.peer(987654410)
        AstraStarsHistory.noteBalance(from: 0, to: 500, date: 1, accountPeerId: account)
        AstraStarsHistory.noteBalance(from: 500, to: 500, date: 2, accountPeerId: account)
        AstraStarsHistory.note(AstraStarsOperation(kind: .given, amount: 50, date: 3, user: 5, gift: "Bear"), accountPeerId: account)
        AstraStarsHistory.noteBalance(from: 450, to: 100, date: 4, accountPeerId: account)
        let operations = AstraStarsHistory.operations(accountPeerId: account)
        XCTAssertEqual(operations.map { $0.kind }, [.reduced, .given, .topUp])
        XCTAssertEqual(operations.map { $0.amount }, [350, 50, 500])
        XCTAssertEqual(operations.map { $0.isIncome }, [false, false, true])
    }

    /// Every operation gets its own number, and the totals leave out what is older.
    func testStarsOperationNumbersAndTotals() {
        let account = self.peer(987654410)
        AstraStarsHistory.note(AstraStarsOperation(kind: .topUp, amount: 1000, date: 10), accountPeerId: account)
        AstraStarsHistory.note(AstraStarsOperation(kind: .topUp, amount: 300, date: 100), accountPeerId: account)
        AstraStarsHistory.note(AstraStarsOperation(kind: .bought, amount: 50, date: 101, gift: "Bear", giftId: 7), accountPeerId: account)
        let operations = AstraStarsHistory.operations(accountPeerId: account)
        XCTAssertEqual(Set(operations.compactMap { $0.id }).count, 3)
        XCTAssertEqual(operations.first?.giftId, 7)
        let totals = AstraStarsHistory.totals(operations, since: 100)
        XCTAssertEqual(totals.income, 300)
        XCTAssertEqual(totals.spent, 50)
        XCTAssertEqual(AstraStarsHistory.totals([AstraStarsOperation(kind: .topUp, amount: .max, date: 1), AstraStarsOperation(kind: .topUp, amount: 1, date: 1)], since: 0).income, .max)
    }

    /// What an older version kept has no number and no gift.
    func testStarsOperationOfAnOlderVersion() throws {
        var old = AstraStarsOperation(kind: .bought, amount: 50, date: 3, gift: "Bear")
        old.id = nil
        let decoded = try JSONDecoder().decode(AstraStarsOperation.self, from: JSONEncoder().encode(old))
        XCTAssertNil(decoded.id)
        XCTAssertNil(decoded.giftId)
        XCTAssertEqual(decoded, old)
    }

    /// The slug that stands for a worn gift names its wearer, and Telegram's slugs do not.
    func testWornGiftSlug() {
        XCTAssertEqual(AstraWornGiftSlug.peerId(AstraWornGiftSlug.make(peerId: self.peer(777))), self.peer(777))
        XCTAssertNil(AstraWornGiftSlug.peerId("PlushPepe-1"))
        XCTAssertNil(AstraWornGiftSlug.peerId(""))
    }

    private func theme(ref: String, number: Int32) -> ChatTheme {
        let gift = StarGift.UniqueGift(
            id: 1, giftId: 2, title: "Gift", number: number, slug: AstraChatTheme.slug(ref: ref, number: number), owner: .name(""), attributes: [],
            availability: StarGift.UniqueGift.Availability(issued: 1, total: 1), giftAddress: nil, resellAmounts: nil, resellForTonOnly: false, releasedBy: nil,
            valueAmount: nil, valueCurrency: nil, valueUsdAmount: nil, flags: [], themePeerId: nil, peerColor: nil, hostPeerId: nil, minOfferStars: nil, craftChancePermille: nil
        )
        return .gift(.unique(gift), [TelegramThemeSettings(baseTheme: .classic, accentColor: 0x123456, outgoingAccentColor: nil, messageColors: [0xffffff], animateMessageColors: false, wallpaper: .color(0xabcdef))])
    }

    private func current<T>(_ signal: Signal<T, NoError>) -> T? {
        var result: T?
        signal.start(next: { result = $0 }).dispose()
        return result
    }

    /// The gift's theme covers the chat's own theme and the wallpaper it was set over, not a wallpaper that came later.
    func testChatThemeCoversTheChat() {
        let account = self.peer(987654410)
        let chat = self.peer(5)
        let own: Signal<ChatTheme?, NoError> = .single(.emoticon("🏠"))
        let old: TelegramWallpaper = .color(0x111111)
        AstraChatTheme.set(self.theme(ref: "o12", number: 7), over: old, peerId: chat, accountPeerId: account)

        let shown = self.current(AstraChatTheme.shown(over: own, peerId: chat, accountPeerId: account)) ?? nil
        XCTAssertTrue(AstraChatTheme.isLocal(shown))
        XCTAssertFalse(AstraChatTheme.isLocal(.emoticon("🏠")))
        XCTAssertEqual(self.current(AstraChatTheme.shownWallpaper(over: .single(old), peerId: chat, accountPeerId: account)), .some(nil))
        XCTAssertEqual(self.current(AstraChatTheme.shownWallpaper(over: .single(.color(0x222222)), peerId: chat, accountPeerId: account)), .color(0x222222))
        // Another chat and another gift are not touched.
        XCTAssertEqual(self.current(AstraChatTheme.shown(over: own, peerId: self.peer(6), accountPeerId: account)), .emoticon("🏠"))
        XCTAssertEqual(AstraChatTheme.chats(ref: "o12", except: self.peer(6), accountPeerId: account), [chat])
        XCTAssertEqual(AstraChatTheme.chats(ref: "o12", except: chat, accountPeerId: account), [])
        XCTAssertEqual(AstraChatTheme.chats(ref: "o1", except: self.peer(6), accountPeerId: account), [])
        AstraChatTheme.removeGift(ref: "o1", accountPeerId: account)
        XCTAssertEqual(self.current(AstraChatTheme.shown(over: own, peerId: chat, accountPeerId: account)), shown)

        AstraChatTheme.removeGift(ref: "o12", accountPeerId: account)
        XCTAssertEqual(self.current(AstraChatTheme.shown(over: own, peerId: chat, accountPeerId: account)), .emoticon("🏠"))
        XCTAssertFalse(AstraChatTheme.remove(peerId: chat, accountPeerId: account))
    }

    /// AstraGram's gifts take their places among Telegram's by date or price, and Telegram's order stays as it is.
    func testOwnItemsStandAmongTelegrams() {
        func merged(_ own: [Int64], _ other: [Int64?]) -> [String] {
            return astraMergedByKey(own.map { "a\($0)" }, into: other.map { $0.map { "t\($0)" } ?? "t?" }, ownKey: { Int64($0.dropFirst())! }, otherKey: { Int64($0.dropFirst()) })
        }
        XCTAssertEqual(merged([5, 20, 10], [30, 10, 7]), ["t30", "a20", "t10", "a10", "t7", "a5"])
        // A key that is not known neither stops nor places anything.
        XCTAssertEqual(merged([20], [nil, 10, nil]), ["t?", "a20", "t10", "t?"])
        XCTAssertEqual(merged([1, 2], []), ["a2", "a1"])
        XCTAssertEqual(merged([], [3, 4]), ["t3", "t4"])
    }

    func testExchangeOfAGiftIsIncome() throws {
        let operation = AstraStarsOperation(kind: .returned, amount: 25, date: 1, gift: "Bear", isExchange: true)
        XCTAssertTrue(operation.isIncome)
        XCTAssertEqual(try JSONDecoder().decode(AstraStarsOperation.self, from: JSONEncoder().encode(operation)).isExchange, true)
        // Kept by an earlier version: no such field.
        XCTAssertNil(try JSONDecoder().decode(AstraStarsOperation.self, from: Data("{\"kind\":\"returned\",\"amount\":5,\"date\":1}".utf8)).isExchange)
    }

    /// A pasted link finds a person where people are picked; other links stay what they are.
    func testUsernameInALink() {
        for link in ["https://t.me/some_name", "t.me/some_name", "HTTP://T.me/some_name/", "https://t.me/some_name?start=1", "some_name.t.me", "https://telegram.me/some_name", "tg://resolve?domain=some_name"] {
            XCTAssertEqual(astraUsernameInLink(link), "some_name", link)
        }
        for other in ["some_name", "@some_name", "Some Name", "https://t.me/+AbCdEf", "https://t.me/addstickers/Pack", "https://t.me/some_name/15", "https://example.com/some_name", "t.me/", "tg://resolve?phone=123", ""] {
            XCTAssertNil(astraUsernameInLink(other), other)
        }
    }
}
