import Foundation
import UIKit
import Display
import SwiftSignalKit
import TelegramCore
import TelegramPresentationData
import AccountContext
import AppBundle
import ComponentFlow
import ButtonComponent
import MultilineTextComponent
import GiftAnimationComponent

/// `string` with its "#" drawn as Telegram's star, in `color` like the text.
public func astraStarsText(_ string: String, font: UIFont, color: UIColor) -> NSAttributedString {
    let result = NSMutableAttributedString(string: string, font: font, textColor: color, paragraphAlignment: .center)
    if let range = string.range(of: "#"), let star = generateTintedImage(image: UIImage(bundleImageName: "Item List/PremiumIcon"), color: color) {
        let range = NSRange(range, in: string)
        result.addAttribute(.attachment, value: star, range: range)
        result.addAttribute(.baselineOffset, value: 1.5, range: range)
        result.addAttribute(.kern, value: 2.0, range: range)
        // The star is wider than the "#" it is drawn over.
        if range.location > 0 {
            result.addAttribute(.kern, value: 3.0, range: NSRange(location: range.location - 1, length: 1))
        }
    }
    return result
}

/// The stars at the top right of the gift shop and of the gift's sheet: a tap offers to add some and shows their history.
func astraVisualStarsBarItem(context: AccountContext, theme: PresentationTheme) -> UIBarButtonItem {
    let isRussian = context.sharedContext.currentPresentationData.with { $0 }.strings.baseLanguageCode.astraUsesRussianTexts
    let number = AstraVisualStars.number(AstraVisualStars.balance(accountPeerId: context.account.peerId))
    var configuration = UIButton.Configuration.plain()
    configuration.image = UIImage(bundleImageName: "Premium/Stars/StarMedium")?.withRenderingMode(.alwaysOriginal)
    configuration.imagePadding = 4.0
    configuration.contentInsets = NSDirectionalEdgeInsets(top: 6.0, leading: 8.0, bottom: 6.0, trailing: 10.0)
    configuration.baseForegroundColor = theme.list.itemPrimaryTextColor
    var title = AttributedString(number)
    title.font = Font.with(size: 17.0, weight: .semibold, traits: .monospacedNumbers)
    configuration.attributedTitle = title
    configuration.titleLineBreakMode = .byTruncatingTail
    let button = UIButton(configuration: configuration)
    let strings = AstraStrings(context.sharedContext.currentPresentationData.with { $0 }.strings)
    button.menu = UIMenu(children: [
        UIAction(title: strings.moneyTopUp, image: UIImage(systemName: "plus"), handler: { _ in
            astraLeaveGiftShop(then: {
                astraTopUpStars(context: context)
            })
        }),
        UIAction(title: strings.starsHistory, image: UIImage(systemName: "clock"), handler: { _ in
            astraLeaveGiftShop(then: {
                (context.sharedContext.mainWindow?.viewController as? NavigationController)?.pushViewController(astraStarsHistoryController(context: context))
            })
        })
    ])
    button.showsMenuAsPrimaryAction = true
    button.accessibilityLabel = isRussian ? "Звёзды: \(number)" : "Stars: \(number)"
    return UIBarButtonItem(customView: button)
}

/// The gift shop's purchase: one gift, for the account itself or for `giftTo`, in the look of Telegram's own screen that
/// sends a gift. A sheet of UIKit's, as the shop under it is: the app's own screens show below both.
final class AstraGiftSheetController: UIViewController, UITextFieldDelegate {
    private static let maxCaptionLength = 255

    private let context: AccountContext
    private let gift: StarGift.Gift
    private let giftTo: EnginePeer?
    /// The gift is on the profile: the sheet closes itself for an own one, and is closed with the shop for another's.
    private let completed: () -> Void
    private let presentationData: PresentationData
    private let isRussian: Bool
    private var balanceDisposable: Disposable?
    private var inProgress = false

    private let scrollView = UIScrollView()
    private let stack = UIStackView()
    private let animation = ComponentView<Empty>()
    private let animationView = UIView()
    private let captionField = UITextField()
    private let hideNameSwitch = UISwitch()
    private let button = ComponentView<Empty>()
    private let buttonView = UIView()
    private var contentHeight: CGFloat = 0.0

