import Foundation
import UIKit
import Display
import AsyncDisplayKit
import SwiftSignalKit
import TelegramCore
import TelegramPresentationData
import AccountContext
import ItemListUI
import ContextUI
import ComponentFlow
import ButtonComponent
import MultilineTextComponent
import SegmentControlComponent
import WalletCardComponent
import WalletContext
import TelegramStringFormatting

private func astraMoneyStrings(_ context: AccountContext) -> AstraStrings {
    return AstraStrings(context.sharedContext.currentPresentationData.with { $0 }.strings)
}

private func astraGramText(_ nanograms: Int64, presentationData: PresentationData) -> String {
    return formatTonAmountText(nanograms, dateTimeFormat: presentationData.dateTimeFormat, maxDecimalPositions: 3, formatString: presentationData.strings.Currency_Grams)
}

/// A made-up price as every screen shows it, with AstraGram's name.
func astraPriceText(context: AccountContext, _ nanotons: Int64) -> String {
    let format = context.sharedContext.currentPresentationData.with { $0 }.dateTimeFormat
    return AstraOwnProfile.priceText(nanotons, groupingSeparator: format.groupingSeparator, decimalSeparator: format.decimalSeparator)
}

/// The price the user set for the number on their own profile.
public func astraPhonePriceText(context: AccountContext) -> String? {
    return AstraOwnProfile.values(accountPeerId: context.account.peerId).phonePrice.map { astraPriceText(context: context, $0) }
}

/// Asks for a price; nil from the prompt's empty field takes it off.
private func astraAskPrice(context: AccountContext, title: String, value: Int64?, set: @escaping (Int64?) -> Void) {
    let presentationData = context.sharedContext.currentPresentationData.with { $0 }
    astraOwnProfilePrompt(context: context, title: title, message: AstraStrings(presentationData.strings).ownProfilePriceHint, value: value.map { AstraOwnProfile.gramsText($0, decimalSeparator: presentationData.dateTimeFormat.decimalSeparator) }, keyboardType: .decimalPad, apply: { text in
        guard let price = AstraOwnProfile.parseGrams(text), price > 0 else {
            return false
        }
        set(price)
        return true
    }, clear: {
        set(nil)
    })
}

func astraAskPhonePrice(context: AccountContext) {
    let accountPeerId = context.account.peerId
    astraAskPrice(context: context, title: astraMoneyStrings(context).ownProfilePhonePrice, value: AstraOwnProfile.values(accountPeerId: accountPeerId).phonePrice, set: { price in
        AstraOwnProfile.update(accountPeerId: accountPeerId, { $0.phonePrice = price })
    })
}

func astraAskGiftPrice(context: AccountContext, ref: String) {
    let accountPeerId = context.account.peerId
    astraAskPrice(context: context, title: astraMoneyStrings(context).ownProfileGiftPrice, value: AstraOwnProfile.values(accountPeerId: accountPeerId).giftPrices?[ref], set: { price in
        AstraOwnProfile.update(accountPeerId: accountPeerId, { values in
            var prices = values.giftPrices ?? [:]
            prices[ref] = price
            values.giftPrices = prices.isEmpty ? nil : prices
        })
    })
}

