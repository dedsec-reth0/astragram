import Foundation
import UIKit
import Display
import SwiftSignalKit
import TelegramCore
import TelegramPresentationData
import AccountContext
import AppBundle
import ItemListUI
import ContextUI
import ComponentFlow
import MultilineTextComponent
import GiftItemComponent
import WalletCardComponent
import WalletContext
import WalletGiftStickerMediaComponent

/// The Money screen's collection: one's upgraded gifts as a grid, and the gifts put on the card.

// MARK: - The gifts

struct AstraMoneyGift: Equatable {
    let ref: String
    let item: ProfileGiftsContext.State.StarGift
    /// The price the user set, with AstraGram's name.
    let price: String?

    var unique: StarGift.UniqueGift? {
        if case let .unique(gift) = self.item.gift {
            return gift
        }
        return nil
    }
}

/// The user's own upgraded AstraGram gifts, in the order they were got.
func astraOwnMoneyGifts(context: AccountContext) -> Signal<[AstraMoneyGift], NoError> {
    let peerId = context.account.peerId
    return combineLatest(
        AstraVisualGifts.entriesSignal(accountPeerId: peerId, peerId: peerId),
        Signal<Void, NoError>.single(Void()) |> then(AstraOwnProfile.changes)
    )
    |> mapToSignal { entries, _ -> Signal<[AstraMoneyGift], NoError> in
        let entries = entries.filter { $0.meta.unique != nil }
        if entries.isEmpty {
            return .single([])
        }
        let givers = Set(entries.compactMap { entry in
            return entry.received.map { EnginePeer.Id(namespace: Namespaces.Peer.CloudUser, id: EnginePeer.Id.Id._internalFromInt64Value($0.from)) }
        })
        let peers: Signal<[EnginePeer.Id: EnginePeer?], NoError>
        if givers.isEmpty {
            peers = .single([:])
        } else {
            peers = context.engine.data.get(EngineDataMap(givers.map(TelegramEngine.EngineData.Item.Peer.Peer.init(id:))))
        }
        return combineLatest(
            AstraGiftCatalog.gifts(context: context),
            AstraVisualGifts.attributes(context: context, giftIds: Set(entries.map { $0.gift })),
            peers
        )
        |> map { catalog, attributes, peers -> [AstraMoneyGift] in
            var gifts: [Int64: StarGift.Gift] = [:]
            for case let .generic(gift) in catalog ?? [] {
                gifts[gift.id] = gift
            }
            let prices = AstraOwnProfile.values(accountPeerId: peerId).giftPrices ?? [:]
            return entries.compactMap { entry -> AstraMoneyGift? in
                guard let gift = gifts[entry.gift], let look = entry.meta.unique else {
                    return nil
                }
                guard let unique = AstraVisualGifts.uniqueGift(gift: gift, look: look, attributes: attributes[entry.gift] ?? [], ownerPeerId: peerId) else {
                    return nil
                }
                let giver = entry.received.flatMap { peers[EnginePeer.Id(namespace: Namespaces.Peer.CloudUser, id: EnginePeer.Id.Id._internalFromInt64Value($0.from))] ?? nil }
                return AstraMoneyGift(
                    ref: entry.ref,
                    item: AstraVisualGifts.item(gift: gift, entry: entry, fromPeer: giver, unique: unique),
                    price: prices[entry.ref].map { astraPriceText(context: context, $0) }
                )
            }
        }
    }
}

// MARK: - The gifts on the card

enum AstraCardGifts {
    static let limit = AstraCardGift.limit
    static let scales = AstraCardGift.scales

    private static let changed = ValuePromise<Int>(0, ignoreRepeated: false)
    private static var revision = 0

    static func list(accountPeerId: EnginePeer.Id) -> [AstraCardGift] {
        return AstraOwnProfile.cardGifts(accountPeerId: accountPeerId)
    }

