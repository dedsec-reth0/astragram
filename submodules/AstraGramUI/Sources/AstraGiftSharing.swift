import Foundation
import UIKit
import Display
import SwiftSignalKit
import TelegramCore
import TelegramPresentationData
import AccountContext
import UndoUI
import ComponentFlow
import AlertComponent
import AlertTransferHeaderComponent
import AvatarComponent
import GiftItemComponent

private func astraTopController(_ context: AccountContext) -> ViewController? {
    return (context.sharedContext.mainWindow?.viewController as? NavigationController)?.viewControllers.last as? ViewController
}

/// The upgraded gift as it is now: its screen may have upgraded it or changed its number.
private func astraUniqueGift(context: AccountContext, ref: String, found: @escaping (StarGift.UniqueGift) -> Void) {
    let _ = (astraGiftItem(context: context, peerId: context.account.peerId, ref: ref)
    |> deliverOnMainQueue).start(next: { item in
        if let item, case let .unique(gift) = item.gift {
            found(gift)
        } else {
            astraToast(context: context, AstraStrings(context.sharedContext.currentPresentationData.with { $0 }.strings).giftNotReady)
        }
    })
}

/// "Share" of an upgraded AstraGram gift, on Telegram's share screen. Telegram shares a t.me/nft page; these gifts have
/// none, so a text goes that says whose gift it is, with the link to the owner's profile where they have a username.
func astraShareGift(context: AccountContext, ref: String) {
    astraGiftText(context: context, ref: ref, found: { text in
        let presentationData = context.sharedContext.currentPresentationData.with { $0 }
        let controller = context.sharedContext.makeShareScreen(context: context, params: ShareControllerParams(
            subject: .text(text),
            actionCompleted: {
                astraToast(context: context, presentationData.strings.Conversation_TextCopied)
            },
            enqueued: { peerIds, _ in
                astraSharedToast(context: context, peerIds: peerIds)
            }
        ))
        astraTopController(context)?.present(controller, in: .window(.root))
    })
}

/// "Copy Link" of an upgraded AstraGram gift: what sharing it would send.
func astraCopyGiftLink(context: AccountContext, ref: String) {
    astraGiftText(context: context, ref: ref, found: { text in
        UIPasteboard.general.string = text
        let presentationData = context.sharedContext.currentPresentationData.with { $0 }
        context.sharedContext.mainWindow?.present(UndoOverlayController(presentationData: presentationData, content: .linkCopied(title: nil, text: presentationData.strings.Conversation_LinkCopied), elevatedLayout: false, action: { _ in return false }), on: .root, blockInteraction: false, completion: {})
    })
}

private func astraGiftText(context: AccountContext, ref: String, found: @escaping (String) -> Void) {
    astraUniqueGift(context: context, ref: ref, found: { gift in
        let _ = (context.engine.data.get(TelegramEngine.EngineData.Item.Peer.Peer(id: context.account.peerId))
        |> deliverOnMainQueue).start(next: { account in
            let presentationData = context.sharedContext.currentPresentationData.with { $0 }
            var text = AstraStrings(presentationData.strings).giftShareText("\(gift.title) #\(gift.number)")
            // Telegram's username, never a made-up one: that could be somebody else's.
            if let username = account?.addressName, !username.isEmpty {
                text += "\nhttps://t.me/\(username)"
            }
            found(text)
        })
    })
}