/// The user's own number for an upgraded AstraGram gift of theirs, for AstraGram Stars.
func astraPickGiftNumber(context: AccountContext, ref: String) {
    let accountPeerId = context.account.peerId
    // The gift as it is now: its screen may have upgraded it.
    guard let entry = AstraVisualGifts.entries(accountPeerId: accountPeerId, peerId: accountPeerId).first(where: { $0.ref == ref }), let look = entry.meta.unique else {
        return
    }
    let strings = astraMoneyStrings(context)
    astraOwnProfilePrompt(context: context, title: strings.giftNumber, message: strings.giftNumberHint(balance: AstraVisualStars.number(AstraVisualStars.balance(accountPeerId: accountPeerId))), value: "\(look.number)", keyboardType: .numberPad, apply: { text in
        guard let number = AstraOwnProfile.parseGiftNumber(text) else {
            return false
        }
        if number == look.number {
            return true
        }
        let price = AstraOwnProfile.giftNumberPrice(number)
        guard AstraVisualStars.take(price, accountPeerId: accountPeerId) else {
            astraToast(context: context, strings.giftNumberNotEnough(price: AstraVisualStars.number(price), balance: AstraVisualStars.number(AstraVisualStars.balance(accountPeerId: accountPeerId))))
            return true
        }
        AstraVisualGifts.setNumber(context: context, entry: entry, number: number, completion: { result in
            switch result {
            case .done:
                astraNoteStars(.number, price, gift: "\(AstraGiftMessage.gift(id: entry.gift)?.title ?? look.model) #\(number)", giftId: entry.gift, accountPeerId: accountPeerId)
                AstraHaptics.success()
                astraToast(context: context, strings.giftNumberDone(number))
            case .pinLimit:
                AstraVisualStars.giveBack(price, accountPeerId: accountPeerId)
                astraToast(context: context, strings.giftNumberTaken)
            case .limit, .failed, .rejected:
                AstraVisualStars.giveBack(price, accountPeerId: accountPeerId)
                astraToast(context: context, strings.giftNumberFailed)
            }
        })
        return true
    }, clear: {})
}

private func astraTopUpGram(context: AccountContext, completion: @escaping () -> Void = {}) {
    let accountPeerId = context.account.peerId
    let strings = astraMoneyStrings(context)
    astraOwnProfilePrompt(context: context, title: strings.moneyTopUp, message: strings.moneyTopUpHint, value: nil, keyboardType: .decimalPad, apply: { text in
        guard let amount = AstraOwnProfile.parseGrams(text), amount > 0 else {
            return false
        }
        AstraGramTransfer.topUp(amount, date: Int32(Date().timeIntervalSince1970), accountPeerId: accountPeerId)
        AstraVisualGifts.sendProfile(context: context)
        completion()
        return true
    }, clear: {})
}

/// Picks a person and an amount, then sends play Gram and its card to the chat.
private func astraSendGram(context: AccountContext, push: @escaping (ViewController) -> Void) {
    let accountPeerId = context.account.peerId
    let strings = astraMoneyStrings(context)
    guard let balance = AstraOwnProfile.values(accountPeerId: accountPeerId).wallet, balance > 0 else {
        astraToast(context: context, strings.moneyEmpty)
        return
    }
    let picker = context.sharedContext.makePeerSelectionController(PeerSelectionControllerParams(context: context, filter: [.onlyPrivateChats, .excludeBots, .excludeSavedMessages, .excludeSecretChats, .excludeRecent, .doNotSearchMessages], hasContactSelector: false, title: strings.moneySend))
    picker.peerSelected = { [weak picker] peer, _ in
        picker?.dismiss()
        // A person, not a bot or Telegram's service account.
        guard case let .user(user) = peer, user.botInfo == nil, peer.id != accountPeerId, peer.id.id._internalGetInt64Value() != 777000 else {
            return
        }
        // After the picker has gone.
        Queue.mainQueue().after(0.4, {
            astraAskGramAmount(context: context, balance: balance, to: peer, push: push)
        })
    }
    push(picker)
}

private func astraAskGramAmount(context: AccountContext, balance: Int64, to peer: EnginePeer, push: (ViewController) -> Void) {
    let presentationData = context.sharedContext.currentPresentationData.with { $0 }
    push(AstraGramAmountController(context: context, peer: peer, balance: balance, amountText: { amount in
        return astraGramText(amount, presentationData: presentationData)
    }, topUp: { completion in
        astraTopUpGram(context: context, completion: completion)
    }, send: { amount, comment in
        astraConnectForGram(context: context, name: peer.compactDisplayTitle, connected: {
            astraCheckGramRecipient(context: context, peer: peer, confirmed: {
                astraSendGram(context: context, amount: amount, comment: comment, to: peer)
            })
        })
    }))
}

