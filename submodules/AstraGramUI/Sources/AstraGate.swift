import CryptoKit
import Foundation
import UIKit
import SwiftSignalKit
import TelegramCore

/// The closing of AstraGram, set by the owner on the admin's site (streak-bot/worker.js, "The app's launch gate"): while
/// it is on, a screen covers the app for everyone but the owner's accounts.
///
/// - The app asks at launch, on every return and every 15 minutes with a plain GET that says nothing about the person.
/// - Only a clear "blocked" closes. No network, an error or an answer that makes no sense leave things as they were, so a
///   broken server closes nobody, and going offline does not open what was closed.
/// - The server names whom the app stays open for as SHA-256 of "astragram-gate:<id>"; the comparison is made here.
/// - With no account logged in the screen stays away, or the owner could not log in on a new device.
///
/// The address is fixed on purpose: it is not the streak bot's address from the settings.
public enum AstraGate {
    private struct Closing: Codable, Equatable {
        var ru: String
        var en: String
        var url: String
        var allow: [String]
    }

    private static let key = "astragram.gate.closing"
    private static var started = false
    private static var accountIds: [Int64] = []
    private static var lastRefresh: CFAbsoluteTime = 0.0
    private static var timer: SwiftSignalKit.Timer?
    private static var window: UIWindow?
    private static weak var previousKeyWindow: UIWindow?

    /// Whether the "closed" screen is over the app.
    static var isClosed: Bool {
        return AstraGate.window != nil
    }

    private static var closing: Closing? = {
        return UserDefaults.standard.data(forKey: AstraGate.key).flatMap { try? JSONDecoder().decode(Closing.self, from: $0) }
    }()

    private static var statusURL: URL? {
        #if DEBUG
        // Tests on the simulator: `--gate-status-url <url>` asks a local server.
        let arguments = ProcessInfo.processInfo.arguments
        if let index = arguments.firstIndex(of: "--gate-status-url"), index + 1 < arguments.count {
            return URL(string: arguments[index + 1])
        }
        #endif
        guard !AstraStudio.isOffline else {
            return nil
        }
        return URL(string: "https://astragram-streak-bot.dedsec-reth0.workers.dev/api/status")
    }

    /// Main queue only. `accountIds`: the Telegram IDs of all logged-in accounts, whenever they change.
    public static func start(accountIds: Signal<[Int64], NoError>) {
        guard !AstraGate.started else {
            return
        }
        AstraGate.started = true
        let _ = (accountIds
        |> deliverOnMainQueue).start(next: { ids in
            AstraGate.accountIds = ids
            AstraGate.update()
        })
        let _ = NotificationCenter.default.addObserver(forName: UIApplication.didBecomeActiveNotification, object: nil, queue: .main, using: { _ in
            AstraGate.update()
            AstraGate.refresh()
        })
        // The app under the screen may still open a field (the passcode), and the keyboard goes over every window.
        let _ = NotificationCenter.default.addObserver(forName: UIResponder.keyboardWillShowNotification, object: nil, queue: .main, using: { _ in
            guard let scene = AstraGate.window?.windowScene else {
                return
            }
            for window in scene.windows where window !== AstraGate.window {
                window.endEditing(true)
            }
        })
        let timer = SwiftSignalKit.Timer(timeout: 15.0 * 60.0, repeat: true, completion: {
            AstraGate.refresh()
        }, queue: Queue.mainQueue())
        AstraGate.timer = timer
        timer.start()
        AstraGate.refresh()
    }

