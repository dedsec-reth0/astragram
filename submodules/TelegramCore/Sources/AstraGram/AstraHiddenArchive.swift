import Foundation
import Postbox
import SwiftSignalKit

public extension TelegramEngine {
    /// Keeps this account's hidden chats out of the postbox's chat list views while the returned disposable lives,
    /// through the postbox's own hidden-chat filter. The Archive row's peers and its preview message then come from
    /// the visible chats only, and the list windows are filled with visible chats. Adds nothing while none is hidden.
    func astraExcludeHiddenChatsFromChatLists() -> Disposable {
        let postbox = self.account.postbox
        let current = MetaDisposable()
        let listDisposable = (AstraHiddenChats.changes(accountPeerId: self.account.peerId.toInt64())
        |> distinctUntilChanged).start(next: { ids in
            current.set(ids.isEmpty ? nil : postbox.addHiddenChatIds(peerIds: ids.map { PeerId($0) }))
        })
        return ActionDisposable {
            listDisposable.dispose()
            current.dispose()
        }
    }

    /// How many of this account's hidden chats are archived and unread, the amount they add to the Archive row's
    /// unread chat count.
    func astraHiddenArchivedUnreadCount() -> Signal<Int, NoError> {
        let postbox = self.account.postbox
        return AstraHiddenChats.changes(accountPeerId: self.account.peerId.toInt64())
        |> mapToSignal { ids -> Signal<Int, NoError> in
            if ids.isEmpty {
                return .single(0)
            }
            let peerIds = ids.map { PeerId($0) }
            let countsKey: PostboxViewKey = .unreadCounts(items: peerIds.map { .peer(id: $0, handleThreads: true) })
            var keys: [PostboxViewKey] = [countsKey]
            keys.append(contentsOf: peerIds.map { .basicPeer($0) })
            keys.append(contentsOf: peerIds.map { .chatListIndex(id: $0) })
            return postbox.combinedView(keys: keys)
            |> map { view -> Int in
                guard let counts = view.views[countsKey] as? UnreadMessageCountsView else {
                    return 0
                }
                var result = 0
                for entry in counts.entries {
                    guard case let .peer(id, state) = entry, let state, state.isUnread,
                          let peerView = view.views[.basicPeer(id)] as? BasicPeerView,
                          peerView.groupId == Namespaces.PeerGroup.archive,
                          (view.views[.chatListIndex(id: id)] as? ChatListIndexView)?.chatListIndex != nil else {
                        continue
                    }
                    result += 1
                }
                return result
            }
        }
        |> distinctUntilChanged
    }
}