/// "send" beside the person of an operation: the amount, with nobody to pick.
public func astraSendGram(context: AccountContext, to peer: EnginePeer) {
    guard let navigationController = context.sharedContext.mainWindow?.viewController as? NavigationController else {
        return
    }
    guard let balance = AstraOwnProfile.values(accountPeerId: context.account.peerId).wallet, balance > 0 else {
        astraToast(context: context, astraMoneyStrings(context).moneyEmpty)
        return
    }
    astraAskGramAmount(context: context, balance: balance, to: peer, push: { navigationController.pushViewController($0) })
}

/// The first transfer connects the server: said before anything is sent.
private func astraConnectForGram(context: AccountContext, name: String, connected: @escaping () -> Void) {
    if AstraStreakBot.isLinked(accountPeerId: context.account.peerId) {
        connected()
        return
    }
    let strings = astraMoneyStrings(context)
    // After the amount screen has gone.
    Queue.mainQueue().after(0.4, {
        let alert = UIAlertController(title: strings.moneyConnectTitle, message: strings.moneyConnectText(bot: AstraStreakBot.username, name: name), preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: context.sharedContext.currentPresentationData.with { $0 }.strings.Common_Cancel, style: .cancel))
        alert.addAction(UIAlertAction(title: strings.moneyConnect, style: .default, handler: { _ in
            AstraStreakBot.linkSilently(context: context, completion: { _ in
                // The server may take a moment to know the new token.
                Queue.mainQueue().after(5.0, connected)
            })
        }))
        alert.astraFollowTheme(context)
        astraTopViewController()?.present(alert, animated: true)
    })
}

/// Says before anything is sent that AstraGram is not seen at the recipient's: Telegram's own app shows only a text.
private func astraCheckGramRecipient(context: AccountContext, peer: EnginePeer, confirmed: @escaping () -> Void) {
    AstraVisualGifts.gramReaches(context: context, peerId: peer.id, completion: { reaches in
        // Without an answer the transfer itself fails and says so.
        guard reaches == false, let top = astraTopViewController() else {
            confirmed()
            return
        }
        let strings = astraMoneyStrings(context)
        let alert = UIAlertController(title: strings.moneyMayNotReachTitle, message: strings.moneyMayNotReachText(name: peer.compactDisplayTitle), preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: context.sharedContext.currentPresentationData.with { $0 }.strings.Common_Cancel, style: .cancel))
        alert.addAction(UIAlertAction(title: strings.moneySendAnyway, style: .default, handler: { _ in
            confirmed()
        }))
        alert.astraFollowTheme(context)
        top.present(alert, animated: true)
    })
}

private func astraSendGram(context: AccountContext, amount: Int64, comment: String?, to peer: EnginePeer) {
    let accountPeerId = context.account.peerId
    let strings = astraMoneyStrings(context)
    guard let pending = AstraGramTransfer.begin(amount, to: peer.id.id._internalGetInt64Value(), comment: comment, date: Int32(Date().timeIntervalSince1970), accountPeerId: accountPeerId) else {
        astraToast(context: context, strings.moneyNotEnough)
        return
    }
    AstraVisualGifts.sendGram(context: context, pending: pending, completion: { result in
        switch result {
        case .sent:
            AstraHaptics.success()
            if let navigationController = context.sharedContext.mainWindow?.viewController as? NavigationController {
                context.sharedContext.navigateToChatController(NavigateToChatControllerParams(navigationController: navigationController, context: context, chatLocation: .peer(peer), subject: nil, keepStack: .always))
            }
        case .limit:
            astraToast(context: context, strings.moneyLimit)
        case .failed:
            astraToast(context: context, strings.moneyFailed)
        case .unknown:
            astraToast(context: context, strings.moneyUnconfirmed)
            Queue.mainQueue().after(3.0, {
                AstraVisualGifts.settleGrams(context: context)
            })
        }
    })
}

