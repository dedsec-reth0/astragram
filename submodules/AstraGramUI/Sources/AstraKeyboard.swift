import Foundation
import UIKit
import TelegramCore
import CryptoKit

// MARK: - Theme

/// A keyboard theme: colors, key shape, font and an optional background picture. Built-in themes ship with the app;
/// more are installed from the AstraGram keyboard store or from any link to a theme file (the same JSON).
public struct AstraKeyboardTheme: Codable, Equatable {
    public var id: String
    public var name: String
    public var author: String?
    /// One to three colors, top to bottom ("#RRGGBB" or "#RRGGBBAA").
    public var background: [String]
    /// A picture under the keys, drawn to fill (http/https).
    public var backgroundImage: String?
    public var key: String
    public var keyText: String
    public var special: String
    public var specialText: String?
    public var accent: String
    public var accentText: String?
    public var keyBorder: String?
    /// The color the key letters glow in (neon themes).
    public var glow: String?
    public var cornerRadius: Double?
    public var shadow: Bool?
    /// "default", "rounded", "mono" or "serif".
    public var font: String?
    public var pressed: String?

    var resolvedFont: (CGFloat, UIFont.Weight) -> UIFont {
        let design: UIFontDescriptor.SystemDesign
        switch self.font {
        case "rounded": design = .rounded
        case "mono": design = .monospaced
        case "serif": design = .serif
        default: design = .default
        }
        return { size, weight in
            let base = UIFont.systemFont(ofSize: size, weight: weight)
            if let descriptor = base.fontDescriptor.withDesign(design) {
                return UIFont(descriptor: descriptor, size: size)
            }
            return base
        }
    }
}

extension UIColor {
    /// "#RRGGBB" or "#RRGGBBAA"; nil for anything else.
    convenience init?(astraHex: String?) {
        guard var hex = astraHex?.trimmingCharacters(in: .whitespaces) else {
            return nil
        }
        if hex.hasPrefix("#") {
            hex.removeFirst()
        }
        guard hex.count == 6 || hex.count == 8, let value = UInt64(hex, radix: 16) else {
            return nil
        }
        let hasAlpha = hex.count == 8
        let r = CGFloat((value >> (hasAlpha ? 24 : 16)) & 0xff) / 255.0
        let g = CGFloat((value >> (hasAlpha ? 16 : 8)) & 0xff) / 255.0
        let b = CGFloat((value >> (hasAlpha ? 8 : 0)) & 0xff) / 255.0
        let a = hasAlpha ? CGFloat(value & 0xff) / 255.0 : 1.0
        self.init(red: r, green: g, blue: b, alpha: a)
    }
}

public enum AstraKeyboardThemes {
    /// Themes that come with the app.
    public static let builtIn: [AstraKeyboardTheme] = [
        AstraKeyboardTheme(id: "astra", name: "AstraGram", author: "AstraGram", background: ["#1a1033", "#0c1a3a"], backgroundImage: nil, key: "#ffffff1f", keyText: "#ffffff", special: "#ffffff12", specialText: "#ffffffcc", accent: "#8b5cf6", accentText: "#ffffff", keyBorder: "#ffffff22", glow: nil, cornerRadius: 9, shadow: false, font: "rounded", pressed: "#8b5cf666"),
        AstraKeyboardTheme(id: "neon", name: "Neon", author: "AstraGram", background: ["#05050a"], backgroundImage: nil, key: "#00000000", keyText: "#5ff7ff", special: "#00000000", specialText: "#ff4fd8", accent: "#ff4fd833", accentText: "#ff4fd8", keyBorder: "#5ff7ff88", glow: "#5ff7ff", cornerRadius: 8, shadow: false, font: "rounded", pressed: "#5ff7ff33"),
        AstraKeyboardTheme(id: "sakura", name: "Sakura", author: "AstraGram", background: ["#ffd6e5", "#f7a8c4"], backgroundImage: nil, key: "#ffffffd9", keyText: "#7a2848", special: "#ffffff80", specialText: "#7a2848", accent: "#e0457b", accentText: "#ffffff", keyBorder: nil, glow: nil, cornerRadius: 12, shadow: true, font: "rounded", pressed: "#ffb3cc"),
        AstraKeyboardTheme(id: "ocean", name: "Ocean", author: "AstraGram", background: ["#0b3d5c", "#1b7fa6", "#3ec1d3"], backgroundImage: nil, key: "#ffffff2e", keyText: "#ffffff", special: "#00000026", specialText: "#e6fbff", accent: "#ffffff", accentText: "#0b3d5c", keyBorder: "#ffffff33", glow: nil, cornerRadius: 10, shadow: false, font: "default", pressed: "#ffffff55"),
        AstraKeyboardTheme(id: "matrix", name: "Matrix", author: "AstraGram", background: ["#000000", "#001a08"], backgroundImage: nil, key: "#00ff4114", keyText: "#33ff66", special: "#00ff410a", specialText: "#1fcc4f", accent: "#00ff41", accentText: "#000000", keyBorder: "#00ff4155", glow: "#00ff41", cornerRadius: 3, shadow: false, font: "mono", pressed: "#00ff4144"),
        AstraKeyboardTheme(id: "gold", name: "Gold", author: "AstraGram", background: ["#0d0b07", "#1f1a10"], backgroundImage: nil, key: "#ffffff0d", keyText: "#f2cf75", special: "#ffffff08", specialText: "#c9a24a", accent: "#d4a740", accentText: "#1a1408", keyBorder: "#d4a74066", glow: nil, cornerRadius: 7, shadow: false, font: "serif", pressed: "#d4a74044"),
        AstraKeyboardTheme(id: "candy", name: "Candy", author: "AstraGram", background: ["#a1c4fd", "#c2e9fb", "#fbc2eb"], backgroundImage: nil, key: "#ffffffcc", keyText: "#5b3fa0", special: "#ffffff73", specialText: "#5b3fa0", accent: "#ff7eb3", accentText: "#ffffff", keyBorder: nil, glow: nil, cornerRadius: 14, shadow: true, font: "rounded", pressed: "#ffffff"),
        AstraKeyboardTheme(id: "graphite", name: "Graphite", author: "AstraGram", background: ["#1c1c1e"], backgroundImage: nil, key: "#3a3a3c", keyText: "#ffffff", special: "#2c2c2e", specialText: "#ffffff", accent: "#0a84ff", accentText: "#ffffff", keyBorder: nil, glow: nil, cornerRadius: 6, shadow: true, font: "default", pressed: "#5a5a5e"),
        AstraKeyboardTheme(id: "paper", name: "Paper", author: "AstraGram", background: ["#d1d3d9"], backgroundImage: nil, key: "#ffffff", keyText: "#111111", special: "#adb1bb", specialText: "#111111", accent: "#007aff", accentText: "#ffffff", keyBorder: nil, glow: nil, cornerRadius: 6, shadow: true, font: "default", pressed: "#e5e5ea"),
        AstraKeyboardTheme(id: "sunset", name: "Sunset", author: "AstraGram", background: ["#2b1055", "#d53369", "#ffb347"], backgroundImage: nil, key: "#ffffff26", keyText: "#ffffff", special: "#00000026", specialText: "#fff1e0", accent: "#ffffff", accentText: "#d53369", keyBorder: "#ffffff30", glow: nil, cornerRadius: 11, shadow: false, font: "rounded", pressed: "#ffffff50")
    ]

    /// Where the store's list of themes lives (on the AstraGram site).
    public static let storeURL = URL(string: "https://dedsec-reth0.github.io/astragram/keyboards.json")!

    private static let installedKey = "astragram.keyboardThemes.installed"

    /// Themes installed from the store or a link (built-in ones are always there).
    public static var installed: [AstraKeyboardTheme] {
        get {
            guard let data = UserDefaults.standard.data(forKey: installedKey), let themes = try? JSONDecoder().decode([AstraKeyboardTheme].self, from: data) else {
                return []
            }
            return themes
        }
        set {
            if let data = try? JSONEncoder().encode(newValue) {
                UserDefaults.standard.set(data, forKey: installedKey)
            }
        }
    }

    public static var all: [AstraKeyboardTheme] {
        return builtIn + installed.filter { theme in !builtIn.contains(where: { $0.id == theme.id }) }
    }

    public static func theme(id: String) -> AstraKeyboardTheme {
        return all.first(where: { $0.id == id }) ?? builtIn[0]
    }

    public static func install(_ theme: AstraKeyboardTheme) {
        var list = installed.filter { $0.id != theme.id }
        list.append(theme)
        installed = list
    }

    public static func remove(id: String) {
        installed = installed.filter { $0.id != id }
    }

    /// A theme file is one theme object or a list of them (`{"themes": [...]}` or `[...]`).
    public static func parse(_ data: Data) -> [AstraKeyboardTheme] {
        let decoder = JSONDecoder()
        if let one = try? decoder.decode(AstraKeyboardTheme.self, from: data) {
            return [one].filter(isValid)
        }
        if let list = try? decoder.decode([AstraKeyboardTheme].self, from: data) {
            return list.filter(isValid)
        }
        struct Wrapper: Codable { var themes: [AstraKeyboardTheme] }
        if let wrapper = try? decoder.decode(Wrapper.self, from: data) {
            return wrapper.themes.filter(isValid)
        }
        return []
    }

