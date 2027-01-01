import Foundation
import UIKit
import SwiftSignalKit
import Display
import TelegramCore
import TelegramPresentationData
import AccountContext
import ItemListUI
import PresentationDataUtils

/// AstraGram → Hidden chats: the chats that are out of the chat list, search and notifications. The screen opens only
/// after Face ID (the caller asks), and a chat opened from it is reached in one tap.
private enum AstraHiddenChatsEntry: ItemListNodeEntry {
    case peer(index: Int, EnginePeer, String)
    case empty(String)
    case note(String)
    case edit(String)

    var section: ItemListSectionId {
        switch self {
        case .peer, .empty: return 0
        case .note: return 1
        case .edit: return 2
        }
    }

    /// Also the order on screen, which the list requires: the chats, then the rows below them.
    var stableId: Int {
        switch self {
        case let .peer(index, _, _): return index
        case .empty: return 1_000_000
        case .note: return 1_000_001
        case .edit: return 1_000_002
        }
    }

    static func <(lhs: AstraHiddenChatsEntry, rhs: AstraHiddenChatsEntry) -> Bool {
        return lhs.stableId < rhs.stableId
    }

    func item(presentationData: ItemListPresentationData, arguments: Any) -> ListViewItem {
        let arguments = arguments as! AstraHiddenChatsArguments
        switch self {
        case let .peer(_, peer, title):
            return ItemListDisclosureItem(presentationData: presentationData, systemStyle: .glass, title: title, label: "", sectionId: self.section, style: .blocks, longTapAction: {
                arguments.unhide(peer)
            }, action: {
                arguments.open(peer)
            })
        case let .empty(text):
            return ItemListTextItem(presentationData: presentationData, text: .plain(text), sectionId: self.section)
        case let .note(text):
            return ItemListTextItem(presentationData: presentationData, text: .plain(text), sectionId: self.section)
        case let .edit(title):
            return ItemListActionItem(presentationData: presentationData, systemStyle: .glass, title: title, kind: .generic, alignment: .natural, sectionId: self.section, style: .blocks, action: {
                arguments.edit()
            })
        }
    }
}

private final class AstraHiddenChatsArguments {
    let open: (EnginePeer) -> Void
    let unhide: (EnginePeer) -> Void
    let edit: () -> Void

    init(open: @escaping (EnginePeer) -> Void, unhide: @escaping (EnginePeer) -> Void, edit: @escaping () -> Void) {
        self.open = open
        self.unhide = unhide
        self.edit = edit
    }
}