    private static func refresh() {
        let now = CFAbsoluteTimeGetCurrent()
        // Launch and "became active" come together. A closed app asks every time, so it opens as soon as it may.
        guard AstraGate.closing != nil || abs(now - AstraGate.lastRefresh) > 30.0, let url = AstraGate.statusURL else {
            return
        }
        AstraGate.lastRefresh = now
        var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 20.0)
        request.httpShouldHandleCookies = false
        URLSession.shared.dataTask(with: request, completionHandler: { data, response, _ in
            guard (response as? HTTPURLResponse)?.statusCode == 200, let data, let object = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any], let blocked = object["blocked"] as? Bool else {
                return
            }
            var closing: Closing?
            if blocked {
                // Without the list the owner would be shut out too: such an answer is not taken.
                guard let allow = object["allow"] as? [String], !allow.isEmpty else {
                    return
                }
                closing = Closing(ru: object["message"] as? String ?? "", en: object["messageEn"] as? String ?? "", url: object["url"] as? String ?? "", allow: allow)
            }
            DispatchQueue.main.async {
                if AstraGate.closing != closing {
                    AstraGate.closing = closing
                    if let closing, let data = try? JSONEncoder().encode(closing) {
                        UserDefaults.standard.set(data, forKey: AstraGate.key)
                    } else {
                        UserDefaults.standard.removeObject(forKey: AstraGate.key)
                    }
                }
                AstraGate.update()
            }
        }).resume()
    }

    private static func isAllowed(_ closing: Closing) -> Bool {
        return AstraGate.accountIds.contains(where: { id in
            let hash = SHA256.hash(data: Data("astragram-gate:\(id)".utf8)).map { String(format: "%02x", $0) }.joined()
            return closing.allow.contains(hash)
        })
    }

    private static func update() {
        guard let closing = AstraGate.closing, !AstraGate.accountIds.isEmpty, !AstraGate.isAllowed(closing) else {
            if let window = AstraGate.window {
                AstraGate.window = nil
                window.isHidden = true
                AstraGate.previousKeyWindow?.makeKey()
            }
            return
        }
        if let controller = AstraGate.window?.rootViewController as? AstraGateController {
            controller.apply(ru: closing.ru, en: closing.en, url: closing.url)
            return
        }
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        guard let scene = scenes.first(where: { $0.activationState == .foregroundActive }) ?? scenes.first(where: { $0.activationState == .foregroundInactive }) else {
            // In the background: shown when the app becomes active.
            return
        }
        let keyWindow = scene.windows.first(where: { $0.isKeyWindow })
        keyWindow?.endEditing(true)
        AstraGate.previousKeyWindow = keyWindow
        let window = UIWindow(windowScene: scene)
        // Above everything of the app's own (UIKit allows an app no more than 1e7).
        window.windowLevel = UIWindow.Level(rawValue: 9_999_999.0)
        let controller = AstraGateController()
        window.rootViewController = controller
        controller.apply(ru: closing.ru, en: closing.en, url: closing.url)
        window.makeKeyAndVisible()
        AstraGate.window = window
    }
}

private final class AstraGateController: UIViewController {
    private let isRussian = AstraInterfaceLanguage.isRussian
    private let textLabel = UILabel()
    private var newsButton = UIButton(type: .system)
    private var url: URL?

    private func t(_ ru: String, _ en: String) -> String {
        return self.isRussian ? ru : en
    }

    func apply(ru: String, en: String, url: String) {
        let text = self.isRussian ? ru : en
        self.textLabel.text = text.isEmpty ? self.t("Ваш аккаунт и переписка на месте: войдите в обычный Telegram.", "Your account and chats are safe: sign in to the regular Telegram app.") : text
        self.url = URL(string: url).flatMap { $0.scheme == "https" ? $0 : nil }
        self.newsButton.isHidden = self.url == nil
    }

