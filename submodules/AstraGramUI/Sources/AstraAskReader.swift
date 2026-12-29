import Foundation
import UIKit
import SwiftSignalKit
import TelegramCore
import AccountContext
import ChatInputDictation
import ChatMessageLocalTranscription

/// Reads what is said in voice messages and written on photos, on this device, so that `AstraAskSearch` can answer by it.
/// It works while its screen is open, one message at a time, and goes on next time where it stopped. Main queue only.
final class AstraAskReader {
    struct Progress: Equatable {
        var done: Int
        /// 0 while the messages are being counted.
        var total: Int
        var isRunning: Bool
    }

    private static let messagesOfOneChat = 300
    private static let messagesOfEach = 40
    private static let maxChats = 20

    private let context: AccountContext
    private let peerId: EnginePeer.Id?
    private let store: AstraMessageStore
    let progress = ValuePromise<Progress?>(nil, ignoreRepeated: true)
    private var current: Progress? {
        didSet {
            self.progress.set(self.current)
        }
    }
    private var queue: [EngineMessage] = []
    /// Changes with every start and stop: what an earlier run still waits for is dropped.
    private var run = 0
    private let disposable = MetaDisposable()

    init(context: AccountContext, peerId: EnginePeer.Id?) {
        self.context = context
        self.peerId = peerId
        self.store = AstraMessageStore.forAccount(context.account)
    }

    deinit {
        self.disposable.dispose()
    }

    func toggle() {
        if self.current?.isRunning == true {
            self.stop()
        } else {
            self.start()
        }
    }

    func stop() {
        self.run += 1
        self.disposable.set(nil)
        self.queue = []
        self.current?.isRunning = false
        // Stopped before anything was counted: as if not started.
        if self.current?.total == 0 {
            self.current = nil
        }
    }

    /// After the texts were forgotten.
    func reset() {
        self.stop()
        self.current = nil
    }

    private func start() {
        self.run += 1
        let run = self.run
        self.current = Progress(done: 0, total: 0, isRunning: true)

        let context = self.context
        let isOneChat = self.peerId != nil
        let peers: Signal<[EnginePeer.Id], NoError>
        if let peerId = self.peerId {
            peers = .single([peerId])
        } else {
            peers = AstraAskSearch.peersToRead(account: context.account, excluded: astraConcealedPeerIds(), limit: AstraAskReader.maxChats)
        }
        let limit = isOneChat ? AstraAskReader.messagesOfOneChat : AstraAskReader.messagesOfEach
        let messages = peers
        |> mapToSignal { peerIds -> Signal<[EngineMessage], NoError> in
            // One request after another: Telegram answers a burst with a wait.
            var result: Signal<[EngineMessage], NoError> = .single([])
            for peerId in peerIds {
                for tag in [EngineMessage.Tags.voiceOrInstantVideo, EngineMessage.Tags.photo] {
                    result = result
                    |> mapToSignal { found in
                        return astraAskMessages(context: context, peerId: peerId, tag: tag, limit: limit)
                        |> map { found + $0 }
                    }
                }
            }
            return result
        }
        self.disposable.set((combineLatest(queue: .mainQueue(), messages, self.store.askReadIds())
        |> take(1)).start(next: { [weak self] messages, readIds in
            guard let self, self.run == run else {
                return
            }
            // The latest first: they are asked about the most.
            self.queue = messages.filter { !readIds.contains($0.id) && !$0._asMessage().containsSecretMedia }.sorted(by: { $0.timestamp > $1.timestamp })
            self.current = Progress(done: 0, total: self.queue.count, isRunning: !self.queue.isEmpty)
            self.next(run: run)
        }))
    }

    private func next(run: Int) {
        guard self.run == run else {
            return
        }
        guard !self.queue.isEmpty else {
            self.current?.isRunning = false
            return
        }
        let message = self.queue.removeFirst()
        // A download that hangs (no network, a model on its way) is left for the next time.
        let wait = message.media.contains(where: { $0 is TelegramMediaImage }) ? 30.0 : 120.0
        self.disposable.set((self.read(message)
        |> take(1)
        |> timeout(wait, queue: .mainQueue(), alternate: .single(nil))
        |> deliverOnMainQueue).start(next: { [weak self] text in
            guard let self, self.run == run else {
                return
            }
            if let text {
                self.store.saveAskText(text)
            }
            self.current?.done += 1
            // Never deeper into the stack, and a breath for the screen.
            Queue.mainQueue().after(0.01, { [weak self] in
                self?.next(run: run)
            })
        }))
    }

    /// nil: it could not be read now and is tried again next time.
    private func read(_ message: EngineMessage) -> Signal<AstraReadText?, NoError> {
        if let image = message.media.first(where: { $0 is TelegramMediaImage }) as? TelegramMediaImage {
            return self.readPhoto(message, image: image)
        }
        return self.readVoice(message)
    }