/// The message of a transfer the server made, in the chat with the recipient.
func astraSendGramMessage(context: AccountContext, _ transfer: AstraPendingGram, id: Int64) {
    let isRussian = context.sharedContext.currentPresentationData.with { $0 }.strings.baseLanguageCode.astraUsesRussianTexts
    let text = AstraGramTransfer.text(id: id, amount: transfer.amount, comment: transfer.comment, isRussian: isRussian)
    let peerId = EnginePeer.Id(namespace: Namespaces.Peer.CloudUser, id: EnginePeer.Id.Id._internalFromInt64Value(transfer.to))
    let _ = enqueueMessages(account: context.account, peerId: peerId, messages: [.message(text: text, attributes: [], inlineStickers: [:], mediaReference: nil, threadId: nil, replyToMessageId: nil, replyToStoryId: nil, localGroupingKey: nil, correlationId: nil, bubbleUpEmojiOrStickersets: [])]).startStandalone()
}

// MARK: - The screen

private enum AstraMoneyTab: Int {
    case operations
    case collectibles
}

private final class AstraMoneyArguments {
    let context: AccountContext
    let topUp: () -> Void
    let send: () -> Void
    let openQrCode: (String) -> Void
    let selectTab: (AstraMoneyTab) -> Void
    let openOperation: (AstraGramOperation, EnginePeer?) -> Void
    let openGift: (AstraMoneyGift) -> Void
    let openGiftMenu: (AstraMoneyGift, UIView, ContextGesture?) -> Void

    init(context: AccountContext, topUp: @escaping () -> Void, send: @escaping () -> Void, openQrCode: @escaping (String) -> Void, selectTab: @escaping (AstraMoneyTab) -> Void, openOperation: @escaping (AstraGramOperation, EnginePeer?) -> Void, openGift: @escaping (AstraMoneyGift) -> Void, openGiftMenu: @escaping (AstraMoneyGift, UIView, ContextGesture?) -> Void) {
        self.context = context
        self.topUp = topUp
        self.send = send
        self.openQrCode = openQrCode
        self.selectTab = selectTab
        self.openOperation = openOperation
        self.openGift = openGift
        self.openGiftMenu = openGiftMenu
    }
}

/// A price stands under its title: beside it, AstraGram's name would be cut off.
private enum AstraMoneyEntry: ItemListNodeEntry {
    case card(balance: Int64, name: String, link: String, tab: AstraMoneyTab, gifts: [AstraMoneyGift], placed: [AstraCardGift])
    case operation(index: Int, title: String, amount: String, date: String, peer: EnginePeer?, operation: AstraGramOperation)
    case phone(title: String, price: String?)
    case giftRow(index: Int, gifts: [AstraMoneyGift])
    case empty(text: String)
    case footer(text: String)

    var section: ItemListSectionId {
        switch self {
        case .card:
            return 0
        case .operation, .phone, .giftRow, .empty, .footer:
            return 1
        }
    }

    var stableId: Int {
        switch self {
        case .card:
            return 0
        case .phone:
            return 1
        case let .operation(index, _, _, _, _, _):
            return 1000 + index
        case let .giftRow(index, _):
            return 10000 + index
        case .empty:
            return 100000
        case .footer:
            return 100001
        }
    }

    static func <(lhs: AstraMoneyEntry, rhs: AstraMoneyEntry) -> Bool {
        return lhs.stableId < rhs.stableId
    }

    func item(presentationData: ItemListPresentationData, arguments: Any) -> ListViewItem {
        let arguments = arguments as! AstraMoneyArguments
        switch self {
        case let .card(balance, name, link, tab, gifts, placed):
            return AstraMoneyHeaderItem(presentationData: presentationData, balance: balance, name: name, link: link, tab: tab, context: arguments.context, gifts: gifts, placed: placed, sectionId: self.section, topUp: arguments.topUp, send: arguments.send, openQrCode: arguments.openQrCode, selectTab: arguments.selectTab)
        case let .operation(_, title, amount, date, peer, operation):
            return ItemListDisclosureItem(presentationData: presentationData, systemStyle: .glass, icon: peer == nil ? PresentationResourcesSettings.ton : nil, context: arguments.context, iconPeer: peer, title: title, label: amount, additionalDetailLabel: date, sectionId: self.section, style: .blocks, disclosureStyle: .none, action: {
                arguments.openOperation(operation, peer)
            })
        case let .phone(title, price):
            let context = arguments.context
            return ItemListDisclosureItem(presentationData: presentationData, systemStyle: .glass, icon: PresentationResourcesSettings.recentCalls, title: title, label: price ?? "", labelStyle: price == nil ? .text : .detailText, sectionId: self.section, style: .blocks, action: {
                astraShowPhoneCard(context: context)
            })
        case let .giftRow(_, gifts):
            return AstraMoneyGiftRowItem(presentationData: presentationData, context: arguments.context, gifts: gifts, sectionId: self.section, open: arguments.openGift, openMenu: arguments.openGiftMenu)
        case let .empty(text), let .footer(text):
            return ItemListTextItem(presentationData: presentationData, text: .plain(text), sectionId: self.section)
        }
    }
}

