import Foundation
import UIKit
import Display
import SwiftSignalKit
import TelegramCore
import TelegramPresentationData
import ItemListUI
import PresentationDataUtils
import AccountContext
import UndoUI
import Pasteboard
import SaveToCameraRoll

/// The locked and hidden chats that were not opened with Face ID: their records are neither shown nor cleared.
/// To be called on the main thread, like everything of `AstraChatLock`.
func astraConcealedPeerIds() -> Set<EnginePeer.Id> {
    return Set((AstraHiddenChats.all + AstraGramSettings.current.lockedChats).filter { !AstraChatLock.canShow($0) }.map { EnginePeer.Id($0) })
}

func astraFormatDate(_ timestamp: Int32, withSeconds: Bool = false) -> String {
    let formatter = DateFormatter()
    formatter.dateStyle = .short
    formatter.timeStyle = withSeconds ? .medium : .short
    return formatter.string(from: Date(timeIntervalSince1970: TimeInterval(timestamp)))
}

func astraPreviewText(text: String, mediaKind: AstraSavedMediaKind, fileName: String?, strings: AstraStrings) -> String {
    var parts: [String] = []
    if mediaKind != .none {
        if let fileName = fileName, !fileName.isEmpty {
            parts.append("\(strings.mediaKind(mediaKind)): \(fileName)")
        } else {
            parts.append(strings.mediaKind(mediaKind))
        }
    }
    let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
    if !trimmed.isEmpty {
        parts.append(trimmed)
    }
    return parts.joined(separator: " · ")
}

/// Saves photos and videos to Photos and offers the share sheet for other files.
func astraSaveMedia(context: AccountContext, peerId: EnginePeer.Id, media: [AnyMediaReference], topController: @escaping () -> UIViewController?, present: @escaping (ViewController) -> Void) {
    let presentationData = context.sharedContext.currentPresentationData.with { $0 }
    let saveStrings = AstraSaveOriginalStrings(isRussian: AstraStrings(presentationData.strings).isRussian)
    for mediaReference in media {
        let _ = (astraSaveOriginal(context: context, userLocation: .peer(peerId), mediaReference: mediaReference)
        |> deliverOnMainQueue).startStandalone(next: { result in
            if case let .file(url) = result {
                // Photos takes neither music nor documents: the share sheet saves them to Files.
                guard let controller = topController() else {
                    return
                }
                let activityController = UIActivityViewController(activityItems: [url], applicationActivities: nil)
                activityController.popoverPresentationController?.sourceView = controller.view
                activityController.popoverPresentationController?.sourceRect = CGRect(origin: CGPoint(x: controller.view.bounds.midX, y: controller.view.bounds.midY), size: CGSize(width: 1.0, height: 1.0))
                controller.present(activityController, animated: true)
            } else if let text = saveStrings.text(for: result) {
                present(UndoOverlayController(presentationData: presentationData, content: .info(title: nil, text: text, timeout: nil, customUndoText: nil), elevatedLayout: false, action: { _ in return false }))
            }
        })
    }
}

/// The topmost controller over the window of `controller`, to present a system screen from.
func astraTopNativeController(over controller: UIViewController?) -> UIViewController? {
    var top = controller?.view.window?.rootViewController
    while let presented = top?.presentedViewController {
        top = presented
    }
    return top
}

// MARK: - Chats with deleted messages

private final class AstraDeletedChatsArguments {
    let openChat: (EnginePeer.Id?, String) -> Void

    init(openChat: @escaping (EnginePeer.Id?, String) -> Void) {
        self.openChat = openChat
    }
}

private enum AstraDeletedChatsEntryId: Hashable {
    case all
    case chat(Int64)
    case empty
}

private enum AstraDeletedChatsEntry: ItemListNodeEntry {
    case all(String, String)
    case chat(index: Int, peerId: EnginePeer.Id, title: String, label: String, detail: String)
    case empty(String)

    var section: ItemListSectionId {
        switch self {
        case .all:
            return 0
        case .chat, .empty:
            return 1
        }
    }

