import Foundation
import Postbox
internal import TelegramApi
import SwiftSignalKit

/// Ghost mode decisions that are not a single settings flag.
///
/// The flags themselves are checked where the requests are made:
/// - online status: `ManagedAccountPresence.swift`
/// - typing and other input activities: `ManagedLocalInputActivities.swift`
/// - read receipts: `SynchronizePeerReadState.swift`, `ApplyMaxReadIndexInteractively.swift`, `ReplyThreadHistory.swift`
/// - listened voice messages and opened media: `ManagedSynchronizeConsumeMessageContentsOperations.swift`,
///   `ManagedConsumePersonalMessagesActions.swift`, `ManagedSynchronizeMarkAllUnseenPersonalMessagesOperations.swift`
/// - stories: `ManagedSynchronizeViewStoriesOperations.swift`, `Stories.swift`
///
/// While read receipts are hidden the chat is still marked read locally; the server keeps it unread, and the read
/// state validation keeps the local mark that is ahead of the server's.
///
/// Hiding the online status is done the way AyuGram does it. Not sending `updateStatus(offline: false)` is not
/// enough: the server shows the account online by itself after a message is sent, a chat is read, a reaction is set.
/// So everything that does this marks the account as online here (`markAsOnline`), and the presence manager
/// (`ManagedAccountPresence.swift`) answers each mark: with `account.updateStatus(offline: true)` when the request is
/// one that shows the account online, else by asking the server for the account's own status first. "Offline" sent
/// while the account is offline already can move its "last seen" to now, so it is never sent without a reason, and a
/// message sent via schedule, which exists to leave "last seen" alone, is answered with the question only.
public enum AstraGhostMode {
    /// One-time allowances, per account (a chat or group has the same id in every logged-in account, and one account's
    /// "read after send" must not let another account's hidden read receipt out) and per chat.
    private struct ReadAllowance: Hashable {
        let network: ObjectIdentifier
        let peerId: PeerId
    }
    private static let readAllowances = Atomic<Set<ReadAllowance>>(value: Set())

    /// The network of the account whose activity it was (nil: not known, every account answers).
    private static let onlinePipe = ValuePipe<(networkId: ObjectIdentifier?, activity: RequestActivity)>()

    /// What a request does to the account's online status.
    enum RequestActivity: Equatable {
        /// Nothing: it only reads.
        case none
        /// Not known: the server is asked for the account's status before "offline" is sent.
        case possible
        /// The server shows the account online for it.
        case certain
    }

    /// Requests known to show the account online.
    private static let onlineRequests: Set<String> = [
        "messages.sendMessage", "messages.sendMedia", "messages.sendMultiMedia", "messages.forwardMessages",
        "messages.sendInlineBotResult", "messages.sendReaction", "messages.sendVote", "messages.editMessage",
        "messages.sendEncrypted", "messages.sendEncryptedFile", "messages.sendEncryptedService",
        "messages.readHistory", "messages.readDiscussion", "messages.readMentions", "messages.readReactions",
        "messages.readMessageContents", "messages.readEncryptedHistory", "messages.readSavedHistory",
        "channels.readHistory", "channels.readMessageContents",
        "stories.sendStory", "stories.sendReaction", "stories.readStories", "stories.incrementStoryViews",
        "phone.requestCall", "phone.acceptCall", "phone.joinGroupCall"
    ]

    /// What the request does to the online status (`requestMarksOnline` in three grades). `scheduleDate` is asked only
    /// for a request that can carry one.
    static func requestActivity(_ name: String, scheduleDate: () -> Int32?) -> RequestActivity {
        if !AstraGhostMode.requestMarksOnline(name) {
            return .none
        }
        guard AstraGhostMode.onlineRequests.contains(name.replacingOccurrences(of: "_", with: ".")) else {
            return .possible
        }
        // A scheduled message is sent by the server later, without showing the account online.
        if let scheduleDate = scheduleDate(), scheduleDate != 0 {
            return .possible
        }
        return .certain
    }

    /// Requests that only read: the server does not show the account online for them. Every other request (sending,
    /// reading a chat, reacting, voting, reading mentions or reactions, editing, joining, viewing stories...) is
    /// answered with "offline" while the online status is hidden. A list of the requests that show the account online
    /// always missed some, so it is the other way round: what is not known to be a read counts as activity.
    private static let readOnlyMethodPrefixes: [String] = ["get", "search", "check", "resolve", "export", "fetch", "received"]
    private static let readOnlyNamespaces: [String] = ["help.", "langpack.", "updates.", "upload.", "auth.", "payments.get", "stats."]
    /// Reads that the server still counts as activity.
    private static let activeReads: [String] = ["messages.getMessagesViews", "messages.getBotCallbackAnswer", "stories.incrementStoryViews"]

