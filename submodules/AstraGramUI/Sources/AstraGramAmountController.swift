import Foundation
import UIKit
import Display
import AsyncDisplayKit
import SwiftSignalKit
import TelegramCore
import TelegramPresentationData
import AccountContext
import AppBundle
import AvatarNode
import ComponentFlow
import ButtonComponent
import MultilineTextComponent
import WalletSendKeyboardComponent

/// How much play Gram to send to `peer`: the amount in large digits over the wallet's own keypad.
final class AstraGramAmountController: ViewController {
    private let context: AccountContext
    private let peer: EnginePeer
    private var balance: Int64
    /// Adds to the balance, then calls back.
    private let topUp: (@escaping () -> Void) -> Void
    private let presentationData: PresentationData
    private let amountText: (Int64) -> String
    private let send: (Int64, String?) -> Void
    /// What was typed, always with "." between Gram and its fraction.
    private var input = ""
    private var isDone = false
    private var comment: String?

    private let peerView = UIView()
    private let avatarNode: AvatarNode
    private let nameLabel = UILabel()
    private let usernameLabel = UILabel()
    private let gemView = UIImageView()
    private let amountLabel = UILabel()
    private let hintLabel = UILabel()
    private let commentButton = UIButton(type: .system)
    private let button = ComponentView<Empty>()
    private let keyboard = ComponentView<Empty>()

