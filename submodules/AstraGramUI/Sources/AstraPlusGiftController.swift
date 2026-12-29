import Foundation
import UIKit
import Display
import SwiftSignalKit
import TelegramCore
import TelegramPresentationData
import AccountContext
import AvatarNode
import ComponentFlow
import ButtonComponent
import MultilineTextComponent

private func astraPlusStrings(_ context: AccountContext) -> AstraStrings {
    return AstraStrings(context.sharedContext.currentPresentationData.with { $0 }.strings)
}

/// Picks a person, then opens the gift for them.
func astraPickPlusGift(context: AccountContext, push: (ViewController) -> Void) {
    let picker = context.sharedContext.makePeerSelectionController(PeerSelectionControllerParams(context: context, filter: [.onlyPrivateChats, .excludeBots, .excludeSavedMessages, .excludeSecretChats, .excludeRecent, .doNotSearchMessages], hasContactSelector: false, title: astraPlusStrings(context).plusGift))
    picker.peerSelected = { [weak picker] peer, _ in
        // A person: not a bot, Telegram's service account or a deleted one. The list stays open to pick another.
        guard case let .user(user) = peer, user.botInfo == nil, !peer.isDeleted, peer.id != context.account.peerId, peer.id.id._internalGetInt64Value() != 777000 else {
            astraToast(context: context, astraPlusStrings(context).plusGiftOnlyPeople)
            return
        }
        picker?.dismiss()
        // After the picker has gone.
        Queue.mainQueue().after(0.4, {
            astraOpenPlusGift(context: context, peer: peer)
        })
    }
    push(picker)
}

/// AstraGram Plus for `peer`: what it costs, and Telegram's payment. The server says whether this person can be given it.
public func astraOpenPlusGift(context: AccountContext, peer: EnginePeer) {
    if AstraStreakBot.isLinked(accountPeerId: context.account.peerId) {
        astraTopViewController()?.present(AstraPlusGiftController.sheet(context: context, peer: peer), animated: true)
        return
    }
    let strings = astraPlusStrings(context)
    astraConfirm(context: context, title: strings.moneyConnectTitle, text: strings.plusConnectText(bot: AstraStreakBot.username), action: strings.moneyConnect, isDestructive: false, confirmed: {
        AstraStreakBot.linkSilently(context: context, completion: { _ in
            // The server may take a moment to know the new token.
            Queue.mainQueue().after(5.0, {
                if AstraStreakBot.isLinked(accountPeerId: context.account.peerId) {
                    astraTopViewController()?.present(AstraPlusGiftController.sheet(context: context, peer: peer), animated: true)
                } else {
                    astraToast(context: context, strings.plusFailed)
                }
            })
        })
    })
}

/// Asks the server until it knows of one more gift to this person: it learns of the payment from Telegram.
private func astraWaitForPlusGift(context: AccountContext, peer: EnginePeer, given: Int, attempt: Int = 0) {
    // About three minutes; the bot tells of the gift in any case.
    guard attempt < 60 else {
        return
    }
    Queue.mainQueue().after(3.0, {
        AstraStreakBot.publicRequest(path: "/api/plus", accountPeerId: context.account.peerId, body: ["gifted": NSNumber(value: peer.id.id._internalGetInt64Value())], completion: { object, _ in
            Queue.mainQueue().async {
                let now = ((object?["gift"] as? [String: Any])?["given"] as? NSNumber)?.intValue ?? 0
                if now > given {
                    AstraHaptics.success()
                    astraToast(context: context, astraPlusStrings(context).plusGiftDone(peer.compactDisplayTitle))
                } else {
                    astraWaitForPlusGift(context: context, peer: peer, given: given, attempt: attempt + 1)
                }
            }
        })
    })
}

/// The gift's sheet: the person in a Plus frame, a month or 12 months, and the button that opens Telegram's payment.
private final class AstraPlusGiftController: UIViewController {
    private struct Offer {
        var month: Int
        var year: Int
        var given: Int
    }

    private enum State {
        case loading
        case ready(Offer)
        /// Why this person cannot be given Plus, or what went wrong.
        case unavailable(String)
    }

    private static let avatarSize: CGFloat = 100.0
    private static let buttonHeight: CGFloat = 52.0

    private let context: AccountContext
    private let peer: EnginePeer
    private let presentationData: PresentationData
    private let strings: AstraStrings
    private let avatarDisposable = MetaDisposable()

