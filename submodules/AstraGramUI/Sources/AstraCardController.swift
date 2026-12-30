import Foundation
import UIKit
import Display
import SwiftSignalKit
import TelegramCore
import TelegramPresentationData
import AccountContext
import ComponentFlow
import ViewControllerComponent
import SheetComponent
import ButtonComponent
import GlassBarButtonComponent
import BundleIconComponent
import MultilineTextComponent
import BalancedTextComponent
import TableComponent
import PremiumDiamondComponent
import AvatarComponent
import TelegramStringFormatting
import UndoUI

/// What a card says: Telegram's transaction card (a header, an amount, a table, a button) for AstraGram's own values.
struct AstraCard {
    enum Header {
        /// Telegram's turning Gram crystal.
        case gram
        /// A round badge with an icon of the app's.
        case icon(name: String, color: UIColor)
    }

    enum Value {
        case text(String)
        /// A number of an operation, copied on a tap; `copied` says so.
        case copy(String, copied: String)
        /// Opens something once the card has gone.
        case link(String, open: () -> Void)
        /// A person, who opens on a tap; `send` adds Telegram's "send" beside the name.
        case peer(EnginePeer, open: () -> Void, send: (() -> Void)?)
    }

    struct Row {
        let id: String
        let title: String
        let value: Value
    }

    struct Action {
        let title: String
        let run: () -> Void
    }

    var header: Header
    /// In nanograms, negative for one that left.
    var amount: Int64?
    var title: String?
    /// The grey line under the amount or the title.
    var subtitle: String?
    var text: String?
    var rows: [Row] = []
    /// The main button runs its action once the card has gone.
    var button: Action
    var secondaryButton: Action?
}

private final class AstraCardContentComponent: Component {
    typealias EnvironmentType = ViewControllerComponentContainer.Environment

    let context: AccountContext
    let card: AstraCard
    let dismiss: ((() -> Void)?) -> Void

    init(context: AccountContext, card: AstraCard, dismiss: @escaping ((() -> Void)?) -> Void) {
        self.context = context
        self.card = card
        self.dismiss = dismiss
    }

    // A card never changes while it is shown.
    static func ==(lhs: AstraCardContentComponent, rhs: AstraCardContentComponent) -> Bool {
        return lhs.context === rhs.context
    }

    final class View: UIView {
        private let closeButton = ComponentView<Empty>()
        private let gram = ComponentView<Empty>()
        private let iconBackground = ComponentView<Empty>()
        private let icon = ComponentView<Empty>()
        private let amount = ComponentView<Empty>()
        private let title = ComponentView<Empty>()
        private let subtitle = ComponentView<Empty>()
        private let text = ComponentView<Empty>()
        private let table = ComponentView<Empty>()
        private let button = ComponentView<Empty>()
        private let secondaryButton = ComponentView<Empty>()

        override init(frame: CGRect) {
            super.init(frame: frame)
        }

        required init?(coder: NSCoder) {
            fatalError("init(coder:) has not been implemented")
        }

        private func place(_ child: ComponentView<Empty>, _ component: AnyComponent<Empty>, containerSize: CGSize, transition: ComponentTransition, origin: (CGSize) -> CGPoint) -> CGSize {
            let size = child.update(transition: transition, component: component, environment: {}, containerSize: containerSize)
            if let view = child.view {
                if view.superview == nil {
                    self.addSubview(view)
                }
                transition.setFrame(view: view, frame: CGRect(origin: origin(size), size: size))
            }
            return size
        }