    var stableId: AstraDeletedChatsEntryId {
        switch self {
        case .all:
            return .all
        case let .chat(_, peerId, _, _, _):
            return .chat(peerId.toInt64())
        case .empty:
            return .empty
        }
    }

    static func ==(lhs: AstraDeletedChatsEntry, rhs: AstraDeletedChatsEntry) -> Bool {
        switch lhs {
        case let .all(a, b):
            if case let .all(c, d) = rhs, a == c, b == d {
                return true
            }
            return false
        case let .chat(index, peerId, title, label, detail):
            if case let .chat(rIndex, rPeerId, rTitle, rLabel, rDetail) = rhs, index == rIndex, peerId == rPeerId, title == rTitle, label == rLabel, detail == rDetail {
                return true
            }
            return false
        case let .empty(text):
            if case let .empty(rText) = rhs, text == rText {
                return true
            }
            return false
        }
    }

    static func <(lhs: AstraDeletedChatsEntry, rhs: AstraDeletedChatsEntry) -> Bool {
        return lhs.order < rhs.order
    }

    private var order: Int {
        switch self {
        case .all:
            return -1
        case let .chat(index, _, _, _, _):
            return index
        case .empty:
            return Int.max
        }
    }

    func item(presentationData: ItemListPresentationData, arguments: Any) -> ListViewItem {
        let arguments = arguments as! AstraDeletedChatsArguments
        switch self {
        case let .all(title, label):
            return ItemListDisclosureItem(presentationData: presentationData, systemStyle: .glass, title: title, titleFont: .bold, label: label, sectionId: self.section, style: .blocks, action: {
                arguments.openChat(nil, title)
            })
        case let .chat(_, peerId, title, label, detail):
            return ItemListDisclosureItem(presentationData: presentationData, systemStyle: .glass, title: title, label: label, additionalDetailLabel: detail, sectionId: self.section, style: .blocks, action: {
                arguments.openChat(peerId, title)
            })
        case let .empty(text):
            return ItemListTextItem(presentationData: presentationData, text: .plain(text), sectionId: self.section, textAlignment: .center)
        }
    }
}

public func astraDeletedChatsController(context: AccountContext) -> ViewController {
    var pushControllerImpl: ((ViewController) -> Void)?
    let store = AstraMessageStore.forAccount(context.account)

    let arguments = AstraDeletedChatsArguments(openChat: { peerId, title in
        pushControllerImpl?(astraDeletedMessagesController(context: context, peerId: peerId, title: title))
    })

    let signal = combineLatest(queue: .mainQueue(),
        context.sharedContext.presentationData,
        store.chatsWithDeletedMessages()
    )
    |> map { presentationData, chats -> (ItemListControllerState, (ItemListNodeState, Any)) in
        // AstraGram security: a chat locked with Face ID shows here only once it is unlocked (opened with Face ID).
        let chats = chats.filter { AstraChatLock.canShow($0.peerId.toInt64()) }
        let strings = AstraStrings(presentationData.strings)
        var entries: [AstraDeletedChatsEntry] = []
        if chats.isEmpty {
            entries.append(.empty(strings.noDeletedMessages))
        } else {
            let total = chats.reduce(0, { $0 + $1.count })
            entries.append(.all(strings.allChats, "\(total)"))
            for (index, chat) in chats.enumerated() {
                entries.append(.chat(index: index, peerId: chat.peerId, title: chat.title.isEmpty ? "\(chat.peerId.id._internalGetInt64Value())" : chat.title, label: "\(chat.count)", detail: astraFormatDate(chat.lastDeletedAt)))
            }
        }
        let searchButton = chats.isEmpty ? nil : ItemListNavigationButton(content: .icon(.search), style: .regular, enabled: true, action: {
            pushControllerImpl?(astraDeletedMessagesController(context: context, peerId: nil, title: strings.allChats, isSearch: true))
        })
        let controllerState = ItemListControllerState(presentationData: ItemListPresentationData(presentationData), title: .text(strings.deletedMessages), leftNavigationButton: nil, rightNavigationButton: searchButton, backNavigationButton: ItemListBackButton(title: presentationData.strings.Common_Back))
        let listState = ItemListNodeState(presentationData: ItemListPresentationData(presentationData), entries: entries, style: .blocks, animateChanges: false)
        return (controllerState, (listState, arguments))
    }

    let controller = ItemListController(context: context, state: signal)
    pushControllerImpl = { [weak controller] c in
        (controller?.navigationController as? NavigationController)?.pushViewController(c)
    }
    return controller
}