    static func signal(accountPeerId: EnginePeer.Id) -> Signal<[AstraCardGift], NoError> {
        return AstraCardGifts.changed.get()
        |> map { _ in
            return AstraCardGifts.list(accountPeerId: accountPeerId)
        }
        |> distinctUntilChanged
    }

    /// Keeps the card on this device and, once the user is done moving, sends it for the others who see the balance.
    static func set(_ gifts: [AstraCardGift], context: AccountContext) {
        AstraOwnProfile.setCardGifts(gifts, accountPeerId: context.account.peerId)
        AstraCardGifts.changed.set(0)
        AstraCardGifts.revision += 1
        let revision = AstraCardGifts.revision
        Queue.mainQueue().after(2.0, {
            if revision == AstraCardGifts.revision {
                AstraVisualGifts.sendProfile(context: context)
            }
        })
    }

    static func forget(_ ref: String, accountPeerId: EnginePeer.Id) {
        let gifts = AstraCardGifts.list(accountPeerId: accountPeerId)
        if gifts.contains(where: { $0.ref == ref }) {
            AstraOwnProfile.setCardGifts(gifts.filter { $0.ref != ref }, accountPeerId: accountPeerId)
            AstraCardGifts.changed.set(0)
        }
    }

    /// The list with the gift on the card (on a free place), or nil when the card is full.
    static func adding(_ ref: String, isColor: Bool, to gifts: [AstraCardGift]) -> [AstraCardGift]? {
        var gifts = gifts
        if isColor {
            gifts = AstraCardGifts.withoutColor(gifts)
        }
        if let index = gifts.firstIndex(where: { $0.ref == ref }) {
            gifts[index].isColor = isColor || gifts[index].isColor
            return gifts
        }
        guard gifts.count < AstraCardGifts.limit else {
            return nil
        }
        // Clear of the balance, the QR code, the name and the link; the later places are for a full card.
        let row = AstraCardGift.rowY
        let places: [(x: Double, y: Double)] = [(0.50, row), (0.80, 0.18), (0.28, row), (0.62, 0.85), (0.12, row), (0.39, row), (0.78, 0.85), (0.64, 0.17), (0.20, row), (0.50, 0.17)]
        func distance(_ place: (x: Double, y: Double)) -> Double {
            return gifts.map { hypot($0.x - place.x, ($0.y - place.y) * 220.0 / 370.0) }.min() ?? 1.0
        }
        let best = places.first(where: { distance($0) > 0.18 }) ?? places.max(by: { distance($0) < distance($1) }) ?? (0.5, row)
        let angle = gifts.count % 2 == 0 ? 0.14 : -0.12
        gifts.append(AstraCardGift(ref: ref, x: best.x, y: best.y, angle: angle, scale: AstraCardGift.newScale, isColor: isColor))
        return gifts
    }

    static func withoutColor(_ gifts: [AstraCardGift]) -> [AstraCardGift] {
        return gifts.map { gift in
            var gift = gift
            gift.isColor = false
            return gift
        }
    }
}