        private func rowComponent(_ value: AstraCard.Value, component: AstraCardContentComponent, theme: PresentationTheme, strings: PresentationStrings) -> AnyComponent<Empty> {
            let font = Font.regular(15.0)
            switch value {
            case let .text(text):
                return AnyComponent(MultilineTextComponent(
                    text: .plain(NSAttributedString(string: text, font: font, textColor: theme.list.itemPrimaryTextColor)),
                    maximumNumberOfLines: 0
                ))
            case let .copy(text, copied):
                let context = component.context
                return AnyComponent(Button(
                    content: AnyComponent(MultilineTextComponent(
                        text: .plain(NSAttributedString(string: text, font: Font.monospace(15.0), textColor: theme.list.itemPrimaryTextColor)),
                        maximumNumberOfLines: 0,
                        lineSpacing: 0.2
                    )),
                    action: {
                        UIPasteboard.general.string = text
                        let presentationData = context.sharedContext.currentPresentationData.with { $0 }
                        context.sharedContext.mainWindow?.present(UndoOverlayController(presentationData: presentationData, content: .copy(text: copied), elevatedLayout: false, action: { _ in return true }), on: .root, blockInteraction: false, completion: {})
                    }
                ))
            case let .link(text, open):
                let dismiss = component.dismiss
                return AnyComponent(Button(
                    content: AnyComponent(MultilineTextComponent(
                        text: .plain(NSAttributedString(string: text, font: font, textColor: theme.list.itemAccentColor)),
                        maximumNumberOfLines: 0
                    )),
                    action: {
                        dismiss(open)
                    }
                ))
            case let .peer(peer, open, send):
                let dismiss = component.dismiss
                var items: [AnyComponentWithIdentity<Empty>] = [
                    AnyComponentWithIdentity(id: "peer", component: AnyComponent(Button(
                        content: AnyComponent(HStack([
                            AnyComponentWithIdentity(id: "avatar", component: AnyComponent(AvatarComponent(
                                context: component.context,
                                theme: theme,
                                peer: peer,
                                size: CGSize(width: 20.0, height: 20.0)
                            ))),
                            AnyComponentWithIdentity(id: "title", component: AnyComponent(MultilineTextComponent(
                                text: .plain(NSAttributedString(string: peer.compactDisplayTitle, font: font, textColor: theme.list.itemAccentColor)),
                                maximumNumberOfLines: 1
                            )))
                        ], spacing: 6.0)),
                        action: {
                            dismiss(open)
                        }
                    )))
                ]
                if let send {
                    items.append(AnyComponentWithIdentity(id: "send", component: AnyComponent(Button(
                        content: AnyComponent(AstraCardPillComponent(text: strings.Wallet_Transaction_Send, color: theme.list.itemAccentColor)),
                        action: {
                            dismiss(send)
                        }
                    ))))
                }
                return AnyComponent(HStack(items, spacing: 6.0))
            }
        }