// MARK: - Deleted messages of a chat

private final class AstraDeletedMessagesArguments {
    let updateQuery: (String) -> Void
    let select: (AstraDeletedMessageRecord) -> Void

    init(updateQuery: @escaping (String) -> Void, select: @escaping (AstraDeletedMessageRecord) -> Void) {
        self.updateQuery = updateQuery
        self.select = select
    }
}

private struct AstraDeletedSearchTag: ItemListItemTag {
    func isEqual(to other: ItemListItemTag) -> Bool {
        return other is AstraDeletedSearchTag
    }
}

private enum AstraDeletedMessagesEntry: ItemListNodeEntry {
    case search(String, String)
    case message(index: Int, record: AstraDeletedMessageRecord, title: String, label: String, detail: String)
    case empty(String)

    var section: ItemListSectionId {
        switch self {
        case .search:
            return 0
        case .message, .empty:
            return 1
        }
    }

    var stableId: Int64 {
        switch self {
        case .search:
            return -2
        case let .message(_, record, _, _, _):
            return record.rowId
        case .empty:
            return -1
        }
    }

    static func ==(lhs: AstraDeletedMessagesEntry, rhs: AstraDeletedMessagesEntry) -> Bool {
        switch lhs {
        case let .search(text, placeholder):
            if case let .search(rText, rPlaceholder) = rhs, text == rText, placeholder == rPlaceholder {
                return true
            }
            return false
        case let .message(index, record, title, label, detail):
            if case let .message(rIndex, rRecord, rTitle, rLabel, rDetail) = rhs, index == rIndex, record == rRecord, title == rTitle, label == rLabel, detail == rDetail {
                return true
            }
            return false
        case let .empty(text):
            if case let .empty(rText) = rhs, text == rText {
                return true
            }
            return false
        }
    }

    static func <(lhs: AstraDeletedMessagesEntry, rhs: AstraDeletedMessagesEntry) -> Bool {
        return lhs.order < rhs.order
    }

    private var order: Int {
        switch self {
        case .search:
            return -1
        case let .message(index, _, _, _, _):
            return index
        case .empty:
            return Int.max
        }
    }

    func item(presentationData: ItemListPresentationData, arguments: Any) -> ListViewItem {
        let arguments = arguments as! AstraDeletedMessagesArguments
        switch self {
        case let .search(text, placeholder):
            return ItemListSingleLineInputItem(presentationData: presentationData, systemStyle: .glass, title: NSAttributedString(), text: text, placeholder: placeholder, type: .regular(capitalization: false, autocorrection: false), returnKeyType: .search, clearType: .always, tag: AstraDeletedSearchTag(), sectionId: self.section, textUpdated: { text in
                arguments.updateQuery(text)
            }, action: {})
        case let .message(_, record, title, label, detail):
            return ItemListDisclosureItem(presentationData: presentationData, systemStyle: .glass, title: title, label: detail.isEmpty ? label : label + "\n" + detail, labelStyle: .multilineDetailText, sectionId: self.section, style: .blocks, disclosureStyle: .none, action: {
                arguments.select(record)
            })
        case let .empty(text):
            return ItemListTextItem(presentationData: presentationData, text: .plain(text), sectionId: self.section, textAlignment: .center)
        }
    }
}