    /// `amountText`: a sum as the Money screen writes it. `send` is called once the screen is on its way out.
    init(context: AccountContext, peer: EnginePeer, balance: Int64, amountText: @escaping (Int64) -> String, topUp: @escaping (@escaping () -> Void) -> Void, send: @escaping (Int64, String?) -> Void) {
        self.context = context
        self.peer = peer
        self.balance = balance
        self.topUp = topUp
        self.presentationData = context.sharedContext.currentPresentationData.with { $0 }
        self.amountText = amountText
        self.send = send
        self.avatarNode = AvatarNode(font: avatarPlaceholderFont(size: 17.0))
        super.init(navigationBarPresentationData: NavigationBarPresentationData(presentationData: self.presentationData))

        self.navigationPresentation = .modal
        self.title = AstraStrings(self.presentationData.strings).moneySend
        self.statusBar.statusBarStyle = self.presentationData.theme.rootController.statusBarStyle.style
        self.navigationItem.leftBarButtonItem = UIBarButtonItem(title: self.presentationData.strings.Common_Cancel, style: .plain, target: self, action: #selector(self.cancelPressed))
    }

    required init(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func loadDisplayNode() {
        self.displayNode = ASDisplayNode()
        self.displayNodeDidLoad()
    }

    override func displayNodeDidLoad() {
        super.displayNodeDidLoad()
        let theme = self.presentationData.theme
        let view = self.displayNode.view
        view.backgroundColor = theme.list.modalBlocksBackgroundColor

        self.peerView.backgroundColor = theme.list.itemModalBlocksBackgroundColor
        self.peerView.layer.cornerRadius = 30.0
        self.peerView.layer.cornerCurve = .continuous
        self.peerView.isAccessibilityElement = true
        view.addSubview(self.peerView)
        self.avatarNode.setPeer(context: self.context, theme: theme, peer: self.peer, displayDimensions: CGSize(width: 44.0, height: 44.0))
        self.peerView.addSubview(self.avatarNode.view)
        self.nameLabel.text = self.peer.compactDisplayTitle
        self.nameLabel.font = Font.semibold(17.0)
        self.nameLabel.textColor = theme.list.itemPrimaryTextColor
        self.peerView.addSubview(self.nameLabel)
        self.usernameLabel.text = self.peer.addressName.flatMap { $0.isEmpty ? nil : "@\($0)" }
        self.usernameLabel.font = Font.regular(14.0)
        self.usernameLabel.textColor = theme.list.itemSecondaryTextColor
        self.peerView.addSubview(self.usernameLabel)
        self.peerView.accessibilityLabel = [self.nameLabel.text, self.usernameLabel.text].compactMap { $0 }.joined(separator: ", ")

        self.gemView.image = UIImage(bundleImageName: "Wallet/TopGram")
        self.gemView.contentMode = .scaleAspectFit
        view.addSubview(self.gemView)
        self.amountLabel.adjustsFontSizeToFitWidth = true
        self.amountLabel.minimumScaleFactor = 0.3
        self.amountLabel.baselineAdjustment = .alignCenters
        view.addSubview(self.amountLabel)
        self.hintLabel.font = Font.regular(14.0)
        self.hintLabel.textAlignment = .center
        self.hintLabel.numberOfLines = 0
        view.addSubview(self.hintLabel)
        self.commentButton.titleLabel?.font = Font.regular(15.0)
        self.commentButton.titleLabel?.lineBreakMode = .byTruncatingTail
        self.commentButton.tintColor = theme.list.itemAccentColor
        self.commentButton.backgroundColor = theme.list.itemModalBlocksBackgroundColor
        self.commentButton.layer.cornerRadius = 17.0
        self.commentButton.addTarget(self, action: #selector(self.commentPressed), for: .touchUpInside)
        view.addSubview(self.commentButton)
    }

    /// Telegram's "Add comment": the text goes with the transfer.
    @objc private func commentPressed() {
        guard !self.isDone else {
            return
        }
        let strings = AstraStrings(self.presentationData.strings)
        let update: (String?) -> Void = { [weak self] comment in
            guard let self else {
                return
            }
            self.comment = comment
            if let layout = self.currentlyAppliedLayout {
                self.updateLayout(layout)
            }
        }
        astraOwnProfilePrompt(context: self.context, title: strings.moneyComment, message: strings.moneyCommentHint, value: self.comment, keyboardType: .default, apply: { text in
            update(AstraGramTransfer.comment(text))
            return true
        }, clear: {
            update(nil)
        })
    }

    @objc private func cancelPressed() {
        self.dismiss()
    }

    private var amount: Int64 {
        return AstraOwnProfile.typedGrams(self.input)
    }

    private func press(_ action: WalletSendKeyboardComponent.Action) {
        let updated: String
        switch action {
        case let .insertText(text):
            updated = AstraOwnProfile.gramsInput(self.input, adding: text)
        case .deleteBackward:
            updated = String(self.input.dropLast())
        }
        guard updated != self.input else {
            return
        }
        self.input = updated
        if let layout = self.currentlyAppliedLayout {
            self.updateLayout(layout)
        }
    }

    private func sendPressed() {
        let amount = self.amount
        // As Telegram's wallet: more than there is leads to adding the rest, and the amount typed stays.
        if amount > self.balance, !self.isDone {
            self.topUp({ [weak self] in
                guard let self else {
                    return
                }
                self.balance = AstraOwnProfile.values(accountPeerId: self.context.account.peerId).wallet ?? 0
                if let layout = self.currentlyAppliedLayout {
                    self.updateLayout(layout)
                }
            })
            return
        }
        guard !self.isDone, amount > 0, amount <= self.balance else {
            return
        }
        self.isDone = true
        let send = self.send
        let comment = self.comment
        self.dismiss()
        Queue.mainQueue().after(0.4, {
            send(amount, comment)
        })
    }

    override func containerLayoutUpdated(_ layout: ContainerViewLayout, transition: ContainedViewLayoutTransition) {
        super.containerLayoutUpdated(layout, transition: transition)
        self.updateLayout(layout)
    }

    private func updateLayout(_ layout: ContainerViewLayout) {
        let theme = self.presentationData.theme
        let strings = AstraStrings(self.presentationData.strings)
        let format = self.presentationData.dateTimeFormat
        let size = layout.size
        let isLandscape = size.width > size.height
        let bottomSides = layout.bottomEdgeSideInsets()
        let amount = self.amount
        let isTooMuch = amount > self.balance
        let isEnabled = amount > 0 && !self.isDone

        var keyboardInsets = layout.safeInsets
        if !isLandscape {
            keyboardInsets.left = bottomSides.left
            keyboardInsets.right = bottomSides.right
        }
        let keyboardSize = self.keyboard.update(
            transition: .immediate,
            component: AnyComponent(WalletSendKeyboardComponent(
                theme: theme,
                safeInsets: keyboardInsets,
                isLandscape: isLandscape,
                mode: .decimal(separator: format.decimalSeparator),
                deleteTitle: self.presentationData.strings.Common_Delete,
                isEnabled: !self.isDone,
                action: { [weak self] action in
                    self?.press(action)
                }
            )),
            environment: {},
            containerSize: size
        )
        let keyboardFrame = CGRect(origin: CGPoint(x: 0.0, y: size.height - keyboardSize.height), size: keyboardSize)
        if let view = self.keyboard.view {
            if view.superview == nil {
                self.displayNode.view.addSubview(view)
            }
            view.frame = keyboardFrame
        }

        let sideInset: CGFloat = 16.0
        let contentX = layout.safeInsets.left + sideInset
        let contentWidth = max(1.0, min(430.0, size.width - layout.safeInsets.left - layout.safeInsets.right - sideInset * 2.0))
        let contentOriginX = contentX + floor((size.width - layout.safeInsets.left - layout.safeInsets.right - sideInset * 2.0 - contentWidth) / 2.0)

        let color = theme.list.itemCheckColors.fillColor
        let foreground = theme.list.itemCheckColors.foregroundColor
        // To the last digit typed: `amountText` cuts the fraction to three.
        let title = isTooMuch ? strings.moneyTopUp : amount > 0 ? "\(strings.moneySend) \(AstraOwnProfile.groupedGramsText(amount, groupingSeparator: format.groupingSeparator, decimalSeparator: format.decimalSeparator)) GRAM" : strings.moneySend
        let buttonSize = self.button.update(
            transition: .immediate,
            component: AnyComponent(ButtonComponent(
                background: ButtonComponent.Background(
                    style: .glass,
                    color: color,
                    foreground: foreground,
                    pressedColor: color.withMultipliedAlpha(0.9)
                ),
                content: AnyComponentWithIdentity(
                    id: AnyHashable(0),
                    component: AnyComponent(MultilineTextComponent(text: .plain(NSAttributedString(string: title, font: Font.semibold(17.0), textColor: foreground))))
                ),
                isEnabled: isEnabled,
                action: { [weak self] in
                    self?.sendPressed()
                }
            )),
            environment: {},
            containerSize: CGSize(width: contentWidth, height: 52.0)
        )
        let buttonFrame = CGRect(origin: CGPoint(x: contentOriginX, y: keyboardFrame.minY - (isLandscape ? 6.0 : 12.0) - buttonSize.height), size: buttonSize)
        if let view = self.button.view {
            if view.superview == nil {
                self.displayNode.view.addSubview(view)
            }
            view.frame = buttonFrame
        }

        // On a low screen (landscape) the person and the hint give way to the amount.
        let topY = self.navigationLayout(layout: layout).navigationFrame.maxY + 8.0
        let peerHeight: CGFloat = 60.0
        let amountHeight: CGFloat = 60.0
        // The shorter warning takes the same place, so that the amount does not jump while it is typed.
        self.hintLabel.text = strings.moneySendHint(self.amountText(self.balance))
        let hintHeight = ceil(self.hintLabel.sizeThatFits(CGSize(width: contentWidth, height: 200.0)).height)
        if isTooMuch {
            self.hintLabel.text = strings.moneyNotEnough
        }
        self.hintLabel.textColor = isTooMuch ? theme.list.itemDestructiveColor : theme.list.itemSecondaryTextColor
        var freeHeight = buttonFrame.minY - topY - amountHeight
        let showsHint = freeHeight >= hintHeight + 10.0
        if showsHint {
            freeHeight -= hintHeight + 10.0
        }
        let showsPeer = freeHeight >= peerHeight + 8.0
        if showsPeer {
            freeHeight -= peerHeight + 8.0
        }
        let commentHeight: CGFloat = 34.0
        let showsComment = freeHeight >= commentHeight + 12.0

        self.hintLabel.isHidden = !showsHint
        self.hintLabel.frame = CGRect(x: contentOriginX, y: buttonFrame.minY - 10.0 - hintHeight, width: contentWidth, height: hintHeight)

        self.peerView.isHidden = !showsPeer
        self.peerView.frame = CGRect(x: contentOriginX, y: topY, width: contentWidth, height: peerHeight)
        self.avatarNode.frame = CGRect(x: 8.0, y: 8.0, width: 44.0, height: 44.0)
        let nameX: CGFloat = 62.0
        let nameWidth = max(1.0, contentWidth - nameX - 16.0)
        if self.usernameLabel.text == nil {
            self.nameLabel.frame = CGRect(x: nameX, y: 0.0, width: nameWidth, height: peerHeight)
        } else {
            self.nameLabel.frame = CGRect(x: nameX, y: 10.0, width: nameWidth, height: 22.0)
            self.usernameLabel.frame = CGRect(x: nameX, y: 32.0, width: nameWidth, height: 18.0)
        }

        let number = AstraOwnProfile.gramsInputText(self.input, groupingSeparator: format.groupingSeparator, decimalSeparator: format.decimalSeparator)
        let numberColor = isTooMuch ? theme.list.itemDestructiveColor : (self.input.isEmpty ? theme.list.itemPlaceholderTextColor : theme.list.itemPrimaryTextColor)
        let text = NSMutableAttributedString(string: number, font: Font.with(size: 48.0, design: .round, weight: .bold, traits: .monospacedNumbers), textColor: numberColor)
        text.append(NSAttributedString(string: " GRAM", font: Font.with(size: 26.0, design: .round, weight: .bold), textColor: theme.list.itemAccentColor))
        self.amountLabel.attributedText = text
        self.amountLabel.accessibilityLabel = "\(number) Gram"
        let gemSize: CGFloat = 36.0
        let gemSpacing: CGFloat = 8.0
        let amountWidth = min(contentWidth - gemSize - gemSpacing, ceil(self.amountLabel.sizeThatFits(CGSize(width: 10000.0, height: amountHeight)).width))
        let amountTop = showsPeer ? topY + peerHeight : topY
        var amountBottom = showsHint ? self.hintLabel.frame.minY : buttonFrame.minY
        self.commentButton.isHidden = !showsComment
        if showsComment {
            UIView.performWithoutAnimation {
                self.commentButton.setTitle(self.comment ?? self.presentationData.strings.Wallet_Send_AddComment, for: .normal)
                self.commentButton.layoutIfNeeded()
            }
            let commentWidth = min(contentWidth, ceil(self.commentButton.sizeThatFits(CGSize(width: contentWidth, height: commentHeight)).width) + 28.0)
            self.commentButton.frame = CGRect(x: contentOriginX + floor((contentWidth - commentWidth) / 2.0), y: amountBottom - 12.0 - commentHeight, width: commentWidth, height: commentHeight)
            amountBottom = self.commentButton.frame.minY
        }
        let amountY = amountTop + floor((amountBottom - amountTop - amountHeight) / 2.0)
        let amountX = contentOriginX + floor((contentWidth - gemSize - gemSpacing - amountWidth) / 2.0)
        self.gemView.frame = CGRect(x: amountX, y: amountY + floor((amountHeight - gemSize) / 2.0), width: gemSize, height: gemSize)
        self.amountLabel.frame = CGRect(x: amountX + gemSize + gemSpacing, y: amountY, width: amountWidth, height: amountHeight)
    }
}
