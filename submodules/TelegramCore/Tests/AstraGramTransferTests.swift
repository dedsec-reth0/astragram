import XCTest
@testable import TelegramCore

/// Play Gram sent between AstraGram users: the message that carries it and the balance it changes.
final class AstraGramTransferTests: XCTestCase {
    private func peer(_ id: Int64) -> EnginePeer.Id {
        return EnginePeer.Id(namespace: Namespaces.Peer.CloudUser, id: EnginePeer.Id.Id._internalFromInt64Value(id))
    }

    override func setUp() {
        super.setUp()
        for id: Int64 in 987654401 ... 987654404 {
            UserDefaults.standard.removeObject(forKey: "astragram.gramTransfers.\(self.peer(id).toInt64())")
            UserDefaults.standard.removeObject(forKey: "astragram.ownProfile.\(self.peer(id).toInt64())")
        }
    }

    func testTextCarriesTheTransfer() {
        for isRussian in [true, false] {
            for (id, amount) in [(1, 1), (42, 8_555_000_000_000), (9_007_199_254_740_993, 999_999_999_999_999_999)] as [(Int64, Int64)] {
                let text = AstraGramTransfer.text(id: id, amount: amount, isRussian: isRussian)
                let reference = AstraGramTransfer.reference(in: text)
                XCTAssertEqual(reference?.id, id)
                XCTAssertEqual(reference?.amount, amount)
                // Other apps show the text: it says whose Gram this is.
                XCTAssertTrue(text.contains("AstraGram"))
                XCTAssertTrue(text.contains(isRussian ? "не деньги" : "not money"))
                XCTAssertNil(AstraGiftMessage.giftId(in: text))
            }
            XCTAssertNil(AstraGramTransfer.reference(in: AstraGiftMessage.text(giftId: 5170233102089322756, title: "Bear", isRussian: isRussian)))
        }
        XCTAssertNil(AstraGramTransfer.reference(in: "Hello"))
        XCTAssertNil(AstraGramTransfer.reference(in: ""))
    }

    /// Each transfer counts once, also when the server gives it again or an older answer comes late.
    func testIncomingCountsOnce() {
        let account = self.peer(987654401)
        AstraOwnProfile.update(accountPeerId: account, { $0.wallet = 100 })
        let first = AstraIncomingGram(id: 1, from: 5, amount: 10, date: 1)
        let second = AstraIncomingGram(id: 2, from: 6, amount: 20, date: 2)
        XCTAssertTrue(AstraGramTransfer.takeIncoming([first], accountPeerId: account))
        XCTAssertFalse(AstraGramTransfer.takeIncoming([first], accountPeerId: account))
        XCTAssertTrue(AstraGramTransfer.takeIncoming([second, first], accountPeerId: account))
        XCTAssertFalse(AstraGramTransfer.takeIncoming([first], accountPeerId: account))
        XCTAssertEqual(AstraOwnProfile.values(accountPeerId: account).wallet, 130)
        XCTAssertEqual(AstraGramTransfer.operations(accountPeerId: account).map { $0.amount }, [20, 10])
        // After a reset the same transfers do not come back.
        AstraGramTransfer.reset(accountPeerId: account)
        XCTAssertFalse(AstraGramTransfer.takeIncoming([second, first], accountPeerId: account))
        XCTAssertTrue(AstraGramTransfer.operations(accountPeerId: account).isEmpty)
    }

    /// An account without a balance gets one from what came, for its own eyes until it adds to it; then it can send too.
    func testIncomingStartsABalance() {
        let account = self.peer(987654402)
        XCTAssertTrue(AstraGramTransfer.takeIncoming([AstraIncomingGram(id: 7, from: 5, amount: 10, date: 1)], accountPeerId: account))
        XCTAssertEqual(AstraOwnProfile.values(accountPeerId: account).wallet, 10)
        XCTAssertNil(AstraOwnProfile.values(accountPeerId: account).shared.wallet)
        XCTAssertTrue(AstraGramTransfer.take(4, accountPeerId: account))
        XCTAssertNil(AstraOwnProfile.values(accountPeerId: account).shared.wallet)
        AstraGramTransfer.topUp(5, date: 2, accountPeerId: account)
        XCTAssertEqual(AstraOwnProfile.values(accountPeerId: account).wallet, 11)
        XCTAssertEqual(AstraOwnProfile.values(accountPeerId: account).shared.wallet, 11)
    }

    /// What versions up to 1.0.101 kept waiting for a first top-up joins the balance once.
    func testWaitingIsSettled() throws {
        let account = self.peer(987654404)
        var stored = AstraGramTransfer.Stored()
        stored.incoming = [AstraIncomingGram(id: 7, from: 5, amount: 10, date: 1)]
        stored.lastIncomingId = 7
        stored.waiting = 10
        UserDefaults.standard.set(try JSONEncoder().encode(stored), forKey: "astragram.gramTransfers.\(account.toInt64())")
        XCTAssertTrue(AstraGramTransfer.takeIncoming(stored.incoming, accountPeerId: account))
        XCTAssertFalse(AstraGramTransfer.settle(accountPeerId: account))
        XCTAssertEqual(AstraOwnProfile.values(accountPeerId: account).wallet, 10)
    }

    func testSending() {
        let account = self.peer(987654403)
        XCTAssertFalse(AstraGramTransfer.take(1, accountPeerId: account))
        AstraGramTransfer.topUp(100, date: 1, accountPeerId: account)
        XCTAssertFalse(AstraGramTransfer.take(101, accountPeerId: account))
        XCTAssertFalse(AstraGramTransfer.take(-1, accountPeerId: account))
        XCTAssertTrue(AstraGramTransfer.take(60, accountPeerId: account))
        XCTAssertEqual(AstraOwnProfile.values(accountPeerId: account).wallet, 40)
        AstraGramTransfer.giveBack(60, accountPeerId: account)
        XCTAssertEqual(AstraOwnProfile.values(accountPeerId: account).wallet, 100)
    }

    func testServiceTextNamesAstraGram() {
        for isRussian in [true, false] {
            for isIncoming in [true, false] {
                XCTAssertTrue(AstraGramTransfer.serviceText(amount: "5 Gram", isIncoming: isIncoming, peerName: "Ann", isRussian: isRussian).contains("AstraGram"))
            }
            // Whoever got it did not set it up: they are always told what it is.
            XCTAssertTrue(AstraGramTransfer.serviceText(amount: "5 Gram", isIncoming: true, peerName: "Ann", isRussian: isRussian).contains(isRussian ? "игровые" : "play"))
        }
    }
}