/// The gifts on `peerId`'s balance card as their owner placed them, for the card a profile opens. Nil: another person's app
/// does not tell yet.
public func astraCardPlacedGifts(context: AccountContext, peerId: EnginePeer.Id) -> Signal<[AstraPlacedGift]?, NoError> {
    let accountPeerId = context.account.peerId
    if peerId == accountPeerId {
        return combineLatest(astraOwnMoneyGifts(context: context), AstraCardGifts.signal(accountPeerId: accountPeerId))
        |> map { gifts, placed -> [AstraPlacedGift]? in
            return placed.compactMap { place in
                return gifts.first(where: { $0.ref == place.ref })?.unique.map { AstraPlacedGift(place: place, gift: $0) }
            }
        }
        |> distinctUntilChanged
    }
    return combineLatest(
        AstraVisualGifts.entriesSignal(accountPeerId: accountPeerId, peerId: peerId),
        Signal<Void, NoError>.single(Void()) |> then(AstraOwnProfile.changes)
    )
    |> mapToSignal { entries, _ -> Signal<[AstraPlacedGift]?, NoError> in
        guard let card = AstraOwnProfile.drawn(peerId: peerId, accountPeerId: accountPeerId).card else {
            return .single(nil)
        }
        let found = card.compactMap { place -> (place: AstraCardGift, gift: Int64, look: AstraUniqueLook)? in
            guard let entry = entries.first(where: { $0.ref == place.ref }), !entry.meta.isHidden, let look = entry.meta.unique else {
                return nil
            }
            return (place, entry.gift, look)
        }
        if found.isEmpty {
            return .single([])
        }
        return combineLatest(
            AstraGiftCatalog.gifts(context: context),
            AstraVisualGifts.attributes(context: context, giftIds: Set(found.map { $0.gift }))
        )
        |> map { catalog, attributes -> [AstraPlacedGift]? in
            var gifts: [Int64: StarGift.Gift] = [:]
            for case let .generic(gift) in catalog ?? [] {
                gifts[gift.id] = gift
            }
            return found.compactMap { item -> AstraPlacedGift? in
                guard let gift = gifts[item.gift], let unique = AstraVisualGifts.uniqueGift(gift: gift, look: item.look, attributes: attributes[item.gift] ?? [], ownerPeerId: peerId) else {
                    return nil
                }
                return AstraPlacedGift(place: item.place, gift: unique)
            }
        }
    }
    |> distinctUntilChanged
}

/// "Apply Color" and "Add to Card" of a gift, as Telegram's wallet has them.
private func astraCardMenuItems(context: AccountContext, ref: String) -> [ContextMenuItem] {
    let accountPeerId = context.account.peerId
    let strings = AstraStrings(context.sharedContext.currentPresentationData.with { $0 }.strings)
    let current = AstraCardGifts.list(accountPeerId: accountPeerId).first(where: { $0.ref == ref })
    let isColor = current?.isColor ?? false

    func add(isColor: Bool) {
        // Gifts given away since take no place.
        let owned = Set(AstraVisualGifts.entries(accountPeerId: accountPeerId, peerId: accountPeerId).map { $0.ref })
        guard let gifts = AstraCardGifts.adding(ref, isColor: isColor, to: AstraCardGifts.list(accountPeerId: accountPeerId).filter { owned.contains($0.ref) }) else {
            astraToast(context: context, strings.moneyCardFull(AstraCardGifts.limit))
            return
        }
        AstraCardGifts.set(gifts, context: context)
        AstraHaptics.success()
    }

    return [
        .action(ContextMenuActionItem(text: isColor ? strings.moneyCardRemoveColor : strings.moneyCardApplyColor, icon: { theme in
            return generateTintedImage(image: UIImage(bundleImageName: isColor ? "Media Editor/Erase" : "Chat/Context Menu/Palette"), color: theme.contextMenu.primaryColor)
        }, action: { _, f in
            f(.default)
            if isColor {
                AstraCardGifts.set(AstraCardGifts.withoutColor(AstraCardGifts.list(accountPeerId: accountPeerId)), context: context)
            } else {
                add(isColor: true)
            }
        })),
        .action(ContextMenuActionItem(text: current != nil ? strings.moneyCardRemove : strings.moneyCardAdd, icon: { theme in
            return generateTintedImage(image: UIImage(bundleImageName: current != nil ? "Chat/Context Menu/Clear" : "Chat/Context Menu/Card"), color: theme.contextMenu.primaryColor)
        }, action: { _, f in
            f(.default)
            if current != nil {
                AstraCardGifts.set(AstraCardGifts.list(accountPeerId: accountPeerId).filter { $0.ref != ref }, context: context)
            } else {
                add(isColor: false)
            }
        }))
    ]
}

private final class AstraMoneyMenuSource: ContextReferenceContentSource {
    private weak var sourceView: UIView?

    init(sourceView: UIView) {
        self.sourceView = sourceView
    }