/// The gift's screen is in a module above this one, which puts itself here at launch.
public enum AstraGiftScreen {
    /// One's own gift by its `ref`; the last argument pushes the screen.
    public static var openOwn: ((AccountContext, String, @escaping (ViewController) -> Void) -> Void)?
    /// One's own gifts as pages, from the one at the index.
    public static var openOwnList: ((AccountContext, [ProfileGiftsContext.State.StarGift], Int, @escaping (ViewController) -> Void) -> Void)?
}

/// AstraGram: the Money screen: the play Gram balance as Telegram's wallet card, adding to it, sending it to people, its
/// history, and the prices of the own number and gifts. Nothing here reads or touches the real wallet.
public func astraMoneyController(context: AccountContext) -> ViewController {
    let accountPeerId = context.account.peerId
    let tabPromise = ValuePromise<AstraMoneyTab>(.operations, ignoreRepeated: true)
    var pushImpl: ((ViewController) -> Void)?

    let shownGifts = Atomic<[AstraMoneyGift]>(value: [])
    let arguments = AstraMoneyArguments(context: context, topUp: {
        astraTopUpGram(context: context)
    }, send: {
        astraSendGram(context: context, push: { pushImpl?($0) })
    }, openQrCode: { link in
        pushImpl?(context.sharedContext.makeWalletReceiveScreen(context: context, address: link, isOwnWallet: false))
    }, selectTab: { tab in
        tabPromise.set(tab)
    }, openOperation: { operation, peer in
        astraShowGramOperation(context: context, operation: operation, peer: peer, fromChat: false)
    }, openGift: { gift in
        let gifts = shownGifts.with { $0 }
        AstraGiftScreen.openOwnList?(context, gifts.map { $0.item }, gifts.firstIndex(where: { $0.ref == gift.ref }) ?? 0, { pushImpl?($0) })
    }, openGiftMenu: { gift, sourceView, gesture in
        astraPresentMoneyGiftMenu(context: context, gift: gift, sourceView: sourceView, gesture: gesture, push: { pushImpl?($0) })
    })

    let operations = Signal<Void, NoError>.single(Void())
    |> then(AstraOwnProfile.changes)
    |> map { _ -> [AstraGramOperation] in
        return AstraGramTransfer.operations(accountPeerId: accountPeerId)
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
            var result: [EnginePeer.Id: EnginePeer] = [:]
            for (id, peer) in found {
                if let peer {
                    result[id] = peer
                }
            }
            return result
        }
    }

    let signal = combineLatest(queue: .mainQueue(),
        context.sharedContext.presentationData,
        operations,
        peers,
        // The rest of the screen does not wait for the gifts.
        Signal<[AstraMoneyGift], NoError>.single([]) |> then(astraOwnMoneyGifts(context: context)),
        AstraCardGifts.signal(accountPeerId: accountPeerId),
        tabPromise.get(),
        context.engine.data.get(TelegramEngine.EngineData.Item.Peer.Peer(id: accountPeerId))
    )
    |> map { presentationData, operations, peers, gifts, placed, tab, account -> (ItemListControllerState, (ItemListNodeState, Any)) in
        let _ = shownGifts.swap(gifts)
        let strings = AstraStrings(presentationData.strings)
        let values = AstraOwnProfile.values(accountPeerId: accountPeerId)
        var entries: [AstraMoneyEntry] = [
            .card(balance: values.wallet ?? 0, name: (account?.compactDisplayTitle ?? "").uppercased(), link: account.flatMap({ AstraOwnProfile.profileLink($0) }) ?? "", tab: tab, gifts: gifts, placed: placed)
        ]
        switch tab {
        case .operations:
            for (index, operation) in operations.enumerated() {
                let peer = operation.user.flatMap { peers[EnginePeer.Id(namespace: Namespaces.Peer.CloudUser, id: EnginePeer.Id.Id._internalFromInt64Value($0))] }
                let title: String
                switch operation.kind {
                case _ where operation.isDice == true:
                    title = strings.moneyDice(isWin: operation.kind != .sent)
                case _ where operation.isWithdrawal == true:
                    title = strings.moneyWithdrawn
                case .topUp:
                    title = strings.moneyToppedUp
                case .sent, .received:
                    title = peer?.compactDisplayTitle ?? "ID \(operation.user ?? 0)"
                }
                let sign = operation.kind == .sent ? "−" : "+"
                entries.append(.operation(index: index, title: title, amount: sign + astraGramText(operation.amount, presentationData: presentationData), date: stringForMediumDate(timestamp: operation.date, strings: presentationData.strings, dateTimeFormat: presentationData.dateTimeFormat), peer: peer, operation: operation))
            }
            if operations.isEmpty {
                entries.append(.empty(text: strings.moneyNoOperations))
            }
        case .collectibles:
            if let phone = values.phone {
                entries.append(.phone(title: phone, price: values.phonePrice.map { astraPriceText(context: context, $0) }))
            }
            for start in stride(from: 0, to: gifts.count, by: AstraMoneyGiftRowItem.columns) {
                entries.append(.giftRow(index: start / AstraMoneyGiftRowItem.columns, gifts: Array(gifts[start ..< min(gifts.count, start + AstraMoneyGiftRowItem.columns)])))
            }
            if values.phone == nil && gifts.isEmpty {
                entries.append(.empty(text: strings.moneyNoCollectibles))
            } else if !gifts.isEmpty {
                entries.append(.empty(text: strings.moneyCollectionHint))
            }
        }
        // On one's own balance nothing has to be explained; Gram from somebody else always says what it is.
        if operations.contains(where: { $0.kind == .received }) {
            entries.append(.footer(text: strings.moneyFooter))
        }

        let listPresentationData = ItemListPresentationData(presentationData)
        let controllerState = ItemListControllerState(presentationData: listPresentationData, title: .text(strings.money), leftNavigationButton: nil, rightNavigationButton: ItemListNavigationButton(content: .text(presentationData.strings.Settings_Title), style: .regular, enabled: true, action: {
            pushImpl?(astraMoneySettingsController(context: context))
        }), backNavigationButton: ItemListBackButton(title: presentationData.strings.Common_Back))
        let listState = ItemListNodeState(presentationData: listPresentationData, entries: entries, style: .blocks, animateChanges: false)
        return (controllerState, (listState, arguments))
    }
    let controller = ItemListController(context: context, state: signal)
    pushImpl = { [weak controller] c in
        controller?.push(c)
    }
    // What others sent since the last refresh.
    AstraVisualGifts.checkGiftCards(context: context)
    return controller
}