    private var state: State = .loading
    private var isYear = true
    private var isPaying = false

    private let scrollView = UIScrollView()
    private let stack = UIStackView()
    private let options = UIStackView()
    private let yearOption: AstraPlusGiftOption
    private let monthOption: AstraPlusGiftOption
    private let footer = UILabel()
    private let button = ComponentView<Empty>()
    private let buttonView = UIView()
    private var contentHeight: CGFloat = 0.0

    private init(context: AccountContext, peer: EnginePeer) {
        self.context = context
        self.peer = peer
        self.presentationData = context.sharedContext.currentPresentationData.with { $0 }
        self.strings = AstraStrings(self.presentationData.strings)
        self.yearOption = AstraPlusGiftOption(theme: self.presentationData.theme)
        self.monthOption = AstraPlusGiftOption(theme: self.presentationData.theme)
        super.init(nibName: nil, bundle: nil)
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    deinit {
        self.avatarDisposable.dispose()
    }

    /// The sheet in its navigation bar, as tall as what it shows.
    static func sheet(context: AccountContext, peer: EnginePeer) -> UIViewController {
        let controller = AstraPlusGiftController(context: context, peer: peer)
        let navigation = UINavigationController(rootViewController: controller)
        navigation.modalPresentationStyle = .pageSheet
        navigation.overrideUserInterfaceStyle = controller.presentationData.theme.overallDarkAppearance ? .dark : .light
        if #available(iOS 16.0, *), let sheet = navigation.sheetPresentationController {
            sheet.detents = [.custom(resolver: { [weak controller] context in
                guard let height = controller?.contentHeight, height > 0.0 else {
                    return context.maximumDetentValue * 0.7
                }
                return min(height, context.maximumDetentValue)
            })]
        }
        return navigation
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        let theme = self.presentationData.theme
        self.view.backgroundColor = theme.list.modalBlocksBackgroundColor

        let appearance = UINavigationBarAppearance()
        appearance.configureWithTransparentBackground()
        self.navigationItem.standardAppearance = appearance
        self.navigationItem.scrollEdgeAppearance = appearance
        let closeItem = UIBarButtonItem(systemItem: .close, primaryAction: UIAction(handler: { [weak self] _ in
            self?.dismiss(animated: true)
        }))
        closeItem.tintColor = theme.list.itemPrimaryTextColor
        self.navigationItem.leftBarButtonItem = closeItem

        self.scrollView.showsVerticalScrollIndicator = false
        self.scrollView.alwaysBounceVertical = false
        self.view.addSubview(self.scrollView)
        self.view.addSubview(self.buttonView)
        self.stack.axis = .vertical
        self.scrollView.addSubview(self.stack)

        let avatar = self.makeAvatar()
        self.stack.addArrangedSubview(avatar)
        self.stack.setCustomSpacing(16.0, after: avatar)
        let title = self.label(self.strings.plusGiftTitle, font: Font.bold(24.0), color: theme.list.itemPrimaryTextColor)
        self.stack.addArrangedSubview(title)
        self.stack.setCustomSpacing(6.0, after: title)
        let subtitle = self.label(self.strings.plusGiftText(self.peer.compactDisplayTitle), font: Font.regular(16.0), color: theme.list.itemSecondaryTextColor)
        self.stack.addArrangedSubview(subtitle)
        self.stack.setCustomSpacing(24.0, after: subtitle)

        self.options.axis = .vertical
        self.options.spacing = 10.0
        for (option, isYear) in [(self.yearOption, true), (self.monthOption, false)] {
            option.heightAnchor.constraint(equalToConstant: 60.0).isActive = true
            option.addAction(UIAction(handler: { [weak self] _ in
                guard let self, !self.isPaying, self.isYear != isYear else {
                    return
                }
                self.isYear = isYear
                AstraHaptics.toggle()
                self.updateContent()
            }), for: .touchUpInside)
            self.options.addArrangedSubview(option)
        }
        self.stack.addArrangedSubview(self.options)
        self.stack.setCustomSpacing(16.0, after: self.options)
        self.footer.font = Font.regular(13.0)
        self.footer.textColor = theme.list.freeTextColor
        self.footer.textAlignment = .center
        self.footer.numberOfLines = 0
        self.stack.addArrangedSubview(self.footer)

        self.updateContent()
        self.load()
    }