        func update(component: AstraCardContentComponent, availableSize: CGSize, state: EmptyComponentState, environment: Environment<EnvironmentType>, transition: ComponentTransition) -> CGSize {
            let environment = environment[EnvironmentType.self].value
            let theme = environment.theme
            let card = component.card
            let dismiss = component.dismiss
            let width = availableSize.width
            let textWidth = width - 32.0 * 2.0
            let centered: (CGFloat) -> (CGSize) -> CGPoint = { y in
                return { size in
                    return CGPoint(x: floorToScreenPixels((width - size.width) / 2.0), y: y)
                }
            }

            var contentHeight: CGFloat
            switch card.header {
            case .gram:
                let size = CGSize(width: 118.0, height: 118.0)
                let _ = self.place(self.gram, AnyComponent(InteractiveDiamondComponent(
                    size: size,
                    diamondWidth: 78.0,
                    isVisible: environment.isVisible,
                    theme: theme,
                    animationMode: .lottie(loop: false),
                    animateOnAppear: true
                )), containerSize: size, transition: transition, origin: centered(10.0))
                (self.gram.view as? InteractiveDiamondComponent.View)?.isRenderingEnabled = environment.isVisible
                contentHeight = 10.0 + size.height - 16.0
            case let .icon(name, color):
                let side: CGFloat = 90.0
                let _ = self.place(self.iconBackground, AnyComponent(RoundedRectangle(color: color, cornerRadius: nil)), containerSize: CGSize(width: side, height: side), transition: transition, origin: centered(32.0))
                let _ = self.place(self.icon, AnyComponent(BundleIconComponent(name: name, tintColor: .white, maxSize: CGSize(width: 48.0, height: 48.0))), containerSize: CGSize(width: side, height: side), transition: transition, origin: { size in
                    return CGPoint(x: floorToScreenPixels((width - size.width) / 2.0), y: 32.0 + floorToScreenPixels((side - size.height) / 2.0))
                })
                contentHeight = 32.0 + side + 18.0
            }

            if let amount = card.amount {
                let integralFont = Font.with(size: 48.0, design: .round, weight: .bold, traits: [])
                let fractionalFont = Font.with(size: 32.0, design: .round, weight: .bold)
                let digits = formatTonAmountText(abs(amount), dateTimeFormat: environment.dateTimeFormat, maxDecimalPositions: 3)
                let string = NSMutableAttributedString(attributedString: tonAmountAttributedString(
                    (amount < 0 ? "−" : "+") + digits,
                    integralFont: integralFont,
                    fractionalFont: fractionalFont,
                    color: amount < 0 ? theme.actionSheet.primaryTextColor : theme.list.itemDisclosureActions.constructive.fillColor,
                    decimalSeparator: environment.dateTimeFormat.decimalSeparator
                ))
                string.append(NSAttributedString(string: " GRAM", font: fractionalFont, textColor: UIColor(rgb: theme.overallDarkAppearance ? 0x30A1F5 : 0x0088ff)))
                contentHeight += self.place(self.amount, AnyComponent(MultilineTextComponent(
                    text: .plain(string),
                    horizontalAlignment: .center,
                    maximumNumberOfLines: 1
                )), containerSize: CGSize(width: width - 32.0, height: 100.0), transition: transition, origin: centered(contentHeight)).height + 7.0
            }
            if let title = card.title {
                contentHeight += self.place(self.title, AnyComponent(BalancedTextComponent(
                    text: .plain(NSAttributedString(string: title, font: Font.bold(24.0), textColor: theme.list.itemPrimaryTextColor)),
                    horizontalAlignment: .center,
                    maximumNumberOfLines: 0
                )), containerSize: CGSize(width: textWidth, height: 1000.0), transition: transition, origin: centered(contentHeight)).height + 8.0
            }
            if let subtitle = card.subtitle {
                contentHeight += self.place(self.subtitle, AnyComponent(MultilineTextComponent(
                    text: .plain(NSAttributedString(string: subtitle, font: Font.regular(15.0), textColor: theme.actionSheet.secondaryTextColor)),
                    horizontalAlignment: .center,
                    maximumNumberOfLines: 0
                )), containerSize: CGSize(width: textWidth, height: 1000.0), transition: transition, origin: centered(contentHeight)).height + 8.0
            }
            if let text = card.text {
                contentHeight += self.place(self.text, AnyComponent(BalancedTextComponent(
                    text: .plain(NSAttributedString(string: text, font: Font.regular(15.0), textColor: theme.list.itemPrimaryTextColor)),
                    horizontalAlignment: .center,
                    maximumNumberOfLines: 0,
                    lineSpacing: 0.2
                )), containerSize: CGSize(width: textWidth, height: 1000.0), transition: transition, origin: centered(contentHeight)).height + 8.0
            }
            contentHeight += 16.0

            if !card.rows.isEmpty {
                let items = card.rows.map { row in
                    return TableComponent.Item(id: row.id, title: row.title, component: self.rowComponent(row.value, component: component, theme: theme, strings: environment.strings))
                }
                contentHeight += self.place(self.table, AnyComponent(TableComponent(theme: theme, items: items)), containerSize: CGSize(width: width - 20.0 * 2.0, height: .greatestFiniteMagnitude), transition: transition, origin: centered(contentHeight)).height + 24.0
            }

            let buttonInsets = ContainerViewLayout.concentricInsets(bottomInset: environment.safeInsets.bottom, innerDiameter: 52.0, sideInset: 30.0)
            let buttonSize = CGSize(width: width - buttonInsets.left - buttonInsets.right, height: 52.0)
            contentHeight += self.place(self.button, AnyComponent(ButtonComponent(
                background: ButtonComponent.Background(
                    style: .glass,
                    color: theme.list.itemCheckColors.fillColor,
                    foreground: theme.list.itemCheckColors.foregroundColor,
                    pressedColor: theme.list.itemCheckColors.fillColor.withMultipliedAlpha(0.9)
                ),
                content: AnyComponentWithIdentity(id: AnyHashable(0 as Int), component: AnyComponent(MultilineTextComponent(
                    text: .plain(NSAttributedString(string: card.button.title, font: Font.semibold(17.0), textColor: theme.list.itemCheckColors.foregroundColor))
                ))),
                action: {
                    dismiss(card.button.run)
                }
            )), containerSize: buttonSize, transition: transition, origin: centered(contentHeight)).height
            if let secondaryButton = card.secondaryButton {
                contentHeight += 14.0
                contentHeight += self.place(self.secondaryButton, AnyComponent(Button(
                    content: AnyComponent(MultilineTextComponent(
                        text: .plain(NSAttributedString(string: secondaryButton.title, font: Font.regular(17.0), textColor: theme.list.itemAccentColor))
                    )),
                    action: {
                        dismiss(secondaryButton.run)
                    }
                )), containerSize: buttonSize, transition: transition, origin: centered(contentHeight)).height
            }
            contentHeight += buttonInsets.bottom

            // Last, so that it stays above the crystal.
            let _ = self.place(self.closeButton, AnyComponent(GlassBarButtonComponent(
                size: CGSize(width: 44.0, height: 44.0),
                backgroundColor: nil,
                isDark: theme.overallDarkAppearance,
                state: .glass,
                component: AnyComponentWithIdentity(id: "close", component: AnyComponent(BundleIconComponent(
                    name: "Navigation/Close",
                    tintColor: theme.chat.inputPanel.panelControlColor
                ))),
                action: { _ in
                    dismiss(nil)
                }
            )), containerSize: CGSize(width: 44.0, height: 44.0), transition: .immediate, origin: { _ in
                return CGPoint(x: 16.0, y: 16.0)
            })

            return CGSize(width: width, height: contentHeight)
        }
    }

