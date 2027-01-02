import Foundation
import UIKit
import Display
import SwiftSignalKit
import TelegramCore
import TelegramPresentationData
import ItemListUI
import PresentationDataUtils
import AccountContext
import UndoUI
import Security

private func astraIsRussian(_ context: AccountContext) -> Bool {
    return context.sharedContext.currentPresentationData.with { $0 }.strings.baseLanguageCode.astraUsesRussianTexts
}

func astraDaysText(_ count: Int, isRussian: Bool) -> String {
    if !isRussian {
        return count == 1 ? "1 day" : "\(count) days"
    }
    let mod10 = count % 10
    let mod100 = count % 100
    if mod10 == 1 && mod100 != 11 {
        return "\(count) день"
    } else if (2 ... 4).contains(mod10) && !(12 ... 14).contains(mod100) {
        return "\(count) дня"
    } else {
        return "\(count) дней"
    }
}

/// "до 1 дня, до 3 дней": the days after a preposition that takes the genitive.
func astraDaysGenitiveText(_ count: Int) -> String {
    return count % 10 == 1 && count % 100 != 11 ? "\(count) дня" : "\(count) дней"
}

/// The text shown in a profile for a streak.
public func astraStreakSummary(_ state: AstraStreakState?, isRussian: Bool) -> String {
    guard let state = state else {
        return isRussian ? "Не начат" : "Not started"
    }
    if let _ = state.restorableDay {
        return isRussian ? "🔥 \(state.displayCount) · можно восстановить" : "🔥 \(state.displayCount) · can be restored"
    }
    if state.count == 0 {
        return isRussian ? "🔥 0 · сегодня \(min(state.todayMine, AstraStreak.messagesPerDay))/\(AstraStreak.messagesPerDay)" : "🔥 0 · today \(min(state.todayMine, AstraStreak.messagesPerDay))/\(AstraStreak.messagesPerDay)"
    }
    return "🔥 " + astraDaysText(state.count, isRussian: isRussian)
}

// MARK: - The streak bot

/// The bot that keeps a streak for someone without AstraGram: AstraGram sends it the streak numbers (never the texts),
/// and the bot shows them to the other person, reminds them, and takes their restore requests.
public enum AstraStreakBot {
    /// The AstraGram streak bot and its server (astragram/streak-bot). The settings can point elsewhere; empty means these.
    static let defaultUsername = "infoastragram_bot"
    static let defaultURL = "https://astragram-streak-bot.dedsec-reth0.workers.dev"

    public static var username: String {
        let value = AstraGramSettings.current.streakBotUsername.trimmingCharacters(in: CharacterSet(charactersIn: "@ "))
        return value.isEmpty ? AstraStreakBot.defaultUsername : value
    }

    static var serverURL: String {
        let value = AstraGramSettings.current.streakBotURL.trimmingCharacters(in: .whitespacesAndNewlines)
        return value.isEmpty ? AstraStreakBot.defaultURL : value
    }

    /// Whether the app talks to the server at all: the user can turn the connection off (Privacy & Data), and then
    /// nothing is sent — no login, hello, streaks, badge or gift lookups — and the bot screen is not shown.
    public static var isAvailable: Bool {
        return AstraGramSettings.current.serverConnection && !AstraStreakBot.username.isEmpty && AstraStreakBot.serverURL.hasPrefix("https://")
    }

    public static var link: String {
        return "https://t.me/\(AstraStreakBot.username)"
    }

    // The token that proves to the bot's server which account sends the numbers: in the Keychain, one per account.
    private static func keychainQuery(_ accountPeerId: EnginePeer.Id) -> [String: Any] {
        return [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: "org.astragram.streakbot",
            kSecAttrAccount as String: "\(accountPeerId.toInt64())"
        ]
    }

    static func token(accountPeerId: EnginePeer.Id) -> String? {
        var query = AstraStreakBot.keychainQuery(accountPeerId)
        query[kSecReturnData as String] = true
        query[kSecMatchLimit as String] = kSecMatchLimitOne
        var result: AnyObject?
        guard SecItemCopyMatching(query as CFDictionary, &result) == errSecSuccess, let data = result as? Data else {
            return nil
        }
        return String(data: data, encoding: .utf8)
    }

    /// The account's own token for asking about other people (the badge's and the visual gifts' `check`). Never
    /// another account's: that would tell the server the accounts are on one device.
    static func tokenForLookup(accountPeerId: EnginePeer.Id) -> String? {
        return AstraStreakBot.token(accountPeerId: accountPeerId)
    }

    static func tokensForLookup(accountPeerId: EnginePeer.Id) -> [String] {
        return AstraStreakBot.token(accountPeerId: accountPeerId).map { [$0] } ?? []
    }

    private static func setToken(_ token: String?, accountPeerId: EnginePeer.Id) {
        let query = AstraStreakBot.keychainQuery(accountPeerId)
        SecItemDelete(query as CFDictionary)
        guard let token = token else {
            return
        }
        // An account that connects has not said no, and an unlink still waiting would delete what it sends now.
        AstraBotGate.clearDeclined(accountPeerId: accountPeerId)
        AstraStreakBot.removePendingUnlinks(accountPeerId: accountPeerId)
        // A new connection: the server may have dropped this account's gifts while it was off (an unlink deletes
        // them), and its empty list must not replace the gifts still on this device: they are sent to it instead.
        AstraVisualGifts.markUnsentAfterLink(accountPeerId: accountPeerId)
        AstraSentValues.noteConnected(accountPeerId: accountPeerId)
        var attributes = query
        attributes[kSecValueData as String] = token.data(using: .utf8)
        attributes[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        SecItemAdd(attributes as CFDictionary, nil)
    }

    public static func isLinked(accountPeerId: EnginePeer.Id) -> Bool {
        return AstraStreakBot.token(accountPeerId: accountPeerId) != nil
    }

    /// Opens the bot with a new token: the bot ties the token to the Telegram account that presses Start.
    static func link(context: AccountContext, navigationController: NavigationController?) {
        var bytes = [UInt8](repeating: 0, count: 24)
        guard SecRandomCopyBytes(kSecRandomDefault, bytes.count, &bytes) == errSecSuccess else {
            return
        }
        let token = bytes.map { String(format: "%02x", $0) }.joined()
        AstraStreakBot.setToken(token, accountPeerId: context.account.peerId)
        let presentationData = context.sharedContext.currentPresentationData.with { $0 }
        context.sharedContext.openExternalUrl(context: context, urlContext: .generic, url: "\(AstraStreakBot.link)?start=l\(token)", forceExternal: false, presentationData: presentationData, navigationController: navigationController, dismissInput: {})
    }

    /// When the server last took a login. Versions up to 1.0.137 wrote "relinked" also when it had not, and then waited a
    /// day: that one is not read.
    private static func relinkedKey(_ accountPeerId: EnginePeer.Id) -> String {
        return "astragram.register.loggedIn.\(accountPeerId.toInt64())"
    }

    private static var registerLastTry: [EnginePeer.Id: CFAbsoluteTime] = [:]
    /// Failed links in a row, for the wait before the next try.
    private static var registerFailures: [EnginePeer.Id: Int] = [:]

    /// Makes every logged-in account known to the server, whether or not it uses streaks, the badge or gifts: an account
    /// without a link is linked silently (once it worked, again at most once a day), a linked one says hello (at most once an
    /// hour), which is when the admin list last saw it. Nothing at all while the user has the connection off
    /// (`isAvailable`). Main queue only.
    public static func register(context: AccountContext) {
        // Also with the connection off: what the user asked to delete there is still to be deleted.
        AstraStreakBot.sendPendingUnlinks()
        // Only after the user agreed on the bot screen (or connected the bot themselves): nothing before consent.
        guard AstraStreakBot.isAvailable, (AstraBotGate.isDone(accountPeerId: context.account.peerId) && !AstraBotGate.isDeclined(accountPeerId: context.account.peerId)) || AstraStreakBot.isLinked(accountPeerId: context.account.peerId) else {
            return
        }
        let peerId = context.account.peerId
        let t = CFAbsoluteTimeGetCurrent()
        if let last = AstraStreakBot.registerLastTry[peerId], t - last < 3600.0 {
            return
        }
        AstraStreakBot.registerLastTry[peerId] = t
        weak let weakContext = context
        let relink = {
            // Noted only once it worked: a try that failed (the network of an account not on screen is still coming up
            // on a return to the app) kept the account off the server for a day.
            let key = AstraStreakBot.relinkedKey(peerId)
            let lastRelink = UserDefaults.standard.double(forKey: key)
            if lastRelink > 0.0, t - lastRelink < 86400.0, t >= lastRelink {
                return
            }
            AstraStreakBot.linkSilently(context: context, completion: { linked in
                Queue.mainQueue().async {
                    if linked {
                        AstraStreakBot.registerFailures[peerId] = nil
                        UserDefaults.standard.set(t, forKey: key)
                        // What waited for the connection (the rating, the gifts) goes now, not at the next refresh.
                        if let context = weakContext {
                            AstraVisualGifts.refresh(context: context, sendMine: false, completion: { _ in })
                        }
                    } else {
                        // Again in 1, 4, 16 and 64 minutes, then every 4 hours (or on a return to the app after that): a
                        // network that never lets the server through must not mean a request a minute for good.
                        let failures = AstraStreakBot.registerFailures[peerId] ?? 0
                        AstraStreakBot.registerFailures[peerId] = failures + 1
                        let delay = min(60.0 * pow(4.0, Double(min(failures, 5))), 4.0 * 3600.0)
                        AstraStreakBot.registerLastTry[peerId] = CFAbsoluteTimeGetCurrent() - 3600.0 + delay
                        Queue.mainQueue().after(delay + 5.0, {
                            if let context = weakContext {
                                AstraStreakBot.register(context: context)
                            }
                        })
                    }
                }
            })
        }
        guard let token = AstraStreakBot.token(accountPeerId: peerId) else {
            relink()
            return
        }
        AstraStreakBot.request(path: "/api/hello", token: token, body: [:], statusCompletion: { _, status in
            if status == 401 {
                Queue.mainQueue().async {
                    relink()
                }
            }
        })
    }

    /// Connects the bot without leaving the app and without any message in the bot's chat: AstraGram asks Telegram for
    /// the bot's web-app data (signed by Telegram, naming this account) and hands it to the server with a new token.
    /// Should that fail, the account is not connected: the bot takes "/start l<token>" only with the person's own press
    /// there (`link`), so a token sent that way would only look connected here.
    static func linkSilently(context: AccountContext, completion: @escaping (Bool) -> Void) {
        var bytes = [UInt8](repeating: 0, count: 24)
        guard AstraStreakBot.isAvailable, SecRandomCopyBytes(kSecRandomDefault, bytes.count, &bytes) == errSecSuccess else {
            completion(false)
            return
        }
        let token = bytes.map { String(format: "%02x", $0) }.joined()
        let account = context.account
        let engine = context.engine
        // Called exactly once: with the bot found, or with false when it cannot be found (no network, the lookup
        // ending without a result, or no answer in 10 s), so the caller always goes on (the invite is still sent).
        var finished = false
        var found = false
        // Telegram keeps the connection of the account on screen only; another account's requests here would wait until
        // it is opened. It counts as in use until the bot is connected.
        let inUse = context.sharedContext.setAccountUserInterfaceInUse(account.id)
        let finish: (Bool) -> Void = { linked in
            if !finished {
                finished = true
                inUse.dispose()
                completion(linked)
            }
        }
        let _ = (engine.peers.resolvePeerByName(name: AstraStreakBot.username, referrer: nil)
        |> mapToSignal { result -> Signal<EnginePeer?, NoError> in
            guard case let .result(peer) = result else {
                return .complete()
            }
            return .single(peer)
        }
        |> take(1)
        |> timeout(10.0, queue: Queue.mainQueue(), alternate: .single(nil))
        |> deliverOnMainQueue).start(next: { peer in
            guard let peer = peer else {
                finish(false)
                return
            }
            found = true
            var base = AstraStreakBot.serverURL
            while base.hasSuffix("/") {
                base.removeLast()
            }
            let _ = (engine.messages.requestWebView(peerId: peer.id, botId: peer.id, url: base + "/webapp", payload: nil, themeParams: nil, fromMenu: false, replyToMessageId: nil, threadId: nil)
            |> map(Optional.init)
            |> `catch` { _ -> Signal<RequestWebViewResult?, NoError> in
                return .single(nil)
            }
            |> timeout(10.0, queue: Queue.mainQueue(), alternate: .single(nil))
            |> take(1)
            |> deliverOnMainQueue).start(next: { result in
                guard let result = result, let initData = AstraStreakBot.webAppData(url: result.url) else {
                    finish(false)
                    return
                }
                AstraStreakBot.request(path: "/api/login", token: token, body: ["initData": initData], statusCompletion: { object, _ in
                    Queue.mainQueue().async {
                        if object?["ok"] as? Bool == true {
                            AstraStreakBot.setToken(token, accountPeerId: account.peerId)
                            finish(true)
                        } else {
                            finish(false)
                        }
                    }
                })
            })
        }, completed: {
            // The lookup also completes right after it found the bot, long before the server answers the login.
            if !found {
                finish(false)
            }
        })
    }

    /// The signed data Telegram puts in a web app's address: "#tgWebAppData=<encoded data>&tgWebAppVersion=...".
    private static func webAppData(url: String) -> String? {
        guard let fragment = URLComponents(string: url)?.percentEncodedFragment else {
            return nil
        }
        for part in fragment.components(separatedBy: "&") where part.hasPrefix("tgWebAppData=") {
            let value = String(part.dropFirst("tgWebAppData=".count))
            return value.removingPercentEncoding
        }
        return nil
    }

    /// Telegram's signed web-app data for the bot, naming this account: proof for the server without a token.
    static func signedData(context: AccountContext, completion: @escaping (String?) -> Void) {
        let engine = context.engine
        var base = AstraStreakBot.serverURL
        while base.hasSuffix("/") {
            base.removeLast()
        }
        let _ = (engine.peers.resolvePeerByName(name: AstraStreakBot.username, referrer: nil)
        |> mapToSignal { result -> Signal<EnginePeer?, NoError> in
            guard case let .result(peer) = result else {
                return .complete()
            }
            return .single(peer)
        }
        |> take(1)
        |> timeout(10.0, queue: Queue.mainQueue(), alternate: .single(nil))
        |> mapToSignal { peer -> Signal<String?, NoError> in
            guard let peer = peer else {
                return .single(nil)
            }
            return engine.messages.requestWebView(peerId: peer.id, botId: peer.id, url: base + "/webapp", payload: nil, themeParams: nil, fromMenu: false, replyToMessageId: nil, threadId: nil)
            |> map { result -> String? in
                return AstraStreakBot.webAppData(url: result.url)
            }
            |> `catch` { _ -> Signal<String?, NoError> in
                return .single(nil)
            }
            |> timeout(10.0, queue: Queue.mainQueue(), alternate: .single(nil))
        }
        |> take(1)
        |> deliverOnMainQueue).start(next: { data in
            completion(data)
        }, completed: {})
    }

    /// "Delete my data": the server forgets everything about the account (every table, every device's link), proven by
    /// its token or, without one, by Telegram's signed data. The local token goes too. Main queue. `isRenewalPending`:
    /// Telegram has not turned off the monthly renewal of Plus yet.
    static func deleteServerData(context: AccountContext, completion: @escaping (_ ok: Bool, _ isRenewalPending: Bool) -> Void) {
        let peerId = context.account.peerId
        let finish: ([String: Any]?) -> Void = { object in
            let ok = object?["ok"] as? Bool == true
            let isRenewalPending = object?["renewalPending"] as? Bool == true
            Queue.mainQueue().async {
                if ok {
                    AstraStreakBot.setToken(nil, accountPeerId: peerId)
                    AstraVisualGifts.giveBackGrams(accountPeerId: peerId)
                    AstraStreakBot.removePendingUnlinks(accountPeerId: peerId)
                    AstraStreakBot.forgetRegister(accountPeerId: peerId)
                }
                completion(ok, isRenewalPending)
            }
        }
        if let token = AstraStreakBot.token(accountPeerId: peerId) {
            AstraStreakBot.request(path: "/api/delete", token: token, body: [:], statusCompletion: { object, status in
                if object?["ok"] as? Bool == true {
                    finish(object)
                } else if status == 401 || status == 403 {
                    // The server no longer knows the token: prove the account with Telegram's signed data instead.
                    Queue.mainQueue().async {
                        AstraStreakBot.deleteWithSignedData(context: context, completion: finish)
                    }
                } else {
                    finish(nil)
                }
            })
        } else {
            AstraStreakBot.deleteWithSignedData(context: context, completion: finish)
        }
    }

    private static func deleteWithSignedData(context: AccountContext, completion: @escaping ([String: Any]?) -> Void) {
        AstraStreakBot.signedData(context: context, completion: { data in
            guard let data = data else {
                completion(nil)
                return
            }
            AstraStreakBot.request(path: "/api/delete", token: "", body: ["initData": data], statusCompletion: { object, _ in
                completion(object)
            })
        })
    }

    /// The names of the Keychain items of a service.
    private static func keychainAccounts(service: String) -> [String] {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecReturnAttributes as String: true,
            kSecMatchLimit as String: kSecMatchLimitAll
        ]
        var result: AnyObject?
        guard SecItemCopyMatching(query as CFDictionary, &result) == errSecSuccess, let items = result as? [[String: Any]] else {
            return []
        }
        return items.compactMap { $0[kSecAttrAccount as String] as? String }
    }

