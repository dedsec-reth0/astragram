import Foundation
import UIKit
import Display
import SwiftSignalKit
import TelegramCore
import TelegramPresentationData
import AccountContext
import ComponentFlow
import AlertComponent
import AlertInputFieldComponent
import AlertTransferHeaderComponent
import AvatarComponent
import GiftItemComponent
import GiftUnpinScreen
import TelegramStringFormatting
import PresentationDataUtils
import UndoUI

/// AstraGram: the gift shop. Every gift Telegram sells (sold-out ones included) in a grid, for the made-up Stars the user
/// sets for themselves (`AstraVisualStars`): the bought ones go on a profile as AstraGram gifts (`AstraVisualGifts`), and
/// only AstraGram shows them. No real Star is spent.
final class AstraGiftShopController: UIViewController, UICollectionViewDataSource, UICollectionViewDelegateFlowLayout {
    private let context: AccountContext
    private let presentationData: PresentationData
    private let isRussian: Bool
    private var gifts: [StarGift.Gift] = []
    /// How many of each gift the account has.
    private var owned: [Int64: Int] = [:]
    private var disposable: Disposable?
    private var ownedDisposable: Disposable?
    private var balanceDisposable: Disposable?
    private var collectionView: UICollectionView!
    private let emptyLabel = UILabel()
    /// Buying a gift for this person instead of the account itself.
    private let giftTo: EnginePeer?