    func transitionInfo() -> ContextControllerReferenceViewInfo? {
        guard let sourceView = self.sourceView else {
            return nil
        }
        return ContextControllerReferenceViewInfo(referenceView: sourceView, contentAreaInScreenSpace: mainWindowScreenBounds, insets: UIEdgeInsets(top: -4.0, left: 0.0, bottom: -4.0, right: 0.0))
    }
}

/// The menu of a gift held in the grid: the card's items, then what the gift's own "…" menu has.
func astraPresentMoneyGiftMenu(context: AccountContext, gift: AstraMoneyGift, sourceView: UIView, gesture: ContextGesture?, push: @escaping (ViewController) -> Void) {
    var items = astraCardMenuItems(context: context, ref: gift.ref)
    if let action = astraVisualGiftAction(context: context, peerId: context.account.peerId, item: gift.item, push: push, open: { item in
        AstraGiftScreen.openOwnList?(context, [item], 0, push)
    }), !action.menu.isEmpty {
        items.append(.separator)
        for item in action.menu {
            items.append(.action(ContextMenuActionItem(text: item.title, textColor: item.isDestructive ? .destructive : .primary, icon: { theme in
                return generateTintedImage(image: UIImage(bundleImageName: item.icon), color: item.isDestructive ? theme.contextMenu.destructiveColor : theme.contextMenu.primaryColor)
            }, action: { _, f in
                f(.default)
                item.action()
            })))
        }
    }
    let presentationData = context.sharedContext.currentPresentationData.with { $0 }
    let controller = makeContextController(presentationData: presentationData, source: .reference(AstraMoneyMenuSource(sourceView: sourceView)), items: .single(ContextController.Items(content: .list(items))), gesture: gesture)
    context.sharedContext.mainWindow?.presentInGlobalOverlay(controller)
}

// MARK: - The card with its gifts

/// Keeps the gifts on the wallet card: draws them, colors the card, moves, turns and resizes them under the fingers.
final class AstraMoneyCardGifts: NSObject, UIGestureRecognizerDelegate {
    private var context: AccountContext?
    private weak var card: WalletCardComponent.View?
    private var gifts: [AstraMoneyGift] = []
    private var placed: [AstraCardGift] = []
    private var media: [String: WalletGiftStickerMedia] = [:]

    private var styleFrom: WalletContext.CardGiftStyle?
    private var styleTo: WalletContext.CardGiftStyle?
    private var stylePattern: UIImage?
    private var styleOrigin = CGPoint()
    private var styleStart: Double?
    private var isFirstUpdate = true
    private var link: SharedDisplayLinkDriver.Link?

    private let press = UILongPressGestureRecognizer()
    private let pinch = UIPinchGestureRecognizer()
    private let rotation = UIRotationGestureRecognizer()
    private var activeRef: String?
    private var pressOffset = CGPoint()
    private var pressStart = CGPoint()
    private var hasMoved = false
    private var initialScale = 1.0
    private var initialAngle = 0.0

