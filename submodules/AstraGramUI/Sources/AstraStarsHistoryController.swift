import Foundation
import UIKit
import Display
import SwiftSignalKit
import TelegramCore
import TelegramPresentationData
import AccountContext
import ItemListUI
import TelegramStringFormatting

private func astraStarsText(_ operation: AstraStarsOperation) -> String {
    return (operation.isIncome ? "+" : "−") + AstraVisualStars.number(operation.amount) + " ⭐️"
}

private func astraStarsDate(_ operation: AstraStarsOperation, presentationData: PresentationData) -> String {
    return stringForMediumDate(timestamp: operation.date, strings: presentationData.strings, dateTimeFormat: presentationData.dateTimeFormat)
}

/// Notes an operation with the AstraGram Stars, now.
func astraNoteStars(_ kind: AstraStarsOperation.Kind, _ amount: Int64, user: EnginePeer.Id? = nil, gift: String? = nil, giftId: Int64? = nil, isExchange: Bool? = nil, accountPeerId: EnginePeer.Id) {
    AstraStarsHistory.note(AstraStarsOperation(kind: kind, amount: amount, date: Int32(Date().timeIntervalSince1970), user: user?.id._internalGetInt64Value(), gift: gift, giftId: giftId, isExchange: isExchange), accountPeerId: accountPeerId)
}

private final class AstraStarsHistoryArguments {
    let context: AccountContext
    let open: (AstraStarsOperation, EnginePeer?) -> Void

    init(context: AccountContext, open: @escaping (AstraStarsOperation, EnginePeer?) -> Void) {
        self.context = context
        self.open = open
    }
}

private enum AstraStarsHistoryEntry: ItemListNodeEntry {
    case operation(index: Int, title: String, amount: String, detail: String, peer: EnginePeer?, operation: AstraStarsOperation)
    case empty(text: String)
    case totalsHeader(text: String)
    case total(isIncome: Bool, title: String, amount: String)

    var section: ItemListSectionId {
        switch self {
        case .totalsHeader, .total:
            return 0
        case .operation, .empty:
            return 1
        }
    }

    var stableId: Int {
        switch self {
        case let .operation(index, _, _, _, _, _):
            return index
        case .empty:
            return 100000
        case .totalsHeader:
            return -3
        case let .total(isIncome, _, _):
            return isIncome ? -2 : -1
        }
    }

    static func <(lhs: AstraStarsHistoryEntry, rhs: AstraStarsHistoryEntry) -> Bool {
        return lhs.stableId < rhs.stableId
    }

    func item(presentationData: ItemListPresentationData, arguments: Any) -> ListViewItem {
        let arguments = arguments as! AstraStarsHistoryArguments
        switch self {
        case let .operation(_, title, amount, detail, peer, operation):
            let icon: UIImage?
            switch operation.kind {
            case .topUp, .reduced:
                icon = PresentationResourcesSettings.stars
            case .bought, .given, .returned, .number:
                icon = PresentationResourcesSettings.premiumGift
            }
            return ItemListDisclosureItem(presentationData: presentationData, systemStyle: .glass, icon: peer == nil ? icon : nil, context: arguments.context, iconPeer: peer, title: title, label: amount, additionalDetailLabel: detail, additionalDetailLabelLines: 2, sectionId: self.section, style: .blocks, disclosureStyle: .none, action: {
                arguments.open(operation, peer)
            })
        case let .totalsHeader(text):
            return ItemListSectionHeaderItem(presentationData: presentationData, text: text, sectionId: self.section)
        case let .total(_, title, amount):
            return ItemListDisclosureItem(presentationData: presentationData, systemStyle: .glass, title: title, label: amount, sectionId: self.section, style: .blocks, disclosureStyle: .none, action: nil)
        case let .empty(text):
            return ItemListTextItem(presentationData: presentationData, text: .plain(text), sectionId: self.section)
        }
    }
}

