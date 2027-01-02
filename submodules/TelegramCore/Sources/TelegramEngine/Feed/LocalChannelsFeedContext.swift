import Foundation
import Postbox
import SwiftSignalKit

/// How many channels the local feed follows (the most recently active ones), and how many of each one's latest
/// posts it shows: the first window, each Load older step, and the most it ever asks for.
private let localFeedChannelStep = 40
private let localFeedInitialPostsPerChannel = 10
private let localFeedPostsPerChannelStep = 10
private let localFeedMaxPostsPerChannel = 40
/// The most channels the feed ever follows, however many the chat list has: each one is a live history view.
private let localFeedMaxChannels = 120
/// Channel views are opened (or widened for more posts) at most this many at a time, a batch per interval, so a
/// step never sends a burst of `messages.getHistory` requests (FLOOD_WAIT).
private let localFeedOpenBatch = 20
private let localFeedOpenInterval: Double = 0.75
/// The window the screen gets (the server feed's pages are this size too): the newest posts of the merged list,
/// grown by a page on Load older. The rows beyond it stay merged but unlisted, so the list never holds every
/// channel's every loaded post at once.
private let localFeedWindowPage = 100
/// Channel histories arrive one hole at a time: updates within this interval are merged into one window.
private let localFeedCoalesceInterval: Double = 0.4
/// The local feed's own read mark, apart from the server feed's filters (which are never negative).
let localChannelsFeedFilterId: Int32 = -1

/// The newest unseen channel and the shortest loaded history both bound the chronological page.
/// Keeping this merge independent of Postbox makes page transitions deterministic and testable.
func mergeLocalFeedPage(_ lists: [([FeedPageMessage], Bool)], nextChannel: EngineFeedPosition?) -> (entries: [EngineFeedEntry], loadChannelsFirst: Bool) {
    func position(_ message: FeedPageMessage) -> EngineFeedPosition {
        return EngineFeedPosition(date: message.timestamp, peerId: message.id.peerId, id: message.id.id)
    }
    var frontier: EngineFeedPosition?
    for (posts, isExhausted) in lists where !isExhausted {
        if let oldest = posts.map(position).min(), frontier.flatMap({ oldest <= $0 }) != true {
            frontier = oldest
        }
    }
    // The first unopened channel bounds the next page just like an older history page.
    // Reaching the per-channel limit must not permanently hide quieter channels.
    let loadMoreChannelsFirst = nextChannel.map { next in
        frontier.map { next >= $0 } ?? true
    } ?? false
    if loadMoreChannelsFirst {
        frontier = nextChannel
    }
    var messages = lists.flatMap { $0.0 }
    if let frontier {
        messages = messages.filter { position($0) >= frontier }
    }
    let newestFirst = messages.sorted(by: { position($0) > position($1) })
    let merged = groupFeedMessages(newestFirst).sorted(by: { $0.position > $1.position })
    return (merged, loadMoreChannelsFirst)
}

/// One followed channel's latest posts.
private final class LocalFeedChannel {
    let disposable = MetaDisposable()
    /// Nil until its history view first arrives.
    var posts: [FeedPageMessage]?
    /// The view reaches the channel's first post: nothing older is left to load.
    var isExhausted = false
    /// How many posts its current view asks for; 0 until the view is opened.
    var requestedCount = 0
}

/// The Added feed built on the device, without the server's feed: the latest posts of the subscribed broadcast
/// channels (the chat list's, main and archived), merged by date, newest first. Each channel's history is a plain
/// Postbox view: its holes are filled with `messages.getHistory`, but the channel is never polled (these are the
/// chat list's channels, whose new posts arrive as the chat list's do), so the followed channels (at most
/// `localFeedMaxChannels`) cost the server nothing while the feed is open. Views open in small timed batches. "Older" asks every channel for more of its posts; there is never anything "newer" than
/// the window, which is live.
final class LocalChannelsFeedContextImpl: AddedFeedContextSource {
    private let queue: Queue
    /// The chat lists' flattening and the posts' merge run here, off `queue` (the main queue).
    private let workQueue = Queue()
    /// The storage alone, never the network: reading the feed has nothing to send read marks or views with.
    private let postbox: Postbox
    private let accountPeerId: PeerId
    private let hiddenFolderIds: Signal<Set<Int32>, NoError>

    private var state: AddedFeedContext.State
    private let statePromise = Promise<AddedFeedContext.State>()

