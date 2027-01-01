import Foundation
import UIKit
import Display
import ComponentFlow
import TelegramPresentationData
import GlassBackgroundComponent

/// The market's search field: what was typed is reported after a short pause, a cleared field at once.
final class GiftMarketSearchField: UIView, UITextFieldDelegate {
    private let backgroundView = GlassBackgroundView()
    private let iconView = UIImageView()
    private let textField = UITextField()
    private let updated: (String) -> Void
    private var reported = ""
    private var pendingReport: DispatchWorkItem?
    
    init(updated: @escaping (String) -> Void) {
        self.updated = updated
        
        super.init(frame: CGRect())
        
        self.addSubview(self.backgroundView)
        self.iconView.contentMode = .center
        self.iconView.isUserInteractionEnabled = false
        self.backgroundView.contentView.addSubview(self.iconView)
        
        self.textField.delegate = self
        self.textField.font = Font.regular(17.0)
        self.textField.returnKeyType = .search
        self.textField.autocorrectionType = .no
        self.textField.clearButtonMode = .always
        self.textField.addTarget(self, action: #selector(self.textChanged), for: .editingChanged)
        self.backgroundView.contentView.addSubview(self.textField)
    }
    
    required init?(coder: NSCoder) {
        preconditionFailure()
    }
    
    deinit {
        self.pendingReport?.cancel()
    }
    
    func clear() {
        self.pendingReport?.cancel()
        self.textField.text = ""
        self.textField.resignFirstResponder()
        self.reported = ""
    }
    
    func update(size: CGSize, theme: PresentationTheme, placeholder: String, transition: ComponentTransition) {
        self.textField.textColor = theme.rootController.navigationBar.primaryTextColor
        self.textField.tintColor = theme.list.itemAccentColor
        self.textField.keyboardAppearance = theme.overallDarkAppearance ? .dark : .light
        self.textField.attributedPlaceholder = NSAttributedString(string: placeholder, font: Font.regular(17.0), textColor: theme.rootController.navigationBar.secondaryTextColor)
        self.textField.accessibilityLabel = placeholder
        self.iconView.image = UIImage(systemName: "magnifyingglass")?.withRenderingMode(.alwaysTemplate)
        self.iconView.tintColor = theme.rootController.navigationBar.secondaryTextColor
        
        self.backgroundView.update(size: size, cornerRadius: size.height * 0.5, isDark: theme.overallDarkAppearance, tintColor: .init(kind: .panel), isInteractive: true, transition: transition)
        transition.setFrame(view: self.backgroundView, frame: CGRect(origin: CGPoint(), size: size))
        transition.setFrame(view: self.iconView, frame: CGRect(x: 10.0, y: 0.0, width: 28.0, height: size.height))
        transition.setFrame(view: self.textField, frame: CGRect(x: 42.0, y: 0.0, width: max(0.0, size.width - 42.0 - 10.0), height: size.height))
    }
    
    @objc private func textChanged() {
        self.pendingReport?.cancel()
        let report = DispatchWorkItem { [weak self] in
            self?.report()
        }
        self.pendingReport = report
        DispatchQueue.main.asyncAfter(deadline: .now() + ((self.textField.text ?? "").isEmpty ? 0.0 : 0.35), execute: report)
    }
    
    private func report() {
        let text = (self.textField.text ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        if text != self.reported {
            self.reported = text
            self.updated(text)
        }
    }
    
    func textFieldShouldReturn(_ textField: UITextField) -> Bool {
        self.pendingReport?.cancel()
        self.report()
        textField.resignFirstResponder()
        return false
    }
}
