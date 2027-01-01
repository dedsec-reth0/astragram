import Foundation
import UIKit
import SwiftSignalKit
import TelegramCore
import AccountContext

/// AstraGram: the AstraGram badge, kept in step with the "AstraGram badge" switch, and the question whether to show it.
///
/// Telegram drops invisible characters from names, so the mark the first versions put in the name never reached anyone.
/// The badge now goes through the streak bot's server: with the switch on, AstraGram connects the bot (as for a
/// streak), tells the server, and gets back everyone who shows the badge, at launch and every half hour. A mark an
/// older version left in the account's name is taken out.
public enum AstraBadgeSync {
    private static var disposables: [EnginePeer.Id: Disposable] = [:]
    private static var timers: [EnginePeer.Id: SwiftSignalKit.Timer] = [:]
    /// The account (session) the state above was started for: a new login of the same account gets a new one.
    private static var accountIds: [EnginePeer.Id: ObjectIdentifier] = [:]
    /// The bot is connected for the badge at most once per account in a session.
    private static var linkTried = Set<EnginePeer.Id>()
    /// The old name mark is taken out at most once per account in a session.
    private static var nameCleaned = Set<EnginePeer.Id>()
    private static var didAsk = false
    private static let refreshInterval: Double = 30.0 * 60.0
    /// When each account's list was last asked for. The timer stands still while the app is in the background, so the
    /// list could stay hours old: coming back to the app asks again when it is older than `returnInterval`.
    private static var lastRefresh: [EnginePeer.Id: Double] = [:]
    private static let returnInterval: Double = 5.0 * 60.0
    /// With more people than this to ask about, coming back asks only after `refreshInterval`: the server lets an
    /// account check 6000 IDs an hour, and the gifts and the people seen take from the same allowance.
    private static let returnMaxCount = 300
    private static var lastCheckCount: [EnginePeer.Id: Int] = [:]
    private static var activeDisposables: [EnginePeer.Id: Disposable] = [:]

    /// The account on screen: the people seen (`AstraBadge.seenUpdates`) are asked about with its token.
    private static weak var seenContext: AccountContext?
    private static var seenDisposable: Disposable?
    private static var isSeenScheduled = false
    private static let seenBatch = 300
    /// At most this many people seen are asked about in an hour, out of the allowance above.
    private static let seenHourLimit = 1000
    private static var seenHour: (start: Double, count: Int) = (0.0, 0)

