import Foundation
import UIKit
import Display
import SwiftSignalKit
import TelegramCore
import TelegramPresentationData
import AccountContext
import UndoUI
import ChatControllerInteraction

/// AstraGram: holding the chat's title shows what the chat hides. Ordinary messages fade, deleted and edited ones stay,
/// and removed reactions, former names and unsent messages appear at their times (`AstraChatReveal`). A tap on the title
/// brings the chat back.
extension ChatControllerImpl {
    private var astraRevealPeerId: EnginePeer.Id? {
        guard AstraGramSettings.current.chatReveal, self.isNodeLoaded, case let .peer(peerId) = self.chatLocation, peerId != self.context.account.peerId, peerId.namespace != Namespaces.Peer.SecretChat else {
            return nil
        }
        guard case .standard(.default) = self.mode else {
            return nil
        }
        switch self.presentationInterfaceState.subject {
        case .none, .message:
            break
        default:
            return nil
        }
        if self.presentationInterfaceState.search != nil {
            return nil
        }
        return peerId
    }

    /// Returns false when this chat has no such mode, and the title does what it does in Telegram.
    func astraToggleReveal() -> Bool {
        if self.astraRevealDisposable != nil {
            self.astraEndReveal()
            return true
        }
        guard let peerId = self.astraRevealPeerId else {
            return false
        }
        if self.astraRevealFeedback == nil {
            self.astraRevealFeedback = HapticFeedback()
        }
        self.astraRevealFeedback?.impact(.medium)

        var isFirst = true
        let disposable = MetaDisposable()
        self.astraRevealDisposable = disposable
        disposable.set((AstraMessageStore.forAccount(self.context.account).hiddenContent(account: self.context.account, peerId: peerId)
        |> deliverOnMainQueue).startStrict(next: { [weak self] content in
            guard let self else {
                return
            }
            let reveal = AstraChatReveal(content: content, unsent: self.astraUnsentTracker.episode)
            if reveal.count == 0 {
                let wasShown = self.astraReveal != nil
                self.astraEndReveal()
                if !wasShown {
                    self.astraPresentNothingHidden()
                }
                return
            }
            self.astraApplyReveal(reveal)
            if isFirst {
                isFirst = false
                self.astraScrollToHidden(reveal, peerId: peerId)
            }
        }))
        return true
    }

    func astraEndReveal() {
        guard let disposable = self.astraRevealDisposable else {
            return
        }
        self.astraRevealDisposable = nil
        disposable.dispose()
        self.astraApplyReveal(nil)
    }

    /// Unsent messages are kept by the open chat, not by the store, so the store does not tell of them.
    func astraUnsentUpdated() {
        if let reveal = self.astraReveal {
            self.astraApplyReveal(AstraChatReveal(content: reveal.content, unsent: self.astraUnsentTracker.episode))
        }
    }

    private func astraApplyReveal(_ reveal: AstraChatReveal?) {
        if self.astraReveal == reveal {
            return
        }
        self.astraReveal = reveal
        self.chatDisplayNode.historyNode.astraReveal.set(reveal)
        self.updateChatPresentationInterfaceState(animated: true, interactive: false, { $0 })
    }

    /// The status line under the title while the hidden is shown.
    var astraRevealSubtitle: String? {
        guard let reveal = self.astraReveal else {
            return nil
        }
        return self.presentationData.strings.baseLanguageCode.astraUsesRussianTexts ? "Скрыто: \(reveal.count)" : "Hidden: \(reveal.count)"
    }

    private func astraPresentNothingHidden() {
        let isRussian = self.presentationData.strings.baseLanguageCode.astraUsesRussianTexts
        let text = isRussian ? "Здесь пока ничего не скрыто. Удалённые и изменённые сообщения, убранные реакции и прошлые имена появятся здесь, когда случатся." : "Nothing is hidden here yet. Deleted and edited messages, reactions taken back and former names will appear here as they happen."
        self.present(UndoOverlayController(presentationData: self.presentationData, content: .info(title: nil, text: text, timeout: nil, customUndoText: nil), elevatedLayout: false, position: .top, action: { _ in return true }), in: .current)
    }

    /// Goes to the newest hidden thing when none of them is on screen.
    private func astraScrollToHidden(_ reveal: AstraChatReveal, peerId: EnginePeer.Id) {
        var minTimestamp = Int32.max
        var maxTimestamp = Int32.min
        var visibleIds = Set<EngineMessage.Id>()
        self.chatDisplayNode.historyNode.forEachVisibleMessageItemNode { itemNode in
            guard let item = itemNode.item else {
                return
            }
            for (message, _) in item.content {
                visibleIds.insert(message.id)
                minTimestamp = min(minTimestamp, message.timestamp)
                maxTimestamp = max(maxTimestamp, message.timestamp)
            }
        }
        if visibleIds.isEmpty || reveal.content.messages.contains(where: { visibleIds.contains($0.id) }) {
            return
        }
        var eventTimestamps = reveal.content.events.map { $0.timestamp }
        if let unsent = reveal.unsent {
            eventTimestamps.append(unsent.timestamp)
        }
        let isAtEnd = self.chatDisplayNode.historyNode.isScrollAtBottomPosition
        if eventTimestamps.contains(where: { $0 >= minTimestamp && ($0 <= maxTimestamp || isAtEnd) }) {
            return
        }
        let newestMessage = reveal.content.messages.last
        let newestEvent = eventTimestamps.max()
        if let newestMessage = newestMessage, newestMessage.timestamp >= (newestEvent ?? Int32.min) {
            self.navigateToMessage(from: nil, to: .id(newestMessage.id, NavigateToMessageParams()), rememberInStack: false)
        } else if let newestEvent = newestEvent {
            self.navigateToMessage(from: nil, to: .index(EngineMessage.Index(id: EngineMessage.Id(peerId: peerId, namespace: Namespaces.Message.Cloud, id: 1), timestamp: newestEvent)), rememberInStack: false)
        }
    }

    /// Follows the other person's "typing…" in a private chat, and their messages.
    func astraUpdateUnsent(peerId: EnginePeer.Id, activities: [(EnginePeer, PeerInputActivity)]) {
        guard AstraGramSettings.current.chatReveal, peerId.namespace == Namespaces.Peer.CloudUser, peerId != self.context.account.peerId, case .peer = self.chatLocation else {
            return
        }
        if self.astraUnsentMessagesDisposable == nil {
            self.astraUnsentTracker.updated = { [weak self] in
                self?.astraUnsentUpdated()
            }
            var lastId: EngineMessage.Id?
            var isFirst = true
            self.astraUnsentMessagesDisposable = (self.context.engine.data.subscribe(TelegramEngine.EngineData.Item.Messages.TopMessage(id: peerId))
            |> deliverOnMainQueue).startStrict(next: { [weak self] message in
                guard let self else {
                    return
                }
                let isIncoming = message?._asMessage().effectivelyIncoming(self.context.account.peerId) ?? false
                if !isFirst && isIncoming && message?.id != lastId {
                    self.astraUnsentTracker.messageReceived()
                }
                isFirst = false
                lastId = message?.id
            })
        }
        self.astraUnsentTracker.update(activities: activities.filter { $0.0.id == peerId }.map { $0.1 })
    }
}
