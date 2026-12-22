import Foundation
internal import TelegramApi
import Postbox
import SwiftSignalKit
import MtProtoKit

private typealias SignalKitTimer = SwiftSignalKit.Timer


private final class AccountPresenceManagerImpl {
    private let queue: Queue
    private let network: Network
    let isPerformingUpdate = ValuePromise<Bool>(false, ignoreRepeated: true)
    
    private var shouldKeepOnlinePresenceDisposable: Disposable?
    private let currentRequestDisposable = MetaDisposable()
    private var onlineTimer: SignalKitTimer?
    
    private var wasOnline: Bool = false

    // AstraGram ghost mode: see `astraMarkAsOnline`.
    private var astraMarkDisposable: Disposable?
    private var astraOwnPresenceDisposable: Disposable?
    private var astraSettingsDisposable: Disposable?
    private var astraOfflineTimer: SignalKitTimer?
    // A safety net: while the online status is hidden and the app is in use, the server is asked every 30 seconds
    // whether it shows the account online, so an activity the app does not answer cannot show it for longer.
    private var astraKeepOfflineTimer: SignalKitTimer?
    private var astraInUseDisposable: Disposable?
    private let astraStatusDisposable = MetaDisposable()
    private var astraLastImmediateOffline: Double = 0.0
    private var astraLastOwnPresenceMark: Double = 0.0

    init(queue: Queue, shouldKeepOnlinePresence: Signal<Bool, NoError>, astraOwnPresenceOnline: Signal<Void, NoError>, network: Network) {
        self.queue = queue
        self.network = network
        
        // AstraGram ghost mode: with "hide online status" on, the account is always reported offline (turning it on
        // while online sends `updateStatus(offline: true)` at once).
        let effectiveShouldKeepOnlinePresence = combineLatest(
            shouldKeepOnlinePresence,
            AstraGramSettings.signal
            |> map { settings -> Bool in
                return settings.hideOnlineStatus
            }
            |> distinctUntilChanged
        )
        |> map { shouldKeepOnline, hideOnline -> Bool in
            return shouldKeepOnline && !hideOnline
        }
        self.shouldKeepOnlinePresenceDisposable = (effectiveShouldKeepOnlinePresence
        |> distinctUntilChanged
        |> deliverOn(self.queue)).start(next: { [weak self] value in
            guard let `self` = self else {
                return
            }
            if self.wasOnline != value {
                self.wasOnline = value
                self.updatePresence(value)
            }
        })

        self.astraMarkDisposable = (AstraGhostMode.markedAsOnline(network: network)
        |> deliverOn(self.queue)).start(next: { [weak self] activity in
            self?.astraMarkAsOnline(isCertain: activity == .certain)
        })
        self.astraOwnPresenceDisposable = (astraOwnPresenceOnline
        |> deliverOn(self.queue)).start(next: { [weak self] _ in
            guard let self else {
                return
            }
            // Never more often: an answer to the server's report must not be able to turn into a loop.
            let now = CFAbsoluteTimeGetCurrent()
            if now - self.astraLastOwnPresenceMark < 10.0 {
                return
            }
            self.astraLastOwnPresenceMark = now
            self.astraMarkAsOnline(isCertain: true)
        })
        self.astraInUseDisposable = (combineLatest(
            shouldKeepOnlinePresence,
            AstraGramSettings.signal
            |> map { settings -> Bool in
                return settings.hideOnlineStatus
            }
        )
        |> map { inUse, hideOnline -> Bool in
            return inUse && hideOnline
        }
        |> distinctUntilChanged
        |> deliverOn(self.queue)).start(next: { [weak self] keepOffline in
            guard let self else {
                return
            }
            self.astraKeepOfflineTimer?.invalidate()
            self.astraKeepOfflineTimer = nil
            if keepOffline {
                let timer = SignalKitTimer(timeout: 30.0, repeat: true, completion: { [weak self] in
                    self?.astraSendOfflineIfOnline()
                }, queue: self.queue)
                self.astraKeepOfflineTimer = timer
                timer.start()
            }
        })
        // At launch with the online status hidden, and whenever hiding it is turned on.
        self.astraSettingsDisposable = (AstraGramSettings.signal
        |> map { settings -> Bool in
            return settings.hideOnlineStatus
        }
        |> distinctUntilChanged
        |> deliverOn(self.queue)).start(next: { [weak self] hideOnline in
            if hideOnline {
                self?.astraMarkAsOnline(isCertain: false)
            }
        })
    }