    func makeView() -> View {
        return View(frame: CGRect())
    }

    func update(view: View, availableSize: CGSize, state: EmptyComponentState, environment: Environment<EnvironmentType>, transition: ComponentTransition) -> CGSize {
        return view.update(component: self, availableSize: availableSize, state: state, environment: environment, transition: transition)
    }
}

/// Telegram's small tinted "send" beside a name.
private final class AstraCardPillComponent: Component {
    let text: String
    let color: UIColor

    init(text: String, color: UIColor) {
        self.text = text
        self.color = color
    }

    static func ==(lhs: AstraCardPillComponent, rhs: AstraCardPillComponent) -> Bool {
        return lhs.text == rhs.text && lhs.color == rhs.color
    }

    final class View: UIView {
        private let title = ComponentView<Empty>()

        func update(component: AstraCardPillComponent, availableSize: CGSize, transition: ComponentTransition) -> CGSize {
            let titleSize = self.title.update(
                transition: .immediate,
                component: AnyComponent(MultilineTextComponent(text: .plain(NSAttributedString(string: component.text, font: Font.regular(11.0), textColor: component.color)))),
                environment: {},
                containerSize: availableSize
            )
            let size = CGSize(width: titleSize.width + 12.0, height: 18.0)
            if let titleView = self.title.view {
                if titleView.superview == nil {
                    titleView.isUserInteractionEnabled = false
                    self.addSubview(titleView)
                }
                titleView.frame = CGRect(origin: CGPoint(x: 6.0, y: floorToScreenPixels((size.height - titleSize.height) / 2.0)), size: titleSize)
            }
            self.backgroundColor = component.color.withMultipliedAlpha(0.1)
            self.layer.cornerRadius = size.height / 2.0
            return size
        }
    }

    func makeView() -> View {
        return View(frame: CGRect())
    }

    func update(view: View, availableSize: CGSize, state: EmptyComponentState, environment: Environment<Empty>, transition: ComponentTransition) -> CGSize {
        return view.update(component: self, availableSize: availableSize, transition: transition)
    }
}

private final class AstraCardSheetComponent: Component {
    typealias EnvironmentType = ViewControllerComponentContainer.Environment

    let context: AccountContext
    let card: AstraCard

    init(context: AccountContext, card: AstraCard) {
        self.context = context
        self.card = card
    }

    static func ==(lhs: AstraCardSheetComponent, rhs: AstraCardSheetComponent) -> Bool {
        return lhs.context === rhs.context
    }

    final class View: UIView {
        private let sheet = ComponentView<(ViewControllerComponentContainer.Environment, SheetComponentEnvironment)>()
        private let sheetAnimateOut = ActionSlot<Action<Void>>()
        private var environment: EnvironmentType?
        private var isDismissing = false

        private func dismissSheet(completion: (() -> Void)?) {
            guard !self.isDismissing, let environment = self.environment else {
                return
            }
            self.isDismissing = true
            self.sheetAnimateOut.invoke(Action { _ in
                environment.controller()?.dismiss(completion: nil)
                completion?()
            })
        }

