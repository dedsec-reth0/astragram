import Foundation
import UIKit
import Display
import SwiftSignalKit
import TelegramCore
import AccountContext
import PremiumUI
import GiftViewScreen
import ProfileLevelInfoScreen
import ProfileModel
import PeerWalletScreen
import PeerInfoVisualMediaPaneNode
import WalletSendScreen
import AstraGramUI

/// The header's taps (report I §6): the level badge's sheet, the name badge's Premium intro (an emoji status's with its
/// pack) and a collectible status's gift. Ported from today's header actions, `displayPremiumIntro` and
/// `openUniqueGift`.
final class ProfileHeaderTapHandler: ProfileActionHandler {
    private let environment: ProfileActionEnvironment
    /// Today's 1 s debounce on the Premium intro.
    private var lastPremiumIntroTimestamp: Double?

    init(environment: ProfileActionEnvironment) {
        self.environment = environment
    }

    func perform(_ action: ProfileAction, source: ProfileActionSource) -> Bool {
        switch action {
        case let .astraRow(id):
            if let data = self.environment.data, let peer = data.peer {
                let isMyProfile = peer.id == self.environment.context.account.peerId
                astraProfileRows(context: self.environment.context, presentationData: self.environment.presentationData, peer: peer, cachedData: data.cachedData as? CachedUserData, isMyProfile: isMyProfile).first(where: { $0.id == id })?.action?()
            }
        case .openHiddenStatusIntro:
            self.openHiddenStatusIntro()
        case .openWallet:
            var sourceView: UIView?
            if case let .row(_, view) = source {
                sourceView = view
            }
            self.openWallet(sourceView: sourceView)
        case .openLevelInfo:
            self.openLevelInfo()
        case let .openPremiumIntro(emojiStatusFileId, overPhoto):
            var sourceView: UIView?
            if case let .row(_, view) = source {
                sourceView = view
            }
            self.openPremiumIntro(emojiStatusFileId: emojiStatusFileId, overPhoto: overPhoto, sourceView: sourceView)
        case let .openUniqueGift(slug) where slug.isEmpty:
            // AstraGram: an AstraGram gift has no page of its own. The one worn (the badge's tap) opens its screen.
            if case .row = source, let peerId = self.environment.peerId(for: .user) {
                astraOpenWornGift(context: self.environment.context, peerId: peerId, push: { [weak environment = self.environment] controller in
                    environment?.push(controller)
                })
            }
        case let .openUniqueGift(slug) where slug.hasPrefix("astra:"):
            // AstraGram: an AstraGram gift on an orbit opens its screen. It opens at once or not at all: a gift just
            // removed must not open later.
            if let peerId = self.environment.peerId(for: .user), let giftsContext = self.environment.data?.profileGiftsContext {
                let context = self.environment.context
                let _ = (profileAstraOrbitGift(context: context, giftsContext: giftsContext, peerId: peerId, id: slug)
                |> timeout(3.0, queue: Queue.mainQueue(), alternate: .complete())
                |> deliverOnMainQueue).startStandalone(next: { [weak environment = self.environment] item in
                    astraOpenProfileGift(context: context, peerId: peerId, item: item, push: { controller in
                        environment?.push(controller)
                    })
                })
            }
        case let .openUniqueGift(slug):
            self.openUniqueGift(slug: slug)
        default:
            return false
        }
        return true
    }

    /// "when?": today's last-seen Premium explainer (`makePremiumPrivacyControllerController(.presence)`).
    private func openHiddenStatusIntro() {
        let environment = self.environment
        guard let peer = environment.userPeer else {
            return
        }
        environment.push(environment.context.sharedContext.makePremiumPrivacyControllerController(context: environment.context, subject: .presence, peerId: peer.id))
    }