    init(context: AccountContext, gift: StarGift.Gift, giftTo: EnginePeer?, completed: @escaping () -> Void) {
        self.context = context
        self.gift = gift
        self.giftTo = giftTo
        self.completed = completed
        self.presentationData = context.sharedContext.currentPresentationData.with { $0 }
        self.isRussian = self.presentationData.strings.baseLanguageCode.astraUsesRussianTexts
        super.init(nibName: nil, bundle: nil)
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    deinit {
        self.balanceDisposable?.dispose()
    }

    /// The sheet in its navigation bar, as tall as what it shows.
    static func sheet(context: AccountContext, gift: StarGift.Gift, giftTo: EnginePeer?, completed: @escaping () -> Void) -> UIViewController {
        let controller = AstraGiftSheetController(context: context, gift: gift, giftTo: giftTo, completed: completed)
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

    private func text(_ ru: String, _ en: String) -> String {
        return self.isRussian ? ru : en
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
            guard let self, !self.inProgress else {
                return
            }
            self.dismiss(animated: true)
        }))
        closeItem.tintColor = theme.list.itemPrimaryTextColor
        self.navigationItem.leftBarButtonItem = closeItem
        self.balanceDisposable = (AstraOwnProfile.changes
        |> deliverOnMainQueue).start(next: { [weak self] _ in
            self?.updateBalance()
        })
        self.updateBalance()

        self.scrollView.keyboardDismissMode = .interactive
        self.scrollView.showsVerticalScrollIndicator = false
        self.scrollView.alwaysBounceVertical = false
        self.view.addSubview(self.scrollView)
        self.buttonView.translatesAutoresizingMaskIntoConstraints = false
        self.view.addSubview(self.buttonView)
        NSLayoutConstraint.activate([
            self.buttonView.leadingAnchor.constraint(equalTo: self.view.safeAreaLayoutGuide.leadingAnchor, constant: 24.0),
            self.buttonView.trailingAnchor.constraint(equalTo: self.view.safeAreaLayoutGuide.trailingAnchor, constant: -24.0),
            self.buttonView.heightAnchor.constraint(equalToConstant: 52.0),
            // Over the keyboard, whose guide is the bottom safe area while it is hidden.
            self.buttonView.bottomAnchor.constraint(equalTo: self.view.keyboardLayoutGuide.topAnchor, constant: -12.0)
        ])
        self.stack.axis = .vertical
        self.stack.spacing = 0.0
        self.scrollView.addSubview(self.stack)

        self.stack.addArrangedSubview(self.animationView)
        self.stack.setCustomSpacing(12.0, after: self.animationView)
        let title = self.label(self.gift.title ?? self.text("Подарок", "Gift"), font: Font.bold(24.0), color: theme.list.itemPrimaryTextColor)
        self.stack.addArrangedSubview(title)
        self.stack.setCustomSpacing(4.0, after: title)
        let subtitle = self.label(
            self.giftTo.map { self.text("Подарок для \($0.compactDisplayTitle)", "A gift for \($0.compactDisplayTitle)") } ?? self.text("В ваш профиль", "For your profile"),
            font: Font.regular(16.0),
            color: theme.list.itemSecondaryTextColor
        )
        self.stack.addArrangedSubview(subtitle)
        self.stack.setCustomSpacing(24.0, after: subtitle)