    public static func start(context: AccountContext) {
        let peerId = context.account.peerId
        AstraBadgeSync.startSeen(context: context)
        // Visual gifts are asked again on every switch to the account (at most once a minute).
        AstraVisualGifts.start(context: context)
        if let existing = AstraBadgeSync.disposables[peerId] {
            if AstraBadgeSync.accountIds[peerId] == ObjectIdentifier(context.account) {
                return
            }
            // A new login of the same account: the state bound to the old, logged-out context goes, so the refreshes
            // use the new one (and the old account is not kept alive). The old account is retained until here, so its
            // identifier cannot have been reused by the new one.
            existing.dispose()
            AstraBadgeSync.disposables[peerId] = nil
            AstraBadgeSync.timers[peerId]?.invalidate()
            AstraBadgeSync.timers[peerId] = nil
        }
        AstraBadgeSync.accountIds[peerId] = ObjectIdentifier(context.account)
        let enabled = AstraGramSettings.signal
        |> map { settings -> Bool in
            return settings.astraBadge
        }
        |> distinctUntilChanged
        var isFirst = true
        AstraBadgeSync.disposables[peerId] = (enabled
        |> deliverOnMainQueue).start(next: { enabled in
            let wasFirst = isFirst
            isFirst = false
            AstraBadgeSync.timers[peerId]?.invalidate()
            AstraBadgeSync.timers[peerId] = nil
            AstraBadge.setNotesSeen(enabled)
            if enabled {
                // A little after launch, so the bot lookup does not compete with the first chat list load.
                AstraBadgeSync.timers[peerId] = SwiftSignalKit.Timer(timeout: 3.0, repeat: false, completion: {
                    AstraBadgeSync.refresh(context: context)
                    let timer = SwiftSignalKit.Timer(timeout: AstraBadgeSync.refreshInterval, repeat: true, completion: {
                        // Coming back to the app may have asked just now.
                        if let last = AstraBadgeSync.lastRefresh[peerId], abs(CFAbsoluteTimeGetCurrent() - last) < AstraBadgeSync.refreshInterval - 5.0 * 60.0 {
                            return
                        }
                        AstraBadgeSync.refresh(context: context)
                    }, queue: Queue.mainQueue())
                    AstraBadgeSync.timers[peerId] = timer
                    timer.start()
                }, queue: Queue.mainQueue())
                AstraBadgeSync.timers[peerId]?.start()
            } else {
                AstraBadge.setUsers([], accountPeerId: peerId)
                // Switched off now: the server forgets the badge (it was never on if off at launch).
                if !wasFirst {
                    AstraStreakBot.badge(accountPeerId: peerId, show: false, completion: { _ in })
                }
            }
        })
        AstraBadgeSync.activeDisposables[peerId]?.dispose()
        AstraBadgeSync.activeDisposables[peerId] = (context.sharedContext.applicationBindings.applicationIsActive
        |> distinctUntilChanged
        |> filter { $0 }
        |> deliverOnMainQueue).start(next: { [weak context] _ in
            // Never asked in this session: the launch timer above does it.
            let interval = (AstraBadgeSync.lastCheckCount[peerId] ?? 0) > AstraBadgeSync.returnMaxCount ? AstraBadgeSync.refreshInterval : AstraBadgeSync.returnInterval
            guard let context, let last = AstraBadgeSync.lastRefresh[peerId], abs(CFAbsoluteTimeGetCurrent() - last) > interval else {
                return
            }
            AstraBadgeSync.refresh(context: context)
        })
        AstraBadgeSync.cleanOldNameMark(context: context)

        if !AstraGramSettings.current.astraBadgeAsked && !AstraBadgeSync.didAsk {
            AstraBadgeSync.didAsk = true
            let isRussian = context.sharedContext.currentPresentationData.with { $0 }.strings.baseLanguageCode.astraUsesRussianTexts
            Queue.mainQueue().after(2.0, {
                AstraBadgeSync.ask(isRussian: isRussian)
            })
        }
    }

    /// The people whose names are drawn in groups, member lists, searches and titles are asked about too, a second
    /// after they are seen, so the badge shows beside people the account has no chat with.
    private static func startSeen(context: AccountContext) {
        if AstraBadgeSync.seenContext !== context {
            // Whoever is waiting was seen in the other account; drawn again, they are noted again.
            AstraBadge.dropPendingSeen()
            AstraBadgeSync.seenContext = context
        }
        if AstraBadgeSync.seenDisposable == nil {
            AstraBadgeSync.seenDisposable = (AstraBadge.seenUpdates |> deliverOnMainQueue).start(next: { _ in
                AstraBadgeSync.scheduleSeen(after: 1.0)
            })
        }
    }

    private static func scheduleSeen(after delay: Double) {
        if AstraBadgeSync.isSeenScheduled {
            return
        }
        AstraBadgeSync.isSeenScheduled = true
        Queue.mainQueue().after(delay, {
            AstraBadgeSync.isSeenScheduled = false
            AstraBadgeSync.askSeen()
        })
    }

    private static func askSeen() {
        guard let context = AstraBadgeSync.seenContext, AstraGramSettings.current.astraBadge, AstraStreakBot.isAvailable, AstraBadge.hasPendingSeen else {
            return
        }
        let now = CFAbsoluteTimeGetCurrent()
        if abs(now - AstraBadgeSync.seenHour.start) >= 3600.0 {
            AstraBadgeSync.seenHour = (now, 0)
        }
        let left = AstraBadgeSync.seenHourLimit - AstraBadgeSync.seenHour.count
        if left <= 0 {
            AstraBadgeSync.scheduleSeen(after: max(1.0, AstraBadgeSync.seenHour.start + 3600.0 - now))
            return
        }
        let ids = AstraBadge.takeSeen(count: min(left, AstraBadgeSync.seenBatch))
        AstraBadgeSync.seenHour.count += ids.count
        let peerId = context.account.peerId
        AstraStreakBot.badge(accountPeerId: peerId, show: true, check: ids, completion: { result in
            Queue.mainQueue().async {
                guard AstraGramSettings.current.astraBadge else {
                    return
                }
                switch result {
                case let .users(users):
                    AstraBadge.mergeUsers(asked: Set(ids), showing: users, accountPeerId: peerId)
                case .notLinked, .failed:
                    // `refresh` connects the bot when it is not connected.
                    AstraBadge.seenFailed(ids)
                }
            }
        })
        if AstraBadge.hasPendingSeen {
            AstraBadgeSync.scheduleSeen(after: 1.0)
        }
    }