    private var postsPerChannel = localFeedInitialPostsPerChannel
    private var windowSize = localFeedWindowPage
    private var channelCount = localFeedChannelStep
    private var availableChannels: [EngineFeedPosition] = []
    private var channelIds: [PeerId] = []
    private var loadMoreChannelsFirst = false
    private var channels: [PeerId: LocalFeedChannel] = [:]
    private var merged: [EngineFeedEntry] = []
    private var mergeGeneration = 0
    private var hasPendingPosts = false
    private var coalesceTimer: SwiftSignalKit.Timer?
    private var hasReadState = false
    private var pendingReadPosition: EngineFeedPosition?
    private var readTimer: SwiftSignalKit.Timer?
    private var openTimer: SwiftSignalKit.Timer?

    private let readStateDisposable = MetaDisposable()
    private let channelsDisposable = MetaDisposable()
    private let readWriteDisposable = MetaDisposable()

    var stateSignal: Signal<AddedFeedContext.State, NoError> {
        return self.statePromise.get()
    }

    /// News loaded before it is shown: the channels are not followed (their views fill holes from the server) until
    /// `releaseRequests()`.
    private var isHeld: Bool
    private var isSubscribed = false
    private let sources = ValuePromise<EngineLocalFeedSources>(.all, ignoreRepeated: true)

    init(queue: Queue, postbox: Postbox, accountPeerId: PeerId, hiddenFolderIds: Signal<Set<Int32>, NoError>, requestsHeld: Bool) {
        self.queue = queue
        self.postbox = postbox
        self.accountPeerId = accountPeerId
        self.hiddenFolderIds = hiddenFolderIds
        self.isHeld = requestsHeld
        self.state = AddedFeedContext.State(entries: [], hasNewer: false, hasOlder: true, readMaxPosition: nil, newestKnownPosition: nil, isLoadingInitial: true, isLoadingNewer: false, isLoadingOlder: false, hasError: false, windowGeneration: 0, windowAnchor: .readMark, windowReadMarkPosition: nil, didLoadSnapshot: false)
        self.pushState()

        // The read mark first: the first window opens at it.
        let readStateKey = PostboxViewKey.cachedItem(feedReadStateEntryId(filterId: localChannelsFeedFilterId))
        self.readStateDisposable.set((postbox.combinedView(keys: [readStateKey])
        |> deliverOn(queue)).start(next: { [weak self] views in
            guard let self else {
                return
            }
            if let readState = (views.views[readStateKey] as? CachedItemView)?.value?.get(FeedReadState.self), let advanced = advancedFeedReadPosition(current: self.state.readMaxPosition, candidate: readState.maxPosition) {
                self.state.readMaxPosition = advanced
            }
            if !self.hasReadState {
                self.hasReadState = true
                self.state.windowReadMarkPosition = self.state.readMaxPosition
                // There is no stored window: the screen shows its skeleton until the first posts.
                self.state.didLoadSnapshot = true
                self.subscribeChannelsIfPossible()
            }
            self.pushState()
        }))
    }

    deinit {
        self.readStateDisposable.dispose()
        self.channelsDisposable.dispose()
        for channel in self.channels.values {
            channel.disposable.dispose()
        }
        self.readWriteDisposable.dispose()
        self.readTimer?.invalidate()
        self.coalesceTimer?.invalidate()
        self.openTimer?.invalidate()
    }

    private func pushState() {
        self.statePromise.set(.single(self.state))
    }

    func releaseRequests() {
        self.isHeld = false
        self.subscribeChannelsIfPossible()
    }

    func setSources(_ sources: EngineLocalFeedSources) {
        self.sources.set(sources)
    }

    private func subscribeChannelsIfPossible() {
        guard !self.isHeld, self.hasReadState, !self.isSubscribed else {
            return
        }
        self.isSubscribed = true
        self.subscribeChannels()
    }