    override init() {
        super.init()
        self.press.minimumPressDuration = 0.3
        self.press.addTarget(self, action: #selector(self.pressed(_:)))
        self.pinch.addTarget(self, action: #selector(self.pinched(_:)))
        self.rotation.addTarget(self, action: #selector(self.rotated(_:)))
        for recognizer in [self.press, self.pinch, self.rotation] {
            recognizer.delegate = self
        }
    }

    deinit {
        self.link?.invalidate()
    }

    func update(context: AccountContext, card: WalletCardComponent.View, gifts: [AstraMoneyGift], placed: [AstraCardGift]) {
        self.context = context
        if self.card !== card {
            self.card = card
            for recognizer in [self.press, self.pinch, self.rotation] {
                card.addGestureRecognizer(recognizer)
            }
        }
        self.gifts = gifts
        if self.activeRef == nil {
            // One given away or removed since is not drawn; its place is kept, as the list may not have loaded yet.
            self.placed = placed.filter { place in gifts.contains(where: { $0.ref == place.ref }) }
        }
        let refs = Set(self.placed.map { $0.ref })
        for ref in Array(self.media.keys) where !refs.contains(ref) {
            self.media.removeValue(forKey: ref)
        }
        for ref in refs where self.media[ref] == nil {
            guard let gift = gifts.first(where: { $0.ref == ref }) else {
                continue
            }
            let (model, style) = AstraMoneyCardGifts.look(gift)
            guard let model else {
                continue
            }
            let media = WalletGiftStickerMedia(context: context, gift: AstraMoneyCardGifts.collectible(ref), modelFile: model, style: style)
            media.updated = { [weak self] in
                self?.draw()
            }
            self.media[ref] = media
        }
        self.draw()
        if !gifts.isEmpty || placed.isEmpty {
            self.isFirstUpdate = false
        }
    }

    private static func collectible(_ ref: String) -> WalletContext.Collectible {
        return WalletContext.Collectible(address: ref, name: "", kind: .gift)
    }

    private static func look(_ gift: AstraMoneyGift) -> (model: Data?, style: WalletContext.CardGiftStyle?) {
        func encoded(_ file: TelegramMediaFile) -> Data {
            let encoder = EnginePostboxEncoder()
            encoder.encodeRootObject(file)
            return encoder.makeData()
        }
        var model: Data?
        var pattern: Data?
        var colors: (inner: Int32, outer: Int32, pattern: Int32)?
        for attribute in gift.unique?.attributes ?? [] {
            switch attribute {
            case let .model(_, file, _, _):
                model = encoded(file)
            case let .pattern(_, file, _):
                pattern = encoded(file)
            case let .backdrop(_, _, innerColor, outerColor, patternColor, _, _):
                colors = (innerColor, outerColor, patternColor)
            default:
                break
            }
        }
        return (model, colors.map { WalletContext.CardGiftStyle(innerColor: $0.inner, outerColor: $0.outer, patternColor: $0.pattern, patternFile: pattern) })
    }

    private func draw() {
        guard let card = self.card else {
            return
        }
        var images: [String: UIImage] = [:]
        for (ref, media) in self.media {
            if let first = media.first {
                images[ref] = first.image
            }
        }
        card.setCardStickers(self.placed.map { gift in
            return WalletContext.CardSticker(gift: AstraMoneyCardGifts.collectible(gift.ref), x: gift.x, y: gift.y, angle: gift.angle, scale: gift.scale, geometryVersion: 1)
        }, images: images, hidden: Set())
        self.updateStyle()
    }

    private func updateStyle() {
        guard let card = self.card else {
            return
        }
        let source = self.placed.last(where: { $0.isColor })
        let target = source.flatMap { source in
            return self.gifts.first(where: { $0.ref == source.ref }).flatMap { AstraMoneyCardGifts.look($0).style }
        }
        if source != nil {
            self.stylePattern = source.flatMap { self.media[$0.ref]?.patternImage }
        }
        if target != self.styleTo {
            let size = card.stickerSurface.bounds.size
            if let source {
                self.styleOrigin = CGPoint(x: source.x * size.width, y: source.y * size.height)
            }
            self.styleFrom = self.styleTo
            self.styleTo = target
            // The color the card already had appears with the screen.
            self.styleStart = self.isFirstUpdate ? nil : CACurrentMediaTime()
        }
        if self.styleStart != nil {
            if self.link == nil {
                self.link = SharedDisplayLinkDriver.shared.add(framesPerSecond: .max, { [weak self] _ in
                    self?.stepStyle()
                })
            }
        } else if self.styleTo != nil {
            card.setGiftStyle(from: nil, to: self.styleTo, origin: self.styleOrigin, progress: 1.0, pattern: self.stylePattern)
        }
    }

    private func stepStyle() {
        guard let start = self.styleStart, let card = self.card else {
            self.link?.invalidate()
            self.link = nil
            return
        }
        // Telegram's durations: the color comes over the card slower than it leaves.
        let progress = min(1.0, (CACurrentMediaTime() - start) / (self.styleTo == nil ? 0.6 : 1.05))
        card.setGiftStyle(from: self.styleFrom, to: self.styleTo, origin: self.styleOrigin, progress: progress, pattern: self.stylePattern)
        if progress >= 1.0 {
            self.styleStart = nil
            self.styleFrom = self.styleTo
            self.link?.invalidate()
            self.link = nil
        }
    }

    // MARK: Gestures

    private func ref(at recognizer: UIGestureRecognizer) -> String? {
        guard let card = self.card else {
            return nil
        }
        return card.sticker(at: recognizer.location(in: card.stickerSurface))?.gift.address
    }

    func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
        return self.activeRef != nil || self.ref(at: gestureRecognizer) != nil
    }

    func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer, shouldRecognizeSimultaneouslyWith otherGestureRecognizer: UIGestureRecognizer) -> Bool {
        let own: [UIGestureRecognizer] = [self.press, self.pinch, self.rotation]
        return own.contains(where: { $0 === otherGestureRecognizer })
    }

    private func change(_ f: (inout AstraCardGift) -> Void) {
        guard let index = self.placed.firstIndex(where: { $0.ref == self.activeRef }) else {
            return
        }
        f(&self.placed[index])
        self.draw()
    }

    /// Once every finger's gesture is over.
    private func finish() {
        for recognizer in [self.press, self.pinch, self.rotation] as [UIGestureRecognizer] {
            if recognizer.state == .began || recognizer.state == .changed {
                return
            }
        }
        guard let context = self.context, self.activeRef != nil else {
            return
        }
        self.activeRef = nil
        self.card?.stickerInteractionLocked = false
        // Places of gifts that are not shown now stay as they were.
        let accountPeerId = context.account.peerId
        AstraCardGifts.set(AstraCardGifts.list(accountPeerId: accountPeerId).map { gift in
            return self.placed.first(where: { $0.ref == gift.ref }) ?? gift
        }, context: context)
    }

    private func begin(_ recognizer: UIGestureRecognizer) {
        if self.activeRef == nil {
            self.activeRef = self.ref(at: recognizer)
        }
        self.card?.stickerInteractionLocked = true
        if let current = self.placed.first(where: { $0.ref == self.activeRef }) {
            self.initialScale = current.scale
            self.initialAngle = current.angle
        }
    }

    @objc private func pressed(_ recognizer: UILongPressGestureRecognizer) {
        guard let card = self.card else {
            return
        }
        let surface = card.stickerSurface
        let size = surface.bounds.size
        let point = recognizer.location(in: surface)
        guard size.width > 0.0, size.height > 0.0 else {
            return
        }
        switch recognizer.state {
        case .began:
            self.begin(recognizer)
            guard let current = self.placed.first(where: { $0.ref == self.activeRef }) else {
                return
            }
            self.hasMoved = false
            self.pressStart = point
            self.pressOffset = CGPoint(x: current.x * size.width - point.x, y: current.y * size.height - point.y)
            AstraHaptics.toggle()
        case .changed:
            if !self.hasMoved && hypot(point.x - self.pressStart.x, point.y - self.pressStart.y) > 8.0 {
                self.hasMoved = true
            }
            if self.hasMoved {
                self.change { gift in
                    gift.x = min(0.94, max(0.06, Double((point.x + self.pressOffset.x) / size.width)))
                    gift.y = min(0.92, max(0.08, Double((point.y + self.pressOffset.y) / size.height)))
                }
            }
        case .ended:
            let ref = self.activeRef
            let opensMenu = !self.hasMoved && self.pinch.state != .changed && self.rotation.state != .changed
            self.finish()
            if opensMenu, let ref {
                self.openMenu(ref)
            }
        case .cancelled, .failed:
            self.finish()
        default:
            break
        }
    }

    @objc private func pinched(_ recognizer: UIPinchGestureRecognizer) {
        switch recognizer.state {
        case .began:
            self.hasMoved = true
            self.begin(recognizer)
        case .changed:
            let scale = self.initialScale * Double(recognizer.scale)
            self.change { gift in
                gift.scale = min(AstraCardGifts.scales.upperBound, max(AstraCardGifts.scales.lowerBound, scale))
            }
        case .ended, .cancelled, .failed:
            self.finish()
        default:
            break
        }
    }

    @objc private func rotated(_ recognizer: UIRotationGestureRecognizer) {
        switch recognizer.state {
        case .began:
            self.hasMoved = true
            self.begin(recognizer)
        case .changed:
            let angle = self.initialAngle + Double(recognizer.rotation)
            self.change { gift in
                gift.angle = angle
            }
        case .ended, .cancelled, .failed:
            self.finish()
        default:
            break
        }
    }

    private func openMenu(_ ref: String) {
        guard let context = self.context, let card = self.card, let gift = self.placed.first(where: { $0.ref == ref }) else {
            return
        }
        let surface = card.stickerSurface
        let size = surface.bounds.size
        let side = size.width * CGFloat(WalletContext.CardSticker.widthFraction * gift.scale)
        // The menu comes out of the gift's place.
        let sourceView = UIView(frame: CGRect(x: gift.x * size.width - side / 2.0, y: gift.y * size.height - side / 2.0, width: side, height: side))
        sourceView.isUserInteractionEnabled = false
        surface.addSubview(sourceView)
        let presentationData = context.sharedContext.currentPresentationData.with { $0 }
        let controller = makeContextController(presentationData: presentationData, source: .reference(AstraMoneyMenuSource(sourceView: sourceView)), items: .single(ContextController.Items(content: .list(astraCardMenuItems(context: context, ref: ref)))), gesture: nil)
        controller.dismissed = { [weak sourceView] in
            sourceView?.removeFromSuperview()
        }
        context.sharedContext.mainWindow?.presentInGlobalOverlay(controller)
    }
}

// MARK: - A row of the grid

final class AstraMoneyGiftRowItem: ListViewItem, ItemListItem {
    static let columns = 3

