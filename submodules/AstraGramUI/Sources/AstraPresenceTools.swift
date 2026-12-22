import Foundation
import UIKit
import UserNotifications
import SwiftSignalKit
import TelegramCore
import AccountContext

/// Ghost mode on a schedule: on between the start and end times, off after. A change made by hand inside the window
/// stays until the window ends; the schedule only acts when the window opens and when it closes.
public enum AstraGhostSchedule {
    private static let appliedKey = "astragram.ghostSchedule.applied"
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

    public static func check() {
        let settings = AstraGramSettings.current
        let applied = UserDefaults.standard.bool(forKey: AstraGhostSchedule.appliedKey)
        guard settings.ghostScheduleEnabled else {
            if applied {
                UserDefaults.standard.set(false, forKey: AstraGhostSchedule.appliedKey)
            }
            return
        }
        let inWindow = AstraGhostSchedule.isInWindow(now: Date(), start: settings.ghostScheduleStart, end: settings.ghostScheduleEnd)
        if inWindow && !applied {
            UserDefaults.standard.set(true, forKey: AstraGhostSchedule.appliedKey)
            AstraGramSettings.update { $0.setGhostMode(true) }
        } else if !inWindow && applied {
            UserDefaults.standard.set(false, forKey: AstraGhostSchedule.appliedKey)
            AstraGramSettings.update { $0.setGhostMode(false) }
        }
    }

    /// Checks now and every 30 seconds while the app runs.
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

    public static func start(context: AccountContext) {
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
        let presences = watched
        |> mapToSignal { ids -> Signal<[EnginePeer.Id: (EnginePeer.Presence?, EnginePeer?)], NoError> in
            if ids.isEmpty {
                return .single([:])
            }
            return context.engine.data.subscribe(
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
                    AstraOnlineAlerts.notify(context: context, peer: peer)
                }
                previous[id] = online
            }
            AstraOnlineAlerts.wasOnline[accountPeerId] = previous.filter { values[$0.key] != nil }
        })
    }

    private static func notify(context: AccountContext, peer: EnginePeer) {
        let presentationData = context.sharedContext.currentPresentationData.with { $0 }
        let strings = AstraStrings(presentationData.strings)
        let name = peer.displayTitle(strings: presentationData.strings, displayOrder: presentationData.nameDisplayOrder)
        let content = UNMutableNotificationContent()
        content.title = name
        content.body = strings.onlineAlertBody
        content.sound = .default
        let request = UNNotificationRequest(identifier: "astragram.online.\(peer.id.toInt64()).\(Int(Date().timeIntervalSince1970))", content: content, trigger: nil)
        UNUserNotificationCenter.current().add(request)
    }
}