    /// The subscribed broadcast channels, most recently active first, from the main and archived chat lists.
    private func subscribeChannels() {
        let postbox = self.postbox
        let summaryComponents = ChatListEntrySummaryComponents()
        // Filter before limiting the view. Private chats and groups should never push a subscription
        // out of the index. The histories themselves are opened in small batches as the reader scrolls.
        let filter = ChatListFilterPredicate(includePeerIds: [], excludePeerIds: [], pinnedPeerIds: [], messageCounterKind: nil, includeAdditionalPeerGroupIds: [Namespaces.PeerGroup.archive], include: { peer, _, _, _, _ in
            guard let channel = peer as? TelegramChannel, case .broadcast = channel.info else {
                return false
            }
            return channel.participationStatus == .member
        })
        let list = postbox.tailChatListView(groupId: .root, filterPredicate: filter, count: 1000, summaryComponents: summaryComponents, extractCachedData: nil, accountPeerId: self.accountPeerId)
        |> map { view, _ -> [EngineFeedPosition] in
            var positions: [EngineFeedPosition] = []
            for entry in view.entries {
                if case let .MessageEntry(data) = entry, let channel = data.renderedPeer.peer as? TelegramChannel,
                   case .broadcast = channel.info, channel.participationStatus == .member {
                    let index = data.index.messageIndex
                    positions.append(EngineFeedPosition(date: index.timestamp, peerId: channel.id, id: index.id.id))
                }
            }
            return positions.sorted(by: >)
        }
        |> distinctUntilChanged
        let filters = _internal_updatedChatListFilters(postbox: postbox, hiddenIds: self.hiddenFolderIds)
        // The archive and the folders are read anew with every change of the list: a channel archived or moved between
        // folders joins or leaves the feed at once.
        let allowed = combineLatest(list, filters, self.sources.get())
        |> mapToSignal { positions, filters, sources -> Signal<[EngineFeedPosition], NoError> in
            guard sources != .all else {
                return .single(positions)
            }
            return postbox.transaction { transaction -> [EngineFeedPosition] in
                guard let allowed = localFeedAllowedChannels(sources: sources, channels: feedStoredChannels(transaction: transaction), filters: filters) else {
                    return positions
                }
                return positions.filter { allowed.contains($0.peerId) }
            }
        }
        let channels = combineLatest(allowed, localFeedExcludedChats())
        |> deliverOn(self.workQueue)
        |> map { positions, excluded -> [EngineFeedPosition] in
            var seen = Set<PeerId>()
            return positions.filter { !excluded.contains($0.peerId.toInt64()) && seen.insert($0.peerId).inserted }
        }
        |> distinctUntilChanged
        self.channelsDisposable.set((channels
        |> deliverOn(self.queue)).start(next: { [weak self] positions in
            guard let self else { return }
            self.availableChannels = positions
            self.updateChannelSubscriptions(resubscribe: false)
        }))
    }

    /// The channels followed now: the most recently active, never more than `localFeedMaxChannels`.
    private var followedChannelCount: Int {
        return min(self.channelCount, localFeedMaxChannels)
    }

    /// The next channel the feed could follow, if the cap leaves room for it.
    private var nextUnfollowedChannel: EngineFeedPosition? {
        guard self.channelCount < localFeedMaxChannels else {
            return nil
        }
        return self.availableChannels.dropFirst(self.channelCount).first
    }

    private func needsView(_ channel: LocalFeedChannel) -> Bool {
        return channel.requestedCount == 0 || (channel.requestedCount < self.postsPerChannel && !channel.isExhausted)
    }

    /// Some followed channel still waits for its view, or for a wider one.
    private var hasPendingViews: Bool {
        return self.channels.values.contains(where: { self.needsView($0) })
    }

    /// Follows each channel in `channelIds`: a channel that leaves the list is dropped and one that joins it is
    /// added, the others keep their views (a reorder changes nothing). `resubscribe` drops every view (a new first
    /// window). A larger `postsPerChannel` needs no resubscription: `openPendingViews` widens the views that can
    /// still grow, a batch at a time, and each keeps its posts until the wider view answers.
    private func updateChannelSubscriptions(resubscribe: Bool) {
        self.mergeGeneration += 1
        self.channelIds = self.availableChannels.prefix(self.followedChannelCount).map(\.peerId)
        let ids = Set(self.channelIds)
        // Remove a hidden, locked or unfollowed channel before waiting on any new history view.
        if self.merged.contains(where: { !ids.contains($0.peerId) }) {
            self.merged.removeAll { !ids.contains($0.peerId) }
            self.applyWindow()
        }
        for (peerId, channel) in self.channels where !ids.contains(peerId) || resubscribe {
            channel.disposable.dispose()
            self.channels.removeValue(forKey: peerId)
        }
        for peerId in self.channelIds where self.channels[peerId] == nil {
            self.channels[peerId] = LocalFeedChannel()
        }
        self.openPendingViews()
        self.postsUpdated()
    }

