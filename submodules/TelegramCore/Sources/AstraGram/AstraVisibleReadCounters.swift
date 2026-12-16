import Postbox
import SwiftSignalKit

public extension TelegramEngine {
    /// Use the same totals for the application icon, Chats and the back button.
    /// For Back the currently open chat is also excluded, exactly once.
    func astraVisibleReadCounters(excluding currentPeerId: EnginePeer.Id? = nil) -> Signal<EngineTotalReadCounters, NoError> {
        return AstraHiddenChats.changes(accountPeerId: self.account.peerId.toInt64())
        |> mapToSignal { [self] hidden -> Signal<EngineTotalReadCounters, NoError> in
            var excluded = Set(hidden.map { PeerId($0) })
            if let currentPeerId {
                excluded.insert(currentPeerId)
            }
            if excluded.isEmpty {
                return self.data.subscribe(TelegramEngine.EngineData.Item.Messages.TotalReadCounters())
            }
            return astraAdjustedReadCounters(postbox: self.account.postbox, excluding: excluded)
            |> distinctUntilChanged
            |> map { EngineTotalReadCounters(state: $0) }
        }
    }
}

/// Read the aggregate and the excluded peers in one snapshot. Separate subscriptions
/// could momentarily expose an incoming message before its peer count caught up.
func astraAdjustedReadCounters(postbox: Postbox, excluding excluded: Set<PeerId>) -> Signal<ChatListTotalUnreadState, NoError> {
    let secretIds = excluded.filter { $0.namespace == Namespaces.Peer.SecretChat }
    let owners: Signal<[PeerId: PeerId], NoError>
    if secretIds.isEmpty {
        owners = .single([:])
    } else {
        owners = postbox.combinedView(keys: secretIds.map { .basicPeer($0) })
        |> map { view -> [PeerId: PeerId] in
            var result: [PeerId: PeerId] = [:]
            for id in secretIds {
                if let owner = (view.views[.basicPeer(id)] as? BasicPeerView)?.peer?.associatedPeerId {
                    result[id] = owner
                }
            }
            return result
        }
        |> distinctUntilChanged
    }

    return owners
    |> mapToSignal { owners -> Signal<ChatListTotalUnreadState, NoError> in
        let countsKey: PostboxViewKey = .unreadCounts(items: [.total(nil)] + excluded.map { .peer(id: $0, handleThreads: true) })
        let settingsKey: PostboxViewKey = .preferences(keys: [PreferencesKeys.globalNotifications])
        var keys: [PostboxViewKey] = [countsKey, settingsKey]
        keys.append(contentsOf: excluded.union(owners.values).map { .basicPeer($0) })
        keys.append(contentsOf: excluded.map { .chatListIndex(id: $0) })

        return postbox.combinedView(keys: keys)
        |> map { view -> ChatListTotalUnreadState in
            guard let counts = view.views[countsKey] as? UnreadMessageCountsView, var total = counts.total()?.1 else {
                return ChatListTotalUnreadState(absoluteCounters: [:], filteredCounters: [:])
            }
            let settings = (view.views[settingsKey] as? PreferencesView)?.values[PreferencesKeys.globalNotifications]?.get(GlobalNotificationSettings.self) ?? .defaultSettings
            let globalSettings = settings.postboxAccessor

            for entry in counts.entries {
                guard case let .peer(id, state) = entry, let state, state.isUnread,
                      let peerView = view.views[.basicPeer(id)] as? BasicPeerView, let peer = peerView.peer,
                      peerView.groupId == .root,
                      (view.views[.chatListIndex(id: id)] as? ChatListIndexView)?.chatListIndex != nil else {
                    continue
                }
                let identityView = (owners[id].flatMap { view.views[.basicPeer($0)] as? BasicPeerView }) ?? peerView
                let tags = postbox.seedConfiguration.peerSummaryCounterTags(peer, identityView.isContact)
                let isMuted = resolvedIsRemovedFromTotalUnreadCount(globalSettings: globalSettings, peer: peer, peerSettings: identityView.notificationSettings)
                // A manual mark with no unread messages adds one to both counters.
                let messages = max(1, state.count)
                for tag in tags {
                    if var raw = total.absoluteCounters[tag] {
                        raw.chatCount = max(0, raw.chatCount - 1)
                        raw.messageCount = max(0, raw.messageCount - messages)
                        total.absoluteCounters[tag] = raw
                    }
                    if !isMuted, var filtered = total.filteredCounters[tag] {
                        filtered.chatCount = max(0, filtered.chatCount - 1)
                        filtered.messageCount = max(0, filtered.messageCount - messages)
                        total.filteredCounters[tag] = filtered
                    }
                }
            }
            return total
        }
    }
}
