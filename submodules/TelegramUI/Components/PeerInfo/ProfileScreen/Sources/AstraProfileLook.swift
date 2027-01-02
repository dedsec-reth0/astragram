import Foundation
import UIKit
import Display
import TelegramCore
import AccountContext
import AstraGramUI
import EmojiStatusComponent
import ProfileModel
import ProfileMotion

/// AstraGram Plus's look of `peer`, where a profile may show it.
func astraPlusShownLook(peer: EnginePeer, context: AccountContext) -> AstraPlusLook? {
    if peer.isScam || peer.isFake {
        return nil
    }
    return AstraPlus.look(peerId: peer.id, accountPeerId: context.account.peerId)
}

/// The peer as the header's colours and pattern see it: a Plus background stands in for a worn collectible's.
func astraPlusCoverPeer(_ peer: EnginePeer, context: AccountContext, isShown: Bool) -> EnginePeer {
    guard isShown, case let .user(user) = peer, let colors = astraPlusShownLook(peer: peer, context: context)?.backgroundColors else {
        return peer
    }
    var patternFileId = peer.profileBackgroundEmojiId ?? 0
    if let status = peer.emojiStatus, case let .starGift(_, _, _, _, wornPatternFileId, _, _, _, _) = status.content {
        patternFileId = wornPatternFileId
    }
    func value(_ color: UIColor) -> Int32 {
        return Int32(bitPattern: color.rgb)
    }
    let outer = UIColor(rgb: colors.outer)
    return .user(user.withUpdatedEmojiStatus(PeerEmojiStatus(content: .starGift(id: 0, fileId: 0, title: "", slug: "", patternFileId: patternFileId, innerColor: value(UIColor(rgb: colors.inner)), outerColor: value(outer), patternColor: value(outer.withMultipliedBrightnessBy(0.6)), textColor: value(.white)), expirationDate: nil)))
}

func astraOpenProfileBadge(_ badge: ProfileBadge, context: AccountContext, push: (ViewController) -> Void) {
    if case .astraPlus = badge {
        astraOpenPlusMark(context: context, push: push)
    }
}

extension ProfileSnapshot {
    /// The marks, the colours and the name of somebody who uses AstraGram or has AstraGram Plus.
    mutating func astraApply(context: AccountContext, peer: EnginePeer) {
        guard !self.isMediaOnly, case .user = peer, !peer.isScam, !peer.isFake else {
            return
        }
        if peer.id != context.account.peerId, AstraPlus.isOffered(accountPeerId: context.account.peerId) {
            self.moreMenu.astraOffersAsk = true
            self.moreMenu.astraOffersPlusGift = true
        }
        // The real wallet comes first on somebody else's profile.
        if peer.id != context.account.peerId, !profileShowsWalletBalance(balanceNano: self.walletBalanceNano), let balance = AstraOwnProfile.drawn(peerId: peer.id, accountPeerId: context.account.peerId).wallet {
            self.walletBalanceNano = balance
            self.astraBalanceIsDrawn = true
        }
        let look = astraPlusShownLook(peer: peer, context: context)
        if !peer.isVerified {
            if look?.hasBadge == true {
                self.badge = .astraPlus
            } else if peer.astraUsesAstraGram {
                self.badge = .astraGram
            }
        }
        if let colors = look?.backgroundColors {
            self.look = .colorful(ProfileBackdropColors(center: ProfileRGB(rgb24: Int32(bitPattern: colors.inner)), edge: ProfileRGB(rgb24: Int32(bitPattern: colors.outer)), text: nil))
        }
        self.astraNameFont = look?.layout?.fontStyle?.rawValue
        self.astraNameColors = look?.name
    }
}