    /// Whether the server shows the account online once the request named `name` is done.
    static func requestMarksOnline(_ name: String) -> Bool {
        let name = name.replacingOccurrences(of: "_", with: ".")
        if name.contains("updateStatus") {
            return false
        }
        // A call's handshake and media setup send dozens of these within seconds; answering each with two
        // "offline" requests only competes with the call for the connection. Starting or accepting the call
        // still counts as activity.
        if ["phone.sendSignalingData", "phone.saveCallDebug", "phone.saveCallLog", "phone.setCallRating", "phone.receivedCall"].contains(where: { name.hasPrefix($0) }) {
            return false
        }
        for active in AstraGhostMode.activeReads where name.hasPrefix(active) {
            return true
        }
        for namespace in AstraGhostMode.readOnlyNamespaces where name.hasPrefix(namespace) {
            return false
        }
        guard let dot = name.lastIndex(of: ".") else {
            // Service messages (ping, msgs_ack, invokeWithLayer, initConnection...) are not activity.
            return false
        }
        let method = name[name.index(after: dot)...].lowercased()
        for prefix in AstraGhostMode.readOnlyMethodPrefixes where method.hasPrefix(prefix) {
            return false
        }
        return true
    }

    /// The account that uses `networkId` has just done something that shows it online, or may (`activity`): only that
    /// account answers, so activity in one account does not send "offline" for the others (which would end their real
    /// "online" on their other devices).
    static func markAsOnline(networkId: ObjectIdentifier?, activity: RequestActivity) {
        if activity == .none || !AstraGramSettings.current.hideOnlineStatus {
            return
        }
        AstraGhostMode.onlinePipe.putNext((networkId, activity))
    }

    static func markedAsOnline(network: Network) -> Signal<RequestActivity, NoError> {
        let id = ObjectIdentifier(network)
        return AstraGhostMode.onlinePipe.signal()
        |> filter { mark in
            return mark.networkId == nil || mark.networkId == id
        }
        |> map { mark -> RequestActivity in
            return mark.activity
        }
    }

    /// Fires when the server reports the account itself as online, whatever caused it (this device or another).
    static func ownPresenceOnline(postbox: Postbox, network: Network, accountPeerId: PeerId) -> Signal<Void, NoError> {
        return postbox.peerView(id: accountPeerId)
        |> map { view -> Int32 in
            if let presence = view.peerPresences[accountPeerId] as? TelegramUserPresence, case let .present(until) = presence.status {
                return until
            }
            return 0
        }
        |> distinctUntilChanged
        |> filter { [weak network] until -> Bool in
            guard let network = network else {
                return false
            }
            // `Account` stores this value itself at every start; it says nothing about the server, and answering it with
            // "offline" would move "last seen" to now each time the app starts.
            if until == Int32.max - 1 {
                return false
            }
            // "Was online at" is stored the same way, with a time that has passed.
            return until > Int32(network.globalTime) + 2
        }
        |> map { _ -> Void in
            return Void()
        }
    }

    /// Whether Telegram's server must not be asked to transcribe `message`: an incoming voice or round message, which its
    /// sender would then see as played.
    static func hidesTranscription(of message: Message) -> Bool {
        return AstraGramSettings.current.hideMessageContentsRead && message.flags.contains(.Incoming) && message.attributes.contains(where: { $0 is ConsumableContentMessageAttribute })
    }

    /// Whether `peerId` is one of the chats where ghost mode still sends read receipts and typing.
    public static func isException(_ peerId: PeerId) -> Bool {
        return AstraGramSettings.current.ghostExceptions.contains(peerId.toInt64())
    }

    /// Whether a read receipt for `peerId` may be sent now. Consumes a one-time allowance granted by sending a
    /// message ("mark read after send").
    static func mayPushReadState(network: Network, peerId: PeerId) -> Bool {
        if !AstraGramSettings.current.hideReadReceipts || AstraGhostMode.isException(peerId) {
            return true
        }
        var allowed = false
        let key = ReadAllowance(network: ObjectIdentifier(network), peerId: peerId)
        let _ = AstraGhostMode.readAllowances.modify { current in
            var current = current
            if current.remove(key) != nil {
                allowed = true
            }
            return current
        }
        return allowed
    }

