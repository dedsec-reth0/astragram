import XCTest
@testable import TelegramCore

/// AstraGram's settings read from a backup file, which may be somebody else's or damaged, and their reset.
final class AstraSettingsImportTests: XCTestCase {
    private func imported(_ file: AstraGramSettingsValues, over previous: AstraGramSettingsValues) -> AstraGramSettingsValues {
        var result = file
        result.adjustForImport(replacing: previous)
        return result
    }

    func testAFileDoesNotTurnPrivacyChoicesBack() {
        var previous = AstraGramSettingsValues.default
        previous.serverConnection = false
        previous.botWidgets = false
        previous.hideOwnPhone = true
        previous.showOthersVisualMarks = true
        previous.biometricForAstraGram = true
        previous.blockThirdPartyKeyboards = true
        previous.lockedChats = [1, 2]
        var file = AstraGramSettingsValues.default
        file.serverConnection = true
        file.botWidgets = true
        file.hideOwnPhone = false
        file.showOthersVisualMarks = false
        file.biometricForAstraGram = false
        file.blockThirdPartyKeyboards = false
        file.lockedChats = [2, 3]
        let result = self.imported(file, over: previous)
        XCTAssertFalse(result.serverConnection)
        XCTAssertFalse(result.botWidgets)
        XCTAssertTrue(result.hideOwnPhone)
        XCTAssertTrue(result.showOthersVisualMarks)
        XCTAssertTrue(result.biometricForAstraGram)
        XCTAssertTrue(result.blockThirdPartyKeyboards)
        XCTAssertEqual(Set(result.lockedChats), [1, 2, 3])
    }

    func testAFileKeepsThisDevicesSecretsAndBadge() {
        var previous = AstraGramSettingsValues.default
        previous.aiApiKey = "own key"
        previous.aiEndpoint = "https://own.example"
        previous.streakBotURL = "https://own-bot.example"
        var file = AstraGramSettingsValues.default
        file.aiEndpoint = "https://other.example"
        file.streakBotURL = "https://other-bot.example"
        file.astraBadge = true
        let result = self.imported(file, over: previous)
        XCTAssertEqual(result.aiApiKey, "own key")
        XCTAssertEqual(result.aiEndpoint, "https://own.example")
        XCTAssertEqual(result.streakBotURL, "https://own-bot.example")
        XCTAssertFalse(result.astraBadge)
    }

    func testAFileStillBringsItsOtherSettings() {
        var file = AstraGramSettingsValues.default
        file.chatListTitle = "Title"
        file.keptMediaLimitGB = 20
        file.glassMaterial = 2
        file.hideInAppSwitcher = true
        file.serverConnection = false
        let result = self.imported(file, over: .default)
        XCTAssertEqual(result.chatListTitle, "Title")
        XCTAssertEqual(result.keptMediaLimitGB, 20)
        XCTAssertEqual(result.glassMaterial, 2)
        XCTAssertTrue(result.hideInAppSwitcher)
        XCTAssertFalse(result.serverConnection)
    }

    func testNumbersFromAFileFit() {
        var file = AstraGramSettingsValues.default
        file.keptMediaLimitGB = .max
        file.glassMaterial = .max
        var result = self.imported(file, over: .default)
        XCTAssertEqual(result.keptMediaLimitGB, AstraGramSettingsValues.maxKeptMediaLimitGB)
        XCTAssertEqual(result.glassMaterial, 2)
        file.keptMediaLimitGB = .min
        file.glassMaterial = .min
        result = self.imported(file, over: .default)
        XCTAssertEqual(result.keptMediaLimitGB, 0)
        XCTAssertEqual(result.glassMaterial, 0)
    }

    func testTheKeptMediaLimitDoesNotOverflow() {
        XCTAssertNil(AstraDeletedMediaRescue.folderLimit(gigabytes: 0))
        XCTAssertNil(AstraDeletedMediaRescue.folderLimit(gigabytes: -5))
        XCTAssertEqual(AstraDeletedMediaRescue.folderLimit(gigabytes: 2), 2 * 1024 * 1024 * 1024)
        XCTAssertEqual(AstraDeletedMediaRescue.folderLimit(gigabytes: .max), 1000 * 1024 * 1024 * 1024)
    }

    func testResetKeepsWhatProtectsTheUser() {
        var settings = AstraGramSettingsValues.default
        settings.aiApiKey = "own key"
        settings.lockedChats = [1]
        settings.biometricForAstraGram = true
        settings.serverConnection = false
        settings.chatListTitle = "Title"
        settings.reset()
        XCTAssertEqual(settings.aiApiKey, "own key")
        XCTAssertEqual(settings.lockedChats, [1])
        XCTAssertTrue(settings.biometricForAstraGram)
        XCTAssertFalse(settings.serverConnection)
        XCTAssertEqual(settings.chatListTitle, "")
    }

    func testLanguagesWithRussianTexts() {
        for code in ["ru", "RU-raw", "uk", "be"] {
            XCTAssertTrue(code.astraUsesRussianTexts, code)
        }
        XCTAssertFalse("en".astraUsesRussianTexts)
        XCTAssertFalse("".astraUsesRussianTexts)
    }
}
