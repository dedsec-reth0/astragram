import Foundation
import UIKit
import Display
import SwiftSignalKit
import TelegramCore
import TelegramPresentationData
import AccountContext
import ItemListUI

private final class AstraMoneySettingsArguments {
    let openQrCode: () -> Void
    let openHelp: () -> Void
    let openStarsHistory: () -> Void
    let openOwnValues: () -> Void

    init(openQrCode: @escaping () -> Void, openHelp: @escaping () -> Void, openStarsHistory: @escaping () -> Void, openOwnValues: @escaping () -> Void) {
        self.openQrCode = openQrCode
        self.openHelp = openHelp
        self.openStarsHistory = openStarsHistory
        self.openOwnValues = openOwnValues
    }
}

private enum AstraMoneySettingsEntry: ItemListNodeEntry {
    case qrCode(title: String)
    case qrCodeInfo(text: String)
    case starsHistory(title: String)
    case ownValues(title: String)
    case help(title: String)

    var section: ItemListSectionId {
        switch self {
        case .qrCode, .qrCodeInfo:
            return 0
        case .starsHistory, .ownValues, .help:
            return 1
        }
    }

    var stableId: Int {
        switch self {
        case .qrCode:
            return 0
        case .qrCodeInfo:
            return 1
        case .starsHistory:
            return 2
        case .ownValues:
            return 3
        case .help:
            return 4
        }
    }

    static func <(lhs: AstraMoneySettingsEntry, rhs: AstraMoneySettingsEntry) -> Bool {
        return lhs.stableId < rhs.stableId
    }

    func item(presentationData: ItemListPresentationData, arguments: Any) -> ListViewItem {
        let arguments = arguments as! AstraMoneySettingsArguments
        func row(_ title: String, icon: UIImage?, action: @escaping () -> Void) -> ListViewItem {
            return ItemListDisclosureItem(presentationData: presentationData, systemStyle: .glass, icon: icon, title: title, label: "", sectionId: self.section, style: .blocks, action: action)
        }
        switch self {
        case let .qrCode(title):
            return row(title, icon: PresentationResourcesSettings.ton, action: arguments.openQrCode)
        case let .qrCodeInfo(text):
            return ItemListTextItem(presentationData: presentationData, text: .plain(text), sectionId: self.section)
        case let .starsHistory(title):
            return row(title, icon: PresentationResourcesSettings.stars, action: arguments.openStarsHistory)
        case let .ownValues(title):
            return row(title, icon: PresentationResourcesSettings.premiumGift, action: arguments.openOwnValues)
        case let .help(title):
            return row(title, icon: PresentationResourcesSettings.support, action: arguments.openHelp)
        }
    }
}

/// The account's own QR code, on Telegram's screen for it. Play Gram is sent to a person, not to an address, so the code
/// leads to the profile. Without a username it is Telegram's temporary one: the lasting one would show the phone number.
private func astraOpenOwnQrCode(context: AccountContext) {
    let _ = (context.engine.data.get(TelegramEngine.EngineData.Item.Peer.Peer(id: context.account.peerId))
    |> deliverOnMainQueue).start(next: { peer in
        guard let peer, let top = (context.sharedContext.mainWindow?.viewController as? NavigationController)?.viewControllers.last as? ViewController else {
            return
        }
        top.present(context.sharedContext.makeChatQrCodeScreen(context: context, peer: peer, threadId: nil, temporary: (peer.addressName ?? "").isEmpty), in: .window(.root))
    })
}

/// AstraGram: the Money screen's settings, where Telegram's wallet has its own.
func astraMoneySettingsController(context: AccountContext) -> ViewController {
    var pushImpl: ((ViewController) -> Void)?
    let arguments = AstraMoneySettingsArguments(openQrCode: {
        astraOpenOwnQrCode(context: context)
    }, openHelp: {
        astraShowGramHelp(context: context)
    }, openStarsHistory: {
        pushImpl?(astraStarsHistoryController(context: context))
    }, openOwnValues: {
        pushImpl?(astraOwnProfileController(context: context))
    })
    let signal = context.sharedContext.presentationData
    |> deliverOnMainQueue
    |> map { presentationData -> (ItemListControllerState, (ItemListNodeState, Any)) in
        let strings = AstraStrings(presentationData.strings)
        let entries: [AstraMoneySettingsEntry] = [
            .qrCode(title: strings.moneyQrCode),
            .qrCodeInfo(text: strings.moneyQrCodeText),
            .starsHistory(title: strings.starsHistory),
            .ownValues(title: strings.ownProfileTitle),
            .help(title: strings.moneyHelp)
        ]
        let listPresentationData = ItemListPresentationData(presentationData)
        let controllerState = ItemListControllerState(presentationData: listPresentationData, title: .text(presentationData.strings.Settings_Title), leftNavigationButton: nil, rightNavigationButton: nil, backNavigationButton: ItemListBackButton(title: presentationData.strings.Common_Back))
        let listState = ItemListNodeState(presentationData: listPresentationData, entries: entries, style: .blocks, animateChanges: false)
        return (controllerState, (listState, arguments))
    }
    let controller = ItemListController(context: context, state: signal)
    pushImpl = { [weak controller] c in
        controller?.push(c)
    }
    return controller
}