        func update(component: AstraCardSheetComponent, availableSize: CGSize, state: EmptyComponentState, environment: Environment<EnvironmentType>, transition: ComponentTransition) -> CGSize {
            let environment = environment[EnvironmentType.self].value
            self.environment = environment

            let sheetEnvironment = SheetComponentEnvironment(
                metrics: environment.metrics,
                deviceMetrics: environment.deviceMetrics,
                isDisplaying: environment.isVisible,
                isCentered: environment.presentsFloatingPanels,
                hasInputHeight: !environment.inputHeight.isZero,
                regularMetricsSize: CGSize(width: 430.0, height: 900.0),
                dismiss: { [weak self] _ in
                    self?.dismissSheet(completion: nil)
                }
            )
            let _ = self.sheet.update(
                transition: transition,
                component: AnyComponent(SheetComponent(
                    content: AnyComponent(AstraCardContentComponent(
                        context: component.context,
                        card: component.card,
                        dismiss: { [weak self] completion in
                            self?.dismissSheet(completion: completion)
                        }
                    )),
                    style: .glass,
                    backgroundColor: .color(environment.theme.actionSheet.opaqueItemBackgroundColor),
                    animateOut: self.sheetAnimateOut
                )),
                environment: {
                    environment
                    sheetEnvironment
                },
                containerSize: availableSize
            )
            if let sheetView = self.sheet.view {
                if sheetView.superview == nil {
                    self.addSubview(sheetView)
                }
                transition.setFrame(view: sheetView, frame: CGRect(origin: CGPoint(), size: availableSize))
            }
            return availableSize
        }
    }

    func makeView() -> View {
        return View(frame: CGRect())
    }

    func update(view: View, availableSize: CGSize, state: EmptyComponentState, environment: Environment<EnvironmentType>, transition: ComponentTransition) -> CGSize {
        return view.update(component: self, availableSize: availableSize, state: state, environment: environment, transition: transition)
    }
}

final class AstraCardController: ViewControllerComponentContainer {
    init(context: AccountContext, card: AstraCard) {
        super.init(context: context, component: AstraCardSheetComponent(context: context, card: card), navigationBarAppearance: .none)

        self.statusBar.statusBarStyle = .Ignore
        self.navigationPresentation = .flatModal
        self.blocksBackgroundWhenInOverlay = true
    }

    required init(coder aDecoder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)

        self.view.disablesInteractiveModalDismiss = true
    }
}

/// Shows a card over whatever is open.
func astraShowCard(context: AccountContext, _ card: AstraCard) {
    guard let navigationController = context.sharedContext.mainWindow?.viewController as? NavigationController else {
        return
    }
    navigationController.pushViewController(AstraCardController(context: context, card: card))
}

// MARK: - A Gram transfer

private func astraOpenChat(context: AccountContext, peer: EnginePeer) {
    guard let navigationController = context.sharedContext.mainWindow?.viewController as? NavigationController else {
        return
    }
    context.sharedContext.navigateToChatController(NavigateToChatControllerParams(navigationController: navigationController, context: context, chatLocation: .peer(peer), subject: nil, keepStack: .always))
}

private func astraCardDate(_ timestamp: Int32, presentationData: PresentationData) -> String {
    return stringForMediumDate(timestamp: timestamp, strings: presentationData.strings, dateTimeFormat: presentationData.dateTimeFormat)
}

