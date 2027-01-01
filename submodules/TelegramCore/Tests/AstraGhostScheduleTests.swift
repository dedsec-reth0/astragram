import Foundation
import XCTest
import Postbox
@testable import TelegramCore

/// AstraGram ghost mode and activity: the decisions that need no account.
final class AstraGhostScheduleTests: XCTestCase {
    private func settings(schedule: Bool = true, flags: [Bool]) -> AstraGramSettingsValues {
        var settings = AstraGramSettingsValues.default
        settings.ghostScheduleEnabled = schedule
        settings.astraGhostFlags = flags
        return settings
    }

    // MARK: - The schedule

    func testTheWindowGivesTheUsersSwitchesBack() {
        let own = [false, true, true, false, false]
        var settings = self.settings(flags: own)
        var state = AstraGhostScheduleState(applied: false, savedFlags: nil)

        XCTAssertFalse(state.update(settings: &settings, isInWindow: false))
        XCTAssertTrue(state.update(settings: &settings, isInWindow: true))
        XCTAssertTrue(settings.isGhostModeFullyEnabled)
        XCTAssertFalse(state.update(settings: &settings, isInWindow: true))

        XCTAssertTrue(state.update(settings: &settings, isInWindow: false))
        XCTAssertEqual(settings.astraGhostFlags, own)
        XCTAssertEqual(state, AstraGhostScheduleState(applied: false, savedFlags: nil))
    }

    func testTurningTheScheduleOffInsideTheWindowGivesTheSwitchesBack() {
        let own = [false, true, false, false, false]
        var settings = self.settings(flags: own)
        var state = AstraGhostScheduleState(applied: false, savedFlags: nil)
        XCTAssertTrue(state.update(settings: &settings, isInWindow: true))

        settings.ghostScheduleEnabled = false
        XCTAssertTrue(state.update(settings: &settings, isInWindow: true))
        XCTAssertEqual(settings.astraGhostFlags, own)
    }

    func testGhostModeTurnedOffWithTheScheduleStaysOff() {
        var settings = self.settings(schedule: false, flags: [false, false, false, false, false])
        var state = AstraGhostScheduleState(applied: true, savedFlags: [true, true, true, true, true])
        XCTAssertTrue(state.update(settings: &settings, isInWindow: true))
        XCTAssertFalse(settings.isGhostModePartiallyEnabled)
        XCTAssertFalse(state.applied)
    }

    func testAWindowOpenedByAnOlderBuildEndsWithGhostModeOff() {
        var settings = self.settings(flags: [true, true, true, true, true])
        var state = AstraGhostScheduleState(applied: true, savedFlags: nil)
        XCTAssertTrue(state.update(settings: &settings, isInWindow: false))
        XCTAssertFalse(settings.isGhostModePartiallyEnabled)
    }

    // MARK: - Open time, split at midnight

    private func split(_ start: String, _ end: String) -> [TimeInterval] {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Europe/Berlin")!
        let formatter = ISO8601DateFormatter()
        return AstraActivityStats.splitAtMidnight(from: formatter.date(from: start)!, to: formatter.date(from: end)!, calendar: calendar).map { $0.1.timeIntervalSince($0.0) }
    }

    func testAnOrdinaryMidnight() {
        XCTAssertEqual(self.split("2026-06-10T23:30:00+02:00", "2026-06-11T00:10:00+02:00"), [1800, 600])
        XCTAssertEqual(self.split("2026-06-10T12:00:00+02:00", "2026-06-10T12:05:00+02:00"), [300])
    }

    /// 25 October 2026 has 25 hours in Berlin: this never ended.
    func testTheDayTheClocksGoBack() {
        XCTAssertEqual(self.split("2026-10-25T22:50:00+01:00", "2026-10-25T23:20:00+01:00"), [1800])
        XCTAssertEqual(self.split("2026-10-25T23:30:00+01:00", "2026-10-26T00:10:00+01:00"), [1800, 600])
    }

    /// 29 March 2026 has 23 hours there.
    func testTheDayTheClocksGoForward() {
        XCTAssertEqual(self.split("2026-03-29T23:30:00+02:00", "2026-03-30T00:10:00+02:00"), [1800, 600])
    }

    // MARK: - DEDSEC silence

    func testSilenceGivesTheUsersOwnChoiceBack() {
        let on = AstraDedsecSilence.update(current: [true, false], previous: nil, silent: true, isLegacy: false)
        XCTAssertEqual(on.current, [false, false])
        XCTAssertEqual(on.previous, [true, false])

        let again = AstraDedsecSilence.update(current: [true, false], previous: on.previous, silent: true, isLegacy: false)
        XCTAssertEqual(again.current, [true, false], "changed by the user since: not silenced again")

        let off = AstraDedsecSilence.update(current: on.current, previous: on.previous, silent: false, isLegacy: false)
        XCTAssertEqual(off.current, [true, false])
        XCTAssertNil(off.previous)
    }

    func testAnAccountNeverSilencedIsLeftAlone() {
        let off = AstraDedsecSilence.update(current: [false, true], previous: nil, silent: false, isLegacy: false)
        XCTAssertEqual(off.current, [false, true])
        XCTAssertNil(off.previous)
    }

    func testSilenceOfAnOlderBuildEndsWithBothOn() {
        let kept = AstraDedsecSilence.update(current: [false, false], previous: nil, silent: true, isLegacy: true)
        XCTAssertEqual(kept.current, [false, false])
        XCTAssertEqual(kept.previous, [true, true])
    }