    /// The accounts on this device that are connected to the server.
    private static func linkedAccounts() -> [EnginePeer.Id] {
        return AstraStreakBot.keychainAccounts(service: "org.astragram.streakbot").compactMap { Int64($0) }.map { EnginePeer.Id($0) }
    }

    /// Whether another account on this device than `accountPeerId` is connected to the server.
    static func anotherAccountLinked(than accountPeerId: EnginePeer.Id) -> Bool {
        return AstraStreakBot.linkedAccounts().contains(where: { $0 != accountPeerId })
    }

    /// Turning the server connection off: every account on this device unlinks (the server deletes its streaks, badge,
    /// gifts and look) and forgets its token, so nothing is linked again until the user turns the connection back on.
    static func unlinkEveryAccountOnDevice() {
        for accountPeerId in AstraStreakBot.linkedAccounts() {
            AstraStreakBot.unlink(accountPeerId: accountPeerId)
        }
    }

    static func unlink(accountPeerId: EnginePeer.Id) {
        if let token = AstraStreakBot.token(accountPeerId: accountPeerId) {
            AstraStreakBot.addPendingUnlink(token: token, accountPeerId: accountPeerId)
        }
        AstraStreakBot.setToken(nil, accountPeerId: accountPeerId)
        AstraVisualGifts.giveBackGrams(accountPeerId: accountPeerId)
        AstraStreakBot.forgetRegister(accountPeerId: accountPeerId)
        AstraStreakBot.sendPendingUnlinks(now: true)
    }

    // The unlinks the server has not confirmed yet: the user was promised that the data is deleted there, so with no
    // connection the token is kept (in the Keychain, apart from the accounts' own) until the server took the request.
    private static let pendingUnlinkService = "org.astragram.streakbot.unlink"
    private static var lastUnlinkTry: CFAbsoluteTime = 0.0

    private static func pendingUnlinkQuery(_ name: String) -> [String: Any] {
        return [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: AstraStreakBot.pendingUnlinkService,
            kSecAttrAccount as String: name
        ]
    }

    private static func addPendingUnlink(token: String, accountPeerId: EnginePeer.Id) {
        var attributes = AstraStreakBot.pendingUnlinkQuery("\(accountPeerId.toInt64()):\(UUID().uuidString)")
        attributes[kSecValueData as String] = token.data(using: .utf8)
        attributes[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        SecItemAdd(attributes as CFDictionary, nil)
    }

    private static func removePendingUnlinks(accountPeerId: EnginePeer.Id) {
        for name in AstraStreakBot.keychainAccounts(service: AstraStreakBot.pendingUnlinkService) where name.hasPrefix("\(accountPeerId.toInt64()):") {
            SecItemDelete(AstraStreakBot.pendingUnlinkQuery(name) as CFDictionary)
        }
    }

    /// Sends the waiting unlinks, at most once a minute unless `now`. Main queue.
    private static func sendPendingUnlinks(now: Bool = false) {
        let t = CFAbsoluteTimeGetCurrent()
        if !now && abs(t - AstraStreakBot.lastUnlinkTry) < 60.0 {
            return
        }
        AstraStreakBot.lastUnlinkTry = t
        for name in AstraStreakBot.keychainAccounts(service: AstraStreakBot.pendingUnlinkService) {
            var query = AstraStreakBot.pendingUnlinkQuery(name)
            query[kSecReturnData as String] = true
            query[kSecMatchLimit as String] = kSecMatchLimitOne
            var result: AnyObject?
            guard SecItemCopyMatching(query as CFDictionary, &result) == errSecSuccess, let data = result as? Data, let token = String(data: data, encoding: .utf8) else {
                continue
            }
            AstraStreakBot.request(path: "/api/unlink", token: token, body: [:], statusCompletion: { _, status in
                // 401 and 410: the server has nothing under this token any more.
                if status == 200 || status == 401 || status == 410 {
                    SecItemDelete(AstraStreakBot.pendingUnlinkQuery(name) as CFDictionary)
                }
            })
        }
    }

    /// The server answered 410: the account's data was deleted on another device or on the bot's site, and must not come
    /// back by itself. As with "Don't Connect" (`AstraBotGate`), only this account is disconnected; with no other
    /// one connected, the switch in Privacy & Data goes off, where the user can turn it on again. Main queue.
    private static func dataWasDeleted(token: String) {
        for accountPeerId in AstraStreakBot.linkedAccounts() where AstraStreakBot.token(accountPeerId: accountPeerId) == token {
            AstraStreakBot.setToken(nil, accountPeerId: accountPeerId)
            AstraVisualGifts.giveBackGrams(accountPeerId: accountPeerId)
            AstraStreakBot.forgetRegister(accountPeerId: accountPeerId)
            AstraBotGate.markDone(accountPeerId: accountPeerId)
            AstraBotGate.markDeclined(accountPeerId: accountPeerId)
            if AstraStreakBot.linkedAccounts().isEmpty {
                AstraGramSettings.update { $0.serverConnection = false }
            }
        }
    }

    /// The account was logged out on this device: nothing is sent for it any more. What the server keeps ages out
    /// there, and a new login connects again. Main queue.
    fileprivate static func accountLoggedOut(_ accountPeerId: EnginePeer.Id) {
        AstraStreakBot.setToken(nil, accountPeerId: accountPeerId)
        AstraStreakBot.forgetRegister(accountPeerId: accountPeerId)
    }

    /// Turned on again, the account connects at once, not a day after its last link.
    private static func forgetRegister(accountPeerId: EnginePeer.Id) {
        UserDefaults.standard.removeObject(forKey: AstraStreakBot.relinkedKey(accountPeerId))
        Queue.mainQueue().async {
            AstraStreakBot.registerLastTry[accountPeerId] = nil
            AstraStreakBot.registerFailures[accountPeerId] = nil
        }
    }

    /// `statusCompletion` also gets the HTTP status (0 without an answer).
    /// A call that needs no streak-bot link (feedback, donations); the account's token goes along when there is one.
    /// `withErrors`: the server's refusal comes too, with its reason in `message`; without it a refusal is nil.
    static func publicRequest(path: String, accountPeerId: EnginePeer.Id?, body: [String: Any], withErrors: Bool = false, completion: @escaping ([String: Any]?, Int) -> Void) {
        let token = accountPeerId.flatMap { AstraStreakBot.token(accountPeerId: $0) }
        AstraStreakBot.request(path: path, token: token ?? "", body: body, withErrors: withErrors, statusCompletion: completion)
    }

    private static func url(path: String) -> URL? {
        var base = AstraStreakBot.serverURL
        while base.hasSuffix("/") {
            base.removeLast()
        }
        return base.hasPrefix("https://") ? URL(string: base + path) : nil
    }

    /// Where the file of a Plus background is; nil with the server connection off.
    static func plusMediaURL(id: String) -> URL? {
        return AstraStreakBot.isAvailable ? AstraStreakBot.url(path: "/plus/media/\(id)") : nil
    }

    /// Sends the file of the account's own Plus background; the answer is `/api/plus`'s.
    static func uploadPlusMedia(_ media: AstraPlusMedia, file: URL, accountPeerId: EnginePeer.Id, completion: @escaping ([String: Any]?, Int) -> Void) {
        guard AstraStreakBot.isAvailable, let token = AstraStreakBot.token(accountPeerId: accountPeerId), let url = AstraStreakBot.url(path: "/api/plus/media") else {
            completion(nil, 0)
            return
        }
        var request = URLRequest(url: url, timeoutInterval: 120.0)
        request.httpMethod = "POST"
        request.setValue(media.kind == .photo ? "image/jpeg" : "video/mp4", forHTTPHeaderField: "Content-Type")
        request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        request.setValue("\(media.color)", forHTTPHeaderField: "X-Color")
        if let crop = media.crop?.thousandths {
            request.setValue("\(crop.zoom),\(crop.x),\(crop.y)", forHTTPHeaderField: "X-Crop")
        }
        URLSession.shared.uploadTask(with: request, fromFile: file, completionHandler: { data, response, _ in
            let status = (response as? HTTPURLResponse)?.statusCode ?? 0
            let object = data.flatMap { (try? JSONSerialization.jsonObject(with: $0)) as? [String: Any] }
            completion(status == 200 ? object : nil, status)
        }).resume()
    }

    private static func request(path: String, token: String, body: [String: Any], withErrors: Bool = false, statusCompletion completion: @escaping ([String: Any]?, Int) -> Void) {
        guard let url = AstraStreakBot.url(path: path), let data = try? JSONSerialization.data(withJSONObject: body) else {
            completion(nil, 0)
            return
        }
        var request = URLRequest(url: url, timeoutInterval: 30.0)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        // The version, for the admin's list of people.
        if let build = Bundle.main.infoDictionary?["CFBundleVersion"] as? String {
            request.setValue("ios \(build)", forHTTPHeaderField: "x-astra-app")
        }
        if !token.isEmpty {
            request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        }
        request.httpBody = data
        URLSession.shared.dataTask(with: request, completionHandler: { data, response, _ in
            let status = (response as? HTTPURLResponse)?.statusCode ?? 0
            if status == 410 && !token.isEmpty {
                Queue.mainQueue().async {
                    AstraStreakBot.dataWasDeleted(token: token)
                }
            }
            if status == 200 || withErrors, let data = data, let object = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] {
                completion(object, status)
            } else {
                completion(nil, status)
            }
        }).resume()
    }

    enum BadgeResult {
        /// The Telegram IDs of everyone who shows the badge.
        case users(Set<Int64>)
        /// The server does not know the token (Start not pressed yet, or the link expired).
        case notLinked
        case failed
    }

    /// Tells the server whether this account shows the AstraGram badge; with it on, gets back which of `check` (the
    /// people in the account's chats and contacts) show it too. The server never hands out the whole list.
    static func badge(accountPeerId: EnginePeer.Id, show: Bool, check: [Int64] = [], completion: @escaping (BadgeResult) -> Void) {
        guard AstraStreakBot.isAvailable, let token = AstraStreakBot.token(accountPeerId: accountPeerId) else {
            completion(.notLinked)
            return
        }
        AstraStreakBot.request(path: "/api/badge", token: token, body: ["show": show, "check": check.map { NSNumber(value: $0) }], statusCompletion: { object, status in
            if status == 401 {
                completion(.notLinked)
                return
            }
            guard let object = object, let users = object["users"] as? [NSNumber] else {
                completion(.failed)
                return
            }
            completion(.users(Set(users.map { $0.int64Value })))
        })
    }

    private static func apiKey(_ accountPeerId: EnginePeer.Id) -> String {
        return "astragram.serverApi.\(accountPeerId.toInt64())"
    }

    /// What the server could do when it last answered (`VisualGiftsResult.api`); 0 before any answer.
    static func api(accountPeerId: EnginePeer.Id) -> Int {
        return UserDefaults.standard.integer(forKey: AstraStreakBot.apiKey(accountPeerId))
    }

    private static func noteApi(_ api: Int, accountPeerId: EnginePeer.Id) {
        if AstraStreakBot.api(accountPeerId: accountPeerId) != api {
            UserDefaults.standard.set(api, forKey: AstraStreakBot.apiKey(accountPeerId))
        }
    }