    /// AstraGram ghost mode: the server has just shown the account online (a message was sent, a chat was read, another
    /// device came online: `isCertain`), so it is told the account is offline at once; or it may have, and then nothing
    /// is said yet. Either way the server is asked 3 seconds after the last such event, when everything the event caused
    /// has reached it, and told "offline" only if it does show the account online. A request marks twice, as it goes
    /// out and when it is done.
    ///
    /// "Offline" is not harmless: it can set "last seen" to now for an account that was offline already (the user saw
    /// "last seen just now" after a message sent via schedule, 2026-12-22), so it is not sent without a reason.
    private func astraMarkAsOnline(isCertain: Bool) {
        guard AstraGramSettings.current.hideOnlineStatus else {
            return
        }
        let now = CFAbsoluteTimeGetCurrent()
        if isCertain && now - self.astraLastImmediateOffline >= 0.25 {
            self.astraLastImmediateOffline = now
            self.astraSendOffline()
        }
        self.astraOfflineTimer?.invalidate()
        let timer = SignalKitTimer(timeout: 3.0, repeat: false, completion: { [weak self] in
            guard let self else {
                return
            }
            self.astraOfflineTimer = nil
            self.astraSendOfflineIfOnline()
        }, queue: self.queue)
        self.astraOfflineTimer = timer
        timer.start()
    }

    /// Asks the server for the account's own status and sends "offline" only if it is shown online.
    private func astraSendOfflineIfOnline() {
        guard AstraGramSettings.current.hideOnlineStatus else {
            return
        }
        let network = self.network
        self.astraStatusDisposable.set((network.request(Api.functions.users.getUsers(id: [.inputUserSelf]))
        |> map(Optional.init)
        |> `catch` { _ -> Signal<[Api.User]?, NoError> in
            return .single(nil)
        }
        |> deliverOn(self.queue)).start(next: { [weak self] users in
            guard let self, let apiUser = users?.first, let presence = TelegramUserPresence(apiUser: apiUser), case let .present(until) = presence.status else {
                return
            }
            // "Was online at" is stored the same way, with a time that has passed.
            let now = Int32(network.globalTime)
            Logger.shared.log("AstraGhostMode", "own status from the server: \(until > now ? "online" : "offline"), \(until - now)s")
            if until > now {
                self.astraSendOffline()
            }
        }))
    }

    private func astraSendOffline() {
        guard AstraGramSettings.current.hideOnlineStatus else {
            return
        }
        // Not cancelled by the next one: each "offline" is answering its own event and must reach the server.
        let _ = (self.network.request(Api.functions.account.updateStatus(offline: .boolTrue))
        |> `catch` { _ -> Signal<Api.Bool, NoError> in
            return .single(.boolFalse)
        }).start()
    }
    
    deinit {
        assert(self.queue.isCurrent())
        self.shouldKeepOnlinePresenceDisposable?.dispose()
        self.currentRequestDisposable.dispose()
        self.onlineTimer?.invalidate()
        self.astraMarkDisposable?.dispose()
        self.astraOwnPresenceDisposable?.dispose()
        self.astraSettingsDisposable?.dispose()
        self.astraOfflineTimer?.invalidate()
        self.astraKeepOfflineTimer?.invalidate()
        self.astraInUseDisposable?.dispose()
        self.astraStatusDisposable.dispose()
    }
    
    private func updatePresence(_ isOnline: Bool) {
        let request: Signal<Api.Bool, MTRpcError>
        if isOnline {
            let timer = SignalKitTimer(timeout: 30.0, repeat: false, completion: { [weak self] in
                guard let strongSelf = self else {
                    return
                }
                strongSelf.updatePresence(true)
            }, queue: self.queue)
            self.onlineTimer = timer
            timer.start()
            request = self.network.request(Api.functions.account.updateStatus(offline: .boolFalse))
        } else {
            self.onlineTimer?.invalidate()
            self.onlineTimer = nil
            request = self.network.request(Api.functions.account.updateStatus(offline: .boolTrue))
        }
        self.isPerformingUpdate.set(true)
        self.currentRequestDisposable.set((request
        |> `catch` { _ -> Signal<Api.Bool, NoError> in
            return .single(.boolFalse)
        }
        |> deliverOn(self.queue)).start(completed: { [weak self] in
            guard let strongSelf = self else {
                return
            }
            strongSelf.isPerformingUpdate.set(false)
        }))
    }
}

final class AccountPresenceManager {
    private let queue = Queue()
    private let impl: QueueLocalObject<AccountPresenceManagerImpl>
    
    init(shouldKeepOnlinePresence: Signal<Bool, NoError>, astraOwnPresenceOnline: Signal<Void, NoError>, network: Network) {
        let queue = self.queue
        self.impl = QueueLocalObject(queue: self.queue, generate: {
            return AccountPresenceManagerImpl(queue: queue, shouldKeepOnlinePresence: shouldKeepOnlinePresence, astraOwnPresenceOnline: astraOwnPresenceOnline, network: network)
        })
    }
    
    func isPerformingUpdate() -> Signal<Bool, NoError> {
        return Signal { subscriber in
            let disposable = MetaDisposable()
            self.impl.with { impl in
                disposable.set(impl.isPerformingUpdate.get().start(next: { value in
                    subscriber.putNext(value)
                }))
            }
            return disposable
        }
    }
}
