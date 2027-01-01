import XCTest
@testable import TelegramCore

/// Play Gram sent between AstraGram users: the message that carries it and the balance it changes.
final class AstraGramTransferTests: XCTestCase {
    private func peer(_ id: Int64) -> EnginePeer.Id {
        return EnginePeer.Id(namespace: Namespaces.Peer.CloudUser, id: EnginePeer.Id.Id._internalFromInt64Value(id))
    }

    override func setUp() {
        super.setUp()
        for id: Int64 in 987654401 ... 987654405 {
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

    /// A comment goes under the words that say what this is, and never breaks what the message carries.
    func testTextCarriesAComment() {
        for isRussian in [true, false] {
            let plain = AstraGramTransfer.text(id: 42, amount: 5, isRussian: isRussian)
            XCTAssertEqual(AstraGramTransfer.text(id: 42, amount: 5, comment: nil, isRussian: isRussian), plain)
            XCTAssertEqual(AstraGramTransfer.text(id: 42, amount: 5, comment: " \n ", isRussian: isRussian), plain)
            XCTAssertNil(AstraGramTransfer.commentText(in: plain))
            let text = AstraGramTransfer.text(id: 42, amount: 5, comment: "За\nобед 🍕", isRussian: isRussian)
            XCTAssertTrue(text.hasPrefix(plain))
            XCTAssertEqual(AstraGramTransfer.commentText(in: text), "За обед 🍕")
            XCTAssertEqual(AstraGramTransfer.reference(in: text)?.id, 42)
            XCTAssertEqual(AstraGramTransfer.reference(in: text)?.amount, 5)
        }
        // Every digit next to a mark, in a text as the message store gives it: a search by characters missed some of them.
        for id in Int64(1) ... 64 {
            for amount in [Int64(1), 4, 1_000_000_000, 9_024_740_000_000] {
                let text = AstraGramTransfer.text(id: id, amount: amount, comment: "Hi", isRussian: true)
                XCTAssertEqual(AstraGramTransfer.commentText(in: text), "Hi", "\(id), \(amount)")
                XCTAssertEqual(AstraGramTransfer.commentText(in: NSString(string: text) as String), "Hi", "\(id), \(amount)")
                XCTAssertNil(AstraGramTransfer.commentText(in: AstraGramTransfer.text(id: id, amount: amount, isRussian: true)))
            }
        }
        // Somebody else's transfer pasted as a comment leaves no hidden characters.
        let pasted = AstraGramTransfer.text(id: 1, amount: 2, comment: AstraGramTransfer.text(id: 3, amount: 4, isRussian: false), isRussian: false)
        XCTAssertEqual(AstraGramTransfer.reference(in: pasted)?.id, 1)
        XCTAssertNil(AstraGramTransfer.reference(in: AstraGramTransfer.commentText(in: pasted) ?? ""))
        XCTAssertEqual(AstraGramTransfer.comment(String(repeating: "a", count: 500))?.count, AstraGramTransfer.maxCommentLength)
    }

    /// The income moved to the wallet is a line of its history, and only once.
    func testWithdrawal() {
        let account = self.peer(987654405)
        XCTAssertNil(AstraGramTransfer.withdraw(date: 1, accountPeerId: account))
        AstraOwnProfile.update(accountPeerId: account, { values in
            values.nanograms = 30
            values.wallet = 5
        })
        XCTAssertEqual(AstraGramTransfer.withdraw(date: 2, accountPeerId: account), 30)
        XCTAssertEqual(AstraOwnProfile.values(accountPeerId: account).wallet, 35)
        XCTAssertEqual(AstraOwnProfile.values(accountPeerId: account).nanograms, 0)
        XCTAssertEqual(AstraGramTransfer.operations(accountPeerId: account).map { $0.isWithdrawal }, [true])
        XCTAssertNil(AstraGramTransfer.withdraw(date: 3, accountPeerId: account))
        XCTAssertEqual(AstraGramTransfer.operations(accountPeerId: account).count, 1)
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

    private func clear(_ account: EnginePeer.Id) {
        AstraOwnProfile.update(accountPeerId: account, { $0 = AstraOwnProfileValues() })
        UserDefaults.standard.removeObject(forKey: "astragram.gramTransfers.\(account.toInt64())")
    }

    /// A new installation starts after what the account's other device counted; one from before the mark counts as it did.
    func testNewInstallationStartsFromTheServer() {
        let transfers = [AstraIncomingGram(id: 9, from: 5, amount: 20, date: 2), AstraIncomingGram(id: 7, from: 5, amount: 10, date: 1)]
        let new = self.peer(987654411)
        self.clear(new)
        AstraGramTransfer.prepareCounting(isExisting: false, accountPeerId: new)
        XCTAssertTrue(AstraGramTransfer.isNew(accountPeerId: new))
        XCTAssertNil(AstraGramTransfer.countedId(accountPeerId: new))
        XCTAssertTrue(AstraGramTransfer.takeIncoming(transfers, seen: 7, accountPeerId: new))
        XCTAssertEqual(AstraOwnProfile.values(accountPeerId: new).wallet, 20)
        XCTAssertEqual(AstraGramTransfer.countedId(accountPeerId: new), 9)
        XCTAssertFalse(AstraGramTransfer.isNew(accountPeerId: new))
        self.clear(new)

        let existing = self.peer(987654412)
        self.clear(existing)
        AstraGramTransfer.prepareCounting(isExisting: true, accountPeerId: existing)
        XCTAssertTrue(AstraGramTransfer.takeIncoming(transfers, seen: 9, accountPeerId: existing))
        XCTAssertEqual(AstraOwnProfile.values(accountPeerId: existing).wallet, 30)
        self.clear(existing)
    }

    /// The balance from another device has its transfers in it: they are only listed.
    func testRestoredBalanceIsNotCountedAgain() {
        let transfers = [AstraIncomingGram(id: 9, from: 5, amount: 20, date: 2), AstraIncomingGram(id: 7, from: 5, amount: 10, date: 1)]
        for (id, seen, wallet) in [(Int64(987654413), nil, Int64(100)), (987654414, 7, 120)] as [(Int64, Int64?, Int64)] {
            let account = self.peer(id)
            self.clear(account)
            AstraGramTransfer.prepareCounting(isExisting: false, accountPeerId: account)
            AstraOwnProfile.update(accountPeerId: account, { $0.wallet = 100 })
            XCTAssertEqual(AstraGramTransfer.takeIncoming(transfers, seen: seen, isWalletRestored: true, accountPeerId: account), wallet != 100)
            XCTAssertEqual(AstraOwnProfile.values(accountPeerId: account).wallet, wallet)
            XCTAssertEqual(AstraGramTransfer.operations(accountPeerId: account).map { $0.amount }, [20, 10])
            self.clear(account)
        }
    }

    /// A transfer without an answer stays off the balance, and is finished or given back once.
    func testPendingTransfer() throws {
        let account = self.peer(987654415)
        self.clear(account)
        XCTAssertNil(AstraGramTransfer.begin(10, to: 5, comment: nil, date: 1, accountPeerId: account))
        AstraOwnProfile.update(accountPeerId: account, { $0.wallet = 100 })
        let first = try XCTUnwrap(AstraGramTransfer.begin(10, to: 5, comment: "Hi", date: 1, accountPeerId: account))
        let second = try XCTUnwrap(AstraGramTransfer.begin(20, to: 6, comment: nil, date: 2, accountPeerId: account))
        XCTAssertNotEqual(first.key, second.key)
        XCTAssertEqual(AstraOwnProfile.values(accountPeerId: account).wallet, 70)
        XCTAssertEqual(AstraGramTransfer.pending(accountPeerId: account), [first, second])
        XCTAssertTrue(AstraGramTransfer.finish(first.key, accountPeerId: account))
        XCTAssertFalse(AstraGramTransfer.finish(first.key, accountPeerId: account))
        XCTAssertTrue(AstraGramTransfer.cancel(second.key, accountPeerId: account))
        XCTAssertFalse(AstraGramTransfer.cancel(second.key, accountPeerId: account))
        XCTAssertEqual(AstraOwnProfile.values(accountPeerId: account).wallet, 90)
        XCTAssertEqual(AstraGramTransfer.operations(accountPeerId: account).map { $0.comment }, ["Hi"])
        self.clear(account)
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
