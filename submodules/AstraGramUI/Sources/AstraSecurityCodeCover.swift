import Foundation
import UIKit
import SwiftSignalKit
import TelegramCore
import AccountContext

/// The chats Telegram sends login codes to (its service chat and "Verification Codes") are hidden while a call is active
/// or the screen is recorded or shared: that is how a swindler on the line gets a code read out or shown.
public enum AstraSecurityCodeChat {
    public static func isProtected(_ peerId: EnginePeer.Id) -> Bool {
        guard peerId.namespace == Namespaces.Peer.CloudUser else {
            return false
        }
        return peerId.id._internalGetInt64Value() == 777000 || peerId.isVerificationCodes
    }

    private static let hiddenNowValue = Atomic<Bool>(value: false)

    /// The latest value of `isHidden`, for rows laid out on any queue.
    public static var isHiddenNow: Bool {
        return AstraSecurityCodeChat.hiddenNowValue.with { $0 }
    }

    /// Whether the chat must be hidden now, and every change of it. An incoming call that is not answered yet does not
    /// count: the code can still be read before answering.
    public static func isHidden(context: AccountContext) -> Signal<Bool, NoError> {
        let hasCall: Signal<Bool, NoError>
        if let callManager = context.sharedContext.callManager {
            let hasPrivateCall = callManager.currentCallSignal
            |> mapToSignal { call -> Signal<Bool, NoError> in
                guard let call else {
                    return .single(false)
                }
                return call.state
                |> map { state -> Bool in
                    switch state.state {
                    case .ringing, .terminating, .terminated:
                        return false
                    default:
                        return true
                    }
                }
            }
            let hasGroupCall = callManager.currentGroupCallSignal
            |> map { call -> Bool in
                return call != nil
            }
            hasCall = combineLatest(hasPrivateCall, hasGroupCall)
            |> map { privateCall, groupCall -> Bool in
                return privateCall || groupCall
            }
        } else {
            hasCall = .single(false)
        }
        return combineLatest(queue: .mainQueue(), hasCall, AstraSecurityCodeChat.isScreenCaptured)
        |> map { call, captured -> Bool in
            #if DEBUG
            if ProcessInfo.processInfo.environment["ASTRA_TEST_CODE_CHAT"] == "1" {
                return true
            }
            #endif
            return call || captured
        }
        |> beforeNext { hidden in
            let _ = AstraSecurityCodeChat.hiddenNowValue.swap(hidden)
        }
        |> distinctUntilChanged
    }

    private static let isScreenCaptured = Signal<Bool, NoError> { subscriber in
        subscriber.putNext(UIScreen.main.isCaptured)
        let observer = NotificationCenter.default.addObserver(forName: UIScreen.capturedDidChangeNotification, object: nil, queue: .main, using: { _ in
            subscriber.putNext(UIScreen.main.isCaptured)
        })
        return ActionDisposable {
            NotificationCenter.default.removeObserver(observer)
        }
    }
    |> runOn(Queue.mainQueue())

    /// Keeps `view` covered for as long as the chat must be hidden; the chat comes back by itself afterwards. The caller
    /// keeps the disposable for as long as the chat is there. `close` leaves the chat.
    public static func protect(view: UIView, context: AccountContext, peerId: EnginePeer.Id, isPreview: Bool, close: @escaping () -> Void) -> Disposable? {
        guard AstraSecurityCodeChat.isProtected(peerId) else {
            return nil
        }
        var cover: AstraSecurityCodeCoverView?
        return AstraSecurityCodeChat.isHidden(context: context).start(next: { [weak view] hidden in
            guard let view else {
                return
            }
            if hidden {
                guard cover == nil else {
                    return
                }
                view.endEditing(true)
                let theme = context.sharedContext.currentPresentationData.with({ $0 }).theme
                let coverView = AstraSecurityCodeCoverView(
                    backgroundColor: theme.list.plainBackgroundColor,
                    textColor: theme.list.itemPrimaryTextColor,
                    secondaryColor: theme.list.itemSecondaryTextColor,
                    buttonColor: theme.list.itemCheckColors.fillColor,
                    buttonTextColor: theme.list.itemCheckColors.foregroundColor,
                    close: isPreview ? nil : close
                )
                coverView.frame = view.bounds
                coverView.autoresizingMask = [.flexibleWidth, .flexibleHeight]
                // The cover can stay for a whole call: whatever the chat adds meanwhile is drawn under it.
                coverView.layer.zPosition = 10000.0
                // A Face ID cover of the same chat stays on top: it is what has to be answered first.
                if let lockCover = AstraChatLock.cover(in: view) {
                    view.insertSubview(coverView, belowSubview: lockCover)
                } else {
                    view.addSubview(coverView)
                    // VoiceOver must not read the chat out from under the cover.
                    view.accessibilityElements = [coverView]
                }
                cover = coverView
            } else if let coverView = cover {
                cover = nil
                coverView.removeFromSuperview()
                if AstraChatLock.cover(in: view) == nil {
                    view.accessibilityElements = nil
                }
            }
        })
    }
}

private final class AstraSecurityCodeCoverView: UIView {
    private let close: (() -> Void)?