    struct VisualGiftsResult {
        /// The visual gifts the people asked about put on their own profiles, by Telegram ID.
        var users: [Int64: [Int64]]
        /// When each of those lists last changed.
        var usersDate: [Int64: Int32] = [:]
        /// What those people set on their own gifts (pinned, upgraded), by Telegram ID and gift.
        var usersMeta: [Int64: [Int64: AstraGiftMeta]] = [:]
        /// The visual gifts the people asked about were given by others, by Telegram ID.
        var received: [Int64: [AstraReceivedGift]]
        /// The account's own list as the server keeps it; nil when another account's token asked.
        var mine: [Int64]?
        /// What the account set on its own gifts; nil when another account's token asked.
        var mineMeta: [Int64: AstraGiftMeta]?
        /// The gifts others gave this account; nil when another account's token asked.
        var mineReceived: [AstraReceivedGift]?
        /// The gifts worn as a status, by Telegram ID (nil from a server before wearing).
        var worn: [Int64: AstraWornGift]?
        /// The Local Premium looks of the account and of the people asked about (nil from an older server).
        var premiumLooks: [Int64: AstraPremiumLooks.Look]?
        /// The rating levels the people asked about set for themselves (nil from a server before them).
        var ratings: [Int64: Int32]?
        /// What the account and the people asked about drew on their profiles (nil from a server before it).
        var profiles: [Int64: AstraSharedProfile]?
        /// The AstraGram Plus looks of the account and of the people asked about (nil from a server before Plus).
        var plus: [Int64: AstraPlusLook]?
        /// Whether the account's settings show Plus; nil when another account's token asked, or from an older server.
        var plusOffered: Bool?
        /// This account's own connection asked, so what goes only with it (the look, the rating) was taken.
        var isOwn = false
        /// Which of the people asked about show the AstraGram badge (nil: this account does not show its own, or an
        /// older server).
        var badges: Set<Int64>?
        /// The server's ID of the gift this call gave (`send`).
        var sent: Int64?
        /// The server's ID of the gift this call took back (`takeBack`).
        var takenBack: Int64?
        /// The look an upgrade gave (`upgrade`).
        var upgraded: AstraUniqueLook?
        /// How a craft went (`craft`): the first gift's crafted look, or nil inside when it failed.
        var crafted: AstraUniqueLook??
        /// The gift's new server ID after `transfer`.
        var transferred: Int64?
        /// The server's ID of the play Gram transfer this call made (`gram`).
        var gram: Int64?
        /// Whether the person asked about (`gramTo`) shows AstraGram; nil from a server before this.
        var gramReaches: Bool?
        /// The play Gram others sent this account; nil when another account's token asked, or from an older server.
        var gramIn: [AstraIncomingGram]?
        /// What the server can do (2: `own`, a Gram transfer's key, `takeBackAgain`, `gramSeen`); 1 from one before that.
        var api: Int = 1
        /// Whether `own` changed the list; nil when it was not asked, or from a server before `own`.
        var ownChanged: Bool?
        /// The newest play Gram transfer any device of the account counted (0: none told).
        var gramSeen: Int64?
        /// The people asked about that the answer says nothing of: their part of a long list did not come.
        var unanswered = Set<Int64>()
        /// The HTTP status of a refused call (429: the day's gifts are used up; 409: too many pinned).
        var status: Int = 200
    }

    /// What one call to the gifts API does besides asking (`check`).
    struct VisualGiftsChange {
        /// Replaces the account's own list.
        var set: [Int64]?
        /// Puts one gift on the account's own list, or takes it off; not together with `set`.
        var own: (gift: Int64, isAdded: Bool)?
        /// Gives a gift, with a caption and the giver's name hidden from everyone but the recipient.
        var send: (to: Int64, gift: Int64, text: String, anonymous: Bool)?
        /// Takes received gifts off for good.
        var hide: [Int64] = []
        /// Pins or hides gifts on the profile, by ref.
        var meta: [(ref: String, pinned: Bool?, hidden: Bool?)] = []
        /// The pinned gifts in their new order, by ref.
        var pinOrder: [String] = []
        /// Upgrades a gift to the look given (names from Telegram's list for the gift).
        var upgrade: (ref: String, model: String, pattern: String, backdrop: String)?
        /// The admin's own number for the upgrade.
        var upgradeNumber: Int32?
        /// The user's own number for an upgraded gift of theirs.
        var number: (ref: String, n: Int32)?
        /// Sends play Gram (nanograms) to someone; `key` is the app's own ID of the transfer.
        var gram: (to: Int64, amount: Int64, key: String)?
        /// Asks whether AstraGram is seen at this person's, before play Gram is sent to them (`gramReaches`).
        var gramTo: Int64?
        /// Crafts the first of these upgraded gifts into the look given, using up the others.
        var craft: (refs: [String], model: String, pattern: String, backdrop: String)?
        /// Passes a gift on to someone else.
        var transfer: (ref: String, to: Int64, text: String, anonymous: Bool)?
        /// Takes back a gift the account gave (the server's ID of it).
        var takeBack: Int64?
        /// The same was asked before and no answer came.
        var isTakeBackRepeated = false
        /// The newest play Gram transfer on this device's balance; sent only with the account's own connection.
        var gramSeen: Int64?
        /// Wears a gift as the status (`.some(nil)` takes it off).
        var wear: String??
        /// The account's Local Premium look (`.some(nil)` takes it off); sent only with the account's own connection.
        var premiumLook: [String: Any]??
        /// The rating the account set for itself (`.some(nil)` takes it off); sent only with the account's own connection.
        var rating: Int32??
        /// What the account drew on its profile for others (an empty one takes it off); sent as the rating is.
        var profile: AstraSharedProfile?

        var changesOwnData: Bool {
            return self.set != nil || self.own != nil || self.send != nil || !self.hide.isEmpty || !self.meta.isEmpty || !self.pinOrder.isEmpty || self.upgrade != nil || self.craft != nil || self.transfer != nil || self.takeBack != nil || self.wear != nil || self.number != nil || self.gram != nil
        }
    }

    static func visualGifts(accountPeerId: EnginePeer.Id, set: [Int64]?, send: (to: Int64, gift: Int64)? = nil, hide: [Int64] = [], premiumLook: [String: Any]?? = nil, rating: Int32?? = nil, profile: AstraSharedProfile? = nil, gramSeen: Int64? = nil, check: [Int64], completion: @escaping (VisualGiftsResult?) -> Void) {
        var change = VisualGiftsChange()
        change.gramSeen = gramSeen
        change.premiumLook = premiumLook
        change.rating = rating
        change.profile = profile
        change.set = set
        change.send = send.map { (to: $0.to, gift: $0.gift, text: "", anonymous: false) }
        change.hide = hide
        AstraStreakBot.visualGifts(accountPeerId: accountPeerId, change: change, check: check, completion: completion)
    }

    /// Changes the account's visual gifts (`change`) and gets the visual gifts of `check` (the people in the account's
    /// chats and contacts); nil when the server did not answer or the bot is not connected. Always with the account's
    /// own token (`tokenForLookup`), never another account's.
    static func visualGifts(accountPeerId: EnginePeer.Id, change: VisualGiftsChange, check: [Int64], completion: @escaping (VisualGiftsResult?) -> Void) {
        let ownToken = AstraStreakBot.token(accountPeerId: accountPeerId)
        let tokens: [String]
        if change.changesOwnData {
            tokens = ownToken.map { [$0] } ?? []
        } else {
            tokens = AstraStreakBot.tokensForLookup(accountPeerId: accountPeerId)
        }
        guard AstraStreakBot.isAvailable, !tokens.isEmpty else {
            completion(nil)
            return
        }
        // Gift IDs are 64-bit: they go as strings, which JavaScript cannot round.
        var body: [String: Any] = ["check": check.map { NSNumber(value: $0) }]
        if let set = change.set {
            body["gifts"] = set.map { "\($0)" }
        }
        if let own = change.own {
            body["own"] = [(own.isAdded ? "add" : "remove"): "\(own.gift)"]
        }
        if let send = change.send {
            body["send"] = ["to": NSNumber(value: send.to), "gift": "\(send.gift)", "text": send.text, "anonymous": send.anonymous]
        }
        if !change.hide.isEmpty {
            body["hide"] = change.hide.map { NSNumber(value: $0) }
        }
        if !change.meta.isEmpty {
            body["meta"] = change.meta.map { item -> [String: Any] in
                var value: [String: Any] = ["ref": item.ref]
                if let pinned = item.pinned {
                    value["pinned"] = pinned
                }
                if let hidden = item.hidden {
                    value["hidden"] = hidden
                }
                return value
            }
        }
        if !change.pinOrder.isEmpty {
            body["pinOrder"] = change.pinOrder
        }
        if let upgrade = change.upgrade {
            var value: [String: Any] = ["ref": upgrade.ref, "model": upgrade.model, "pattern": upgrade.pattern, "backdrop": upgrade.backdrop]
            if let number = change.upgradeNumber {
                value["number"] = NSNumber(value: number)
            }
            body["upgrade"] = value
        }
        if let number = change.number {
            body["number"] = ["ref": number.ref, "n": NSNumber(value: number.n)] as [String: Any]
        }
        if let gram = change.gram {
            body["gram"] = ["to": NSNumber(value: gram.to), "amount": "\(gram.amount)", "key": gram.key] as [String: Any]
        }
        if let gramTo = change.gramTo {
            body["gramTo"] = NSNumber(value: gramTo)
        }
        if let craft = change.craft {
            body["craft"] = ["v": 2, "refs": craft.refs, "model": craft.model, "pattern": craft.pattern, "backdrop": craft.backdrop] as [String: Any]
        }
        if let transfer = change.transfer {
            body["transfer"] = ["ref": transfer.ref, "to": NSNumber(value: transfer.to), "text": transfer.text, "anonymous": transfer.anonymous]
        }
        if let takeBack = change.takeBack {
            body["takeBack"] = NSNumber(value: takeBack)
            if change.isTakeBackRepeated {
                body["takeBackAgain"] = true
            }
        }
        if let wear = change.wear {
            body["wear"] = wear.map { ["ref": $0] as Any } ?? NSNull()
        }
        func int64(_ item: Any?) -> Int64? {
            if let string = item as? String {
                return Int64(string)
            }
            return (item as? NSNumber)?.int64Value
        }
        func ids(_ value: Any?) -> [Int64] {
            return (value as? [Any] ?? []).compactMap(int64)
        }
        func look(_ value: Any?) -> AstraUniqueLook? {
            guard let value = value as? [String: Any], let number = int64(value["n"]), let model = value["m"] as? String, let pattern = value["p"] as? String, let backdrop = value["b"] as? String else {
                return nil
            }
            return AstraUniqueLook(number: Int32(clamping: number), model: model, pattern: pattern, backdrop: backdrop)
        }
        func meta(_ value: [String: Any]) -> AstraGiftMeta {
            return AstraGiftMeta(pinnedAt: int64(value["pin"]).map { Int32(clamping: $0) }, hidden: (value["hidden"] as? Bool) == true ? true : nil, unique: look(value["u"]))
        }
        func receivedList(_ value: Any?, isOwn: Bool) -> [AstraReceivedGift] {
            return (value as? [[String: Any]] ?? []).compactMap { item in
                guard let id = int64(item["id"]), let gift = int64(item["gift"]), let from = int64(item["from"]) else {
                    return nil
                }
                let text = (item["text"] as? String).flatMap { $0.isEmpty ? nil : $0 }
                return AstraReceivedGift(id: id, gift: gift, from: from, date: Int32(clamping: int64(item["date"]) ?? 0), text: text, anonymous: (item["anon"] as? Bool) == true ? true : nil, meta: meta(item), canTakeBack: isOwn && (item["back"] as? Bool) == true ? true : nil)
            }
        }
        func metaMap(_ value: Any?) -> [Int64: AstraGiftMeta] {
            var result: [Int64: AstraGiftMeta] = [:]
            for (gift, item) in value as? [String: Any] ?? [:] {
                if let gift = Int64(gift), let item = item as? [String: Any] {
                    result[gift] = meta(item)
                }
            }
            return result
        }
        func attempt(_ index: Int) {
            let token = tokens[index]
            let isOwn = token == ownToken
            var body = body
            if isOwn, let premiumLook = change.premiumLook {
                body["premiumLook"] = premiumLook.map { $0 as Any } ?? NSNull()
            }
            if isOwn, let gramSeen = change.gramSeen {
                body["gramSeen"] = NSNumber(value: gramSeen)
            }
            if isOwn, let rating = change.rating {
                body["rating"] = rating.map { NSNumber(value: $0) as Any } ?? NSNull()
            }
            if isOwn, let profile = change.profile {
                var value: [String: Any] = [:]
                if let wallet = profile.wallet {
                    value["wallet"] = "\(wallet)"
                }
                if profile.isChecked {
                    value["check"] = true
                    if let style = profile.checkStyle {
                        value["style"] = style
                    }
                }
                if !profile.usernames.isEmpty {
                    value["names"] = profile.usernames
                }
                for (award, number) in profile.awards ?? [:] {
                    value[award] = NSNumber(value: number)
                }
                if let tag = profile.tag {
                    value["tag"] = tag
                }
                if let card = profile.card {
                    value["card"] = card.map { gift -> [String: Any] in
                        return ["ref": gift.ref, "x": gift.x, "y": gift.y, "angle": gift.angle, "scale": gift.scale, "color": gift.isColor]
                    }
                }
                body["profile"] = value.isEmpty ? NSNull() as Any : value as Any
            }
            AstraStreakBot.request(path: "/api/gifts", token: token, body: body, statusCompletion: { object, status in
                guard let object = object else {
                    // A token the server does not know: the next one on this device.
                    if status == 401 && index + 1 < tokens.count {
                        attempt(index + 1)
                    } else if status == 429 || status == 400 || status == 409 {
                        completion(VisualGiftsResult(users: [:], received: [:], mine: nil, mineReceived: nil, sent: nil, status: status))
                    } else {
                        completion(nil)
                    }
                    return
                }
                var users: [Int64: [Int64]] = [:]
                for (user, gifts) in object["users"] as? [String: Any] ?? [:] {
                    if let user = Int64(user) {
                        users[user] = ids(gifts)
                    }
                }
                var usersDate: [Int64: Int32] = [:]
                for (user, date) in object["usersDate"] as? [String: Any] ?? [:] {
                    if let user = Int64(user), let date = int64(date) {
                        usersDate[user] = Int32(clamping: date)
                    }
                }
                var usersMeta: [Int64: [Int64: AstraGiftMeta]] = [:]
                for (user, value) in object["usersMeta"] as? [String: Any] ?? [:] {
                    if let user = Int64(user) {
                        usersMeta[user] = metaMap(value)
                    }
                }
                var received: [Int64: [AstraReceivedGift]] = [:]
                for (user, gifts) in object["received"] as? [String: Any] ?? [:] {
                    if let user = Int64(user) {
                        received[user] = receivedList(gifts, isOwn: isOwn)
                    }
                }
                var worn: [Int64: AstraWornGift]?
                if let value = object["worn"] as? [String: Any] {
                    var result: [Int64: AstraWornGift] = [:]
                    for (user, item) in value {
                        if let user = Int64(user), let item = item as? [String: Any], let ref = item["ref"] as? String, let gift = int64(item["gift"]) {
                            result[user] = AstraWornGift(ref: ref, gift: gift, unique: look(item["u"]))
                        }
                    }
                    worn = result
                }
                var premiumLooks: [Int64: AstraPremiumLooks.Look]?
                if let value = object["premiumLooks"] as? [String: Any] {
                    var looks: [Int64: AstraPremiumLooks.Look] = [:]
                    for (user, item) in value {
                        if let user = Int64(user), let item = item as? [String: Any] {
                            looks[user] = AstraPremiumLooks.Look(status: int64(item["status"]), statusUntil: int64(item["statusUntil"]).map { Int32(clamping: $0) }, nameColor: int64(item["nameColor"]).map { Int32(clamping: $0) }, backgroundEmoji: int64(item["backgroundEmoji"]), profileColor: int64(item["profileColor"]).map { Int32(clamping: $0) }, profileBackgroundEmoji: int64(item["profileBackgroundEmoji"]))
                        }
                    }
                    premiumLooks = looks
                }
                var ratings: [Int64: Int32]?
                if let value = object["ratings"] as? [String: Any] {
                    var levels: [Int64: Int32] = [:]
                    for (user, level) in value {
                        if let user = Int64(user), let level = int64(level) {
                            levels[user] = Int32(clamping: level)
                        }
                    }
                    ratings = levels
                }
                var profiles: [Int64: AstraSharedProfile]?
                if let value = object["profiles"] as? [String: Any] {
                    var drawn: [Int64: AstraSharedProfile] = [:]
                    for (user, item) in value {
                        if let user = Int64(user), let item = item as? [String: Any] {
                            var awards: [String: Int64] = [:]
                            for award in AstraVisualAward.allCases where award.isShared {
                                awards[award.rawValue] = int64(item[award.rawValue])
                            }
                            let card = (item["card"] as? [[String: Any]])?.compactMap { gift -> AstraCardGift? in
                                guard let ref = gift["ref"] as? String, let x = (gift["x"] as? NSNumber)?.doubleValue, let y = (gift["y"] as? NSNumber)?.doubleValue, let angle = (gift["angle"] as? NSNumber)?.doubleValue, let scale = (gift["scale"] as? NSNumber)?.doubleValue else {
                                    return nil
                                }
                                return AstraCardGift(ref: ref, x: x, y: y, angle: angle, scale: scale, isColor: (gift["color"] as? Bool) == true)
                            }
                            drawn[user] = AstraSharedProfile(wallet: int64(item["wallet"]), isChecked: (item["check"] as? Bool) == true, usernames: item["names"] as? [String] ?? [], awards: awards, tag: item["tag"] as? String, checkStyle: item["style"] as? String, card: card)
                        }
                    }
                    profiles = drawn
                }
                var result = VisualGiftsResult(
                    users: users,
                    usersDate: usersDate,
                    usersMeta: usersMeta,
                    received: received,
                    mine: isOwn ? ids(object["mine"]) : nil,
                    mineMeta: isOwn ? metaMap(object["mineMeta"]) : nil,
                    mineReceived: isOwn ? receivedList(object["mineReceived"], isOwn: isOwn) : nil,
                    worn: worn,
                    sent: int64(object["sent"])
                )
                result.premiumLooks = premiumLooks
                result.ratings = ratings
                result.profiles = profiles
                if let value = object["plus"] as? [String: Any] {
                    var looks: [Int64: AstraPlusLook] = [:]
                    for (user, item) in value {
                        if let user = Int64(user), let item = item as? [String: Any] {
                            looks[user] = AstraStreakBot.plusLook(item, number: int64(item["number"]))
                        }
                    }
                    for user in ids(object["first"]) {
                        looks[user, default: AstraPlusLook()].isFirst = true
                    }
                    result.plus = looks
                }
                result.plusOffered = isOwn ? object["plusOffered"] as? Bool : nil
                result.isOwn = isOwn
                result.badges = (object["badges"] as? [Any]).map { Set($0.compactMap(int64)) }
                result.upgraded = look((object["upgraded"] as? [String: Any])?["u"])
                if let crafted = object["crafted"] as? [String: Any], let success = crafted["success"] as? Bool {
                    result.crafted = .some(success ? look(crafted["u"]) : nil)
                }
                result.transferred = int64(object["transferred"])
                result.gram = int64(object["gram"])
                result.gramReaches = object["gramReaches"] as? Bool
                if isOwn, let list = object["gramIn"] as? [[String: Any]] {
                    result.gramIn = list.compactMap { item in
                        guard let id = int64(item["id"]), let from = int64(item["from"]), let amount = int64(item["amount"]) else {
                            return nil
                        }
                        return AstraIncomingGram(id: id, from: from, amount: amount, date: Int32(clamping: int64(item["date"]) ?? 0))
                    }
                }
                result.takenBack = int64(object["takenBack"])
                result.api = (object["api"] as? NSNumber)?.intValue ?? 1
                if isOwn {
                    AstraStreakBot.noteApi(result.api, accountPeerId: accountPeerId)
                }
                result.ownChanged = (object["own"] as? [String: Any])?["changed"] as? Bool
                result.gramSeen = int64(object["gramSeen"])
                completion(result)
            })
        }
        attempt(0)
    }

