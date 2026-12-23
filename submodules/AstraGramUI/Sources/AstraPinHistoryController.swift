import Foundation
import UIKit
import Display
import SwiftSignalKit
import TelegramCore
import TelegramPresentationData
import AccountContext
import ItemListUI
import PresentationDataUtils
import UndoUI

/// AstraGram → Chats and Media → Pin History: what changed the account's pinned chats (`AstraPinJournal`), and a way to
/// bring back the ones that went without the user.
private enum AstraPinHistoryEntry: ItemListNodeEntry {
    case lostHeader(String)
    case lost(index: Int, AstraPinHistory.Entry, String, String)
    case restore(index: Int, AstraPinHistory.Entry, String)
    case lostEmpty(String)
    case copy(String)
    case footer(String)
    case logHeader(String)
    case log(index: Int, String, String)
    case logEmpty(String)

    var section: ItemListSectionId {
        switch self {
        case .lostHeader, .lost, .restore, .lostEmpty: return 0
        case .copy, .footer: return 1
        case .logHeader, .log, .logEmpty: return 2
        }
    }

    /// Also the order on screen.
    var stableId: Int {
        switch self {
        case .lostHeader: return 0
        case let .lost(index, _, _, _): return 1 + index * 2
        case let .restore(index, _, _): return 2 + index * 2
        case .lostEmpty: return 10_000
        case .copy: return 10_001
        case .footer: return 10_002
        case .logHeader: return 10_003
        case let .log(index, _, _): return 10_004 + index
        case .logEmpty: return 20_000
        }
    }

    static func <(lhs: AstraPinHistoryEntry, rhs: AstraPinHistoryEntry) -> Bool {
        return lhs.stableId < rhs.stableId
    }

    func item(presentationData: ItemListPresentationData, arguments: Any) -> ListViewItem {
        let arguments = arguments as! AstraPinHistoryArguments
        func row(_ title: String, _ detail: String) -> ListViewItem {
            return ItemListDisclosureItem(presentationData: presentationData, systemStyle: .glass, title: title, label: detail, labelStyle: .multilineDetailText, sectionId: self.section, style: .blocks, disclosureStyle: .none, action: nil)
        }
        switch self {
        case let .lostHeader(text), let .logHeader(text):
            return ItemListSectionHeaderItem(presentationData: presentationData, text: text, sectionId: self.section)
        case let .lost(_, _, title, detail), let .log(_, title, detail):
            return row(title, detail)
        case let .restore(_, entry, title):
            return ItemListActionItem(presentationData: presentationData, systemStyle: .glass, title: title, kind: .generic, alignment: .natural, sectionId: self.section, style: .blocks, action: {
                arguments.restore(entry)
            })
        case let .copy(title):
            return ItemListActionItem(presentationData: presentationData, systemStyle: .glass, title: title, kind: .generic, alignment: .natural, sectionId: self.section, style: .blocks, action: {
                arguments.copy()
            })
        case let .lostEmpty(text), let .footer(text), let .logEmpty(text):
            return ItemListTextItem(presentationData: presentationData, text: .plain(text), sectionId: self.section)
        }
    }
}

private final class AstraPinHistoryArguments {
    let restore: (AstraPinHistory.Entry) -> Void
    let copy: () -> Void

    init(restore: @escaping (AstraPinHistory.Entry) -> Void, copy: @escaping () -> Void) {
        self.restore = restore
        self.copy = copy
    }
}

/// The journal as text: chat numbers only, and none of a chat that is hidden or behind Face ID.
private func astraPinHistoryText(accountPeerId: EnginePeer.Id) -> String {
    let (log, lost) = AstraPinHistory.entries(accountPeerId: accountPeerId)
    let formatter = ISO8601DateFormatter()
    func line(_ entry: AstraPinHistory.Entry) -> String {
        var parts = [formatter.string(from: Date(timeIntervalSince1970: Double(entry.timestamp))), entry.group == .archive ? "archive" : "main", entry.source.rawValue, "\(entry.before) -> \(entry.after)"]
        if let accepted = entry.accepted {
            parts.append(accepted ? "accepted" : "refused")
        }
        if !entry.peerIds.isEmpty {
            parts.append("[" + entry.peerIds.map { AstraChatLock.canShow($0.toInt64()) ? "\($0.toInt64())" : "locked" }.joined(separator: ", ") + "]")
        }
        return parts.joined(separator: "  ")
    }
    return (["AstraGram pin history", "", "Lost:"] + lost.map(line) + ["", "Changes:"] + log.map(line)).joined(separator: "\n")
}

