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

private final class AstraEditHistoryArguments {
    let copy: (String, [MessageTextEntity]) -> Void
    let select: (AstraEditedMessageVersion) -> Void

    init(copy: @escaping (String, [MessageTextEntity]) -> Void, select: @escaping (AstraEditedMessageVersion) -> Void) {
        self.copy = copy
        self.select = select
    }
}

private enum AstraEditHistoryEntry: ItemListNodeEntry {
    /// `text` is the shown preview (with the media kind).
    case version(index: Int, title: String, date: String, text: String, version: AstraEditedMessageVersion)
    case current(title: String, date: String, preview: String, text: String, entities: [MessageTextEntity])
    case empty(String)

    var section: ItemListSectionId {
        switch self {
        case .version:
            return 0
        case .current:
            return 1
        case .empty:
            return 2
        }
    }

    var stableId: Int {
        switch self {
        case let .version(index, _, _, _, _):
            return index
        case .current:
            return 100000
        case .empty:
            return 100001
        }
    }

    static func ==(lhs: AstraEditHistoryEntry, rhs: AstraEditHistoryEntry) -> Bool {
        switch lhs {
        case let .version(index, title, date, text, version):
            if case let .version(rIndex, rTitle, rDate, rText, rVersion) = rhs, index == rIndex, title == rTitle, date == rDate, text == rText, version == rVersion {
                return true
            }
            return false
        case let .current(title, date, preview, text, entities):
            if case let .current(rTitle, rDate, rPreview, rText, rEntities) = rhs, title == rTitle, date == rDate, preview == rPreview, text == rText, entities == rEntities {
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

    static func <(lhs: AstraEditHistoryEntry, rhs: AstraEditHistoryEntry) -> Bool {
        return lhs.stableId < rhs.stableId
    }

    func item(presentationData: ItemListPresentationData, arguments: Any) -> ListViewItem {
        let arguments = arguments as! AstraEditHistoryArguments
        switch self {
        case let .version(_, title, date, text, version):
            // The date goes into the title: a detail label and an additional detail label are drawn on the same line.
            return ItemListDisclosureItem(presentationData: presentationData, systemStyle: .glass, title: title + " · " + date, label: text, labelStyle: .multilineDetailText, sectionId: self.section, style: .blocks, disclosureStyle: .none, action: {
                arguments.select(version)
            })
        case let .current(title, date, preview, text, entities):
            return ItemListDisclosureItem(presentationData: presentationData, systemStyle: .glass, title: title + " · " + date, label: preview, labelStyle: .multilineDetailText, sectionId: self.section, style: .blocks, disclosureStyle: .none, action: {
                arguments.copy(text, entities)
            })
        case let .empty(text):
            return ItemListTextItem(presentationData: presentationData, text: .plain(text), sectionId: self.section, textAlignment: .center)
        }
    }
}

/// Earlier versions of a message, oldest first, followed by the current one. Tapping a version copies its text, or
/// also offers to save its photo, video or file when a later edit replaced it.
public func astraEditHistoryController(context: AccountContext, message: EngineMessage) -> ViewController {
    var presentControllerImpl: ((ViewController) -> Void)?
    let store = AstraMessageStore.forAccount(context.account)

    var topNativeControllerImpl: (() -> UIViewController?)?
    let currentMessage = Atomic<EngineMessage>(value: message)

    let copyText: (String, [MessageTextEntity]) -> Void = { text, entities in
        guard !text.isEmpty else {
            return
        }
        storeMessageTextInPasteboard(text, entities: entities)
        AstraHaptics.success()
        let presentationData = context.sharedContext.currentPresentationData.with { $0 }
        presentControllerImpl?(UndoOverlayController(presentationData: presentationData, content: .copy(text: presentationData.strings.Conversation_TextCopied), elevatedLayout: false, action: { _ in return false }))
    }
    let arguments = AstraEditHistoryArguments(copy: copyText, select: { version in
        let media = AstraMessageStore.replacedMedia(account: context.account, version: version, current: currentMessage.with { $0 })
        if media.isEmpty {
            copyText(version.text, version.entities)
            return
        }
        let presentationData = context.sharedContext.currentPresentationData.with { $0 }
        let strings = AstraStrings(presentationData.strings)
        let actionSheet = ActionSheetController(presentationData: presentationData)
        var items: [ActionSheetItem] = []
        if !version.text.isEmpty {
            items.append(ActionSheetButtonItem(title: strings.copyText, color: .accent, action: { [weak actionSheet] in
                actionSheet?.dismissAnimated()
                copyText(version.text, version.entities)
            }))
        }
        items.append(ActionSheetButtonItem(title: strings.saveMedia, color: .accent, action: { [weak actionSheet] in
            actionSheet?.dismissAnimated()
            astraSaveMedia(context: context, peerId: version.messageId.peerId, media: media, topController: { topNativeControllerImpl?() }, present: { presentControllerImpl?($0) })
        }))
        actionSheet.setItemGroups([ActionSheetItemGroup(items: items), ActionSheetItemGroup(items: [
            ActionSheetButtonItem(title: presentationData.strings.Common_Cancel, color: .accent, font: .bold, action: { [weak actionSheet] in
                actionSheet?.dismissAnimated()
            })
        ])])
        presentControllerImpl?(actionSheet)
    })

    // The current version comes from the live message: an edit while the screen is open adds the old text as a
    // version, and a current row taken once at opening would then repeat that text and miss the new one.
    let signal = combineLatest(queue: .mainQueue(),
        context.sharedContext.presentationData,
        store.editHistory(messageId: message.id),
        context.engine.data.subscribe(TelegramEngine.EngineData.Item.Messages.Message(id: message.id))
    )
    |> map { presentationData, versions, liveMessage -> (ItemListControllerState, (ItemListNodeState, Any)) in
        // A message deleted locally keeps its last known text.
        let current = liveMessage ?? message
        let _ = currentMessage.swap(current)
        var currentEntities: [MessageTextEntity] = []
        var currentEditDate: Int32?
        for attribute in current.attributes {
            if let attribute = attribute as? TextEntitiesMessageAttribute {
                currentEntities = attribute.entities
            } else if let attribute = attribute as? EditedMessageAttribute {
                currentEditDate = attribute.date
            }
        }
        let currentText = current.text
        let (currentKind, currentFileName) = astraMediaKind(current.media)
        let currentDate = currentEditDate ?? current.timestamp
        let strings = AstraStrings(presentationData.strings)
        let currentPreview = astraPreviewText(text: currentText, mediaKind: currentKind, fileName: currentFileName, strings: strings)
        var entries: [AstraEditHistoryEntry] = []
        for (index, version) in versions.enumerated() {
            let title = index == 0 ? strings.originalVersion : strings.versionN(index + 1)
            let text = astraPreviewText(text: version.text, mediaKind: version.mediaKind, fileName: nil, strings: strings)
            entries.append(.version(index: index, title: title, date: astraFormatDate(version.versionDate, withSeconds: true), text: text, version: version))
        }
        entries.append(.current(title: strings.currentVersion, date: astraFormatDate(currentDate, withSeconds: true), preview: currentPreview, text: currentText, entities: currentEntities))
        // After the current row: the list expects its entries in order (section and stable id), and the note sorts last.
        if versions.isEmpty {
            entries.append(.empty(strings.noEditHistory))
        }

        let controllerState = ItemListControllerState(presentationData: ItemListPresentationData(presentationData), title: .text(strings.editHistory), leftNavigationButton: nil, rightNavigationButton: nil, backNavigationButton: ItemListBackButton(title: presentationData.strings.Common_Back))
        let listState = ItemListNodeState(presentationData: ItemListPresentationData(presentationData), entries: entries, style: .blocks, animateChanges: true)
        return (controllerState, (listState, arguments))
    }

    let controller = ItemListController(context: context, state: signal)
    presentControllerImpl = { [weak controller] c in
        controller?.present(c, in: .window(.root))
    }
    topNativeControllerImpl = { [weak controller] in
        return astraTopNativeController(over: controller)
    }
    return controller
}