    private func label(_ text: String, font: UIFont, color: UIColor) -> UILabel {
        let label = UILabel()
        label.text = text
        label.font = font
        label.textColor = color
        label.textAlignment = .center
        label.numberOfLines = 0
        return label
    }

    private func makeAvatar() -> UIView {
        let size = AstraPlusGiftController.avatarSize
        let outset = AstraPlusFrameView.outset
        let container = UIView()
        let avatar = UIImageView()
        let ring = AstraPlusFrameView(frame: CGRect(x: 0.0, y: 0.0, width: size + outset * 2.0, height: size + outset * 2.0))
        ring.update(style: .neon)
        for view in [ring, avatar] {
            view.translatesAutoresizingMaskIntoConstraints = false
            container.addSubview(view)
        }
        NSLayoutConstraint.activate([
            container.heightAnchor.constraint(equalToConstant: size + outset * 2.0),
            ring.widthAnchor.constraint(equalToConstant: size + outset * 2.0),
            ring.heightAnchor.constraint(equalToConstant: size + outset * 2.0),
            ring.centerXAnchor.constraint(equalTo: container.centerXAnchor),
            ring.centerYAnchor.constraint(equalTo: container.centerYAnchor),
            avatar.widthAnchor.constraint(equalToConstant: size),
            avatar.heightAnchor.constraint(equalToConstant: size),
            avatar.centerXAnchor.constraint(equalTo: container.centerXAnchor),
            avatar.centerYAnchor.constraint(equalTo: container.centerYAnchor)
        ])
        self.avatarDisposable.set((peerAvatarCompleteImage(account: self.context.account, peer: self.peer, size: CGSize(width: size, height: size), font: avatarPlaceholderFont(size: 42.0), fullSize: true)
        |> deliverOnMainQueue).start(next: { [weak avatar] image in
            if let image {
                avatar?.image = image
            }
        }))
        return container
    }

    private var peerId: NSNumber {
        return NSNumber(value: self.peer.id.id._internalGetInt64Value())
    }

    private func request(_ body: [String: Any], completion: @escaping ([String: Any]?, Int) -> Void) {
        var body = body
        body["giftTo"] = self.peerId
        body["lang"] = self.presentationData.strings.baseLanguageCode.astraUsesRussianTexts ? "ru" : "en"
        AstraStreakBot.publicRequest(path: "/api/plus", accountPeerId: self.context.account.peerId, body: body, withErrors: true, completion: { object, status in
            Queue.mainQueue().async {
                completion(object, status)
            }
        })
    }

    private func load() {
        self.request([:], completion: { [weak self] object, _ in
            guard let self else {
                return
            }
            func int(_ value: Any?) -> Int {
                return (value as? NSNumber)?.intValue ?? 0
            }
            if let gift = object?["gift"] as? [String: Any], let prices = object?["prices"] as? [String: Any], int(prices["month"]) > 0, int(prices["year"]) > 0 {
                if let problem = gift["problem"] as? String {
                    self.state = .unavailable(problem)
                } else {
                    self.state = .ready(Offer(month: int(prices["month"]), year: int(prices["year"]), given: int(gift["given"])))
                }
            } else {
                self.state = .unavailable(self.strings.plusFailed)
            }
            self.updateContent()
        })
    }