/// The own gift an operation is about, while it is still on the profile: of several of a kind, the one with the number
/// named there, or the newest.
private func astraOperationGift(_ operation: AstraStarsOperation, accountPeerId: EnginePeer.Id) -> AstraVisualGifts.Entry? {
    guard let giftId = operation.giftId, operation.user == nil else {
        return nil
    }
    let entries = AstraVisualGifts.entries(accountPeerId: accountPeerId, peerId: accountPeerId).filter { $0.gift == giftId }
    if operation.kind == .number {
        return entries.first(where: { entry in
            guard let number = entry.meta.unique?.number else {
                return false
            }
            return operation.gift?.hasSuffix(" #\(number)") == true
        })
    }
    return entries.min(by: { abs(Int64($0.date) - Int64(operation.date)) < abs(Int64($1.date) - Int64(operation.date)) })
}

/// An operation as Telegram shows a Star transaction. Its ID is AstraGram's own: it was not on Telegram's servers.
private func astraShowStarsOperation(context: AccountContext, operation: AstraStarsOperation, peer: EnginePeer?) {
    let presentationData = context.sharedContext.currentPresentationData.with { $0 }
    let strings = AstraStrings(presentationData.strings)
    var rows: [AstraCard.Row] = [
        AstraCard.Row(id: "operation", title: strings.cardOperation, value: .text(strings.starsOperation(operation)))
    ]
    if let gift = operation.gift {
        if let entry = astraOperationGift(operation, accountPeerId: context.account.peerId) {
            rows.append(AstraCard.Row(id: "gift", title: strings.starsGift, value: .link(gift, open: {
                astraOpenOwnGiftScreen(context: context, ref: entry.ref)
            })))
        } else {
            rows.append(AstraCard.Row(id: "gift", title: strings.starsGift, value: .text(gift)))
        }
    }
    if let user = operation.user {
        let title = operation.kind == .returned ? presentationData.strings.Wallet_Transaction_Sender : presentationData.strings.Wallet_Transaction_Recipient
        if let peer {
            rows.append(AstraCard.Row(id: "peer", title: title, value: .peer(peer, open: {
                guard let navigationController = context.sharedContext.mainWindow?.viewController as? NavigationController else {
                    return
                }
                context.sharedContext.navigateToChatController(NavigateToChatControllerParams(navigationController: navigationController, context: context, chatLocation: .peer(peer), subject: nil, keepStack: .always))
            }, send: {
                // As Telegram offers a gift to the person of a Star transaction.
                astraOpenGiftShop(context: context, giftTo: peer)
            })))
        } else {
            rows.append(AstraCard.Row(id: "peer", title: title, value: .text("ID \(user)")))
        }
    }
    if let id = operation.id {
        rows.append(AstraCard.Row(id: "id", title: presentationData.strings.Stars_Transaction_Id, value: .copy(id, copied: presentationData.strings.Stars_Transaction_CopiedId)))
    }
    rows.append(AstraCard.Row(id: "date", title: presentationData.strings.Wallet_Transaction_Date, value: .text(astraStarsDate(operation, presentationData: presentationData))))
    astraShowCard(context: context, AstraCard(
        header: .icon(name: "Premium/Stars/StarLarge", color: UIColor(rgb: 0xffb200)),
        title: astraStarsText(operation),
        rows: rows,
        button: AstraCard.Action(title: presentationData.strings.Common_OK, run: {})
    ))
}

