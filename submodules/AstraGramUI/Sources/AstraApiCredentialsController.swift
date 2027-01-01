import Foundation
import UIKit
import BuildConfig
import TelegramCore

/// The screen where the user enters their own Telegram API ID and hash (from my.telegram.org). It is shown on the
/// first launch, before anything else starts, and from AstraGram settings to change them.
public final class AstraApiCredentialsController: UIViewController, UITextFieldDelegate {
    private let baseAppBundleId: String
    private let isInitialSetup: Bool
    private let completion: () -> Void
    private let isRussian: Bool

    private let scrollView = UIScrollView()
    private let stackView = UIStackView()
    private let apiIdField = UITextField()
    private let apiHashField = UITextField()
    private let errorLabel = UILabel()
    private let saveButton = UIButton(type: .system)
    private var visibleHeight: CGFloat = 0.0

    public init(baseAppBundleId: String, isInitialSetup: Bool, completion: @escaping () -> Void) {
        self.baseAppBundleId = baseAppBundleId
        self.isInitialSetup = isInitialSetup
        self.completion = completion
        self.isRussian = AstraInterfaceLanguage.isRussian
        super.init(nibName: nil, bundle: nil)
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    private func t(_ ru: String, _ en: String) -> String {
        return self.isRussian ? ru : en
    }

    override public func viewDidLoad() {
        super.viewDidLoad()
        self.astraFollowTheme()
        self.view.backgroundColor = .systemGroupedBackground

        self.scrollView.translatesAutoresizingMaskIntoConstraints = false
        self.scrollView.keyboardDismissMode = .interactive
        self.scrollView.alwaysBounceVertical = true
        self.view.addSubview(self.scrollView)

        self.stackView.axis = .vertical
        self.stackView.spacing = 14.0
        self.stackView.translatesAutoresizingMaskIntoConstraints = false
        self.scrollView.addSubview(self.stackView)

        NSLayoutConstraint.activate([
            self.scrollView.leadingAnchor.constraint(equalTo: self.view.leadingAnchor),
            self.scrollView.trailingAnchor.constraint(equalTo: self.view.trailingAnchor),
            self.scrollView.topAnchor.constraint(equalTo: self.view.topAnchor),
            self.scrollView.bottomAnchor.constraint(equalTo: self.view.keyboardLayoutGuide.topAnchor),
            // Without a content width nothing scrolls to a field or to what VoiceOver reads.
            self.scrollView.contentLayoutGuide.widthAnchor.constraint(equalTo: self.scrollView.frameLayoutGuide.widthAnchor),
            self.stackView.leadingAnchor.constraint(equalTo: self.scrollView.frameLayoutGuide.leadingAnchor, constant: 24.0),
            self.stackView.trailingAnchor.constraint(equalTo: self.scrollView.frameLayoutGuide.trailingAnchor, constant: -24.0),
            self.stackView.topAnchor.constraint(equalTo: self.scrollView.contentLayoutGuide.topAnchor, constant: 64.0),
            self.stackView.bottomAnchor.constraint(equalTo: self.scrollView.contentLayoutGuide.bottomAnchor, constant: -32.0)
        ])

        // The app's icon (the default alternate icon's file lies in the bundle).
        let iconView = UIImageView(image: UIImage(named: "BlueIcon"))
        iconView.contentMode = .scaleAspectFit
        iconView.layer.cornerRadius = 19.0
        iconView.layer.cornerCurve = .continuous
        iconView.clipsToBounds = true
        iconView.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            iconView.widthAnchor.constraint(equalToConstant: 84.0),
            iconView.heightAnchor.constraint(equalToConstant: 84.0)
        ])
        let iconContainer = UIStackView(arrangedSubviews: [iconView])
        iconContainer.axis = .vertical
        iconContainer.alignment = .center
        self.stackView.addArrangedSubview(iconContainer)

        let titleLabel = UILabel()
        titleLabel.text = "AstraGram"
        titleLabel.font = UIFont.systemFont(ofSize: 28.0, weight: .bold)
        titleLabel.textAlignment = .center
        self.stackView.addArrangedSubview(titleLabel)

        let textLabel = UILabel()
        textLabel.numberOfLines = 0
        textLabel.font = UIFont.systemFont(ofSize: 15.0)
        textLabel.textColor = .secondaryLabel
        textLabel.textAlignment = .center
        textLabel.text = self.t(
            "Для работы нужны ваши собственные API ID и API Hash. Получите их на my.telegram.org → API development tools (войдите своим номером, создайте приложение с любым названием) и вставьте сюда. Они хранятся только на этом устройстве.",
            "AstraGram needs your own API ID and API hash. Get them at my.telegram.org → API development tools (log in with your number, create an app with any name) and paste them here. They are stored on this device only."
        )
        self.stackView.addArrangedSubview(textLabel)