    /// Balance: the user's wallet, animating in from the pill; its Send opens the wallet's send screen, as today's.
    private func openWallet(sourceView: UIView?) {
        let environment = self.environment
        let context = environment.context
        guard let peer = environment.userPeer else {
            return
        }
        // AstraGram: one's own balance opens its card, as on the usual profile; its button opens Money.
        if peer.id == context.account.peerId, let balance = AstraOwnProfile.values(accountPeerId: peer.id).wallet {
            let showsMark = AstraOwnProfile.showsMark(isOwn: true)
            let visual = PeerWalletScreen.AstraVisual(balance: balance, name: showsMark ? AstraOwnProfile.mark : "", text: showsMark ? AstraStrings(environment.presentationData.strings).visualWalletNotice : "", placed: astraCardPlacedGifts(context: context, peerId: peer.id))
            environment.push(PeerWalletScreen(context: context, updatedPresentationData: environment.updatedPresentationData, peer: peer, card: nil, astraVisual: visual, sourceView: sourceView, sendMoney: { peerWalletScreen in
                peerWalletScreen.openScreen(astraMoneyController(context: context))
            }))
            return
        }
        let card = (environment.data?.cachedData as? CachedUserData)?.walletCard
        // AstraGram: a balance somebody drew on their own profile opens a card that says so.
        var astraVisual: PeerWalletScreen.AstraVisual?
        if !profileShowsWalletBalance(balanceNano: card.map { $0.balance + max(0, environment.data?.walletStaked ?? $0.stakedBalance ?? 0) }), let balance = AstraOwnProfile.drawn(peerId: peer.id, accountPeerId: context.account.peerId).wallet {
            let strings = AstraStrings(environment.presentationData.strings)
            astraVisual = PeerWalletScreen.AstraVisual(balance: balance, name: AstraOwnProfile.showsMark(isOwn: false) ? "\(AstraOwnProfile.mark) \(strings.visualWord.uppercased())" : "", text: strings.visualWalletExplanation, placed: astraCardPlacedGifts(context: context, peerId: peer.id))
        }
        let screen = PeerWalletScreen(context: context, updatedPresentationData: environment.updatedPresentationData, peer: peer, card: card, astraVisual: astraVisual, sourceView: sourceView, sendMoney: { [weak environment] peerWalletScreen in
            guard let environment, let walletContext = context.walletContext else {
                return
            }
            let sendController = WalletSendScreen(context: context, updatedPresentationData: environment.updatedPresentationData, useDefaultAccent: false, peer: peer, walletContext: walletContext, allowOpenRecipientChat: false, completed: { [weak environment] in
                guard let navigationController = environment?.navigationController else {
                    return
                }
                context.sharedContext.navigateToChatController(NavigateToChatControllerParams(navigationController: navigationController, context: context, chatLocation: .peer(peer), keepStack: .default, useExisting: true, completion: { chatController in
                    chatController.scrollToEndOfHistory()
                }))
            })
            sendController.navigationPresentation = .modal
            peerWalletScreen.openScreen(sendController)
        })
        environment.push(screen)
    }

    private func openLevelInfo() {
        let environment = self.environment
        // AstraGram: one's own rating opens the same card, which says where it came from.
        if let peer = environment.userPeer, peer.id == environment.context.account.peerId, let level = AstraOwnProfile.values(accountPeerId: peer.id).rating {
            let realLevel = (environment.data?.cachedData as? CachedUserData)?.starRating?.level
            let note = (AstraOwnProfile.showsMark(isOwn: true) ? "\(AstraOwnProfile.mark) " : "") + AstraStrings(environment.presentationData.strings).customRatingExplanation(isOwn: true, realLevel: realLevel)
            environment.push(ProfileLevelInfoScreen(context: environment.context, peer: peer, starRating: AstraOwnProfile.starRating(level: level, progress: AstraOwnProfile.ratingProgress(accountPeerId: peer.id)), pendingStarRating: nil, customTheme: environment.presentationData.theme, astraNote: note))
            return
        }
        // AstraGram: another person's own rating, as on the usual profile: the card says they set it themselves.
        if let peer = environment.userPeer, peer.id != environment.context.account.peerId, let level = AstraOwnProfile.rating(peerId: peer.id, accountPeerId: environment.context.account.peerId) {
            let realLevel = (environment.data?.cachedData as? CachedUserData)?.starRating?.level
            let note = (AstraOwnProfile.showsMark(isOwn: false) ? "\(AstraOwnProfile.mark) " : "") + AstraStrings(environment.presentationData.strings).customRatingExplanation(isOwn: false, realLevel: realLevel)
            environment.push(ProfileLevelInfoScreen(context: environment.context, peer: peer, starRating: AstraOwnProfile.starRating(level: level, progress: nil), pendingStarRating: nil, customTheme: environment.presentationData.theme, astraNote: note))
            return
        }
        guard let peer = environment.userPeer, let cachedUserData = environment.data?.cachedData as? CachedUserData, let starRating = cachedUserData.starRating else {
            return
        }
        environment.push(ProfileLevelInfoScreen(context: environment.context, peer: peer, starRating: starRating, pendingStarRating: cachedUserData.pendingStarRating, customTheme: environment.presentationData.theme))
    }

