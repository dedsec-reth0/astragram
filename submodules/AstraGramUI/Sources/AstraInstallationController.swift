import UIKit

/// Available before an account exists as well as from AstraGram → About.
final class AstraInstallationController: UITableViewController {
    private enum Action {
        case install
        case credentials
        case refresh
    }

    private struct Step {
        let title: String
        let text: String
        let link: String
        let symbol: String
        let action: Action
    }

    private let russian: Bool
    private var steps: [Step] = []

    init(russian: Bool) {
        self.russian = russian
        super.init(style: .insetGrouped)
        self.title = russian ? "Установка и подпись" : "Installation and Signing"
        self.navigationItem.rightBarButtonItem = UIBarButtonItem(barButtonSystemItem: .done, target: self, action: #selector(self.close))
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        self.navigationController?.astraFollowTheme()
        let ru = self.russian
        let renewal: String
        if let date = AstraSignatureExpiry.expirationDate {
            let time = AstraSignatureExpiry.formatted(date, russian: ru)
            renewal = ru ? "Подпись действует до: \(time)." : "Your signature expires on \(time)."
        } else {
            renewal = ru ? "Срок подписи указан в разделе My Apps. С бесплатным Apple ID это обычно 7 дней." : "Check My Apps for the expiry date. A free Apple ID usually gives you 7 days."
        }
        self.steps = [
            Step(
                title: ru ? "1. Установите AstraGram" : "1. Install AstraGram",
                text: ru ? "На странице установки выберите AltStore или SideStore. Добавьте источник AstraGram и нажмите Free. Для бесплатного Apple ID выберите обычную версию." : "Choose AltStore or SideStore on the installation page. Add the AstraGram source and tap Free. Choose the standard version for a free Apple ID.",
                link: ru ? "Страница установки" : "Installation page",
                symbol: "square.and.arrow.down",
                action: .install
            ),
            Step(
                title: ru ? "2. Получите ключи Telegram" : "2. Get your Telegram keys",
                text: ru ? "Войдите на my.telegram.org, откройте API development tools и создайте приложение. Введите свои API ID и API Hash при первом запуске AstraGram. Никому их не отправляйте." : "Sign in at my.telegram.org, open API development tools and create an application. Enter your own API ID and API Hash when you first open AstraGram. Keep both private.",
                link: "my.telegram.org",
                symbol: "key",
                action: .credentials
            ),
            Step(
                title: ru ? "3. Продлите подпись" : "3. Refresh the signature",
                text: renewal + (ru ? " До истечения срока откройте My Apps и нажмите Refresh All. Если AstraGram уже не открывается, сначала попробуйте продлить подпись без удаления приложения." : " Open My Apps and tap Refresh All before it expires. If AstraGram no longer opens, try refreshing it before you uninstall it."),
                link: ru ? "Открыть AltStore или SideStore" : "Open AltStore or SideStore",
                symbol: "arrow.triangle.2.circlepath",
                action: .refresh
            )
        ]
    }

    override func numberOfSections(in tableView: UITableView) -> Int {
        return self.steps.count
    }

    override func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
        return 2
    }

    override func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        let step = self.steps[indexPath.section]
        let cell = UITableViewCell(style: .default, reuseIdentifier: nil)
        var content = cell.defaultContentConfiguration()
        content.textProperties.numberOfLines = 0
        if indexPath.row == 0 {
            content.text = step.title
            content.textProperties.font = .preferredFont(forTextStyle: .headline)
            content.secondaryText = step.text
            content.secondaryTextProperties.numberOfLines = 0
            content.secondaryTextProperties.font = .preferredFont(forTextStyle: .subheadline)
            content.secondaryTextProperties.color = .secondaryLabel
            content.textToSecondaryTextVerticalPadding = 6
            content.directionalLayoutMargins.top = 14
            content.directionalLayoutMargins.bottom = 14
            cell.selectionStyle = .none
            cell.accessibilityTraits = .staticText
        } else {
            content.image = UIImage(systemName: step.symbol)
            content.text = step.link
            content.textProperties.color = self.view.tintColor
            cell.accessoryType = .disclosureIndicator
            cell.accessibilityTraits = .link
        }
        cell.contentConfiguration = content
        return cell
    }

    override func tableView(_ tableView: UITableView, willSelectRowAt indexPath: IndexPath) -> IndexPath? {
        return indexPath.row == 1 ? indexPath : nil
    }

    override func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
        tableView.deselectRow(at: indexPath, animated: true)
        switch self.steps[indexPath.section].action {
        case .install:
            if let url = URL(string: AstraLinks.installPage(russian: self.russian)) {
                UIApplication.shared.open(url)
            }
        case .credentials:
            if let url = URL(string: "https://my.telegram.org/apps") {
                UIApplication.shared.open(url)
            }
        case .refresh:
            AstraSignatureExpiry.openSigningApp(russian: self.russian)
        }
    }

    @objc private func close() {
        self.dismiss(animated: true)
    }
}