/// An operation of the Money screen as Telegram shows a wallet's transaction. An incoming one always says that it is play
/// Gram: whoever got it did not set it up themselves. No address, hash or price: it was not on any network.
func astraShowGramOperation(context: AccountContext, operation: AstraGramOperation, peer: EnginePeer?, fromChat: Bool, sendState: AstraTransferSendState = .sent) {
    let presentationData = context.sharedContext.currentPresentationData.with { $0 }
    let strings = AstraStrings(presentationData.strings)
    var rows: [AstraCard.Row] = []
    switch operation.kind {
    case _ where operation.isDice == true:
        rows.append(AstraCard.Row(id: "source", title: strings.cardOperation, value: .text(strings.moneyDice(isWin: operation.kind != .sent))))
    case _ where operation.isWithdrawal == true:
        rows.append(AstraCard.Row(id: "source", title: strings.cardOperation, value: .text(strings.moneyWithdrawn)))
    case .topUp:
        rows.append(AstraCard.Row(id: "source", title: strings.cardOperation, value: .text(strings.moneyToppedUp)))
    case .sent, .received:
        let title = operation.kind == .sent ? presentationData.strings.Wallet_Transaction_Recipient : presentationData.strings.Wallet_Transaction_Sender
        if let peer {
            rows.append(AstraCard.Row(id: "peer", title: title, value: .peer(peer, open: {
                astraOpenChat(context: context, peer: peer)
            }, send: {
                astraSendGram(context: context, to: peer)
            })))
        } else {
            rows.append(AstraCard.Row(id: "peer", title: title, value: .text("ID \(operation.user ?? 0)")))
        }
    }
    if let comment = operation.comment {
        rows.append(AstraCard.Row(id: "comment", title: strings.moneyComment, value: .text(comment)))
    }
    if operation.kind == .received {
        rows.append(AstraCard.Row(id: "service", title: strings.cardService, value: .text("AstraGram")))
    }
    rows.append(AstraCard.Row(id: "date", title: presentationData.strings.Wallet_Transaction_Date, value: .text(astraCardDate(operation.date, presentationData: presentationData))))
    switch sendState {
    case .sent:
        break
    case .sending:
        rows.append(AstraCard.Row(id: "state", title: strings.cardState, value: .text(strings.cardStateSending)))
    case .failed:
        rows.append(AstraCard.Row(id: "state", title: strings.cardState, value: .text(strings.cardStateFailed)))
    }
    let button: AstraCard.Action
    if fromChat {
        button = AstraCard.Action(title: strings.cardOpenMoney, run: {
            (context.sharedContext.mainWindow?.viewController as? NavigationController)?.pushViewController(astraMoneyController(context: context))
        })
    } else {
        button = AstraCard.Action(title: presentationData.strings.Common_OK, run: {})
    }
    astraShowCard(context: context, AstraCard(
        header: .gram,
        amount: operation.kind == .sent ? -operation.amount : operation.amount,
        subtitle: operation.kind == .received ? strings.cardPlayGram : nil,
        rows: rows,
        button: button,
        secondaryButton: operation.user == nil ? nil : AstraCard.Action(title: strings.moneyHelpLink, run: {
            astraShowGramHelp(context: context)
        })
    ))
}

/// What a transfer of play Gram is, who gets it and when it comes back: only where it was asked for.
func astraShowGramHelp(context: AccountContext) {
    let presentationData = context.sharedContext.currentPresentationData.with { $0 }
    let strings = AstraStrings(presentationData.strings)
    astraShowCard(context: context, AstraCard(
        header: .gram,
        title: strings.moneyHelp,
        text: strings.moneyHelpText,
        button: AstraCard.Action(title: presentationData.strings.Common_OK, run: {})
    ))
}

/// Where the message with a play Gram transfer is: the recipient gets the Gram only once it has come.
public enum AstraTransferSendState {
    case sent
    case sending
    case failed
}

/// The card of a play Gram transfer in a chat (`AstraGramTransfer.address`) was tapped.
public func astraOpenGramTransfer(context: AccountContext, amount: Int64, isIncoming: Bool, date: Int32, comment: String?, chatPeer: EnginePeer?, sendState: AstraTransferSendState = .sent) {
    astraShowGramOperation(context: context, operation: AstraGramOperation(
        kind: isIncoming ? .received : .sent,
        amount: amount,
        date: date,
        user: chatPeer?.id.id._internalGetInt64Value(),
        comment: comment
    ), peer: chatPeer, fromChat: true, sendState: sendState)
}

/// The balance has less than a stake needs.
private func astraShowGramNeeded(context: AccountContext, amount: Int64) {
    let presentationData = context.sharedContext.currentPresentationData.with { $0 }
    let strings = AstraStrings(presentationData.strings)
    astraShowCard(context: context, AstraCard(
        header: .gram,
        title: strings.gramNeeded(formatTonAmountText(amount, dateTimeFormat: presentationData.dateTimeFormat)),
        button: AstraCard.Action(title: strings.moneyTopUp, run: {
            (context.sharedContext.mainWindow?.viewController as? NavigationController)?.pushViewController(astraMoneyController(context: context))
        })
    ))
}

// MARK: - Paying with the own balance in Telegram's screens