// MARK: - The card, the buttons and the tabs

private final class AstraMoneyHeaderItem: ListViewItem, ItemListItem {
    let presentationData: ItemListPresentationData
    let balance: Int64
    let name: String
    let link: String
    let tab: AstraMoneyTab
    let context: AccountContext
    let gifts: [AstraMoneyGift]
    let placed: [AstraCardGift]
    let sectionId: ItemListSectionId
    let topUp: () -> Void
    let send: () -> Void
    let openQrCode: (String) -> Void
    let selectTab: (AstraMoneyTab) -> Void
    let isAlwaysPlain: Bool = true

    init(presentationData: ItemListPresentationData, balance: Int64, name: String, link: String, tab: AstraMoneyTab, context: AccountContext, gifts: [AstraMoneyGift], placed: [AstraCardGift], sectionId: ItemListSectionId, topUp: @escaping () -> Void, send: @escaping () -> Void, openQrCode: @escaping (String) -> Void, selectTab: @escaping (AstraMoneyTab) -> Void) {
        self.presentationData = presentationData
        self.balance = balance
        self.name = name
        self.link = link
        self.tab = tab
        self.context = context
        self.gifts = gifts
        self.placed = placed
        self.sectionId = sectionId
        self.topUp = topUp
        self.send = send
        self.openQrCode = openQrCode
        self.selectTab = selectTab
    }