    private static func isValid(_ theme: AstraKeyboardTheme) -> Bool {
        return !theme.id.isEmpty && theme.id.count <= 64 && !theme.name.isEmpty && !theme.background.isEmpty && UIColor(astraHex: theme.background[0]) != nil && UIColor(astraHex: theme.keyText) != nil
    }

    /// Loads themes from `url` (the store list or a theme file someone shared).
    public static func load(url: URL, completion: @escaping ([AstraKeyboardTheme]) -> Void) {
        guard url.scheme == "https" || url.scheme == "http" else {
            completion([])
            return
        }
        var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 15.0)
        request.setValue("AstraGram", forHTTPHeaderField: "User-Agent")
        URLSession.shared.dataTask(with: request, completionHandler: { data, _, _ in
            let themes = data.flatMap { $0.count < 512 * 1024 ? parse($0) : nil } ?? []
            DispatchQueue.main.async {
                completion(themes)
            }
        }).resume()
    }

    private static var imageCache: [String: UIImage] = [:]

    /// A theme's background picture, kept in memory and in Caches after the first download.
    static func backgroundImage(_ urlString: String, completion: @escaping (UIImage?) -> Void) {
        if let image = imageCache[urlString] {
            completion(image)
            return
        }
        guard let url = URL(string: urlString), url.scheme == "https" else {
            completion(nil)
            return
        }
        // A stable name: `hashValue` differs on every launch, so the picture was downloaded each time.
        let cacheName = SHA256.hash(data: Data(urlString.utf8)).map { String(format: "%02x", $0) }.joined()
        let cacheFile = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0].appendingPathComponent("astra-keyboard-\(cacheName).img")
        if let data = try? Data(contentsOf: cacheFile), let image = UIImage(data: data) {
            imageCache[urlString] = image
            completion(image)
            return
        }
        URLSession.shared.dataTask(with: url, completionHandler: { data, _, _ in
            var image: UIImage?
            if let data, data.count < 8 * 1024 * 1024, let decoded = UIImage(data: data) {
                image = decoded
                try? data.write(to: cacheFile)
            }
            DispatchQueue.main.async {
                if let image {
                    imageCache[urlString] = image
                }
                completion(image)
            }
        }).resume()
    }
}

// MARK: - Languages

/// A letter layout of AstraGram's keyboard: three rows of letters (the third between shift and delete).
public struct AstraKeyboardLanguage {
    public let id: String
    public let name: String
    public let short: String
    public let rows: [String]
    public let space: String

    public static let all: [AstraKeyboardLanguage] = [
        AstraKeyboardLanguage(id: "ru", name: "Русский", short: "RU", rows: ["йцукенгшщзх", "фывапролджэ", "ячсмитьбю"], space: "пробел"),
        AstraKeyboardLanguage(id: "en", name: "English", short: "EN", rows: ["qwertyuiop", "asdfghjkl", "zxcvbnm"], space: "space"),
        AstraKeyboardLanguage(id: "uk", name: "Українська", short: "UK", rows: ["йцукенгшщзхї", "фівапролджє", "ячсмитьбю"], space: "пробіл"),
        AstraKeyboardLanguage(id: "be", name: "Беларуская", short: "BE", rows: ["йцукенгшўзх", "фывапролджэ", "ячсмітьбю"], space: "прабел"),
        AstraKeyboardLanguage(id: "kk", name: "Қазақша", short: "KK", rows: ["әіңғүұқөһ", "йцукенгшщзх", "фывапролджэ", "ячсмитьбю"], space: "бос орын"),
        AstraKeyboardLanguage(id: "hy", name: "Հայերեն", short: "HY", rows: ["էթփձջւևրչճժ", "քոեռտըիօպխծ", "ասդֆգհյկլշ", "զղցվբնմ"], space: "բացատ"),
        AstraKeyboardLanguage(id: "ka", name: "ქართული", short: "KA", rows: ["ქწერტყუიოპ", "ასდფგჰჯკლ", "ზხცვბნმ"], space: "გამოტოვება"),
        AstraKeyboardLanguage(id: "de", name: "Deutsch", short: "DE", rows: ["qwertzuiopü", "asdfghjklöä", "yxcvbnmß"], space: "Leerzeichen"),
        AstraKeyboardLanguage(id: "fr", name: "Français", short: "FR", rows: ["azertyuiop", "qsdfghjklm", "wxcvbnéèà"], space: "espace"),
        AstraKeyboardLanguage(id: "es", name: "Español", short: "ES", rows: ["qwertyuiop", "asdfghjklñ", "zxcvbnmá"], space: "espacio"),
        AstraKeyboardLanguage(id: "it", name: "Italiano", short: "IT", rows: ["qwertyuiop", "asdfghjklè", "zxcvbnmàò"], space: "spazio"),
        AstraKeyboardLanguage(id: "pt", name: "Português", short: "PT", rows: ["qwertyuiop", "asdfghjklç", "zxcvbnmãé"], space: "espaço"),
        AstraKeyboardLanguage(id: "pl", name: "Polski", short: "PL", rows: ["qwertyuiop", "asdfghjklł", "zxcvbnmąęś"], space: "spacja"),
        AstraKeyboardLanguage(id: "tr", name: "Türkçe", short: "TR", rows: ["qwertyuıopğü", "asdfghjklşi", "zxcvbnmöç"], space: "boşluk"),
        AstraKeyboardLanguage(id: "az", name: "Azərbaycan", short: "AZ", rows: ["qüertyuiopöğ", "asdfghjklıə", "zxcvbnmçş"], space: "boşluq"),
        AstraKeyboardLanguage(id: "uz", name: "Oʻzbek", short: "UZ", rows: ["qwertyuiop", "asdfghjkl", "zxcvbnmʻ"], space: "boʻsh joy"),
        AstraKeyboardLanguage(id: "el", name: "Ελληνικά", short: "EL", rows: ["ςερτυθιοπ", "ασδφγηξκλ", "ζχψωβνμ"], space: "διάστημα"),
        AstraKeyboardLanguage(id: "he", name: "עברית", short: "HE", rows: ["קראטוןםפ", "שדגכעיחלךף", "זסבהנמצתץ"], space: "רווח"),
        AstraKeyboardLanguage(id: "ar", name: "العربية", short: "AR", rows: ["ضصثقفغعهخحج", "شسيبلاتنمكط", "ئءؤرىةوزظد"], space: "مسافة")
    ]

    public static func language(id: String) -> AstraKeyboardLanguage {
        return all.first(where: { $0.id == id }) ?? all[0]
    }
}

// MARK: - Keyboard

private enum AstraKeyKind: Equatable {
    case character(String)
    case shift
    case delete
    case space
    case returnKey
    case numbers
    case symbols
    case letters
    case language
    case systemKeyboard
    case emoji
}

private enum AstraKeyboardPage: Equatable {
    case letters
    case numbers
    case symbols
}

/// The iOS keyboard's measurements, which AstraGram's keyboard copies so it sits and feels like the original:
/// the predictive bar, key height and spacing, and (on phones with a home indicator) the strip under the keys with the
/// globe, as iOS has it.
private struct AstraKeyboardMetrics {
    var barHeight: CGFloat
    var top: CGFloat
    var keyHeight: CGFloat
    var rowGap: CGFloat
    var keyGap: CGFloat
    var side: CGFloat
    var bottom: CGFloat
    var strip: CGFloat

    static func make(width: CGFloat, landscape: Bool, suggestions: Bool, hasStrip: Bool) -> AstraKeyboardMetrics {
        if UIDevice.current.userInterfaceIdiom == .pad {
            // iPad: taller keys, as on its own keyboard (the phone's landscape keys would be 32 pt high there).
            return AstraKeyboardMetrics(barHeight: suggestions ? 44.0 : 0.0, top: 8.0, keyHeight: landscape ? 68.0 : 54.0, rowGap: 10.0, keyGap: 6.0, side: 3.0, bottom: hasStrip ? 0.0 : 6.0, strip: hasStrip ? 45.0 : 0.0)
        }
        if landscape {
            return AstraKeyboardMetrics(barHeight: suggestions ? 38.0 : 0.0, top: 6.0, keyHeight: 32.0, rowGap: 7.0, keyGap: 6.0, side: 3.0, bottom: 4.0, strip: 0.0)
        }
        // iOS 26: 42.3 pt keys and 11.7 pt between rows on a 402 pt phone, larger on the Max phones.
        let keyHeight: CGFloat = width >= 428.0 ? 45.0 : (width >= 390.0 ? 42.33 : 40.0)
        let rowGap: CGFloat = width >= 428.0 ? 11.0 : 11.67
        // Measured against the iOS 26 keyboard on the same phone: 7 pt from the bar to the keys, and below the keys
        // a 45 pt strip whose globe sits 37 pt under the last row (partly in the home indicator area, as on iOS).
        return AstraKeyboardMetrics(barHeight: suggestions ? 44.0 : 0.0, top: 7.0, keyHeight: keyHeight, rowGap: rowGap, keyGap: 6.0, side: 3.0, bottom: hasStrip ? 0.0 : 4.0, strip: hasStrip ? 45.0 : 0.0)
    }

