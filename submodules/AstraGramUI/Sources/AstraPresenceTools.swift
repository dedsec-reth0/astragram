import Foundation
import UIKit
import UserNotifications
import SwiftSignalKit
import TelegramCore
import AccountContext

/// Ghost mode on a schedule: on between the start and end times, then the switches as they were before. A change made by
/// hand inside the window stays until the window ends; the schedule only acts when the window opens and when it closes.
public enum AstraGhostSchedule {
    private static let appliedKey = "astragram.ghostSchedule.applied"
    private static let savedFlagsKey = "astragram.ghostSchedule.savedFlags"
    private static var timer: Foundation.Timer?

    static func isInWindow(now: Date, start: Int, end: Int) -> Bool {
        let components = Calendar.current.dateComponents([.hour, .minute], from: now)
        let minute = (components.hour ?? 0) * 60 + (components.minute ?? 0)
        if start == end {
            return false
        }
        if start < end {
            return minute >= start && minute < end
        }
        // The window crosses midnight.
        return minute >= start || minute < end
    }

    private static func readState() -> AstraGhostScheduleState {
        let defaults = UserDefaults.standard
        return AstraGhostScheduleState(applied: defaults.bool(forKey: AstraGhostSchedule.appliedKey), savedFlags: defaults.array(forKey: AstraGhostSchedule.savedFlagsKey) as? [Bool])
    }

    /// The settings with the user's own ghost switches, as they will be after the window: what a backup saves.
    static func settingsOutsideWindow(_ settings: AstraGramSettingsValues) -> AstraGramSettingsValues {
        var settings = settings
        var state = AstraGhostSchedule.readState()
        let _ = state.update(settings: &settings, isInWindow: false)
        return settings
    }

    /// Settings from a file replaced the ones the schedule acted on: it starts anew with them.
    static func settingsReplaced() {
        let defaults = UserDefaults.standard
        defaults.removeObject(forKey: AstraGhostSchedule.appliedKey)
        defaults.removeObject(forKey: AstraGhostSchedule.savedFlagsKey)
        AstraGhostSchedule.check()
    }

    public static func check() {
        let defaults = UserDefaults.standard
        let settings = AstraGramSettings.current
        let isInWindow = AstraGhostSchedule.isInWindow(now: Date(), start: settings.ghostScheduleStart, end: settings.ghostScheduleEnd)
        var state = AstraGhostSchedule.readState()
        // Tried on a copy first: most checks change nothing, and an update is stored and sent to every observer.
        var copy = settings
        guard state.update(settings: &copy, isInWindow: isInWindow) else {
            return
        }
        if let savedFlags = state.savedFlags {
            defaults.set(savedFlags, forKey: AstraGhostSchedule.savedFlagsKey)
        } else {
            defaults.removeObject(forKey: AstraGhostSchedule.savedFlagsKey)
        }
        defaults.set(state.applied, forKey: AstraGhostSchedule.appliedKey)
        AstraGramSettings.update { value in
            value.hideOnlineStatus = copy.hideOnlineStatus
            value.hideReadReceipts = copy.hideReadReceipts
            value.hideStoryViews = copy.hideStoryViews
            value.hideTyping = copy.hideTyping
            value.hideMessageContentsRead = copy.hideMessageContentsRead
        }
    }

    /// Checks now and every 30 seconds while the app runs. The timer stands still while the app is suspended, so
    /// AppDelegate also checks when the app returns to the screen.
    public static func start() {
        if AstraGhostSchedule.timer != nil {
            return
        }
        AstraGhostSchedule.check()
        AstraGhostSchedule.timer = Foundation.Timer.scheduledTimer(withTimeInterval: 30.0, repeats: true, block: { _ in
            AstraGhostSchedule.check()
        })
    }

    public static func format(minutes: Int) -> String {
        return String(format: "%02d:%02d", (minutes / 60) % 24, minutes % 60)
    }
}

/// Counts the time AstraGram is open, for the user's own activity statistics (on this device only).
public enum AstraOpenTimeTracker {
    private static var openedAt: Date?
    private static var observers: [NSObjectProtocol] = []

    public static func start() {
        if !AstraOpenTimeTracker.observers.isEmpty {
            return
        }
        if UIApplication.shared.applicationState == .active {
            AstraOpenTimeTracker.openedAt = Date()
        }
        let center = NotificationCenter.default
        AstraOpenTimeTracker.observers.append(center.addObserver(forName: UIApplication.didBecomeActiveNotification, object: nil, queue: .main, using: { _ in
            AstraOpenTimeTracker.openedAt = Date()
        }))
        AstraOpenTimeTracker.observers.append(center.addObserver(forName: UIApplication.willResignActiveNotification, object: nil, queue: .main, using: { _ in
            if let openedAt = AstraOpenTimeTracker.openedAt {
                AstraOpenTimeTracker.openedAt = nil
                let end = Date()
                DispatchQueue.global(qos: .utility).async {
                    AstraActivityStats.noteOpen(from: openedAt, to: end)
                }
            }
        }))
    }
}

/// A local notification when one of the chosen people comes online. It relies only on the presence Telegram itself
/// sends: someone who hides their last seen from the account never shows as online, and is never reported.
public enum AstraOnlineAlerts {
    private static var disposables: [EnginePeer.Id: Disposable] = [:]
    private static var accounts: [EnginePeer.Id: ObjectIdentifier] = [:]
    /// Whether each watched person was online at the last update, per account.
    private static var wasOnline: [EnginePeer.Id: [EnginePeer.Id: Bool]] = [:]
    /// When each person was last reported. Someone whose status flickers (or who only glances at the app again and
    /// again) is reported once in this time.
    private static var lastAlert: [EnginePeer.Id: Double] = [:]
    private static let alertInterval: Double = 5.0 * 60.0