    static func plusLook(_ item: [String: Any], number: Int64?) -> AstraPlusLook {
        let name = (item["name"] as? [NSNumber])?.map { Int32(clamping: $0.int64Value) }
        var media: AstraPlusMedia?
        if let item = item["media"] as? [String: Any], let id = item["id"] as? String, let kind = (item["kind"] as? String).flatMap(AstraPlusMedia.Kind.init(rawValue:)), let color = item["color"] as? NSNumber {
            var crop: AstraPlusCrop?
            if let zoom = item["zoom"] as? NSNumber, let x = item["x"] as? NSNumber, let y = item["y"] as? NSNumber {
                crop = AstraPlusCrop(thousandths: zoom.intValue, x.intValue, y.intValue)
            }
            media = AstraPlusMedia(id: id, kind: kind, color: Int32(clamping: color.int64Value), crop: crop)
        }
        return AstraPlusLook(name: name, badge: item["badge"] as? String, frame: item["frame"] as? String, background: item["background"] as? String, tint: (item["tint"] as? NSNumber).map { Int32(clamping: $0.int64Value) }, media: media, effect: item["effect"] as? String, layout: AstraPlusLayout(words: item["layout"] as? [String: Any]), number: number.flatMap { $0 > 0 ? Int32(clamping: $0) : nil })
    }

    struct SyncResult {
        /// The days the other people asked to restore in the bot.
        var restores: [(peerId: EnginePeer.Id, day: Int32)]
        /// The account's streaks on all of its devices, with their start days (nil from a server before the shared list).
        var streaks: [EnginePeer.Id: Int32]?
        /// Streaks a device turned off.
        var stopped: Set<EnginePeer.Id>
        /// Days restored on any of the account's devices.
        var restored: [(peerId: EnginePeer.Id, day: Int32)] = []
        /// The starts and stops this sync handed over.
        var sentEvents: [Int64: Int32]
    }

    private static func userPeerId(_ id: Int64) -> EnginePeer.Id {
        return EnginePeer.Id(namespace: Namespaces.Peer.CloudUser, id: EnginePeer.Id.Id._internalFromInt64Value(id))
    }

    /// Sends the numbers of the streaks and what was turned on or off on this device; returns what the server keeps for
    /// the account, or nil when it did not take them (no connection, or Start not pressed in the bot yet).
    /// `startDays` are the stored ones (a state's `startDay` is cut to the year it counts). `completion` also gets the
    /// HTTP status (0 without an answer).
    static func sync(accountPeerId: EnginePeer.Id, states: [EnginePeer.Id: AstraStreakState], startDays: [EnginePeer.Id: Int32], restores: [EnginePeer.Id: Set<Int32>], completion: @escaping (SyncResult?, Int) -> Void) {
        guard AstraStreakBot.isAvailable, let token = AstraStreakBot.token(accountPeerId: accountPeerId) else {
            completion(nil, 0)
            return
        }
        var pairs: [[String: Any]] = []
        for (peerId, state) in states where peerId.namespace == Namespaces.Peer.CloudUser {
            var pair: [String: Any] = [
                "friend": peerId.id._internalGetInt64Value(),
                "count": state.count,
                "mine": state.todayMine,
                "theirs": state.todayTheirs,
                "todayDone": state.todayDone,
                "restoresLeft": state.restoresLeft,
                "lostCount": state.lostCount,
                "day": state.today,
                "startDay": startDays[peerId] ?? state.startDay
            ]
            if let restorableDay = state.restorableDay {
                pair["restorableDay"] = restorableDay
            }
            if let days = restores[peerId], !days.isEmpty {
                pair["restored"] = Array(days.sorted().suffix(60))
            }
            pairs.append(pair)
        }
        let events = AstraStreakEvents.pending(accountPeerId: accountPeerId)
        var starts: [[String: Any]] = []
        var stops: [Int64] = []
        let unconfirmed = AstraStreakEvents.unconfirmedStarts(accountPeerId: accountPeerId)
        for (friend, startDay) in events {
            if unconfirmed.contains(friend) {
                // It goes as a pair only: the bot adds a pair it does not know and keeps the start day of one it does.
                continue
            }
            if startDay == AstraStreakEvents.stopped {
                stops.append(friend)
            } else {
                starts.append(["friend": friend, "startDay": startDay])
            }
        }
        let body: [String: Any] = [
            "v": 2,
            "pairs": pairs,
            "starts": starts,
            "stops": stops,
            "need": AstraStreak.messagesPerDay,
            "tz": TimeZone.current.secondsFromGMT()
        ]
        AstraStreakBot.request(path: "/api/sync", token: token, body: body, statusCompletion: { object, status in
            guard let object = object else {
                completion(nil, status)
                return
            }
            var result = SyncResult(restores: [], streaks: nil, stopped: Set(), sentEvents: events)
            if let restores = object["restores"] as? [[String: Any]] {
                for restore in restores {
                    if let friend = (restore["friend"] as? NSNumber)?.int64Value, let day = (restore["day"] as? NSNumber)?.int32Value {
                        result.restores.append((peerId: AstraStreakBot.userPeerId(friend), day: day))
                    }
                }
            }
            if let streaks = object["streaks"] as? [[String: Any]] {
                var shared: [EnginePeer.Id: Int32] = [:]
                for streak in streaks {
                    if let friend = (streak["friend"] as? NSNumber)?.int64Value, let startDay = (streak["startDay"] as? NSNumber)?.int32Value, friend > 0, startDay > 0 {
                        shared[AstraStreakBot.userPeerId(friend)] = startDay
                    }
                }
                result.streaks = shared
            }
            if let restored = object["restored"] as? [[String: Any]] {
                for item in restored {
                    if let friend = (item["friend"] as? NSNumber)?.int64Value, let day = (item["day"] as? NSNumber)?.int32Value {
                        result.restored.append((peerId: AstraStreakBot.userPeerId(friend), day: day))
                    }
                }
            }
            if let stopped = object["stopped"] as? [NSNumber] {
                result.stopped = Set(stopped.map { AstraStreakBot.userPeerId($0.int64Value) })
            }
            completion(result, status)
        })
    }
}

/// What was done to the streaks on this device since the streak bot last took it: the friends whose streak was started
/// (with its start day) or turned off. The bot keeps the account's list for all of its devices from these; a device
/// that is not linked to the bot keeps them until it is.
enum AstraStreakEvents {
    static let stopped: Int32 = -1

    private static func key(_ accountPeerId: EnginePeer.Id) -> String {
        return "astra.streakEvents.\(accountPeerId.toInt64())"
    }

    private static func unconfirmedKey(_ accountPeerId: EnginePeer.Id) -> String {
        return "astra.streakUnconfirmedStarts.\(accountPeerId.toInt64())"
    }

    /// The friends whose streak was started on this device before it heard whether the account already has one with
    /// them. A new install knows nothing of the account's streaks until its first sync: a start sent from it as the
    /// user's change would replace the first day of a long streak on every device.
    static func unconfirmedStarts(accountPeerId: EnginePeer.Id) -> Set<Int64> {
        let stored = UserDefaults.standard.stringArray(forKey: AstraStreakEvents.unconfirmedKey(accountPeerId)) ?? []
        return Set(stored.compactMap { Int64($0) })
    }

    private static func storeUnconfirmedStarts(_ friends: Set<Int64>, accountPeerId: EnginePeer.Id) {
        let key = AstraStreakEvents.unconfirmedKey(accountPeerId)
        if friends.isEmpty {
            UserDefaults.standard.removeObject(forKey: key)
        } else {
            UserDefaults.standard.set(friends.map { "\($0)" }, forKey: key)
        }
    }

    /// Settles the unconfirmed starts by the bot's list. A streak the list has goes on from the list's day; one the
    /// list has turned off was started again by the user, and goes to the bot as such with the next sync.
    static func resolveUnconfirmedStarts(active: Set<Int64>, stopped: Set<Int64>, accountPeerId: EnginePeer.Id) {
        var unconfirmed = AstraStreakEvents.unconfirmedStarts(accountPeerId: accountPeerId)
        if unconfirmed.isEmpty {
            return
        }
        var events = AstraStreakEvents.pending(accountPeerId: accountPeerId)
        for friend in unconfirmed {
            if active.contains(friend) {
                events.removeValue(forKey: friend)
                unconfirmed.remove(friend)
            } else if stopped.contains(friend) {
                unconfirmed.remove(friend)
            }
        }
        AstraStreakEvents.store(events, accountPeerId: accountPeerId)
        AstraStreakEvents.storeUnconfirmedStarts(unconfirmed, accountPeerId: accountPeerId)
    }

