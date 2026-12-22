import Foundation
import UIKit
import Display
import AsyncDisplayKit
import TelegramCore
import TelegramPresentationData
import LocalAuth
import AppBundle
import ComponentFlow
import GradientBackground
import GlassBackgroundComponent

/// AstraGram: the cover of a locked chat in the look of Telegram's passcode screen: the same background (from the chat
/// wallpaper), lock and title, and a round glass button like the keypad's that asks for Face ID. It is opaque from the
/// moment it is created.
public final class PasscodeCoverView: UIView {
    private let accountManager: AccountManager<TelegramAccountManagerTypes>
    private let presentationData: PresentationData
    private let action: (() -> Void)?

    private let backgroundImageView = UIImageView()
    private let backgroundDimView = UIView()
    private var background: PasscodeBackground?
    private var backgroundCustomNode: ASDisplayNode?

    private let iconNode = PasscodeLockIconNode()
    private let titleLabel = UILabel()
    private let buttonBackground = GlassBackgroundView()
    private let button = HighlightTrackingButton()
    private let buttonIconView = UIImageView()
    private let buttonLabel = UILabel()

    /// Without `action` the cover has no button (Face ID is already being asked, or the view is only a preview).
    public init(accountManager: AccountManager<TelegramAccountManagerTypes>, presentationData: PresentationData, title: String, buttonTitle: String, action: (() -> Void)?) {
        self.accountManager = accountManager
        self.presentationData = presentationData
        self.action = action

        super.init(frame: CGRect())

        self.clipsToBounds = true
        self.accessibilityViewIsModal = true
        self.backgroundColor = presentationData.theme.passcode.backgroundColors.bottomColor

        self.backgroundImageView.contentMode = .scaleToFill
        self.addSubview(self.backgroundImageView)
        self.backgroundDimView.isHidden = true
        self.addSubview(self.backgroundDimView)

        self.addSubview(self.iconNode.view)
        self.iconNode.view.isUserInteractionEnabled = false

        self.titleLabel.text = title
        self.titleLabel.font = Font.regular(20.0)
        self.titleLabel.textColor = .white
        self.titleLabel.textAlignment = .center
        self.titleLabel.numberOfLines = 2
        self.addSubview(self.titleLabel)

        if action != nil {
            self.addSubview(self.buttonBackground)

            let icon: UIImage?
            switch LocalAuth.biometricAuthentication {
            case .faceId:
                icon = UIImage(bundleImageName: "Settings/PasscodeFaceId")
            case .touchId:
                icon = UIImage(bundleImageName: "Settings/PasscodeTouchId")
            case nil:
                icon = UIImage(systemName: "lock.open.fill", withConfiguration: UIImage.SymbolConfiguration(pointSize: 26.0, weight: .regular))
            }
            self.buttonIconView.image = icon?.withRenderingMode(.alwaysTemplate)
            self.buttonIconView.tintColor = .white
            self.buttonIconView.contentMode = .scaleAspectFit
            self.buttonBackground.contentView.addSubview(self.buttonIconView)

            self.buttonLabel.text = buttonTitle
            self.buttonLabel.font = Font.regular(17.0)
            self.buttonLabel.textColor = .white
            self.buttonLabel.textAlignment = .center
            self.buttonLabel.isAccessibilityElement = false
            self.addSubview(self.buttonLabel)

            // Over the whole cover: a tap anywhere asks for Face ID, as before.
            self.button.accessibilityLabel = buttonTitle
            self.button.accessibilityTraits = .button
            self.button.addTarget(self, action: #selector(self.buttonPressed), for: .touchUpInside)
            self.button.highligthedChanged = { [weak self] highlighted in
                guard let self else {
                    return
                }
                self.buttonIconView.alpha = highlighted ? 0.5 : 1.0
                self.buttonLabel.alpha = highlighted ? 0.5 : 1.0
            }
            self.addSubview(self.button)
        }
    }

    required init?(coder: NSCoder) {
        preconditionFailure()
    }

    @objc private func buttonPressed() {
        self.action?()
    }

    private func updateBackground(size: CGSize) {
        if let background = self.background, background.size == size {
            return
        }
        let (background, coverColor) = makePasscodeBackground(size: size, theme: self.presentationData.theme, wallpaper: self.presentationData.chatWallpaper, accountManager: self.accountManager)
        self.background = background
        // Never see-through, whatever the wallpaper's colors are.
        self.backgroundColor = (coverColor ?? .black).withAlphaComponent(1.0)

        self.backgroundCustomNode?.view.removeFromSuperview()
        self.backgroundCustomNode = nil
        if let backgroundImage = background.backgroundImage {
            self.backgroundImageView.image = backgroundImage
            self.backgroundDimView.isHidden = true
        } else if let customNode = background.makeBackgroundNode() {
            self.backgroundImageView.image = nil
            self.backgroundCustomNode = customNode
            customNode.view.isUserInteractionEnabled = false
            customNode.accessibilityElementsHidden = true
            self.insertSubview(customNode.view, aboveSubview: self.backgroundImageView)
            let isInverted = (background as? CustomPasscodeBackground)?.inverted ?? false
            self.backgroundDimView.backgroundColor = UIColor(rgb: 0x000000, alpha: isInverted ? 0.75 : 0.15)
            self.backgroundDimView.isHidden = false
        }
    }

    override public func layoutSubviews() {
        super.layoutSubviews()

        let size = self.bounds.size
        guard size.width > 0.0 && size.height > 0.0 else {
            return
        }
        self.updateBackground(size: size)
        self.backgroundImageView.frame = self.bounds
        self.backgroundDimView.frame = self.bounds
        if let customNode = self.backgroundCustomNode {
            customNode.frame = self.bounds
            if let gradientNode = customNode as? GradientBackgroundNode {
                gradientNode.updateLayout(size: size, transition: .immediate, extendAnimation: false, backwards: false, completion: {})
            }
        }

        let titleSize = self.titleLabel.sizeThatFits(CGSize(width: max(1.0, size.width - 64.0), height: size.height))
        let iconSize = CGSize(width: 35.0, height: 37.0)
        let titleSpacing: CGFloat = 18.0
        let headerHeight = iconSize.height + titleSpacing + titleSize.height
        let hasButton = self.action != nil
        let headerY = floor(size.height * (hasButton ? 0.3 : 0.45) - headerHeight / 2.0)
        // The lock is drawn 6 points left of the middle of its box, as on the passcode screen.
        self.iconNode.frame = CGRect(origin: CGPoint(x: floor((size.width - iconSize.width) / 2.0) + 6.0, y: headerY), size: iconSize)
        self.titleLabel.frame = CGRect(origin: CGPoint(x: floor((size.width - titleSize.width) / 2.0), y: headerY + iconSize.height + titleSpacing), size: titleSize)

        if hasButton {
            let buttonSize = CGSize(width: 75.0, height: 75.0)
            let buttonFrame = CGRect(origin: CGPoint(x: floor((size.width - buttonSize.width) / 2.0), y: floor(size.height * 0.68 - buttonSize.height / 2.0)), size: buttonSize)
            self.buttonBackground.frame = buttonFrame
            self.buttonBackground.update(size: buttonSize, cornerRadius: buttonSize.height / 2.0, isDark: self.presentationData.theme.overallDarkAppearance, tintColor: .init(kind: .clear), isInteractive: false, transition: .immediate)
            let glyphSize = CGSize(width: 34.0, height: 34.0)
            self.buttonIconView.frame = CGRect(origin: CGPoint(x: floor((buttonSize.width - glyphSize.width) / 2.0), y: floor((buttonSize.height - glyphSize.height) / 2.0)), size: glyphSize)
            let labelSize = self.buttonLabel.sizeThatFits(CGSize(width: max(1.0, size.width - 32.0), height: 100.0))
            self.buttonLabel.frame = CGRect(origin: CGPoint(x: floor((size.width - labelSize.width) / 2.0), y: buttonFrame.maxY + 14.0), size: labelSize)
            self.button.frame = self.bounds
        }
    }
}