    /// Watches in every logged-in account, also one not opened since launch, and lets go of the accounts logged out.
    /// Main queue.
    public static func update(contexts: [AccountContext]) {
        let current = Set(contexts.map { $0.account.peerId })
        for accountPeerId in Array(AstraOnlineAlerts.accounts.keys) where !current.contains(accountPeerId) {
            AstraOnlineAlerts.disposables[accountPeerId]?.dispose()
            AstraOnlineAlerts.disposables[accountPeerId] = nil
            AstraOnlineAlerts.accounts[accountPeerId] = nil
            AstraOnlineAlerts.wasOnline[accountPeerId] = nil
        }
        for context in contexts {
            AstraOnlineAlerts.start(context: context)
        }
    }

    private static func start(context: AccountContext) {
        let accountPeerId = context.account.peerId
        if AstraOnlineAlerts.accounts[accountPeerId] == ObjectIdentifier(context.account) {
            return
        }
        AstraOnlineAlerts.accounts[accountPeerId] = ObjectIdentifier(context.account)
        AstraOnlineAlerts.disposables[accountPeerId]?.dispose()
        AstraOnlineAlerts.wasOnline[accountPeerId] = [:]

        let watched = AstraGramSettings.signal
        |> map { settings -> [EnginePeer.Id] in
            // Never the own account (Saved Messages), which the picker of older builds offered.
            return settings.onlineAlertPeerIds.map { EnginePeer.Id($0) }.filter { $0 != accountPeerId }
        }
        |> distinctUntilChanged
        // Not the context: this lives in a static dictionary.
        let engine = context.engine
        let presences = watched
        |> mapToSignal { ids -> Signal<[EnginePeer.Id: (EnginePeer.Presence?, EnginePeer?)], NoError> in
            if ids.isEmpty {
                return .single([:])
            }
            return engine.data.subscribe(
                EngineDataMap(ids.map(TelegramEngine.EngineData.Item.Peer.Presence.init(id:))),
                EngineDataMap(ids.map(TelegramEngine.EngineData.Item.Peer.Peer.init(id:)))
            )
            |> map { presences, peers -> [EnginePeer.Id: (EnginePeer.Presence?, EnginePeer?)] in
                var result: [EnginePeer.Id: (EnginePeer.Presence?, EnginePeer?)] = [:]
                for id in ids {
                    result[id] = (presences[id] ?? nil, peers[id] ?? nil)
                }
                return result
            }
        }
        AstraOnlineAlerts.disposables[accountPeerId] = (presences
        |> deliverOnMainQueue).start(next: { [weak context] values in
            guard let context else {
                return
            }
            let now = Int32(Date().timeIntervalSince1970)
            var previous = AstraOnlineAlerts.wasOnline[accountPeerId] ?? [:]
            for (id, value) in values {
                var online = false
                if let presence = value.0, case let .present(until) = presence.status, until > now {
                    online = true
                }
                // The first value seen for someone only records the state: opening the app is not "came online".
                if let was = previous[id], !was, online, let peer = value.1, Double(now) - (AstraOnlineAlerts.lastAlert[id] ?? 0.0) >= AstraOnlineAlerts.alertInterval {
                    AstraOnlineAlerts.lastAlert[id] = Double(now)
                    let lock = context.sharedContext.appLockContext
                    let _ = (combineLatest(lock.autolockDeadline, lock.isPasscodeLocked)
                    |> take(1)
                    |> deliverOnMainQueue).startStandalone(next: { deadline, isLocked in
                        AstraOnlineAlerts.notify(context: context, peer: peer, hasPasscode: deadline != nil || isLocked)
                    })
                }
                previous[id] = online
            }
            AstraOnlineAlerts.wasOnline[accountPeerId] = previous.filter { values[$0.key] != nil }
        })
    }

    private static func notify(context: AccountContext, peer: EnginePeer, hasPasscode: Bool) {
        // The name must not reach the lock screen for a chat hidden or locked with Face ID after the person was chosen.
        let peerId = peer.id.toInt64()
        let accountPeerId = context.account.peerId.toInt64()
        if !AstraChatLock.canShow(peerId) || AstraHiddenChats.isHidden(peerId, accountPeerId: accountPeerId) {
            return
        }
        let presentationData = context.sharedContext.currentPresentationData.with { $0 }
        let strings = AstraStrings(presentationData.strings)
        let name = peer.displayTitle(strings: presentationData.strings, displayOrder: presentationData.nameDisplayOrder)
        let content = UNMutableNotificationContent()
        // As for messages: behind the passcode, not even who it is about.
        content.title = hasPasscode ? "AstraGram" : name
        content.body = hasPasscode ? strings.onlineAlertHiddenBody : strings.onlineAlertBody
        content.sound = .default
        // As in AstraBackgroundNotifier: a tap opens the chat in its account, and hiding the chat takes this down.
        content.userInfo = [
            "accountId": context.account.id.int64,
            "accountPeerId": accountPeerId,
            "peerId": peerId
        ]
        let identifier = "astragram.online.\(peerId).\(Int(Date().timeIntervalSince1970))"
        let shownContent = hasPasscode ? content : AstraNotificationPhoto.add(to: content, context: context, sender: peer, conversationId: peer.id, groupTitle: nil)
        UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: identifier, content: shownContent, trigger: nil)) { error in
            // iOS can reject the photo; the notification matters more.
            if error != nil && !shownContent.attachments.isEmpty {
                shownContent.attachments = []
                UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: identifier, content: shownContent, trigger: nil))
            }
        }
    }
}