/// Telegram's toast after sharing: whom it went to. A tap on it opens Saved Messages when it went there.
private func astraSharedToast(context: AccountContext, peerIds: [EnginePeer.Id]) {
    let _ = (context.engine.data.get(EngineDataList(peerIds.map(TelegramEngine.EngineData.Item.Peer.Peer.init(id:))))
    |> deliverOnMainQueue).start(next: { peers in
        let peers = peers.compactMap { $0 }
        guard let first = peers.first else {
            return
        }
        let presentationData = context.sharedContext.currentPresentationData.with { $0 }
        let strings = presentationData.strings
        func name(_ peer: EnginePeer) -> String {
            return (peer.id == context.account.peerId ? strings.DialogList_SavedMessages : peer.displayTitle(strings: strings, displayOrder: presentationData.nameDisplayOrder)).replacingOccurrences(of: "**", with: "")
        }
        let isSaved = peers.count == 1 && first.id == context.account.peerId
        let text: String
        if isSaved {
            text = strings.Conversation_ForwardTooltip_SavedMessages_One
        } else if peers.count == 1 {
            text = strings.Conversation_ForwardTooltip_Chat_One(name(first)).string
        } else if peers.count == 2 {
            text = strings.Conversation_ForwardTooltip_TwoChats_One(name(first), name(peers[1])).string
        } else {
            text = strings.Conversation_ForwardTooltip_ManyChats_One(name(first), "\(peers.count - 1)").string
        }
        context.sharedContext.mainWindow?.present(UndoOverlayController(presentationData: presentationData, content: .forward(savedMessages: isSaved, text: text), elevatedLayout: false, action: { action in
            if isSaved, action == .info, let navigationController = context.sharedContext.mainWindow?.viewController as? NavigationController {
                context.sharedContext.navigateToChatController(NavigateToChatControllerParams(navigationController: navigationController, context: context, chatLocation: .peer(first), subject: nil, keepStack: .always))
            }
            return false
        }), on: .root, blockInteraction: false, completion: {})
    })
}

// MARK: - The chat theme

private extension UIColor {
    /// The same hue, no darker, no lighter and no duller than asked.
    func astraLimited(minBrightness: CGFloat = 0.0, maxBrightness: CGFloat = 1.0, minSaturation: CGFloat = 0.0) -> UIColor {
        let hsb = self.hsb
        // A gray backdrop stays gray.
        let saturation = hsb.s < 0.08 ? hsb.s : max(hsb.s, minSaturation)
        return UIColor(hue: hsb.h, saturation: saturation, brightness: min(max(hsb.b, minBrightness), maxBrightness), alpha: 1.0)
    }
}

/// The gift's theme for day and night in its backdrop's colors. Telegram makes these on its server for its own gifts.
private func astraGiftTheme(gift: StarGift.UniqueGift, slug: String) -> ChatTheme? {
    var colors: (inner: UIColor, outer: UIColor)?
    for attribute in gift.attributes {
        if case let .backdrop(_, _, innerColor, outerColor, _, _, _) = attribute {
            colors = (UIColor(rgb: UInt32(bitPattern: innerColor)), UIColor(rgb: UInt32(bitPattern: outerColor)))
        }
    }
    guard let (inner, outer) = colors else {
        return nil
    }
    let white = UIColor.white
    let day = TelegramThemeSettings(
        baseTheme: .classic,
        accentColor: outer.astraLimited(maxBrightness: 0.6, minSaturation: 0.5).rgb,
        outgoingAccentColor: outer.astraLimited(maxBrightness: 0.5, minSaturation: 0.5).rgb,
        messageColors: [inner.mixedWith(white, alpha: 0.78).rgb],
        animateMessageColors: false,
        wallpaper: defaultBuiltinWallpaper(data: .default, colors: [
            inner.mixedWith(white, alpha: 0.35).rgb,
            outer.mixedWith(white, alpha: 0.45).rgb,
            inner.mixedWith(white, alpha: 0.55).rgb,
            outer.mixedWith(white, alpha: 0.3).rgb
        ])
    )
    let night = TelegramThemeSettings(
        baseTheme: .night,
        // A black gift's links stay readable, its messages differ from the other side's and its pattern shows.
        accentColor: inner.astraLimited(minBrightness: 0.65).mixedWith(white, alpha: 0.35).rgb,
        outgoingAccentColor: nil,
        messageColors: [inner.astraLimited(minBrightness: 0.36, maxBrightness: 0.4).rgb, outer.astraLimited(minBrightness: 0.3, maxBrightness: 0.36).rgb],
        animateMessageColors: false,
        wallpaper: defaultBuiltinWallpaper(data: .default, colors: [
            inner.astraLimited(minBrightness: 0.45, maxBrightness: 0.7).rgb,
            outer.astraLimited(minBrightness: 0.45, maxBrightness: 0.6).rgb,
            inner.astraLimited(minBrightness: 0.45, maxBrightness: 0.55).rgb,
            outer.astraLimited(minBrightness: 0.45, maxBrightness: 0.7).rgb
        ], intensity: -35)
    )
    return .gift(.unique(gift.astraForCraft(slug: slug, chancePermille: nil)), [day, night])
}