    func height(rows: Int, safeBottom: CGFloat) -> CGFloat {
        let rowCount = CGFloat(max(1, rows))
        return self.barHeight + self.top + rowCount * self.keyHeight + (rowCount - 1.0) * self.rowGap + self.bottom + self.strip + safeBottom
    }
}

/// AstraGram's own keyboard for the chat input field, drawn in the chosen theme. It types into whatever text view
/// is first responder, as a system keyboard would, and is laid out like the iOS keyboard.
public final class AstraKeyboardView: UIInputView, UIInputViewAudioFeedback {
    public var enableInputClicksWhenVisible: Bool {
        return true
    }

    /// Asked to hand over to the iOS keyboard (holding the globe; the iOS one has dictation and other languages).
    public var switchToSystemKeyboard: (() -> Void)?
    /// Asked to open the app's emoji and sticker panel (the emoji key, where iOS has its own emoji key).
    public var openEmoji: (() -> Void)?

    private var theme: AstraKeyboardTheme
    private let isPreview: Bool
    private var page: AstraKeyboardPage = .letters
    private var languageIndex = 0
    private var languages: [AstraKeyboardLanguage] {
        let ids = AstraGramSettings.current.keyboardLanguages
        let list = ids.map { AstraKeyboardLanguage.language(id: $0) }
        return list.isEmpty ? [AstraKeyboardLanguage.all[0]] : list
    }
    private var language: AstraKeyboardLanguage {
        let languages = self.languages
        return languages[min(self.languageIndex, languages.count - 1)]
    }
    private var shifted = false
    private var capsLocked = false
    private var lastShiftTap: CFTimeInterval = 0.0

    private let backgroundGradient = CAGradientLayer()
    private let backgroundImageView = UIImageView()
    private var keyViews: [(AstraKeyKind, UIButton)] = []
    /// Keys in the strip under the rows (the globe), laid out apart from the rows.
    private var stripKeyViews: [(AstraKeyKind, UIButton)] = []
    private let popup = UILabel()
    /// The letters behind a held key, side by side (е → ё), and the finger choosing among them.
    private let choicesView = UIView()
    private var choiceLabels: [UILabel] = []
    private var letterHoldTimer: Timer?
    /// The text before the caret as this keyboard last saw it, and whether a check for a change is already queued.
    private var lastContext: String?
    private var contextRefreshQueued = false
    private var deleteTimer: Timer?

    /// Whether the keyboard has the iOS strip under the keys (phones with a home indicator, portrait).
    private var hasStrip = false
    private var isLandscape = false
    private var targetHeight: CGFloat = 262.0
    private var resizeAttempts = 0

    /// Predictive text ("T9"): a strip of word suggestions above the keys. `currentWord` is the run of letters typed so
    /// far on this keyboard (reset at a space, newline or non-letter); suggestions come from `UITextChecker`.
    private let suggestionsBar = UIView()
    private var suggestionButtons: [UIButton] = []
    private var suggestionDividers: [UIView] = []
    private let textChecker = UITextChecker()
    private var currentWord = ""
    /// The text each suggestion button inserts (its title may carry quotes).
    private var suggestionValues: [String] = []
    /// A suggestion was just accepted with a trailing space: punctuation typed next goes before that space, as on iOS.
    private var suggestionSpacePending = false
    /// When the last space was typed, for the iOS double-space full stop.
    private var lastSpaceTime: CFTimeInterval = 0.0
    private var showSuggestions = false