    /// The read states fetched from the server (chat list hole fill, account reset) with the local incoming read
    /// mark kept wherever it is ahead of the server's: while read receipts are hidden the server stays behind, and
    /// applying its state would make chats read in ghost mode unread again.
    static func keepingLocalReadMarks(transaction: Transaction, _ readStates: [PeerId: [MessageId.Namespace: PeerReadState]]) -> [PeerId: [MessageId.Namespace: PeerReadState]] {
        if !AstraGramSettings.current.hideReadReceipts {
            return readStates
        }
        var result = readStates
        for (peerId, states) in readStates {
            // In an exception chat the read is sent: the caller keeps the mark and queues its push.
            if AstraGhostMode.isException(peerId) {
                continue
            }
            guard case let .idBased(serverMaxIncomingReadId, maxOutgoingReadId, maxKnownId, serverCount, serverMarkedUnread)? = states[Namespaces.Message.Cloud] else {
                continue
            }
            guard let currentReadState = transaction.getCombinedPeerReadState(peerId) else {
                continue
            }
            for (namespace, currentState) in currentReadState.states where namespace == Namespaces.Message.Cloud {
                if case let .idBased(localMaxIncomingReadId, _, _, localCount, localMarkedUnread) = currentState, localReadMarkIsAheadOfServer(localMaxIncomingReadId: localMaxIncomingReadId, serverMaxIncomingReadId: serverMaxIncomingReadId, serverCount: serverCount, serverMarkedUnread: serverMarkedUnread) {
                    var updatedStates = states
                    // When the messages past the local read mark are not all stored (an account reset or a chat list
                    // hole fill stores only the top message), the local count misses the ones in the hole, and Postbox
                    // will not count them later either, since they sit below the new maxKnownId. The server's count is
                    // used then: it can be too high (it includes messages read in ghost mode), but it never hides new
                    // messages.
                    var keptCount = localCount
                    if maxKnownId > localMaxIncomingReadId {
                        let holes = transaction.getHoles(peerId: peerId, namespace: Namespaces.Message.Cloud)
                        if holes.intersects(integersIn: Int(localMaxIncomingReadId + 1) ... Int(maxKnownId)) {
                            keptCount = max(localCount, serverCount)
                        }
                    }
                    updatedStates[Namespaces.Message.Cloud] = .idBased(maxIncomingReadId: localMaxIncomingReadId, maxOutgoingReadId: maxOutgoingReadId, maxKnownId: maxKnownId, count: keptCount, markedUnread: localMarkedUnread)
                    result[peerId] = updatedStates
                }
            }
        }
        return result
    }

    /// Called when the user sends a message: with "mark read after send" on, the chat's read state is pushed once.
    /// Not for a message sent via schedule while the online status is hidden: reading a chat shows the account online,
    /// which is what sending via schedule avoids.
    static func didSendMessage(account: Account, peerId: PeerId, message: EnqueueMessage?, scheduled: Bool) {
        let settings = AstraGramSettings.current
        guard settings.hideReadReceipts && settings.markReadAfterSend else {
            return
        }
        if scheduled && settings.hideOnlineStatus {
            return
        }
        AstraGhostMode.pushThreadOrChatReadState(account: account, peerId: peerId, threadId: { transaction in
            return message.flatMap { AstraGhostMode.threadId(transaction: transaction, peerId: peerId, message: $0) }
        })
    }

    /// Called when the user reacts to a message or votes in a poll: with "mark read after reaction" on, the chat's
    /// read state is pushed once.
    static func didInteract(account: Account, messageId: MessageId) {
        let settings = AstraGramSettings.current
        guard settings.hideReadReceipts && settings.markReadAfterReaction else {
            return
        }
        AstraGhostMode.pushThreadOrChatReadState(account: account, peerId: messageId.peerId, threadId: { transaction in
            return transaction.getMessage(messageId)?.threadId
        })
    }

