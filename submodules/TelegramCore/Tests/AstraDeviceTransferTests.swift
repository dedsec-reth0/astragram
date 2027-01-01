import XCTest
import Postbox
@testable import TelegramCore

/// The "account" object of the file that takes the own profile to another device of the user, iPhone or Android.
final class AstraDeviceTransferTests: XCTestCase {
    private func peer(_ id: Int64) -> EnginePeer.Id {
        return EnginePeer.Id(namespace: Namespaces.Peer.CloudUser, id: EnginePeer.Id.Id._internalFromInt64Value(id))
    }

    private func channel(_ id: Int64) -> EnginePeer.Id {
        return EnginePeer.Id(namespace: Namespaces.Peer.CloudChannel, id: EnginePeer.Id.Id._internalFromInt64Value(id))
    }

    /// `object` as it is after a file.
    private func written(_ object: [String: Any]) throws -> [String: Any] {
        let data = try JSONSerialization.data(withJSONObject: object)
        return try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
    }

    private func read(_ json: String, account: EnginePeer.Id, now: Int32 = 0) throws -> AstraTransferAccount? {
        return AstraDeviceTransfer.readAccount(try JSONSerialization.jsonObject(with: Data(json.utf8)), accountPeerId: account, now: now)
    }

    private func clear(_ account: EnginePeer.Id) {
        AstraOwnProfile.update(accountPeerId: account, { $0 = AstraOwnProfileValues() })
        AstraStarsHistory.reset(accountPeerId: account)
        AstraGramTransfer.replace(operations: [], lastIncomingId: 0, accountPeerId: account)
    }

    private func fullAccount() -> AstraTransferAccount {
        var own = AstraOwnProfileValues(stars: 999_999_999_999, nanograms: 12_500_000_000, rating: 99, phone: "+7 000 000")
        own.withdrawnNanograms = 7
        own.wallet = 999_999_999_999_999_999
        own.isWalletPrivate = true
        own.isChecked = true
        own.checkStyle = "crown"
        own.usernames = ["first_name", "second"]
        own.freeUsernames = ["second"]
        own.awards = ["boost": 12, "giveaway": 5000]
        own.tag = "tag"
        own.ratingPoints = 62711
        own.ratingNext = 90000
        own.channelId = self.channel(1_234_567_890).toInt64()
        own.channelName = "Channel"
        own.phonePrice = 4_100_000_000_000
        own.giftPrices = ["gift1": 5]
        var star = AstraStarsOperation(kind: .given, amount: 50, date: 1_700_000_000, user: 777, gift: "Bear", isReaction: true, giftId: 5_170_233_102_089_322_756, isExchange: true)
        star.id = "a-b"
        return AstraTransferAccount(
            own: own,
            stars: [star, AstraStarsOperation(kind: .topUp, amount: 100, date: 1_600_000_000)],
            gram: [AstraGramOperation(kind: .sent, amount: 3, date: 1_700_000_000, user: 777, isDice: true, isWithdrawal: true, comment: "Hi"), AstraGramOperation(kind: .topUp, amount: 9, date: 1_600_000_000)],
            lastIncomingId: 42,
            look: AstraTransferLook(status: 5_170_233_102_089_322_756, statusUntil: 2_000_000_000, nameColor: 5, backgroundEmoji: -6, profileColor: 7, profileBackgroundEmoji: 8),
            isLookKept: true,
            card: [AstraCardGift(ref: "o5170233102089322756", x: 0.5, y: 0.25, angle: -0.5, scale: 0.75, isColor: true), AstraCardGift(ref: "r12", x: 0.0, y: 1.0, angle: 0.0, scale: 1.0, isColor: false)],
            collections: ["3": ["r12", "o5170233102089322756"]]
        )
    }