extension ProfilePageCore {
    /// Where the owner's layout puts the avatar and the texts.
    func astraPlace(_ input: inout ProfileHeaderLayoutInput, snapshot: ProfileSnapshot, page: ProfilePageHeaderInput) {
        self.astraHeaderPlaces = nil
        guard let plusLayout = self.astraPlusLook?.layout, snapshot.group == nil, snapshot.channel == nil else {
            return
        }
        typealias M = ProfileHeaderMetrics
        let usual = profileHeaderLayout(input)
        let middle = page.bandMinX + page.bandWidth / 2.0
        let rooms = ProfileHeaderView.markRooms(snapshot)
        let nameWidth = ProfileHeaderView.titleWidth(snapshot, fontSize: ProfileCollapseMetrics.nameFontSize) + rooms.left + rooms.right
        let statusRoom: CGFloat = (input.hasLevel ? M.levelSize + M.levelGap : 0.0) + (input.statusBadgeSize.width > 0.0 ? input.statusBadgeSize.width + M.statusBadgeGap : 0.0)
        let statusWidth = input.statusWidth + statusRoom
        let avatarY = usual.avatarFrame.midY
        guard let places = AstraPlusHeaderPlaces(layout: plusLayout, minX: page.bandMinX, maxX: page.bandMinX + page.bandWidth, avatarY: avatarY, nameWidth: nameWidth, hasGifts: plusLayout.giftsStyle != .hidden && !(self.controller?.orbitGifts.isEmpty ?? true)) else {
            return
        }
        self.astraHeaderPlaces = places
        let isOneLine = input.nameLineCount == 1
        let nameScale = isOneLine ? places.nameScale : min(1.0, places.nameScale)
        let fit = places.fit(width: statusWidth)
        // The usual avatar is 20 points larger here than where these places were made, so the texts under it stand lower.
        let lower: CGFloat = places.isAvatarHidden ? 9.0 : 0.0
        input.astraPlaces = ProfileAstraPlaces(
            avatarShift: places.isAvatarHidden ? CGPoint() : CGPoint(x: places.avatarCenter.x - middle, y: places.avatarCenter.y - avatarY),
            avatarSize: places.isAvatarHidden ? M.avatarSize : 104.0,
            isAvatarHidden: places.isAvatarHidden,
            nameShift: CGPoint(x: places.centerX(width: min(nameWidth, usual.nameMaxWidth) * nameScale) - middle, y: places.nameY + lower - usual.nameCenterY),
            nameScale: nameScale,
            statusShift: CGPoint(x: places.centerX(width: statusWidth * fit) - middle, y: places.textY + lower - usual.statusCenterY),
            statusScale: fit
        )
    }

    /// The gifts the owner's layout shows.
    func astraShownGifts(_ gifts: [ProfileGiftOrbitsView.Gift]) -> [ProfileGiftOrbitsView.Gift] {
        switch self.astraPlusLook?.layout?.giftsStyle {
        case .hidden:
            return []
        case .one:
            return Array(gifts.prefix(1))
        default:
            return gifts
        }
    }

    func astraGiftPlaces(_ gifts: [ProfileGiftOrbitsView.Gift]) -> [String: ProfileGiftAstraPlace] {
        guard let style = self.astraPlusLook?.layout?.giftsStyle, let input = self.headerView.restGeometry else {
            return [:]
        }
        let avatarY = input.rowCenterY + ProfileHeaderMetrics.avatarCenterOffset
        guard let places = AstraPlusHeaderPlaces.gifts(style, places: self.astraHeaderPlaces, count: gifts.count, minX: input.bandMinX, maxX: input.bandMinX + input.bandWidth, avatarY: avatarY) else {
            return [:]
        }
        return Dictionary(zip(gifts, places).map { ($0.0.id, ProfileGiftAstraPlace(center: $0.1.center, radius: $0.1.radius)) }, uniquingKeysWith: { first, _ in first })
    }