public func astraHiddenChatsController(context: AccountContext) -> ViewController {
    var navigationControllerImpl: (() -> NavigationController?)?
    var pushControllerImpl: ((ViewController) -> Void)?
    var presentControllerImpl: ((ViewController) -> Void)?

    let arguments = AstraHiddenChatsArguments(open: { peer in
        guard let navigationController = navigationControllerImpl?() else {
            return
        }
        // The list itself authenticated the device owner, including after a background return.
        guard AstraChatLock.hiddenListUnlocked else { return }
        AstraChatLock.markUnlocked(peer.id.toInt64())
        context.sharedContext.navigateToChatController(NavigateToChatControllerParams(navigationController: navigationController, context: context, chatLocation: .peer(peer), subject: nil, keepStack: .always))
    }, unhide: { peer in
        let presentationData = context.sharedContext.currentPresentationData.with { $0 }
        let strings = AstraStrings(presentationData.strings)
        let title = peer.displayTitle(strings: presentationData.strings, displayOrder: presentationData.nameDisplayOrder)
        presentControllerImpl?(textAlertController(context: context, title: title, text: strings.unhideChatConfirm, actions: [
            TextAlertAction(type: .genericAction, title: presentationData.strings.Common_Cancel, action: {}),
            TextAlertAction(type: .defaultAction, title: strings.unhideChat, action: {
                guard AstraChatLock.hiddenListUnlocked else { return }
                AstraHiddenChats.set(AstraHiddenChats.listed.filter { $0 != peer.id.toInt64() })
            })
        ]))
    }, edit: {
        guard AstraChatLock.hiddenListUnlocked else { return }
        let presentationData = context.sharedContext.currentPresentationData.with { $0 }
        let strings = AstraStrings(presentationData.strings)
        let selected = Set(AstraHiddenChats.listed.map { EnginePeer.Id($0) })
        let controller = context.sharedContext.makeContactMultiselectionController(ContactMultiselectionControllerParams(context: context, mode: .chatSelection(ContactMultiselectionControllerMode.ChatSelection(
            title: strings.hiddenChats,
            searchPlaceholder: presentationData.strings.Common_Search,
            selectedChats: selected,
            additionalCategories: nil,
            chatListFilters: nil,
            onlyUsers: false,
            disableChannels: false,
            disableBots: false
        )), alwaysEnabled: true))
        // Opened over the settings, as Telegram opens its own chat pickers: the cross closes it, and the check mark
        // works with nobody picked, so the list can be emptied.
        controller.navigationPresentation = .modal
        let _ = (controller.result
        |> take(1)
        |> deliverOnMainQueue).start(next: { [weak controller] result in
            if AstraChatLock.hiddenListUnlocked, case let .result(peerIds, _) = result {
                AstraHiddenChats.set(peerIds.compactMap { peerId -> Int64? in
                    if case let .peer(id) = peerId {
                        return id.toInt64()
                    }
                    return nil
                })
            }
            if case .result = result {
                controller?.dismiss()
            }
        })
        pushControllerImpl?(controller)
    })

    let signal = combineLatest(queue: .mainQueue(), context.sharedContext.presentationData, AstraHiddenChatsStore.signal(context: context))
    |> map { presentationData, peers -> (ItemListControllerState, (ItemListNodeState, Any)) in
        let strings = AstraStrings(presentationData.strings)
        var entries: [AstraHiddenChatsEntry] = []
        if peers.isEmpty {
            entries.append(.empty(strings.hiddenChatsEmpty))
        } else {
            for (index, peer) in peers.enumerated() {
                entries.append(.peer(index: index, peer, peer.displayTitle(strings: presentationData.strings, displayOrder: presentationData.nameDisplayOrder)))
            }
        }
        entries.append(.note(strings.hiddenChatsNote))
        entries.append(.edit(strings.hiddenChatsEdit))
        let controllerState = ItemListControllerState(presentationData: ItemListPresentationData(presentationData), title: .text(strings.hiddenChats), leftNavigationButton: nil, rightNavigationButton: nil, backNavigationButton: ItemListBackButton(title: presentationData.strings.Common_Back))
        let listState = ItemListNodeState(presentationData: ItemListPresentationData(presentationData), entries: entries, style: .blocks, animateChanges: true)
        return (controllerState, (listState, arguments))
    }

    let controller = ItemListController(context: context, state: signal)
    pushControllerImpl = { [weak controller] c in
        (controller?.navigationController as? NavigationController)?.pushViewController(c)
    }
    presentControllerImpl = { [weak controller] c in
        controller?.present(c, in: .window(.root))
    }
    navigationControllerImpl = { [weak controller] in
        return controller?.navigationController as? NavigationController
    }
    return controller
}

/// The hidden chats as peers, read again when the list of hidden chats changes.
private enum AstraHiddenChatsStore {
    static func signal(context: AccountContext) -> Signal<[EnginePeer], NoError> {
        return AstraHiddenChats.listedChanges
        |> mapToSignal { ids -> Signal<[EnginePeer], NoError> in
            if ids.isEmpty {
                return .single([])
            }
            return combineLatest(ids.map { id in
                context.engine.data.get(TelegramEngine.EngineData.Item.Peer.Peer(id: EnginePeer.Id(id)))
            })
            |> map { peers -> [EnginePeer] in
                return peers.compactMap { peer -> EnginePeer? in
                    // A group that became a supergroup, which is in the list too: one row is enough.
                    if case let .legacyGroup(group) = peer, let migrated = group.migrationReference, ids.contains(migrated.peerId.toInt64()) {
                        return nil
                    }
                    return peer
                }
            }
        }
    }
}