    func testRoundTrip() throws {
        let account = self.peer(987654701)
        let value = self.fullAccount()
        let object = try self.written(AstraDeviceTransfer.object(value, accountPeerId: account, isHidden: { _ in false }))
        XCTAssertEqual(object["id"] as? String, "987654701")
        XCTAssertEqual(AstraDeviceTransfer.readAccount(object, accountPeerId: account, now: 1_700_000_000), value)

        // Nothing set at all is an answer too: it takes this device's values off.
        let empty = AstraTransferAccount(own: AstraOwnProfileValues(), stars: [], gram: [], lastIncomingId: 0)
        XCTAssertEqual(AstraDeviceTransfer.readAccount(try self.written(AstraDeviceTransfer.object(empty, accountPeerId: account, isHidden: { _ in false })), accountPeerId: account, now: 0), empty)
    }

    func testAnotherAccount() throws {
        let account = self.peer(987654702)
        let object = try self.written(AstraDeviceTransfer.object(self.fullAccount(), accountPeerId: account, isHidden: { _ in false }))
        XCTAssertNotNil(AstraDeviceTransfer.readAccount(object, accountPeerId: account, now: 0))
        XCTAssertNil(AstraDeviceTransfer.readAccount(object, accountPeerId: self.peer(987654703), now: 0))
        XCTAssertNil(try self.read(#"{"own": {"stars": 5}}"#, account: account))
        XCTAssertNil(AstraDeviceTransfer.readAccount(nil, accountPeerId: account, now: 0))
        XCTAssertNil(AstraDeviceTransfer.readAccount("987654702", accountPeerId: account, now: 0))
    }

    /// Android and iPhone know a channel by the same plain ID.
    func testChannelId() throws {
        let account = self.peer(987654704)
        for id: Int64 in [1, 1_234_567_890, 5_000_000_000] {
            var own = AstraOwnProfileValues()
            own.channelId = self.channel(id).toInt64()
            own.channelName = "Name"
            let object = try self.written(AstraDeviceTransfer.object(AstraTransferAccount(own: own), accountPeerId: account, isHidden: { _ in false }))
            XCTAssertEqual(((object["own"] as? [String: Any])?["channelId"] as? NSNumber)?.int64Value, id)
            XCTAssertEqual(AstraDeviceTransfer.readAccount(object, accountPeerId: account, now: 0)?.own, own)
        }
        for id in ["0", "-1001234567890", "1000000000000000", "\"abc\"", "1.5"] {
            let own = try XCTUnwrap(self.read(#"{"id": "987654704", "own": {"channelId": \#(id), "channelName": "Name"}}"#, account: account)?.own)
            XCTAssertNil(own.channelId, id)
            XCTAssertNil(own.channelName, id)
        }
    }

    func testStringsAndNumbers() throws {
        let account = self.peer(987654705)
        let numbers = try XCTUnwrap(self.read(#"{"id": 987654705, "own": {"stars": 5, "wallet": 999999999999999999, "rating": 7, "awards": {"boost": 3}, "giftPrices": {"a": 9}, "channelId": 12}, "stars": [{"kind": "bought", "amount": 25, "date": 10, "giftId": 5170233102089322756}], "gram": {"operations": [], "lastIncomingId": 8}}"#, account: account))
        let strings = try XCTUnwrap(self.read(#"{"id": "987654705", "own": {"stars": "5", "wallet": "999999999999999999", "rating": "7", "awards": {"boost": "3"}, "giftPrices": {"a": "9"}, "channelId": "12"}, "stars": [{"kind": "bought", "amount": "25", "date": "10", "giftId": "5170233102089322756"}], "gram": {"operations": [], "lastIncomingId": "8"}}"#, account: account))
        XCTAssertEqual(numbers, strings)
        XCTAssertEqual(numbers.own?.wallet, 999_999_999_999_999_999)
        XCTAssertEqual(numbers.stars?.first?.giftId, 5_170_233_102_089_322_756)
        XCTAssertEqual(numbers.lastIncomingId, 8)
        // What Android keeps for "nothing".
        let blank = try XCTUnwrap(self.read(#"{"id": "987654705", "stars": [{"kind": "given", "amount": 1, "date": 2, "user": 0, "gift": "", "ref": "x"}], "gram": {"operations": [{"kind": "topUp", "amount": 1, "date": 2, "user": 0, "comment": "", "state": "done"}]}}"#, account: account))
        XCTAssertEqual(blank.stars, [AstraStarsOperation(kind: .given, amount: 1, date: 2)])
        XCTAssertEqual(blank.gram, [AstraGramOperation(kind: .topUp, amount: 1, date: 2)])
        XCTAssertNil(blank.own)
        XCTAssertNil(blank.look)
        XCTAssertNil(blank.lastIncomingId)
    }

    /// What the user could not have typed is dropped, and the rest stays.
    func testInvalidValues() throws {
        let account = self.peer(987654706)
        let own = try XCTUnwrap(self.read(#"""
        {"id": "987654706", "own": {
            "stars": -1, "nanograms": 1.5, "withdrawnNanograms": 1000000000000000000, "wallet": "x", "isWalletPrivate": true,
            "rating": 1000, "phone": "  ", "isChecked": 1, "checkStyle": "star",
            "usernames": ["ok_name", "a", "1abc", 5, "OK_name", "имя_имя", "name2", "name3", "name4", "name5", "name6"], "freeUsernames": ["name2", "other"],
            "awards": {"boost": 10000, "auction": 0, "premium": 120, "unknown": 5}, "tag": "\n",
            "ratingPoints": 5, "ratingNext": 5, "phonePrice": 0, "giftPrices": {"": 1, "a": -1, "b": 2}, "unknown": {}
        }}
        """#, account: account)?.own)
        var expected = AstraOwnProfileValues()
        expected.usernames = ["ok_name", "name2", "name3", "name4", "name5"]
        expected.freeUsernames = ["name2"]
        expected.awards = ["premium": 120]
        expected.giftPrices = ["b": 2]
        XCTAssertEqual(own, expected)

        let long = String(repeating: "1", count: 50)
        let cut = try XCTUnwrap(self.read("{\"id\": \"987654706\", \"own\": {\"phone\": \"\(long)\", \"tag\": \"\(long)\", \"stars\": true, \"checkStyle\": \"star\"}}", account: account)?.own)
        XCTAssertEqual(cut.phone?.count, AstraOwnProfile.maxPhoneLength)
        XCTAssertEqual(cut.tag?.count, AstraOwnProfile.maxTagLength)
        XCTAssertNil(cut.stars)
        XCTAssertNil(cut.checkStyle)
        let badStyle = try XCTUnwrap(self.read(#"{"id": "987654706", "own": {"isChecked": true, "checkStyle": "telegram"}}"#, account: account)?.own)
        XCTAssertEqual(badStyle.isChecked, true)
        XCTAssertNil(badStyle.checkStyle)

        let histories = try XCTUnwrap(self.read(#"""
        {"id": "987654706",
         "stars": [{"kind": "stolen", "amount": 1, "date": 1}, {"kind": "topUp", "amount": 0, "date": 1}, {"kind": "topUp", "amount": 1}, 5, {"kind": "topUp", "amount": 2, "date": 3}],
         "gram": {"operations": [{"kind": "sent", "amount": -1, "date": 1}, {"kind": "sent", "amount": 1, "date": 99999999999}, {"kind": "received", "amount": 4, "date": 5, "user": -7}], "lastIncomingId": -1},
         "look": {"status": "5", "statusUntil": 100, "nameColor": 1000, "backgroundEmoji": "x", "profileColor": -1, "profileBackgroundEmoji": 0},
         "lookKept": "true"}
        """#, account: account, now: 200))
        XCTAssertEqual(histories.stars, [AstraStarsOperation(kind: .topUp, amount: 2, date: 3)])
        XCTAssertEqual(histories.gram, [AstraGramOperation(kind: .received, amount: 4, date: 5)])
        XCTAssertNil(histories.lastIncomingId)
        XCTAssertEqual(histories.look, AstraTransferLook())
        XCTAssertFalse(histories.isLookKept)
    }

    /// The card and the collections: what no app could have written is dropped, and a file without them says nothing of them.
    func testCardAndCollections() throws {
        let account = self.peer(987654711)
        let value = try XCTUnwrap(self.read(#"""
        {"id": "987654711",
         "card": [{"ref": "o5", "x": 0.5, "y": 0.5, "angle": 0, "scale": 9, "color": true}, {"ref": "o5", "x": 0.1, "y": 0.1, "angle": 0, "scale": 1}, {"ref": "x1", "x": 0.5, "y": 0.5, "angle": 0, "scale": 1}, {"ref": "r6", "x": 2, "y": 0.5, "angle": 0, "scale": 1}, {"ref": "r7", "x": 0.5}, 5],
         "collections": {"1": ["o5", "o5", "r0", "rx", 7, "r6"], "0": ["o5"], "x": ["o5"], "2": [], "3": "o5"}}
        """#, account: account))
        XCTAssertEqual(value.card, [AstraCardGift(ref: "o5", x: 0.5, y: 0.5, angle: 0.0, scale: 1.1, isColor: true)])
        XCTAssertEqual(value.collections, ["1": ["o5", "r6"]])
        let old = try XCTUnwrap(self.read(#"{"id": "987654711"}"#, account: account))
        XCTAssertNil(old.card)
        XCTAssertNil(old.collections)
    }

    /// Nobody hidden with a passcode is named in the file.
    func testHiddenPeersAreLeftOut() throws {
        let account = self.peer(987654707)
        let hidden: Set<EnginePeer.Id> = [self.peer(777), self.channel(1_234_567_890)]
        let object = try self.written(AstraDeviceTransfer.object(self.fullAccount(), accountPeerId: account, isHidden: { hidden.contains($0) }))
        let value = try XCTUnwrap(AstraDeviceTransfer.readAccount(object, accountPeerId: account, now: 0))
        XCTAssertNil(value.own?.channelId)
        XCTAssertNil(value.own?.channelName)
        XCTAssertEqual(value.stars?.map { $0.user }, [nil, nil])
        XCTAssertEqual(value.gram?.map { $0.user }, [nil, nil])
        XCTAssertEqual(value.stars?.first?.amount, 50)
    }

    /// The balance comes with the last transfer counted on it: those this device got later are added, the others are not.
    func testIncomingIsCountedOnce() {
        let account = self.peer(987654708)
        self.clear(account)
        let first = AstraIncomingGram(id: 5, from: 777, amount: 10, date: 1)
        let second = AstraIncomingGram(id: 6, from: 777, amount: 20, date: 2)
        let third = AstraIncomingGram(id: 7, from: 777, amount: 40, date: 3)
        XCTAssertTrue(AstraGramTransfer.takeIncoming([second, first], accountPeerId: account))
        XCTAssertEqual(AstraOwnProfile.values(accountPeerId: account).wallet, 30)

        // Made after the first transfer, with another 100 on the balance.
        var own = AstraOwnProfileValues()
        own.wallet = 110
        AstraDeviceTransfer.replaceValues(with: AstraTransferAccount(own: own, stars: [AstraStarsOperation(kind: .topUp, amount: 1, date: 1)], gram: [AstraGramOperation(kind: .received, amount: 10, date: 1, user: 777)], lastIncomingId: 5), accountPeerId: account)
        XCTAssertEqual(AstraOwnProfile.values(accountPeerId: account).wallet, 130)
        XCTAssertEqual(AstraGramTransfer.operations(accountPeerId: account).map { $0.amount }, [20, 10])
        XCTAssertEqual(AstraStarsHistory.operations(accountPeerId: account).map { $0.amount }, [1])
        XCTAssertFalse(AstraGramTransfer.takeIncoming([second, first], accountPeerId: account))

        // Made after a transfer this device has not heard of yet.
        own.wallet = 170
        AstraDeviceTransfer.replaceValues(with: AstraTransferAccount(own: own, gram: [], lastIncomingId: 7), accountPeerId: account)
        XCTAssertFalse(AstraGramTransfer.takeIncoming([third, second, first], accountPeerId: account))
        XCTAssertEqual(AstraOwnProfile.values(accountPeerId: account).wallet, 170)

        // Without the balance, what is counted on this device's stays so.
        AstraDeviceTransfer.replaceValues(with: AstraTransferAccount(lastIncomingId: 0), accountPeerId: account)
        XCTAssertFalse(AstraGramTransfer.takeIncoming([third, second, first], accountPeerId: account))
        XCTAssertEqual(AstraOwnProfile.values(accountPeerId: account).wallet, 170)
        self.clear(account)
    }

    func testOrigin() throws {
        let origin = AstraTransferOrigin(device: "abc", platform: "ios", date: 1_700_000_000)
        XCTAssertEqual(AstraDeviceTransfer.readOrigin(try self.written(AstraDeviceTransfer.originObject(origin))), origin)
        XCTAssertNil(AstraDeviceTransfer.readOrigin(["platform": "ios"]))
        XCTAssertNil(AstraDeviceTransfer.readOrigin(nil))
    }

    /// Only a file the account itself put in its own Saved Messages is taken.
    func testFileInMessage() {
        let account = self.peer(987654709)
        let other = self.peer(987654710)
        func user(_ id: EnginePeer.Id) -> TelegramUser {
            return TelegramUser(id: id, accessHash: nil, firstName: "Test", lastName: nil, username: nil, phone: nil, photo: [], botInfo: nil, restrictionInfo: nil, flags: [], emojiStatus: nil, usernames: [], storiesHidden: nil, nameColor: nil, backgroundEmojiId: nil, profileColor: nil, profileBackgroundEmojiId: nil, subscriberCount: nil, verificationIconFileId: nil)
        }
        func isTaken(chat: EnginePeer.Id, author: EnginePeer.Id, name: String = AstraDeviceTransfer.fileName, size: Int64? = 1000, isForwarded: Bool = false) -> Bool {
            let file = TelegramMediaFile(fileId: MediaId(namespace: Namespaces.Media.CloudFile, id: 1), partialReference: nil, resource: LocalFileMediaResource(fileId: 1), previewRepresentations: [], videoThumbnails: [], immediateThumbnailData: nil, mimeType: "application/json", size: size, attributes: [.FileName(fileName: name)], alternativeRepresentations: [])
            let forwardInfo = isForwarded ? MessageForwardInfo(author: user(other), source: nil, sourceMessageId: nil, date: 1, authorSignature: nil, psaType: nil, flags: []) : nil
            let message = Message(stableId: 1, stableVersion: 0, id: MessageId(peerId: chat, namespace: Namespaces.Message.Cloud, id: 1), globallyUniqueId: nil, groupingKey: nil, groupInfo: nil, threadId: nil, timestamp: 1, flags: [], tags: [], globalTags: [], localTags: [], customTags: [], forwardInfo: forwardInfo, author: user(author), text: "", attributes: [], media: [file], peers: SimpleDictionary(), associatedMessages: SimpleDictionary(), associatedMessageIds: [], associatedMedia: [:], associatedThreadInfo: nil, associatedStories: [:])
            return AstraDeviceTransfer.file(in: EngineMessage(message), accountPeerId: account) != nil
        }
        XCTAssertTrue(isTaken(chat: account, author: account))
        XCTAssertFalse(isTaken(chat: other, author: account))
        XCTAssertFalse(isTaken(chat: account, author: other))
        XCTAssertFalse(isTaken(chat: account, author: account, name: "AstraGram-backup.json"))
        XCTAssertFalse(isTaken(chat: account, author: account, size: AstraDeviceTransfer.maxFileSize))
        XCTAssertFalse(isTaken(chat: account, author: account, size: nil))
        XCTAssertFalse(isTaken(chat: account, author: account, isForwarded: true))
    }
}