    private func label(_ label: UILabel, font: UIFont, color: UIColor) -> UILabel {
        label.font = font
        label.textColor = color
        label.textAlignment = .center
        label.numberOfLines = 0
        return label
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        self.view.backgroundColor = .systemBackground

        let icon = UIImageView(image: UIImage(systemName: "lock.fill", withConfiguration: UIImage.SymbolConfiguration(pointSize: 56.0, weight: .regular)))
        icon.tintColor = .secondaryLabel
        icon.contentMode = .center
        let title = self.label(UILabel(), font: .systemFont(ofSize: 28.0, weight: .semibold), color: .label)
        title.text = self.t("AstraGram закрыт", "AstraGram Is Closed")
        let text = self.label(self.textLabel, font: .systemFont(ofSize: 17.0), color: .secondaryLabel)

        let telegramButton = UIButton(type: .system)
        telegramButton.setTitle(self.t("Скачать Telegram", "Get Telegram"), for: .normal)
        telegramButton.titleLabel?.font = .systemFont(ofSize: 17.0, weight: .semibold)
        telegramButton.setTitleColor(.white, for: .normal)
        telegramButton.backgroundColor = .systemBlue
        telegramButton.layer.cornerRadius = 25.0
        telegramButton.layer.cornerCurve = .continuous
        telegramButton.addTarget(self, action: #selector(self.telegramPressed), for: .touchUpInside)
        self.newsButton.setTitle(self.t("Новости AstraGram", "AstraGram News"), for: .normal)
        self.newsButton.titleLabel?.font = .systemFont(ofSize: 17.0)
        self.newsButton.addTarget(self, action: #selector(self.newsPressed), for: .touchUpInside)

        let middle = UIStackView(arrangedSubviews: [icon, title, text])
        middle.axis = .vertical
        middle.spacing = 12.0
        middle.setCustomSpacing(24.0, after: icon)
        let bottom = UIStackView(arrangedSubviews: [telegramButton, self.newsButton])
        bottom.axis = .vertical
        bottom.spacing = 8.0
        // The text is the owner's and may be long, and a phone on its side is low: it scrolls.
        let scrollView = UIScrollView()
        scrollView.alwaysBounceVertical = false
        scrollView.contentInsetAdjustmentBehavior = .never
        for view in [scrollView, bottom] as [UIView] {
            view.translatesAutoresizingMaskIntoConstraints = false
            self.view.addSubview(view)
        }
        middle.translatesAutoresizingMaskIntoConstraints = false
        scrollView.addSubview(middle)
        let safe = self.view.safeAreaLayoutGuide
        let middleWidth = middle.widthAnchor.constraint(equalTo: safe.widthAnchor, constant: -64.0)
        let bottomWidth = bottom.widthAnchor.constraint(equalTo: safe.widthAnchor, constant: -32.0)
        // As high as the screen while the text fits.
        let contentHeight = scrollView.contentLayoutGuide.heightAnchor.constraint(equalTo: scrollView.frameLayoutGuide.heightAnchor)
        contentHeight.priority = .defaultLow
        middleWidth.priority = .defaultHigh
        bottomWidth.priority = .defaultHigh
        NSLayoutConstraint.activate([
            middleWidth, bottomWidth, contentHeight,
            middle.widthAnchor.constraint(lessThanOrEqualToConstant: 420.0),
            bottom.widthAnchor.constraint(lessThanOrEqualToConstant: 420.0),
            middle.centerXAnchor.constraint(equalTo: safe.centerXAnchor),
            scrollView.topAnchor.constraint(equalTo: safe.topAnchor),
            scrollView.bottomAnchor.constraint(equalTo: bottom.topAnchor, constant: -12.0),
            scrollView.leadingAnchor.constraint(equalTo: self.view.leadingAnchor),
            scrollView.trailingAnchor.constraint(equalTo: self.view.trailingAnchor),
            scrollView.contentLayoutGuide.widthAnchor.constraint(equalTo: scrollView.frameLayoutGuide.widthAnchor),
            scrollView.contentLayoutGuide.heightAnchor.constraint(greaterThanOrEqualTo: scrollView.frameLayoutGuide.heightAnchor),
            middle.centerYAnchor.constraint(equalTo: scrollView.contentLayoutGuide.centerYAnchor),
            middle.topAnchor.constraint(greaterThanOrEqualTo: scrollView.contentLayoutGuide.topAnchor, constant: 16.0),
            middle.bottomAnchor.constraint(lessThanOrEqualTo: scrollView.contentLayoutGuide.bottomAnchor, constant: -16.0),
            bottom.centerXAnchor.constraint(equalTo: safe.centerXAnchor),
            bottom.bottomAnchor.constraint(equalTo: safe.bottomAnchor, constant: -16.0),
            telegramButton.heightAnchor.constraint(equalToConstant: 50.0),
            self.newsButton.heightAnchor.constraint(equalToConstant: 44.0)
        ])
    }

    @objc private func telegramPressed() {
        // The App Store page, which opens Telegram when it is installed: a tg:// link would come back to AstraGram.
        if let url = URL(string: "https://apps.apple.com/app/id686449807") {
            UIApplication.shared.open(url)
        }
    }

    @objc private func newsPressed() {
        if let url = self.url {
            UIApplication.shared.open(url)
        }
    }
}
