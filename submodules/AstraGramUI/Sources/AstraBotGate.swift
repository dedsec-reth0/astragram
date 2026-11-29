import Foundation
import UIKit
import AsyncDisplayKit
import SwiftSignalKit
import TelegramCore
import AccountContext
import AnimatedStickerNode
import TelegramAnimatedStickerNode

/// The "turn on the AstraGram bot" screen: every account, old or newly logged in, is asked to start the bot
/// (@infoastragram_bot, `AstraStreakBot.username`). It comes back at every launch and every return to the app until
/// the account has done it; the "Turn On" button sends the bot /start by itself. Done is kept per account.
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

    private static weak var presented: AstraBotGateController?

    /// Shows the screen over the app when this account has not started the bot yet (and it is not already shown).
    public static func presentIfNeeded(context: AccountContext, window: UIWindow?) {
        guard AstraStreakBot.isAvailable, !AstraBotGate.isDone(accountPeerId: context.account.peerId) else {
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
    private let titleLabel = UILabel()
    private let textLabel = UILabel()
    private let button = UIButton(type: .system)
    private let activity = UIActivityIndicatorView(style: .medium)
    private let statusLabel = UILabel()
    private let laterButton = UIButton(type: .system)
    private var isWorking = false

    init(context: AccountContext) {
        self.context = context
        let language = Locale.preferredLanguages.first?.lowercased() ?? ""
        self.isRussian = language.hasPrefix("ru") || language.hasPrefix("uk") || language.hasPrefix("be")
        super.init(nibName: nil, bundle: nil)
        self.modalPresentationStyle = .overFullScreen
        self.modalTransitionStyle = .crossDissolve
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
        self.view.backgroundColor = .clear

        self.dimView.backgroundColor = UIColor(white: 0.0, alpha: 0.6)
        self.view.addSubview(self.dimView)

        self.card.backgroundColor = UIColor { traits in
            traits.userInterfaceStyle == .dark ? UIColor(red: 0.11, green: 0.11, blue: 0.13, alpha: 1.0) : UIColor.white
        }
        self.card.layer.cornerRadius = 28.0
        self.card.layer.cornerCurve = .continuous
        self.card.clipsToBounds = true
        self.view.addSubview(self.card)

        // A waving hand, one of Telegram's own animated emoji.
        self.animationNode.setup(source: AnimatedStickerNodeLocalFileSource(name: "HandWaveEmoji"), width: 360, height: 360, playbackMode: .loop, mode: .direct(cachePathPrefix: nil))
        self.animationNode.visibility = true
        self.card.addSubview(self.animationNode.view)

        self.titleLabel.text = self.t("Включите бота AstraGram", "Turn On the AstraGram Bot")
        self.titleLabel.font = UIFont.systemFont(ofSize: 22.0, weight: .bold)
        self.titleLabel.textAlignment = .center
        self.titleLabel.numberOfLines = 0
        self.titleLabel.textColor = .label
        self.card.addSubview(self.titleLabel)

        let bot = "@" + AstraStreakBot.username
        self.textLabel.text = self.t(
            "Это обязательно для каждого аккаунта. Через бота \(bot) приходят важные новости AstraGram, обновления и уведомления, на нём работают огоньки и подарки.\n\nНажмите «Включить» — AstraGram сам запустит бота (отправит ему /start). Больше ничего делать не нужно.",
            "Every account needs this. The \(bot) bot brings important AstraGram news, updates and notices, and streaks and gifts run on it.\n\nTap \"Turn On\" and AstraGram starts the bot for you (sends it /start). Nothing else to do."
        )
        self.textLabel.font = UIFont.systemFont(ofSize: 16.0)
        self.textLabel.textAlignment = .center
        self.textLabel.numberOfLines = 0
        self.textLabel.textColor = .secondaryLabel
        self.card.addSubview(self.textLabel)

        self.button.setTitle(self.t("Включить", "Turn On"), for: .normal)
        self.button.titleLabel?.font = UIFont.systemFont(ofSize: 17.0, weight: .semibold)
        self.button.setTitleColor(.white, for: .normal)
        self.button.backgroundColor = UIColor(red: 0.545, green: 0.361, blue: 0.965, alpha: 1.0)
        self.button.layer.cornerRadius = 14.0
        self.button.layer.cornerCurve = .continuous
        self.button.addTarget(self, action: #selector(self.turnOnPressed), for: .touchUpInside)
        self.card.addSubview(self.button)

        self.activity.color = .white
        self.activity.hidesWhenStopped = true
        self.button.addSubview(self.activity)

        self.statusLabel.font = UIFont.systemFont(ofSize: 14.0)
        self.statusLabel.textAlignment = .center
        self.statusLabel.numberOfLines = 0
        self.statusLabel.textColor = .systemRed
        self.statusLabel.isHidden = true
        self.card.addSubview(self.statusLabel)

        // Only after a failed try (no network, say), so nobody is locked out of the app; the screen comes back later.
        self.laterButton.setTitle(self.t("Позже", "Later"), for: .normal)
        self.laterButton.titleLabel?.font = UIFont.systemFont(ofSize: 15.0)
        self.laterButton.setTitleColor(.secondaryLabel, for: .normal)
        self.laterButton.isHidden = true
        self.laterButton.addTarget(self, action: #selector(self.laterPressed), for: .touchUpInside)
        self.card.addSubview(self.laterButton)
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        let bounds = self.view.bounds
        self.dimView.frame = bounds
        let safe = self.view.safeAreaInsets
        let width = min(bounds.width - 32.0 - safe.left - safe.right, 380.0)
        let inner = width - 48.0

        var y: CGFloat = 28.0
        let animationSize: CGFloat = 120.0
        self.animationNode.view.frame = CGRect(x: (width - animationSize) / 2.0, y: y, width: animationSize, height: animationSize)
        self.animationNode.updateLayout(size: CGSize(width: animationSize, height: animationSize))
        y += animationSize + 16.0

        let titleSize = self.titleLabel.sizeThatFits(CGSize(width: inner, height: .greatestFiniteMagnitude))
        self.titleLabel.frame = CGRect(x: 24.0, y: y, width: inner, height: ceil(titleSize.height))
        y += ceil(titleSize.height) + 12.0

        let textSize = self.textLabel.sizeThatFits(CGSize(width: inner, height: .greatestFiniteMagnitude))
        self.textLabel.frame = CGRect(x: 24.0, y: y, width: inner, height: ceil(textSize.height))
        y += ceil(textSize.height) + 24.0

        self.button.frame = CGRect(x: 24.0, y: y, width: inner, height: 52.0)
        self.activity.center = CGPoint(x: inner / 2.0, y: 26.0)
        y += 52.0

        if !self.statusLabel.isHidden {
            let statusSize = self.statusLabel.sizeThatFits(CGSize(width: inner, height: .greatestFiniteMagnitude))
            y += 12.0
            self.statusLabel.frame = CGRect(x: 24.0, y: y, width: inner, height: ceil(statusSize.height))
            y += ceil(statusSize.height)
        }
        if !self.laterButton.isHidden {
            y += 6.0
            self.laterButton.frame = CGRect(x: 24.0, y: y, width: inner, height: 40.0)
            y += 40.0
        }
        y += 24.0

        let maxHeight = bounds.height - safe.top - safe.bottom - 24.0
        let height = min(y, maxHeight)
        self.card.frame = CGRect(x: floor((bounds.width - width) / 2.0), y: floor(safe.top + (bounds.height - safe.top - safe.bottom - height) / 2.0), width: width, height: height)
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
