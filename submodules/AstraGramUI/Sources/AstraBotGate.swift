import Foundation
import UIKit
import AsyncDisplayKit
import SwiftSignalKit
import TelegramCore
import AccountContext
import TelegramPresentationData
import AnimatedStickerNode
import TelegramAnimatedStickerNode
import SafariServices

/// The "turn on the AstraGram bot" screen: every account, old or newly logged in, is asked to start the bot
/// (@infoastragram_bot, `AstraStreakBot.username`). It comes back at every launch and every return to the app until
/// the account has answered; "Turn On" sends the bot /start by itself, "Don't Connect" turns the server connection off
/// (nothing is sent to the server, see AstraPrivacyPolicy). The account is connected to the server only after it said
/// yes here (`AstraStreakBot.register`). Answered is kept per account.
public enum AstraBotGate {
    private static func doneKey(_ accountPeerId: EnginePeer.Id) -> String {
        return "astragram.botGate.started.\(accountPeerId.toInt64())"
    }

    public static func isDone(accountPeerId: EnginePeer.Id) -> Bool {
        return UserDefaults.standard.bool(forKey: AstraBotGate.doneKey(accountPeerId))
    }

    static func markDone(accountPeerId: EnginePeer.Id) {
        UserDefaults.standard.set(true, forKey: AstraBotGate.doneKey(accountPeerId))
    }

    private static func declinedKey(_ accountPeerId: EnginePeer.Id) -> String {
        return "astragram.botGate.declined.\(accountPeerId.toInt64())"
    }

    /// "Don't Connect" on this account: it is not connected, while the device's other accounts stay as they are.
    public static func isDeclined(accountPeerId: EnginePeer.Id) -> Bool {
        return UserDefaults.standard.bool(forKey: AstraBotGate.declinedKey(accountPeerId))
    }

    static func markDeclined(accountPeerId: EnginePeer.Id) {
        UserDefaults.standard.set(true, forKey: AstraBotGate.declinedKey(accountPeerId))
    }

    static func clearDeclined(accountPeerId: EnginePeer.Id) {
        UserDefaults.standard.removeObject(forKey: AstraBotGate.declinedKey(accountPeerId))
    }

    private static weak var presented: AstraBotGateController?

    /// Shows the screen over the app when this account has not started the bot yet (and it is not already shown).
    public static func presentIfNeeded(context: AccountContext, window: UIWindow?) {
        guard AstraStreakBot.isAvailable, !AstraStudio.isOffline, !AstraBotGate.isDone(accountPeerId: context.account.peerId) else {   // not on the promo studio's offline account
            return
        }
        // An account connected before this screen existed has said yes already: asking again only offered a "Don't
        // Connect" that deleted its gifts and streaks from the server.
        if AstraStreakBot.isLinked(accountPeerId: context.account.peerId) {
            AstraBotGate.markDone(accountPeerId: context.account.peerId)
            return
        }
        if let presented = AstraBotGate.presented, presented.presentingViewController != nil {
            return
        }
        var top = window?.rootViewController
        while let next = top?.presentedViewController {
            if next.isBeingDismissed {
                break
            }
            top = next
        }
        guard let top, top.view.window != nil else {
            return
        }
        let controller = AstraBotGateController(context: context)
        AstraBotGate.presented = controller
        top.present(controller, animated: true)
    }
}

final class AstraBotGateController: UIViewController {
    private let context: AccountContext
    private let isRussian: Bool

    private let dimView = UIView()
    private let card = UIView()
    private let animationNode: AnimatedStickerNode = DefaultAnimatedStickerNodeImpl()
    /// The title and the text: they scroll where they do not fit (landscape, large display zoom).
    private let textScrollView = UIScrollView()
    private let titleLabel = UILabel()
    private let textLabel = UILabel()
    private let button = UIButton(type: .system)
    private let activity = UIActivityIndicatorView(style: .medium)
    private let statusLabel = UILabel()
    private let laterButton = UIButton(type: .system)
    /// Above the button, as Telegram's sign-up shows its terms: what the bot keeps, with a link to the policy.
    private let policyButton = UIButton(type: .custom)
    /// The way to say no: the app then keeps off AstraGram's server altogether.
    private let declineButton = UIButton(type: .system)
    private var isWorking = false