public func astraPinHistoryController(context: AccountContext) -> ViewController {
    var presentControllerImpl: ((ViewController) -> Void)?
    let accountPeerId = context.account.peerId
    let reload = ValuePromise<Int>(0, ignoreRepeated: false)

    let arguments = AstraPinHistoryArguments(restore: { entry in
        let _ = (AstraPinHistory.preview(account: context.account, entry: entry)
        |> mapToSignal { restored -> Signal<(AstraPinHistory.Restored, [EnginePeer.Id: EnginePeer]), NoError> in
            return context.engine.data.get(EngineDataMap(restored.peerIds.map { TelegramEngine.EngineData.Item.Peer.Peer(id: $0) }))
            |> map { peers in
                return (restored, peers.compactMapValues { $0 })
            }
        }
        |> deliverOnMainQueue).start(next: { restored, peers in
            let presentationData = context.sharedContext.currentPresentationData.with { $0 }
            let strings = AstraStrings(presentationData.strings)
            // A chat that is hidden or behind Face ID is counted, not named.
            let shown = restored.peerIds.filter { AstraChatLock.canShow($0.toInt64()) }
            let names = shown.map { peers[$0]?.displayTitle(strings: presentationData.strings, displayOrder: presentationData.nameDisplayOrder) ?? "\($0.toInt64())" }
            let text = strings.pinHistoryRestoreText(names: names, locked: restored.peerIds.count - shown.count, restored: restored)
            guard !restored.peerIds.isEmpty else {
                presentControllerImpl?(textAlertController(context: context, title: strings.pinHistoryRestore, text: text, actions: [
                    TextAlertAction(type: .defaultAction, title: presentationData.strings.Common_OK, action: {})
                ]))
                return
            }
            presentControllerImpl?(textAlertController(context: context, title: strings.pinHistoryRestore, text: text, actions: [
                TextAlertAction(type: .genericAction, title: presentationData.strings.Common_Cancel, action: {}),
                TextAlertAction(type: .defaultAction, title: strings.pinHistoryRestore, action: {
                    let _ = (AstraPinHistory.restore(account: context.account, entry: entry)
                    |> deliverOnMainQueue).start(next: { restored in
                        reload.set(0)
                        AstraHaptics.success()
                        presentControllerImpl?(UndoOverlayController(presentationData: presentationData, content: .info(title: nil, text: strings.pinHistoryRestored(restored.peerIds.count), timeout: nil, customUndoText: nil), elevatedLayout: false, action: { _ in return false }))
                    })
                })
            ]))
        })
    }, copy: {
        UIPasteboard.general.string = astraPinHistoryText(accountPeerId: accountPeerId)
        AstraHaptics.success()
        let presentationData = context.sharedContext.currentPresentationData.with { $0 }
        presentControllerImpl?(UndoOverlayController(presentationData: presentationData, content: .copy(text: presentationData.strings.Conversation_TextCopied), elevatedLayout: false, action: { _ in return false }))
    })

    let signal = combineLatest(queue: .mainQueue(), context.sharedContext.presentationData, reload.get())
    |> map { presentationData, _ -> (ItemListControllerState, (ItemListNodeState, Any)) in
        let strings = AstraStrings(presentationData.strings)
        let (log, lost) = AstraPinHistory.entries(accountPeerId: accountPeerId)
        func detail(_ entry: AstraPinHistory.Entry) -> String {
            let folder = entry.group == .archive ? "\(strings.pinHistoryArchive) · " : ""
            return "\(folder)\(strings.pinHistoryCounts(entry))\n\(astraFormatDate(entry.timestamp, withSeconds: true))"
        }
        var entries: [AstraPinHistoryEntry] = [.lostHeader(strings.pinHistoryLost)]
        if lost.isEmpty {
            entries.append(.lostEmpty(strings.pinHistoryLostEmpty))
        }
        for (index, entry) in lost.enumerated() {
            entries.append(.lost(index: index, entry, strings.pinHistorySource(entry), detail(entry)))
            entries.append(.restore(index: index, entry, strings.pinHistoryRestore))
        }
        entries.append(.copy(strings.pinHistoryCopy))
        entries.append(.footer(strings.pinHistoryFooter))
        entries.append(.logHeader(strings.pinHistoryLog))
        if log.isEmpty {
            entries.append(.logEmpty(strings.pinHistoryLogEmpty))
        }
        for (index, entry) in log.enumerated() {
            entries.append(.log(index: index, strings.pinHistorySource(entry), detail(entry)))
        }
        let controllerState = ItemListControllerState(presentationData: ItemListPresentationData(presentationData), title: .text(strings.pinHistory), leftNavigationButton: nil, rightNavigationButton: nil, backNavigationButton: ItemListBackButton(title: presentationData.strings.Common_Back))
        let listState = ItemListNodeState(presentationData: ItemListPresentationData(presentationData), entries: entries, style: .blocks, animateChanges: true)
        return (controllerState, (listState, arguments))
    }

    let controller = ItemListController(context: context, state: signal)
    presentControllerImpl = { [weak controller] c in
        controller?.present(c, in: .window(.root))
    }
    return controller
}
