import Foundation
import UIKit
import Display
import SwiftSignalKit
import TelegramCore
import AccountContext
import UndoUI

/// Adds to the account's own Stars the way Telegram sells its own: the same screen with the same packs, then confetti.
/// `requiredStars` is the price of what led here, if anything did. Telegram's balance and the App Store are not touched.
public func astraTopUpStars(context: AccountContext, requiredStars: Int64? = nil, completion: @escaping () -> Void = {}) {
    guard let starsContext = context.starsContext else {
        astraEditOwnStars(context: context)
        return
    }
    let accountPeerId = context.account.peerId
    let purpose: StarsPurchasePurpose = requiredStars.flatMap { .topUp(requiredStars: $0, purpose: nil) } ?? .generic
    let controller = context.sharedContext.makeStarsPurchaseScreen(
        context: context,
        starsContext: starsContext,
        options: [AstraStarsTopUp(balance: AstraVisualStars.balance(accountPeerId: accountPeerId))],
        purpose: purpose,
        targetPeerId: nil,
        customTheme: nil,
        completion: { stars in
            let previous = AstraVisualStars.balance(accountPeerId: accountPeerId)
            let updated = min(AstraOwnProfile.maxStars, previous + stars)
            AstraOwnProfile.update(accountPeerId: accountPeerId, { $0.stars = updated })
            AstraStarsHistory.noteBalance(from: previous, to: updated, date: Int32(Date().timeIntervalSince1970), accountPeerId: accountPeerId)
            // Telegram's words for bought Stars.
            let presentationData = context.sharedContext.currentPresentationData.with { $0 }
            let strings = presentationData.strings
            context.sharedContext.mainWindow?.present(UndoOverlayController(
                presentationData: presentationData,
                content: .universal(
                    animation: "StarsBuy",
                    scale: 0.066,
                    colors: [:],
                    title: strings.Stars_Intro_PurchasedTitle,
                    text: strings.Stars_Intro_PurchasedText(strings.Stars_Intro_PurchasedText_Stars(Int32(clamping: updated - previous))).string,
                    customUndoText: nil,
                    timeout: nil
                ),
                elevatedLayout: false,
                action: { _ in return true }
            ), on: .root, blockInteraction: false, completion: {})
            completion()
        }
    )
    context.sharedContext.mainWindow?.viewController?.view.endEditing(true)
    (context.sharedContext.mainWindow?.viewController as? NavigationController)?.pushViewController(controller)
}