/// AstraGram: what the AstraGram Stars were spent on, as Telegram lists Star transactions. Telegram's own list stays apart:
/// nothing here is mixed into it.
public func astraStarsHistoryController(context: AccountContext) -> ViewController {
    let accountPeerId = context.account.peerId
    let arguments = AstraStarsHistoryArguments(context: context, open: { operation, peer in
        astraShowStarsOperation(context: context, operation: operation, peer: peer)
    })

    let operations = Signal<Void, NoError>.single(Void())
    |> then(AstraOwnProfile.changes)
    |> map { _ -> [AstraStarsOperation] in
        return AstraStarsHistory.operations(accountPeerId: accountPeerId)
    }
    let peers = operations
    |> map { operations -> Set<EnginePeer.Id> in
        return Set(operations.compactMap { $0.user.map { EnginePeer.Id(namespace: Namespaces.Peer.CloudUser, id: EnginePeer.Id.Id._internalFromInt64Value($0)) } })
    }
    |> distinctUntilChanged
    |> mapToSignal { ids -> Signal<[EnginePeer.Id: EnginePeer], NoError> in
        if ids.isEmpty {
            return .single([:])
        }
        return context.engine.data.get(EngineDataMap(ids.map(TelegramEngine.EngineData.Item.Peer.Peer.init(id:))))
        |> map { found -> [EnginePeer.Id: EnginePeer] in
            return found.compactMapValues { $0 }
        }
    }

    let tabPromise = ValuePromise<Int>(0, ignoreRepeated: true)
    let signal = combineLatest(queue: .mainQueue(), context.sharedContext.presentationData, operations, peers, tabPromise.get())
    |> map { presentationData, allOperations, peers, tab -> (ItemListControllerState, (ItemListNodeState, Any)) in
        let strings = AstraStrings(presentationData.strings)
        // Telegram's parts of a balance's history: all, incoming, outgoing.
        let operations = allOperations.filter { tab == 0 || $0.isIncome == (tab == 1) }
        var entries: [AstraStarsHistoryEntry] = []
        if tab == 0, !allOperations.isEmpty {
            let totals = AstraStarsHistory.totals(allOperations, since: Int32(Date().timeIntervalSince1970) - 30 * 86400)
            entries.append(.totalsHeader(text: strings.starsLastMonth.uppercased()))
            entries.append(.total(isIncome: true, title: strings.starsIncome, amount: "\(AstraVisualStars.number(totals.income)) ⭐️"))
            entries.append(.total(isIncome: false, title: strings.starsSpent, amount: "\(AstraVisualStars.number(totals.spent)) ⭐️"))
        }
        for (index, operation) in operations.enumerated() {
            let peer = operation.user.flatMap { peers[EnginePeer.Id(namespace: Namespaces.Peer.CloudUser, id: EnginePeer.Id.Id._internalFromInt64Value($0))] }
            var details = [astraStarsDate(operation, presentationData: presentationData)]
            if operation.user != nil {
                details.insert(strings.starsOperation(operation), at: 0)
            } else if let gift = operation.gift {
                details.insert(gift, at: 0)
            }
            let title = operation.user == nil ? strings.starsOperation(operation) : (peer?.compactDisplayTitle ?? "ID \(operation.user ?? 0)")
            entries.append(.operation(index: index, title: title, amount: astraStarsText(operation), detail: details.joined(separator: "\n"), peer: peer, operation: operation))
        }
        if operations.isEmpty {
            entries.append(.empty(text: allOperations.isEmpty ? strings.starsHistoryEmpty : strings.starsHistoryNone))
        }
        let listPresentationData = ItemListPresentationData(presentationData)
        let controllerState = ItemListControllerState(presentationData: listPresentationData, title: allOperations.isEmpty ? .text(strings.starsHistory) : .sectionControl(strings.starsHistoryTabs, tab), leftNavigationButton: nil, rightNavigationButton: nil, backNavigationButton: ItemListBackButton(title: presentationData.strings.Common_Back))
        let listState = ItemListNodeState(presentationData: listPresentationData, entries: entries, style: .blocks, animateChanges: false)
        return (controllerState, (listState, arguments))
    }
    let controller = ItemListController(context: context, state: signal)
    controller.titleControlValueChanged = { index in
        tabPromise.set(index)
    }
    return controller
}