    /// The thread an outgoing message goes to, as `enqueueMessages` finds it; nil when it names none.
    private static func threadId(transaction: Transaction, peerId: PeerId, message: EnqueueMessage) -> Int64? {
        switch message {
        case let .message(_, _, _, _, threadId, replyToMessageId, _, _, _, _):
            if let threadId = threadId {
                return threadId
            }
            guard let replyId = replyToMessageId?.messageId, replyId.peerId == peerId else {
                return nil
            }
            if transaction.getMessageHistoryThreadInfo(peerId: peerId, threadId: Int64(replyId.id)) != nil {
                // A topic's messages reply to its first one, which is usually not stored.
                return Int64(replyId.id)
            }
            return transaction.getMessage(replyId)?.threadId
        case let .forward(_, threadId, _, attributes, _):
            if let threadId = threadId {
                return threadId
            }
            for attribute in attributes {
                if let attribute = attribute as? ReplyMessageAttribute, let threadMessageId = attribute.threadMessageId {
                    return Int64(threadMessageId.id)
                }
            }
            return nil
        }
    }

    /// How far the thread is read on this device: a topic's own record, or for a post's comments the mark kept with the
    /// post.
    static func localThreadReadMark(transaction: Transaction, peerId: PeerId, threadId: Int64) -> Int32? {
        if let data = transaction.getMessageHistoryThreadInfo(peerId: peerId, threadId: threadId)?.data.get(MessageHistoryThreadData.self) {
            return data.maxIncomingReadId > 0 ? data.maxIncomingReadId : nil
        }
        guard peerId.namespace == Namespaces.Peer.CloudChannel, let root = transaction.getMessage(MessageId(peerId: peerId, namespace: Namespaces.Message.Cloud, id: Int32(clamping: threadId))) else {
            return nil
        }
        for case let source as SourceReferenceMessageAttribute in root.attributes {
            guard let post = transaction.getMessage(source.messageId) else {
                continue
            }
            for case let thread as ReplyThreadMessageAttribute in post.attributes {
                return thread.maxReadMessageId
            }
        }
        return nil
    }

    /// Sends the read state of the thread the user has just written or reacted in. A topic is read on the server by its
    /// own request, not by the chat's, so in a forum only the topic's is sent (both when the forum is shown as one
    /// chat). Elsewhere the chat's is sent as always, and with it that of a post's comments read on this device.
    private static func pushThreadOrChatReadState(account: Account, peerId: PeerId, threadId resolveThreadId: @escaping (Transaction) -> Int64?) {
        let _ = (account.postbox.transaction { transaction -> Bool in
            guard let peer = transaction.getPeer(peerId), peerId.namespace != Namespaces.Peer.SecretChat else {
                return true
            }
            var threadId = resolveThreadId(transaction)
            if threadId == Message.newTopicThreadId {
                threadId = nil
            }
            if threadId == nil, peer is TelegramChannel, peer.isForum {
                // The General topic.
                threadId = 1
            }
            guard let threadId = threadId else {
                return true
            }
            let pushesChat: Bool
            if !peer.isForumOrMonoForum || peer.displayForumAsTabs {
                pushesChat = true
            } else {
                pushesChat = (transaction.getPeerCachedData(peerId: peerId) as? CachedChannelData)?.viewForumAsMessages.knownValue ?? false
            }
            // Outside of forums every channel message is of thread 1, which is the chat itself.
            if peer.isForumOrMonoForum || threadId != 1, let mark = AstraGhostMode.localThreadReadMark(transaction: transaction, peerId: peerId, threadId: threadId) {
                addPendingThreadRead(transaction: transaction, peerId: peerId, threadId: threadId, maxId: mark)
            }
            return pushesChat
        }).start(next: { pushesChat in
            if pushesChat {
                AstraGhostMode.pushReadStateOnce(account: account, peerId: peerId)
            }
        })
    }

