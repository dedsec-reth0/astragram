import Foundation
import SwiftSignalKit
import TelegramCore
import TelegramIntents

/// AstraGram: keeps up with the chats hidden or locked with Face ID, for every account, while the app runs:
/// - a basic group that became a supergroup has a new peer id, so the supergroup is hidden or locked as well, and stays
///   an exception of ghost mode;
/// - what was donated to Siri before a chat was hidden or locked is deleted, so the system stops suggesting it.
final class AstraProtectedChatsMaintenance {
    /// The upgrades already applied. Each is applied once: a supergroup shown again afterwards stays shown.
    private static let migratedKey = "astragram.migratedProtectedChats"

    private struct AccountState {
        var accountPeerId: Int64
        var hidden: [Int64]
        var locked: [Int64]
        var ghostExceptions: [Int64]
        /// Upgraded groups among them: the old peer id to the new one.
        var migrated: [Int64: Int64]
    }

    private let disposable = MetaDisposable()
    /// Peers whose donations were deleted since launch; a peer no longer protected may donate again.
    private var clearedPeerIds = Set<Int64>()

    init(accounts: Signal<[Account], NoError>) {
        // The locked chats and the exceptions of ghost mode.
        let chatLists = AstraGramSettings.signal
        |> map { settings -> [[Int64]] in
            return [settings.lockedChats, settings.ghostExceptions]
        }
        |> distinctUntilChanged

        self.disposable.set((accounts
        |> distinctUntilChanged(isEqual: { lhs, rhs in
            return lhs.map { $0.id } == rhs.map { $0.id }
        })
        |> mapToSignal { accounts -> Signal<[AccountState], NoError> in
            return combineLatest(accounts.map { account -> Signal<AccountState, NoError> in
                return combineLatest(AstraHiddenChats.changesByAnyPasscode(accountPeerId: account.peerId.toInt64()), chatLists)
                |> mapToSignal { hidden, chatLists -> Signal<AccountState, NoError> in
                    let locked = chatLists[0]
                    let ghostExceptions = chatLists[1]
                    let groupIds = Set(hidden + locked + ghostExceptions).map { EnginePeer.Id($0) }.filter { $0.namespace == Namespaces.Peer.CloudGroup }
                    let accountPeerId = account.peerId.toInt64()
                    if groupIds.isEmpty {
                        return .single(AccountState(accountPeerId: accountPeerId, hidden: hidden, locked: locked, ghostExceptions: ghostExceptions, migrated: [:]))
                    }
                    return TelegramEngine(account: account).data.subscribe(
                        EngineDataMap(groupIds.map(TelegramEngine.EngineData.Item.Peer.Peer.init(id:)))
                    )
                    |> map { peers -> AccountState in
                        var migrated: [Int64: Int64] = [:]
                        for (id, peer) in peers {
                            if case let .legacyGroup(group) = peer, let reference = group.migrationReference {
                                migrated[id.toInt64()] = reference.peerId.toInt64()
                            }
                        }
                        return AccountState(accountPeerId: accountPeerId, hidden: hidden, locked: locked, ghostExceptions: ghostExceptions, migrated: migrated)
                    }
                }
            })
        }
        |> deliverOnMainQueue).start(next: { [weak self] states in
            guard let self else {
                return
            }
            self.clearDonations(Set(states.flatMap { $0.hidden + $0.locked }))
            for state in states {
                for (oldPeerId, newPeerId) in state.migrated {
                    AstraProtectedChatsMaintenance.migrate(accountPeerId: state.accountPeerId, from: oldPeerId, to: newPeerId, isHidden: state.hidden.contains(oldPeerId), isLocked: state.locked.contains(oldPeerId), isGhostException: state.ghostExceptions.contains(oldPeerId))
                }
            }
        }))
    }

    deinit {
        self.disposable.dispose()
    }

    private func clearDonations(_ peerIds: Set<Int64>) {
        for peerId in peerIds.subtracting(self.clearedPeerIds) {
            deleteSendMessageIntents(peerId: EnginePeer.Id(peerId))
        }
        self.clearedPeerIds = peerIds
    }

    private static func migrate(accountPeerId: Int64, from oldPeerId: Int64, to newPeerId: Int64, isHidden: Bool, isLocked: Bool, isGhostException: Bool) {
        var applied = Set(UserDefaults.standard.stringArray(forKey: AstraProtectedChatsMaintenance.migratedKey) ?? [])
        let previous = applied
        // Hiding and locking are remembered apart: a chat hidden today may be locked later.
        if isHidden && applied.insert("hidden:\(accountPeerId):\(oldPeerId)").inserted {
            AstraHiddenChats.migrate(from: oldPeerId, to: newPeerId, accountPeerId: accountPeerId)
        }
        // The locked chats are one list for all accounts.
        if isLocked && applied.insert("locked:\(oldPeerId)").inserted && !AstraGramSettings.current.lockedChats.contains(newPeerId) {
            AstraGramSettings.update { $0.lockedChats.append(newPeerId) }
        }
        if isGhostException && applied.insert("ghostException:\(oldPeerId)").inserted && !AstraGramSettings.current.ghostExceptions.contains(newPeerId) {
            AstraGramSettings.update { $0.ghostExceptions.append(newPeerId) }
        }
        if applied != previous {
            UserDefaults.standard.set(Array(applied), forKey: AstraProtectedChatsMaintenance.migratedKey)
        }
    }
}