    /// Who to ask the server about: the people in the chat list (archive included) and the contacts. The server answers
    /// only for the IDs it is asked about, so nobody gets the whole list.
    static func candidates(context: AccountContext) -> Signal<[Int64], NoError> {
        let peerId = context.account.peerId
        // Right after launch or an account switch the chat list may still be loading (an empty list would ask about
        // nobody): wait for it, at most 10 s.
        func loaded(_ group: EngineChatList.Group, _ count: Int) -> Signal<EngineChatList, NoError> {
            let list = context.engine.messages.chatList(group: group, count: count)
            return (list |> filter { !$0.isLoading } |> take(1))
            |> timeout(10.0, queue: Queue.concurrentDefaultQueue(), alternate: list |> take(1))
        }
        return combineLatest(
            loaded(.root, 400),
            loaded(.archive, 200),
            context.engine.data.get(TelegramEngine.EngineData.Item.Contacts.List(includePresences: false))
        )
        |> map { chatList, archive, contacts -> [Int64] in
            var ids = Set<Int64>()
            for item in chatList.items + archive.items {
                let id = item.renderedPeer.peerId
                if id.namespace == Namespaces.Peer.CloudUser {
                    ids.insert(id.id._internalGetInt64Value())
                }
            }
            for peer in contacts.peers {
                ids.insert(peer.id.id._internalGetInt64Value())
            }
            ids.remove(peerId.id._internalGetInt64Value())
            return Array(ids.prefix(1000))
        }
    }

    /// Stops asking for an account that was logged out on this device.
    static func stop(_ peerId: EnginePeer.Id) {
        AstraBadgeSync.disposables[peerId]?.dispose()
        AstraBadgeSync.disposables[peerId] = nil
        AstraBadgeSync.timers[peerId]?.invalidate()
        AstraBadgeSync.timers[peerId] = nil
        AstraBadgeSync.activeDisposables[peerId]?.dispose()
        AstraBadgeSync.activeDisposables[peerId] = nil
        AstraBadgeSync.accountIds[peerId] = nil
        AstraBadgeSync.lastRefresh[peerId] = nil
        AstraBadgeSync.linkTried.remove(peerId)
    }

    private static func refresh(context: AccountContext) {
        let peerId = context.account.peerId
        guard AstraGramSettings.current.astraBadge, AstraStreakBot.isAvailable else {
            return
        }
        AstraBadgeSync.lastRefresh[peerId] = CFAbsoluteTimeGetCurrent()
        let _ = (AstraBadgeSync.candidates(context: context) |> deliverOnMainQueue).start(next: { candidates in
        // The people whose profiles were opened go along (first: the server takes 1000), so their badge stays.
        let extra = AstraVisualGifts.extraLookups[peerId] ?? Set()
        let check = Array((Array(extra) + candidates.filter { !extra.contains($0) }).prefix(1000))
        AstraBadgeSync.lastCheckCount[peerId] = check.count
        AstraStreakBot.badge(accountPeerId: peerId, show: true, check: check, completion: { result in
            Queue.mainQueue().async {
                guard AstraGramSettings.current.astraBadge else {
                    return
                }
                switch result {
                case let .users(ids):
                    // People seen elsewhere keep what the server said about them.
                    AstraBadge.mergeUsers(asked: Set(check), showing: ids.union([peerId.id._internalGetInt64Value()]), accountPeerId: peerId)
                    AstraBadge.markSeenAsked(Set(check))
                case .notLinked:
                    // Connected once per session; the server may take a moment to know the new token, so the
                    // list is asked again a little later.
                    // Not an account that said no, or whose data was deleted (`AstraBotGate.isDeclined`).
                    if AstraBadgeSync.linkTried.contains(peerId) || AstraBotGate.isDeclined(accountPeerId: peerId) {
                        return
                    }
                    AstraBadgeSync.linkTried.insert(peerId)
                    AstraStreakBot.linkSilently(context: context, completion: { linked in
                        if linked {
                            Queue.mainQueue().after(15.0, {
                                AstraBadgeSync.refresh(context: context)
                            })
                        }
                    })
                case .failed:
                    break
                }
            }
        })
        })
    }