    /// Opens the views of the channels that have none yet, or widens those that can show more posts, most recently
    /// active first: a batch now and the rest a batch per `localFeedOpenInterval`.
    private func openPendingViews() {
        guard self.openTimer == nil else {
            return
        }
        var opened = 0
        for peerId in self.channelIds {
            if opened >= localFeedOpenBatch {
                break
            }
            guard let channel = self.channels[peerId], self.needsView(channel) else {
                continue
            }
            self.openView(peerId: peerId, channel: channel)
            opened += 1
        }
        guard opened > 0 else {
            return
        }
        let timer = SwiftSignalKit.Timer(timeout: localFeedOpenInterval, repeat: false, completion: { [weak self] in
            guard let self else {
                return
            }
            self.openTimer = nil
            self.openPendingViews()
        }, queue: self.queue)
        self.openTimer = timer
        timer.start()
    }

    private func openView(peerId: PeerId, channel: LocalFeedChannel) {
        let count = self.postsPerChannel
        channel.requestedCount = count
        // Replaces (and disposes) a narrower view; its posts stay until this one answers.
        channel.disposable.set((self.channelPosts(peerId: peerId, count: count)
        |> deliverOn(self.queue)).start(next: { [weak self, weak channel] posts, isExhausted in
            guard let self, let channel else {
                return
            }
            channel.posts = posts
            channel.isExhausted = isExhausted
            self.postsUpdated()
        }))
    }

    /// A channel's latest `count` posts, newest last, and whether they reach its first post.
    private func channelPosts(peerId: PeerId, count: Int) -> Signal<([FeedPageMessage], Bool), NoError> {
        return self.postbox.aroundMessageHistoryViewForLocation(.peer(peerId: peerId, threadId: nil), anchor: .upperBound, ignoreMessagesInTimestampRange: nil, ignoreMessageIds: Set(), count: count, fixedCombinedReadStates: nil, topTaggedMessageIdNamespaces: [Namespaces.Message.Cloud], tag: nil, appendMessagesFromTheSameGroup: false, namespaces: .not(Namespaces.Message.allNonRegular), orderStatistics: [])
        |> map { view, _, _ -> ([FeedPageMessage], Bool) in
            var result: [FeedPageMessage] = []
            for entry in view.entries {
                let message = entry.message
                guard message.id.namespace == Namespaces.Message.Cloud else {
                    continue
                }
                // Service messages (a pinned post, a changed photo) are no posts; nor is an empty message.
                if message.media.contains(where: { $0 is TelegramMediaAction }) {
                    continue
                }
                if message.text.isEmpty && message.media.isEmpty {
                    continue
                }
                result.append(FeedPageMessage(id: message.id, timestamp: message.timestamp, groupingKey: message.groupingKey))
            }
            return (result, view.earlierId == nil && !view.holeEarlier)
        }
    }

    /// The first window goes out once every channel has answered; while channel histories keep arriving, later
    /// ones are merged a few times a second at most.
    private func postsUpdated() {
        if self.channels.values.contains(where: { $0.posts == nil }) {
            return
        }
        if self.state.isLoadingInitial || self.coalesceTimer == nil {
            self.mergePosts()
            self.coalesceTimer?.invalidate()
            let timer = SwiftSignalKit.Timer(timeout: localFeedCoalesceInterval, repeat: false, completion: { [weak self] in
                guard let self else {
                    return
                }
                self.coalesceTimer = nil
                if self.hasPendingPosts {
                    self.hasPendingPosts = false
                    self.postsUpdated()
                }
            }, queue: self.queue)
            self.coalesceTimer = timer
            timer.start()
        } else {
            self.hasPendingPosts = true
        }
    }

    /// Merges the channels' posts on `workQueue`, down to the frontier: the newest of the oldest posts loaded from
    /// each channel that has older ones left. Below it a busier channel's posts are not loaded yet, so listing
    /// a quieter one's there would put them out of order (and Load older would insert rows above them).
    private func mergePosts() {
        self.mergeGeneration += 1
        let generation = self.mergeGeneration
        // A channel still waiting to be widened bounds the page with the posts it has.
        let lists = self.channels.values.map { ($0.posts ?? [], $0.isExhausted || $0.requestedCount >= localFeedMaxPostsPerChannel) }
        let nextChannel = self.nextUnfollowedChannel
        self.workQueue.async { [weak self] in
            let (merged, loadMoreChannelsFirst) = mergeLocalFeedPage(lists, nextChannel: nextChannel)
            self?.queue.async {
                guard let self, self.mergeGeneration == generation else {
                    return
                }
                self.loadMoreChannelsFirst = loadMoreChannelsFirst
                if loadMoreChannelsFirst && self.channelCount < localFeedMaxChannels && (merged.isEmpty || (self.state.isLoadingOlder && merged.count <= self.state.entries.count)) {
                    self.channelCount = min(localFeedMaxChannels, self.channelCount + localFeedChannelStep)
                    self.updateChannelSubscriptions(resubscribe: false)
                    return
                }
                self.merged = merged
                self.applyWindow()
            }
        }
    }