/// `isSearch` opens it with the search field ready to type in.
public func astraDeletedMessagesController(context: AccountContext, peerId: EnginePeer.Id?, title: String, isSearch: Bool = false) -> ViewController {
    var presentControllerImpl: ((ViewController) -> Void)?
    var openChatImpl: ((AstraDeletedMessageRecord) -> Void)?
    var topNativeControllerImpl: (() -> UIViewController?)?
    let store = AstraMessageStore.forAccount(context.account)

    // The list grows by a page when its end comes near.
    let pageSize = 200
    let limitValue = Atomic<Int>(value: pageSize)
    let limitPromise = ValuePromise<Int>(pageSize, ignoreRepeated: true)
    let loadedCount = Atomic<Int>(value: 0)
    let queryPromise = ValuePromise<String>("", ignoreRepeated: true)
    let didAppear = ValuePromise<Bool>(false, ignoreRepeated: true)

    let arguments = AstraDeletedMessagesArguments(updateQuery: { query in
        let _ = limitValue.swap(pageSize)
        limitPromise.set(pageSize)
        queryPromise.set(query)
    }, select: { record in
        let presentationData = context.sharedContext.currentPresentationData.with { $0 }
        let strings = AstraStrings(presentationData.strings)
        let actionSheet = ActionSheetController(presentationData: presentationData)
        var items: [ActionSheetItem] = []
        let header = "\(strings.sentAt) \(astraFormatDate(record.timestamp, withSeconds: true))\n\(strings.deletedAt) \(astraFormatDate(record.deletedAt, withSeconds: true))"
        items.append(ActionSheetTextItem(title: header, parseMarkdown: false))
        if !record.text.isEmpty {
            items.append(ActionSheetButtonItem(title: strings.copyText, color: .accent, action: { [weak actionSheet] in
                actionSheet?.dismissAnimated()
                storeMessageTextInPasteboard(record.text, entities: record.entities)
                AstraHaptics.success()
                presentControllerImpl?(UndoOverlayController(presentationData: presentationData, content: .copy(text: presentationData.strings.Conversation_TextCopied), elevatedLayout: false, action: { _ in return false }))
            }))
        }
        let savedMedia = AstraMessageStore.availableMedia(account: context.account, record: record)
        if !savedMedia.isEmpty {
            items.append(ActionSheetButtonItem(title: strings.saveMedia, color: .accent, action: { [weak actionSheet] in
                actionSheet?.dismissAnimated()
                astraSaveMedia(context: context, peerId: record.peerId, media: savedMedia, topController: { topNativeControllerImpl?() }, present: { presentControllerImpl?($0) })
            }))
        }
        items.append(ActionSheetButtonItem(title: strings.openInChat, color: .accent, action: { [weak actionSheet] in
            actionSheet?.dismissAnimated()
            openChatImpl?(record)
        }))
        items.append(ActionSheetButtonItem(title: strings.removeFromHistory, color: .destructive, action: { [weak actionSheet] in
            actionSheet?.dismissAnimated()
            store.removeDeletedMessage(account: context.account, rowId: record.rowId)
        }))
        actionSheet.setItemGroups([ActionSheetItemGroup(items: items), ActionSheetItemGroup(items: [
            ActionSheetButtonItem(title: presentationData.strings.Common_Cancel, color: .accent, font: .bold, action: { [weak actionSheet] in
                actionSheet?.dismissAnimated()
            })
        ])])
        presentControllerImpl?(actionSheet)
    })

    let signal = combineLatest(queue: .mainQueue(),
        context.sharedContext.presentationData,
        queryPromise.get(),
        combineLatest(queue: .mainQueue(), limitPromise.get(), queryPromise.get() |> map { $0.trimmingCharacters(in: .whitespacesAndNewlines) } |> distinctUntilChanged)
        |> mapToSignal { limit, query -> Signal<(String, [AstraDeletedMessageRecord]), NoError> in
            let records: Signal<(String, [AstraDeletedMessageRecord]), NoError> = store.deletedMessages(peerId: peerId, exceptPeerIds: astraConcealedPeerIds(), query: query, limit: limit)
            |> map { (query, $0) }
            // A search waits for a pause in the typing.
            return query.isEmpty ? records : (Signal<(String, [AstraDeletedMessageRecord]), NoError>.complete() |> delay(0.25, queue: .mainQueue()) |> then(records))
        },
        didAppear.get()
    )
    |> map { presentationData, queryText, found, didAppear -> (ItemListControllerState, (ItemListNodeState, Any)) in
        let query = found.0
        let _ = loadedCount.swap(found.1.count)
        let records = found.1.filter { AstraChatLock.canShow($0.peerId.toInt64()) }
        let strings = AstraStrings(presentationData.strings)
        var entries: [AstraDeletedMessagesEntry] = []
        if !records.isEmpty || !query.isEmpty || !queryText.isEmpty {
            entries.append(.search(queryText, presentationData.strings.Common_Search))
        }
        if records.isEmpty {
            entries.append(.empty(query.isEmpty ? strings.noDeletedMessages : strings.nothingFound))
        }
        for (index, record) in records.enumerated() {
            var rowTitle = record.isOutgoing ? strings.you : record.authorName
            if rowTitle.isEmpty {
                rowTitle = record.chatTitle
            }
            if peerId == nil, !record.chatTitle.isEmpty, record.chatTitle != rowTitle {
                rowTitle = "\(rowTitle) → \(record.chatTitle)"
            }
            let detail = astraPreviewText(text: record.text, mediaKind: record.mediaKind, fileName: record.fileName, strings: strings)
            entries.append(.message(index: index, record: record, title: rowTitle, label: astraFormatDate(record.deletedAt), detail: detail))
        }

        var rightButton: ItemListNavigationButton?
        // It clears everything, not what was found: not during a search.
        if !records.isEmpty && query.isEmpty && queryText.isEmpty {
            rightButton = ItemListNavigationButton(content: .text(strings.clearChatHistory), style: .regular, enabled: true, action: {
                AstraHaptics.warning()
                // The saved messages cannot be restored: ask first.
                let actionSheet = ActionSheetController(presentationData: presentationData)
                actionSheet.setItemGroups([ActionSheetItemGroup(items: [
                    ActionSheetTextItem(title: strings.clearDeletedConfirm),
                    ActionSheetButtonItem(title: strings.clearChatHistory, color: .destructive, action: { [weak actionSheet] in
                        actionSheet?.dismissAnimated()
                        store.clearDeletedMessages(account: context.account, peerId: peerId, exceptPeerIds: astraConcealedPeerIds())
                        AstraHaptics.success()
                    })
                ]), ActionSheetItemGroup(items: [
                    ActionSheetButtonItem(title: presentationData.strings.Common_Cancel, color: .accent, font: .bold, action: { [weak actionSheet] in
                        actionSheet?.dismissAnimated()
                    })
                ])])
                presentControllerImpl?(actionSheet)
            })
        }
        let controllerState = ItemListControllerState(presentationData: ItemListPresentationData(presentationData), title: .text(title), leftNavigationButton: nil, rightNavigationButton: rightButton, backNavigationButton: ItemListBackButton(title: presentationData.strings.Common_Back))
        let listState = ItemListNodeState(presentationData: ItemListPresentationData(presentationData), entries: entries, style: .blocks, focusItemTag: isSearch && didAppear ? AstraDeletedSearchTag() : nil, animateChanges: true)
        return (controllerState, (listState, arguments))
    }

    let controller = ItemListController(context: context, state: signal)
    controller.didAppear = { _ in
        didAppear.set(true)
    }
    controller.visibleBottomContentOffsetChanged = { offset in
        guard case let .known(value) = offset, value < 600.0 else {
            return
        }
        // A page shorter than asked for was the last one; one under way is waited for.
        let limit = limitValue.with { $0 }
        if loadedCount.with({ $0 }) >= limit {
            let _ = limitValue.swap(limit + pageSize)
            limitPromise.set(limit + pageSize)
        }
    }
    presentControllerImpl = { [weak controller] c in
        controller?.present(c, in: .window(.root))
    }
    topNativeControllerImpl = { [weak controller] in
        return astraTopNativeController(over: controller)
    }
    openChatImpl = { [weak controller] record in
        guard let navigationController = controller?.navigationController as? NavigationController else {
            return
        }
        let _ = (context.engine.data.get(TelegramEngine.EngineData.Item.Peer.Peer(id: record.peerId))
        |> deliverOnMainQueue).start(next: { peer in
            guard let peer = peer else {
                return
            }
            context.sharedContext.navigateToChatController(NavigateToChatControllerParams(navigationController: navigationController, context: context, chatLocation: .peer(peer), subject: .message(id: .id(record.messageId), highlight: nil, timecode: nil, setupReply: false)))
        })
    }
    return controller
}