    func nodeConfiguredForParams(async: @escaping (@escaping () -> Void) -> Void, params: ListViewItemLayoutParams, synchronousLoads: Bool, neighbors: ListViewItemNeighbors, completion: @escaping (ListViewItemNode, @escaping () -> (Signal<Void, NoError>?, (ListViewItemApply) -> Void)) -> Void) {
        async {
            let node = AstraMoneyHeaderItemNode()
            let layout = AstraMoneyHeaderItemNode.layout(params: params)
            node.contentSize = layout.contentSize
            node.insets = layout.insets
            Queue.mainQueue().async {
                completion(node, {
                    return (nil, { _ in
                        node.apply(item: self, params: params)
                    })
                })
            }
        }
    }

    func updateNode(async: @escaping (@escaping () -> Void) -> Void, node: @escaping () -> ListViewItemNode, params: ListViewItemLayoutParams, neighbors: ListViewItemNeighbors, animation: ListViewItemUpdateAnimation, completion: @escaping (ListViewItemNodeLayout, @escaping (ListViewItemApply) -> Void) -> Void) {
        Queue.mainQueue().async {
            guard let nodeValue = node() as? AstraMoneyHeaderItemNode else {
                assertionFailure()
                return
            }
            completion(AstraMoneyHeaderItemNode.layout(params: params), { _ in
                nodeValue.apply(item: self, params: params)
            })
        }
    }
}

private final class AstraMoneyHeaderItemNode: ListViewItemNode, ItemListItemNode {
    private static let topInset: CGFloat = 8.0
    private static let spacing: CGFloat = 20.0
    private static let buttonHeight: CGFloat = 50.0
    private static let tabsHeight: CGFloat = 36.0

    private let card = ComponentView<Empty>()
    private let topUpButton = ComponentView<Empty>()
    private let sendButton = ComponentView<Empty>()
    private let tabs = ComponentView<Empty>()
    private let cardGifts = AstraMoneyCardGifts()

    var tag: ItemListItemTag? {
        return nil
    }

    init() {
        super.init(layerBacked: false)
    }

    /// The width between the side insets, and the card on its axis (`WalletCardComponent` keeps 370 to 220).
    private static func geometry(params: ListViewItemLayoutParams) -> (contentX: CGFloat, contentWidth: CGFloat, cardSize: CGSize) {
        let sideInset: CGFloat = 16.0
        let contentX = params.leftInset + sideInset
        let contentWidth = max(1.0, params.width - params.leftInset - params.rightInset - sideInset * 2.0)
        let cardWidth = min(430.0, contentWidth)
        return (contentX, contentWidth, CGSize(width: cardWidth, height: cardWidth * 220.0 / 370.0))
    }

    static func layout(params: ListViewItemLayoutParams) -> ListViewItemNodeLayout {
        let cardHeight = AstraMoneyHeaderItemNode.geometry(params: params).cardSize.height
        let height = topInset + cardHeight + spacing + buttonHeight + spacing + tabsHeight + 16.0
        return ListViewItemNodeLayout(contentSize: CGSize(width: params.width, height: ceil(height)), insets: UIEdgeInsets())
    }