/// Whether a dice's stake is taken from the user's own Gram: they have some, and none of the real ones. A real game with
/// a real balance stays Telegram's.
public func astraStakesOwnGram(context: AccountContext, isGameAvailable: Bool) -> Bool {
    guard let balance = AstraOwnProfile.values(accountPeerId: context.account.peerId).wallet, balance > 0 else {
        return false
    }
    if !isGameAvailable {
        return true
    }
    guard let state = context.tonContext?.currentState else {
        return false
    }
    return state.balance.value <= 0
}

/// The own Gram, for the balance over Telegram's stake screen.
public func astraOwnGramBalance(context: AccountContext) -> Signal<Int64, NoError> {
    let accountPeerId = context.account.peerId
    return Signal<Void, NoError>.single(Void())
    |> then(AstraOwnProfile.changes)
    |> map { AstraOwnProfile.values(accountPeerId: accountPeerId).wallet ?? 0 }
    |> distinctUntilChanged
}

/// Whether the own Gram cover `stake`; when they do not, offers to add some once `dismiss` closed the screen.
public func astraCoversStake(context: AccountContext, stake: Int64, dismiss: () -> Void) -> Bool {
    let balance = AstraOwnProfile.values(accountPeerId: context.account.peerId).wallet ?? 0
    if balance >= stake {
        return true
    }
    dismiss()
    astraShowGramNeeded(context: context, amount: stake - balance)
    return false
}

/// Whether a paid reaction is given from the user's own Stars: they have some, and none of Telegram's.
public func astraPaysOwnStars(context: AccountContext) -> Bool {
    guard AstraVisualStars.balance(accountPeerId: context.account.peerId) > 0, let state = context.starsContext?.currentState else {
        return false
    }
    return state.balance.value <= 0
}

public func astraOwnStarsBalance(context: AccountContext) -> Signal<Int64, NoError> {
    let accountPeerId = context.account.peerId
    return Signal<Void, NoError>.single(Void())
    |> then(AstraOwnProfile.changes)
    |> map { AstraVisualStars.balance(accountPeerId: accountPeerId) }
    |> distinctUntilChanged
}

/// Gives `count` of the own Stars to the message, on this device only. Nil when there are not that many.
public func astraSendOwnStars(context: AccountContext, messageId: EngineMessage.Id, count: Int, privacy: TelegramPaidReactionPrivacy?) -> Signal<TelegramPaidReactionPrivacy, NoError>? {
    let accountPeerId = context.account.peerId
    guard count > 0, AstraVisualStars.take(Int64(count), accountPeerId: accountPeerId) else {
        return nil
    }
    AstraStarsHistory.note(AstraStarsOperation(kind: .reduced, amount: Int64(count), date: Int32(Date().timeIntervalSince1970), isReaction: true), accountPeerId: accountPeerId)
    return context.engine.messages.astraAddOwnStarsReaction(id: messageId, count: count, privacy: privacy)
}

/// "Undo" of `astraSendOwnStars`.
public func astraTakeBackOwnStars(context: AccountContext, messageId: EngineMessage.Id, count: Int) {
    let accountPeerId = context.account.peerId
    AstraVisualStars.giveBack(Int64(count), accountPeerId: accountPeerId)
    AstraStarsHistory.removeReaction(amount: Int64(count), accountPeerId: accountPeerId)
    let _ = context.engine.messages.astraAddOwnStarsReaction(id: messageId, count: -count, privacy: nil).startStandalone()
}

// MARK: - The profile's values

/// The own number was tapped among the collectibles of the Money screen, or its card's button on the profile.
public func astraShowPhoneCard(context: AccountContext) {
    let values = AstraOwnProfile.values(accountPeerId: context.account.peerId)
    guard let phone = values.phone else {
        return
    }
    let presentationData = context.sharedContext.currentPresentationData.with { $0 }
    let strings = AstraStrings(presentationData.strings)
    astraShowCard(context: context, AstraCard(
        header: .icon(name: "Chat/Context Menu/Call", color: UIColor(rgb: 0x34c759)),
        title: phone,
        text: strings.ownProfilePhoneText(price: nil),
        rows: [
            AstraCard.Row(id: "kind", title: phone.hasPrefix("+888") ? presentationData.strings.UserInfo_AnonymousNumberLabel : presentationData.strings.ContactInfo_PhoneLabelMobile, value: .copy(phone, copied: presentationData.strings.Conversation_PhoneCopied)),
            AstraCard.Row(id: "seen", title: strings.cardWhereSeen, value: .text(strings.cardSeenByMe))
        ] + (values.phonePrice.map { [AstraCard.Row(id: "price", title: presentationData.strings.Gift_OnchainOffer_Sale_Price, value: .text(astraPriceText(context: context, $0)))] } ?? []),
        button: AstraCard.Action(title: strings.ownProfilePhonePrice, run: {
            astraAskPhonePrice(context: context)
        }),
        secondaryButton: AstraCard.Action(title: strings.cardChange, run: {
            astraEditOwnPhone(context: context)
        })
    ))
}

