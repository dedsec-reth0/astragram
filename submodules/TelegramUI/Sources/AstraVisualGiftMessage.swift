import Foundation
import Display
import TelegramCore
import AccountContext
import GiftViewScreen
import AstraGramUI

/// AstraGram: the screen of a visual gift from its chat message: Telegram's gift screen with the giver and the date, and
/// no purchase, conversion or display buttons (a visual gift has none of these). Its giver can take the gift back from
/// the "…" menu.
func astraOpenVisualGiftMessage(context: AccountContext, gift: StarGift.Gift, giver: EnginePeer?, ownerId: EnginePeer.Id, date: Int32, push: @escaping (ViewController) -> Void) {
    // One's own gift that is still on the profile opens as there, with all it can do.
    if ownerId == context.account.peerId, let openOwn = AstraGiftScreen.openOwn, let ref = AstraVisualGifts.receivedGiftRef(accountPeerId: ownerId, from: giver?.id, gift: gift.id, date: date) {
        openOwn(context, ref, push)
        return
    }
    let item = ProfileGiftsContext.State.StarGift(
        gift: .generic(gift),
        reference: nil,
        fromPeer: giver,
        date: date,
        text: nil,
        entities: nil,
        nameHidden: giver == nil,
        savedToProfile: true,
        pinnedToTop: false,
        convertStars: nil,
        canUpgrade: false,
        canExportDate: nil,
        upgradeStars: nil,
        transferStars: nil,
        canTransferDate: nil,
        canResaleDate: nil,
        collectionIds: nil,
        prepaidUpgradeHash: nil,
        upgradeSeparate: false,
        dropOriginalDetailsStars: nil,
        number: nil,
        isRefunded: false,
        canCraftAt: nil
    )
    let isRussian = context.sharedContext.currentPresentationData.with { $0 }.strings.baseLanguageCode.astraUsesRussianTexts
    let controller = GiftViewScreen(
        context: context,
        subject: .profileGift(ownerId, item),
        customAction: GiftViewScreen.CustomAction(title: ownerId == context.account.peerId ? (isRussian ? "Подарок AstraGram — понятно" : "AstraGram Gift — OK") : context.sharedContext.currentPresentationData.with { $0 }.strings.Common_OK, action: {}, menu: astraGiftMessageMenu(context: context, peerId: ownerId, gift: gift.id, date: date).map {
            GiftViewScreen.CustomAction.MenuItem(title: $0.title, icon: $0.icon, isDestructive: $0.isDestructive, action: $0.action)
        })
    )
    push(controller)
}