/// Telegram's question when the gift is the theme of another chat already.
private func astraConfirmGiftThemeMove(context: AccountContext, gift: StarGift.UniqueGift, previousPeer: EnginePeer, confirmed: @escaping () -> Void) {
    let presentationData = context.sharedContext.currentPresentationData.with { $0 }
    let strings = presentationData.strings
    let controller = AlertScreen(
        context: context,
        content: [
            AnyComponentWithIdentity(id: "header", component: AnyComponent(AlertTransferHeaderComponent(
                fromComponent: AnyComponentWithIdentity(id: "gift", component: AnyComponent(GiftItemComponent(
                    context: context,
                    theme: presentationData.theme,
                    strings: strings,
                    peer: nil,
                    subject: .uniqueGift(gift: gift, price: nil),
                    mode: .thumbnail
                ))),
                toComponent: AnyComponentWithIdentity(id: "user", component: AnyComponent(AvatarComponent(
                    context: context,
                    theme: presentationData.theme,
                    peer: previousPeer
                ))),
                type: .take
            ))),
            AnyComponentWithIdentity(id: "text", component: AnyComponent(AlertTextComponent(content: .plain(strings.Conversation_Theme_GiftTransfer_Text(previousPeer.compactDisplayTitle).string))))
        ],
        actions: [
            .init(title: strings.Common_Cancel),
            .init(title: strings.Conversation_Theme_GiftTransfer_Proceed, type: .default, action: confirmed)
        ]
    )
    context.sharedContext.mainWindow?.present(controller, on: .root, blockInteraction: false, completion: {})
}

/// "Set as Theme" of an upgraded AstraGram gift: picks a chat, as Telegram does, and colors it on this device only.
func astraSetGiftTheme(context: AccountContext, ref: String, push: @escaping (ViewController) -> Void) {
    let accountPeerId = context.account.peerId
    astraUniqueGift(context: context, ref: ref, found: { gift in
        guard let theme = astraGiftTheme(gift: gift, slug: AstraChatTheme.slug(ref: ref, number: gift.number)) else {
            return
        }
        let picker = context.sharedContext.makePeerSelectionController(PeerSelectionControllerParams(context: context, filter: [.excludeRecent, .doNotSearchMessages], requestPeerType: [.user(.init(isBot: false, isPremium: nil))], hasContactSelector: false, hasCreation: false))
        picker.peerSelected = { [weak picker] peer, _ in
            guard case .user = peer, peer.id != accountPeerId else {
                picker?.dismiss()
                return
            }
            let previous = AstraChatTheme.chats(ref: ref, except: peer.id, accountPeerId: accountPeerId)
            let apply: () -> Void = {
                let _ = (context.engine.data.get(TelegramEngine.EngineData.Item.Peer.Wallpaper(id: peer.id))
                |> deliverOnMainQueue).start(next: { wallpaper in
                    for id in previous {
                        AstraChatTheme.remove(peerId: id, accountPeerId: accountPeerId)
                    }
                    AstraChatTheme.set(theme, over: wallpaper, peerId: peer.id, accountPeerId: accountPeerId)
                    picker?.dismiss()
                    if let navigationController = context.sharedContext.mainWindow?.viewController as? NavigationController {
                        context.sharedContext.navigateToChatController(NavigateToChatControllerParams(navigationController: navigationController, context: context, chatLocation: .peer(peer), subject: nil, keepStack: .always))
                    }
                    AstraHaptics.success()
                })
            }
            guard let previousId = previous.first else {
                apply()
                return
            }
            let _ = (context.engine.data.get(TelegramEngine.EngineData.Item.Peer.Peer(id: previousId))
            |> deliverOnMainQueue).start(next: { previousPeer in
                guard let previousPeer else {
                    apply()
                    return
                }
                astraConfirmGiftThemeMove(context: context, gift: gift, previousPeer: previousPeer, confirmed: apply)
            })
        }
        push(picker)
    })
}