    static func pending(accountPeerId: EnginePeer.Id) -> [Int64: Int32] {
        guard let stored = UserDefaults.standard.dictionary(forKey: AstraStreakEvents.key(accountPeerId)) as? [String: NSNumber] else {
            return [:]
        }
        var result: [Int64: Int32] = [:]
        for (friend, value) in stored {
            if let friend = Int64(friend) {
                result[friend] = value.int32Value
            }
        }
        return result
    }

    private static func store(_ events: [Int64: Int32], accountPeerId: EnginePeer.Id) {
        let key = AstraStreakEvents.key(accountPeerId)
        if events.isEmpty {
            UserDefaults.standard.removeObject(forKey: key)
        } else {
            var stored: [String: NSNumber] = [:]
            for (friend, value) in events {
                stored["\(friend)"] = NSNumber(value: value)
            }
            UserDefaults.standard.set(stored, forKey: key)
        }
    }

    /// A streak started (`startDay`) or turned off (nil) on this device. Only the last thing done to a friend is kept.
    /// `replacesStartDay`: the user chose this start day for a streak that may already run (counting earlier days).
    static func note(accountPeerId: EnginePeer.Id, peerId: EnginePeer.Id, startDay: Int32?, replacesStartDay: Bool = false) {
        guard peerId.namespace == Namespaces.Peer.CloudUser else {
            return
        }
        let friend = peerId.id._internalGetInt64Value()
        var events = AstraStreakEvents.pending(accountPeerId: accountPeerId)
        var unconfirmed = AstraStreakEvents.unconfirmedStarts(accountPeerId: accountPeerId)
        // Turned off here and started again before the bot heard of either: a new streak, whatever the bot has.
        if startDay != nil && !replacesStartDay && events[friend] != AstraStreakEvents.stopped {
            unconfirmed.insert(friend)
        } else {
            unconfirmed.remove(friend)
        }
        AstraStreakEvents.storeUnconfirmedStarts(unconfirmed, accountPeerId: accountPeerId)
        events[friend] = startDay ?? AstraStreakEvents.stopped
        AstraStreakEvents.store(events, accountPeerId: accountPeerId)
    }

    /// Forgets the events a sync handed over, unless something was done to that friend again since.
    static func handedOver(_ sent: [Int64: Int32], accountPeerId: EnginePeer.Id) {
        var events = AstraStreakEvents.pending(accountPeerId: accountPeerId)
        let unconfirmed = AstraStreakEvents.unconfirmedStarts(accountPeerId: accountPeerId)
        for (friend, value) in sent where events[friend] == value && !unconfirmed.contains(friend) {
            events.removeValue(forKey: friend)
        }
        AstraStreakEvents.store(events, accountPeerId: accountPeerId)
    }
}

extension AstraMessageStore {
    /// Turns a streak on (from `startDay`) or off (nil) by the user's hand: the streak bot hands it to the account's other
    /// devices.
    func astraUserSetStreak(accountPeerId: EnginePeer.Id, peerId: EnginePeer.Id, startDay: Int32?) {
        self.setStreak(peerId: peerId, startDay: startDay)
        AstraStreakEvents.note(accountPeerId: accountPeerId, peerId: peerId, startDay: startDay)
    }

    /// Moves the first day of a running streak back, on all the account's devices.
    func astraUserMoveStreakStart(accountPeerId: EnginePeer.Id, peerId: EnginePeer.Id, startDay: Int32) {
        self.setStreakStartDay(peerId: peerId, startDay: startDay)
        AstraStreakEvents.note(accountPeerId: accountPeerId, peerId: peerId, startDay: startDay, replacesStartDay: true)
    }
}

// MARK: - Keeping the values up to date

/// Counts the streaks of an account whenever their chats change, keeps the values shown in the chat list, and sends
/// the numbers to the streak bot when it is linked.
public final class AstraStreakManager {
    private static var managers: [EnginePeer.Id: AstraStreakManager] = [:]

    public static func start(context: AccountContext) {
        let peerId = context.account.peerId
        if let existing = AstraStreakManager.managers[peerId] {
            if existing.account === context.account {
                return
            }
            // A new login of the same user is a new Account with its own postbox and store: the old manager would keep
            // counting from the closed ones, so it is stopped and replaced.
            existing.stop()
        }
        AstraStreakManager.managers[peerId] = AstraStreakManager(context: context)
    }

    static func forAccount(_ peerId: EnginePeer.Id) -> AstraStreakManager? {
        return AstraStreakManager.managers[peerId]
    }

    private let accountPeerId: EnginePeer.Id
    private let account: Account
    private let store: AstraMessageStore
    private var disposable: Disposable?
    private var timer: SwiftSignalKit.Timer?
    private let refreshPipe = ValuePipe<Void>()
    private var states: [EnginePeer.Id: AstraStreakState] = [:]
    /// The streaks on this device with their start days, as stored.
    private var localStreaks: [EnginePeer.Id: Int32] = [:]
    /// The days restored on this device, sent to the bot so the account's other devices count them too.
    private var localRestores: [EnginePeer.Id: Set<Int32>] = [:]
    private var localStreaksDisposable: Disposable?
    private var lastSync: Double = 0.0
    private var lastSyncedStates: [EnginePeer.Id: AstraStreakState] = [:]
    /// The bot token the numbers were last sent with: a new link (a new token) sends them again at once.
    private var lastSyncedToken: String?
    /// Syncs in a row the server answered but did not take, and the token they went with.
    private var syncRefusals = 0
    private var refusedToken: String?
    private let statesPromise = ValuePromise<[EnginePeer.Id: AstraStreakState]>([:], ignoreRepeated: true)
    /// The streaks the bot keeps for the account (on all of its devices), from the last sync; nil until one answered with
    /// the list.
    private let sharedPromise = ValuePromise<Set<EnginePeer.Id>?>(nil, ignoreRepeated: true)
    /// The next sync goes now, not after the usual wait.
    private var forceSync = false
    private var syncCompletions: [(Bool) -> Void] = []

    var statesSignal: Signal<[EnginePeer.Id: AstraStreakState], NoError> {
        return self.statesPromise.get()
    }

    var sharedSignal: Signal<Set<EnginePeer.Id>?, NoError> {
        return self.sharedPromise.get()
    }

    /// Sends the streaks to the bot now; `completion` says whether the bot took them.
    func syncNow(completion: @escaping (Bool) -> Void) {
        self.syncCompletions.append(completion)
        self.forceSync = true
        self.syncRefusals = 0
        self.syncIfNeeded()
    }

    private func finishSync(_ success: Bool) {
        let completions = self.syncCompletions
        self.syncCompletions = []
        for completion in completions {
            completion(success)
        }
    }

    private init(context: AccountContext) {
        self.accountPeerId = context.account.peerId
        self.account = context.account
        self.store = AstraMessageStore.forAccount(context.account)
        let account = self.account
        let store = self.store

        let streaks = store.streaks()
        self.localStreaksDisposable = (streaks |> deliverOnMainQueue).start(next: { [weak self] streaks in
            self?.localStreaks = streaks
        })
        // Recounted when a chat with a streak gets a message, when a restore is saved, and every minute (the day changes).
        let topMessages = streaks
        |> mapToSignal { streaks -> Signal<[EnginePeer.Id: Int32], NoError> in
            return AstraStreak.topMessageIds(account: account, peerIds: Array(streaks.keys))
        }
        let ticks: Signal<Void, NoError> = .single(Void()) |> then(self.refreshPipe.signal())

        self.disposable = (combineLatest(streaks, topMessages, ticks)
        |> mapToSignal { streaks, _, _ -> Signal<([EnginePeer.Id: AstraStreakState], [EnginePeer.Id: Set<Int32>]), NoError> in
            if streaks.isEmpty {
                return .single(([:], [:]))
            }
            let signals = streaks.map { peerId, startDay -> Signal<(EnginePeer.Id, AstraStreakState, Set<Int32>), NoError> in
                return store.streakRestores(peerId: peerId)
                |> mapToSignal { restores in
                    return AstraStreak.compute(account: account, peerId: peerId, startDay: startDay, localRestores: restores)
                    |> map { (peerId, $0, restores) }
                }
            }
            return combineLatest(signals)
            |> map { pairs -> ([EnginePeer.Id: AstraStreakState], [EnginePeer.Id: Set<Int32>]) in
                var result: [EnginePeer.Id: AstraStreakState] = [:]
                var restores: [EnginePeer.Id: Set<Int32>] = [:]
                for (peerId, state, peerRestores) in pairs {
                    result[peerId] = state
                    restores[peerId] = peerRestores
                }
                return (result, restores)
            }
        }
        |> deliverOnMainQueue).start(next: { [weak self] states, restores in
            self?.localRestores = restores
            self?.apply(states)
        })

        self.timer = SwiftSignalKit.Timer(timeout: 60.0, repeat: true, completion: { [weak self] in
            self?.refreshPipe.putNext(Void())
        }, queue: .mainQueue())
        self.timer?.start()
    }

    func refresh() {
        self.refreshPipe.putNext(Void())
    }

    /// The account was logged out on this device: its streaks are no longer counted or sent. Main queue.
    public static func accountLoggedOut(_ peerId: EnginePeer.Id) {
        AstraStreakManager.managers[peerId]?.stop()
        AstraStreakManager.managers[peerId] = nil
        AstraBadgeSync.stop(peerId)
        AstraStreakBot.accountLoggedOut(peerId)
    }

    /// Stops counting and syncing, for a manager whose account was logged out or replaced by a new login.
    private func stop() {
        self.disposable?.dispose()
        self.disposable = nil
        self.localStreaksDisposable?.dispose()
        self.localStreaksDisposable = nil
        self.timer?.invalidate()
        self.timer = nil
        self.finishSync(false)
    }

    private func apply(_ states: [EnginePeer.Id: AstraStreakState]) {
        let removed = Set(self.states.keys).subtracting(states.keys)
        for peerId in removed {
            AstraStreak.setCached(accountPeerId: self.accountPeerId, peerId: peerId, state: nil)
        }
        for (peerId, state) in states {
            AstraStreak.setCached(accountPeerId: self.accountPeerId, peerId: peerId, state: state)
        }
        self.states = states
        self.statesPromise.set(states)
        self.syncIfNeeded()
    }

    /// The bot gets the numbers when they change, at most once a minute, and every 15 minutes otherwise. A sync the
    /// server did not take is retried the next minute (later after several refusals): right after linking the token is sent before Start is pressed in
    /// the bot, and the server turns it away until then.
    private func syncIfNeeded() {
        guard AstraStreakBot.isAvailable, let token = AstraStreakBot.token(accountPeerId: self.accountPeerId) else {
            self.finishSync(false)
            return
        }
        let now = CFAbsoluteTimeGetCurrent()
        let accountPeerId = self.accountPeerId
        // A count still growing while the chat's history loads is not sent: the bot would show the friend a short one.
        let states = self.states.filter { !$0.value.isLoadingHistory }
        let changed = states != self.lastSyncedStates || token != self.lastSyncedToken || !AstraStreakEvents.pending(accountPeerId: accountPeerId).isEmpty
        // After a refusal in 1, 2, 4 and 8 minutes, then every 15; with a new token from the start.
        let refusals = token == self.refusedToken ? self.syncRefusals : 0
        let wait = min(60.0 * pow(2.0, Double(min(max(refusals - 1, 0), 4))), 15.0 * 60.0)
        if !self.forceSync && !(changed && now - self.lastSync > wait) && now - self.lastSync < 15.0 * 60.0 {
            return
        }
        self.forceSync = false
        self.lastSync = now
        self.lastSyncedStates = states
        self.lastSyncedToken = token
        let store = self.store
        let localRestores = self.localRestores
        AstraStreakBot.sync(accountPeerId: accountPeerId, states: states, startDays: self.localStreaks, restores: localRestores, completion: { [weak self] result, status in
            Queue.mainQueue().async {
                guard let result = result else {
                    if let self {
                        if self.lastSyncedToken == token {
                            self.lastSyncedToken = nil
                        }
                        // Without an answer (no network) the next minute tries again; a server that refuses is asked less.
                        self.syncRefusals = status == 0 ? 0 : self.syncRefusals + 1
                        self.refusedToken = token
                    }
                    self?.finishSync(false)
                    return
                }
                self?.syncRefusals = 0
                AstraStreakEvents.handedOver(result.sentEvents, accountPeerId: accountPeerId)
                if let shared = result.streaks {
                    AstraStreakEvents.resolveUnconfirmedStarts(active: Set(shared.keys.map { $0.id._internalGetInt64Value() }), stopped: Set(result.stopped.map { $0.id._internalGetInt64Value() }), accountPeerId: accountPeerId)
                }
                self?.merge(result)
                self?.finishSync(true)
                var applied = false
                for restore in result.restores {
                    // Only what the rules allow now: yesterday, or the day that broke the streak in the last week (the
                    // bot promised the friend that it counts once this app is online, which may be days later).
                    guard let state = states[restore.peerId] else {
                        continue
                    }
                    let isYesterday = state.restorableDay == restore.day && state.restoresLeft > 0
                    let isLastBreak = state.lastBreak.map { $0.day == restore.day && $0.canRestore } ?? false
                    if isYesterday || isLastBreak {
                        store.addStreakRestore(peerId: restore.peerId, day: restore.day)
                        applied = true
                    }
                }
                // Days another device of the account restored (a request from the bot reaches only one of them).
                for (peerId, day) in result.restored where states[peerId] != nil && !(localRestores[peerId]?.contains(day) ?? false) {
                    store.addStreakRestore(peerId: peerId, day: day)
                    applied = true
                }
                if applied {
                    self?.lastSync = 0.0
                    // Counted again now, not at the next minute tick.
                    self?.refresh()
                }
            }
        })
    }