    private func updateContent() {
        switch self.state {
        case .loading:
            self.options.isHidden = false
            self.yearOption.update(title: self.strings.plusGiftYear, price: "", discount: nil, isSelected: self.isYear)
            self.monthOption.update(title: self.strings.plusGiftMonth, price: "", discount: nil, isSelected: !self.isYear)
            self.footer.text = self.strings.plusGiftHint
        case let .ready(offer):
            self.options.isHidden = false
            // Rounded down: never more than it is.
            let discount = (offer.month * 12 - offer.year) * 100 / (offer.month * 12)
            self.yearOption.update(title: self.strings.plusGiftYear, price: "\(offer.year) ⭐️", discount: discount > 0 ? "−\(discount)%" : nil, isSelected: self.isYear)
            self.monthOption.update(title: self.strings.plusGiftMonth, price: "\(offer.month) ⭐️", discount: nil, isSelected: !self.isYear)
            self.footer.text = self.strings.plusGiftHint
        case let .unavailable(text):
            self.options.isHidden = true
            self.footer.text = text
        }
        self.view.setNeedsLayout()
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        let size = self.view.bounds.size
        guard size.width > 0.0 else {
            return
        }
        let insets = self.view.safeAreaInsets
        let sideInset: CGFloat = 16.0 + max(insets.left, insets.right)
        let buttonHeight = AstraPlusGiftController.buttonHeight
        self.buttonView.frame = CGRect(x: sideInset + 8.0, y: size.height - insets.bottom - 12.0 - buttonHeight, width: size.width - (sideInset + 8.0) * 2.0, height: buttonHeight)
        self.updateButton()

        let width = size.width - sideInset * 2.0
        let stackHeight = ceil(self.stack.systemLayoutSizeFitting(CGSize(width: width, height: 0.0), withHorizontalFittingPriority: .required, verticalFittingPriority: .fittingSizeLevel).height)
        self.scrollView.frame = CGRect(x: 0.0, y: 0.0, width: size.width, height: max(0.0, self.buttonView.frame.minY - 12.0))
        self.stack.frame = CGRect(x: sideInset, y: 0.0, width: width, height: stackHeight)
        self.scrollView.contentSize = CGSize(width: size.width, height: stackHeight)

        // The sheet's height leaves out the bottom safe area, which UIKit adds itself.
        let height = insets.top + stackHeight + 12.0 + buttonHeight + 12.0
        if abs(height - self.contentHeight) > 0.5 {
            self.contentHeight = height
            if #available(iOS 16.0, *) {
                self.navigationController?.sheetPresentationController?.invalidateDetents()
            }
        }
    }

    private func updateButton() {
        let theme = self.presentationData.theme
        let title: String
        var isLoading = self.isPaying
        switch self.state {
        case .loading:
            title = self.strings.plusGift
            isLoading = true
        case let .ready(offer):
            title = self.strings.plusGiftFor("# \(self.isYear ? offer.year : offer.month)")
        case .unavailable:
            title = self.presentationData.strings.Common_OK
        }
        let size = self.button.update(
            transition: .immediate,
            component: AnyComponent(ButtonComponent(
                background: ButtonComponent.Background(
                    style: .glass,
                    color: theme.list.itemCheckColors.fillColor,
                    foreground: theme.list.itemCheckColors.foregroundColor,
                    pressedColor: theme.list.itemCheckColors.fillColor.withMultipliedAlpha(0.9)
                ),
                content: AnyComponentWithIdentity(
                    id: AnyHashable(title),
                    component: AnyComponent(MultilineTextComponent(text: .plain(astraStarsText(title, font: Font.semibold(17.0), color: theme.list.itemCheckColors.foregroundColor))))
                ),
                isEnabled: true,
                displaysProgress: isLoading,
                action: { [weak self] in
                    self?.proceed()
                },
                // The "#" is drawn as a star.
                accessibility: ComponentAccessibility(label: title.replacingOccurrences(of: "# ", with: "⭐️ "))
            )),
            environment: {},
            containerSize: self.buttonView.bounds.size
        )
        if let view = self.button.view {
            if view.superview == nil {
                self.buttonView.addSubview(view)
            }
            view.frame = CGRect(origin: .zero, size: size)
        }
    }

    private func proceed() {
        let offer: Offer
        switch self.state {
        case .loading:
            return
        case .unavailable:
            self.dismiss(animated: true)
            return
        case let .ready(value):
            offer = value
        }
        guard !self.isPaying else {
            return
        }
        self.isPaying = true
        self.view.setNeedsLayout()
        self.request(["buy": self.isYear ? "year" : "month"], completion: { [weak self] object, _ in
            // Closed meanwhile: nothing to pay for.
            guard let self, self.viewIfLoaded?.window != nil else {
                return
            }
            self.isPaying = false
            guard let link = object?["link"] as? String, link.hasPrefix("https://t.me/") else {
                // The server says why it does not sell.
                self.state = .unavailable((object?["message"] as? String) ?? self.strings.plusFailed)
                self.updateContent()
                return
            }
            let context = self.context
            let peer = self.peer
            // Telegram's payment opens in the app's own window, under this sheet.
            self.dismiss(animated: true, completion: {
                let presentationData = context.sharedContext.currentPresentationData.with { $0 }
                context.sharedContext.openExternalUrl(context: context, urlContext: .generic, url: link, forceExternal: false, presentationData: presentationData, navigationController: context.sharedContext.mainWindow?.viewController as? NavigationController, dismissInput: {})
                astraWaitForPlusGift(context: context, peer: peer, given: offer.given)
            })
        })
    }
}