    /// Takes the invisible mark an older AstraGram put in the account's name out of it.
    private static func cleanOldNameMark(context: AccountContext) {
        let peerId = context.account.peerId
        if AstraBadgeSync.nameCleaned.contains(peerId) {
            return
        }
        AstraBadgeSync.nameCleaned.insert(peerId)
        let _ = (context.engine.data.get(TelegramEngine.EngineData.Item.Peer.Peer(id: peerId))
        |> deliverOnMainQueue).start(next: { peer in
            guard case let .user(user)? = peer else {
                return
            }
            let firstName = user.firstName ?? ""
            let lastName = user.lastName ?? ""
            if !AstraBadge.contains(firstName) && !AstraBadge.contains(lastName) {
                return
            }
            let updatedFirstName = AstraBadge.removing(from: firstName)
            if updatedFirstName.isEmpty {
                return
            }
            let _ = context.engine.accountData.updateAccountPeerName(firstName: updatedFirstName, lastName: AstraBadge.removing(from: lastName)).startStandalone()
        })
    }

    /// Turns the badge off and takes the mark out of this account's name now, whatever this session sent before.
    /// `completion` gets whether there was a mark to take out.
    public static func clearName(context: AccountContext, completion: @escaping (Bool) -> Void) {
        let peerId = context.account.peerId
        AstraGramSettings.update { $0.astraBadgeAsked = true; $0.astraBadge = false }
        let _ = (context.engine.data.get(TelegramEngine.EngineData.Item.Peer.Peer(id: peerId))
        |> deliverOnMainQueue).start(next: { peer in
            guard case let .user(user)? = peer else {
                completion(false)
                return
            }
            let firstName = user.firstName ?? ""
            let lastName = user.lastName ?? ""
            if !AstraBadge.contains(firstName) && !AstraBadge.contains(lastName) {
                completion(false)
                return
            }
            let _ = context.engine.accountData.updateAccountPeerName(firstName: AstraBadge.removing(from: firstName), lastName: AstraBadge.removing(from: lastName)).startStandalone()
            completion(true)
        })
    }

    private static func ask(isRussian: Bool) {
        guard let top = astraTopViewController() else {
            // Asked at the next launch instead.
            AstraBadgeSync.didAsk = false
            return
        }
        let title = isRussian ? "Значок AstraGram" : "AstraGram Badge"
        let message = isRussian
            ? "Другие пользователи AstraGram увидят рядом с вашим именем значок AstraGram, а вы — у них.\n\nДля этого AstraGram подключит бота огоньков AstraGram (без сообщений в его чат) и сообщит его серверу ваш Telegram ID. Сервер отдаёт список ID со значком только приложениям AstraGram, у которых значок тоже включён. Ваше имя не меняется.\n\nЗначок ничего не подтверждает: не доверяйте человеку только из-за него.\n\nИзменить можно в настройках AstraGram → «Оформление»."
            : "Other AstraGram users will see an AstraGram badge beside your name, and you beside theirs.\n\nFor this AstraGram connects the AstraGram streak bot (with no message in its chat) and tells its server your Telegram ID. The server gives the list of IDs with the badge only to AstraGram apps that show the badge too. Your name is not changed.\n\nThe badge proves nothing: do not trust someone because of it alone.\n\nYou can change this in AstraGram settings → Look."
        let alert = UIAlertController(title: title, message: message, preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: isRussian ? "Не показывать" : "Don't Show", style: .cancel, handler: { _ in
            AstraGramSettings.update { $0.astraBadgeAsked = true; $0.astraBadge = false }
        }))
        alert.addAction(UIAlertAction(title: isRussian ? "Показывать" : "Show", style: .default, handler: { _ in
            AstraGramSettings.update { $0.astraBadgeAsked = true; $0.astraBadge = true }
        }))
        alert.astraFollowTheme()
        top.present(alert, animated: true)
    }
}