    /// Plus's photo, clip or effect: over the header's colours and the pattern, under the gifts; it goes with the content.
    func applyAstraScene(input: ProfileCollapseInput, expand: CGFloat, pageScroll: CGFloat, isSearching: Bool, writer: ProfileMotionWriter) {
        guard let look = self.astraPlusLook, AstraPlusSceneView.isNeeded(for: look) else {
            if !writer.isRecording, let view = self.astraSceneView {
                self.astraSceneView = nil
                view.removeFromSuperview()
            }
            return
        }
        let header = input.header
        let bottom = header.buttonFrames.first.map { $0.minY - 8.0 } ?? (header.statusCenterY + 40.0)
        let stretch = max(0.0, -pageScroll)
        let frame = CGRect(x: 0.0, y: -stretch, width: self.pageScroller.bounds.width, height: bottom + stretch)
        let view: AstraPlusSceneView
        if let current = self.astraSceneView {
            view = current
        } else {
            guard !writer.isRecording else {
                return
            }
            view = AstraPlusSceneView(frame: frame)
            self.astraSceneView = view
        }
        let anchor: UIView = self.giftOrbits?.backContainer ?? self.pageContentView
        if !writer.isRecording, view.superview !== self.pageScroller.contentView {
            self.pageScroller.contentView.insertSubview(view, belowSubview: anchor)
        }
        writer.event {
            let isDark = self.presentationData?.theme.overallDarkAppearance ?? true
            var isOnDark = isDark
            if case .colorful = self.snapshot?.look ?? .standard {
                isOnDark = true
            }
            view.update(look: look, isOnDark: isOnDark)
        }
        writer.frame(view, frame)
        writer.alpha(view, self.isEditing || isSearching ? 0.0 : 1.0 - ProfileCurve.smooth(ProfileCurve.ramp(expand, 0.0, 0.5)))
        if !writer.isRecording, self.snapshot?.isMyProfile == true {
            AstraPlusSceneView.ownProfile = (CGSize(width: frame.width, height: bottom), header.avatarFrame)
        }
    }
}

/// Three taps on the own name open the menu of made-up values. The taps still reach what is under them.
final class AstraNameTapTarget: NSObject, UIGestureRecognizerDelegate {
    private weak var core: ProfilePageCore?

    init(core: ProfilePageCore) {
        self.core = core
    }

    func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer, shouldReceive touch: UITouch) -> Bool {
        guard let core = self.core, core.snapshot?.isMyProfile == true, !core.isEditing, !core.isSearching else {
            return false
        }
        let header = core.headerView
        let area = header.nameContainer.frame.union(header.statusContainer.frame).insetBy(dx: -24.0, dy: -6.0)
        return area.contains(touch.location(in: header))
    }

    func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer, shouldRecognizeSimultaneouslyWith otherGestureRecognizer: UIGestureRecognizer) -> Bool {
        return true
    }

    @objc func tapped(_ recognizer: UITapGestureRecognizer) {
        guard case .ended = recognizer.state, let context = self.core?.context, let navigationController = context.sharedContext.mainWindow?.viewController as? NavigationController else {
            return
        }
        AstraHaptics.toggle()
        navigationController.pushViewController(astraOwnProfileController(context: context))
    }
}

extension ProfilePageCore {
    /// A touched gift lends the header its pattern; the profile's colours stay.
    func astraGiftTouched(_ id: String?) {
        guard let id, let pattern = self.controller?.orbitGifts.first(where: { $0.id == id })?.pattern, self.headerPatternSpec != nil, self.astraTouchedPattern != pattern.fileId.id else {
            return
        }
        self.astraTouchedPattern = pattern.fileId.id
        self.host?.pageCoreOverPhotoChanged()
    }

    func wireAstraName(on view: UIView) {
        let target = AstraNameTapTarget(core: self)
        self.astraNameTapTarget = target
        let recognizer = UITapGestureRecognizer(target: target, action: #selector(AstraNameTapTarget.tapped(_:)))
        recognizer.numberOfTapsRequired = 3
        recognizer.cancelsTouchesInView = false
        recognizer.delegate = target
        view.addGestureRecognizer(recognizer)
        self.headerView.astraAvatarTap?.require(toFail: recognizer)
    }
}
