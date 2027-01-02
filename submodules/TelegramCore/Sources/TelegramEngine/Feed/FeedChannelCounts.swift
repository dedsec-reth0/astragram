import Foundation
import Postbox
import SwiftSignalKit

/// The broadcast channels News's Added sources would take, counted from the chats **stored on this device**: no API
/// counts them (the server's notes point at `messages.getDialogs(folder_id: 1)` and the folders' own chat lists). A
/// chat the device has not loaded is not counted.
public struct EngineFeedChannelCounts: Equatable {
    public struct Folder: Equatable {
        public let id: Int32
        public let title: ChatFolderTitle
        public let channelCount: Int
        /// The folder shows unread chats only ("Exclude Read"): what it holds changes with every read.
        public let showsUnreadOnly: Bool

        public init(id: Int32, title: ChatFolderTitle, channelCount: Int, showsUnreadOnly: Bool) {
            self.id = id
            self.title = title
            self.channelCount = channelCount
            self.showsUnreadOnly = showsUnreadOnly
        }
    }

    /// Archived broadcast channels, those added to News aside (`in_news`: in Added whatever its sources say).
    public let archivedChannelCount: Int
    /// Every chat folder (ids 2…255), in the folders' order, with the broadcast channels it holds.
    public let folders: [Folder]

    public init(archivedChannelCount: Int, folders: [Folder]) {
        self.archivedChannelCount = archivedChannelCount
        self.folders = folders
    }
}

/// A broadcast channel in the device's chat list, as a folder's rules see it.
struct FeedStoredChannel: Equatable {
    let peerId: PeerId
    let isArchived: Bool
    /// Muted as a folder's "exclude muted" reads it: out of the unread count.
    let isMuted: Bool
    let isInNews: Bool
}

/// Whether a folder's chat list shows `channel`, by the rules a folder applies to a broadcast channel
/// (`chatListFilterPredicate` in ChatListUI, `ChatListFilterPredicate.includes`, and the folder's view, which reads the
/// archive only when the folder takes it): a pinned chat always; an excluded one never; an archived one only while the
/// folder takes the archive; an included one then; otherwise not while muted under "exclude muted", and only with the
/// channels category. "Exclude read" and a muted chat's unread mention, which change with every read, are left out.
func feedFolderIncludesChannel(_ data: ChatListFilterData, channel: FeedStoredChannel) -> Bool {
    if data.includePeers.pinnedPeers.contains(channel.peerId) {
        return true
    }
    if data.excludePeers.contains(channel.peerId) {
        return false
    }
    if channel.isArchived && data.excludeArchived {
        return false
    }
    if data.includePeers.peers.contains(channel.peerId) {
        return true
    }
    if data.excludeMuted && channel.isMuted {
        return false
    }
    return data.categories.contains(.channels)
}

/// The counts from the device's broadcast channels and the chat folders.
func feedChannelCounts(channels: [FeedStoredChannel], filters: [ChatListFilter]) -> EngineFeedChannelCounts {
    let archivedChannelCount = channels.filter { $0.isArchived && !$0.isInNews }.count
    var folders: [EngineFeedChannelCounts.Folder] = []
    for filter in filters {
        guard case let .filter(id, title, _, data) = filter else {
            continue
        }
        folders.append(EngineFeedChannelCounts.Folder(id: id, title: title, channelCount: channels.filter { feedFolderIncludesChannel(data, channel: $0) }.count, showsUnreadOnly: data.excludeRead))
    }
    return EngineFeedChannelCounts(archivedChannelCount: archivedChannelCount, folders: folders)
}

/// The broadcast channels of the main chat list and the archive, as stored. AstraGram: `isInNews` is never set: the
/// server's News does not decide what our feed shows.
func feedStoredChannels(transaction: Transaction) -> [FeedStoredChannel] {
    let globalSettings = transaction.getGlobalNotificationSettings()
    var result: [FeedStoredChannel] = []
    for groupId in [PeerGroupId.root, Namespaces.PeerGroup.archive] {
        let peers = transaction.getChatListPeers(groupId: groupId, filterPredicate: nil, additionalFilter: { peer in
            if let channel = peer as? TelegramChannel, case .broadcast = channel.info {
                return true
            }
            return false
        })
        for peer in peers {
            guard let channel = peer as? TelegramChannel, channel.participationStatus == .member else {
                continue
            }
            let isMuted = resolvedIsRemovedFromTotalUnreadCount(globalSettings: globalSettings, peer: peer, peerSettings: transaction.getPeerNotificationSettings(id: peer.id))
            result.append(FeedStoredChannel(peerId: peer.id, isArchived: groupId == Namespaces.PeerGroup.archive, isMuted: isMuted, isInNews: false))
        }
    }
    return result
}

/// AstraGram: the chats the feed never shows, whatever its sources: those under a passcode and the hidden ones.
func localFeedExcludedChats() -> Signal<Set<Int64>, NoError> {
    return combineLatest(AstraGramSettings.signal, AstraHiddenChats.changes)
    |> map { settings, hidden -> Set<Int64> in
        return Set(settings.lockedChats).union(hidden)
    }
    |> distinctUntilChanged
}

/// Counted again whenever the folders change; the chat list is read with them (one scan of the main list and one of the
/// archive), not followed. AstraGram: a locked or hidden channel is not counted, so the count does not give it away.
func _internal_feedChannelCounts(account: Account) -> Signal<EngineFeedChannelCounts, NoError> {
    let postbox = account.postbox
    return combineLatest(_internal_updatedChatListFilters(postbox: postbox, hiddenIds: account.viewTracker.hiddenChatListFilterIds), localFeedExcludedChats())
    |> mapToSignal { filters, excluded -> Signal<EngineFeedChannelCounts, NoError> in
        return postbox.transaction { transaction -> EngineFeedChannelCounts in
            return feedChannelCounts(channels: feedStoredChannels(transaction: transaction).filter { !excluded.contains($0.peerId.toInt64()) }, filters: filters)
        }
    }
}

/// AstraGram: which of the subscribed channels the local feed takes (News Settings).
public struct EngineLocalFeedSources: Equatable {
    /// Leaves the archived channels out.
    public var excludeArchive: Bool
    /// The chat folders whose channels are shown; empty: every channel.
    public var folderIds: [Int32]

    public init(excludeArchive: Bool, folderIds: [Int32]) {
        self.excludeArchive = excludeArchive
        self.folderIds = folderIds
    }

    public static let all = EngineLocalFeedSources(excludeArchive: false, folderIds: [])
}

/// The channels `sources` takes, or nil for all of them. A chosen folder that no longer exists is ignored; with none of
/// the chosen ones left, every channel is shown again.
func localFeedAllowedChannels(sources: EngineLocalFeedSources, channels: [FeedStoredChannel], filters: [ChatListFilter]) -> Set<PeerId>? {
    let folders = filters.compactMap { filter -> ChatListFilterData? in
        guard case let .filter(id, _, _, data) = filter, sources.folderIds.contains(id) else {
            return nil
        }
        return data
    }
    if !sources.excludeArchive && folders.isEmpty {
        return nil
    }
    return Set(channels.filter { channel in
        if sources.excludeArchive && channel.isArchived {
            return false
        }
        return folders.isEmpty || folders.contains(where: { feedFolderIncludesChannel($0, channel: channel) })
    }.map(\.peerId))
}