        let linkButton = UIButton(type: .system)
        linkButton.setTitle(self.t("Открыть my.telegram.org", "Open my.telegram.org"), for: .normal)
        linkButton.titleLabel?.font = UIFont.systemFont(ofSize: 16.0, weight: .medium)
        linkButton.addTarget(self, action: #selector(self.openSitePressed), for: .touchUpInside)
        self.stackView.addArrangedSubview(linkButton)

        let guideButton = UIButton(type: .system)
        guideButton.setTitle(self.t("Установка и подпись", "Installation and Signing"), for: .normal)
        guideButton.titleLabel?.font = UIFont.preferredFont(forTextStyle: .subheadline)
        guideButton.addTarget(self, action: #selector(self.openGuide), for: .touchUpInside)
        self.stackView.addArrangedSubview(guideButton)

        self.configure(field: self.apiIdField, placeholder: "API ID (1234567)", keyboardType: .numberPad)
        // The number pad has no Return key.
        let toolbar = UIToolbar(frame: CGRect(x: 0.0, y: 0.0, width: self.view.bounds.width, height: 44.0))
        toolbar.items = [
            UIBarButtonItem(systemItem: .flexibleSpace),
            UIBarButtonItem(title: self.t("Дальше", "Next"), style: .done, target: self, action: #selector(self.nextPressed))
        ]
        self.apiIdField.inputAccessoryView = toolbar
        self.configure(field: self.apiHashField, placeholder: "API Hash (0123456789abcdef…)", keyboardType: .asciiCapable)

        self.errorLabel.numberOfLines = 0
        self.errorLabel.font = UIFont.systemFont(ofSize: 14.0)
        self.errorLabel.textColor = .systemRed
        self.errorLabel.textAlignment = .center
        self.errorLabel.isHidden = true
        self.stackView.addArrangedSubview(self.errorLabel)

        self.saveButton.setTitle(self.t("Сохранить и продолжить", "Save and Continue"), for: .normal)
        self.saveButton.titleLabel?.font = UIFont.systemFont(ofSize: 17.0, weight: .semibold)
        self.saveButton.backgroundColor = .systemBlue
        self.saveButton.setTitleColor(.white, for: .normal)
        self.saveButton.layer.cornerRadius = 12.0
        self.saveButton.heightAnchor.constraint(equalToConstant: 50.0).isActive = true
        self.saveButton.addTarget(self, action: #selector(self.savePressed), for: .touchUpInside)
        self.stackView.addArrangedSubview(self.saveButton)

        if !self.isInitialSetup {
            let cancelButton = UIButton(type: .system)
            cancelButton.setTitle(self.t("Отмена", "Cancel"), for: .normal)
            cancelButton.addTarget(self, action: #selector(self.cancelPressed), for: .touchUpInside)
            self.stackView.addArrangedSubview(cancelButton)
        }
    }

    private func configure(field: UITextField, placeholder: String, keyboardType: UIKeyboardType) {
        field.placeholder = placeholder
        field.keyboardType = keyboardType
        field.autocorrectionType = .no
        field.autocapitalizationType = .none
        field.spellCheckingType = .no
        field.clearButtonMode = .whileEditing
        field.borderStyle = .none
        field.backgroundColor = .secondarySystemGroupedBackground
        field.layer.cornerRadius = 10.0
        field.font = UIFont.monospacedSystemFont(ofSize: 16.0, weight: .regular)
        field.leftView = UIView(frame: CGRect(x: 0.0, y: 0.0, width: 12.0, height: 1.0))
        field.leftViewMode = .always
        field.heightAnchor.constraint(equalToConstant: 48.0).isActive = true
        field.delegate = self
        self.stackView.addArrangedSubview(field)
    }

    @objc private func openGuide() {
        let guide = UINavigationController(rootViewController: AstraInstallationController(russian: self.isRussian))
        guide.modalPresentationStyle = .formSheet
        self.present(guide, animated: true)
    }

    @objc private func openSitePressed() {
        if let url = URL(string: "https://my.telegram.org/apps") {
            UIApplication.shared.open(url)
        }
    }

    @objc private func cancelPressed() {
        self.dismiss(animated: true)
    }

    @objc private func nextPressed() {
        self.apiHashField.becomeFirstResponder()
    }

    @objc private func savePressed() {
        let idText = (self.apiIdField.text ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        let hashText = (self.apiHashField.text ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        guard let apiId = Int32(idText), apiId > 0 else {
            self.showError(self.t("API ID — это число, например 1234567.", "The API ID is a number, like 1234567."))
            return
        }
        guard BuildConfig.astraStoreApiCredentials(apiId: apiId, apiHash: hashText, baseAppBundleId: self.baseAppBundleId) else {
            self.showError(self.t("API Hash — это 32 символа: цифры и буквы a–f.", "The API hash is 32 characters: digits and letters a–f."))
            return
        }
        self.view.endEditing(true)
        if self.isInitialSetup {
            self.completion()
        } else {
            let alert = UIAlertController(title: nil, message: self.t("Сохранено. Новые ключи начнут работать после перезапуска приложения.", "Saved. The new keys are used after the app restarts."), preferredStyle: .alert)
            alert.addAction(UIAlertAction(title: "OK", style: .default, handler: { [weak self] _ in
                self?.dismiss(animated: true)
                self?.completion()
            }))
            alert.astraFollowTheme()
            self.present(alert, animated: true)
        }
    }

    private func showError(_ text: String) {
        self.errorLabel.text = text
        self.errorLabel.isHidden = false
        self.view.layoutIfNeeded()
        self.scrollView.scrollRectToVisible(self.stackView.convert(self.errorLabel.frame.union(self.saveButton.frame), to: self.scrollView), animated: true)
        UIAccessibility.post(notification: .announcement, argument: text)
    }

    override public func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        // The keyboard opened, closed or changed its height.
        if self.visibleHeight != self.scrollView.bounds.height {
            self.visibleHeight = self.scrollView.bounds.height
            // After the scroll view has set its own offset for the new size.
            DispatchQueue.main.async { [weak self] in
                self?.revealActiveField()
            }
        }
    }

    /// The field being filled in with the save button, above the keyboard: the keyboard used to cover half of the API Hash field.
    private func revealActiveField() {
        guard let field = [self.apiIdField, self.apiHashField].first(where: { $0.isFirstResponder }) else {
            return
        }
        let withButton = field.frame.union(self.saveButton.frame)
        let target = withButton.height <= self.scrollView.bounds.height ? withButton : field.frame
        self.scrollView.scrollRectToVisible(self.stackView.convert(target, to: self.scrollView).insetBy(dx: 0.0, dy: -10.0), animated: true)
    }

    public func textFieldShouldReturn(_ textField: UITextField) -> Bool {
        if textField === self.apiIdField {
            self.apiHashField.becomeFirstResponder()
        } else {
            self.savePressed()
        }
        return true
    }
}

// MARK: Login errors about the keys

public extension AstraApiCredentialsController {
    private static var isRussianLocale: Bool {
        return AstraInterfaceLanguage.isRussian
    }

    /// Whether a login error from Telegram means the API ID and Hash themselves were refused.
    static func isCredentialsError(_ description: String) -> Bool {
        return description == "API_ID_INVALID" || description == "API_ID_PUBLISHED_FLOOD"
    }

    static func credentialsErrorText(_ description: String) -> String {
        let ru = AstraApiCredentialsController.isRussianLocale
        if description == "API_ID_PUBLISHED_FLOOD" {
            return ru ? "Telegram не принимает эти API ID и Hash: ими пользуется слишком много людей. Создайте свои на my.telegram.org и введите их заново." : "Telegram refuses this API ID and Hash: too many people use them. Create your own at my.telegram.org and enter them again."
        }
        return ru ? "Telegram не принял API ID и Hash. Скорее всего, в них опечатка. Скопируйте оба значения с my.telegram.org → API development tools и введите заново." : "Telegram did not accept your API ID and Hash. Most likely there is a typo. Copy both values from my.telegram.org → API development tools and enter them again."
    }

    static var reenterTitle: String {
        return AstraApiCredentialsController.isRussianLocale ? "Ввести заново" : "Enter Again"
    }

    /// Presents the screen to change the keys above whatever is on screen in `window`.
    static func presentReentry(in window: UIWindow?) {
        var top = window?.rootViewController
        while let presented = top?.presentedViewController {
            top = presented
        }
        top?.present(AstraApiCredentialsController(baseAppBundleId: Bundle.main.bundleIdentifier ?? "", isInitialSetup: false, completion: {}), animated: true)
    }
}