        if let giftTo = self.giftTo {
            self.captionField.font = Font.regular(17.0)
            self.captionField.textColor = theme.list.itemPrimaryTextColor
            self.captionField.tintColor = theme.list.itemAccentColor
            self.captionField.keyboardAppearance = theme.rootController.keyboardColor.keyboardAppearance
            self.captionField.attributedPlaceholder = NSAttributedString(string: self.text("Подпись (необязательно)", "Caption (optional)"), font: Font.regular(17.0), textColor: theme.list.itemPlaceholderTextColor)
            self.captionField.autocapitalizationType = .sentences
            self.captionField.returnKeyType = .done
            self.captionField.clearButtonMode = .whileEditing
            self.captionField.delegate = self
            let captionCard = self.card([self.captionField])
            self.stack.addArrangedSubview(captionCard)
            self.stack.setCustomSpacing(16.0, after: captionCard)

            let hideNameLabel = UILabel()
            hideNameLabel.text = self.presentationData.strings.Gift_Send_HideMyName
            hideNameLabel.font = Font.regular(17.0)
            hideNameLabel.textColor = theme.list.itemPrimaryTextColor
            hideNameLabel.adjustsFontSizeToFitWidth = true
            hideNameLabel.minimumScaleFactor = 0.8
            self.hideNameSwitch.onTintColor = theme.list.itemSwitchColors.contentColor
            self.hideNameSwitch.accessibilityLabel = hideNameLabel.text
            self.hideNameSwitch.setContentCompressionResistancePriority(.required, for: .horizontal)
            self.hideNameSwitch.setContentHuggingPriority(.required, for: .horizontal)
            let hideNameCard = self.card([hideNameLabel, self.hideNameSwitch])
            self.stack.addArrangedSubview(hideNameCard)
            self.stack.setCustomSpacing(8.0, after: hideNameCard)

            let name = giftTo.compactDisplayTitle
            let info = self.label(self.text("Если скрыть, ваше имя увидит только \(name).", "If hidden, only \(name) sees your name."), font: Font.regular(13.0), color: theme.list.freeTextColor)
            info.textAlignment = .natural
            let infoContainer = UIStackView(arrangedSubviews: [info])
            infoContainer.isLayoutMarginsRelativeArrangement = true
            infoContainer.layoutMargins = UIEdgeInsets(top: 0.0, left: 16.0, bottom: 0.0, right: 16.0)
            self.stack.addArrangedSubview(infoContainer)
            self.stack.setCustomSpacing(20.0, after: infoContainer)
        }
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

    private func card(_ views: [UIView]) -> UIView {
        let card = UIStackView(arrangedSubviews: views)
        card.axis = .horizontal
        card.alignment = .center
        card.spacing = 12.0
        card.isLayoutMarginsRelativeArrangement = true
        card.layoutMargins = UIEdgeInsets(top: 0.0, left: 16.0, bottom: 0.0, right: 16.0)
        card.backgroundColor = self.presentationData.theme.list.itemModalBlocksBackgroundColor
        card.layer.cornerRadius = 26.0
        card.layer.cornerCurve = .continuous
        card.heightAnchor.constraint(equalToConstant: 52.0).isActive = true
        return card
    }