    /// "Read until here" in a topic or a post's comments: reads that thread up to `index`, here and on the server (also
    /// in ghost mode), and leaves the other topics alone.
    static func readThread(transaction: Transaction, stateManager: AccountStateManager, index: MessageIndex, threadId: Int64) {
        let peerId = index.id.peerId
        if var data = transaction.getMessageHistoryThreadInfo(peerId: peerId, threadId: threadId)?.data.get(MessageHistoryThreadData.self), index.id.id > data.maxIncomingReadId {
            if let count = transaction.getThreadMessageCount(peerId: peerId, threadId: threadId, namespace: Namespaces.Message.Cloud, fromIdExclusive: data.maxIncomingReadId, toIndex: index) {
                data.incomingUnreadCount = max(0, data.incomingUnreadCount - Int32(count))
                data.maxIncomingReadId = index.id.id
                data.maxKnownMessageId = max(data.maxKnownMessageId, index.id.id)
                if let entry = StoredMessageHistoryThreadInfo(data) {
                    transaction.setMessageHistoryThreadInfo(peerId: peerId, threadId: threadId, info: entry)
                }
            }
            // As when a topic is read by scrolling: with no topic unread the forum itself is read.
            if data.incomingUnreadCount == 0, let peer = transaction.getPeer(peerId), peer.isForumOrMonoForum {
                let hasUnreadTopics = transaction.getMessageHistoryThreadIndex(peerId: peerId, limit: 100).contains(where: { item in
                    return (transaction.getMessageHistoryThreadInfo(peerId: peerId, threadId: item.threadId)?.data.get(MessageHistoryThreadData.self)?.incomingUnreadCount ?? 0) != 0
                })
                if !hasUnreadTopics {
                    _internal_applyMaxReadIndexInteractively(transaction: transaction, stateManager: stateManager, index: index)
                }
            }
        }
        addPendingThreadRead(transaction: transaction, peerId: peerId, threadId: threadId, maxId: index.id.id)
    }

    static func pushReadStateOnce(account: Account, peerId: PeerId) {
        // A secret chat is included: its push sends readEncryptedHistory once the allowance is granted.
        guard peerId.namespace == Namespaces.Peer.CloudUser || peerId.namespace == Namespaces.Peer.CloudGroup || peerId.namespace == Namespaces.Peer.CloudChannel || peerId.namespace == Namespaces.Peer.SecretChat else {
            return
        }
        guard let stateManager = account.stateManager else {
            return
        }
        let key = ReadAllowance(network: ObjectIdentifier(account.network), peerId: peerId)
        let _ = AstraGhostMode.readAllowances.modify { current in
            var current = current
            current.insert(key)
            return current
        }
        let _ = (synchronizePeerReadState(network: account.network, postbox: account.postbox, stateManager: stateManager, peerId: peerId, push: true, validate: false)
        |> `catch` { _ -> Signal<Never, NoError> in
            return .complete()
        }).start(completed: {
            // The allowance is for this push only: when the push did not happen (no read state to push), it must not
            // let a later read through.
            let _ = AstraGhostMode.readAllowances.modify { current in
                var current = current
                current.remove(key)
                return current
            }
        })
    }

    /// "Read until here" in ghost mode: sends a read receipt up to `index` only. Pushing the local read state instead
    /// would send the local mark, which is usually further (the chat is marked read locally as it is scrolled), and
    /// would show the sender more messages as read than the user chose. The local state is not pushed, so no allowance
    /// is needed; Network.request marks this account (only) as online for the request.
    static func pushReadReceipt(account: Account, index: MessageIndex) {
        let peerId = index.id.peerId
        guard index.id.namespace == Namespaces.Message.Cloud, peerId.namespace == Namespaces.Peer.CloudUser || peerId.namespace == Namespaces.Peer.CloudGroup || peerId.namespace == Namespaces.Peer.CloudChannel else {
            return
        }
        guard let stateManager = account.stateManager else {
            return
        }
        let network = account.network
        let maxId = index.id.id
        let _ = (account.postbox.transaction { transaction -> Api.InputPeer? in
            return transaction.getPeer(peerId).flatMap { apiInputPeer($0) }
        }
        |> mapToSignal { inputPeer -> Signal<Void, NoError> in
            guard let inputPeer = inputPeer else {
                return .complete()
            }
            if case let .inputPeerChannel(data) = inputPeer {
                return network.request(Api.functions.channels.readHistory(channel: .inputChannel(.init(channelId: data.channelId, accessHash: data.accessHash)), maxId: maxId))
                |> `catch` { _ -> Signal<Api.Bool, NoError> in
                    return .complete()
                }
                |> map { _ -> Void in
                    return Void()
                }
            } else {
                return network.request(Api.functions.messages.readHistory(peer: inputPeer, maxId: maxId))
                |> map(Optional.init)
                |> `catch` { _ -> Signal<Api.messages.AffectedMessages?, NoError> in
                    return .single(nil)
                }
                |> mapToSignal { result -> Signal<Void, NoError> in
                    if case let .affectedMessages(data)? = result {
                        stateManager.addUpdateGroups([.updatePts(pts: data.pts, ptsCount: data.ptsCount)])
                    }
                    return .complete()
                }
            }
        }).start()
    }
}