    /// The Premium intro, from the emoji status the header shows (with its pack, resolved first) or the Premium badge.
    private func openPremiumIntro(emojiStatusFileId: Int64?, overPhoto: Bool, sourceView: UIView?) {
        let environment = self.environment
        let context = environment.context
        guard let peer = environment.userPeer else {
            return
        }
        let now = CACurrentMediaTime()
        if let lastPremiumIntroTimestamp, now < lastPremiumIntroTimestamp + 1.0 {
            return
        }
        self.lastPremiumIntroTimestamp = now
        guard !PremiumConfiguration.with(appConfiguration: context.currentAppConfiguration.with { $0 }).isPremiumDisabled else {
            return
        }

        let premiumSource: Signal<PremiumSource, NoError>
        if let fileId = emojiStatusFileId {
            premiumSource = context.engine.stickers.resolveInlineStickers(fileIds: [fileId])
            |> mapToSignal { files -> Signal<(TelegramMediaFile, LoadedStickerPack)?, NoError> in
                guard let file = files[fileId] else {
                    return .single(nil)
                }
                return context.engine.stickers.customEmojiPack(file: file)
                |> map { pack -> (TelegramMediaFile, LoadedStickerPack)? in
                    if let pack, case let .result(_, items, _) = pack {
                        return items.first.flatMap { ($0.file._parse(), pack) }
                    }
                    return nil
                }
            }
            |> take(1)
            |> map { fileAndPack -> PremiumSource in
                return .emojiStatus(peer.id, fileId, fileAndPack?.0, fileAndPack?.1)
            }
        } else {
            premiumSource = .single(.profile(peer.id))
        }
        let _ = (premiumSource
        |> deliverOnMainQueue).startStandalone(next: { [weak environment] source in
            guard let environment, let controller = environment.controller else {
                return
            }
            let introController = PremiumIntroScreen(context: context, source: source)
            introController.sourceView = sourceView
            introController.containerView = controller.navigationController?.view
            introController.animationColor = overPhoto ? .white : environment.presentationData.theme.list.itemAccentColor
            environment.push(introController)
        })
    }

    /// The gift from the profile's gifts, else its t.me/nft page.
    private func openUniqueGift(slug: String) {
        let environment = self.environment
        let context = environment.context
        guard let peerId = environment.peerId(for: .user) else {
            return
        }
        if let profileGifts = environment.data?.profileGiftsContext, let state = profileGifts.currentState {
            for gift in state.gifts {
                guard case let .unique(uniqueGift) = gift.gift, uniqueGift.slug == slug else {
                    continue
                }
                let giftController = GiftViewScreen(
                    context: context,
                    subject: .profileGift(peerId, gift),
                    profileGiftsContext: profileGifts,
                    updateSavedToProfile: { [weak profileGifts] reference, added in
                        profileGifts?.updateStarGiftAddedToProfile(reference: reference, added: added)
                    },
                    convertToStars: { [weak profileGifts] reference in
                        profileGifts?.convertStarGift(reference: reference)
                    },
                    dropOriginalDetails: { [weak profileGifts] reference in
                        return profileGifts?.dropOriginalDetails(reference: reference) ?? .complete()
                    },
                    transferGift: { [weak profileGifts] prepaid, reference, peerId in
                        return profileGifts?.transferStarGift(prepaid: prepaid, reference: reference, peerId: peerId) ?? .complete()
                    },
                    upgradeGift: { [weak profileGifts] formId, reference, keepOriginalInfo in
                        return profileGifts?.upgradeStarGift(formId: formId, reference: reference, keepOriginalInfo: keepOriginalInfo) ?? .never()
                    },
                    buyGift: { [weak profileGifts] slug, peerId, price, hideName, text, entities in
                        return profileGifts?.buyStarGift(slug: slug, peerId: peerId, price: price, hideName: hideName, text: text, entities: entities) ?? .never()
                    },
                    shareStory: { [weak environment] uniqueGift in
                        // The screen presenting: the profile, or another host (Settings v2).
                        guard let environment, let controller = environment.viewController else {
                            return
                        }
                        Queue.mainQueue().after(0.15) {
                            controller.push(context.sharedContext.makeStorySharingScreen(context: context, subject: .gift(uniqueGift), parentController: controller))
                        }
                    }
                )
                environment.push(giftController)
                return
            }
        }
        context.sharedContext.openExternalUrl(context: context, urlContext: .generic, url: "https://t.me/nft/\(slug)", forceExternal: false, presentationData: environment.presentationData, navigationController: environment.navigationController, dismissInput: { [weak environment] in
            environment?.viewController?.view.endEditing(true)
        })
    }
}