    public init(theme: AstraKeyboardTheme, isPreview: Bool = false) {
        self.theme = theme
        self.isPreview = isPreview
        if let saved = UserDefaults.standard.string(forKey: "astragram.keyboard.language") {
            let ids = AstraGramSettings.current.keyboardLanguages
            self.languageIndex = ids.firstIndex(of: saved) ?? 0
        }
        let window = AstraKeyboardView.keyWindowInfo()
        self.showSuggestions = !isPreview && AstraGramSettings.current.keyboardSuggestions
        self.isLandscape = window.size.width > window.size.height
        self.hasStrip = !isPreview && !self.isLandscape && window.safeBottom > 0.0
        super.init(frame: CGRect(x: 0.0, y: 0.0, width: window.size.width, height: 262.0), inputViewStyle: .keyboard)
        if !isPreview {
            self.targetHeight = self.desiredHeight(width: window.size.width, safeBottom: window.safeBottom)
            self.frame.size.height = self.targetHeight
        }
        self.allowsSelfSizing = true
        self.autoresizingMask = [.flexibleWidth]
        self.isMultipleTouchEnabled = true
        self.isExclusiveTouch = false
        self.layer.addSublayer(self.backgroundGradient)
        self.backgroundImageView.contentMode = .scaleAspectFill
        self.backgroundImageView.clipsToBounds = true
        self.addSubview(self.backgroundImageView)
        self.popup.textAlignment = .center
        self.popup.clipsToBounds = true
        self.popup.isHidden = true
        self.buildSuggestionsBar()
        self.addSubview(self.popup)
        self.choicesView.isHidden = true
        self.choicesView.isUserInteractionEnabled = false
        self.choicesView.layer.cornerRadius = 12.0
        self.choicesView.layer.cornerCurve = .continuous
        self.addSubview(self.choicesView)
        self.applyTheme()
        self.rebuildKeys()
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    private static func keyWindowInfo() -> (size: CGSize, safeBottom: CGFloat) {
        var fallback: (size: CGSize, safeBottom: CGFloat)?
        for scene in UIApplication.shared.connectedScenes {
            guard let scene = scene as? UIWindowScene else {
                continue
            }
            for window in scene.windows {
                if window.isKeyWindow {
                    return (window.bounds.size, window.safeAreaInsets.bottom)
                }
                if fallback == nil {
                    fallback = (window.bounds.size, window.safeAreaInsets.bottom)
                }
            }
        }
        if let fallback {
            return fallback
        }
        return (CGSize(width: 390.0, height: 844.0), 34.0)
    }

    private var letterRowCount: Int {
        return self.language.rows.count + 1
    }

    private func metrics(width: CGFloat) -> AstraKeyboardMetrics {
        return AstraKeyboardMetrics.make(width: width, landscape: self.isLandscape, suggestions: self.showSuggestions, hasStrip: self.hasStrip)
    }

    private func desiredHeight(width: CGFloat, safeBottom: CGFloat) -> CGFloat {
        return ceil(self.metrics(width: width).height(rows: max(4, self.letterRowCount), safeBottom: safeBottom))
    }

    private func buildSuggestionsBar() {
        self.suggestionsBar.isHidden = !self.showSuggestions
        self.addSubview(self.suggestionsBar)
        for i in 0 ..< 3 {
            let button = UIButton(type: .system)
            button.titleLabel?.font = UIFont.systemFont(ofSize: 17.0, weight: .regular)
            button.titleLabel?.adjustsFontSizeToFitWidth = true
            button.titleLabel?.minimumScaleFactor = 0.7
            button.titleLabel?.lineBreakMode = .byTruncatingTail
            button.addTarget(self, action: #selector(self.suggestionPressed(_:)), for: .touchUpInside)
            self.suggestionsBar.addSubview(button)
            self.suggestionButtons.append(button)
            if i > 0 {
                let divider = UIView()
                divider.isUserInteractionEnabled = false
                self.suggestionsBar.addSubview(divider)
                self.suggestionDividers.append(divider)
            }
        }
        self.updateSuggestions()
    }

    override public var intrinsicContentSize: CGSize {
        return CGSize(width: UIView.noIntrinsicMetric, height: self.isPreview ? UIView.noIntrinsicMetric : self.targetHeight)
    }

    public func update(theme: AstraKeyboardTheme) {
        let newShowSuggestions = !self.isPreview && AstraGramSettings.current.keyboardSuggestions
        if newShowSuggestions != self.showSuggestions {
            self.showSuggestions = newShowSuggestions
            self.suggestionsBar.isHidden = !newShowSuggestions
            self.updateSuggestions()
            self.resizeAttempts = 0
            self.updateTargetHeight()
        }
        self.queueContextRefresh()
        guard theme != self.theme else {
            return
        }
        self.theme = theme
        self.applyTheme()
        self.rebuildKeys()
    }

    /// The field can change without this keyboard: a sent message, a moved caret, a reply or an edit. The capital
    /// letter and the word strip follow it then. A Shift the person pressed stays, because the text is the same.
    private func queueContextRefresh() {
        guard !self.isPreview, !self.contextRefreshQueued else {
            return
        }
        self.contextRefreshQueued = true
        DispatchQueue.main.async { [weak self] in
            guard let self else {
                return
            }
            self.contextRefreshQueued = false
            guard self.window != nil, let before = self.textBeforeCaret(), before != self.lastContext else {
                return
            }
            self.lastContext = before
            self.suggestionSpacePending = false
            self.updateAutoShift()
            self.updateSuggestions()
        }
    }

    /// Recomputes the height for the current width, orientation and settings and asks the host for it.
    private func updateTargetHeight() {
        guard !self.isPreview else {
            return
        }
        let window = AstraKeyboardView.keyWindowInfo()
        let safeBottom = self.window != nil ? self.safeAreaInsets.bottom : window.safeBottom
        let height = self.desiredHeight(width: self.bounds.width > 1.0 ? self.bounds.width : window.size.width, safeBottom: safeBottom)
        if abs(height - self.targetHeight) > 0.5 || abs(height - self.bounds.height) > 0.5 {
            self.targetHeight = height
            self.frame.size.height = height
            self.invalidateIntrinsicContentSize()
            self.setNeedsLayout()
        }
    }

    private func applyTheme() {
        let colors = self.theme.background.compactMap { UIColor(astraHex: $0)?.cgColor }
        self.backgroundGradient.colors = colors.count == 1 ? [colors[0], colors[0]] : colors
        self.backgroundImageView.image = nil
        if let imageURL = self.theme.backgroundImage {
            let themeId = self.theme.id
            AstraKeyboardThemes.backgroundImage(imageURL, completion: { [weak self] image in
                guard let self, self.theme.id == themeId else {
                    return
                }
                self.backgroundImageView.image = image
            })
        }
        // The iOS key callout: the key's own colour, a big letter.
        self.popup.font = self.theme.resolvedFont(34.0, .regular)
        self.popup.textColor = UIColor(astraHex: self.theme.keyText) ?? .white
        self.popup.backgroundColor = (UIColor(astraHex: self.theme.key) ?? .gray).withAlphaComponent(1.0)
        self.choicesView.backgroundColor = self.popup.backgroundColor
        self.popup.layer.cornerRadius = 12.0
        self.popup.layer.cornerCurve = .continuous

        let suggestionColor = UIColor(astraHex: self.theme.keyText) ?? .white
        for button in self.suggestionButtons {
            button.setTitleColor(suggestionColor, for: .normal)
            button.titleLabel?.font = self.theme.resolvedFont(17.0, .regular)
        }
        for divider in self.suggestionDividers {
            divider.backgroundColor = suggestionColor.withAlphaComponent(0.25)
        }
    }

    // MARK: Rows

    private func rows() -> [[AstraKeyKind]] {
        func chars(_ string: String) -> [AstraKeyKind] {
            return string.map { .character(String($0)) }
        }
        let globe: AstraKeyKind = self.languages.count > 1 ? .language : .systemKeyboard
        // With the strip, the globe sits under the keys and the emoji key takes its place, as on iOS.
        let second: AstraKeyKind = self.hasStrip ? .emoji : globe
        switch self.page {
        case .letters:
            var rows = self.language.rows.map(chars)
            let last = rows.removeLast()
            rows.append([.shift] + last + [.delete])
            rows.append([.numbers, second, .space, .returnKey])
            return rows
        case .numbers:
            return [chars("1234567890"), chars("-/:;()₽&@\""), [.symbols] + chars(".,?!'") + [.delete], [.letters, second, .space, .returnKey]]
        case .symbols:
            return [chars("[]{}#%^*+="), chars("_\\|~<>$€£•"), [.numbers] + chars(".,?!'") + [.delete], [.letters, second, .space, .returnKey]]
        }
    }

    private func stripKeys() -> [AstraKeyKind] {
        guard self.hasStrip else {
            return []
        }
        return [self.languages.count > 1 ? .language : .systemKeyboard]
    }

    /// The letter as the keyboard types it now: with Shift or Caps Lock on, the language's capital.
    private func shiftedText(_ text: String) -> String {
        return (self.shifted || self.capsLocked) ? AstraKeyboardAlternates.shifted(text, language: self.language.id) : text
    }

    private func title(for kind: AstraKeyKind) -> (String?, String?) {
        switch kind {
        case let .character(c):
            return (self.shiftedText(c), nil)
        case .shift: return (nil, self.capsLocked ? "capslock.fill" : (self.shifted ? "shift.fill" : "shift"))
        case .delete: return (nil, "delete.left")
        case .space: return (self.language.space, nil)
        case .returnKey: return (nil, "return")
        case .numbers: return ("123", nil)
        case .symbols: return ("#+=", nil)
        case .letters: return (self.language.rows[0].prefix(3).map { AstraKeyboardAlternates.hasCapitals(language: self.language.id) ? AstraKeyboardAlternates.shifted(String($0), language: self.language.id) : String($0) }.joined(), nil)
        case .language:
            if self.hasStrip {
                return (nil, "globe")
            }
            return (self.language.short, nil)
        case .systemKeyboard: return (nil, "globe")
        case .emoji: return (nil, "face.smiling")
        }
    }

    /// What VoiceOver says for a key.
    private func voiceOverLabel(for kind: AstraKeyKind) -> String {
        let ru = AstraInterfaceLanguage.isRussian
        switch kind {
        case let .character(c): return self.shiftedText(c)
        case .shift: return self.capsLocked ? "Caps Lock" : "Shift"
        case .delete: return ru ? "Удалить" : "Delete"
        case .space: return ru ? "Пробел" : "Space"
        case .returnKey: return ru ? "Ввод" : "Return"
        case .numbers: return ru ? "Цифры" : "Numbers"
        case .symbols: return ru ? "Символы" : "Symbols"
        case .letters: return ru ? "Буквы" : "Letters"
        case .language: return ru ? "Следующий язык" : "Next Language"
        case .systemKeyboard: return ru ? "Клавиатура iOS" : "iOS Keyboard"
        case .emoji: return ru ? "Эмодзи" : "Emoji"
        }
    }

    private func updateAccessibility(of button: UIButton, kind: AstraKeyKind) {
        button.accessibilityLabel = self.voiceOverLabel(for: kind)
        var traits: UIAccessibilityTraits = .keyboardKey
        if case .shift = kind, self.shifted || self.capsLocked {
            traits.insert(.selected)
        }
        button.accessibilityTraits = traits
    }

    private func rebuildKeys() {
        for (_, button) in self.keyViews + self.stripKeyViews {
            button.removeFromSuperview()
        }
        self.keyViews = []
        self.stripKeyViews = []
        let keyColor = UIColor(astraHex: self.theme.key) ?? .darkGray
        let keyText = UIColor(astraHex: self.theme.keyText) ?? .white
        let special = UIColor(astraHex: self.theme.special) ?? keyColor
        let specialText = UIColor(astraHex: self.theme.specialText) ?? keyText
        let accent = UIColor(astraHex: self.theme.accent) ?? .systemBlue
        let accentText = UIColor(astraHex: self.theme.accentText) ?? .white
        let border = UIColor(astraHex: self.theme.keyBorder)
        let glow = UIColor(astraHex: self.theme.glow)
        let font = self.theme.resolvedFont

        func makeButton(_ kind: AstraKeyKind, inStrip: Bool) -> UIButton {
            let button = UIButton(type: .custom)
            let (text, symbol) = self.title(for: kind)
            var background = keyColor
            var foreground = keyText
            switch kind {
            case .character, .space:
                break
            case .returnKey:
                background = accent
                foreground = accentText
            default:
                background = special
                foreground = specialText
            }
            if case .shift = kind, self.shifted || self.capsLocked {
                background = keyColor
                foreground = keyText
            }
            if inStrip {
                // The strip's keys are bare icons, as on iOS.
                button.backgroundColor = .clear
            } else {
                button.backgroundColor = background
                // The shape is the iOS keyboard's; a theme changes the colours, font and glow.
                button.layer.cornerRadius = 8.5
                button.layer.cornerCurve = .continuous
                if let border {
                    button.layer.borderWidth = 1.0
                    button.layer.borderColor = border.cgColor
                }
                if self.theme.shadow == true {
                    button.layer.shadowColor = UIColor.black.cgColor
                    button.layer.shadowOpacity = 0.3
                    button.layer.shadowRadius = 0.0
                    button.layer.shadowOffset = CGSize(width: 0.0, height: 1.0)
                }
            }
            if let text {
                button.setTitle(text, for: .normal)
                button.setTitleColor(foreground, for: .normal)
                if case .character = kind {
                    button.titleLabel?.font = font(self.isLandscape ? 22.0 : 25.0, .regular)
                } else {
                    button.titleLabel?.font = font(16.0, .regular)
                }
                if let glow {
                    button.titleLabel?.layer.shadowColor = glow.cgColor
                    button.titleLabel?.layer.shadowRadius = 5.0
                    button.titleLabel?.layer.shadowOpacity = 0.9
                    button.titleLabel?.layer.shadowOffset = .zero
                }
            } else if let symbol {
                let pointSize: CGFloat = inStrip ? 23.0 : 18.0
                button.setImage(UIImage(systemName: symbol, withConfiguration: UIImage.SymbolConfiguration(pointSize: pointSize, weight: inStrip ? .regular : .medium)), for: .normal)
                button.tintColor = inStrip ? keyText.withAlphaComponent(0.85) : foreground
            }
            // Keys only draw: the keyboard tracks the fingers itself, as iOS does, so a tap anywhere goes to the
            // nearest key and a key rebuilt under a finger (shift, page) never leaves a touch without its end.
            button.isUserInteractionEnabled = false
            self.updateAccessibility(of: button, kind: kind)
            self.addSubview(button)
            return button
        }

        for row in self.rows() {
            for kind in row {
                self.keyViews.append((kind, makeButton(kind, inStrip: false)))
            }
        }
        for kind in self.stripKeys() {
            self.stripKeyViews.append((kind, makeButton(kind, inStrip: true)))
        }
        self.bringSubviewToFront(self.popup)
        self.bringSubviewToFront(self.choicesView)
        self.setNeedsLayout()
    }

    override public func layoutSubviews() {
        super.layoutSubviews()
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        self.backgroundGradient.frame = self.bounds
        if !self.isPreview {
            // The iOS 26 keyboard has rounded top corners.
            self.layer.cornerRadius = 26.0
            self.layer.cornerCurve = .continuous
            self.layer.maskedCorners = [.layerMinXMinYCorner, .layerMaxXMinYCorner]
            self.clipsToBounds = true
        }
        CATransaction.commit()
        self.backgroundImageView.frame = self.bounds

        let width = self.bounds.width
        if !self.isPreview, let window = self.window {
            // Follow rotation: landscape has no strip and smaller keys, as on iOS.
            let landscape = window.bounds.width > window.bounds.height
            let hasStrip = !landscape && self.safeAreaInsets.bottom > 0.0
            if landscape != self.isLandscape || hasStrip != self.hasStrip {
                self.isLandscape = landscape
                self.hasStrip = hasStrip
                self.resizeAttempts = 0
                DispatchQueue.main.async { [weak self] in
                    self?.rebuildKeys()
                    self?.updateTargetHeight()
                }
            } else if self.resizeAttempts < 3 {
                let height = self.desiredHeight(width: width, safeBottom: self.safeAreaInsets.bottom)
                if abs(height - self.bounds.height) > 0.5 {
                    self.resizeAttempts += 1
                    DispatchQueue.main.async { [weak self] in
                        self?.updateTargetHeight()
                    }
                }
            }
        }

        let metrics = self.metrics(width: width)
        let barHeight = metrics.barHeight
        self.suggestionsBar.frame = CGRect(x: 0.0, y: 0.0, width: width, height: barHeight)
        if self.showSuggestions {
            let count = CGFloat(self.suggestionButtons.count)
            let buttonWidth = width / count
            for (i, button) in self.suggestionButtons.enumerated() {
                button.frame = CGRect(x: CGFloat(i) * buttonWidth + 4.0, y: 0.0, width: buttonWidth - 8.0, height: barHeight)
            }
            for (i, divider) in self.suggestionDividers.enumerated() {
                divider.frame = CGRect(x: floor(CGFloat(i + 1) * buttonWidth), y: floor(barHeight * 0.27), width: 1.0 / max(1.0, self.traitCollection.displayScale), height: ceil(barHeight * 0.46))
            }
        }

        let rows = self.rows()
        let rowCount = CGFloat(rows.count)
        let top = barHeight + metrics.top
        let safeBottom = self.isPreview ? 0.0 : self.safeAreaInsets.bottom
        let rowsBottomLimit = self.bounds.height - safeBottom - metrics.strip - metrics.bottom
        let fit = (rowsBottomLimit - top - metrics.rowGap * (rowCount - 1.0)) / rowCount
        let keyHeight = max(24.0, min(metrics.keyHeight, fit))
        // The iOS 26 keyboard's geometry, measured on the phone (402 pt wide): 8.3 pt side margins, letter keys 30 pt
        // wide with 9.3 pt between them; shift and delete 41.3 pt, 17.7 pt from the letters; 123 and emoji 40 pt,
        // return 89.3 pt, the space bar takes the rest. A row with more than ten letters keeps the margins and makes
        // its keys and gaps narrower in the same proportion, as iOS does for Russian.
        let scale = width / 402.0
        let side = 8.33 * scale
        let refGap = 9.33 * scale
        let refPitch = (width - side * 2.0 + refGap) / 10.0
        let gap = refGap
        guard self.keyViews.count == rows.reduce(0, { $0 + $1.count }) else {
            return
        }
        func isLetter(_ kind: AstraKeyKind) -> Bool {
            if case .character = kind {
                return true
            }
            return false
        }
        // One letter width for the page: the longest row of letters decides it (Russian 11, Kazakh 12), as on iOS.
        let maxPlainLetters = rows.dropLast().filter { $0.allSatisfy(isLetter) }.map { $0.count }.max() ?? 10
        let pagePitch = min(refPitch, (width - side * 2.0 + refGap) / CGFloat(max(10, maxPlainLetters)))
        var index = 0
        var rowsBottom = top
        for (rowIndex, row) in rows.enumerated() {
            let y = top + CGFloat(rowIndex) * (keyHeight + metrics.rowGap)
            rowsBottom = y + keyHeight
            let letters = row.filter(isLetter).count
            var frames: [CGRect] = []
            if rowIndex == rows.count - 1 {
                // 123 · emoji · space · return
                var widths: [CGFloat] = row.map { kind in
                    switch kind {
                    case .returnKey: return 89.3 * scale
                    case .space: return 0.0
                    default: return 40.0 * scale
                    }
                }
                let fixed = widths.reduce(0.0, +) + gap * CGFloat(row.count - 1)
                if let spaceIndex = row.firstIndex(of: .space) {
                    widths[spaceIndex] = max(refPitch * 3.0, width - side * 2.0 - fixed)
                }
                var x = side
                for w in widths {
                    frames.append(CGRect(x: x, y: y, width: w, height: keyHeight))
                    x += w + gap
                }
            } else {
                var pitch = pagePitch
                if letters != row.count && letters > 0 {
                    // Shift and delete keep at least their own width and 6 pt from the letters.
                    let room = width - side * 2.0 - 2.0 * (41.3 * scale * 0.8 + 6.0)
                    pitch = min(pitch, (room + pitch * (9.33 / 39.33)) / CGFloat(letters))
                }
                let keyWidth = pitch * (30.0 / 39.33)
                let letterGap = pitch - keyWidth
                let edgeKeys = row.count - letters
                if edgeKeys > 0 {
                    // shift · letters · delete: the side keys at the margins, the letters centred between them.
                    let edgeWidth = 41.3 * scale
                    let lettersWidth = keyWidth * CGFloat(letters) + letterGap * CGFloat(max(0, letters - 1))
                    var x = floor((width - lettersWidth) / 2.0)
                    for kind in row {
                        if isLetter(kind) {
                            frames.append(CGRect(x: x, y: y, width: keyWidth, height: keyHeight))
                            x += keyWidth + letterGap
                        } else if frames.isEmpty {
                            frames.append(CGRect(x: side, y: y, width: min(edgeWidth, floor((width - lettersWidth) / 2.0) - side - 6.0), height: keyHeight))
                        } else {
                            let w = min(edgeWidth, floor((width - lettersWidth) / 2.0) - side - 6.0)
                            frames.append(CGRect(x: width - side - w, y: y, width: w, height: keyHeight))
                        }
                    }
                } else {
                    // A row of letters only, centred (the second row of the English layout sits half a key in).
                    let total = keyWidth * CGFloat(letters) + letterGap * CGFloat(letters - 1)
                    var x = (width - total) / 2.0
                    for _ in row {
                        frames.append(CGRect(x: x, y: y, width: keyWidth, height: keyHeight))
                        x += keyWidth + letterGap
                    }
                }
            }
            for frame in frames {
                self.keyViews[index].1.frame = frame
                index += 1
            }
        }
        // The strip under the keys: the globe at the left, as on iOS.
        if !self.stripKeyViews.isEmpty {
            let stripTop = rowsBottom + metrics.bottom
            let stripHeight = max(metrics.strip, 40.0)
            for (i, item) in self.stripKeyViews.enumerated() {
                let size = CGSize(width: 52.0, height: min(44.0, stripHeight))
                let x = i == 0 ? side + 8.0 : width - side - 8.0 - size.width
                // Centred 37 pt under the last row, where iOS puts its globe.
                let centerY = metrics.strip > 0.0 ? rowsBottom + 37.0 : stripTop + stripHeight / 2.0
                item.1.frame = CGRect(x: x, y: floor(centerY - size.height / 2.0), width: size.width, height: size.height)
            }
        }
    }

    // MARK: Typing

    private func insert(_ text: String) {
        UIApplication.shared.sendAction(NSSelectorFromString("insertText:"), to: nil, from: text as NSString, for: nil)
    }

    /// The text field being typed into (the first responder), found the way UIKit routes actions.
    fileprivate static weak var capturedResponder: UIResponder?

    private func textBeforeCaret() -> String? {
        AstraKeyboardView.capturedResponder = nil
        UIApplication.shared.sendAction(#selector(UIResponder.astraKeyboardCaptureResponder), to: nil, from: nil, for: nil)
        guard let input = AstraKeyboardView.capturedResponder as? UITextInput, let selection = input.selectedTextRange, let range = input.textRange(from: input.beginningOfDocument, to: selection.start) else {
            return nil
        }
        return input.text(in: range)
    }

    /// Whether some text is selected in the field (delete then removes the selection, not a letter).
    private func hasSelection() -> Bool {
        guard self.textBeforeCaret() != nil, let input = AstraKeyboardView.capturedResponder as? UITextInput else {
            return false
        }
        return input.selectedTextRange.map { !$0.isEmpty } ?? false
    }

    /// Capital letter at the start of the message and of a sentence, as the iOS keyboard does.
    private func updateAutoShift() {
        guard !self.isPreview, self.page == .letters, !self.capsLocked, AstraKeyboardAlternates.hasCapitals(language: self.language.id), let before = self.textBeforeCaret() else {
            return
        }
        let trimmed = before.replacingOccurrences(of: " ", with: "")
        let shouldShift = trimmed.isEmpty || before.hasSuffix("\n") || (before.hasSuffix(" ") && [".", "!", "?", "…"].contains(where: { trimmed.hasSuffix($0) }))
        if shouldShift != self.shifted {
            self.shifted = shouldShift
            self.refreshKeyLabels()
            self.updateSuggestions()
        }
    }

    override public func didMoveToWindow() {
        super.didMoveToWindow()
        if self.window != nil {
            DispatchQueue.main.async { [weak self] in
                self?.updateAutoShift()
                self?.lastContext = self?.textBeforeCaret()
            }
        }
    }

    private func deleteBackward() {
        UIApplication.shared.sendAction(NSSelectorFromString("deleteBackward"), to: nil, from: nil, for: nil)
        if !self.currentWord.isEmpty {
            self.currentWord.removeLast()
        }
        self.suggestionSpacePending = false
        self.lastSpaceTime = 0.0
        self.lastContext = self.textBeforeCaret()
        self.updateSuggestions()
        self.updateAutoShift()
    }

    /// Tracks the word being typed for the T9 strip: letters extend it, anything else ends it.
    private func noteTyped(_ text: String) {
        guard self.showSuggestions else {
            return
        }
        if text.count == 1, let scalar = text.unicodeScalars.first, CharacterSet.letters.contains(scalar) {
            self.currentWord.append(text)
        } else {
            self.currentWord = ""
        }
        self.updateSuggestions()
    }

    private func clearWord() {
        guard self.showSuggestions else {
            return
        }
        self.currentWord = ""
        self.updateSuggestions()
    }

    private func checkerLanguage() -> String {
        let id = self.language.id
        let available = UITextChecker.availableLanguages
        if let exact = available.first(where: { $0.lowercased().hasPrefix(id.lowercased() + "_") || $0.lowercased() == id.lowercased() }) {
            return exact
        }
        return available.contains("en_US") ? "en_US" : (available.first ?? "en_US")
    }

    /// What the bar offers at the start of a message or sentence, like the iOS keyboard does: common first words.
    private func starterWords() -> [String] {
        switch self.language.id {
        case "ru": return ["Я", "Привет", "Да"]
        case "uk": return ["Я", "Привіт", "Так"]
        case "be": return ["Я", "Прывітанне", "Так"]
        case "en": return ["I", "Hi", "The"]
        case "de": return ["Ich", "Hallo", "Das"]
        case "fr": return ["Je", "Salut", "Le"]
        case "es": return ["Hola", "Yo", "El"]
        case "it": return ["Ciao", "Io", "Il"]
        case "pt": return ["Olá", "Eu", "O"]
        case "pl": return ["Cześć", "Ja", "To"]
        case "tr": return ["Merhaba", "Ben", "Bu"]
        default: return []
        }
    }

    /// What the bar offers between words in the middle of a sentence: the most frequent short words.
    private func middleWords() -> [String] {
        switch self.language.id {
        case "ru": return ["и", "в", "не"]
        case "uk": return ["і", "в", "не"]
        case "be": return ["і", "ў", "не"]
        case "en": return ["the", "and", "to"]
        case "de": return ["und", "ich", "die"]
        case "fr": return ["et", "de", "la"]
        case "es": return ["que", "de", "y"]
        case "it": return ["e", "di", "che"]
        case "pt": return ["que", "de", "e"]
        case "pl": return ["i", "w", "nie"]
        case "tr": return ["ve", "bir", "bu"]
        default: return []
        }
    }

    /// The word being typed, read from the text field itself (so moving the cursor or deleting into an earlier word
    /// keeps the strip right); falls back to what this keyboard tracked when the field can't be read.
    private func wordBeforeCaret() -> (word: String, sentenceStart: Bool) {
        guard let before = self.textBeforeCaret() else {
            return (self.currentWord, self.currentWord.isEmpty && self.shifted)
        }
        var word = ""
        for ch in before.reversed() {
            if ch.isLetter || ((ch == "'" || ch == "’" || ch == "-") && !word.isEmpty) {
                word.insert(ch, at: word.startIndex)
            } else {
                break
            }
        }
        while let first = word.first, !first.isLetter {
            word.removeFirst()
        }
        let head = String(before.dropLast(word.count))
        let trimmed = head.trimmingCharacters(in: .whitespaces)
        let sentenceStart = trimmed.isEmpty || head.hasSuffix("\n") || [".", "!", "?", "…"].contains(where: { trimmed.hasSuffix($0) })
        return (word, sentenceStart)
    }

    private func updateSuggestions() {
        guard self.showSuggestions else {
            return
        }
        let (word, sentenceStart) = self.wordBeforeCaret()
        self.currentWord = word
        // Each slot: (title shown, text inserted).
        var slots: [(String, String)] = []
        let shift = self.shifted || self.capsLocked
        if word.isEmpty {
            let base = sentenceStart ? self.starterWords() : self.middleWords()
            slots = base.map { w in
                let shown = (shift || sentenceStart) ? AstraKeyboardAlternates.capitalized(w, language: self.language.id) : w
                return (shown, shown)
            }
        } else {
            let language = self.checkerLanguage()
            let range = NSRange(location: 0, length: (word as NSString).length)
            let misspelled = self.textChecker.rangeOfMisspelledWord(in: word, range: range, startingAt: 0, wrap: false, language: language).location != NSNotFound
            let typedLower = word.first.map { $0.isLowercase } ?? true
            // iOS has completion data only for some languages (often just English); the rest use AstraGram's own
            // frequency lists, most common words first.
            var completions: [String] = []
            for completion in self.textChecker.completions(forPartialWordRange: range, in: word, language: language) ?? [] {
                if typedLower, let first = completion.first, first.isUppercase {
                    continue
                }
                completions.append(completion)
            }
            let list = AstraKeyboardWords.words(for: self.language.id)
            if completions.isEmpty {
                completions = AstraKeyboardWords.completions(of: word, in: list, limit: 4)
            }
            var candidates: [String] = []
            if misspelled {
                if !list.isEmpty {
                    candidates += AstraKeyboardWords.corrections(of: word, in: list, limit: 3)
                } else {
                    candidates += self.textChecker.guesses(forWordRange: range, in: word, language: language) ?? []
                }
            }
            candidates += completions
            let startsUpper = word.first.map { $0.isUppercase } ?? false
            var seen = Set<String>([word.lowercased()])
            var picks: [String] = []
            for c in candidates where picks.count < 2 {
                var value = c
                if startsUpper {
                    value = AstraKeyboardAlternates.capitalized(value, language: self.language.id)
                }
                if seen.insert(value.lowercased()).inserted {
                    picks.append(value)
                }
            }
            // Like iOS: the typed word on the left (in quotes when it looks misspelled), then the best options.
            slots.append((misspelled ? "«\(word)»" : word, word))
            slots += picks.map { ($0, $0) }
        }
        self.suggestionValues = slots.map { $0.1 }
        for (i, button) in self.suggestionButtons.enumerated() {
            if i < slots.count {
                button.setTitle(slots[i].0, for: .normal)
                button.isHidden = false
            } else {
                button.setTitle(nil, for: .normal)
                button.isHidden = true
            }
        }
    }

    @objc private func suggestionPressed(_ button: UIButton) {
        guard let index = self.suggestionButtons.firstIndex(where: { $0 === button }), index < self.suggestionValues.count else {
            return
        }
        let suggestion = self.suggestionValues[index]
        guard !suggestion.isEmpty else {
            return
        }
        self.keyHaptic.impactOccurred(intensity: 0.65)
        UIDevice.current.playInputClick()
        // Replace the word typed so far with the chosen one, then a space.
        let typed = self.wordBeforeCaret().word
        // Selected text goes with the first press of delete, before the word itself.
        for _ in 0 ..< typed.count + (self.hasSelection() ? 1 : 0) {
            UIApplication.shared.sendAction(NSSelectorFromString("deleteBackward"), to: nil, from: nil, for: nil)
        }
        self.insert(suggestion + " ")
        self.lastContext = self.textBeforeCaret()
        self.currentWord = ""
        self.suggestionSpacePending = true
        if self.shifted && !self.capsLocked {
            self.shifted = false
            self.refreshKeyLabels()
        }
        self.updateSuggestions()
    }

    // MARK: Touches

    /// A finger on the keyboard and the key it is on. Keys are found by position, never by view, so rebuilding the
    /// keys under a finger (shift turning on, a page change) cannot strand it.
    private final class KeyTouch {
        var kind: AstraKeyKind
        var frame: CGRect
        var committed = false
        /// What the held key offers, once its choices are open, and the one the finger is on.
        var choices: [String] = []
        var choice = 0
        var holdPoint: CGPoint = .zero
        init(kind: AstraKeyKind, frame: CGRect) {
            self.kind = kind
            self.frame = frame
        }
    }

    private var keyTouches: [ObjectIdentifier: KeyTouch] = [:]
    private var deleteRepeats = 0
    private var globeHoldTimer: Timer?
    private let keyHaptic = UIImpactFeedbackGenerator(style: .light)

    private var allKeys: [(AstraKeyKind, UIButton)] {
        return self.keyViews + self.stripKeyViews
    }

    /// The key a touch at `point` belongs to: the one whose shape is nearest, so the gaps between keys belong to the
    /// keys on either side, as on the iOS keyboard. Nothing beyond 24 pt from every key.
    private func key(at point: CGPoint) -> (AstraKeyKind, UIButton)? {
        var best: ((AstraKeyKind, UIButton), CGFloat)?
        for item in self.allKeys {
            let f = item.1.frame
            if f.isEmpty {
                continue
            }
            let dx = max(f.minX - point.x, 0.0, point.x - f.maxX)
            let dy = max(f.minY - point.y, 0.0, point.y - f.maxY)
            let d = dx * dx + dy * dy
            if best.map({ d < $0.1 }) ?? true {
                best = (item, d)
            }
        }
        guard let best, best.1 <= 24.0 * 24.0 else {
            return nil
        }
        return best.0
    }

    private func view(for kind: AstraKeyKind, near frame: CGRect) -> UIButton? {
        let matches = self.allKeys.filter { $0.0 == kind }
        return matches.min(by: { abs($0.1.frame.midX - frame.midX) < abs($1.1.frame.midX - frame.midX) })?.1
    }

    override public func hitTest(_ point: CGPoint, with event: UIEvent?) -> UIView? {
        if self.isPreview || self.isHidden || !self.isUserInteractionEnabled {
            return nil
        }
        // The suggestion strip keeps its own buttons; everything else is the keyboard's.
        if self.showSuggestions, self.suggestionsBar.frame.contains(point), let hit = self.suggestionsBar.hitTest(self.convert(point, to: self.suggestionsBar), with: event), hit !== self.suggestionsBar {
            return hit
        }
        return self.bounds.contains(point) ? self : nil
    }

    override public func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent?) {
        for touch in touches {
            guard let (kind, view) = self.key(at: touch.location(in: self)) else {
                continue
            }
            // Typing with two thumbs: a new finger commits the letter under the one still down, as iOS does.
            for (_, other) in self.keyTouches where !other.committed {
                if case .character = other.kind {
                    self.setPressed(false, kind: other.kind, frame: other.frame)
                    self.commit(other)
                }
            }
            let keyTouch = KeyTouch(kind: kind, frame: view.frame)
            self.keyTouches[ObjectIdentifier(touch)] = keyTouch
            keyTouch.holdPoint = touch.location(in: self)
            self.keyDown(kind: kind, frame: view.frame)
            self.startLetterHold(keyTouch)
        }
    }

    /// Types what a finger chose: the letter of its key, or the one picked among the held key's choices.
    private func commit(_ keyTouch: KeyTouch) {
        keyTouch.committed = true
        let choices = keyTouch.choices
        self.stopLetterHold()
        if choices.indices.contains(keyTouch.choice) {
            self.typeCharacter(choices[keyTouch.choice])
        } else {
            self.perform(keyTouch.kind)
        }
    }

    // MARK: Held letters

    /// Holding a letter opens the letters behind it, as on iOS.
    private func startLetterHold(_ keyTouch: KeyTouch) {
        self.stopLetterHold()
        guard case let .character(c) = keyTouch.kind else {
            return
        }
        let alternates = AstraKeyboardAlternates.alternates(for: c, language: self.language.id, rows: self.language.rows, shift: self.shifted || self.capsLocked)
        guard !alternates.isEmpty else {
            return
        }
        self.letterHoldTimer = Timer.scheduledTimer(withTimeInterval: 0.4, repeats: false, block: { [weak self, weak keyTouch] _ in
            guard let self, let keyTouch, !keyTouch.committed else {
                return
            }
            self.openChoices(alternates, letter: self.shiftedText(c), for: keyTouch)
        })
    }

    private func stopLetterHold() {
        self.letterHoldTimer?.invalidate()
        self.letterHoldTimer = nil
        self.choicesView.isHidden = true
    }

    private func openChoices(_ alternates: [String], letter: String, for keyTouch: KeyTouch) {
        // One letter behind the key is typed on lifting the finger; among several, the key's own comes first.
        var choices = alternates.count == 1 ? alternates : [letter] + alternates
        keyTouch.choice = 0
        let frame = keyTouch.frame
        if choices.count > 1, frame.midX > self.bounds.width / 2.0 {
            // A key on the right opens to the left.
            choices.reverse()
            keyTouch.choice = choices.count - 1
        }
        keyTouch.choices = choices
        let itemWidth = min(38.0, (self.bounds.width - 12.0) / CGFloat(choices.count))
        let width = itemWidth * CGFloat(choices.count) + 8.0
        let x = frame.midX - 4.0 - itemWidth * (CGFloat(keyTouch.choice) + 0.5)
        self.choicesView.frame = CGRect(x: min(max(2.0, x), self.bounds.width - width - 2.0), y: max(0.0, frame.minY - 54.0), width: width, height: 50.0)
        for label in self.choiceLabels {
            label.removeFromSuperview()
        }
        self.choiceLabels = choices.enumerated().map { index, text in
            let label = UILabel(frame: CGRect(x: 4.0 + itemWidth * CGFloat(index), y: 4.0, width: itemWidth, height: 42.0))
            label.text = text
            label.textAlignment = .center
            label.font = self.theme.resolvedFont(25.0, .regular)
            label.layer.cornerRadius = 8.0
            label.layer.cornerCurve = .continuous
            label.clipsToBounds = true
            self.choicesView.addSubview(label)
            return label
        }
        self.updateChoice(keyTouch)
        self.popup.isHidden = true
        self.choicesView.isHidden = false
        self.keyHaptic.impactOccurred(intensity: 0.5)
    }

    private func updateChoice(_ keyTouch: KeyTouch) {
        for (index, label) in self.choiceLabels.enumerated() {
            let selected = index == keyTouch.choice
            label.backgroundColor = selected ? (UIColor(astraHex: self.theme.accent) ?? .systemBlue) : .clear
            label.textColor = selected ? (UIColor(astraHex: self.theme.accentText) ?? .white) : (UIColor(astraHex: self.theme.keyText) ?? .white)
        }
    }

    /// The finger slides over the open choices.
    private func moveChoice(_ keyTouch: KeyTouch, to point: CGPoint) {
        guard let itemWidth = self.choiceLabels.first?.bounds.width, itemWidth > 0.0, abs(point.x - keyTouch.holdPoint.x) > 10.0 else {
            return
        }
        let position = Int(floor((point.x - self.choicesView.frame.minX - 4.0) / itemWidth))
        let choice = min(max(0, position), keyTouch.choices.count - 1)
        if choice != keyTouch.choice {
            keyTouch.choice = choice
            self.updateChoice(keyTouch)
        }
    }

    override public func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent?) {
        for touch in touches {
            guard let keyTouch = self.keyTouches[ObjectIdentifier(touch)], !keyTouch.committed else {
                continue
            }
            if !keyTouch.choices.isEmpty {
                self.moveChoice(keyTouch, to: touch.location(in: self))
                continue
            }
            // A finger sliding over the letters moves to the letter under it before it is lifted, as on iOS.
            guard case .character = keyTouch.kind, let (kind, view) = self.key(at: touch.location(in: self)), case .character = kind, view.frame != keyTouch.frame else {
                continue
            }
            self.setPressed(false, kind: keyTouch.kind, frame: keyTouch.frame)
            keyTouch.kind = kind
            keyTouch.frame = view.frame
            keyTouch.holdPoint = touch.location(in: self)
            self.setPressed(true, kind: kind, frame: view.frame)
            self.startLetterHold(keyTouch)
        }
    }

    override public func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent?) {
        for touch in touches {
            guard let keyTouch = self.keyTouches.removeValue(forKey: ObjectIdentifier(touch)) else {
                continue
            }
            self.setPressed(false, kind: keyTouch.kind, frame: keyTouch.frame)
            self.stopHolds(for: keyTouch.kind)
            if !keyTouch.committed {
                self.commit(keyTouch)
            }
        }
        self.stopAllHoldsIfIdle()
    }