    // MARK: - Messages scheduled by "Send via schedule"

    func testOnlyTheMessageScheduledByItselfIsQuiet() {
        let account = PeerId(namespace: Namespaces.Peer.CloudUser, id: PeerId.Id._internalFromInt64Value(1))
        let chat = PeerId(namespace: Namespaces.Peer.CloudUser, id: PeerId.Id._internalFromInt64Value(2))
        let entries = [AstraAutoScheduledMessages.Entry(accountPeerId: account, peerId: chat, time: 1000)]
        func matches(_ accountPeerId: PeerId, _ peerId: PeerId, _ timestamp: Int32) -> Bool {
            return AstraAutoScheduledMessages.matches(entries, accountPeerId: accountPeerId, peerId: peerId, timestamp: timestamp)
        }
        XCTAssertTrue(matches(account, chat, 1000))
        XCTAssertTrue(matches(account, chat, 1010))
        XCTAssertFalse(matches(account, chat, 1100))
        XCTAssertFalse(matches(account, chat, 900))
        XCTAssertFalse(matches(account, account, 1000))
        XCTAssertFalse(matches(chat, chat, 1000))
    }

    /// A forward sent as a copy is downloaded and uploaded first: the time given before that has passed by then.
    func testOnlyAnAutomaticTimeOfACopyIsSetAgain() {
        let sourceId = MessageId(peerId: PeerId(namespace: Namespaces.Peer.CloudUser, id: PeerId.Id._internalFromInt64Value(2)), namespace: Namespaces.Message.Cloud, id: 1)
        func forward(_ time: Int32) -> EnqueueMessage {
            return .forward(source: sourceId, threadId: nil, grouping: .auto, attributes: [OutgoingScheduleInfoMessageAttribute(scheduleTime: time, repeatPeriod: nil)], correlationId: nil)
        }
        func copy(_ time: Int32) -> EnqueueMessage {
            return .message(text: "a", attributes: [OutgoingScheduleInfoMessageAttribute(scheduleTime: time, repeatPeriod: nil)], inlineStickers: [:], mediaReference: nil, threadId: nil, replyToMessageId: nil, replyToStoryId: nil, localGroupingKey: nil, correlationId: nil, bubbleUpEmojiOrStickersets: [])
        }
        func times(original: [EnqueueMessage], prepared: [EnqueueMessage]) -> [Int32]? {
            return AstraAutoScheduledMessages.rescheduledCopies(original: original, prepared: prepared, scheduleTime: 200, isAutomatic: { $0 == 100 })?.compactMap { message in
                return (message.attributes.first as? OutgoingScheduleInfoMessageAttribute)?.scheduleTime
            }
        }
        XCTAssertEqual(times(original: [forward(100), forward(100)], prepared: [copy(100), forward(100)]), [200, 200])
        XCTAssertNil(times(original: [forward(150)], prepared: [copy(150)]))
        XCTAssertNil(times(original: [forward(100)], prepared: [forward(100)]))
        XCTAssertNil(times(original: [copy(100)], prepared: [copy(100)]))
    }

    /// Media with a timer cannot be scheduled: it fails to send.
    func testOnlyMediaWithATimerIsNotSentViaSchedule() {
        func message(media: Bool, timer: Bool) -> EnqueueMessage {
            let image = TelegramMediaImage(imageId: MediaId(namespace: Namespaces.Media.LocalImage, id: 1), representations: [], immediateThumbnailData: nil, reference: nil, partialReference: nil, flags: [])
            let attributes: [MessageAttribute] = timer ? [AutoremoveTimeoutMessageAttribute(timeout: viewOnceTimeout, countdownBeginTime: nil)] : []
            return .message(text: "", attributes: attributes, inlineStickers: [:], mediaReference: media ? .standalone(media: image) : nil, threadId: nil, replyToMessageId: nil, replyToStoryId: nil, localGroupingKey: nil, correlationId: nil, bubbleUpEmojiOrStickersets: [])
        }
        XCTAssertFalse(astraHasMediaTimer([]))
        XCTAssertFalse(astraHasMediaTimer([message(media: true, timer: false), message(media: false, timer: false)]))
        XCTAssertFalse(astraHasMediaTimer([message(media: false, timer: true)]))
        XCTAssertTrue(astraHasMediaTimer([message(media: true, timer: true)]))
        XCTAssertTrue(astraHasMediaTimer([message(media: true, timer: false), message(media: true, timer: true)]))
    }

    // MARK: - A hidden group that became a supergroup

    func testAPushOfAnUpgradedHiddenGroupIsRecognized() {
        let groups: [(title: String, migratedTo: Int64?)] = [(title: "Family", migratedTo: nil), (title: "Work", migratedTo: 7)]
        XCTAssertTrue(AstraHiddenChats.isUpgrade(of: groups, peerId: 5, title: "Family"))
        XCTAssertTrue(AstraHiddenChats.isUpgrade(of: groups, peerId: 7, title: "Renamed"))
        // The supergroup "Work" became is known: another one of that name is another chat.
        XCTAssertFalse(AstraHiddenChats.isUpgrade(of: groups, peerId: 5, title: "Work"))
        XCTAssertFalse(AstraHiddenChats.isUpgrade(of: groups, peerId: 5, title: nil))
        XCTAssertFalse(AstraHiddenChats.isUpgrade(of: [(title: "", migratedTo: nil)], peerId: 5, title: ""))
    }
}