    private func readPhoto(_ message: EngineMessage, image: TelegramMediaImage) -> Signal<AstraReadText?, NoError> {
        guard let representation = largestImageRepresentation(image.representations) else {
            return .single(nil)
        }
        let raw = message._asMessage()
        return astraDownloadResource(context: self.context, message: raw, media: image, resource: representation.resource)
        |> mapToSignal { path -> Signal<AstraReadText?, NoError> in
            guard let path, let data = try? Data(contentsOf: URL(fileURLWithPath: path)) else {
                return .single(nil)
            }
            return Signal { subscriber in
                AstraOCR.recognize(imageData: data, completion: { result in
                    if case let .success(text) = result {
                        subscriber.putNext(AstraReadText(message: raw, source: .photo, text: text))
                    } else {
                        subscriber.putNext(nil)
                    }
                    subscriber.putCompletion()
                })
                return EmptyDisposable
            }
        }
    }

    private static func transcription(_ message: EngineMessage) -> String? {
        for attribute in message.attributes {
            if let attribute = attribute as? AudioTranscriptionMessageAttribute, !attribute.isPending, attribute.error == nil, !attribute.text.isEmpty {
                return attribute.text
            }
        }
        return nil
    }

    private func readVoice(_ message: EngineMessage) -> Signal<AstraReadText?, NoError> {
        let context = self.context
        // The transcription is kept on the message, which has to be on the device for that.
        return astraAskStored(context: context, id: message.id)
        |> deliverOnMainQueue
        |> mapToSignal { stored -> Signal<AstraReadText?, NoError> in
            guard let stored else {
                return .single(nil)
            }
            if let text = AstraAskReader.transcription(stored) {
                return .single(AstraReadText(message: stored._asMessage(), source: .voice, text: text))
            }
            let transcribe: Signal<LocalMessageTranscription.Outcome, NoError>
            if LocalMessageTranscription.isEnabled(context: context, peerId: stored.id.peerId) {
                transcribe = LocalMessageTranscription.shared.transcribe(context: context, message: stored)
            } else if LocalMessageTranscription.isPremiumOnServer(context: context) {
                transcribe = LocalMessageTranscription.shared.transcribeOnServer(context: context, message: stored)
            } else {
                // A device that cannot, and Telegram's few free ones are not spent here.
                return .single(nil)
            }
            return transcribe
            |> take(1)
            |> mapToSignal { _ in
                return astraAskStored(context: context, id: stored.id)
            }
            |> map { updated -> AstraReadText? in
                guard let updated else {
                    return nil
                }
                if let text = AstraAskReader.transcription(updated) {
                    return AstraReadText(message: updated._asMessage(), source: .voice, text: text)
                }
                // Silence or a language it does not know stays so; a failed download may work next time.
                if let failure = LocalMessageTranscription.failure(updated), failure != LocalTranscriptionFailure.failed {
                    return AstraReadText(message: updated._asMessage(), source: .voice, text: "")
                }
                return nil
            }
        }
    }
}

/// The message as this device has it, brought from Telegram if it has not.
private func astraAskStored(context: AccountContext, id: EngineMessage.Id) -> Signal<EngineMessage?, NoError> {
    return context.engine.messages.getMessagesLoadIfNecessary([id], strategy: .cloud(skipLocal: false))
    |> map { result -> EngineMessage?? in
        if case let .result(messages) = result {
            return .some(messages.first.map { EngineMessage($0) })
        }
        return nil
    }
    |> `catch` { _ -> Signal<EngineMessage??, NoError> in
        return .single(.some(nil))
    }
    |> mapToSignal { value -> Signal<EngineMessage?, NoError> in
        guard let message = value else {
            return .complete()
        }
        return .single(message)
    }
    |> take(1)
    |> timeout(20.0, queue: .mainQueue(), alternate: .single(nil))
}

/// The latest `limit` messages of the kind in a chat, by Telegram's search.
private func astraAskMessages(context: AccountContext, peerId: EnginePeer.Id, tag: EngineMessage.Tags, limit: Int, state: SearchMessagesState? = nil, had: Int = 0) -> Signal<[EngineMessage], NoError> {
    let location = SearchMessagesLocation.peer(peerId: peerId, fromId: nil, tags: tag, reactions: nil, threadId: nil, minDate: nil, maxDate: nil)
    return context.engine.messages.searchMessages(location: location, query: "", state: state, limit: Int32(min(100, limit)))
    |> take(1)
    |> map(Optional.init)
    |> timeout(15.0, queue: .mainQueue(), alternate: .single(nil))
    |> mapToSignal { found -> Signal<[EngineMessage], NoError> in
        guard let (result, updatedState) = found else {
            return .single([])
        }
        // Each page's result holds the earlier ones too.
        let messages = result.messages.map { EngineMessage($0) }
        if result.completed || messages.count >= limit || messages.count <= had {
            return .single(Array(messages.sorted(by: { $0.timestamp > $1.timestamp }).prefix(limit)))
        }
        return astraAskMessages(context: context, peerId: peerId, tag: tag, limit: limit, state: updatedState, had: messages.count)
    }
}