    override public func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent?) {
        for touch in touches {
            if let keyTouch = self.keyTouches.removeValue(forKey: ObjectIdentifier(touch)) {
                self.setPressed(false, kind: keyTouch.kind, frame: keyTouch.frame)
                self.stopHolds(for: keyTouch.kind)
                self.stopLetterHold()
            }
        }
        self.stopAllHoldsIfIdle()
    }

    /// Every finger gone: nothing may keep repeating (the delete key above all).
    private func stopAllHoldsIfIdle() {
        if self.keyTouches.isEmpty {
            self.deleteTimer?.invalidate()
            self.deleteTimer = nil
            self.globeHoldTimer?.invalidate()
            self.globeHoldTimer = nil
            self.popup.isHidden = true
            self.stopLetterHold()
        }
    }

    private func stopHolds(for kind: AstraKeyKind) {
        switch kind {
        case .delete:
            self.deleteTimer?.invalidate()
            self.deleteTimer = nil
        case .language, .systemKeyboard:
            self.globeHoldTimer?.invalidate()
            self.globeHoldTimer = nil
        default:
            break
        }
    }

    private func cancelAllTouches() {
        for (_, keyTouch) in self.keyTouches {
            self.setPressed(false, kind: keyTouch.kind, frame: keyTouch.frame)
        }
        self.keyTouches.removeAll()
        self.stopAllHoldsIfIdle()
    }

    override public func willMove(toWindow newWindow: UIWindow?) {
        super.willMove(toWindow: newWindow)
        if newWindow == nil {
            self.cancelAllTouches()
        }
    }

    /// A key going down: the iOS keyboard's light tap and click, the pressed look, the letter's callout.
    private func keyDown(kind: AstraKeyKind, frame: CGRect) {
        self.keyHaptic.impactOccurred(intensity: 0.65)
        self.keyHaptic.prepare()
        UIDevice.current.playInputClick()
        self.setPressed(true, kind: kind, frame: frame)
        switch kind {
        case .delete:
            // Delete acts at once; held, it repeats, then takes whole words, as on iOS.
            self.deleteBackward()
            self.deleteRepeats = 0
            self.deleteTimer?.invalidate()
            self.deleteTimer = Timer.scheduledTimer(withTimeInterval: 0.5, repeats: false, block: { [weak self] _ in
                guard let self else {
                    return
                }
                self.deleteTimer = Timer.scheduledTimer(withTimeInterval: 0.1, repeats: true, block: { [weak self] _ in
                    guard let self else {
                        return
                    }
                    guard self.keyTouches.values.contains(where: { $0.kind == .delete }) else {
                        self.deleteTimer?.invalidate()
                        self.deleteTimer = nil
                        return
                    }
                    self.deleteRepeats += 1
                    if self.deleteRepeats > 20 {
                        self.deleteWordBackward()
                    } else {
                        self.deleteBackward()
                    }
                    self.keyHaptic.impactOccurred(intensity: 0.5)
                    UIDevice.current.playInputClick()
                })
            })
        case .language, .systemKeyboard:
            self.globeHoldTimer?.invalidate()
            self.globeHoldTimer = Timer.scheduledTimer(withTimeInterval: 0.5, repeats: false, block: { [weak self] _ in
                guard let self else {
                    return
                }
                // Holding the globe goes to the iOS keyboard, as on the iOS keyboard itself.
                for (_, keyTouch) in self.keyTouches where keyTouch.kind == kind {
                    keyTouch.committed = true
                }
                UIImpactFeedbackGenerator(style: .medium).impactOccurred()
                self.switchToSystemKeyboard?()
            })
        default:
            break
        }
    }

    /// Shows a key pressed (or not): the theme's pressed colour, and for a letter the callout above it.
    private func setPressed(_ pressed: Bool, kind: AstraKeyKind, frame: CGRect) {
        guard let button = self.view(for: kind, near: frame) else {
            if !pressed {
                self.popup.isHidden = true
            }
            return
        }
        let isStrip = self.stripKeyViews.contains(where: { $0.1 === button })
        var letterWithCallout = false
        if case .character = kind, !self.isLandscape {
            letterWithCallout = true
        }
        if pressed {
            if isStrip {
                button.alpha = 0.5
            } else if letterWithCallout {
                // A letter keeps its colour: the callout above it shows the press, as on iOS.
            } else if let pressedColor = UIColor(astraHex: self.theme.pressed) {
                if button.layer.value(forKey: "astraNormalColor") == nil {
                    button.layer.setValue(button.backgroundColor, forKey: "astraNormalColor")
                }
                button.backgroundColor = pressedColor
            } else {
                button.alpha = 0.6
            }
            if case let .character(c) = kind, !self.isLandscape {
                self.popup.text = self.shiftedText(c)
                let width = max(button.frame.width + 22.0, 46.0)
                self.popup.frame = CGRect(x: button.frame.midX - width / 2.0, y: button.frame.minY - 56.0, width: width, height: 54.0)
                self.popup.frame.origin.x = min(max(2.0, self.popup.frame.origin.x), self.bounds.width - width - 2.0)
                self.popup.frame.origin.y = max(0.0, self.popup.frame.origin.y)
                self.popup.isHidden = false
            }
        } else {
            if let normal = button.layer.value(forKey: "astraNormalColor") as? UIColor {
                button.backgroundColor = normal
                button.layer.setValue(nil, forKey: "astraNormalColor")
            }
            button.alpha = 1.0
            if case .character = kind {
                self.popup.isHidden = true
            }
        }
    }

    /// Delete held long: whole words go, back to the previous space, as the iOS keyboard does.
    private func deleteWordBackward() {
        guard !self.hasSelection(), let before = self.textBeforeCaret(), !before.isEmpty else {
            self.deleteBackward()
            return
        }
        var count = 0
        var seenWord = false
        for ch in before.reversed() {
            if ch.isWhitespace {
                if seenWord {
                    break
                }
            } else {
                seenWord = true
            }
            count += 1
        }
        for _ in 0 ..< max(1, count) {
            UIApplication.shared.sendAction(NSSelectorFromString("deleteBackward"), to: nil, from: nil, for: nil)
        }
        self.lastContext = self.textBeforeCaret()
        self.currentWord = ""
        self.updateSuggestions()
        self.updateAutoShift()
    }

    /// Shift turning on or off changes only the letters and the shift key, not the keys themselves.
    private func refreshKeyLabels() {
        let keyColor = UIColor(astraHex: self.theme.key) ?? .darkGray
        let keyText = UIColor(astraHex: self.theme.keyText) ?? .white
        let special = UIColor(astraHex: self.theme.special) ?? keyColor
        let specialText = UIColor(astraHex: self.theme.specialText) ?? keyText
        for (kind, button) in self.keyViews {
            switch kind {
            case .character:
                button.setTitle(self.title(for: kind).0, for: .normal)
                self.updateAccessibility(of: button, kind: kind)
            case .shift:
                self.updateAccessibility(of: button, kind: kind)
                let on = self.shifted || self.capsLocked
                if let symbol = self.title(for: kind).1 {
                    button.setImage(UIImage(systemName: symbol, withConfiguration: UIImage.SymbolConfiguration(pointSize: 18.0, weight: .medium)), for: .normal)
                }
                button.layer.setValue(nil, forKey: "astraNormalColor")
                button.backgroundColor = on ? keyColor : special
                button.tintColor = on ? keyText : specialText
            default:
                break
            }
        }
    }

    /// Types a letter or sign as it is. Punctuation after an accepted suggestion takes the place of its space, and adds
    /// none of its own, as on iOS.
    private func typeCharacter(_ ch: String) {
        let attaches = [".", ",", "!", "?", ":", ";", ")", "…"].contains(ch)
        if self.suggestionSpacePending && attaches {
            UIApplication.shared.sendAction(NSSelectorFromString("deleteBackward"), to: nil, from: nil, for: nil)
        }
        self.insert(ch)
        self.lastContext = self.textBeforeCaret()
        self.suggestionSpacePending = false
        self.lastSpaceTime = 0.0
        self.noteTyped(ch)
        if self.shifted && !self.capsLocked {
            self.shifted = false
            self.refreshKeyLabels()
            self.updateSuggestions()
        }
    }

    private func perform(_ kind: AstraKeyKind) {
        switch kind {
        case let .character(c):
            self.typeCharacter(self.shiftedText(c))
        case .space:
            let now = CACurrentMediaTime()
            // Double space ends the sentence, as on iOS: "word  " → "word. ".
            if now - self.lastSpaceTime < 0.45, let before = self.textBeforeCaret(), before.hasSuffix(" "), let prev = before.dropLast().last, prev.isLetter || prev.isNumber {
                UIApplication.shared.sendAction(NSSelectorFromString("deleteBackward"), to: nil, from: nil, for: nil)
                self.insert(". ")
                self.lastSpaceTime = 0.0
            } else {
                self.insert(" ")
                self.lastSpaceTime = self.suggestionSpacePending ? 0.0 : now
            }
            self.lastContext = self.textBeforeCaret()
            self.suggestionSpacePending = false
            self.clearWord()
            if self.page != .letters {
                self.page = .letters
                self.rebuildKeys()
            }
            self.updateAutoShift()
        case .returnKey:
            self.insert("\n")
            self.lastContext = self.textBeforeCaret()
            self.clearWord()
            self.updateAutoShift()
        case .delete:
            break
        case .shift:
            let now = CACurrentMediaTime()
            if now - self.lastShiftTap < 0.3 {
                self.capsLocked = true
                self.shifted = true
            } else if self.capsLocked {
                self.capsLocked = false
                self.shifted = false
            } else {
                self.shifted.toggle()
            }
            self.lastShiftTap = now
            self.refreshKeyLabels()
            self.updateSuggestions()
        case .numbers:
            self.page = .numbers
            self.rebuildKeys()
        case .symbols:
            self.page = .symbols
            self.rebuildKeys()
        case .letters:
            self.page = .letters
            self.rebuildKeys()
        case .language:
            self.languageIndex = (self.languageIndex + 1) % self.languages.count
            UserDefaults.standard.set(self.language.id, forKey: "astragram.keyboard.language")
            self.shifted = false
            self.capsLocked = false
            self.clearWord()
            self.rebuildKeys()
            // A language with more rows (Kazakh, Armenian) makes the keyboard taller, as on iOS.
            self.resizeAttempts = 0
            self.updateTargetHeight()
        case .systemKeyboard:
            self.switchToSystemKeyboard?()
        case .emoji:
            if let openEmoji = self.openEmoji {
                openEmoji()
            } else {
                self.switchToSystemKeyboard?()
            }
        }
    }
}


extension UIResponder {
    /// Answers the keyboard's search for the first responder (UIKit sends a nil-target action to it).
    @objc fileprivate func astraKeyboardCaptureResponder() {
        AstraKeyboardView.capturedResponder = self
    }
}