    private func updateBalance() {
        self.navigationItem.rightBarButtonItem = astraVisualStarsBarItem(context: self.context, theme: self.presentationData.theme)
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        let size = self.view.bounds.size
        guard size.width > 0.0 else {
            return
        }
        let sideInset: CGFloat = 16.0 + max(self.view.safeAreaInsets.left, self.view.safeAreaInsets.right)
        let animationHeight: CGFloat = 128.0

        self.updateButton(width: self.buttonView.bounds.width)

        let stackSize = self.stackSize(width: size.width - sideInset * 2.0, animationHeight: animationHeight)
        let scrollFrame = CGRect(x: 0.0, y: 0.0, width: size.width, height: max(0.0, self.buttonView.frame.minY - 12.0))
        let scrollFrameChanged = self.scrollView.frame != scrollFrame
        self.scrollView.frame = scrollFrame
        self.stack.frame = CGRect(origin: CGPoint(x: sideInset, y: 0.0), size: stackSize)
        self.scrollView.contentSize = CGSize(width: size.width, height: stackSize.height)
        // On a small screen the keyboard leaves less room than the content takes.
        if scrollFrameChanged, self.captionField.isFirstResponder {
            self.stack.layoutIfNeeded()
            self.scrollView.scrollRectToVisible(self.captionField.convert(self.captionField.bounds.insetBy(dx: 0.0, dy: -20.0), to: self.scrollView), animated: false)
        }

        let animationSize = CGSize(width: animationHeight, height: animationHeight)
        let _ = self.animation.update(
            transition: .immediate,
            component: AnyComponent(GiftAnimationComponent(context: self.context, theme: self.presentationData.theme, file: self.gift.file)),
            environment: {},
            containerSize: animationSize
        )
        if let view = self.animation.view {
            if view.superview == nil {
                self.animationView.addSubview(view)
            }
            view.frame = CGRect(origin: CGPoint(x: floor((stackSize.width - animationSize.width) / 2.0), y: 0.0), size: animationSize)
        }

        // The sheet's height leaves out the bottom safe area, which UIKit adds itself.
        let height = self.view.safeAreaInsets.top + stackSize.height + 12.0 + 52.0 + 12.0
        if abs(height - self.contentHeight) > 0.5 {
            self.contentHeight = height
            if #available(iOS 16.0, *) {
                self.navigationController?.sheetPresentationController?.invalidateDetents()
            }
        }
    }

    private var animationHeightConstraint: NSLayoutConstraint?

    private func stackSize(width: CGFloat, animationHeight: CGFloat) -> CGSize {
        if self.animationHeightConstraint == nil {
            let constraint = self.animationView.heightAnchor.constraint(equalToConstant: animationHeight)
            constraint.isActive = true
            self.animationHeightConstraint = constraint
        }
        let size = self.stack.systemLayoutSizeFitting(CGSize(width: width, height: 0.0), withHorizontalFittingPriority: .required, verticalFittingPriority: .fittingSizeLevel)
        return CGSize(width: width, height: ceil(size.height))
    }

    private func updateButton(width: CGFloat) {
        let theme = self.presentationData.theme
        let price = AstraVisualStars.number(self.gift.price)
        let title = self.giftTo == nil ? self.text("Купить за # \(price)", "Buy for # \(price)") : self.text("Подарить за # \(price)", "Give for # \(price)")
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
                displaysProgress: self.inProgress,
                action: { [weak self] in
                    self?.proceed()
                },
                // The "#" is drawn as a star.
                accessibility: ComponentAccessibility(label: title.replacingOccurrences(of: "# ", with: "⭐️ "))
            )),
            environment: {},
            containerSize: CGSize(width: width, height: 52.0)
        )
        if let view = self.button.view {
            if view.superview == nil {
                self.buttonView.addSubview(view)
            }
            view.frame = CGRect(origin: .zero, size: size)
        }
    }

    private func setInProgress(_ value: Bool) {
        self.inProgress = value
        // Neither a swipe nor the close button while the gift is on its way.
        self.isModalInPresentation = value
        self.navigationController?.isModalInPresentation = value
        self.navigationItem.leftBarButtonItem?.isEnabled = !value
        self.captionField.isEnabled = !value
        self.hideNameSwitch.isEnabled = !value
        self.view.setNeedsLayout()
    }

    private func proceed() {
        guard !self.inProgress else {
            return
        }
        self.view.endEditing(true)
        self.setInProgress(true)
        let finished: (Bool) -> Void = { [weak self] done in
            guard let self else {
                return
            }
            self.setInProgress(false)
            if done {
                self.completed()
            }
        }
        if let giftTo = self.giftTo {
            let caption = (self.captionField.text ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            astraGiveVisualGiftFromSetup(context: self.context, peerId: giftTo.id, gift: self.gift, text: caption, anonymous: self.hideNameSwitch.isOn, completion: finished)
        } else {
            astraBuyOwnVisualGift(context: self.context, gift: self.gift, completion: finished)
        }
    }

    func textFieldShouldReturn(_ textField: UITextField) -> Bool {
        textField.resignFirstResponder()
        return false
    }

    func textField(_ textField: UITextField, shouldChangeCharactersIn range: NSRange, replacementString string: String) -> Bool {
        let current = textField.text ?? ""
        guard let range = Range(range, in: current) else {
            return false
        }
        let updated = current.replacingCharacters(in: range, with: string)
        return updated.count <= AstraGiftSheetController.maxCaptionLength || updated.count < current.count
    }
}