    init(context: AccountContext, giftTo: EnginePeer? = nil) {
        self.context = context
        self.giftTo = giftTo
        self.presentationData = context.sharedContext.currentPresentationData.with { $0 }
        self.isRussian = self.presentationData.strings.baseLanguageCode.astraUsesRussianTexts
        super.init(nibName: nil, bundle: nil)
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    deinit {
        self.disposable?.dispose()
        self.ownedDisposable?.dispose()
        self.balanceDisposable?.dispose()
    }

    private func text(_ ru: String, _ en: String) -> String {
        return self.isRussian ? ru : en
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        let theme = self.presentationData.theme
        // The app's theme may differ from the system's: UIKit's title would be white on a light screen.
        self.overrideUserInterfaceStyle = theme.overallDarkAppearance ? .dark : .light
        self.view.backgroundColor = theme.list.blocksBackgroundColor
        self.title = self.giftTo == nil ? self.text("Магазин", "Gift Shop") : self.text("Подарить", "Give a Gift")
        self.navigationItem.leftBarButtonItem = UIBarButtonItem(title: self.text("Закрыть", "Close"), style: .plain, target: self, action: #selector(self.closePressed))

        // The theme's accent color, not UIKit's blue (gray with Monochrome).
        self.navigationItem.leftBarButtonItem?.tintColor = theme.list.itemAccentColor


        let layout = UICollectionViewFlowLayout()
        layout.minimumInteritemSpacing = 10.0
        layout.minimumLineSpacing = 10.0
        layout.sectionInset = UIEdgeInsets(top: 8.0, left: 16.0, bottom: 24.0, right: 16.0)
        self.collectionView = UICollectionView(frame: .zero, collectionViewLayout: layout)
        self.collectionView.backgroundColor = .clear
        self.collectionView.alwaysBounceVertical = true
        self.collectionView.dataSource = self
        self.collectionView.delegate = self
        self.collectionView.register(AstraGiftShopCell.self, forCellWithReuseIdentifier: "gift")
        self.collectionView.translatesAutoresizingMaskIntoConstraints = false
        self.view.addSubview(self.collectionView)

        self.emptyLabel.text = self.text("Загружаю подарки…", "Loading gifts…")
        self.emptyLabel.textColor = theme.list.freeTextColor
        self.emptyLabel.font = UIFont.systemFont(ofSize: 15.0)
        self.emptyLabel.textAlignment = .center
        self.emptyLabel.translatesAutoresizingMaskIntoConstraints = false
        self.view.addSubview(self.emptyLabel)

        NSLayoutConstraint.activate([
            self.collectionView.topAnchor.constraint(equalTo: self.view.safeAreaLayoutGuide.topAnchor, constant: 10.0),
            self.collectionView.leadingAnchor.constraint(equalTo: self.view.leadingAnchor),
            self.collectionView.trailingAnchor.constraint(equalTo: self.view.trailingAnchor),
            self.collectionView.bottomAnchor.constraint(equalTo: self.view.bottomAnchor),
            self.emptyLabel.centerXAnchor.constraint(equalTo: self.view.centerXAnchor),
            self.emptyLabel.centerYAnchor.constraint(equalTo: self.view.centerYAnchor)
        ])
        self.updateBalance()
        self.balanceDisposable = (AstraOwnProfile.changes
        |> deliverOnMainQueue).start(next: { [weak self] _ in
            self?.updateBalance()
        })
        if self.giftTo == nil {
            self.ownedDisposable = (AstraVisualGifts.entriesSignal(accountPeerId: self.context.account.peerId, peerId: self.context.account.peerId)
            |> deliverOnMainQueue).start(next: { [weak self] entries in
                guard let self else {
                    return
                }
                var owned: [Int64: Int] = [:]
                for entry in entries {
                    owned[entry.gift, default: 0] += 1
                }
                if owned != self.owned {
                    self.owned = owned
                    self.collectionView.reloadData()
                }
            })
        }

        // The catalog is kept on the device and refreshed by the app every hour; this asks for a fresh copy as well.
        let _ = self.context.engine.payments.keepStarGiftsUpdated().start()
        self.disposable = (AstraGiftCatalog.gifts(context: self.context)
        |> deliverOnMainQueue).start(next: { [weak self] gifts in
            guard let self, let gifts else {
                return
            }
            var result: [StarGift.Gift] = []
            for gift in astraOrdinaryGiftsFirst(gifts) {
                if case let .generic(gift) = gift {
                    result.append(gift)
                }
            }
            self.gifts = result
            self.emptyLabel.isHidden = !result.isEmpty
            if result.isEmpty {
                self.emptyLabel.text = self.text("Каталог подарков пуст", "No gifts in the catalog")
            }
            self.collectionView.reloadData()
        })
    }

    private func updateBalance() {
        self.navigationItem.rightBarButtonItem = astraVisualStarsBarItem(context: self.context, theme: self.presentationData.theme)
    }

    func collectionView(_ collectionView: UICollectionView, numberOfItemsInSection section: Int) -> Int {
        return self.gifts.count
    }

    func collectionView(_ collectionView: UICollectionView, layout collectionViewLayout: UICollectionViewLayout, sizeForItemAt indexPath: IndexPath) -> CGSize {
        let width = floor((collectionView.bounds.width - 32.0 - 20.0) / 3.0)
        return CGSize(width: max(60.0, width), height: 154.0 + AstraGiftShopCell.titleHeight)
    }

    func collectionView(_ collectionView: UICollectionView, cellForItemAt indexPath: IndexPath) -> UICollectionViewCell {
        let cell = collectionView.dequeueReusableCell(withReuseIdentifier: "gift", for: indexPath) as! AstraGiftShopCell
        let gift = self.gifts[indexPath.item]
        let owned = self.owned[gift.id] ?? 0
        let isSoldOut = gift.soldOut != nil || gift.availability?.remains == 0
        var ribbon: GiftItemComponent.Ribbon?
        if owned > 0 {
            ribbon = GiftItemComponent.Ribbon(text: self.text("у вас \(owned)", "you have \(owned)"), color: .purple)
        } else if isSoldOut {
            ribbon = GiftItemComponent.Ribbon(text: self.text("распродан", "sold out"), color: .red)
        } else if let availability = gift.availability {
            ribbon = GiftItemComponent.Ribbon(text: self.text("1 из \(availability.total)", "1 of \(availability.total)"), color: .blue)
        }
        var size = self.collectionView(collectionView, layout: collectionView.collectionViewLayout, sizeForItemAt: indexPath)
        size.height -= AstraGiftShopCell.titleHeight
        cell.update(
            title: gift.title ?? "",
            titleColor: self.presentationData.theme.list.itemSecondaryTextColor,
            component: GiftItemComponent(
                context: self.context,
                style: .glass,
                theme: self.presentationData.theme,
                strings: self.presentationData.strings,
                peer: nil,
                subject: .starGift(gift: gift, price: "# \(gift.price)"),
                ribbon: ribbon,
                mode: .generic,
                action: { [weak self] in
                    guard let self else {
                        return
                    }
                    self.open(gift)
                }
            ),
            size: size
        )
        return cell
    }

    private func open(_ gift: StarGift.Gift) {
        guard self.presentedViewController == nil else {
            return
        }
        self.present(AstraGiftSheetController.sheet(context: self.context, gift: gift, giftTo: self.giftTo, completed: { [weak self] in
            guard let self else {
                return
            }
            // The shop goes with the sheet over it: the gift, or the chat it went to, opens next.
            (self.navigationController?.presentingViewController ?? self).dismiss(animated: true)
            if self.giftTo == nil {
                astraShowBoughtGift(context: self.context, giftId: gift.id)
            }
        }), animated: true)
    }

    @objc private func closePressed() {
        self.dismiss(animated: true)
    }
}

private final class AstraGiftShopCell: UICollectionViewCell {
    static let titleHeight: CGFloat = 20.0

    private let item = ComponentView<Empty>()
    private let titleLabel = UILabel()

    /// `size` is the gift's; its name takes `titleHeight` more under it.
    func update(title: String, titleColor: UIColor, component: GiftItemComponent, size: CGSize) {
        if self.titleLabel.superview == nil {
            self.titleLabel.font = Font.regular(12.0)
            self.titleLabel.textAlignment = .center
            self.titleLabel.adjustsFontSizeToFitWidth = true
            self.titleLabel.minimumScaleFactor = 0.8
            self.contentView.addSubview(self.titleLabel)
        }
        self.titleLabel.text = title
        self.titleLabel.textColor = titleColor
        self.titleLabel.frame = CGRect(x: 2.0, y: size.height + 2.0, width: size.width - 4.0, height: AstraGiftShopCell.titleHeight - 4.0)
        let itemSize = self.item.update(
            transition: .immediate,
            component: AnyComponent(component),
            environment: {},
            containerSize: size
        )
        if let view = self.item.view {
            if view.superview == nil {
                self.contentView.addSubview(view)
            }
            view.frame = CGRect(origin: CGPoint(x: floor((size.width - itemSize.width) / 2.0), y: 0.0), size: itemSize)
        }
    }
}

/// Buys the gift for `peer` with the account's visual stars, gives it through the server and says how it went;
/// `completion` gets whether it was given. The stars come back when it was not.
private func astraGiveVisualGift(context: AccountContext, to peer: EnginePeer, gift: StarGift.Gift, text caption: String, anonymous: Bool, completion: @escaping (Bool) -> Void) {
    let isRussian = context.sharedContext.currentPresentationData.with { $0 }.strings.baseLanguageCode.astraUsesRussianTexts
    let name = peer.compactDisplayTitle
    let accountPeerId = context.account.peerId
    guard AstraVisualStars.take(gift.price, accountPeerId: accountPeerId) else {
        let _ = AstraVisualStars.covers(gift.price, context: context)
        completion(false)
        return
    }
    AstraVisualGifts.give(context: context, to: peer.id, gift: gift.id, text: caption, anonymous: anonymous, completion: { result in
        let text: String
        switch result {
        case .given:
            astraNoteStars(.given, gift.price, user: peer.id, gift: gift.title, giftId: gift.id, accountPeerId: accountPeerId)
            AstraHaptics.success()
            text = isRussian ? "Подарок для \(name) уже в профиле" : "The gift is on \(name)'s profile"
        case .limit:
            text = isRussian ? "Сейчас подарить нельзя: можно до 20 подарков в день, до 10 одному человеку и до 100 в одном профиле" : "Can't give it now: up to 20 gifts a day, 10 to one person and 100 on one profile"
        case .failed:
            text = isRussian ? "Не получилось подарить. Проверьте интернет и попробуйте ещё раз" : "Couldn't give the gift. Check the connection and try again"
        }
        if case .given = result {
            completion(true)
            astraToast(context: context, text)
            astraOpenGiftChat(context: context, peer: peer)
        } else {
            AstraVisualStars.giveBack(gift.price, accountPeerId: accountPeerId)
            completion(false)
            astraSay(context: context, text)
        }
    })
}

/// The title of the button under Telegram's own on the screens that send a gift. With `namesStars` it says which stars
/// are spent: on the last screen it stands right under the button that spends Telegram's real ones, at the same price.
public func astraVisualGiftButtonTitle(context: AccountContext, isOwn: Bool, namesStars: Bool = false) -> String {
    let isRussian = context.sharedContext.currentPresentationData.with { $0 }.strings.baseLanguageCode.astraUsesRussianTexts
    if isOwn {
        return (isRussian ? "Купить" : "Buy") + (namesStars ? (isRussian ? " за звёзды AstraGram" : " with AstraGram Stars") : "")
    }
    return (isRussian ? "Подарить" : "Give") + (namesStars ? (isRussian ? " звёздами AstraGram" : " with AstraGram Stars") : "")
}

/// The gifts in their order, the ordinary ones before those that become collectible.
public func astraOrdinaryGiftsFirst(_ gifts: [StarGift]) -> [StarGift] {
    func isOrdinary(_ gift: StarGift) -> Bool {
        guard case let .generic(gift) = gift else {
            return false
        }
        return (gift.availability?.resale ?? 0) == 0 && AstraGiftCatalog.hasNoUniqueVersions(gift)
    }
    return gifts.filter { isOrdinary($0) } + gifts.filter { !isOrdinary($0) }
}

/// Telegram's "send a gift" screen: gives the gift chosen there for visual stars, as a visual one, with what was typed
/// there. For the account itself the gift goes on its own profile. `completion` gets whether it was given.
public func astraGiveVisualGiftFromSetup(context: AccountContext, peerId: EnginePeer.Id, gift: StarGift.Gift, text: String, anonymous: Bool, completion: @escaping (Bool) -> Void) {
    let isRussian = context.sharedContext.currentPresentationData.with { $0 }.strings.baseLanguageCode.astraUsesRussianTexts
    if peerId == context.account.peerId {
        astraBuyOwnVisualGift(context: context, gift: gift, completion: { bought in
            completion(bought)
            guard bought else {
                return
            }
            astraShowBoughtGift(context: context, giftId: gift.id)
            if AstraStreakBot.isLinked(accountPeerId: peerId) {
                astraToast(context: context, isRussian ? "Подарок в вашем профиле" : "The gift is on your profile")
            } else {
                astraToast(context: context, isRussian ? "Подарок в вашем профиле. Другие увидят его, когда вы включите подключение к серверу AstraGram" : "The gift is on your profile. Others see it once the AstraGram server connection is on")
            }
        })
        return
    }
    guard AstraVisualStars.covers(gift.price, context: context) else {
        completion(false)
        return
    }
    let _ = (context.engine.data.get(TelegramEngine.EngineData.Item.Peer.Peer(id: peerId))
    |> deliverOnMainQueue).start(next: { peer in
        guard let peer else {
            completion(false)
            return
        }
        let give = {
            astraGiveVisualGift(context: context, to: peer, gift: gift, text: text, anonymous: anonymous, completion: completion)
        }
        if AstraStreakBot.isLinked(accountPeerId: context.account.peerId) {
            give()
            return
        }
        // The first gift connects the server: said before anything is sent.
        let name = peer.compactDisplayTitle
        let presentationData = context.sharedContext.currentPresentationData.with { $0 }
        let alert = UIAlertController(
            title: astraVisualGiftButtonTitle(context: context, isOwn: false),
            message: isRussian
                ? "Для этого AstraGram подключит бота огоньков @\(AstraStreakBot.username) (без сообщений в его чат): серверу уходят ваш Telegram ID, ID \(name), номер подарка и подпись. В чат с \(name) уйдёт сообщение о подарке."
                : "For this AstraGram connects the streak bot @\(AstraStreakBot.username) (with no message in its chat): the server gets your Telegram ID, \(name)'s ID, the gift number and the caption. A message about the gift goes to your chat with \(name).",
            preferredStyle: .alert
        )
        alert.addAction(UIAlertAction(title: presentationData.strings.Common_Cancel, style: .cancel, handler: { _ in
            completion(false)
        }))
        alert.addAction(UIAlertAction(title: isRussian ? "Подарить" : "Give", style: .default, handler: { _ in
            AstraStreakBot.linkSilently(context: context, completion: { _ in
                // The server may take a moment to know the new token: the gift goes a moment later.
                Queue.mainQueue().after(5.0, {
                    give()
                })
            })
        }))
        guard let top = astraTopViewController() else {
            completion(false)
            return
        }
        alert.astraFollowTheme(context)
        top.present(alert, animated: true)
    })
}

/// Opens the gift shop over the app: the account's own gifts, or a gift for `giftTo`.
public func astraOpenGiftShop(context: AccountContext, giftTo: EnginePeer? = nil) {
    guard let top = astraTopViewController() else {
        return
    }
    let navigation = UINavigationController(rootViewController: AstraGiftShopController(context: context, giftTo: giftTo))
    navigation.modalPresentationStyle = .pageSheet
    navigation.overrideUserInterfaceStyle = context.sharedContext.currentPresentationData.with({ $0 }).theme.overallDarkAppearance ? .dark : .light
    top.present(navigation, animated: true)
}

/// The action of a visual gift's screen: on one's own profile, a menu with what Telegram's own gifts can do (upgrade,
/// wear, pin, hide, pass on, remove); on someone else's, giving them a gift. `push` shows a screen (picking whom to pass
/// the gift to), `open` the gift's screen again (after an upgrade, to show what it became).
/// "Remove Description" among the menu's items.
public let astraRemoveDetailsIcon = "Chat/Context Menu/Clear"

public struct AstraVisualGiftAction {
    public let title: String
    public let action: () -> Void
    /// The gift's screen offers wearing it (one's own gifts).
    public let wear: (() -> Void)?
    public let isWorn: Bool
    public let setHidden: ((Bool) -> Void)?
    /// The "…" menu of one's own gift: (title, icon, destructive, action).
    public var menu: [(title: String, icon: String, isDestructive: Bool, action: () -> Void)] = []
    /// The menu as it is once the gift's screen has upgraded it.
    public var menuAfterUpgrade: [(title: String, icon: String, isDestructive: Bool, action: () -> Void)] = []
    /// A free upgrade, revealed with Telegram's upgrade animation: the gift's item as a unique one, or nil.
    /// Takes whether the upgraded gift keeps the giver, the date and the words.
    public var upgrade: ((Bool) -> Signal<ProfileGiftsContext.State.StarGift?, NoError>)?
    /// Says on the gift's screen that the gift is visual, where the settings ask for the mark.
    public var note: String?
    /// The price the user set for their own upgraded gift (it names AstraGram).
    public var price: String?
    /// Opens the price; it takes what closes the gift's screen.
    public var openPrice: ((@escaping () -> Void) -> Void)?
    /// The looks the gift can get: Telegram's, or AstraGram's own where Telegram has none.
    public var variants: Signal<[StarGift.UniqueGift.Attribute], NoError>?
    /// The next of the account's gifts to upgrade and what opens it, asked after `upgrade`.
    public var upgradeNext: Signal<(gift: ProfileGiftsContext.State.StarGift, open: () -> Void)?, NoError>?
    /// Exchanges a gift someone gave for AstraGram's Stars; gets whether it was done.
    public var convert: ((@escaping (Bool) -> Void) -> Void)?
}

/// The looks a gift can get, for the screen that lists them.
private func astraGiftVariants(context: AccountContext, giftId: Int64) -> Signal<[StarGift.UniqueGift.Attribute], NoError> {
    return AstraVisualGifts.attributes(context: context, giftIds: [giftId], waitsForModels: true)
    |> take(1)
    |> map { $0[giftId] ?? [] }
    |> deliverOnMainQueue
    |> beforeNext { attributes in
        if attributes.isEmpty {
            let isRussian = context.sharedContext.currentPresentationData.with { $0 }.strings.baseLanguageCode.astraUsesRussianTexts
            astraToast(context: context, isRussian ? "Не получилось загрузить варианты. Проверьте интернет и попробуйте ещё раз" : "Couldn't load the variants. Check the connection and try again")
        }
    }
    |> filter { !$0.isEmpty }
}

/// The newest of the account's gifts not upgraded yet, but for `ref`.
private func astraNextGiftToUpgrade(context: AccountContext, after ref: String) -> Signal<(gift: ProfileGiftsContext.State.StarGift, open: () -> Void)?, NoError> {
    let accountPeerId = context.account.peerId
    return AstraGiftCatalog.gifts(context: context)
    |> filter { $0 != nil }
    |> take(1)
    |> deliverOnMainQueue
    |> map { catalog in
        var gifts: [Int64: StarGift.Gift] = [:]
        for item in catalog ?? [] {
            if case let .generic(gift) = item {
                gifts[gift.id] = gift
            }
        }
        let entries = AstraVisualGifts.entries(accountPeerId: accountPeerId, peerId: accountPeerId)
        guard let next = AstraVisualGifts.nextToUpgrade(entries, after: ref, known: Set(gifts.keys)), let gift = gifts[next.gift] else {
            return nil
        }
        return (AstraVisualGifts.item(gift: gift, entry: next, fromPeer: nil, unique: nil), {
            astraOpenOwnGiftScreen(context: context, ref: next.ref)
        })
    }
}

public func astraVisualGiftAction(context: AccountContext, peerId: EnginePeer.Id, item: ProfileGiftsContext.State.StarGift, push: @escaping (ViewController) -> Void = { _ in }, open: @escaping (ProfileGiftsContext.State.StarGift) -> Void = { _ in }) -> AstraVisualGiftAction? {
    let isRussian = context.sharedContext.currentPresentationData.with { $0 }.strings.baseLanguageCode.astraUsesRussianTexts
    let accountPeerId = context.account.peerId
    if peerId == accountPeerId {
        guard let entry = AstraVisualGifts.entry(accountPeerId: accountPeerId, peerId: peerId, item: item) else {
            return nil
        }
        let isWorn = AstraVisualGifts.wornEntry(context: context)?.ref == entry.ref
        func text(_ ru: String, _ en: String) -> String {
            return isRussian ? ru : en
        }
        // Telegram's own words, icons and order wherever its menu has the same item.
        let strings = context.sharedContext.currentPresentationData.with { $0 }.strings
        // After the gift's screen has gone.
        let later: (@escaping () -> Void) -> () -> Void = { f in
            return {
                Queue.mainQueue().after(0.4, f)
            }
        }
        var action = AstraVisualGiftAction(title: entry.meta.unique == nil ? text("Улучшить бесплатно", "Upgrade for Free") : text("Готово", "Done"), action: {}, wear: later {
            astraWearVisualGift(context: context, entry: isWorn ? nil : entry)
        }, isWorn: isWorn, setHidden: { hidden in
            AstraVisualGifts.setHidden(context: context, entry: entry, hidden: hidden, completion: { result in
                if case .done = result {
                    astraGiftToast(context: context, item: item, hidden ? strings.Gift_Hidden_NewText : strings.Gift_Displayed_NewText)
                } else {
                    astraChangeFailed(context: context, result, isRussian: isRussian)
                }
            })
        })
        action.note = AstraOwnProfile.showsMark(isOwn: true) ? AstraStrings(context.sharedContext.currentPresentationData.with { $0 }.strings).visualGiftNote : nil
        action.price = entry.meta.unique == nil ? nil : AstraOwnProfile.values(accountPeerId: accountPeerId).giftPrices?[entry.ref].map { astraPriceText(context: context, $0) }
        if let price = action.price {
            action.openPrice = { dismiss in
                astraShowGiftPrice(context: context, ref: entry.ref, item: item, price: price, dismiss: dismiss)
            }
        }
        var menu: [(title: String, icon: String, isDestructive: Bool, action: () -> Void)] = []
        if !entry.meta.isHidden {
            menu.append((entry.meta.isPinned ? strings.PeerInfo_Gifts_Context_Unpin : strings.PeerInfo_Gifts_Context_Pin, entry.meta.isPinned ? "Chat/Context Menu/Unpin" : "Chat/Context Menu/Pin", false, later {
                AstraVisualGifts.setPinned(context: context, entry: entry, pinned: !entry.meta.isPinned, completion: { result in
                    if case .done = result {
                        astraPinToast(context: context, item: item, isPinned: !entry.meta.isPinned)
                    } else if case .pinLimit = result {
                        astraReplacePinnedGift(context: context, entry: entry, item: item, push: push)
                    } else {
                        astraChangeFailed(context: context, result, isRussian: isRussian)
                    }
                })
            }))
        }
        menu.append((isWorn ? text("Снять", "Take Off") : strings.PeerInfo_Gifts_Context_Wear, isWorn ? "Premium/Collectible/Unwear" : "Peer Info/WearIcon", false, later {
            astraWearVisualGift(context: context, entry: isWorn ? nil : entry)
        }))
        menu.append((entry.meta.isHidden ? strings.PeerInfo_Gifts_Context_Show : strings.PeerInfo_Gifts_Context_Hide, entry.meta.isHidden ? "Peer Info/ShowIcon" : "Peer Info/HideIcon", false, later {
            action.setHidden?(!entry.meta.isHidden)
        }))
        // The admin picks the upgrade's model, pattern, backdrop and number by hand.
        if AstraVisualGifts.isAdmin(accountPeerId) {
            menu.append((text("Улучшить с выбором (админ)", "Upgrade by Choice (Admin)"), "Chat/Context Menu/Edit", false, later {
                astraAdminUpgrade(context: context, entry: entry)
            }))
        }
        menu.append((strings.Gift_View_Context_Craft, "Premium/Craft/Craft", false, later {
            // The gift as it is now: the screen keeps this menu after an upgrade.
            let current = AstraVisualGifts.entries(accountPeerId: accountPeerId, peerId: accountPeerId).first(where: { $0.ref == entry.ref }) ?? entry
            guard current.meta.unique != nil else {
                astraToast(context: context, text("Сначала улучшите подарок: крафтить можно только улучшенные", "Upgrade the gift first: only upgraded gifts can be crafted"))
                return
            }
            astraCraftVisualGift(context: context, entry: current, push: push)
        }))
        // Only an ordinary gift is given: whoever has it upgrades it.
        let transferIcon = "Peer Info/TransferIcon"
        if entry.meta.unique == nil {
            menu.append((strings.PeerInfo_Gifts_Context_Transfer, transferIcon, false, later {
                // The gift as it is now: the screen keeps this menu after an upgrade.
                let current = AstraVisualGifts.entries(accountPeerId: accountPeerId, peerId: accountPeerId).first(where: { $0.ref == entry.ref }) ?? entry
                guard current.meta.unique == nil else {
                    astraToast(context: context, text("Улучшенный подарок передать нельзя: дарятся только обычные", "An upgraded gift can't be passed on: only ordinary gifts are given"))
                    return
                }
                astraTransferVisualGift(context: context, entry: current, push: push)
            }))
        }
        var upgradedItems: [(title: String, icon: String, isDestructive: Bool, action: () -> Void)] = [
            (text("Выбрать номер", "Pick a Number"), "Chat/Context Menu/Edit", false, later {
                astraPickGiftNumber(context: context, ref: entry.ref)
            }),
            (text("Цена в TON", "Price in TON"), "Chat/Context Menu/Ton", false, later {
                astraAskGiftPrice(context: context, ref: entry.ref)
            }),
            (strings.Gift_View_Context_SetAsTheme, "Chat/Context Menu/ApplyTheme", false, later {
                astraSetGiftTheme(context: context, ref: entry.ref, push: push)
            }),
            (strings.Gift_View_Context_CopyLink, "Chat/Context Menu/Link", false, later {
                astraCopyGiftLink(context: context, ref: entry.ref)
            }),
            (strings.Gift_View_Context_Share, "Chat/Context Menu/Forward", false, later {
                astraShareGift(context: context, ref: entry.ref)
            })
        ]
        // An upgrade on the gift's screen decides it: the screen drops this item when the upgraded gift has no such line.
        if entry.meta.unique == nil || AstraVisualGifts.keepsOriginalInfo(accountPeerId: accountPeerId, ref: entry.ref) {
            upgradedItems.append((strings.Gift_RemoveDetails_Title, astraRemoveDetailsIcon, false, later {
                astraConfirm(context: context, title: strings.Gift_RemoveDetails_Title, text: strings.Gift_RemoveDetails_Text, action: strings.Common_Delete, confirmed: {
                    AstraVisualGifts.setKeepsOriginalInfo(accountPeerId: accountPeerId, ref: entry.ref, keeps: false)
                    astraGiftToast(context: context, item: item, strings.Gift_RemoveDetails_Success(astraGiftName(item.gift)).string)
                })
            }))
        }
        let ordinaryCount = menu.count
        if entry.meta.unique != nil {
            menu.append(contentsOf: upgradedItems)
        }
        menu.append((strings.Gift_View_Context_Delete, "Chat/Context Menu/Delete", true, later {
            astraConfirm(context: context, title: strings.Gift_Delete_Title, text: strings.Gift_Delete_Text, action: strings.Common_Delete, confirmed: {
                AstraChatTheme.removeGift(ref: entry.ref, accountPeerId: accountPeerId)
                if let received = entry.received {
                    AstraVisualGifts.hideReceived(context: context, id: received.id, completion: { removed in
                        if removed {
                            astraGiftToast(context: context, item: item, strings.Gift_Delete_Success)
                        } else {
                            astraChangeFailed(context: context, .failed, isRussian: isRussian)
                        }
                    })
                } else {
                    AstraVisualGifts.removeMine(context: context, gift: entry.gift)
                    astraGiftToast(context: context, item: item, strings.Gift_Delete_Success)
                }
            })
        }))
        action.menu = menu
        var menuAfterUpgrade = menu
        if entry.meta.unique == nil {
            menuAfterUpgrade.insert(contentsOf: upgradedItems, at: ordinaryCount)
        }
        action.menuAfterUpgrade = menuAfterUpgrade.filter { $0.icon != transferIcon }
        let fromPeer = item.fromPeer
        if let received = entry.received, entry.meta.unique == nil, let amount = item.convertStars, amount > 0 {
            action.convert = { completion in
                AstraVisualGifts.hideReceived(context: context, id: received.id, completion: { removed in
                    guard removed else {
                        astraChangeFailed(context: context, .failed, isRussian: isRussian)
                        completion(false)
                        return
                    }
                    AstraChatTheme.removeGift(ref: entry.ref, accountPeerId: accountPeerId)
                    AstraVisualStars.giveBack(amount, accountPeerId: accountPeerId)
                    astraNoteStars(.returned, amount, gift: astraGiftName(item.gift), isExchange: true, accountPeerId: accountPeerId)
                    AstraHaptics.success()
                    completion(true)
                })
            }
        }
        action.variants = astraGiftVariants(context: context, giftId: entry.gift)
        action.upgradeNext = astraNextGiftToUpgrade(context: context, after: entry.ref)
        action.upgrade = { keepsOriginalInfo in
            return Signal { subscriber in
                AstraVisualGifts.upgrade(context: context, entry: entry, completion: { result in
                    guard case let .upgraded(look) = result else {
                        if case .notUpgradable = result {
                            astraToast(context: context, text("У этого подарка в Telegram нет уникальных версий", "Telegram has no unique versions of this gift"))
                        } else if case .gone = result {
                            astraToast(context: context, text("Этого подарка у вас уже нет: его передали или забрали", "You no longer have this gift: it was passed on or taken back"))
                            AstraVisualGifts.refresh(context: context, sendMine: false, completion: { _ in })
                        } else if case .busy = result {
                            astraToast(context: context, text("Слишком много действий подряд. Попробуйте чуть позже", "Too many actions in a row. Try again a little later"))
                        } else {
                            astraToast(context: context, text("Не получилось улучшить. Проверьте интернет и попробуйте ещё раз", "Couldn't upgrade. Check the connection and try again"))
                        }
                        subscriber.putNext(nil)
                        subscriber.putCompletion()
                        return
                    }
                    AstraHaptics.success()
                    AstraVisualGifts.setKeepsOriginalInfo(accountPeerId: accountPeerId, ref: entry.ref, keeps: keepsOriginalInfo)
                    let _ = (combineLatest(
                        AstraGiftCatalog.gifts(context: context) |> filter { $0 != nil } |> take(1),
                        AstraVisualGifts.attributes(context: context, giftIds: [entry.gift], waitsForModels: true)
                    )
                    |> take(1)
                    |> deliverOnMainQueue).start(next: { catalog, attributes in
                        var updated = entry
                        updated.meta.unique = look
                        for gift in catalog ?? [] {
                            if case let .generic(gift) = gift, gift.id == entry.gift, let unique = AstraVisualGifts.uniqueGift(gift: gift, look: look, attributes: attributes[entry.gift] ?? [], ownerPeerId: accountPeerId) {
                                subscriber.putNext(AstraVisualGifts.item(gift: gift, entry: updated, fromPeer: fromPeer, unique: unique))
                                subscriber.putCompletion()
                                return
                            }
                        }
                        subscriber.putNext(nil)
                        subscriber.putCompletion()
                    })
                })
                return EmptyDisposable
            }
        }
        return action
    }
    guard peerId.namespace == Namespaces.Peer.CloudUser else {
        return nil
    }
    var action = AstraVisualGiftAction(title: isRussian ? "Подарить" : "Give a Gift", action: {
        let _ = (context.engine.data.get(TelegramEngine.EngineData.Item.Peer.Peer(id: peerId))
        |> deliverOnMainQueue).start(next: { peer in
            guard let peer else {
                return
            }
            // After the gift's screen has gone.
            Queue.mainQueue().after(0.4, {
                astraOpenGiftShop(context: context, giftTo: peer)
            })
        })
    }, wear: nil, isWorn: false, setHidden: nil)
    if let received = AstraVisualGifts.entry(accountPeerId: accountPeerId, peerId: peerId, item: item)?.received, received.canTakeBack == true {
        action.menu = [astraTakeBackMenuItem(context: context, peerId: peerId, received: received)]
        action.menuAfterUpgrade = action.menu
    }
    if case let .generic(gift) = item.gift {
        action.variants = astraGiftVariants(context: context, giftId: gift.id)
    } else if let entry = AstraVisualGifts.entry(accountPeerId: accountPeerId, peerId: peerId, item: item) {
        action.variants = astraGiftVariants(context: context, giftId: entry.gift)
    }
    action.note = AstraOwnProfile.showsMark(isOwn: false) ? AstraStrings(context.sharedContext.currentPresentationData.with { $0 }.strings).visualGiftNote : nil
    return action
}

/// "Take Back" for the giver of a gift message (a visual gift sent to `peerId`), while its gift can be taken back.
public func astraGiftMessageMenu(context: AccountContext, peerId: EnginePeer.Id, gift: Int64, date: Int32) -> [(title: String, icon: String, isDestructive: Bool, action: () -> Void)] {
    guard peerId != context.account.peerId, let received = AstraVisualGifts.givenGift(accountPeerId: context.account.peerId, peerId: peerId, gift: gift, date: date) else {
        return []
    }
    return [astraTakeBackMenuItem(context: context, peerId: peerId, received: received)]
}

private func astraTakeBackMenuItem(context: AccountContext, peerId: EnginePeer.Id, received: AstraReceivedGift) -> (title: String, icon: String, isDestructive: Bool, action: () -> Void) {
    let isRussian = context.sharedContext.currentPresentationData.with { $0 }.strings.baseLanguageCode.astraUsesRussianTexts
    return (isRussian ? "Забрать подарок" : "Take the Gift Back", "Chat/Context Menu/Delete", true, {
        // After the gift's screen has gone.
        Queue.mainQueue().after(0.4, {
            astraTakeBackVisualGift(context: context, peerId: peerId, received: received)
        })
    })
}

private func astraTakeBackVisualGift(context: AccountContext, peerId: EnginePeer.Id, received: AstraReceivedGift) {
    let isRussian = context.sharedContext.currentPresentationData.with { $0 }.strings.baseLanguageCode.astraUsesRussianTexts
    let _ = (context.engine.data.get(TelegramEngine.EngineData.Item.Peer.Peer(id: peerId))
    |> deliverOnMainQueue).start(next: { peer in
        let name = peer?.compactDisplayTitle ?? ""
        astraConfirm(
            context: context,
            title: isRussian ? "Забрать подарок?" : "Take the gift back?",
            text: isRussian ? "Подарок исчезнет из профиля \(name), а звёзды вернутся вам. Сообщение о подарке останется в чате." : "The gift leaves \(name)'s profile, and its Stars come back to you. The message about it stays in the chat.",
            action: isRussian ? "Забрать" : "Take Back",
            confirmed: {
                AstraVisualGifts.takeBack(context: context, peerId: peerId, received: received, completion: { result in
                    let text: String
                    switch result {
                    case .taken:
                        AstraHaptics.success()
                        text = isRussian ? "Подарок забран, звёзды вернулись" : "The gift is taken back, and its Stars are yours again"
                    case .upgraded:
                        text = isRussian ? "Этот подарок уже улучшили: забрать его нельзя" : "The gift has been upgraded: it can't be taken back"
                    case .gone:
                        text = isRussian ? "Этого подарка в профиле уже нет" : "The gift is no longer on the profile"
                    case .failed:
                        text = isRussian ? "Не получилось забрать. Проверьте интернет и попробуйте ещё раз" : "Couldn't take it back. Check the connection and try again"
                    }
                    astraToast(context: context, text)
                })
            }
        )
    })
}

/// The variants a visual gift's free upgrade spins through (`AstraVisualGifts.upgradePreview`).
public func astraVisualGiftUpgradePreview(context: AccountContext, gift: StarGift.Gift) -> Signal<StarGiftUpgradePreview?, NoError> {
    return AstraVisualGifts.upgradePreview(context: context, gift: gift)
}

/// The admin's upgrade: one Telegram sheet after another (model, pattern, backdrop with their rarity), then the number.
private func astraAdminUpgrade(context: AccountContext, entry: AstraVisualGifts.Entry) {
    let presentationData = context.sharedContext.currentPresentationData.with { $0 }
    let russian = presentationData.strings.baseLanguageCode.astraUsesRussianTexts
    func present(_ controller: ViewController) {
        context.sharedContext.mainWindow?.present(controller, on: .root, blockInteraction: false, completion: {})
    }
    func rarityText(_ rarity: StarGift.UniqueGift.Attribute.Rarity) -> String {
        return astraRarityName(rarity, isRussian: russian)
    }
    func choose(_ title: String, _ items: [(String, String)], _ done: @escaping (String) -> Void) {
        let sheet = ActionSheetController(presentationData: presentationData)
        var buttons: [ActionSheetItem] = [ActionSheetTextItem(title: title)]
        for (name, rarity) in items {
            buttons.append(ActionSheetButtonItem(title: "\(name) · \(rarity)", color: .accent, action: { [weak sheet] in
                sheet?.dismissAnimated()
                done(name)
            }))
        }
        sheet.setItemGroups([ActionSheetItemGroup(items: buttons), ActionSheetItemGroup(items: [
            ActionSheetButtonItem(title: presentationData.strings.Common_Cancel, color: .accent, font: .bold, action: { [weak sheet] in
                sheet?.dismissAnimated()
            })
        ])])
        present(sheet)
    }
    let _ = (AstraVisualGifts.attributes(context: context, giftIds: [entry.gift])
    |> take(1)
    |> map { $0[entry.gift] }
    |> deliverOnMainQueue).start(next: { attributes in
        var models: [(String, String)] = []
        var patterns: [(String, String)] = []
        var backdrops: [(String, String)] = []
        for attribute in attributes ?? [] {
            switch attribute {
            case let .model(name, _, rarity, crafted):
                if !crafted {
                    models.append((name, rarityText(rarity)))
                }
            case let .pattern(name, _, rarity):
                patterns.append((name, rarityText(rarity)))
            case let .backdrop(name, _, _, _, _, _, rarity):
                backdrops.append((name, rarityText(rarity)))
            case .originalInfo:
                break
            }
        }
        guard !models.isEmpty, !patterns.isEmpty, !backdrops.isEmpty else {
            astraToast(context: context, russian ? "У этого подарка в Telegram нет уникальных версий" : "Telegram has no unique versions of this gift")
            return
        }
        choose(russian ? "Модель" : "Model", models, { model in
            Queue.mainQueue().after(0.35, {
                choose(russian ? "Узор" : "Pattern", patterns, { pattern in
                    Queue.mainQueue().after(0.35, {
                        choose(russian ? "Фон" : "Backdrop", backdrops, { backdrop in
                            Queue.mainQueue().after(0.35, {
                                let alert = UIAlertController(title: russian ? "Номер подарка" : "Gift Number", message: russian ? "Пусто — следующий по счёту" : "Empty: the next one", preferredStyle: .alert)
                                alert.addTextField { field in
                                    field.keyboardType = .numberPad
                                    field.placeholder = "#"
                                }
                                alert.addAction(UIAlertAction(title: presentationData.strings.Common_Cancel, style: .cancel))
                                alert.addAction(UIAlertAction(title: russian ? "Улучшить" : "Upgrade", style: .default, handler: { [weak alert] _ in
                                    let number = alert?.textFields?.first?.text.flatMap { Int32($0) }.flatMap { $0 > 0 ? $0 : nil }
                                    AstraVisualGifts.upgradeChosen(context: context, entry: entry, model: model, pattern: pattern, backdrop: backdrop, number: number, completion: { result in
                                        if case let .upgraded(look) = result {
                                            AstraHaptics.success()
                                            astraToast(context: context, "\(look.model) · \(look.pattern) · \(look.backdrop) #\(look.number)")
                                        } else {
                                            astraToast(context: context, russian ? "Не получилось улучшить" : "Couldn't upgrade")
                                        }
                                    })
                                }))
                                alert.astraFollowTheme(context)
                                astraTopViewController()?.present(alert, animated: true)
                            })
                        })
                    })
                })
            })
        })
    })
}

private func astraRarityName(_ rarity: StarGift.UniqueGift.Attribute.Rarity, isRussian: Bool) -> String {
    switch rarity {
    case let .permille(value):
        return String(format: "%.1f%%", Double(value) / 10.0)
    case .uncommon:
        return isRussian ? "необычный" : "uncommon"
    case .rare:
        return isRussian ? "редкий" : "rare"
    case .epic:
        return isRussian ? "эпический" : "epic"
    case .legendary:
        return isRussian ? "легендарный" : "legendary"
    }
}

/// Crafting, on Telegram's own screen (the gifts put in are used up).
private func astraCraftVisualGift(context: AccountContext, entry: AstraVisualGifts.Entry, push: @escaping (ViewController) -> Void) {
    let isRussian = context.sharedContext.currentPresentationData.with { $0 }.strings.baseLanguageCode.astraUsesRussianTexts
    func text(_ ru: String, _ en: String) -> String {
        return isRussian ? ru : en
    }
    let accountPeerId = context.account.peerId
    let count = AstraVisualGifts.entries(accountPeerId: accountPeerId, peerId: accountPeerId).filter({ $0.meta.unique != nil }).count
    guard count >= AstraVisualGifts.minCraftGifts else {
        let strings = AstraStrings(context.sharedContext.currentPresentationData.with { $0 }.strings)
        astraConfirm(context: context, title: strings.craftNeedsGiftsTitle, text: strings.craftNeedsGiftsText(count: count), action: strings.openGiftShop, isDestructive: false, confirmed: {
            // After the alert has gone.
            Queue.mainQueue().after(0.4, {
                astraOpenGiftShop(context: context)
            })
        })
        return
    }
    let local = AstraVisualGifts.localCraft(context: context)
    let _ = (local.gifts
    |> take(1)
    |> deliverOnMainQueue).start(next: { gifts in
        let reference = StarGiftReference.slug(slug: AstraVisualGifts.craftSlug(entry))
        guard let item = gifts.first(where: { $0.reference == reference }), case let .unique(gift) = item.gift else {
            astraToast(context: context, text("Не получилось. Проверьте интернет и попробуйте ещё раз", "Couldn't do it. Check the connection and try again"))
            return
        }
        push(context.sharedContext.makeAstraCraftScreen(context: context, gift: gift, local: local))
    })
}

public func astraToast(context: AccountContext, _ text: String) {
    let presentationData = context.sharedContext.currentPresentationData.with { $0 }
    context.sharedContext.mainWindow?.present(UndoOverlayController(presentationData: presentationData, content: .info(title: nil, text: text, timeout: nil, customUndoText: nil), elevatedLayout: false, action: { _ in return false }), on: .root, blockInteraction: false, completion: {})
}

/// Telegram's toast with the gift's animation.
private func astraGiftToast(context: AccountContext, item: ProfileGiftsContext.State.StarGift, _ text: String) {
    var file: TelegramMediaFile?
    switch item.gift {
    case let .generic(gift):
        file = gift.file
    case let .unique(gift):
        for attribute in gift.attributes {
            if case let .model(_, model, _, _) = attribute {
                file = model
            }
        }
    }
    guard let file else {
        astraToast(context: context, text)
        return
    }
    let presentationData = context.sharedContext.currentPresentationData.with { $0 }
    context.sharedContext.mainWindow?.present(UndoOverlayController(presentationData: presentationData, content: .sticker(context: context, file: file, loop: false, title: nil, text: text, undoText: nil, customAction: nil), elevatedLayout: false, action: { _ in return false }), on: .root, blockInteraction: false, completion: {})
}

/// Telegram's toast of a pinned or an unpinned gift.
private func astraPinToast(context: AccountContext, item: ProfileGiftsContext.State.StarGift, isPinned: Bool, replacing: String? = nil) {
    let presentationData = context.sharedContext.currentPresentationData.with { $0 }
    let strings = presentationData.strings
    var title: String?
    var text = strings.PeerInfo_Gifts_ToastUnpinned_Text
    if isPinned {
        title = strings.PeerInfo_Gifts_ToastPinned_Title
        if case let .unique(gift) = item.gift {
            title = strings.PeerInfo_Gifts_ToastPinned_TitleNew("\(gift.title) #\(gift.number)").string
        }
        text = replacing.map { strings.PeerInfo_Gifts_ToastPinned_ReplacingText($0).string } ?? strings.PeerInfo_Gifts_ToastPinned_Text
    }
    context.sharedContext.mainWindow?.present(UndoOverlayController(presentationData: presentationData, content: .universal(animation: isPinned ? "anim_toastpin" : "anim_toastunpin", scale: 0.06, colors: [:], title: title, text: text, customUndoText: nil, timeout: 5), elevatedLayout: false, action: { _ in return false }), on: .root, blockInteraction: false, completion: {})
}

/// Telegram's screen that takes a pinned gift off for another one, when all the places are taken.
private func astraReplacePinnedGift(context: AccountContext, entry: AstraVisualGifts.Entry, item: ProfileGiftsContext.State.StarGift, push: @escaping (ViewController) -> Void) {
    let accountPeerId = context.account.peerId
    let isRussian = context.sharedContext.currentPresentationData.with { $0 }.strings.baseLanguageCode.astraUsesRussianTexts
    let pinned = AstraVisualGifts.pinnedEntries(accountPeerId: accountPeerId)
    // The screen names its gifts by Telegram's references; these never leave it.
    func reference(_ ref: String) -> StarGiftReference {
        return .slug(slug: "astra_ref_\(ref)")
    }
    let _ = (combineLatest(pinned.map { astraGiftItem(context: context, peerId: accountPeerId, ref: $0.ref, reference: reference($0.ref)) })
    |> take(1)
    |> deliverOnMainQueue).start(next: { items in
        let items = items.compactMap { $0 }
        guard !items.isEmpty else {
            astraChangeFailed(context: context, .pinLimit, isRussian: isRussian)
            return
        }
        push(GiftUnpinScreen(context: context, gift: item, pinnedGifts: items, completion: { selected in
            guard let old = pinned.first(where: { reference($0.ref) == selected }), let oldItem = items.first(where: { $0.reference == selected }) else {
                return
            }
            AstraVisualGifts.replacePinned(context: context, old: old, with: entry, completion: { result in
                if case .done = result {
                    astraPinToast(context: context, item: item, isPinned: true, replacing: astraGiftName(oldItem.gift))
                } else {
                    astraChangeFailed(context: context, result, isRussian: isRussian)
                }
            })
        }))
    })
}

private func astraGiftName(_ gift: StarGift) -> String {
    switch gift {
    case let .generic(gift):
        return gift.title ?? AstraGiftMessage.gift(id: gift.id)?.title ?? "Gift"
    case let .unique(gift):
        return "\(gift.title) #\(gift.number)"
    }
}

/// The price the user set for a gift of theirs, opened from the gift's table.
private func astraShowGiftPrice(context: AccountContext, ref: String, item: ProfileGiftsContext.State.StarGift, price: String, dismiss: @escaping () -> Void) {
    let presentationData = context.sharedContext.currentPresentationData.with { $0 }
    let strings = AstraStrings(presentationData.strings)
    astraShowCard(context: context, AstraCard(
        header: .icon(name: "Chat/Context Menu/Ton", color: presentationData.theme.list.itemAccentColor),
        title: price,
        subtitle: strings.ownProfileGiftPrice,
        rows: [
            AstraCard.Row(id: "gift", title: strings.cardGift, value: .text(astraGiftName(item.gift))),
            AstraCard.Row(id: "date", title: presentationData.strings.Gift_View_Date, value: .text(stringForMediumDate(timestamp: item.date, strings: presentationData.strings, dateTimeFormat: presentationData.dateTimeFormat)))
        ],
        button: AstraCard.Action(title: strings.cardChange, run: {
            // The gift's screen would keep the old price.
            dismiss()
            Queue.mainQueue().after(0.4, {
                astraAskGiftPrice(context: context, ref: ref)
            })
        }),
        secondaryButton: nil
    ))
}

/// Telegram's alert before something that cannot be undone, or (not `isDestructive`) before something to agree to.
func astraConfirm(context: AccountContext, title: String, text: String, action: String, isDestructive: Bool = true, confirmed: @escaping () -> Void) {
    let strings = context.sharedContext.currentPresentationData.with { $0 }.strings
    let alert = textAlertController(context: context, title: title, text: text, actions: [
        TextAlertAction(type: .genericAction, title: strings.Common_Cancel, action: {}),
        TextAlertAction(type: isDestructive ? .destructiveAction : .defaultAction, title: action, action: confirmed)
    ])
    context.sharedContext.mainWindow?.present(alert, on: .root, blockInteraction: false, completion: {})
}

/// A failed change of a gift, said in a toast.
private func astraChangeFailed(context: AccountContext, _ result: AstraVisualGifts.ChangeResult, isRussian: Bool) {
    switch result {
    case .done:
        break
    case .limit:
        astraToast(context: context, isRussian ? "Сейчас подарить нельзя: можно до 20 подарков в день, до 10 одному человеку и до 100 в одном профиле" : "Can't give it now: up to 20 gifts a day, 10 to one person and 100 on one profile")
    case .pinLimit:
        astraToast(context: context, isRussian ? "Закрепить можно не больше \(AstraVisualGifts.maxPinned) подарков" : "You can pin up to \(AstraVisualGifts.maxPinned) gifts")
    case .failed, .rejected:
        astraToast(context: context, isRussian ? "Не получилось. Проверьте интернет и попробуйте ещё раз" : "Couldn't do it. Check the connection and try again")
    }
}

/// Pins one of the account's own gifts, tapped while the gifts are being put in order.
public func astraPinVisualGift(context: AccountContext, item: ProfileGiftsContext.State.StarGift) {
    let accountPeerId = context.account.peerId
    guard let entry = AstraVisualGifts.entry(accountPeerId: accountPeerId, peerId: accountPeerId, item: item), !entry.meta.isPinned, !entry.meta.isHidden else {
        return
    }
    AstraVisualGifts.setPinned(context: context, entry: entry, pinned: true, completion: { result in
        astraChangeFailed(context: context, result, isRussian: context.sharedContext.currentPresentationData.with { $0 }.strings.baseLanguageCode.astraUsesRussianTexts)
    })
}

/// Puts the account's pinned gifts in the order of `items`.
public func astraOrderPinnedVisualGifts(context: AccountContext, items: [ProfileGiftsContext.State.StarGift]) {
    AstraVisualGifts.setPinnedOrder(context: context, items: items, completion: { result in
        astraChangeFailed(context: context, result, isRussian: context.sharedContext.currentPresentationData.with { $0 }.strings.baseLanguageCode.astraUsesRussianTexts)
    })
}

private func astraWearVisualGift(context: AccountContext, entry: AstraVisualGifts.Entry?) {
    let isRussian = context.sharedContext.currentPresentationData.with { $0 }.strings.baseLanguageCode.astraUsesRussianTexts
    AstraVisualGifts.wear(context: context, entry: entry, completion: { result in
        guard case .done = result else {
            astraChangeFailed(context: context, result, isRussian: isRussian)
            return
        }
        if entry == nil {
            astraToast(context: context, isRussian ? "Подарок снят" : "The gift is off")
            return
        }
        AstraHaptics.success()
        astraToast(context: context, isRussian
            ? "Подарок теперь рядом с вашим именем"
            : "The gift is now beside your name")
    })
}

/// Telegram's question before a gift is passed on, with the gift and who gets it, and a caption for it. Then calls `done`.
private func astraAskCaption(context: AccountContext, peer: EnginePeer, item: ProfileGiftsContext.State.StarGift?, title: String, message: String, isRussian: Bool, done: @escaping (_ text: String, _ anonymous: Bool) -> Void) {
    let presentationData = context.sharedContext.currentPresentationData.with { $0 }
    let inputState = AlertInputFieldComponent.ExternalState()
    let finish: (Bool) -> Void = { anonymous in
        done(String(inputState.value.trimmingCharacters(in: .whitespacesAndNewlines).prefix(255)), anonymous)
    }
    var content: [AnyComponentWithIdentity<AlertComponentEnvironment>] = []
    if let item, case let .generic(gift) = item.gift {
        content.append(AnyComponentWithIdentity(id: "header", component: AnyComponent(AlertTransferHeaderComponent(
            fromComponent: AnyComponentWithIdentity(id: "gift", component: AnyComponent(GiftItemComponent(
                context: context,
                theme: presentationData.theme,
                strings: presentationData.strings,
                peer: nil,
                subject: .starGift(gift: gift, price: ""),
                mode: .thumbnail
            ))),
            toComponent: AnyComponentWithIdentity(id: "user", component: AnyComponent(AvatarComponent(
                context: context,
                theme: presentationData.theme,
                peer: peer
            ))),
            type: .transfer
        ))))
    }
    content.append(AnyComponentWithIdentity(id: "title", component: AnyComponent(AlertTitleComponent(title: title))))
    content.append(AnyComponentWithIdentity(id: "text", component: AnyComponent(AlertTextComponent(content: .plain(message)))))
    content.append(AnyComponentWithIdentity(id: "input", component: AnyComponent(AlertInputFieldComponent(
        context: context,
        placeholder: isRussian ? "Подпись (необязательно)" : "Caption (optional)",
        characterLimit: 255,
        externalState: inputState
    ))))
    let controller = AlertScreen(
        configuration: AlertScreen.Configuration(actionAlignment: .vertical, allowInputInset: true),
        content: content,
        actions: [
            .init(title: isRussian ? "От своего имени" : "With My Name", type: .default, action: {
                finish(false)
            }),
            .init(title: isRussian ? "Анонимно" : "Anonymously", action: {
                finish(true)
            }),
            .init(title: presentationData.strings.Common_Cancel)
        ],
        updatedPresentationData: (presentationData, context.sharedContext.presentationData)
    )
    context.sharedContext.mainWindow?.present(controller, on: .root, blockInteraction: false, completion: {})
}

private func astraTransferVisualGift(context: AccountContext, entry: AstraVisualGifts.Entry, push: @escaping (ViewController) -> Void) {
    let isRussian = context.sharedContext.currentPresentationData.with { $0 }.strings.baseLanguageCode.astraUsesRussianTexts
    let controller = context.sharedContext.makePeerSelectionController(PeerSelectionControllerParams(context: context, filter: [.onlyPrivateChats, .excludeBots, .excludeSavedMessages, .excludeSecretChats, .excludeRecent, .doNotSearchMessages], hasContactSelector: false, title: isRussian ? "Передать подарок" : "Transfer Gift"))
    controller.peerSelected = { [weak controller] peer, _ in
        controller?.dismiss()
        // A person, not a bot or Telegram's service account.
        guard case let .user(user) = peer, user.botInfo == nil, peer.id != context.account.peerId, peer.id.id._internalGetInt64Value() != 777000 else {
            return
        }
        let name = peer.compactDisplayTitle
        let _ = (astraGiftItem(context: context, peerId: context.account.peerId, ref: entry.ref)
        |> delay(0.4, queue: .mainQueue())
        |> deliverOnMainQueue).start(next: { item in
            astraAskCaption(
                context: context,
                peer: peer,
                item: item,
                title: isRussian ? "Передать подарок \(name)?" : "Transfer the gift to \(name)?",
                message: isRussian ? "Подарок уйдёт из вашего профиля в профиль \(name). В чат с \(name) уйдёт сообщение о подарке." : "The gift leaves your profile for \(name)'s. A message about it goes to your chat with \(name).",
                isRussian: isRussian,
                done: { text, anonymous in
                    AstraVisualGifts.transfer(context: context, entry: entry, to: peer.id, text: text, anonymous: anonymous, completion: { result in
                        if case .done = result {
                            AstraHaptics.success()
                            astraToast(context: context, isRussian ? "Подарок передан \(name)" : "The gift went to \(name)")
                            astraOpenGiftChat(context: context, peer: peer)
                        } else {
                            astraChangeFailed(context: context, result, isRussian: isRussian)
                        }
                    })
                }
            )
        })
    }
    push(controller)
}