    init(backgroundColor: UIColor, textColor: UIColor, secondaryColor: UIColor, buttonColor: UIColor, buttonTextColor: UIColor, close: (() -> Void)?) {
        self.close = close
        super.init(frame: .zero)
        self.backgroundColor = backgroundColor

        let isRussian = AstraInterfaceLanguage.isRussian
        func t(_ ru: String, _ en: String) -> String {
            return isRussian ? ru : en
        }
        func label(_ text: String, size: CGFloat, weight: UIFont.Weight, color: UIColor) -> UILabel {
            let label = UILabel()
            label.text = text
            label.font = UIFontMetrics.default.scaledFont(for: .systemFont(ofSize: size, weight: weight), maximumPointSize: size * 1.4)
            label.textColor = color
            label.textAlignment = .center
            label.numberOfLines = 0
            return label
        }

        let icon = UIImageView(image: UIImage(systemName: "exclamationmark.shield.fill", withConfiguration: UIImage.SymbolConfiguration(pointSize: 72.0, weight: .regular)))
        icon.tintColor = UIColor(red: 1.0, green: 0.5, blue: 0.23, alpha: 1.0)
        icon.contentMode = .scaleAspectFit
        icon.isAccessibilityElement = false

        let title = label(t("Защита от мошенников", "Security Alert"), size: 24.0, weight: .bold, color: textColor)
        title.accessibilityTraits = .header
        let text = label(t("Этот чат скрыт во время звонков и записи экрана.", "This chat is hidden during calls and screen recording."), size: 17.0, weight: .semibold, color: textColor)
        let code = label(t("В нём ваш код для входа. Чтобы увидеть его, завершите звонок или остановите запись экрана.", "It contains your security code. To view it, end your call or stop recording your screen."), size: 15.0, weight: .regular, color: secondaryColor)
        let warning = label(t("Если вас просят открыть этот чат во время звонка, скорее всего, у вас хотят украсть код и забрать аккаунт.", "If someone asks you to open this chat during a call, they may be trying to steal your security code and take over your account."), size: 15.0, weight: .regular, color: secondaryColor)
        let never = label(t("Никому не говорите свой код.", "Never share your security code."), size: 15.0, weight: .semibold, color: textColor)

        let stack = UIStackView(arrangedSubviews: [icon, title, text, code, warning, never])
        stack.axis = .vertical
        stack.spacing = 14.0
        stack.setCustomSpacing(20.0, after: icon)
        if close != nil {
            let button = UIButton(type: .system)
            button.setTitle(t("Назад", "Go Back"), for: .normal)
            button.titleLabel?.font = .systemFont(ofSize: 17.0, weight: .semibold)
            button.setTitleColor(buttonTextColor, for: .normal)
            button.backgroundColor = buttonColor
            button.layer.cornerRadius = 25.0
            button.layer.cornerCurve = .continuous
            button.heightAnchor.constraint(equalToConstant: 50.0).isActive = true
            button.addTarget(self, action: #selector(self.closePressed), for: .touchUpInside)
            stack.addArrangedSubview(button)
            stack.setCustomSpacing(28.0, after: never)
        }
        stack.translatesAutoresizingMaskIntoConstraints = false

        // With large text on a small screen the texts scroll.
        let scrollView = UIScrollView()
        scrollView.alwaysBounceVertical = false
        scrollView.translatesAutoresizingMaskIntoConstraints = false
        self.addSubview(scrollView)
        scrollView.addSubview(stack)
        let width = stack.widthAnchor.constraint(equalTo: scrollView.frameLayoutGuide.widthAnchor, constant: -64.0)
        // Above the texts' own compression resistance, or a long text pushes the margins off the screen.
        width.priority = UILayoutPriority(999.0)
        let centered = stack.centerYAnchor.constraint(equalTo: scrollView.frameLayoutGuide.centerYAnchor)
        centered.priority = .defaultLow
        NSLayoutConstraint.activate([
            scrollView.leadingAnchor.constraint(equalTo: self.safeAreaLayoutGuide.leadingAnchor),
            scrollView.trailingAnchor.constraint(equalTo: self.safeAreaLayoutGuide.trailingAnchor),
            scrollView.topAnchor.constraint(equalTo: self.safeAreaLayoutGuide.topAnchor),
            scrollView.bottomAnchor.constraint(equalTo: self.safeAreaLayoutGuide.bottomAnchor),
            stack.centerXAnchor.constraint(equalTo: scrollView.frameLayoutGuide.centerXAnchor),
            stack.widthAnchor.constraint(lessThanOrEqualToConstant: 420.0),
            width,
            stack.topAnchor.constraint(greaterThanOrEqualTo: scrollView.contentLayoutGuide.topAnchor, constant: 24.0),
            stack.bottomAnchor.constraint(equalTo: scrollView.contentLayoutGuide.bottomAnchor, constant: -24.0),
            centered
        ])
    }

    required init?(coder: NSCoder) {
        preconditionFailure()
    }

    @objc private func closePressed() {
        self.close?()
    }

    override func accessibilityPerformEscape() -> Bool {
        guard let close = self.close else {
            return false
        }
        close()
        return true
    }
}