    let presentationData: ItemListPresentationData
    let context: AccountContext
    let gifts: [AstraMoneyGift]
    let sectionId: ItemListSectionId
    let open: (AstraMoneyGift) -> Void
    let openMenu: (AstraMoneyGift, UIView, ContextGesture?) -> Void
    let isAlwaysPlain: Bool = true

    init(presentationData: ItemListPresentationData, context: AccountContext, gifts: [AstraMoneyGift], sectionId: ItemListSectionId, open: @escaping (AstraMoneyGift) -> Void, openMenu: @escaping (AstraMoneyGift, UIView, ContextGesture?) -> Void) {
        self.presentationData = presentationData
        self.context = context
        self.gifts = gifts
        self.sectionId = sectionId
        self.open = open
        self.openMenu = openMenu
    }

    func nodeConfiguredForParams(async: @escaping (@escaping () -> Void) -> Void, params: ListViewItemLayoutParams, synchronousLoads: Bool, neighbors: ListViewItemNeighbors, completion: @escaping (ListViewItemNode, @escaping () -> (Signal<Void, NoError>?, (ListViewItemApply) -> Void)) -> Void) {
        async {
            let node = AstraMoneyGiftRowItemNode()
            let layout = AstraMoneyGiftRowItemNode.layout(item: self, params: params)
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
            guard let nodeValue = node() as? AstraMoneyGiftRowItemNode else {
                assertionFailure()
                return
            }
            completion(AstraMoneyGiftRowItemNode.layout(item: self, params: params), { _ in
                nodeValue.apply(item: self, params: params)
            })
        }
    }
}

private final class AstraMoneyGiftRowItemNode: ListViewItemNode, ItemListItemNode {
    private static let spacing: CGFloat = 10.0
    private static let priceHeight: CGFloat = 30.0