/// One term of the gift: a check, its name, how much it saves and its price.
private final class AstraPlusGiftOption: UIControl {
    private let theme: PresentationTheme
    private let check = UIImageView()
    private let titleLabel = UILabel()
    private let discountLabel = UILabel()
    private let discountView = UIView()
    private let priceLabel = UILabel()

    init(theme: PresentationTheme) {
        self.theme = theme
        super.init(frame: CGRect())

        self.backgroundColor = theme.list.itemModalBlocksBackgroundColor
        self.layer.cornerRadius = 26.0
        self.layer.cornerCurve = .continuous
        self.titleLabel.font = Font.semibold(17.0)
        self.titleLabel.textColor = theme.list.itemPrimaryTextColor
        self.titleLabel.adjustsFontSizeToFitWidth = true
        self.titleLabel.minimumScaleFactor = 0.8
        self.priceLabel.font = Font.regular(17.0)
        self.priceLabel.textColor = theme.list.itemSecondaryTextColor
        self.priceLabel.setContentCompressionResistancePriority(.required, for: .horizontal)
        self.priceLabel.setContentHuggingPriority(.required, for: .horizontal)
        self.discountLabel.font = Font.semibold(13.0)
        self.discountLabel.textColor = theme.list.itemCheckColors.foregroundColor
        self.discountLabel.translatesAutoresizingMaskIntoConstraints = false
        self.discountView.backgroundColor = theme.list.itemCheckColors.fillColor
        self.discountView.layer.cornerRadius = 7.0
        self.discountView.addSubview(self.discountLabel)
        self.discountLabel.setContentCompressionResistancePriority(.required, for: .horizontal)
        self.discountLabel.setContentHuggingPriority(.required, for: .horizontal)
        self.check.contentMode = .center
        self.check.setContentHuggingPriority(.required, for: .horizontal)
        self.check.setContentCompressionResistancePriority(.required, for: .horizontal)

        let row = UIStackView(arrangedSubviews: [self.check, self.titleLabel, self.discountView, UIView(), self.priceLabel])
        row.axis = .horizontal
        row.alignment = .center
        row.spacing = 10.0
        row.isUserInteractionEnabled = false
        row.translatesAutoresizingMaskIntoConstraints = false
        self.addSubview(row)
        NSLayoutConstraint.activate([
            row.leadingAnchor.constraint(equalTo: self.leadingAnchor, constant: 16.0),
            row.trailingAnchor.constraint(equalTo: self.trailingAnchor, constant: -18.0),
            row.topAnchor.constraint(equalTo: self.topAnchor),
            row.bottomAnchor.constraint(equalTo: self.bottomAnchor),
            self.discountLabel.leadingAnchor.constraint(equalTo: self.discountView.leadingAnchor, constant: 6.0),
            self.discountLabel.trailingAnchor.constraint(equalTo: self.discountView.trailingAnchor, constant: -6.0),
            self.discountLabel.topAnchor.constraint(equalTo: self.discountView.topAnchor, constant: 2.0),
            self.discountLabel.bottomAnchor.constraint(equalTo: self.discountView.bottomAnchor, constant: -2.0)
        ])
        self.isAccessibilityElement = true
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    func update(title: String, price: String, discount: String?, isSelected: Bool) {
        self.titleLabel.text = title
        self.priceLabel.text = price
        self.discountLabel.text = discount
        self.discountView.isHidden = discount == nil
        let symbol = UIImage(systemName: isSelected ? "checkmark.circle.fill" : "circle", withConfiguration: UIImage.SymbolConfiguration(pointSize: 22.0, weight: .regular))
        self.check.image = symbol
        self.check.tintColor = isSelected ? self.theme.list.itemCheckColors.fillColor : self.theme.list.itemCheckColors.strokeColor
        self.accessibilityLabel = [title, price, discount].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: ", ")
        self.accessibilityTraits = isSelected ? [.button, .selected] : .button
    }

    override var isHighlighted: Bool {
        didSet {
            self.alpha = self.isHighlighted ? 0.7 : 1.0
        }
    }
}