    private func applyWindow() {
        let entries = Array(self.merged.prefix(self.windowSize))
        let isFirstWindow = self.state.isLoadingInitial
        self.state.entries = entries
        self.state.isLoadingInitial = false
        self.state.isLoadingOlder = false
        self.state.isLoadingNewer = false
        self.state.hasError = false
        self.state.hasNewer = false
        let moreHistory = self.channels.values.contains { !$0.isExhausted && $0.requestedCount < localFeedMaxPostsPerChannel }
        let moreChannels = min(self.availableChannels.count, localFeedMaxChannels) > self.channelCount
        self.state.hasOlder = self.merged.count > entries.count || moreChannels || moreHistory
        self.state.newestKnownPosition = entries.first?.position
        if isFirstWindow {
            self.state.windowGeneration += 1
            self.state.windowAnchor = .readMark
            self.state.windowReadMarkPosition = self.state.readMaxPosition
        }
        self.pushState()
    }

    func loadInitial() {
        self.state.isLoadingInitial = true
        self.state.hasError = false
        self.pushState()
        self.postsPerChannel = localFeedInitialPostsPerChannel
        self.channelCount = localFeedChannelStep
        self.windowSize = localFeedWindowPage
        if self.isSubscribed {
            self.updateChannelSubscriptions(resubscribe: true)
        }
    }

    /// The window is live: a pull only shows its refresh and ends.
    func loadNewer(force: Bool) {
        guard !self.state.isLoadingInitial, !self.state.isLoadingNewer else {
            return
        }
        self.state.isLoadingNewer = true
        self.pushState()
        self.queue.after(0.35, { [weak self] in
            guard let self, self.state.isLoadingNewer else {
                return
            }
            self.state.isLoadingNewer = false
            self.pushState()
        })
    }

    func loadOlder() {
        guard !self.state.isLoadingInitial, !self.state.isLoadingOlder, self.state.hasOlder else {
            return
        }
        self.windowSize += localFeedWindowPage
        self.state.isLoadingOlder = true
        self.pushState()
        if self.merged.count > self.state.entries.count {
            self.applyWindow()
        } else if self.nextUnfollowedChannel != nil && (self.loadMoreChannelsFirst || self.postsPerChannel >= localFeedMaxPostsPerChannel) {
            self.channelCount = min(localFeedMaxChannels, self.channelCount + localFeedChannelStep)
            self.updateChannelSubscriptions(resubscribe: false)
        } else if self.hasPendingViews {
            // The last step's views are still opening in batches: their posts end this load, and a further step
            // would only queue more requests.
            self.openPendingViews()
        } else if self.postsPerChannel < localFeedMaxPostsPerChannel {
            self.postsPerChannel = min(localFeedMaxPostsPerChannel, self.postsPerChannel + localFeedPostsPerChannelStep)
            self.updateChannelSubscriptions(resubscribe: false)
        } else {
            self.applyWindow()
        }
    }

    func jumpToNewest(completion: @escaping (Bool) -> Void) {
        self.state.windowGeneration += 1
        self.state.windowAnchor = .top
        self.state.windowReadMarkPosition = nil
        self.state.hasNewer = false
        self.pushState()
        completion(true)
    }

    func revalidate() {
    }

    func markRead(upTo position: EngineFeedPosition) {
        guard let advanced = advancedFeedReadPosition(current: self.state.readMaxPosition, candidate: position) else {
            return
        }
        self.state.readMaxPosition = advanced
        self.pushState()
        self.pendingReadPosition = advanced
        if self.readTimer == nil {
            let timer = SwiftSignalKit.Timer(timeout: 0.5, repeat: false, completion: { [weak self] in
                guard let self else {
                    return
                }
                self.readTimer = nil
                self.commitRead()
            }, queue: self.queue)
            self.readTimer = timer
            timer.start()
        }
    }

    func markAllRead() {
        if let position = self.state.newestKnownPosition ?? self.state.entries.first?.position {
            self.markRead(upTo: position)
        }
    }

    private func commitRead() {
        guard let position = self.pendingReadPosition else {
            return
        }
        self.pendingReadPosition = nil
        self.readWriteDisposable.set(self.postbox.transaction({ transaction -> Void in
            applyFeedReadState(transaction: transaction, filterId: localChannelsFeedFilterId, maxPosition: position)
        }).start())
    }
}