    /// Takes the account's list from the bot: streaks started on another device come here with the same start day, and
    /// streaks turned off there go off here too. A friend with something done on this device that the bot has not
    /// taken yet is left as it is: that newer change goes out with the next sync.
    private func merge(_ result: AstraStreakBot.SyncResult) {
        guard let shared = result.streaks else {
            return
        }
        self.sharedPromise.set(Set(shared.keys))
        let pending = AstraStreakEvents.pending(accountPeerId: self.accountPeerId)
        func isPending(_ peerId: EnginePeer.Id) -> Bool {
            return pending[peerId.id._internalGetInt64Value()] != nil
        }
        for (peerId, startDay) in shared where !isPending(peerId) && self.localStreaks[peerId] != startDay {
            self.store.setStreakStartDay(peerId: peerId, startDay: startDay)
        }
        for peerId in result.stopped where !isPending(peerId) && self.localStreaks[peerId] != nil && shared[peerId] == nil {
            self.store.setStreak(peerId: peerId, startDay: nil)
        }
    }
}

// MARK: - The streak screen

private final class AstraStreakArguments {
    let start: () -> Void
    let stop: () -> Void
    let restore: () -> Void
    let linkBot: () -> Void
    let unlinkBot: () -> Void
    let invite: () -> Void
    let openPet: () -> Void
    let save: () -> Void
    let countEarlierDays: (Int32, Int) -> Void
    let restoreBreak: (Int32, Int32, Int) -> Void
    let context: AccountContext

    init(context: AccountContext, countEarlierDays: @escaping (Int32, Int) -> Void, restoreBreak: @escaping (Int32, Int32, Int) -> Void, start: @escaping () -> Void, stop: @escaping () -> Void, restore: @escaping () -> Void, linkBot: @escaping () -> Void, unlinkBot: @escaping () -> Void, invite: @escaping () -> Void, openPet: @escaping () -> Void, save: @escaping () -> Void) {
        self.context = context
        self.countEarlierDays = countEarlierDays
        self.restoreBreak = restoreBreak
        self.save = save
        self.openPet = openPet
        self.start = start
        self.stop = stop
        self.restore = restore
        self.linkBot = linkBot
        self.unlinkBot = unlinkBot
        self.invite = invite
    }
}

/// What a row of the streak screen does when tapped.
private enum AstraStreakRowAction: Equatable {
    case none
    case start
    case stop
    case restore
    case linkBot
    case unlinkBot
    case invite
    case openPet
    case save
    case countEarlierDays(startDay: Int32, count: Int)
    case restoreBreak(day: Int32, firstDay: Int32, count: Int)
}

/// The streak screen in Telegram's settings style: rows with icons (or the people's avatars), grouped in blocks, with
/// short footers.
private enum AstraStreakEntry: ItemListNodeEntry {
    case header(Int32, Int32, String)
    case row(Int32, Int32, UIImage?, EnginePeer?, String, String, AstraStreakRowAction)
    case button(Int32, Int32, String, ItemListActionKind, AstraStreakRowAction)
    case footer(Int32, Int32, String)

    var section: ItemListSectionId {
        switch self {
        case let .header(_, section, _), let .row(_, section, _, _, _, _, _), let .button(_, section, _, _, _), let .footer(_, section, _):
            return ItemListSectionId(section)
        }
    }

    var stableId: Int32 {
        switch self {
        case let .header(id, _, _), let .row(id, _, _, _, _, _, _), let .button(id, _, _, _, _), let .footer(id, _, _):
            return id
        }
    }

    static func ==(lhs: AstraStreakEntry, rhs: AstraStreakEntry) -> Bool {
        switch (lhs, rhs) {
        case let (.header(a1, b1, c1), .header(a2, b2, c2)):
            return a1 == a2 && b1 == b2 && c1 == c2
        case let (.row(a1, b1, i1, p1, c1, d1, e1), .row(a2, b2, i2, p2, c2, d2, e2)):
            return a1 == a2 && b1 == b2 && i1 === i2 && p1 == p2 && c1 == c2 && d1 == d2 && e1 == e2
        case let (.button(a1, b1, c1, d1, e1), .button(a2, b2, c2, d2, e2)):
            return a1 == a2 && b1 == b2 && c1 == c2 && d1 == d2 && e1 == e2
        case let (.footer(a1, b1, c1), .footer(a2, b2, c2)):
            return a1 == a2 && b1 == b2 && c1 == c2
        default:
            return false
        }
    }

    static func <(lhs: AstraStreakEntry, rhs: AstraStreakEntry) -> Bool {
        return lhs.stableId < rhs.stableId
    }

    func item(presentationData: ItemListPresentationData, arguments: Any) -> ListViewItem {
        let arguments = arguments as! AstraStreakArguments
        let perform: (AstraStreakRowAction) -> Void = { action in
            switch action {
            case .none:
                break
            case .start:
                arguments.start()
            case .stop:
                arguments.stop()
            case .restore:
                arguments.restore()
            case .linkBot:
                arguments.linkBot()
            case .unlinkBot:
                arguments.unlinkBot()
            case .invite:
                arguments.invite()
            case .openPet:
                arguments.openPet()
            case .save:
                arguments.save()
            case let .countEarlierDays(startDay, count):
                arguments.countEarlierDays(startDay, count)
            case let .restoreBreak(day, firstDay, count):
                arguments.restoreBreak(day, firstDay, count)
            }
        }
        switch self {
        case let .header(_, _, text):
            return ItemListSectionHeaderItem(presentationData: presentationData, text: text, sectionId: self.section)
        case let .row(_, _, icon, peer, title, label, action):
            return ItemListDisclosureItem(presentationData: presentationData, systemStyle: .glass, icon: icon, context: peer != nil ? arguments.context : nil, iconPeer: peer, title: title, label: label, sectionId: self.section, style: .blocks, disclosureStyle: action == .none ? .none : .arrow, action: action == .none ? nil : {
                perform(action)
            })
        case let .button(_, _, title, kind, action):
            return ItemListActionItem(presentationData: presentationData, systemStyle: .glass, title: title, kind: kind, alignment: .natural, sectionId: self.section, style: .blocks, action: {
                perform(action)
            })
        case let .footer(_, _, text):
            return ItemListTextItem(presentationData: presentationData, text: .plain(text), sectionId: self.section)
        }
    }
}

/// Icons of the streak screens.
enum AstraStreakIcons {
    static let flame = AstraGramSettingsIcons.symbol("flame.fill", UIColor(rgb: 0xFF6A00))
    static let restore = AstraGramSettingsIcons.symbol("arrow.counterclockwise", UIColor(rgb: 0x34C759))
    static let pet = AstraGramSettingsIcons.symbol("face.smiling.inverse", UIColor(rgb: 0xFF9F0A))
    static let calendar = AstraGramSettingsIcons.symbol("calendar", UIColor(rgb: 0xFF453A))
    static let me = AstraGramSettingsIcons.symbol("person.fill", UIColor(rgb: 0x0A84FF))
    static let them = AstraGramSettingsIcons.symbol("bubble.left.fill", UIColor(rgb: 0x34C759))
    static let save = AstraGramSettingsIcons.symbol("icloud.and.arrow.up.fill", UIColor(rgb: 0x007AFF))
}

