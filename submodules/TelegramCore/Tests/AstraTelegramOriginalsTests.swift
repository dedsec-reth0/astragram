import XCTest
@testable import TelegramCore

/// What AstraGram adds around Telegram's own functions: its AI after the AI editor's limit.
final class AstraTelegramOriginalsTests: XCTestCase {
    private let text = ComposedRichMessage.plain(text: "привет как дила", entities: [])

    func testFallbackAsksForWhatTheEditorWasAsked() {
        XCTAssertEqual(AstraComposeFallback.request(text: self.text, mode: .proofread)?.text, "привет как дила")
        XCTAssertEqual(AstraComposeFallback.request(text: self.text, mode: .stylize(emojify: false, style: .prompt("As a pirate")))?.system.contains("As a pirate"), true)
        XCTAssertEqual(AstraComposeFallback.request(text: self.text, mode: .stylize(emojify: true, style: .neutral))?.system.contains("emoji"), true)
        XCTAssertEqual(AstraComposeFallback.request(text: .empty, mode: .generate(prompt: "Поздравь"))?.text, "Поздравь")
    }

    func testFallbackLeavesToTelegramWhatItCannotDo() {
        XCTAssertNil(AstraComposeFallback.request(text: .empty, mode: .proofread))
        XCTAssertNil(AstraComposeFallback.request(text: self.text, mode: .stylize(emojify: false, style: .neutral)))
        XCTAssertNil(AstraComposeFallback.request(text: self.text, mode: .stylize(emojify: true, style: .style(.custom(id: 1, accessHash: 2)))))
        XCTAssertNil(AstraComposeFallback.request(text: self.text, mode: .translate(toLanguage: "en", emojify: false, style: .neutral)))
    }

    func testRegistrationMonth() {
        XCTAssertEqual(AstraRegistrationMonth("03.2016")?.month, 3)
        XCTAssertEqual(AstraRegistrationMonth("03.2016")?.year, 2016)
        for value in [nil, "", "2016", "13.2016", "00.2016", "03.16", "a.b"] as [String?] {
            XCTAssertNil(AstraRegistrationMonth(value))
        }
    }

    private func user(_ id: EnginePeer.Id, flags: UserInfoFlags) -> TelegramUser {
        return TelegramUser(id: id, accessHash: nil, firstName: nil, lastName: nil, username: nil, phone: nil, photo: [], botInfo: nil, restrictionInfo: nil, flags: flags, emojiStatus: nil, usernames: [], storiesHidden: nil, nameColor: nil, backgroundEmojiId: nil, profileColor: nil, profileBackgroundEmojiId: nil, subscriberCount: nil, verificationIconFileId: nil)
    }

    /// Local Premium must not pass for the server's: transcription would go to its limited trial.
    func testServerPremiumIsNotLocalPremium() {
        let peerId = EnginePeer.Id(namespace: Namespaces.Peer.CloudUser, id: EnginePeer.Id.Id._internalFromInt64Value(987654321))
        let hadLocalPremium = AstraGramSettings.current.localPremium
        defer {
            AstraGramSettings.update { $0.localPremium = hadLocalPremium }
        }
        AstraLocalPremium.registerAccount(peerId)

        AstraGramSettings.update { $0.localPremium = true }
        XCTAssertFalse(AstraLocalPremium.isPremiumOnServer(isPremium: true, accountPeerId: peerId))
        XCTAssertFalse(AstraLocalPremium.isPremiumOnServer(isPremium: false, accountPeerId: peerId))

        // Real Premium counts beside Local Premium, and stops counting when it ends.
        AstraLocalPremium.noteServerPremium(.user(self.user(peerId, flags: [.isPremium])))
        XCTAssertTrue(AstraLocalPremium.isPremiumOnServer(isPremium: true, accountPeerId: peerId))
        AstraLocalPremium.noteServerPremium(.user(self.user(peerId, flags: [])))
        XCTAssertFalse(AstraLocalPremium.isPremiumOnServer(isPremium: true, accountPeerId: peerId))

        AstraGramSettings.update { $0.localPremium = false }
        XCTAssertTrue(AstraLocalPremium.isPremiumOnServer(isPremium: true, accountPeerId: peerId))
    }
}