/// The details of a username added to the own profile: only what is known of it. It never opens by the name, as
/// somebody else may have it on Telegram, and it has no price or date: nobody sold it.
public func astraShowUsernameCard(context: AccountContext, name: String) {
    let presentationData = context.sharedContext.currentPresentationData.with { $0 }
    let strings = AstraStrings(presentationData.strings)
    let shared = AstraOwnProfile.values(accountPeerId: context.account.peerId).shared.usernames
    astraShowCard(context: context, AstraCard(
        header: .icon(name: "Chat/Context Menu/User", color: presentationData.theme.list.itemAccentColor),
        title: "@\(name)",
        text: strings.cardOwnUsername,
        rows: [
            AstraCard.Row(id: "name", title: presentationData.strings.Profile_Username, value: .copy("@\(name)", copied: presentationData.strings.Conversation_UsernameCopied)),
            AstraCard.Row(id: "seen", title: strings.cardWhereSeen, value: .text(shared.contains(where: { $0.lowercased() == name.lowercased() }) ? strings.cardSeenInAstraGram : strings.cardSeenByMe))
        ],
        button: AstraCard.Action(title: presentationData.strings.Common_OK, run: {}),
        secondaryButton: AstraCard.Action(title: strings.cardChange, run: {
            astraEditOwnUsernames(context: context)
        })
    ))
}

/// The check mark or badge beside a name was tapped.
public func astraShowCheckCard(context: AccountContext, style: AstraCheckStyle?, isOwn: Bool) {
    let presentationData = context.sharedContext.currentPresentationData.with { $0 }
    let strings = AstraStrings(presentationData.strings)
    astraShowCard(context: context, AstraCard(
        header: .icon(name: "Chat/Context Menu/Check", color: isOwn ? presentationData.theme.list.itemCheckColors.fillColor : UIColor(rgb: 0x955cdb)),
        title: strings.checkStyleName(style),
        text: isOwn ? strings.cardOwnCheck : strings.visualCheckExplanation(style: style),
        button: AstraCard.Action(title: presentationData.strings.Common_OK, run: {}),
        secondaryButton: isOwn ? AstraCard.Action(title: strings.cardChange, run: {
            astraPickCheckStyle(context: context)
        }) : nil
    ))
}

/// An award's row was tapped; `award` is nil for the member tag.
public func astraShowAwardCard(context: AccountContext, award: AstraVisualAward?, value: String, isOwn: Bool) {
    let presentationData = context.sharedContext.currentPresentationData.with { $0 }
    let strings = AstraStrings(presentationData.strings)
    let icon: String
    let color: UInt32
    switch award {
    case nil:
        icon = "Chat/Context Menu/Tag"
        color = 0x0088ff
    case .boost:
        icon = "Premium/Boost"
        color = 0x9674ff
    case .auction:
        icon = "Chat/Context Menu/Rate"
        color = 0xffa200
    case .giveaway:
        icon = "Premium/Giveaway"
        color = 0xff7c60
    case .premium:
        icon = "Premium/Gift"
        color = 0xa34fcf
    case .channel:
        icon = "Chat/Context Menu/Statistics"
        color = 0x34c759
    case .partner:
        icon = "Chat/Context Menu/AddUser"
        color = 0x3478f6
    }
    astraShowCard(context: context, AstraCard(
        header: .icon(name: icon, color: UIColor(rgb: color)),
        title: value,
        subtitle: award.map { strings.awardName($0) } ?? strings.ownProfileTag,
        text: isOwn ? strings.cardOwnAward : strings.visualAwardExplanation,
        button: AstraCard.Action(title: presentationData.strings.Common_OK, run: {}),
        secondaryButton: isOwn ? AstraCard.Action(title: strings.cardChange, run: {
            astraEditOwnAward(context: context, award: award)
        }) : nil
    ))
}