/// The streak with one person: how it stands, restoring yesterday, the bot for someone without AstraGram.
public func astraStreakController(context: AccountContext, peerId: EnginePeer.Id) -> ViewController {
    var presentControllerImpl: ((ViewController) -> Void)?
    var navigationControllerImpl: (() -> NavigationController?)?
    let store = AstraMessageStore.forAccount(context.account)
    AstraStreakManager.start(context: context)
    let accountPeerId = context.account.peerId
    let botLinked = ValuePromise<Bool>(AstraStreakBot.isLinked(accountPeerId: accountPeerId), ignoreRepeated: true)

    let peer = context.engine.data.get(TelegramEngine.EngineData.Item.Peer.Peer(id: peerId))

    func showAlert(title: String, text: String, actionTitle: String, destructive: Bool = false, action: @escaping () -> Void) {
        guard let top = astraTopViewController() else {
            return
        }
        let isRussian = astraIsRussian(context)
        let alert = UIAlertController(title: title, message: text, preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: isRussian ? "Отмена" : "Cancel", style: .cancel, handler: nil))
        alert.addAction(UIAlertAction(title: actionTitle, style: destructive ? .destructive : .default, handler: { _ in
            action()
        }))
        alert.astraFollowTheme(context)
        top.present(alert, animated: true)
    }

    func send(_ text: String) {
        let _ = enqueueMessages(account: context.account, peerId: peerId, messages: [.message(text: text, attributes: [], inlineStickers: [:], mediaReference: nil, threadId: nil, replyToMessageId: nil, replyToStoryId: nil, localGroupingKey: nil, correlationId: nil, bubbleUpEmojiOrStickersets: [])]).startStandalone()
    }

    func toast(_ text: String) {
        let presentationData = context.sharedContext.currentPresentationData.with { $0 }
        presentControllerImpl?(UndoOverlayController(presentationData: presentationData, content: .info(title: nil, text: text, timeout: nil, customUndoText: nil), elevatedLayout: false, action: { _ in return false }))
    }

    let arguments = AstraStreakArguments(
        context: context,
        countEarlierDays: { startDay, count in
            let isRussian = astraIsRussian(context)
            let days = astraDaysText(count, isRussian: isRussian)
            showAlert(title: isRussian ? "Вернуть прежний счёт?" : "Bring back the earlier count?", text: isRussian ? "Огонёк будет считаться с более раннего дня: \(days). Так будет на всех ваших устройствах." : "The streak will be counted from an earlier day: \(days). This applies to all your devices.", actionTitle: isRussian ? "Вернуть" : "Bring Back", action: {
                store.astraUserMoveStreakStart(accountPeerId: accountPeerId, peerId: peerId, startDay: startDay)
                AstraHaptics.success()
                AstraStreakManager.forAccount(accountPeerId)?.refresh()
            })
        },
        restoreBreak: { day, firstDay, count in
            let isRussian = astraIsRussian(context)
            let text = AstraStreak.restoreMessageText(day: day, isRussian: isRussian)
            let visibleText = text.trimmingCharacters(in: AstraStreak.invisibleCharacters)
            let days = astraDaysText(count, isRussian: isRussian)
            showAlert(title: isRussian ? "Вернуть прежний счёт?" : "Bring back the earlier count?", text: isRussian ? "Пропущенный день засчитается, и счёт станет: \(days). В чат уйдёт сообщение «\(visibleText)», чтобы восстановление увидел и собеседник." : "The missed day will count, and the streak becomes: \(days). The message “\(visibleText)” goes to the chat, so the other person sees the restore too.", actionTitle: isRussian ? "Вернуть" : "Bring Back", action: {
                store.addStreakRestore(peerId: peerId, day: day)
                let _ = (store.streaks() |> take(1) |> deliverOnMainQueue).start(next: { streaks in
                    if let startDay = streaks[peerId], startDay > firstDay {
                        store.astraUserMoveStreakStart(accountPeerId: accountPeerId, peerId: peerId, startDay: firstDay)
                    }
                    AstraStreakManager.forAccount(accountPeerId)?.refresh()
                })
                send(text)
                AstraHaptics.success()
            })
        },
        start: {
            let isRussian = astraIsRussian(context)
            let _ = (peer |> take(1) |> deliverOnMainQueue).start(next: { peer in
                guard let peer = peer, AstraStreakBot.isAvailable, !peer.astraUsesAstraGram else {
                    // Both on AstraGram: each phone counts the streak by itself, no bot is needed.
                    store.astraUserSetStreak(accountPeerId: accountPeerId, peerId: peerId, startDay: AstraStreak.today())
                    AstraHaptics.success()
                    return
                }
                guard let top = astraTopViewController() else {
                    return
                }
                let name = peer.compactDisplayTitle
                let alert = UIAlertController(
                    title: isRussian ? "Начать огонёк · \(name)?" : "Start a streak with \(name)?",
                    message: isRussian
                        ? "У собеседника обычный Telegram, поэтому счёт он увидит в боте @\(AstraStreakBot.username). AstraGram сам подключит бота с вашей стороны и отправит в чат ссылку на бота: собеседнику достаточно один раз нажать в нём «Старт». Боту уходят только числа: счёт и сколько сообщений написано сегодня, тексты — никогда."
                        : "\(name) uses plain Telegram, so \(name) sees the count in the bot @\(AstraStreakBot.username). AstraGram connects the bot on your side and sends \(name) a link to it; \(name) only presses Start in it once. The bot gets only numbers: the count and how many messages were written today, never texts.",
                    preferredStyle: .alert
                )
                alert.addAction(UIAlertAction(title: isRussian ? "Начать и пригласить" : "Start and Invite", style: .default, handler: { _ in
                    store.astraUserSetStreak(accountPeerId: accountPeerId, peerId: peerId, startDay: AstraStreak.today())
                    AstraHaptics.success()
                    let finish = {
                        let inviteLink = "\(AstraStreakBot.link)?start=f\(accountPeerId.id._internalGetInt64Value())"
                        send(isRussian ? "Давай держать огонёк 🔥 Каждый день по \(AstraStreak.messagesPerDay) сообщения друг другу. Счёт и напоминания — в боте, нажми «Старт»: \(inviteLink)" : "Let's keep a streak 🔥 \(AstraStreak.messagesPerDay) messages to each other every day. The count and reminders are in the bot, press Start: \(inviteLink)")
                        toast(isRussian ? "Огонёк начат, приглашение отправлено" : "Streak started, invitation sent")
                        AstraStreakManager.forAccount(accountPeerId)?.refresh()
                    }
                    if AstraStreakBot.isLinked(accountPeerId: accountPeerId) {
                        finish()
                    } else {
                        AstraStreakBot.linkSilently(context: context, completion: { linked in
                            if linked {
                                botLinked.set(true)
                            }
                            finish()
                        })
                    }
                }))
                alert.addAction(UIAlertAction(title: isRussian ? "Только начать" : "Just Start", style: .default, handler: { _ in
                    store.astraUserSetStreak(accountPeerId: accountPeerId, peerId: peerId, startDay: AstraStreak.today())
                    AstraHaptics.success()
                }))
                alert.addAction(UIAlertAction(title: isRussian ? "Отмена" : "Cancel", style: .cancel, handler: nil))
                alert.astraFollowTheme(context)
                top.present(alert, animated: true)
            })
        },
        stop: {
            let isRussian = astraIsRussian(context)
            showAlert(title: isRussian ? "Выключить огонёк?" : "Turn off the streak?", text: isRussian ? "Счёт и восстановления этого огонька пропадут. Начать можно заново, но с нуля." : "The count and restores of this streak are lost. You can start again, from zero.", actionTitle: isRussian ? "Выключить" : "Turn Off", destructive: true, action: {
                store.astraUserSetStreak(accountPeerId: accountPeerId, peerId: peerId, startDay: nil)
            })
        },
        restore: {
            let isRussian = astraIsRussian(context)
            guard let state = AstraStreak.cached(accountPeerId: accountPeerId, peerId: peerId), let day = state.restorableDay, state.restoresLeft > 0 else {
                return
            }
            let text = AstraStreak.restoreMessageText(day: day, isRussian: isRussian)
            let visibleText = text.trimmingCharacters(in: AstraStreak.invisibleCharacters)
            showAlert(title: isRussian ? "Восстановить огонёк?" : "Restore the streak?", text: isRussian ? "Вчерашний день засчитается. В чат уйдёт сообщение «\(visibleText)», чтобы восстановление увидел и собеседник. Останется восстановлений на этой неделе: \(state.restoresLeft - 1)." : "Yesterday will count. The message “\(visibleText)” goes to the chat, so the other person sees the restore too. Restores left this week: \(state.restoresLeft - 1).", actionTitle: isRussian ? "Восстановить" : "Restore", action: {
                store.addStreakRestore(peerId: peerId, day: day)
                send(text)
                AstraHaptics.success()
                AstraStreakManager.forAccount(accountPeerId)?.refresh()
            })
        },
        linkBot: {
            let isRussian = astraIsRussian(context)
            showAlert(title: isRussian ? "Подключить бота огоньков?" : "Connect the streak bot?", text: isRussian ? "Бот покажет огонёк тем, у кого нет AstraGram, напомнит им написать и примет их восстановления. Для этого AstraGram будет отправлять на сервер бота ID собеседников с огоньком, счёт и сколько сообщений написано сегодня. Тексты сообщений не отправляются." : "The bot shows the streak to people without AstraGram, reminds them to write, and takes their restores. For this AstraGram sends the bot's server the IDs of people you have a streak with, the count, and how many messages were written today. Message texts are not sent.", actionTitle: isRussian ? "Подключить" : "Connect", action: {
                // Connecting is the user's choice: it turns the server connection back on if it was off.
                AstraGramSettings.update { $0.serverConnection = true }
                AstraBotGate.clearDeclined(accountPeerId: accountPeerId)
                AstraStreakBot.linkSilently(context: context, completion: { linked in
                    if linked {
                        botLinked.set(true)
                        toast(isRussian ? "Бот огоньков подключён" : "Streak bot connected")
                        AstraStreakManager.forAccount(accountPeerId)?.refresh()
                    } else {
                        AstraStreakBot.link(context: context, navigationController: navigationControllerImpl?())
                        botLinked.set(true)
                        AstraStreakManager.forAccount(accountPeerId)?.refresh()
                    }
                })
            })
        },
        unlinkBot: {
            let isRussian = astraIsRussian(context)
            showAlert(title: isRussian ? "Отключить бота?" : "Disconnect the bot?", text: isRussian ? "Подключение к серверу AstraGram выключится: сервер удалит ваши огоньки, значок, подарки и оформление, и приложение больше ничего туда не отправит — аккаунт сам не подключится снова. Подарки AstraGram и значок тоже перестанут работать, а подарки, которые вы дарили друзьям, пропадут и у них. Удалить всё, включая имя: «Конфиденциальность и данные».\(astraPlusKeepsText(accountPeerId: accountPeerId, isRussian: isRussian))" : "The AstraGram server connection turns off: the server deletes your streaks, badge, gifts and look, and the app sends it nothing more — the account won't connect again by itself. AstraGram gifts and the badge stop working too, and the gifts you gave friends disappear from their profiles. To delete everything, including your name: Privacy & Data.\(astraPlusKeepsText(accountPeerId: accountPeerId, isRussian: isRussian))", actionTitle: isRussian ? "Отключить" : "Disconnect", destructive: true, action: {
                // The badge needs the bot: left on, it would connect the bot again.
                AstraGramSettings.update {
                    $0.astraBadge = false
                    $0.serverConnection = false
                }
                AstraStreakBot.unlinkEveryAccountOnDevice()
                botLinked.set(false)
            })
        },
        invite: {
            let isRussian = astraIsRussian(context)
            // The link names who invited, so the bot can tell the other person whose streak is on its way.
            let inviteLink = "\(AstraStreakBot.link)?start=f\(accountPeerId.id._internalGetInt64Value())"
            let text = isRussian ? "Давай держать огонёк 🔥 Каждый день по \(AstraStreak.messagesPerDay) сообщения друг другу. Счёт и напоминания — в боте: \(inviteLink)" : "Let's keep a streak 🔥 \(AstraStreak.messagesPerDay) messages to each other every day. The count and reminders are in the bot: \(inviteLink)"
            showAlert(title: isRussian ? "Пригласить в бота?" : "Invite to the bot?", text: isRussian ? "В чат уйдёт сообщение:\n\n\(text)" : "This message goes to the chat:\n\n\(text)", actionTitle: isRussian ? "Отправить" : "Send", action: {
                send(text)
                toast(isRussian ? "Приглашение отправлено" : "Invitation sent")
            })
        },
        openPet: {
            astraTopViewController()?.present(AstraStreakPetController(context: context, peerId: peerId), animated: true)
        },
        save: {
            let isRussian = astraIsRussian(context)
            let syncNow = {
                guard let manager = AstraStreakManager.forAccount(accountPeerId) else {
                    return
                }
                manager.syncNow(completion: { success in
                    toast(success
                        ? (isRussian ? "Огонёк сохранён: он будет на всех ваших устройствах" : "Streak saved: it will be on all your devices")
                        : (isRussian ? "Пока не сохранилось. AstraGram попробует снова через минуту" : "Not saved yet. AstraGram tries again in a minute"))
                })
            }
            if AstraStreakBot.isLinked(accountPeerId: accountPeerId) {
                syncNow()
                return
            }
            showAlert(title: isRussian ? "Сохранить огонёк?" : "Save the streak?", text: isRussian ? "Сейчас огонёк есть только на этом устройстве. Чтобы он был на всех ваших устройствах и не пропал при переустановке, AstraGram подключит бота огоньков @\(AstraStreakBot.username): ему уходят ID собеседников с огоньком, день начала, счёт и сколько сообщений написано сегодня. Тексты сообщений не отправляются." : "The streak is only on this device now. To have it on all your devices and keep it after reinstalling, AstraGram connects the streak bot @\(AstraStreakBot.username): it gets the IDs of people you have a streak with, the start day, the count and how many messages were written today. Message texts are not sent.", actionTitle: isRussian ? "Сохранить" : "Save", action: {
                AstraStreakBot.linkSilently(context: context, completion: { linked in
                    guard linked else {
                        toast(isRussian ? "Не удалось подключить бота огоньков" : "Couldn't connect the streak bot")
                        return
                    }
                    botLinked.set(true)
                    // The bot ties the token to the account once it gets "/start" from it: the sync waits a moment.
                    Queue.mainQueue().after(5.0, {
                        syncNow()
                    })
                })
            })
        }
    )

    let states: Signal<[EnginePeer.Id: AstraStreakState], NoError> = Signal<[EnginePeer.Id: AstraStreakState], NoError>.single([:]) |> then(
        (Signal<Void, NoError>.single(Void()) |> deliverOnMainQueue)
        |> mapToSignal { _ -> Signal<[EnginePeer.Id: AstraStreakState], NoError> in
            return AstraStreakManager.forAccount(accountPeerId)?.statesSignal ?? .single([:])
        }
    )
    let shared: Signal<Set<EnginePeer.Id>?, NoError> = Signal<Set<EnginePeer.Id>?, NoError>.single(nil) |> then(
        (Signal<Void, NoError>.single(Void()) |> deliverOnMainQueue)
        |> mapToSignal { _ -> Signal<Set<EnginePeer.Id>?, NoError> in
            return AstraStreakManager.forAccount(accountPeerId)?.sharedSignal ?? .single(nil)
        }
    )

    // The days in a row the chat holds whatever day the streak started on: more than the streak counts when its first
    // day was replaced by a later one.
    let wholeChain: Signal<AstraStreakState?, NoError> = Signal<AstraStreakState?, NoError>.single(nil) |> then(
        combineLatest(store.streaks(), AstraStreak.topMessageIds(account: context.account, peerIds: [peerId]))
        |> mapToSignal { streaks, _ -> Signal<AstraStreakState?, NoError> in
            guard streaks[peerId] != nil else {
                return .single(nil)
            }
            return store.streakRestores(peerId: peerId)
            |> mapToSignal { restores -> Signal<AstraStreakState?, NoError> in
                return AstraStreak.compute(account: context.account, peerId: peerId, startDay: AstraStreak.firstPossibleDay, localRestores: restores)
                |> map { Optional($0) }
            }
        }
    )

    let signal = combineLatest(queue: .mainQueue(),
        context.sharedContext.presentationData,
        store.streaks(),
        states,
        peer,
        botLinked.get(),
        shared,
        wholeChain
    )
    |> map { presentationData, streaks, states, peer, botLinked, shared, wholeChain -> (ItemListControllerState, (ItemListNodeState, Any)) in
        let isRussian = presentationData.strings.baseLanguageCode.astraUsesRussianTexts
        let name = peer?.compactDisplayTitle ?? ""
        let need = AstraStreak.messagesPerDay
        var entries: [AstraStreakEntry] = []
        let isOn = streaks[peerId] != nil
        let state = states[peerId]

        func progress(_ value: Int32) -> String {
            let done = min(Int(value), need)
            if done >= need {
                return isRussian ? "\(need) из \(need) ✓" : "\(need) of \(need) ✓"
            }
            return isRussian ? "\(done) из \(need)" : "\(done) of \(need)"
        }

        if isOn {
            entries.append(.header(1, 0, isRussian ? "ОГОНЁК · \(name.uppercased())" : "STREAK WITH \(name.uppercased())"))
            if let state = state {
                entries.append(.row(2, 0, AstraStreakIcons.flame, nil, isRussian ? "Огонёк" : "Streak", astraDaysText(state.displayCount, isRussian: isRussian), .none))
                entries.append(.row(3, 0, AstraStreakIcons.calendar, nil, isRussian ? "Осталось восстановлений" : "Restores Left", isRussian ? "\(state.restoresLeft) из \(AstraStreak.restoresPerWeek)" : "\(state.restoresLeft) of \(AstraStreak.restoresPerWeek)", .none))

                if state.isLoadingHistory {
                    entries.append(.footer(4, 0, isRussian ? "Загружаю историю чата: счёт ещё растёт." : "Loading the chat history: the count is still growing."))
                } else if let wholeChain = wholeChain, !wholeChain.isLoadingHistory, let startDay = streaks[peerId], let earlierDay = wholeChain.firstDay, earlierDay < startDay, wholeChain.count > state.count {
                    entries.append(.row(5, 0, AstraStreakIcons.restore, nil, isRussian ? "Вернуть прежний счёт" : "Bring Back Earlier Count", astraDaysText(wholeChain.count, isRussian: isRussian), .countEarlierDays(startDay: earlierDay, count: wholeChain.count)))
                    entries.append(.footer(6, 0, isRussian ? "Перед началом этого огонька вы уже писали друг другу каждый день. Эти дни можно засчитать." : "You already wrote to each other every day before this streak started. Those days can count."))
                } else if let wholeChain = wholeChain, !wholeChain.isLoadingHistory, state.restorableDay == nil, let lastBreak = wholeChain.lastBreak, lastBreak.countBefore > 0 {
                    let total = lastBreak.countBefore + 1 + wholeChain.count
                    if lastBreak.canRestore {
                        entries.append(.row(5, 0, AstraStreakIcons.restore, nil, isRussian ? "Вернуть прежний счёт" : "Bring Back Earlier Count", astraDaysText(total, isRussian: isRussian), .restoreBreak(day: lastBreak.day, firstDay: lastBreak.day - Int32(lastBreak.countBefore), count: total)))
                    }
                    let formatter = DateFormatter()
                    formatter.locale = Locale(identifier: isRussian ? "ru_RU" : "en_US")
                    formatter.setLocalizedDateFormatFromTemplate("d MMMM")
                    let dateText = formatter.string(from: AstraStreak.date(ofDay: lastBreak.day))
                    entries.append(.footer(6, 0, isRussian ? "Огонёк прервался \(dateText): сообщений от вас \(lastBreak.mine), от собеседника \(lastBreak.theirs), а нужно по \(need). Один пропущенный день можно вернуть в течение недели." : "The streak broke on \(dateText): \(lastBreak.mine) messages from you, \(lastBreak.theirs) from \(name), \(need) each are needed. One missed day can be brought back within a week."))
                }

                entries.append(.header(10, 1, isRussian ? "СЕГОДНЯ" : "TODAY"))
                // Icons the size of the other rows' (an avatar row is taller, and one's own avatar is drawn as Saved Messages).
                entries.append(.row(11, 1, AstraStreakIcons.me, nil, isRussian ? "Вы" : "You", progress(Int32(state.todayMine)), .none))
                entries.append(.row(12, 1, AstraStreakIcons.them, nil, name, progress(Int32(state.todayTheirs)), .none))
                let statusText: String
                if state.todayDone {
                    statusText = isRussian ? "Сегодня засчитано — огонёк горит." : "Today counts — the streak is alive."
                } else if state.restorableDay != nil {
                    statusText = isRussian ? "Вчера не набралось по \(need) сообщения. Восстановите вчерашний день, иначе огонёк начнётся заново." : "Yesterday didn't reach \(need) messages each. Restore it, or the streak starts over."
                } else if state.isOutOfRestores {
                    statusText = isRussian ? "Вчера не набралось по \(need) сообщения, а восстановления на той неделе закончились: огонёк начинается заново." : "Yesterday didn't reach \(need) messages each, and that week's restores are used up: the streak starts over."
                } else {
                    statusText = isRussian ? "Напишите друг другу хотя бы по \(need) сообщения, чтобы день засчитался." : "Write at least \(need) messages each for today to count."
                }
                entries.append(.footer(19, 1, statusText))

                entries.append(.row(20, 2, AstraStreakIcons.pet, nil, isRussian ? "Серийчик" : "Streak Buddy", "", .openPet))
                if state.restorableDay != nil {
                    entries.append(.row(21, 2, AstraStreakIcons.restore, nil, isRussian ? "Восстановить вчера" : "Restore Yesterday", "", .restore))
                } else if state.isOutOfRestores {
                    entries.append(.row(21, 2, AstraStreakIcons.restore, nil, isRussian ? "Восстановлений не осталось" : "No Restores Left", "", .none))
                }
            } else {
                entries.append(.footer(19, 0, isRussian ? "Считаю…" : "Counting…"))
            }

            // Still only on this device: the bot is not connected, the start has not reached it yet, or its list (from
            // the last sync) does not have this streak.
            let startNotSent = AstraStreakEvents.pending(accountPeerId: accountPeerId)[peerId.id._internalGetInt64Value()] != nil
            let missingFromBot = shared.map { !$0.contains(peerId) } ?? false
            if AstraStreakBot.isAvailable && peerId.namespace == Namespaces.Peer.CloudUser && (!botLinked || startNotSent || missingFromBot) {
                entries.append(.row(25, 5, AstraStreakIcons.save, nil, isRussian ? "Сохранить огонёк" : "Save Streak", "", .save))
                entries.append(.footer(29, 5, isRussian ? "Огонёк пока есть только на этом устройстве. Сохраните его, чтобы он был на всех ваших устройствах и не пропал при переустановке." : "This streak is only on this device for now. Save it to have it on all your devices and keep it after reinstalling."))
            }

            if AstraStreakBot.isAvailable, let peer = peer, !peer.astraUsesAstraGram {
                entries.append(.header(30, 3, isRussian ? "БОТ ОГОНЬКОВ" : "STREAK BOT"))
                entries.append(.button(31, 3, isRussian ? "Пригласить собеседника в бота" : "Invite \(name) to the Bot", .generic, .invite))
                if botLinked {
                    entries.append(.button(32, 3, isRussian ? "Отключить бота" : "Disconnect Bot", .destructive, .unlinkBot))
                } else {
                    entries.append(.button(32, 3, isRussian ? "Подключить бота" : "Connect Bot", .generic, .linkBot))
                }
                entries.append(.footer(39, 3, isRussian ? "У собеседника нет AstraGram: счёт, напоминания и восстановление — в боте @\(AstraStreakBot.username). Боту уходят только числа." : "\(name) doesn't use AstraGram: the count, reminders and restores are in the bot @\(AstraStreakBot.username). The bot gets only numbers."))
            }

            entries.append(.button(40, 4, isRussian ? "Выключить огонёк" : "Turn Off Streak", .destructive, .stop))
            entries.append(.footer(49, 4, isRussian ? "Пропущенный день можно восстановить на следующий день — до \(AstraStreak.restoresPerWeek) раз в неделю." : "A missed day can be restored the next day — up to \(AstraStreak.restoresPerWeek) times a week."))
        } else {
            entries.append(.header(1, 0, isRussian ? "ОГОНЁК · \(name.uppercased())" : "STREAK WITH \(name.uppercased())"))
            entries.append(.row(2, 0, AstraStreakIcons.flame, nil, isRussian ? "Начать огонёк" : "Start a Streak", "", .start))
            entries.append(.footer(9, 0, isRussian ? "Пишите друг другу каждый день хотя бы по \(need) сообщения — огонёк будет расти, а Серийчик в чате взрослеть. Работает и с теми, у кого нет AstraGram." : "Write at least \(need) messages each every day — the streak grows and the buddy in the chat grows up. Works with people without AstraGram too."))
        }

        let controllerState = ItemListControllerState(presentationData: ItemListPresentationData(presentationData), title: .text(isRussian ? "Огонёк" : "Streak"), leftNavigationButton: nil, rightNavigationButton: nil, backNavigationButton: ItemListBackButton(title: presentationData.strings.Common_Back))
        let listState = ItemListNodeState(presentationData: ItemListPresentationData(presentationData), entries: entries, style: .blocks, animateChanges: true)
        return (controllerState, (listState, arguments))
    }

    let controller = ItemListController(context: context, state: signal)
    presentControllerImpl = { [weak controller] c in
        controller?.present(c, in: .window(.root))
    }
    navigationControllerImpl = { [weak controller] in
        return controller?.navigationController as? NavigationController
    }
    return controller
}

