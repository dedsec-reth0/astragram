import Foundation
import Postbox
import SwiftSignalKit
internal import TelegramApi

/// View-once and self-destructing media whose file is gone for good: the server's copy of the message has none any more
/// (it was opened), and neither does this device. Its download would spin forever, so the chat says that the file was
/// not kept.
///
/// Only the server's own answer marks a message: no answer, or a copy that still has its media, leaves it alone.
public enum AstraLostMedia {
    /// How long the server's "still there" stands before it is asked again.
    private static let presentInterval: Double = 10.0 * 60.0
    private static let maxStored = 1000

    private struct State {
        var lost: [Int64: [String]] = [:]
        var present: [String: Double] = [:]
    }

    private static let state = Atomic<State>(value: State())

    private static func storageKey(_ accountPeerId: PeerId) -> String {
        return "astragram.lostMedia.\(accountPeerId.toInt64())"
    }

    private static func key(_ id: MessageId) -> String {
        return "\(id.peerId.toInt64())_\(id.id)"
    }

    private static func lostKeys(_ state: inout State, accountPeerId: PeerId) -> [String] {
        if let keys = state.lost[accountPeerId.toInt64()] {
            return keys
        }
        let keys = UserDefaults.standard.stringArray(forKey: AstraLostMedia.storageKey(accountPeerId)) ?? []
        state.lost[accountPeerId.toInt64()] = keys
        return keys
    }

    /// Received media that the server gives out until it is opened; there is such media in private chats only.
    public static func isCandidate(_ message: Message) -> Bool {
        return message.id.namespace == Namespaces.Message.Cloud
            && message.id.peerId.namespace == Namespaces.Peer.CloudUser
            && message.flags.contains(.Incoming)
            && message.containsSecretMedia
    }

    /// Whether the server has said that `id` has no media any more.
    public static func isLost(_ id: MessageId, accountPeerId: PeerId) -> Bool {
        return AstraLostMedia.state.with { $0.lost[accountPeerId.toInt64()] }.map { $0.contains(AstraLostMedia.key(id)) } ?? AstraLostMedia.loadedIsLost(id, accountPeerId: accountPeerId)
    }

    private static func loadedIsLost(_ id: MessageId, accountPeerId: PeerId) -> Bool {
        var result = false
        let _ = AstraLostMedia.state.modify { state in
            var state = state
            result = AstraLostMedia.lostKeys(&state, accountPeerId: accountPeerId).contains(AstraLostMedia.key(id))
            return state
        }
        return result
    }

    /// The answer of the server's copy of the message: true without its media, false with it, nil when there is none.
    static func isLost(answer: Api.messages.Messages, id: MessageId, accountPeerId: PeerId) -> Bool? {
        let messages: [Api.Message]
        switch answer {
        case let .messages(data):
            messages = data.messages
        case let .messagesSlice(data):
            messages = data.messages
        case let .channelMessages(data):
            messages = data.messages
        case .messagesNotModified:
            messages = []
        }
        for apiMessage in messages {
            guard let message = StoreMessage(apiMessage: apiMessage, accountPeerId: accountPeerId, peerIsForum: false), case let .Id(messageId) = message.id, messageId == id else {
                continue
            }
            return message.media.contains(where: { $0 is TelegramMediaExpiredContent })
        }
        return nil
    }

    /// Whether the file of `message` is gone for good. A copy AstraGram kept apart from the cache goes back into it first.
    static func check(_ message: Message, network: Network, mediaBox: MediaBox, accountPeerId: PeerId) -> Signal<Bool, NoError> {
        let id = message.id
        return Signal<Bool, NoError> { subscriber in
            subscriber.putNext(!AstraDeletedMediaRescue.availableMedia(mediaBox: mediaBox, peerId: id.peerId, media: message.media).isEmpty)
            subscriber.putCompletion()
            return EmptyDisposable
        }
        |> runOn(Queue.concurrentDefaultQueue())
        |> mapToSignal { isAvailable -> Signal<Bool, NoError> in
            if isAvailable {
                return .single(false)
            }
            if AstraLostMedia.isLost(id, accountPeerId: accountPeerId) {
                return .single(true)
            }
            let presentKey = "\(accountPeerId.toInt64())_\(AstraLostMedia.key(id))"
            if let date = AstraLostMedia.state.with({ $0.present[presentKey] }), abs(CFAbsoluteTimeGetCurrent() - date) < AstraLostMedia.presentInterval {
                return .single(false)
            }
            return network.request(Api.functions.messages.getMessages(id: [.inputMessageID(.init(id: id.id))]))
            |> map(Optional.init)
            |> `catch` { _ -> Signal<Api.messages.Messages?, NoError> in
                return .single(nil)
            }
            |> map { answer -> Bool in
                guard let answer, let isLost = AstraLostMedia.isLost(answer: answer, id: id, accountPeerId: accountPeerId) else {
                    return false
                }
                AstraLostMedia.note(id, isLost: isLost, presentKey: presentKey, accountPeerId: accountPeerId)
                return isLost
            }
        }
    }

    private static func note(_ id: MessageId, isLost: Bool, presentKey: String, accountPeerId: PeerId) {
        let _ = AstraLostMedia.state.modify { state in
            var state = state
            if isLost {
                var keys = AstraLostMedia.lostKeys(&state, accountPeerId: accountPeerId)
                let key = AstraLostMedia.key(id)
                if !keys.contains(key) {
                    keys.append(key)
                    keys = Array(keys.suffix(AstraLostMedia.maxStored))
                    state.lost[accountPeerId.toInt64()] = keys
                    UserDefaults.standard.set(keys, forKey: AstraLostMedia.storageKey(accountPeerId))
                }
                state.present.removeValue(forKey: presentKey)
            } else {
                state.present[presentKey] = CFAbsoluteTimeGetCurrent()
            }
            return state
        }
    }
}

/// One chat row's question about its message, asked once while the row shows it. Main queue only.
public final class AstraLostMediaCheck {
    private var messageId: MessageId?
    private let disposable = MetaDisposable()

    public init() {
    }

    deinit {
        self.disposable.dispose()
    }

    /// Whether the row's file is gone for good. `isLocal`: the file is on this device, whatever the server says.
    /// `updated` is called when the server's answer makes it lost.
    public func isLost(message: Message, account: Account, isLocal: Bool, updated: @escaping () -> Void) -> Bool {
        guard !isLocal, AstraLostMedia.isCandidate(message) else {
            self.messageId = nil
            self.disposable.set(nil)
            return false
        }
        if self.messageId != message.id {
            self.messageId = message.id
            self.disposable.set((AstraLostMedia.check(message, network: account.network, mediaBox: account.postbox.mediaBox, accountPeerId: account.peerId)
            |> deliverOnMainQueue).startStrict(next: { isLost in
                if isLost {
                    updated()
                }
            }))
        }
        return AstraLostMedia.isLost(message.id, accountPeerId: account.peerId)
    }
}