    init(context: AccountContext) {
        self.context = context
        self.isRussian = context.sharedContext.currentPresentationData.with { $0 }.strings.baseLanguageCode.astraUsesRussianTexts
        super.init(nibName: nil, bundle: nil)
        // Full screen, like Telegram's sign-in screens.
        self.modalPresentationStyle = .fullScreen
        self.modalTransitionStyle = .coverVertical
        // Not closed by a swipe or a tap outside: only by turning the bot on.
        self.isModalInPresentation = true
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    private func t(_ ru: String, _ en: String) -> String {
        return self.isRussian ? ru : en
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        self.view.backgroundColor = self.context.sharedContext.currentPresentationData.with { $0 }.theme.list.plainBackgroundColor

        // Telegram's look: the colours of the current theme, the accent button of its sheets.
        let theme = self.context.sharedContext.currentPresentationData.with { $0 }.theme
        self.card.backgroundColor = .clear
        self.card.layer.cornerCurve = .continuous
        self.card.clipsToBounds = true
        self.view.addSubview(self.card)

        // A waving hand, one of Telegram's own animated emoji.
        self.animationNode.setup(source: AnimatedStickerNodeLocalFileSource(name: "HandWaveEmoji"), width: 360, height: 360, playbackMode: .loop, mode: .direct(cachePathPrefix: nil))
        self.animationNode.visibility = true
        self.card.addSubview(self.animationNode.view)

        self.titleLabel.text = self.t("Включите бота AstraGram", "Turn On the AstraGram Bot")
        self.titleLabel.font = UIFont.systemFont(ofSize: 28.0, weight: .semibold)
        self.titleLabel.textAlignment = .center
        self.titleLabel.numberOfLines = 0
        self.titleLabel.textColor = theme.list.itemPrimaryTextColor
        self.textScrollView.alwaysBounceVertical = false
        self.textScrollView.contentInsetAdjustmentBehavior = .never
        self.card.addSubview(self.textScrollView)
        self.textScrollView.addSubview(self.titleLabel)

        let bot = "@" + AstraStreakBot.username
        self.textLabel.text = self.t(
            "Через \(bot) приходят новости и обновления AstraGram, на нём работают огоньки и подарки. Нажмите «Включить» — бот запустится сам.",
            "\(bot) brings AstraGram news and updates, and streaks and gifts run on it. Tap Turn On and the bot starts by itself."
        )
        self.textLabel.font = UIFont.systemFont(ofSize: 17.0)
        self.textLabel.textAlignment = .center
        self.textLabel.numberOfLines = 0
        self.textLabel.textColor = theme.list.itemSecondaryTextColor
        self.textScrollView.addSubview(self.textLabel)

        self.button.setTitle(self.t("Включить", "Turn On"), for: .normal)
        self.button.titleLabel?.font = UIFont.systemFont(ofSize: 17.0, weight: .semibold)
        self.button.setTitleColor(theme.list.itemCheckColors.foregroundColor, for: .normal)
        self.button.backgroundColor = theme.list.itemCheckColors.fillColor
        self.button.layer.cornerRadius = 25.0
        self.button.layer.cornerCurve = .continuous
        self.button.addTarget(self, action: #selector(self.turnOnPressed), for: .touchUpInside)
        self.card.addSubview(self.button)

        self.activity.color = theme.list.itemCheckColors.foregroundColor
        self.activity.hidesWhenStopped = true
        self.button.addSubview(self.activity)

        self.statusLabel.font = UIFont.systemFont(ofSize: 14.0)
        self.statusLabel.textAlignment = .center
        self.statusLabel.numberOfLines = 0
        self.statusLabel.textColor = theme.list.itemDestructiveColor
        self.statusLabel.isHidden = true
        self.card.addSubview(self.statusLabel)

        // Only after a failed try (no network, say), so nobody is locked out of the app; the screen comes back later.
        self.laterButton.setTitle(self.t("Позже", "Later"), for: .normal)
        self.laterButton.titleLabel?.font = UIFont.systemFont(ofSize: 15.0)
        self.laterButton.setTitleColor(theme.list.itemAccentColor, for: .normal)
        self.laterButton.isHidden = true
        self.laterButton.addTarget(self, action: #selector(self.laterPressed), for: .touchUpInside)
        self.card.addSubview(self.laterButton)

        let policyText = NSMutableAttributedString(string: self.t("Бот сохранит ваш Telegram ID, имя и username. Нажимая «Включить», вы принимаете ", "The bot will keep your Telegram ID, name and username. By tapping Turn On you accept the "), attributes: [.font: UIFont.systemFont(ofSize: 13.0), .foregroundColor: theme.list.itemSecondaryTextColor])
        policyText.append(NSAttributedString(string: self.t("политику конфиденциальности", "privacy policy"), attributes: [.font: UIFont.systemFont(ofSize: 13.0), .foregroundColor: theme.list.itemAccentColor]))
        policyText.append(NSAttributedString(string: ".", attributes: [.font: UIFont.systemFont(ofSize: 13.0), .foregroundColor: theme.list.itemSecondaryTextColor]))
        let paragraph = NSMutableParagraphStyle()
        paragraph.alignment = .center
        policyText.addAttribute(.paragraphStyle, value: paragraph, range: NSRange(location: 0, length: policyText.length))
        self.policyButton.setAttributedTitle(policyText, for: .normal)
        self.policyButton.titleLabel?.numberOfLines = 0
        self.policyButton.addTarget(self, action: #selector(self.policyPressed), for: .touchUpInside)
        self.card.addSubview(self.policyButton)

        self.declineButton.setTitle(self.t("Не подключать", "Don't Connect"), for: .normal)
        self.declineButton.titleLabel?.font = UIFont.systemFont(ofSize: 17.0)
        self.declineButton.setTitleColor(theme.list.itemAccentColor, for: .normal)
        self.declineButton.addTarget(self, action: #selector(self.declinePressed), for: .touchUpInside)
        self.card.addSubview(self.declineButton)
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        // Laid out as Telegram's sign-in screens: the animation and text in the middle, the button at the bottom.
        let bounds = self.view.bounds
        let safe = self.view.safeAreaInsets
        self.card.frame = bounds
        let side: CGFloat = 32.0
        let inner = min(bounds.width - side * 2.0 - safe.left - safe.right, 420.0)
        let left = floor((bounds.width - inner) / 2.0)

        // Bottom: Later (after a failed try), the error, the button.
        var bottom = bounds.height - max(safe.bottom, 16.0) - 8.0
        self.declineButton.frame = CGRect(x: left, y: bottom - 44.0, width: inner, height: 44.0)
        bottom -= 52.0
        if !self.laterButton.isHidden {
            self.laterButton.frame = CGRect(x: left, y: bottom - 40.0, width: inner, height: 40.0)
            bottom -= 48.0
        }
        let buttonSide: CGFloat = 16.0
        self.button.frame = CGRect(x: buttonSide + safe.left, y: bottom - 50.0, width: bounds.width - buttonSide * 2.0 - safe.left - safe.right, height: 50.0)
        self.activity.center = CGPoint(x: self.button.bounds.width / 2.0, y: 25.0)
        bottom -= 50.0
        if let policyLabel = self.policyButton.titleLabel {
            let policySize = policyLabel.sizeThatFits(CGSize(width: inner, height: .greatestFiniteMagnitude))
            self.policyButton.frame = CGRect(x: left, y: bottom - 14.0 - ceil(policySize.height), width: inner, height: ceil(policySize.height))
            bottom -= 14.0 + ceil(policySize.height)
        }
        if !self.statusLabel.isHidden {
            let statusSize = self.statusLabel.sizeThatFits(CGSize(width: inner, height: .greatestFiniteMagnitude))
            self.statusLabel.frame = CGRect(x: left, y: bottom - 16.0 - ceil(statusSize.height), width: inner, height: ceil(statusSize.height))
            bottom -= 16.0 + ceil(statusSize.height)
        }

        // Middle: the animation, the title and the text, centred in the space above.
        let animationSize: CGFloat = 132.0
        let titleSize = self.titleLabel.sizeThatFits(CGSize(width: inner, height: .greatestFiniteMagnitude))
        let textSize = self.textLabel.sizeThatFits(CGSize(width: inner, height: .greatestFiniteMagnitude))
        let textsHeight = ceil(titleSize.height) + 12.0 + ceil(textSize.height)
        let top = safe.top + 24.0
        let showsAnimation = animationSize + 28.0 + textsHeight <= bottom - 12.0 - top
        self.animationNode.view.isHidden = !showsAnimation
        let blockHeight = (showsAnimation ? animationSize + 28.0 : 0.0) + textsHeight
        var y = max(top, floor(top + (bottom - 24.0 - top - blockHeight) / 2.0))
        self.animationNode.view.frame = CGRect(x: floor((bounds.width - animationSize) / 2.0), y: y, width: animationSize, height: animationSize)
        self.animationNode.updateLayout(size: CGSize(width: animationSize, height: animationSize))
        if showsAnimation {
            y += animationSize + 28.0
        }
        self.textScrollView.frame = CGRect(x: left, y: y, width: inner, height: max(0.0, min(textsHeight, bottom - 12.0 - y)))
        self.textScrollView.contentSize = CGSize(width: inner, height: textsHeight)
        self.titleLabel.frame = CGRect(x: 0.0, y: 0.0, width: inner, height: ceil(titleSize.height))
        self.textLabel.frame = CGRect(x: 0.0, y: ceil(titleSize.height) + 12.0, width: inner, height: ceil(textSize.height))
    }

    @objc private func policyPressed() {
        guard let url = URL(string: AstraPrivacyPolicy.url) else {
            return
        }
        self.present(SFSafariViewController(url: url), animated: true)
    }

    @objc private func declinePressed() {
        guard !self.isWorking else {
            return
        }
        // Connected all the same (the screen shows only before the account connects): saying no then deletes its data
        // from the server.
        guard AstraStreakBot.isLinked(accountPeerId: self.context.account.peerId) else {
            self.decline()
            return
        }
        let alert = UIAlertController(
            title: self.t("Не подключать?", "Don't connect?"),
            message: self.t("Аккаунт уже подключён. Сервер удалит его огоньки, подарки AstraGram, значок и оформление. Подарки, которые вы дарили друзьям, пропадут и у них.", "The account is connected already. The server will delete its streaks, AstraGram gifts, badge and look. The gifts you gave friends disappear from their profiles too."),
            preferredStyle: .alert
        )
        alert.addAction(UIAlertAction(title: self.t("Отмена", "Cancel"), style: .cancel))
        alert.addAction(UIAlertAction(title: self.t("Отключить", "Disconnect"), style: .destructive, handler: { [weak self] _ in
            self?.decline()
        }))
        alert.astraFollowTheme(self.context)
        self.present(alert, animated: true)
    }

    private func decline() {
        // Only this account says no. With another account of this device connected, that one stays connected and keeps
        // its gifts and streaks (before, this unlinked every account and the server deleted all their data). With
        // none, the app keeps off the server altogether, as before.
        let accountPeerId = self.context.account.peerId
        AstraBotGate.markDone(accountPeerId: accountPeerId)
        AstraBotGate.markDeclined(accountPeerId: accountPeerId)
        if AstraStreakBot.anotherAccountLinked(than: accountPeerId) {
            AstraStreakBot.unlink(accountPeerId: accountPeerId)
        } else {
            AstraGramSettings.update { $0.serverConnection = false }
            AstraStreakBot.unlinkEveryAccountOnDevice()
        }
        self.dismiss(animated: true)
    }

    @objc private func laterPressed() {
        self.dismiss(animated: true)
    }

    @objc private func turnOnPressed() {
        guard !self.isWorking else {
            return
        }
        self.isWorking = true
        self.button.setTitle("", for: .normal)
        self.activity.startAnimating()
        self.statusLabel.isHidden = true
        self.view.setNeedsLayout()

        let engine = self.context.engine
        let accountPeerId = self.context.account.peerId
        let _ = (engine.peers.resolvePeerByName(name: AstraStreakBot.username, referrer: nil)
        |> mapToSignal { result -> Signal<EnginePeer?, NoError> in
            guard case let .result(peer) = result else {
                return .complete()
            }
            return .single(peer)
        }
        |> take(1)
        |> timeout(15.0, queue: Queue.mainQueue(), alternate: .single(nil))
        |> deliverOnMainQueue).start(next: { [weak self] peer in
            guard let peer else {
                self?.failed()
                return
            }
            // A bot the account once blocked could not get /start: unblock it first.
            let unblock = engine.privacy.requestUpdatePeerIsBlocked(peerId: peer.id, isBlocked: false)
            |> timeout(10.0, queue: Queue.mainQueue(), alternate: .complete())
            // requestStartBot puts "/start" in the bot's chat; it is sent as soon as there is a connection.
            let _ = (unblock
            |> then(engine.messages.requestStartBot(botPeerId: peer.id, payload: nil))
            |> deliverOnMainQueue).start(completed: { [weak self] in
                AstraBotGate.markDone(accountPeerId: accountPeerId)
                if let context = self?.context {
                    AstraStreakBot.register(context: context)
                }
                self?.succeeded()
            })
        })
    }

    private func failed() {
        self.isWorking = false
        self.activity.stopAnimating()
        self.button.setTitle(self.t("Повторить", "Try Again"), for: .normal)
        self.statusLabel.text = self.t("Не получилось найти бота. Проверьте интернет и попробуйте ещё раз.", "Could not reach the bot. Check the connection and try again.")
        self.statusLabel.isHidden = false
        self.laterButton.isHidden = false
        UINotificationFeedbackGenerator().notificationOccurred(.error)
        UIView.animate(withDuration: 0.25, animations: {
            self.view.setNeedsLayout()
            self.view.layoutIfNeeded()
        })
    }

    private func succeeded() {
        self.activity.stopAnimating()
        self.button.setTitle(self.t("Готово ✓", "Done ✓"), for: .normal)
        self.button.backgroundColor = .systemGreen
        UINotificationFeedbackGenerator().notificationOccurred(.success)
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) { [weak self] in
            self?.dismiss(animated: true)
        }
    }
}