    private var tiles: [(ref: String, tile: ComponentView<Empty>, price: ComponentView<Empty>)] = []

    var tag: ItemListItemTag? {
        return nil
    }

    init() {
        super.init(layerBacked: false)
    }

    private static func side(params: ListViewItemLayoutParams) -> CGFloat {
        let columns = CGFloat(AstraMoneyGiftRowItem.columns)
        let width = params.width - params.leftInset - params.rightInset - 32.0 - spacing * (columns - 1.0)
        return max(1.0, floor(width / columns))
    }

    static func layout(item: AstraMoneyGiftRowItem, params: ListViewItemLayoutParams) -> ListViewItemNodeLayout {
        let hasPrice = item.gifts.contains(where: { $0.price != nil })
        let height = AstraMoneyGiftRowItemNode.side(params: params) + (hasPrice ? priceHeight : 0.0) + spacing
        return ListViewItemNodeLayout(contentSize: CGSize(width: params.width, height: height), insets: UIEdgeInsets())
    }

    func apply(item: AstraMoneyGiftRowItem, params: ListViewItemLayoutParams) {
        let side = AstraMoneyGiftRowItemNode.side(params: params)
        let theme = item.presentationData.theme
        let shown = Set(item.gifts.map { $0.ref })
        for tile in self.tiles where !shown.contains(tile.ref) {
            tile.tile.view?.removeFromSuperview()
            tile.price.view?.removeFromSuperview()
        }
        self.tiles.removeAll(where: { !shown.contains($0.ref) })

        for (index, gift) in item.gifts.enumerated() {
            guard let unique = gift.unique else {
                continue
            }
            let tile: (ref: String, tile: ComponentView<Empty>, price: ComponentView<Empty>)
            if let current = self.tiles.first(where: { $0.ref == gift.ref }) {
                tile = current
            } else {
                tile = (gift.ref, ComponentView<Empty>(), ComponentView<Empty>())
                self.tiles.append(tile)
            }
            var ribbonColor: GiftItemComponent.Ribbon.Color = .blue
            for case let .backdrop(_, _, innerColor, outerColor, _, _, _) in unique.attributes {
                ribbonColor = .custom(outerColor, innerColor)
            }
            let frame = CGRect(x: params.leftInset + 16.0 + CGFloat(index) * (side + AstraMoneyGiftRowItemNode.spacing), y: 0.0, width: side, height: side)
            let _ = tile.tile.update(
                transition: .immediate,
                component: AnyComponent(GiftItemComponent(
                    context: item.context,
                    style: .glass,
                    theme: theme,
                    strings: item.presentationData.strings,
                    peer: nil,
                    subject: .uniqueGift(gift: unique, price: nil),
                    ribbon: GiftItemComponent.Ribbon(text: "#\(unique.number)", font: .monospaced, color: ribbonColor),
                    isHidden: !gift.item.savedToProfile,
                    isPinned: gift.item.pinnedToTop,
                    mode: .profile,
                    action: {
                        item.open(gift)
                    },
                    contextAction: { view, gesture in
                        item.openMenu(gift, view, gesture)
                    }
                )),
                environment: {},
                containerSize: frame.size
            )
            if let view = tile.tile.view {
                if view.superview == nil {
                    self.view.addSubview(view)
                }
                view.frame = frame
            }
            let priceSize = tile.price.update(
                transition: .immediate,
                component: AnyComponent(MultilineTextComponent(
                    text: .plain(NSAttributedString(string: gift.price ?? "", font: Font.regular(11.0), textColor: theme.list.itemSecondaryTextColor)),
                    horizontalAlignment: .center,
                    maximumNumberOfLines: 2
                )),
                environment: {},
                containerSize: CGSize(width: side, height: AstraMoneyGiftRowItemNode.priceHeight)
            )
            if let view = tile.price.view {
                if view.superview == nil {
                    self.view.addSubview(view)
                }
                view.isHidden = gift.price == nil
                view.frame = CGRect(origin: CGPoint(x: frame.minX + floor((side - priceSize.width) / 2.0), y: frame.maxY + 3.0), size: priceSize)
            }
        }
    }
}