/// Pushes the streak screen from anywhere (a profile, the chat list menu).
public func astraOpenStreak(context: AccountContext, peerId: EnginePeer.Id) {
    let controller = astraStreakController(context: context, peerId: peerId)
    if let navigationController = context.sharedContext.mainWindow?.viewController as? NavigationController {
        navigationController.pushViewController(controller)
    }
}

// MARK: - All streaks

private final class AstraStreaksListArguments {
    let context: AccountContext
    let open: (EnginePeer.Id) -> Void
    let syncDevices: () -> Void

    init(context: AccountContext, open: @escaping (EnginePeer.Id) -> Void, syncDevices: @escaping () -> Void) {
        self.context = context
        self.open = open
        self.syncDevices = syncDevices
    }
}

private enum AstraStreaksListEntry: ItemListNodeEntry {
    case header(Int32, Int32, String)
    case streak(Int32, Int32, EnginePeer, String)
    case syncDevices(Int32, Int32, String)
    case footer(Int32, Int32, String)

    var section: ItemListSectionId {
        switch self {
        case let .header(_, section, _), let .streak(_, section, _, _), let .syncDevices(_, section, _), let .footer(_, section, _):
            return ItemListSectionId(section)
        }
    }

    var stableId: Int32 {
        switch self {
        case let .header(id, _, _), let .streak(id, _, _, _), let .syncDevices(id, _, _), let .footer(id, _, _):
            return id
        }
    }

    static func <(lhs: AstraStreaksListEntry, rhs: AstraStreaksListEntry) -> Bool {
        return lhs.stableId < rhs.stableId
    }

    func item(presentationData: ItemListPresentationData, arguments: Any) -> ListViewItem {
        let arguments = arguments as! AstraStreaksListArguments
        switch self {
        case let .header(_, _, text):
            return ItemListSectionHeaderItem(presentationData: presentationData, text: text, sectionId: self.section)
        case let .streak(_, _, peer, label):
            return ItemListDisclosureItem(presentationData: presentationData, systemStyle: .glass, context: arguments.context, iconPeer: peer, title: peer.compactDisplayTitle, label: label, sectionId: self.section, style: .blocks, action: {
                arguments.open(peer.id)
            })
        case let .syncDevices(_, _, title):
            return ItemListActionItem(presentationData: presentationData, systemStyle: .glass, title: title, kind: .generic, alignment: .natural, sectionId: self.section, style: .blocks, action: {
                arguments.syncDevices()
            })
        case let .footer(_, _, text):
            return ItemListTextItem(presentationData: presentationData, text: .plain(text), sectionId: self.section)
        }
    }
}

/// Every streak of the account, the longest first.
public func astraStreaksListController(context: AccountContext) -> ViewController {
    var pushImpl: ((ViewController) -> Void)?
    AstraStreakManager.start(context: context)
    let accountPeerId = context.account.peerId
    let store = AstraMessageStore.forAccount(context.account)
    let open: (EnginePeer.Id) -> Void = { peerId in
        pushImpl?(astraStreakController(context: context, peerId: peerId))
    }
    let botLinked = ValuePromise<Bool>(AstraStreakBot.isLinked(accountPeerId: accountPeerId), ignoreRepeated: true)
    let syncDevices: () -> Void = {
        guard let top = astraTopViewController() else {
            return
        }
        let isRussian = astraIsRussian(context)
        let alert = UIAlertController(
            title: isRussian ? "Огоньки на всех устройствах?" : "Streaks on all devices?",
            message: isRussian
                ? "Список огоньков этого аккаунта будет общим на всех устройствах, где он подключён: огонёк, начатый на одном, появится на других. Для этого AstraGram подключит бота огоньков @\(AstraStreakBot.username): ему уходят ID собеседников с огоньком, день начала, счёт и сколько сообщений написано сегодня. Тексты сообщений не отправляются. Подключите так каждое устройство."
                : "This account's streaks will be the same on every device where this is on: a streak started on one shows up on the others. For this AstraGram connects the streak bot @\(AstraStreakBot.username): it gets the IDs of people you have a streak with, the start day, the count and how many messages were written today. Message texts are not sent. Turn this on on each device.",
            preferredStyle: .alert
        )
        alert.addAction(UIAlertAction(title: isRussian ? "Отмена" : "Cancel", style: .cancel, handler: nil))
        alert.addAction(UIAlertAction(title: isRussian ? "Подключить" : "Connect", style: .default, handler: { _ in
            astraToast(context: context, isRussian ? "Подключаем…" : "Connecting…")
            AstraStreakBot.linkSilently(context: context, completion: { linked in
                if linked {
                    botLinked.set(true)
                    AstraStreakManager.forAccount(accountPeerId)?.refresh()
                    astraToast(context: context, isRussian ? "Синхронизация огоньков включена" : "Streak sync is on")
                } else {
                    astraToast(context: context, isRussian ? "Не получилось подключиться. Проверьте интернет и попробуйте ещё раз" : "Couldn't connect. Check the connection and try again")
                }
            })
        }))
        alert.astraFollowTheme(context)
        top.present(alert, animated: true)
    }

    let peers = store.streaks()
    |> mapToSignal { streaks -> Signal<[EnginePeer], NoError> in
        return context.engine.data.get(EngineDataMap(streaks.keys.map(TelegramEngine.EngineData.Item.Peer.Peer.init(id:))))
        |> map { peers -> [EnginePeer] in
            return peers.values.compactMap { $0 }
        }
    }
    let states: Signal<[EnginePeer.Id: AstraStreakState], NoError> = (Signal<Void, NoError>.single(Void()) |> deliverOnMainQueue)
    |> mapToSignal { _ -> Signal<[EnginePeer.Id: AstraStreakState], NoError> in
        return AstraStreakManager.forAccount(accountPeerId)?.statesSignal ?? .single([:])
    }

    let arguments = AstraStreaksListArguments(context: context, open: open, syncDevices: syncDevices)
    let signal = combineLatest(queue: .mainQueue(), context.sharedContext.presentationData, peers, states, botLinked.get(), AstraHiddenChats.changes)
    |> map { presentationData, peers, states, botLinked, _ -> (ItemListControllerState, (ItemListNodeState, Any)) in
        let isRussian = presentationData.strings.baseLanguageCode.astraUsesRussianTexts
        // A hidden or locked chat is not named here either.
        let concealedPeerIds = astraConcealedPeerIds()
        let peers = peers.filter { !concealedPeerIds.contains($0.id) }
        let sorted = peers.sorted { (states[$0.id]?.displayCount ?? 0) > (states[$1.id]?.displayCount ?? 0) }
        var entries: [AstraStreaksListEntry] = []
        // Streaks to save today first, then the burning ones, then the ones that have only started.
        let atRisk = sorted.filter { states[$0.id]?.restorableDay != nil }
        let burning = sorted.filter { states[$0.id]?.restorableDay == nil && (states[$0.id]?.displayCount ?? 0) > 0 }
        let starting = sorted.filter { peer in states[peer.id].map { $0.restorableDay == nil && $0.displayCount == 0 } ?? false }
        let counting = sorted.filter { states[$0.id] == nil }
        var id: Int32 = 0
        func add(_ section: Int32, _ title: String, _ list: [EnginePeer]) {
            guard !list.isEmpty else {
                return
            }
            id += 1
            entries.append(.header(id, section, title))
            for peer in list {
                id += 1
                entries.append(.streak(id, section, peer, states[peer.id].map { astraStreakSummary($0, isRussian: isRussian) } ?? ""))
            }
        }
        add(0, isRussian ? "НУЖНО ВОССТАНОВИТЬ" : "NEEDS A RESTORE", atRisk)
        add(1, isRussian ? "ГОРЯТ" : "BURNING", burning)
        add(2, isRussian ? "НАЧАТЫ" : "JUST STARTED", starting)
        add(5, isRussian ? "СЧИТАЕМ…" : "COUNTING…", counting)
        id += 1
        if sorted.isEmpty {
            entries.append(.footer(id, 3, isRussian ? "Огоньков пока нет. Откройте профиль собеседника → «Огонёк» → «Начать огонёк»." : "No streaks yet. Open someone's profile → Streak → Start a Streak."))
        } else {
            entries.append(.footer(id, 3, isRussian ? "Огонёк растёт, когда вы оба пишете каждый день хотя бы по \(AstraStreak.messagesPerDay) сообщения. Число видно у имени в списке чатов." : "A streak grows when both of you write at least \(AstraStreak.messagesPerDay) messages every day. The number shows beside the name in the chat list."))
        }
        if AstraStreakBot.isAvailable {
            id += 1
            entries.append(.header(id, 4, isRussian ? "НА ВСЕХ УСТРОЙСТВАХ" : "ON ALL DEVICES"))
            id += 1
            if botLinked {
                entries.append(.footer(id, 4, isRussian ? "Огоньки этого аккаунта общие на всех устройствах, где подключён бот огоньков. Новое устройство получает их в течение нескольких минут." : "This account's streaks are shared by every device where the streak bot is connected. A new device gets them within a few minutes."))
            } else {
                entries.append(.syncDevices(id, 4, isRussian ? "Синхронизировать огоньки" : "Sync Streaks"))
                id += 1
                entries.append(.footer(id, 4, isRussian ? "Огоньки хранятся на устройстве. Чтобы они были на всех ваших устройствах, подключите синхронизацию на каждом из них." : "Streaks are kept on the device. To have them on all your devices, turn on sync on each of them."))
            }
        }
        let controllerState = ItemListControllerState(presentationData: ItemListPresentationData(presentationData), title: .text(isRussian ? "Огоньки" : "Streaks"), leftNavigationButton: nil, rightNavigationButton: nil, backNavigationButton: ItemListBackButton(title: presentationData.strings.Common_Back))
        let listState = ItemListNodeState(presentationData: ItemListPresentationData(presentationData), entries: entries, style: .blocks, animateChanges: false)
        return (controllerState, (listState, arguments))
    }

    let controller = ItemListController(context: context, state: signal)
    pushImpl = { [weak controller] c in
        (controller?.navigationController as? NavigationController)?.pushViewController(c)
    }
    return controller
}