    func apply(item: AstraMoneyHeaderItem, params: ListViewItemLayoutParams) {
        let theme = item.presentationData.theme
        let strings = AstraStrings(item.presentationData.strings)
        let (contentX, contentWidth, cardSize) = AstraMoneyHeaderItemNode.geometry(params: params)

        func place(_ view: ComponentView<Empty>, component: AnyComponent<Empty>, frame: CGRect) {
            let size = view.update(transition: .immediate, component: component, environment: {}, containerSize: frame.size)
            if let componentView = view.view {
                if componentView.superview == nil {
                    self.view.addSubview(componentView)
                }
                componentView.frame = CGRect(origin: CGPoint(x: frame.minX + floor((frame.width - size.width) / 2.0), y: frame.minY), size: size)
            }
        }
        func button(title: String, isProminent: Bool, action: @escaping () -> Void) -> AnyComponent<Empty> {
            let color = isProminent ? theme.list.itemCheckColors.fillColor : theme.list.itemBlocksBackgroundColor
            let foreground = isProminent ? theme.list.itemCheckColors.foregroundColor : theme.list.itemPrimaryTextColor
            return AnyComponent(ButtonComponent(
                background: ButtonComponent.Background(
                    style: .glass,
                    color: color,
                    foreground: foreground,
                    pressedColor: color.withMultipliedAlpha(0.9)
                ),
                content: AnyComponentWithIdentity(
                    id: AnyHashable(title),
                    component: AnyComponent(MultilineTextComponent(text: .plain(NSAttributedString(string: title, font: Font.semibold(17.0), textColor: foreground))))
                ),
                action: action
            ))
        }

        let openQrCode: () -> Void = {
            item.openQrCode(item.link)
        }
        var y = AstraMoneyHeaderItemNode.topInset
        place(self.card, component: AnyComponent(WalletCardComponent(
            theme: theme,
            balance: item.balance,
            fiatCurrency: .usd,
            fiatRate: nil,
            dateTimeFormat: item.presentationData.dateTimeFormat,
            name: "ASTRAGRAM · \(item.name)",
            address: item.link,
            isVisible: true,
            cardPressed: item.link.isEmpty ? nil : openQrCode,
            qrPressed: openQrCode,
            isAstraVisual: true
        )), frame: CGRect(x: contentX + floor((contentWidth - cardSize.width) / 2.0), y: y, width: cardSize.width, height: cardSize.height))
        if let cardView = self.card.view as? WalletCardComponent.View {
            self.cardGifts.update(context: item.context, card: cardView, gifts: item.gifts, placed: item.placed)
        }
        y += cardSize.height + AstraMoneyHeaderItemNode.spacing

        let buttonSpacing: CGFloat = 10.0
        let buttonWidth = floor((contentWidth - buttonSpacing) / 2.0)
        place(self.topUpButton, component: button(title: strings.moneyTopUp, isProminent: false, action: item.topUp), frame: CGRect(x: contentX, y: y, width: buttonWidth, height: AstraMoneyHeaderItemNode.buttonHeight))
        place(self.sendButton, component: button(title: strings.moneySend, isProminent: true, action: item.send), frame: CGRect(x: contentX + buttonWidth + buttonSpacing, y: y, width: buttonWidth, height: AstraMoneyHeaderItemNode.buttonHeight))
        y += AstraMoneyHeaderItemNode.buttonHeight + AstraMoneyHeaderItemNode.spacing

        let selectTab = item.selectTab
        place(self.tabs, component: AnyComponent(SegmentControlComponent(
            theme: theme,
            items: [
                SegmentControlComponent.Item(id: AnyHashable(AstraMoneyTab.operations.rawValue), title: strings.moneyOperations),
                SegmentControlComponent.Item(id: AnyHashable(AstraMoneyTab.collectibles.rawValue), title: strings.moneyCollectibles)
            ],
            selectedId: AnyHashable(item.tab.rawValue),
            fillWidth: true,
            action: { id in
                if let value = id.base as? Int, let tab = AstraMoneyTab(rawValue: value) {
                    selectTab(tab)
                }
            }
        )), frame: CGRect(x: contentX, y: y, width: contentWidth, height: AstraMoneyHeaderItemNode.tabsHeight))
    }
}
