import Foundation
import UIKit
import Display
import SwiftSignalKit
import TelegramCore
import TelegramPresentationData
import ItemListUI
import PresentationDataUtils
import AccountContext
import UndoUI
import BuildConfig
import UniformTypeIdentifiers
import AppBundle
import PasscodeCore
import TelegramUIPreferences
import UserNotifications

/// Sections of Telegram's own settings that the AstraGram screen links to.
public enum AstraLinkedTelegramSettings {
    case appearance
    case language
    case privacy
}

/// A shared haptic generator for AstraGram controls; honours the "Haptic feedback" setting.
public enum AstraHaptics {
    private static let feedback = HapticFeedback()

    public static func toggle() {
        if AstraGramSettings.current.hapticFeedback {
            AstraHaptics.feedback.impact(.light)
        }
    }

    public static func success() {
        if AstraGramSettings.current.hapticFeedback {
            AstraHaptics.feedback.success()
        }
    }

    public static func warning() {
        if AstraGramSettings.current.hapticFeedback {
            AstraHaptics.feedback.warning()
        }
    }
}

private final class AstraGramSettingsArguments {
    let update: ((inout AstraGramSettingsValues) -> Void) -> Void
    let openDeletedMessages: () -> Void
    let openFilters: () -> Void
    let openLinked: (AstraLinkedTelegramSettings) -> Void
    let clearHistory: () -> Void
    let reset: () -> Void
    let openPlugins: () -> Void
    let unhideMessages: () -> Void
    let openApiCredentials: () -> Void
    let checkUpdates: () -> Void
    let openTool: (AstraGramSettingsButtonKind) -> Void
    let openPage: (AstraGramSettingsPage) -> Void
    var showDescription: (String, String) -> Void = { _, _ in }
    var openPrivacyPolicy: () -> Void = {}

    init(
        update: @escaping ((inout AstraGramSettingsValues) -> Void) -> Void,
        openDeletedMessages: @escaping () -> Void,
        openFilters: @escaping () -> Void,
        openLinked: @escaping (AstraLinkedTelegramSettings) -> Void,
        clearHistory: @escaping () -> Void,
        reset: @escaping () -> Void,
        openPlugins: @escaping () -> Void,
        unhideMessages: @escaping () -> Void,
        openApiCredentials: @escaping () -> Void,
        checkUpdates: @escaping () -> Void,
        openTool: @escaping (AstraGramSettingsButtonKind) -> Void,
        openPage: @escaping (AstraGramSettingsPage) -> Void
    ) {
        self.update = update
        self.openDeletedMessages = openDeletedMessages
        self.openFilters = openFilters
        self.openLinked = openLinked
        self.clearHistory = clearHistory
        self.reset = reset
        self.openPlugins = openPlugins
        self.unhideMessages = unhideMessages
        self.openApiCredentials = openApiCredentials
        self.checkUpdates = checkUpdates
        self.openTool = openTool
        self.openPage = openPage
    }
}

private enum AstraGramSettingsSection: Int32 {
    case ghostMaster
    case ghost
    case antiDelete
    case storage
    case appearance
    case filters
    case translator
    case about
    case ghostExtra
    case privacy
    case chats
    case plugins
    case extra
    case view
    case notifications
    case dedsec
    case look
    case onlineExceptions
    case media
    case tools
    case security
    case footerSection
    // The main page.
    case rootPrivacy
    case rootLook
    case rootExtras
    case rootAbout
    // The security page, in groups.
    case securityLock
    case securityInput
    case securityTelegram
    case backup
    // Added later; appended so earlier raw values stay.
    case ghostPlus
    case onlineAlerts
    case activity

    /// The page of the AstraGram settings this section is on.
    var page: AstraGramSettingsPage {
        switch self {
        case .ghostMaster, .ghost, .ghostExtra, .ghostPlus:
            return .ghost
        case .antiDelete, .storage:
            return .history
        case .privacy, .dedsec:
            return .privacy
        case .security, .securityLock, .securityInput, .securityTelegram:
            return .security
        case .appearance, .view, .look, .extra:
            return .appearance
        case .chats, .filters, .media:
            return .chats
        case .notifications, .onlineAlerts:
            return .notifications
        case .plugins, .tools, .translator, .activity:
            return .tools
        case .about, .backup, .onlineExceptions, .footerSection:
            return .about
        case .rootPrivacy, .rootLook, .rootExtras, .rootAbout:
            return .root
        }
    }
}

/// The AstraGram settings are a main page that lists the parts, as Telegram's own Settings do, and a page per part.
public enum AstraGramSettingsPage: Equatable {
    case root
    case ghost
    case history
    case privacy
    case security
    case appearance
    case chats
    case notifications
    case tools
    case about
}

/// What a row of the main page opens.
private enum AstraGramSettingsRootTarget: Equatable {
    case page(AstraGramSettingsPage)
    case plus
    case askChats
    case streaks
    case giftShop
    case money
    case plugins
    case feedback
    case donate
    case privacyPolicy
    case shareApp
    case newsChannel
}

/// The icons of the main page, drawn the way Telegram draws its settings icons: a white glyph on a colored rounded
/// square with the same light gradient on top.
enum AstraGramSettingsIcons {
    static func render(glyph: UIImage?, color: UIColor) -> UIImage? {
        let size = CGSize(width: 30.0, height: 30.0)
        let format = UIGraphicsImageRendererFormat()
        format.opaque = false
        return UIGraphicsImageRenderer(size: size, format: format).image { _ in
            let bounds = CGRect(origin: CGPoint(), size: size)
            let path = UIBezierPath(roundedRect: bounds, cornerRadius: 8.0)
            path.addClip()
            color.setFill()
            path.fill()
            UIImage(bundleImageName: "Item List/Icons/Gradient")?.draw(in: bounds, blendMode: .plusLighter, alpha: 1.0)
            UIImage(bundleImageName: "Item List/Icons/Backdrop")?.draw(in: bounds, blendMode: .overlay, alpha: 1.0)
            if let glyph {
                let tinted = glyph.withTintColor(.white, renderingMode: .alwaysOriginal)
                let glyphSize = glyph.size
                tinted.draw(in: CGRect(x: floor((size.width - glyphSize.width) / 2.0), y: floor((size.height - glyphSize.height) / 2.0), width: glyphSize.width, height: glyphSize.height))
            }
        }
    }

    static func bundled(_ name: String, _ color: UIColor) -> UIImage? {
        return render(glyph: UIImage(bundleImageName: "Item List/Icons/\(name)"), color: color)
    }

    static func symbol(_ name: String, _ color: UIColor) -> UIImage? {
        let configuration = UIImage.SymbolConfiguration(pointSize: 16.0, weight: .semibold)
        return render(glyph: UIImage(systemName: name, withConfiguration: configuration), color: color)
    }

    // Telegram's settings palette.
    static let ghost = bundled("NoForward", UIColor(rgb: 0x5E5CE6))
    static let history = bundled("Delete", UIColor(rgb: 0xFF9F0A))
    static let privacy = bundled("Privacy", UIColor(rgb: 0x8E8E93))
    static let security = bundled("FaceId", UIColor(rgb: 0x34C759))
    static let appearance = bundled("Brush", UIColor(rgb: 0x32ADE6))
    static let chats = bundled("Chat", UIColor(rgb: 0x0A84FF))
    static let notifications = bundled("Notifications", UIColor(rgb: 0xFF453A))
    static let streaks = symbol("flame.fill", UIColor(rgb: 0xFF6A00))
    static let plus = symbol("sparkles", UIColor(rgb: 0xB07BFF))
    static let askChats = symbol("text.magnifyingglass", UIColor(rgb: 0x5856D6))
    static let giftShop = symbol("gift.fill", UIColor(rgb: 0xFF2D55))
    static let money = symbol("creditcard.fill", UIColor(rgb: 0x007AFF))
    static let tools = bundled("AITools", UIColor(rgb: 0xAF52DE))
    static let plugins = bundled("Bot", UIColor(rgb: 0x00C7BE))
    static let about = bundled("Settings", UIColor(rgb: 0x8E8E93))
    static let feedback = symbol("ladybug.fill", UIColor(rgb: 0xFF9500))
    static let donate = symbol("heart.fill", UIColor(rgb: 0xFF2D55))
    static let privacyPolicy = symbol("hand.raised.fill", UIColor(rgb: 0x34C759))
    static let shareApp = symbol("square.and.arrow.up.fill", UIColor(rgb: 0x007AFF))
    static let newsChannel = symbol("megaphone.fill", UIColor(rgb: 0x5AC8FA))
}

private enum AstraGramSettingsEntry: ItemListNodeEntry {
    case ghostHeader(String)
    case ghostMaster(String, Bool)
    case ghostMasterFooter(String)

    case hideOnline(String, Bool)
    case hideRead(String, Bool)
    case hideStories(String, Bool)
    case hideTyping(String, Bool)
    case hideContents(String, Bool)
    case markReadAfterSend(String, Bool, enabled: Bool)
    case ghostFooter(String)

    case antiDeleteHeader(String)
    case saveDeleted(String, Bool)
    case keepInChat(String, Bool)
    case saveInChannels(String, Bool, enabled: Bool)
    case saveEdits(String, Bool)
    case keepSelfDestructing(String, Bool)
    case antiDeleteFooter(String)

    case deletedMessages(String, String)
    case storageSize(String, String)
    case clearHistory(String)

    case appearanceHeader(String)
    case deletedMark(String, String)
    case editedMark(String, String, String)
    case showSeconds(String, Bool)
    case showPeerId(String, Bool)
    case hideSponsored(String, Bool)
    case hideStoriesInList(String, Bool)
    case confirmSticker(String, Bool)
    case haptics(String, Bool)
    case openAppearance(String)
    case appearanceFooter(String)

    case filtersHeader(String)
    case filters(String, String)

    case translatorHeader(String)
    case translator(String)
    case translatorFooter(String)

    case aboutHeader(String)
    case reset(String)
    case version(String)

    // A switch bound to a setting, a section header or footer, and a button (newer options use these generic cases).
    case flag(id: Int32, section: AstraGramSettingsSection, title: String, value: Bool, enabled: Bool, keyPath: WritableKeyPath<AstraGramSettingsValues, Bool>)
    case header(id: Int32, section: AstraGramSettingsSection, text: String)
    case footer(id: Int32, section: AstraGramSettingsSection, text: String)
    case button(id: Int32, section: AstraGramSettingsSection, title: String, label: String, kind: AstraGramSettingsButtonKind)
    // A row of the main page: an icon, a title and a value, opening a page or a tool.
    case rootRow(id: Int32, section: AstraGramSettingsSection, icon: UIImage?, title: String, label: String, target: AstraGramSettingsRootTarget)

    var section: ItemListSectionId {
        switch self {
        case .ghostHeader, .ghostMaster, .ghostMasterFooter:
            return AstraGramSettingsSection.ghostMaster.rawValue
        case .hideOnline, .hideRead, .hideStories, .hideTyping, .hideContents, .markReadAfterSend, .ghostFooter:
            return AstraGramSettingsSection.ghost.rawValue
        case .antiDeleteHeader, .saveDeleted, .keepInChat, .saveInChannels, .saveEdits, .keepSelfDestructing, .antiDeleteFooter:
            return AstraGramSettingsSection.antiDelete.rawValue
        case .deletedMessages, .storageSize, .clearHistory:
            return AstraGramSettingsSection.storage.rawValue
        case .appearanceHeader, .deletedMark, .editedMark, .showSeconds, .showPeerId, .haptics, .openAppearance, .appearanceFooter:
            return AstraGramSettingsSection.appearance.rawValue
        case .hideSponsored, .hideStoriesInList, .confirmSticker:
            return AstraGramSettingsSection.chats.rawValue
        case .filtersHeader, .filters:
            return AstraGramSettingsSection.filters.rawValue
        case .translatorHeader, .translator, .translatorFooter:
            return AstraGramSettingsSection.translator.rawValue
        case .aboutHeader:
            return AstraGramSettingsSection.about.rawValue
        case .reset, .version:
            return AstraGramSettingsSection.footerSection.rawValue
        case let .flag(_, section, _, _, _, _), let .header(_, section, _), let .footer(_, section, _), let .button(_, section, _, _, _), let .rootRow(_, section, _, _, _, _):
            return section.rawValue
        }
    }

    var stableId: Int32 {
        switch self {
        case .ghostHeader: return 0
        case .ghostMaster: return 1
        case .ghostMasterFooter: return 2
        case .hideOnline: return 10
        case .hideRead: return 11
        case .hideStories: return 12
        case .hideTyping: return 13
        case .hideContents: return 14
        case .markReadAfterSend: return 15
        case .ghostFooter: return 16
        case .antiDeleteHeader: return 20
        case .saveDeleted: return 21
        case .keepInChat: return 22
        case .saveInChannels: return 23
        case .saveEdits: return 24
        case .keepSelfDestructing: return 25
        case .antiDeleteFooter: return 26
        case .deletedMessages: return 30
        case .storageSize: return 31
        case .clearHistory: return 32
        case .appearanceHeader: return 40
        case .deletedMark: return 41
        case .editedMark: return 42
        case .showSeconds: return 43
        case .showPeerId: return 44
        case .hideSponsored: return 45
        case .hideStoriesInList: return 46
        case .confirmSticker: return 47
        case .haptics: return 48
        case .openAppearance: return 49
        case .appearanceFooter: return 50
        case .filtersHeader: return 60
        case .filters: return 61
        case .translatorHeader: return 70
        case .translator: return 71
        case .translatorFooter: return 72
        case .aboutHeader: return 80
        case .reset: return 199
        case .version: return 200
        case let .flag(id, _, _, _, _, _), let .header(id, _, _), let .footer(id, _, _), let .button(id, _, _, _, _), let .rootRow(id, _, _, _, _, _):
            return id
        }
    }

    // The list must be sorted by `<` (ItemListControllerNode diffs it that way and asserts it in debug builds), but newer
    // options got ids out of display order. So `<` follows the display order below; an id missing from it goes last.
    private static let displayOrder: [Int32: Int] = {
        let ids: [Int32] = [
            0, 1, 2, 10, 11, 12, 13, 14, 15, 16, 17, 18, 19, 187, 188, 189,
            20, 21, 22, 23, 24, 27, 216, 25, 28, 26, 30, 31, 39, 32, 38, 33, 34, 35, 36, 218, 37, 3, 4, 5,
            40, 41, 42, 43, 44, 48, 49, 50, 51, 212, 52, 53, 54, 55, 201, 56, 57, 58, 59, 150, 151, 152, 153, 154, 155, 156, 157, 158, 159, 160, 161, 162, 163, 164, 165, 166, 167, 168, 206, 207, 169, 170, 171, 172, 203, 173, 174, 175, 176, 177, 178, 222, 209, 210, 211, 215, 223, 179, 180, 181, 182, 183, 45, 46, 47, 208,
            60, 61, 62, 63, 64, 65, 73, 74, 75, 76, 77, 78, 79, 66, 67, 68, 205, 69, 190, 191, 100, 101, 102, 103, 104, 194, 220, 192, 193, 70, 71, 72,
            80, 81, 82, 85, 204, 221, 86, 107, 108, 105, 106, 90, 91, 92,
            130, 139, 195, 217, 134, 133, 131, 132, 135, 136, 186, 137, 138, 140, 141,
            110, 184, 185, 111, 121, 112, 113, 114, 115, 202, 119, 120, 142, 213, 214, 122, 123, 124, 116, 117, 118, 199, 200
        ]
        var order: [Int32: Int] = [:]
        for (index, id) in ids.enumerated() {
            order[id] = index
        }
        return order
    }()

    /// The row's title, for the long-press description.
    fileprivate var astraRowTitle: String? {
        switch self {
        case let .ghostMaster(title, _), let .hideOnline(title, _), let .hideRead(title, _), let .hideStories(title, _), let .hideTyping(title, _), let .hideContents(title, _), let .markReadAfterSend(title, _, _), let .saveDeleted(title, _), let .keepInChat(title, _), let .saveInChannels(title, _, _), let .saveEdits(title, _), let .keepSelfDestructing(title, _), let .deletedMessages(title, _), let .deletedMark(title, _), let .showSeconds(title, _), let .showPeerId(title, _), let .hideSponsored(title, _), let .hideStoriesInList(title, _), let .confirmSticker(title, _), let .haptics(title, _), let .filters(title, _), let .translator(title):
            return title
        case let .flag(_, _, title, _, _, _), let .button(_, _, title, _, _), let .rootRow(_, _, _, title, _, _):
            return title
        default:
            return nil
        }
    }

    /// The title of a row that the settings search finds.
    fileprivate var searchTitle: String? {
        switch self {
        case let .storageSize(title, _), let .clearHistory(title), let .editedMark(title, _, _), let .openAppearance(title), let .reset(title):
            return title
        default:
            return self.astraRowTitle
        }
    }

    private var displayIndex: Int {
        return AstraGramSettingsEntry.displayOrder[self.stableId] ?? (100000 + Int(self.stableId))
    }

    static func <(lhs: AstraGramSettingsEntry, rhs: AstraGramSettingsEntry) -> Bool {
        return lhs.displayIndex < rhs.displayIndex
    }

    func item(presentationData: ItemListPresentationData, arguments: Any) -> ListViewItem {
        let arguments = arguments as! AstraGramSettingsArguments
        let section = self.section
        // AstraGram: a long press on a row explains the setting.
        let astraTitleAndDescription: (String, String)? = AstraStrings(presentationData.strings).featureDescription(self.stableId).map { (self.astraRowTitle ?? "", $0) }
        let astraLongTap: (() -> Void)? = astraTitleAndDescription.map { titleAndDescription in
            return { arguments.showDescription(titleAndDescription.0, titleAndDescription.1) }
        }

        func toggle(_ title: String, _ value: Bool, enabled: Bool = true, _ apply: @escaping (inout AstraGramSettingsValues, Bool) -> Void) -> ListViewItem {
            return ItemListSwitchItem(presentationData: presentationData, systemStyle: .glass, title: title, value: value, enabled: enabled, maximumNumberOfLines: 2, sectionId: section, style: .blocks, updated: { value in
                AstraHaptics.toggle()
                arguments.update { settings in
                    apply(&settings, value)
                }
            }, longTapAction: astraLongTap)
        }

        switch self {
        case let .ghostHeader(text), let .antiDeleteHeader(text), let .appearanceHeader(text), let .filtersHeader(text), let .translatorHeader(text), let .aboutHeader(text):
            return ItemListSectionHeaderItem(presentationData: presentationData, text: text, sectionId: section)
        case let .ghostMasterFooter(text), let .ghostFooter(text), let .antiDeleteFooter(text), let .appearanceFooter(text), let .translatorFooter(text):
            return ItemListTextItem(presentationData: presentationData, text: .plain(text), sectionId: section)
        case let .ghostMaster(title, value):
            return toggle(title, value) { settings, value in
                settings.setGhostMode(value)
            }
        case let .hideOnline(title, value):
            return toggle(title, value) { $0.hideOnlineStatus = $1 }
        case let .hideRead(title, value):
            return toggle(title, value) { $0.hideReadReceipts = $1 }
        case let .hideStories(title, value):
            return toggle(title, value) { $0.hideStoryViews = $1 }
        case let .hideTyping(title, value):
            return toggle(title, value) { $0.hideTyping = $1 }
        case let .hideContents(title, value):
            return toggle(title, value) { $0.hideMessageContentsRead = $1 }
        case let .markReadAfterSend(title, value, enabled):
            return toggle(title, value, enabled: enabled) { $0.markReadAfterSend = $1 }
        case let .saveDeleted(title, value):
            return toggle(title, value) { $0.saveDeletedMessages = $1 }
        case let .keepInChat(title, value):
            return toggle(title, value) { $0.keepDeletedMessagesInChat = $1 }
        case let .saveInChannels(title, value, enabled):
            return toggle(title, value, enabled: enabled) { $0.saveDeletedInChannels = $1 }
        case let .saveEdits(title, value):
            return toggle(title, value) { $0.saveEditHistory = $1 }
        case let .keepSelfDestructing(title, value):
            return toggle(title, value) { $0.keepSelfDestructingMedia = $1 }
        case let .deletedMessages(title, label):
            return ItemListDisclosureItem(presentationData: presentationData, systemStyle: .glass, title: title, label: label, sectionId: section, style: .blocks, longTapAction: astraLongTap, action: {
                arguments.openDeletedMessages()
            })
        case let .storageSize(title, label):
            return ItemListDisclosureItem(presentationData: presentationData, systemStyle: .glass, title: title, label: label, sectionId: section, style: .blocks, disclosureStyle: .none, longTapAction: astraLongTap, action: nil)
        case let .clearHistory(title):
            return ItemListActionItem(presentationData: presentationData, systemStyle: .glass, title: title, kind: .destructive, alignment: .natural, sectionId: section, style: .blocks, action: {
                arguments.clearHistory()
            })
        case let .deletedMark(title, value):
            return ItemListDisclosureItem(presentationData: presentationData, systemStyle: .glass, title: title, label: value, sectionId: section, style: .blocks, disclosureStyle: .none, longTapAction: astraLongTap, action: {
                arguments.openTool(.deletedMark)
            })
        case let .editedMark(title, value, placeholder):
            return ItemListSingleLineInputItem(presentationData: presentationData, systemStyle: .glass, title: NSAttributedString(string: title, textColor: presentationData.theme.list.itemPrimaryTextColor), text: value, placeholder: placeholder, type: .regular(capitalization: false, autocorrection: false), alignment: .right, maxLength: 24, sectionId: section, textUpdated: { text in
                arguments.update { $0.editedMark = text }
            }, action: {})
        case let .showSeconds(title, value):
            return toggle(title, value) { $0.showMessageSeconds = $1 }
        case let .showPeerId(title, value):
            return toggle(title, value) { $0.showPeerId = $1 }
        case let .hideSponsored(title, value):
            return toggle(title, value) { $0.hideSponsoredMessages = $1 }
        case let .hideStoriesInList(title, value):
            return toggle(title, value) { $0.hideStoriesInChatList = $1 }
        case let .confirmSticker(title, value):
            return toggle(title, value) { $0.confirmStickerSend = $1 }
        case let .haptics(title, value):
            return toggle(title, value) { $0.hapticFeedback = $1 }
        case let .openAppearance(title):
            return ItemListDisclosureItem(presentationData: presentationData, systemStyle: .glass, title: title, label: "", sectionId: section, style: .blocks, longTapAction: astraLongTap, action: {
                arguments.openLinked(.appearance)
            })
        case let .filters(title, label):
            return ItemListDisclosureItem(presentationData: presentationData, systemStyle: .glass, title: title, label: label, sectionId: section, style: .blocks, longTapAction: astraLongTap, action: {
                arguments.openFilters()
            })
        case let .translator(title):
            return ItemListDisclosureItem(presentationData: presentationData, systemStyle: .glass, title: title, label: "", sectionId: section, style: .blocks, longTapAction: astraLongTap, action: {
                arguments.openLinked(.language)
            })
        case let .reset(title):
            return ItemListActionItem(presentationData: presentationData, systemStyle: .glass, title: title, kind: .destructive, alignment: .natural, sectionId: section, style: .blocks, action: {
                arguments.reset()
            })
        case let .version(text):
            return ItemListTextItem(presentationData: presentationData, text: .plain(text), sectionId: section)
        case let .flag(_, _, title, value, enabled, keyPath):
            return toggle(title, value, enabled: enabled) { settings, value in
                settings[keyPath: keyPath] = value
            }
        case let .header(_, _, text):
            return ItemListSectionHeaderItem(presentationData: presentationData, text: text, sectionId: section)
        case let .footer(_, _, text):
            return ItemListTextItem(presentationData: presentationData, text: .plain(text), sectionId: section)
        case let .rootRow(_, _, icon, title, label, target):
            return ItemListDisclosureItem(presentationData: presentationData, systemStyle: .glass, icon: icon, title: title, label: label, sectionId: section, style: .blocks, longTapAction: astraLongTap, action: {
                switch target {
                case let .page(page):
                    arguments.openPage(page)
                case .plus:
                    arguments.openTool(.plus)
                case .askChats:
                    arguments.openTool(.askChats)
                case .streaks:
                    arguments.openTool(.streaks)
                case .giftShop:
                    arguments.openTool(.giftShop)
                case .money:
                    arguments.openTool(.money)
                case .plugins:
                    arguments.openPlugins()
                case .feedback:
                    arguments.openTool(.feedback)
                case .donate:
                    arguments.openTool(.donate)
                case .privacyPolicy:
                    arguments.openPrivacyPolicy()
                case .shareApp:
                    arguments.openTool(.shareApp)
                case .newsChannel:
                    arguments.openTool(.newsChannel)
                }
            })
        case let .button(_, _, title, label, kind):
            switch kind {
            case .plugins:
                return ItemListDisclosureItem(presentationData: presentationData, systemStyle: .glass, title: title, label: label, sectionId: section, style: .blocks, longTapAction: astraLongTap, action: {
                    arguments.openPlugins()
                })
            case .hiddenMenus, .ai, .templates, .keywordAlerts, .bookmarks, .lockedChats, .securityCheck, .telegramPrivacy, .plus, .askChats, .streaks, .giftShop, .money, .feedback, .donate, .shareApp, .newsChannel, .ghostExceptions, .onlineAlerts, .activityStats, .pinHistory, .hiddenChats, .secondPasscode, .bulkSave, .soundpad, .installation, .roundVideoReport:
                return ItemListDisclosureItem(presentationData: presentationData, systemStyle: .glass, title: title, label: label, sectionId: section, style: .blocks, longTapAction: astraLongTap, action: {
                    arguments.openTool(kind)
                })
            case .transferSend, .transferTake, .backupExport, .backupImport, .restartApp, .clearBadge, .restoreViewOnce:
                return ItemListActionItem(presentationData: presentationData, systemStyle: .glass, title: title, kind: .generic, alignment: .natural, sectionId: section, style: .blocks, action: {
                    arguments.openTool(kind)
                })
            case .checkUpdates:
                return ItemListActionItem(presentationData: presentationData, systemStyle: .glass, title: title, kind: .generic, alignment: .natural, sectionId: section, style: .blocks, action: {
                    arguments.checkUpdates()
                })
            case .apiCredentials:
                return ItemListDisclosureItem(presentationData: presentationData, systemStyle: .glass, title: title, label: label, sectionId: section, style: .blocks, longTapAction: astraLongTap, action: {
                    arguments.openApiCredentials()
                })
            case .glassMaterial, .doubleTapAction, .stickerSize, .deletedMark, .voiceEffect, .videoSeek, .chatListTitle, .keptMediaLimit, .ghostSchedule:
                return ItemListDisclosureItem(presentationData: presentationData, systemStyle: .glass, title: title, label: label, sectionId: section, style: .blocks, disclosureStyle: .none, longTapAction: astraLongTap, action: {
                    arguments.openTool(kind)
                })
            case .screenEffects, .keyboards:
                return ItemListDisclosureItem(presentationData: presentationData, systemStyle: .glass, title: title, label: label, sectionId: section, style: .blocks, longTapAction: astraLongTap, action: {
                    arguments.openTool(kind)
                })
            case .unhideMessages:
                return ItemListDisclosureItem(presentationData: presentationData, systemStyle: .glass, title: title, label: label, sectionId: section, style: .blocks, disclosureStyle: .none, longTapAction: astraLongTap, action: {
                    arguments.unhideMessages()
                })
            }
        }
    }
}

private enum AstraGramSettingsButtonKind: Equatable {
    case hiddenMenus
    case plugins
    case unhideMessages
    case apiCredentials
    case checkUpdates
    case ai
    case templates
    case keywordAlerts
    case bookmarks
    case bulkSave
    case soundpad
    case installation
    case roundVideoReport
    case transferSend
    case transferTake
    case backupExport
    case backupImport
    case restartApp
    case glassMaterial
    case doubleTapAction
    case stickerSize
    case deletedMark
    case voiceEffect
    case screenEffects
    case keyboards
    case videoSeek
    case chatListTitle
    case lockedChats
    case hiddenChats
    case secondPasscode
    case securityCheck
    case telegramPrivacy
    case clearBadge
    case plus
    case askChats
    case streaks
    case giftShop
    case money
    case feedback
    case donate
    case shareApp
    case newsChannel
    case keptMediaLimit
    case restoreViewOnce
    case ghostExceptions
    case ghostSchedule
    case onlineAlerts
    case activityStats
    case pinHistory
}

/// The main page: one row per part, grouped like Telegram's Settings.
private func astraGramSettingsRootEntries(strings: AstraStrings, settings: AstraGramSettingsValues, statistics: AstraMessageStoreStatistics?, offersPlus: Bool, balance: Int64?) -> [AstraGramSettingsEntry] {
    var entries: [AstraGramSettingsEntry] = []
    let ghostLabel = settings.isGhostModeFullyEnabled ? strings.valueOn : (settings.isGhostModePartiallyEnabled ? strings.valuePartial : strings.valueOff)
    let deletedLabel = statistics.flatMap { $0.deletedCount > 0 ? "\($0.deletedCount)" : nil } ?? ""
    let pluginCount = AstraPluginManager.shared.enabledCount

    entries.append(.rootRow(id: 1000, section: .rootPrivacy, icon: AstraGramSettingsIcons.ghost, title: strings.pageGhost, label: ghostLabel, target: .page(.ghost)))
    entries.append(.rootRow(id: 1001, section: .rootPrivacy, icon: AstraGramSettingsIcons.history, title: strings.pageHistory, label: deletedLabel, target: .page(.history)))
    entries.append(.rootRow(id: 1002, section: .rootPrivacy, icon: AstraGramSettingsIcons.privacy, title: strings.pagePrivacy, label: "", target: .page(.privacy)))
    entries.append(.rootRow(id: 1003, section: .rootPrivacy, icon: AstraGramSettingsIcons.security, title: strings.pageSecurity, label: "", target: .page(.security)))

    entries.append(.rootRow(id: 1010, section: .rootLook, icon: AstraGramSettingsIcons.appearance, title: strings.pageAppearance, label: "", target: .page(.appearance)))
    entries.append(.rootRow(id: 1011, section: .rootLook, icon: AstraGramSettingsIcons.chats, title: strings.pageChats, label: "", target: .page(.chats)))
    entries.append(.rootRow(id: 1012, section: .rootLook, icon: AstraGramSettingsIcons.notifications, title: strings.pageNotifications, label: settings.backgroundNotifications ? strings.valueOn : strings.valueOff, target: .page(.notifications)))

    // Hidden until the server says there is something to buy.
    if offersPlus {
        entries.append(.rootRow(id: 1019, section: .rootExtras, icon: AstraGramSettingsIcons.plus, title: strings.plus, label: "", target: .plus))
    }
    entries.append(.rootRow(id: 1020, section: .rootExtras, icon: AstraGramSettingsIcons.askChats, title: strings.askChats, label: "", target: .askChats))
    entries.append(.rootRow(id: 1021, section: .rootExtras, icon: AstraGramSettingsIcons.streaks, title: strings.pageStreaks, label: "", target: .streaks))
    entries.append(.rootRow(id: 1022, section: .rootExtras, icon: AstraGramSettingsIcons.giftShop, title: strings.pageGiftShop, label: "", target: .giftShop))
    entries.append(.rootRow(id: 1023, section: .rootExtras, icon: AstraGramSettingsIcons.money, title: strings.money, label: balance.map { AstraOwnProfile.groupedGramsText($0, groupingSeparator: "\u{00A0}", decimalSeparator: strings.isRussian ? "," : ".") + AstraOwnProfile.markSuffix(isOwn: true) } ?? "", target: .money))
    entries.append(.rootRow(id: 1024, section: .rootExtras, icon: AstraGramSettingsIcons.tools, title: strings.pageTools, label: "", target: .page(.tools)))
    entries.append(.rootRow(id: 1025, section: .rootExtras, icon: AstraGramSettingsIcons.plugins, title: strings.plugins, label: pluginCount > 0 ? "\(pluginCount)" : "", target: .plugins))

    entries.append(.rootRow(id: 1030, section: .rootAbout, icon: AstraGramSettingsIcons.feedback, title: strings.pageFeedback, label: "", target: .feedback))
    entries.append(.rootRow(id: 1032, section: .rootAbout, icon: AstraGramSettingsIcons.donate, title: strings.pageDonate, label: "", target: .donate))
    entries.append(.rootRow(id: 1033, section: .rootAbout, icon: AstraGramSettingsIcons.about, title: strings.pageAbout, label: "", target: .page(.about)))
    entries.append(.rootRow(id: 1034, section: .rootAbout, icon: AstraGramSettingsIcons.privacyPolicy, title: strings.isRussian ? "Конфиденциальность и данные" : "Privacy & Data", label: "", target: .privacyPolicy))
    // Ids follow display order: the list asserts it is sorted.
    entries.append(.rootRow(id: 1037, section: .rootAbout, icon: AstraGramSettingsIcons.shareApp, title: strings.pageShareApp, label: "", target: .shareApp))
    entries.append(.rootRow(id: 1038, section: .rootAbout, icon: AstraGramSettingsIcons.newsChannel, title: strings.pageNewsChannel, label: "", target: .newsChannel))
    entries.append(.footer(id: 1039, section: .rootAbout, text: strings.rootFooter))
    return entries
}

private func astraGramSettingsEntries(page: AstraGramSettingsPage, strings: AstraStrings, settings: AstraGramSettingsValues, statistics: AstraMessageStoreStatistics?, offersPlus: Bool, balance: Int64? = nil, notificationsDenied: Bool = false, isCheckingUpdates: Bool = false, newProfile: Bool = false) -> [AstraGramSettingsEntry] {
    if page == .root {
        return astraGramSettingsRootEntries(strings: strings, settings: settings, statistics: statistics, offersPlus: offersPlus, balance: balance)
    }
    // A part's page: the rows of its sections. The Plugins and Streaks rows are on the main page.
    return astraGramAllSettingsEntries(strings: strings, settings: settings, statistics: statistics).filter { entry in
        if case let .button(_, _, _, _, kind) = entry, kind == .streaks || kind == .plugins {
            return false
        }
        // A header that only repeats the page's title is left out, as Telegram's own pages do.
        switch entry {
        case .ghostHeader:
            return false
        case let .flag(id, _, _, _, _, _) where (id == 112 || id == 113) && newProfile:
            // Telegram's new profile always has round buttons and the music in a capsule.
            return false
        case let .header(id, _, _) where id == 130 || id == 66 || id == 73:
            return false
        case let .footer(id, _, _) where id == 75:
            return false
        case .aboutHeader:
            return false
        default:
            break
        }
        guard let section = AstraGramSettingsSection(rawValue: entry.section) else {
            return false
        }
        return section.page == page
    }.map { entry -> AstraGramSettingsEntry in
        if notificationsDenied, case let .footer(id, section, text) = entry, id == 69 {
            return .footer(id: id, section: section, text: strings.notificationsDenied + "\n\n" + text)
        }
        if isCheckingUpdates, case let .button(id, section, _, label, kind) = entry, kind == .checkUpdates {
            return .button(id: id, section: section, title: strings.checkingUpdates, label: label, kind: kind)
        }
        // A feature turned off remotely stays off whatever the switch says: the row tells so and cannot be switched.
        guard case let .flag(id, section, title, _, _, keyPath) = entry, let key = astraRemotelySwitchableRows[id], AstraRemoteConfig.isOff(key) else {
            return entry
        }
        return .flag(id: id, section: section, title: title + strings.remotelyOffSuffix, value: false, enabled: false, keyPath: keyPath)
    }.sorted(by: <)
}

/// The rows of the settings `AstraRemoteConfig` can turn off (its `switchableSettings`), by stable id.
private let astraRemotelySwitchableRows: [Int32: String] = [
    64: "wideMessages",
    65: "channelBadge",
    67: "backgroundNotifications",
    68: "keepAliveInBackground",
    113: "musicCapsule",
    120: "springPresses",
    142: "showAstraGiftRibbon",
    170: "inlineCalculator",
    177: "onDeviceTranscription",
    201: "foldersAtBottom",
    202: "newsTabOptIn",
    203: "showObservedActivity",
    205: "quietMentionsAndPins",
    206: "galleryVideoNoteButton",
    207: "showAppStoreRestricted"
]

private func astraGramAllSettingsEntries(strings: AstraStrings, settings: AstraGramSettingsValues, statistics: AstraMessageStoreStatistics?) -> [AstraGramSettingsEntry] {
    var entries: [AstraGramSettingsEntry] = []

    entries.append(.ghostHeader(strings.ghostHeader))
    entries.append(.ghostMaster(strings.ghostMode, settings.isGhostModeFullyEnabled))
    entries.append(.ghostMasterFooter(strings.ghostFooter))

    entries.append(.hideOnline(strings.hideOnline, settings.hideOnlineStatus))
    entries.append(.hideRead(strings.hideRead, settings.hideReadReceipts))
    entries.append(.hideStories(strings.hideStories, settings.hideStoryViews))
    entries.append(.hideTyping(strings.hideTyping, settings.hideTyping))
    entries.append(.hideContents(strings.hideContents, settings.hideMessageContentsRead))
    // A message sent via schedule leaves the chat unread on the server (AstraGhostMode.didSendMessage).
    let sendsViaSchedule = settings.sendViaSchedule && settings.hideOnlineStatus
    entries.append(.markReadAfterSend(strings.markReadAfterSend, settings.markReadAfterSend, enabled: settings.hideReadReceipts && !sendsViaSchedule))
    entries.append(.ghostFooter(sendsViaSchedule ? strings.markReadAfterSendScheduledFooter : strings.markReadAfterSendFooter))

    entries.append(.flag(id: 17, section: .ghostExtra, title: strings.markReadAfterReaction, value: settings.markReadAfterReaction, enabled: settings.hideReadReceipts, keyPath: \.markReadAfterReaction))
    entries.append(.flag(id: 18, section: .ghostExtra, title: strings.sendViaSchedule, value: settings.sendViaSchedule, enabled: settings.hideOnlineStatus, keyPath: \.sendViaSchedule))
    entries.append(.footer(id: 19, section: .ghostExtra, text: strings.sendViaScheduleFooter))

    let ghostExceptionCount = settings.ghostExceptions.filter { !AstraHiddenChats.isConcealed($0) }.count
    entries.append(.button(id: 187, section: .ghostPlus, title: strings.ghostExceptions, label: ghostExceptionCount == 0 ? "" : "\(ghostExceptionCount)", kind: .ghostExceptions))
    entries.append(.button(id: 188, section: .ghostPlus, title: strings.ghostSchedule, label: settings.ghostScheduleEnabled ? "\(AstraGhostSchedule.format(minutes: settings.ghostScheduleStart))–\(AstraGhostSchedule.format(minutes: settings.ghostScheduleEnd))" : strings.valueOff, kind: .ghostSchedule))
    entries.append(.footer(id: 189, section: .ghostPlus, text: strings.ghostPlusFooter))

    entries.append(.header(id: 3, section: .dedsec, text: strings.dedsecHeader))
    entries.append(.flag(id: 4, section: .dedsec, title: strings.dedsecSilence, value: settings.dedsecSilence, enabled: true, keyPath: \.dedsecSilence))
    entries.append(.footer(id: 5, section: .dedsec, text: strings.dedsecFooter))

    entries.append(.antiDeleteHeader(strings.antiDeleteHeader))
    entries.append(.saveDeleted(strings.saveDeleted, settings.saveDeletedMessages))
    entries.append(.keepInChat(strings.keepDeletedInChat, settings.keepDeletedMessagesInChat))
    entries.append(.saveInChannels(strings.saveInChannels, settings.saveDeletedInChannels, enabled: settings.saveDeletedMessages || settings.keepDeletedMessagesInChat))
    entries.append(.saveEdits(strings.saveEdits, settings.saveEditHistory))
    entries.append(.flag(id: 27, section: .antiDelete, title: strings.showPreviousText, value: settings.showPreviousText, enabled: true, keyPath: \.showPreviousText))
    entries.append(.flag(id: 216, section: .antiDelete, title: strings.chatReveal, value: settings.chatReveal, enabled: true, keyPath: \.chatReveal))
    entries.append(.keepSelfDestructing(strings.keepSelfDestructing, settings.keepSelfDestructingMedia))
    if settings.keepSelfDestructingMedia {
        entries.append(.button(id: 28, section: .antiDelete, title: strings.restoreViewOnce, label: "", kind: .restoreViewOnce))
    }
    entries.append(.antiDeleteFooter(strings.antiDeleteFooter))

    entries.append(.deletedMessages(strings.deletedMessages, statistics.flatMap { "\($0.deletedCount)" } ?? ""))
    entries.append(.storageSize(strings.storageUsage, statistics.flatMap { strings.fileSize($0.fileSize) } ?? ""))
    entries.append(.clearHistory(strings.clearHistory))
    entries.append(.button(id: 39, section: .storage, title: strings.keptMediaLimit, label: settings.keptMediaLimitGB > 0 ? strings.gigabytes(settings.keptMediaLimitGB) : strings.keptMediaNoLimit, kind: .keptMediaLimit))
    entries.append(.footer(id: 38, section: .storage, text: settings.keptMediaLimitGB > 0 ? strings.keptMediaLimitHint : strings.keptMediaNoLimitNote))

    entries.append(.header(id: 33, section: .privacy, text: strings.privacyHeader))
    entries.append(.flag(id: 34, section: .privacy, title: strings.removeCopyRestrictions, value: settings.removeCopyRestrictions, enabled: true, keyPath: \.removeCopyRestrictions))
    entries.append(.flag(id: 35, section: .privacy, title: strings.allowScreenshots, value: settings.allowScreenshots, enabled: true, keyPath: \.allowScreenshots))
    entries.append(.flag(id: 36, section: .privacy, title: strings.streamerMode, value: settings.streamerMode, enabled: true, keyPath: \.streamerMode))
    entries.append(.flag(id: 218, section: .privacy, title: strings.doubleBottomMark, value: settings.doubleBottomMark, enabled: true, keyPath: \.doubleBottomMark))
    entries.append(.footer(id: 37, section: .privacy, text: strings.privacyFooter))

    entries.append(.appearanceHeader(strings.appearanceHeader))
    let deletedMark = settings.deletedMark.trimmingCharacters(in: .whitespacesAndNewlines)
    entries.append(.deletedMark(strings.deletedMark, deletedMark.isEmpty ? strings.deletedMarkNone : deletedMark))
    entries.append(.editedMark(strings.editedMark, settings.editedMark, strings.editedMarkPlaceholder))
    entries.append(.showSeconds(strings.showSeconds, settings.showMessageSeconds))
    entries.append(.showPeerId(strings.showPeerId, settings.showPeerId))
    entries.append(.hideSponsored(strings.hideSponsored, settings.hideSponsoredMessages))
    entries.append(.hideStoriesInList(strings.hideStoriesInList, settings.hideStoriesInChatList))
    entries.append(.confirmSticker(strings.confirmSticker, settings.confirmStickerSend))
    entries.append(.haptics(strings.haptics, settings.hapticFeedback))
    entries.append(.openAppearance(strings.openAppearance))
    entries.append(.appearanceFooter(strings.appearanceFooter))

    entries.append(.header(id: 51, section: .chats, text: strings.chatsHeader))
    entries.append(.button(id: 212, section: .chats, title: strings.pinHistory, label: "", kind: .pinHistory))
    entries.append(.flag(id: 52, section: .chats, title: strings.hideBlocked, value: settings.hideBlockedUsersMessages, enabled: true, keyPath: \.hideBlockedUsersMessages))
    entries.append(.flag(id: 53, section: .chats, title: strings.hideSimilarChannels, value: settings.hideSimilarChannels, enabled: true, keyPath: \.hideSimilarChannels))
    entries.append(.flag(id: 54, section: .chats, title: strings.hideFolderCounters, value: settings.hideFolderCounters, enabled: true, keyPath: \.hideFolderCounters))
    entries.append(.flag(id: 55, section: .chats, title: strings.hideAllChatsFolder, value: settings.hideAllChatsFolder, enabled: true, keyPath: \.hideAllChatsFolder))
    entries.append(.flag(id: 201, section: .chats, title: strings.foldersAtBottom, value: settings.foldersAtBottom, enabled: true, keyPath: \.foldersAtBottom))
    entries.append(.flag(id: 56, section: .chats, title: strings.increaseRecentStickers, value: settings.increaseRecentStickers, enabled: true, keyPath: \.increaseRecentStickers))
    entries.append(.flag(id: 57, section: .chats, title: strings.showServiceTime, value: settings.showServiceMessageTime, enabled: true, keyPath: \.showServiceMessageTime))
    entries.append(.flag(id: 58, section: .chats, title: strings.simpleReplies, value: settings.simpleReplies, enabled: true, keyPath: \.simpleReplies))
    entries.append(.flag(id: 59, section: .chats, title: strings.confirmMessageSend, value: settings.confirmMessageSend, enabled: true, keyPath: \.confirmMessageSend))
    entries.append(.button(id: 150, section: .chats, title: strings.doubleTapAction, label: strings.doubleTapActionNames[max(0, min(strings.doubleTapActionNames.count - 1, settings.doubleTapAction))], kind: .doubleTapAction))
    entries.append(.flag(id: 151, section: .chats, title: strings.hideShareButton, value: settings.hideShareButton, enabled: true, keyPath: \.hideShareButton))
    entries.append(.flag(id: 177, section: .chats, title: strings.onDeviceTranscription, value: settings.onDeviceTranscription, enabled: true, keyPath: \.onDeviceTranscription))
    entries.append(.flag(id: 152, section: .chats, title: strings.hideKeyboardOnScroll, value: settings.hideKeyboardOnScroll, enabled: true, keyPath: \.hideKeyboardOnScroll))
    entries.append(.flag(id: 153, section: .chats, title: strings.commaAfterMention, value: settings.commaAfterMention, enabled: true, keyPath: \.commaAfterMention))
    entries.append(.flag(id: 154, section: .chats, title: strings.disableMarkdown, value: settings.disableMarkdown, enabled: true, keyPath: \.disableMarkdown))
    entries.append(.flag(id: 155, section: .chats, title: strings.hideSendAsPeer, value: settings.hideSendAsPeer, enabled: true, keyPath: \.hideSendAsPeer))
    entries.append(.flag(id: 156, section: .chats, title: strings.disableGreetingSticker, value: settings.disableGreetingSticker, enabled: true, keyPath: \.disableGreetingSticker))
    entries.append(.flag(id: 157, section: .chats, title: strings.showPollResultsBeforeVoting, value: settings.showPollResultsBeforeVoting, enabled: true, keyPath: \.showPollResultsBeforeVoting))
    entries.append(.button(id: 158, section: .chats, title: strings.stickerSize, label: "\(max(50, min(150, settings.stickerSizePercent)))%", kind: .stickerSize))
    entries.append(.flag(id: 159, section: .chats, title: strings.hideStickerTime, value: settings.hideStickerTime, enabled: true, keyPath: \.hideStickerTime))
    entries.append(.flag(id: 160, section: .chats, title: strings.filterZalgo, value: settings.filterZalgo, enabled: true, keyPath: \.filterZalgo))
    entries.append(.flag(id: 161, section: .chats, title: strings.hideReactionsPrivate, value: settings.hideReactionsPrivate, enabled: true, keyPath: \.hideReactionsPrivate))
    entries.append(.flag(id: 162, section: .chats, title: strings.hideReactionsGroups, value: settings.hideReactionsGroups, enabled: true, keyPath: \.hideReactionsGroups))
    entries.append(.flag(id: 163, section: .chats, title: strings.hideReactionsChannels, value: settings.hideReactionsChannels, enabled: true, keyPath: \.hideReactionsChannels))
    entries.append(.flag(id: 164, section: .chats, title: strings.removeBubbleTail, value: settings.removeBubbleTail, enabled: true, keyPath: \.removeBubbleTail))
    entries.append(.flag(id: 165, section: .chats, title: strings.exactNumbers, value: settings.exactNumbers, enabled: true, keyPath: \.exactNumbers))
    entries.append(.flag(id: 166, section: .chats, title: strings.hideComposeButton, value: settings.hideComposeButton, enabled: true, keyPath: \.hideComposeButton))
    entries.append(.flag(id: 167, section: .chats, title: strings.alwaysSendHD, value: settings.alwaysSendHD, enabled: true, keyPath: \.alwaysSendHD))
    entries.append(.flag(id: 168, section: .chats, title: strings.hideCameraTile, value: settings.hideCameraTile, enabled: true, keyPath: \.hideCameraTile))
    entries.append(.flag(id: 206, section: .chats, title: strings.galleryVideoNoteButton, value: settings.galleryVideoNoteButton, enabled: true, keyPath: \.galleryVideoNoteButton))
    entries.append(.flag(id: 207, section: .chats, title: strings.showAppStoreRestricted, value: settings.showAppStoreRestricted, enabled: true, keyPath: \.showAppStoreRestricted))
    entries.append(.button(id: 169, section: .chats, title: strings.videoSeek, label: strings.seconds(settings.videoSeekSeconds), kind: .videoSeek))
    entries.append(.flag(id: 170, section: .chats, title: strings.inlineCalculator, value: settings.inlineCalculator, enabled: true, keyPath: \.inlineCalculator))
    entries.append(.flag(id: 171, section: .chats, title: strings.pauseMediaOnMinimize, value: settings.pauseMediaOnMinimize, enabled: true, keyPath: \.pauseMediaOnMinimize))
    entries.append(.flag(id: 203, section: .chats, title: strings.showObservedActivity, value: settings.showObservedActivity, enabled: true, keyPath: \.showObservedActivity))
    entries.append(.flag(id: 172, section: .chats, title: strings.relativeLastSeen, value: settings.relativeLastSeen, enabled: true, keyPath: \.relativeLastSeen))
    entries.append(.flag(id: 174, section: .chats, title: strings.hideOwnPhone, value: settings.hideOwnPhone, enabled: true, keyPath: \.hideOwnPhone))
    entries.append(.flag(id: 176, section: .chats, title: strings.squareAvatars, value: settings.squareAvatars, enabled: true, keyPath: \.squareAvatars))
    entries.append(.flag(id: 175, section: .chats, title: strings.showDataCenter, value: settings.showDataCenter, enabled: true, keyPath: \.showDataCenter))
    entries.append(.flag(id: 178, section: .chats, title: strings.confirmVoiceSend, value: settings.confirmVoiceSend, enabled: true, keyPath: \.confirmVoiceSend))
    if #available(iOS 17.0, *) {
        entries.append(.flag(id: 222, section: .chats, title: strings.newRoundVideoRecorder, value: settings.newRoundVideoRecorder, enabled: true, keyPath: \.newRoundVideoRecorder))
    }
    let voiceEffect = strings.voiceEffectNames.indices.contains(settings.voiceEffect) ? settings.voiceEffect : 0
    entries.append(.button(id: 209, section: .chats, title: strings.voiceEffect, label: strings.voiceEffectNames[voiceEffect], kind: .voiceEffect))
    entries.append(.flag(id: 210, section: .chats, title: strings.voiceEffectInCalls, value: settings.voiceEffectInCalls, enabled: voiceEffect != 0, keyPath: \.voiceEffectInCalls))
    entries.append(.flag(id: 211, section: .chats, title: strings.voiceEffectInRecordings, value: settings.voiceEffectInRecordings, enabled: voiceEffect != 0, keyPath: \.voiceEffectInRecordings))
    entries.append(.flag(id: 215, section: .chats, title: strings.soundpadInCalls, value: settings.soundpadInCalls, enabled: true, keyPath: \.soundpadInCalls))
    if #available(iOS 26.0, *) {
        entries.append(.flag(id: 223, section: .chats, title: strings.sharperCallVideo, value: settings.sharperCallVideo, enabled: true, keyPath: \.sharperCallVideo))
    }
    entries.append(.flag(id: 179, section: .chats, title: strings.dimDeletedMessages, value: settings.dimDeletedMessages, enabled: true, keyPath: \.dimDeletedMessages))
    entries.append(.flag(id: 180, section: .chats, title: strings.revealSpoilers, value: settings.revealSpoilers, enabled: true, keyPath: \.revealSpoilers))
    entries.append(.flag(id: 181, section: .chats, title: strings.sendSilentlyByDefault, value: settings.sendSilentlyByDefault, enabled: true, keyPath: \.sendSilentlyByDefault))
    entries.append(.flag(id: 182, section: .chats, title: strings.hidePremiumStatuses, value: settings.hidePremiumStatuses, enabled: true, keyPath: \.hidePremiumStatuses))
    entries.append(.flag(id: 183, section: .chats, title: strings.hideAppBadge, value: settings.hideAppBadge, enabled: true, keyPath: \.hideAppBadge))
    entries.append(.button(id: 173, section: .chats, title: strings.chatListTitle, label: settings.chatListTitle.isEmpty ? strings.chatListTitleDefault : settings.chatListTitle, kind: .chatListTitle))
    entries.append(.footer(id: 208, section: .chats, text: strings.hideAllChatsFolderFooter))

    entries.append(.filtersHeader(strings.filtersHeader))
    entries.append(.filters(strings.filters, settings.messageFiltersEnabled ? "\(settings.messageFilters.count)" : ""))
    let hiddenCount = AstraHiddenMessages.count
    entries.append(.button(id: 62, section: .filters, title: strings.unhideMessages, label: hiddenCount > 0 ? "\(hiddenCount)" : "", kind: .unhideMessages))

    entries.append(.header(id: 63, section: .view, text: strings.viewHeader))
    entries.append(.flag(id: 64, section: .view, title: strings.wideMessages, value: settings.wideMessages, enabled: true, keyPath: \.wideMessages))
    entries.append(.flag(id: 65, section: .view, title: strings.channelBadge, value: settings.channelBadge, enabled: true, keyPath: \.channelBadge))

    entries.append(.header(id: 73, section: .plugins, text: strings.plugins.uppercased()))
    entries.append(.button(id: 74, section: .plugins, title: strings.plugins, label: "\(AstraPluginManager.shared.enabledCount)", kind: .plugins))
    entries.append(.footer(id: 75, section: .plugins, text: strings.pluginsFooter))

    entries.append(.flag(id: 76, section: .extra, title: strings.showRegistrationDate, value: settings.showRegistrationDate, enabled: true, keyPath: \.showRegistrationDate))
    entries.append(.flag(id: 77, section: .extra, title: strings.localPremium, value: settings.localPremium, enabled: true, keyPath: \.localPremium))
    entries.append(.footer(id: 78, section: .extra, text: strings.localPremiumFooter))
    entries.append(.button(id: 79, section: .extra, title: strings.hiddenMenus, label: "", kind: .hiddenMenus))
    entries.append(.header(id: 66, section: .notifications, text: strings.notificationsHeader))
    entries.append(.flag(id: 67, section: .notifications, title: strings.backgroundNotifications, value: settings.backgroundNotifications, enabled: true, keyPath: \.backgroundNotifications))
    entries.append(.flag(id: 68, section: .notifications, title: strings.keepAliveInBackground, value: settings.keepAliveInBackground, enabled: settings.backgroundNotifications, keyPath: \.keepAliveInBackground))
    entries.append(.flag(id: 205, section: .notifications, title: strings.quietMentionsAndPins, value: settings.quietMentionsAndPins, enabled: true, keyPath: \.quietMentionsAndPins))
    entries.append(.footer(id: 69, section: .notifications, text: strings.backgroundNotificationsFooter))
    let onlineAlertCount = settings.onlineAlertPeerIds.filter { !AstraHiddenChats.isConcealed($0) }.count
    entries.append(.button(id: 190, section: .onlineAlerts, title: strings.onlineAlerts, label: onlineAlertCount == 0 ? "" : "\(onlineAlertCount)", kind: .onlineAlerts))
    entries.append(.footer(id: 191, section: .onlineAlerts, text: strings.onlineAlertsFooter))

    entries.append(.translatorHeader(strings.translatorHeader))
    entries.append(.translator(strings.translatorSettings))
    entries.append(.translatorFooter(strings.translatorFooter))

    entries.append(.aboutHeader(strings.aboutHeader))
    entries.append(.button(id: 81, section: .about, title: strings.apiCredentials, label: "\(BuildConfig(baseAppBundleId: Bundle.main.bundleIdentifier ?? "").apiId)", kind: .apiCredentials))
    entries.append(.flag(id: 82, section: .about, title: strings.checkForUpdates, value: settings.checkForUpdates, enabled: true, keyPath: \.checkForUpdates))
    entries.append(.button(id: 85, section: .about, title: strings.checkUpdatesNow, label: "", kind: .checkUpdates))
    entries.append(.button(id: 204, section: .about, title: strings.installation, label: "", kind: .installation))
    if AstraRoundVideoReport.text != nil {
        entries.append(.button(id: 221, section: .about, title: strings.roundVideoReport, label: "", kind: .roundVideoReport))
    }
    if let signatureStatus = AstraSignatureExpiry.statusText {
        entries.append(.footer(id: 86, section: .about, text: signatureStatus))
    }

    entries.append(.header(id: 90, section: .media, text: strings.mediaHeader))
    entries.append(.flag(id: 91, section: .media, title: strings.hideStickers, value: settings.hideStickersFromOthers, enabled: true, keyPath: \.hideStickersFromOthers))
    entries.append(.flag(id: 92, section: .media, title: strings.hideGifs, value: settings.hideGifsFromOthers, enabled: true, keyPath: \.hideGifsFromOthers))

    entries.append(.header(id: 100, section: .tools, text: strings.toolsHeader))
    entries.append(.button(id: 101, section: .tools, title: strings.aiSettings, label: AstraAI.hasOwnKey ? settings.aiModel : strings.aiFree, kind: .ai))
    entries.append(.button(id: 102, section: .tools, title: strings.templates, label: settings.messageTemplates.isEmpty ? "" : "\(settings.messageTemplates.count)", kind: .templates))
    entries.append(.button(id: 103, section: .tools, title: strings.keywordAlerts, label: settings.keywordAlerts.isEmpty ? "" : "\(settings.keywordAlerts.count)", kind: .keywordAlerts))
    // Only while bookmarks of earlier versions are left: Saved Messages replaced them.
    if AstraBookmarks.hasVisible {
        entries.append(.button(id: 104, section: .tools, title: strings.bookmarks, label: "", kind: .bookmarks))
    }
    entries.append(.button(id: 194, section: .tools, title: strings.bulkSave, label: "", kind: .bulkSave))
    entries.append(.button(id: 220, section: .tools, title: strings.soundpad, label: "", kind: .soundpad))
    entries.append(.button(id: 192, section: .activity, title: strings.activityStats, label: "", kind: .activityStats))
    entries.append(.footer(id: 193, section: .activity, text: strings.activityStatsFooter))
    entries.append(.button(id: 107, section: .backup, title: strings.transferSend, label: "", kind: .transferSend))
    entries.append(.button(id: 108, section: .backup, title: strings.transferTakeRow, label: "", kind: .transferTake))
    entries.append(.button(id: 105, section: .backup, title: strings.backupExport, label: "", kind: .backupExport))
    entries.append(.button(id: 106, section: .backup, title: strings.backupImport, label: "", kind: .backupImport))

    // The look: every part has its own switch.
    entries.append(.header(id: 130, section: .security, text: strings.securityHeader))
    entries.append(.button(id: 139, section: .security, title: strings.securityCheck, label: "", kind: .securityCheck))
    entries.append(.button(id: 195, section: .securityLock, title: strings.hiddenChats, label: AstraHiddenChats.listed.isEmpty ? strings.lockedChatsNone : "\(AstraHiddenChats.listed.count)", kind: .hiddenChats))
    // Opened with the second passcode, the app does not tell that there is one.
    if !AstraHiddenChats.isSecondPasscodeActive {
        let isOn = (try? PasscodeCredentialStore.shared.hasSecondPasscode()) ?? false
        entries.append(.button(id: 217, section: .securityLock, title: strings.secondPasscode, label: isOn ? strings.secondPasscodeOn : strings.secondPasscodeOff, kind: .secondPasscode))
    }
    let lockedChatCount = settings.lockedChats.filter { !AstraHiddenChats.isConcealed($0) }.count
    entries.append(.button(id: 134, section: .securityLock, title: strings.lockedChats, label: lockedChatCount == 0 ? strings.lockedChatsNone : "\(lockedChatCount)", kind: .lockedChats))
    entries.append(.flag(id: 133, section: .securityLock, title: strings.biometricForAstraGram, value: settings.biometricForAstraGram, enabled: true, keyPath: \.biometricForAstraGram))
    entries.append(.flag(id: 131, section: .securityLock, title: strings.hideInAppSwitcher, value: settings.hideInAppSwitcher, enabled: true, keyPath: \.hideInAppSwitcher))
    entries.append(.flag(id: 132, section: .securityInput, title: strings.blockThirdPartyKeyboards, value: settings.blockThirdPartyKeyboards, enabled: true, keyPath: \.blockThirdPartyKeyboards))
    entries.append(.flag(id: 135, section: .securityInput, title: strings.warnSuspiciousLinks, value: settings.warnSuspiciousLinks, enabled: true, keyPath: \.warnSuspiciousLinks))
    entries.append(.flag(id: 136, section: .securityInput, title: strings.stripLinkTrackers, value: settings.stripLinkTrackers, enabled: true, keyPath: \.stripLinkTrackers))
    entries.append(.flag(id: 186, section: .securityInput, title: strings.botWidgets, value: settings.botWidgets, enabled: true, keyPath: \.botWidgets))
    entries.append(.flag(id: 137, section: .securityInput, title: strings.clipboardExpire, value: settings.clipboardExpire, enabled: true, keyPath: \.clipboardExpire))
    entries.append(.flag(id: 138, section: .securityInput, title: strings.clipboardLocalOnly, value: settings.clipboardLocalOnly, enabled: true, keyPath: \.clipboardLocalOnly))
    entries.append(.button(id: 140, section: .securityTelegram, title: strings.telegramPrivacy, label: "", kind: .telegramPrivacy))
    entries.append(.footer(id: 141, section: .securityTelegram, text: strings.securityFooter))
    entries.append(.header(id: 110, section: .look, text: strings.lookHeader))
    entries.append(.flag(id: 111, section: .look, title: strings.monochrome, value: settings.monochrome, enabled: true, keyPath: \.monochrome))
    if settings.monochrome {
        entries.append(.flag(id: 121, section: .look, title: strings.monochromePlainBackground, value: settings.monochromePlainBackground, enabled: true, keyPath: \.monochromePlainBackground))
    }
    entries.append(.flag(id: 112, section: .look, title: strings.roundProfileButtons, value: settings.roundProfileButtons, enabled: true, keyPath: \.roundProfileButtons))
    entries.append(.flag(id: 113, section: .look, title: strings.profileMusicCapsule, value: settings.musicCapsule, enabled: true, keyPath: \.musicCapsule))
    entries.append(.flag(id: 114, section: .look, title: strings.contactsTab, value: settings.contactsTab, enabled: true, keyPath: \.contactsTab))
    entries.append(.flag(id: 115, section: .look, title: strings.callsTab, value: settings.callsTab, enabled: true, keyPath: \.callsTab))
    entries.append(.flag(id: 202, section: .look, title: strings.newsTab, value: settings.newsTab, enabled: true, keyPath: \.newsTab))
    entries.append(.button(id: 184, section: .look, title: strings.screenEffects, label: (AstraScreenEffect(rawValue: settings.screenEffect) ?? .off).title(isRussian: strings.isRussian), kind: .screenEffects))
    entries.append(.button(id: 185, section: .look, title: strings.keyboardLook, label: settings.customKeyboard ? AstraKeyboardThemes.theme(id: settings.keyboardThemeId).name : (strings.isRussian ? "iOS" : "iOS"), kind: .keyboards))
    entries.append(.button(id: 119, section: .look, title: strings.glassMaterial, label: [strings.glassMaterialStandard, strings.glassMaterialClear, strings.glassMaterialMatte][max(0, min(2, settings.glassMaterial))], kind: .glassMaterial))
    entries.append(.flag(id: 120, section: .look, title: strings.springPresses, value: settings.springPresses, enabled: true, keyPath: \.springPresses))
    entries.append(.flag(id: 142, section: .look, title: strings.showAstraGiftRibbon, value: settings.showAstraGiftRibbon, enabled: true, keyPath: \.showAstraGiftRibbon))
    entries.append(.flag(id: 213, section: .look, title: strings.showOwnVisualMarks, value: settings.showOwnVisualMarks, enabled: true, keyPath: \.showOwnVisualMarks))
    entries.append(.flag(id: 214, section: .look, title: strings.showOthersVisualMarks, value: settings.showOthersVisualMarks, enabled: true, keyPath: \.showOthersVisualMarks))
    entries.append(.flag(id: 122, section: .look, title: strings.astraBadge, value: settings.astraBadge, enabled: true, keyPath: \.astraBadge))
    entries.append(.button(id: 123, section: .look, title: strings.astraBadgeClear, label: "", kind: .clearBadge))
    entries.append(.button(id: 124, section: .look, title: strings.streaks, label: "", kind: .streaks))
    entries.append(.footer(id: 116, section: .look, text: strings.lookFooter))
    entries.append(.button(id: 117, section: .onlineExceptions, title: strings.restartApp, label: "", kind: .restartApp))
    entries.append(.footer(id: 118, section: .onlineExceptions, text: strings.restartFooter))
    entries.append(.reset(strings.resetSettings))
    let build = Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? ""
    // The version people see: one step per build after 103783 (as in astragram/ci/publish_release.py). The raw
    // CFBundleShortVersionString is now "13.2.<build>" (so AltStore sees each build as an update), which would just
    // repeat the build number here, so only the marketing version and the build number are shown.
    let astraBuildNumber = Int(build) ?? 0
    let astraMarketingVersion = astraBuildNumber > 103783 ? "1.0.\(astraBuildNumber - 103783)" : "1.0.0"
    entries.append(.version("AstraGram \(astraMarketingVersion) Alpha (\(build))"))

    return entries
}

/// Whether the user turned AstraGram's notifications off in the iPhone's settings; asked again on every return to the app.
private func astraNotificationsDenied() -> Signal<Bool, NoError> {
    return .single(false) |> then(Signal<Bool, NoError> { subscriber in
        let check = {
            UNUserNotificationCenter.current().getNotificationSettings(completionHandler: { settings in
                subscriber.putNext(settings.authorizationStatus == .denied)
            })
        }
        check()
        let observer = NotificationCenter.default.addObserver(forName: UIApplication.didBecomeActiveNotification, object: nil, queue: .main, using: { _ in
            check()
        })
        return ActionDisposable {
            NotificationCenter.default.removeObserver(observer)
        }
    })
}

/// A row of the AstraGram settings in the search of Telegram's settings.
public struct AstraGramSettingsSearchItem {
    public let id: String
    public let title: String
    /// Its title in the other language.
    public let alternateTitle: String
    public let breadcrumbs: [String]
    fileprivate let page: AstraGramSettingsPage
    fileprivate let row: Int32?
}

/// The rows the settings have now: the second passcode's leaves with it.
public func astraGramSettingsSearchItems(context: AccountContext) -> Signal<[AstraGramSettingsSearchItem], NoError> {
    let passcodeChanges = Signal<Void, NoError> { subscriber in
        subscriber.putNext(Void())
        let observer = NotificationCenter.default.addObserver(forName: AstraHiddenChats.passcodeChangedNotification, object: nil, queue: .main, using: { _ in
            subscriber.putNext(Void())
        })
        return ActionDisposable {
            NotificationCenter.default.removeObserver(observer)
        }
    }
    return passcodeChanges
    |> deliverOnMainQueue
    |> map { _ -> [AstraGramSettingsSearchItem] in
        let strings = AstraStrings(context.sharedContext.currentPresentationData.with { $0 }.strings)
        let otherStrings = AstraStrings(isRussian: !strings.isRussian)
        let settings = AstraGramSettings.current
        let offersPlus = AstraStreakBot.isAvailable && AstraPlus.isOffered(accountPeerId: context.account.peerId)
        var result = [AstraGramSettingsSearchItem(id: "astragram", title: strings.title, alternateTitle: strings.title, breadcrumbs: [], page: .root, row: nil)]
        let pages: [(AstraGramSettingsPage, String)] = [
            (.root, ""),
            (.ghost, strings.pageGhost),
            (.history, strings.pageHistory),
            (.privacy, strings.pagePrivacy),
            (.security, strings.pageSecurity),
            (.appearance, strings.pageAppearance),
            (.chats, strings.pageChats),
            (.notifications, strings.pageNotifications),
            (.tools, strings.pageTools),
            (.about, strings.pageAbout)
        ]
        for (page, pageTitle) in pages {
            var otherTitles: [Int32: String] = [:]
            for entry in astraGramSettingsEntries(page: page, strings: otherStrings, settings: settings, statistics: nil, offersPlus: offersPlus, newProfile: context.sharedContext.immediateExperimentalUISettings.profileV2) {
                otherTitles[entry.stableId] = entry.searchTitle
            }
            for entry in astraGramSettingsEntries(page: page, strings: strings, settings: settings, statistics: nil, offersPlus: offersPlus, newProfile: context.sharedContext.immediateExperimentalUISettings.profileV2) {
                guard let title = entry.searchTitle else {
                    continue
                }
                var target: (page: AstraGramSettingsPage, row: Int32?) = (page, entry.stableId)
                if case let .rootRow(_, _, _, _, _, .page(opened)) = entry {
                    target = (opened, nil)
                }
                result.append(AstraGramSettingsSearchItem(id: "astragram/\(entry.stableId)", title: title, alternateTitle: otherTitles[entry.stableId] ?? "", breadcrumbs: page == .root ? [strings.title] : [strings.title, pageTitle], page: target.page, row: target.row))
            }
        }
        return result
    }
}

/// Opens the page the row is on, after Face ID when the AstraGram settings ask for it.
public func astraOpenSettingsSearchItem(context: AccountContext, item: AstraGramSettingsSearchItem, makeLinked: @escaping (AstraLinkedTelegramSettings) -> ViewController, push: @escaping (ViewController) -> Void) {
    let open = {
        push(astraGramSettingsController(context: context, page: item.page, focusedRow: item.row, makeLinked: makeLinked))
    }
    guard AstraGramSettings.current.biometricForAstraGram && !AstraChatLock.settingsUnlocked else {
        open()
        return
    }
    AstraBiometrics.authenticate(reason: AstraInterfaceLanguage.isRussian ? "Открыть настройки AstraGram" : "Open AstraGram settings", completion: { success in
        if success {
            AstraChatLock.settingsUnlocked = true
            open()
        }
    })
}

/// The "AstraGram" section of Settings. `focusedRow`: the row (its stable id) to scroll to and highlight.
public func astraGramSettingsController(context: AccountContext, page: AstraGramSettingsPage = .root, focusedRow: Int32? = nil, makeLinked: @escaping (AstraLinkedTelegramSettings) -> ViewController) -> ViewController {
    var pushControllerImpl: ((ViewController) -> Void)?
    var navigationControllerImpl: (() -> NavigationController?)?
    var presentControllerImpl: ((ViewController) -> Void)?
    var presentNativeControllerImpl: ((UIViewController) -> Void)?
    var topNativeControllerImpl: (() -> UIViewController?)?
    var focusedIndex: Int?
    var didFocus = false

    let store = AstraMessageStore.forAccount(context.account)

    // The hidden messages are not part of the settings; the row's counter follows "Show Hidden Messages".
    let hiddenMessageCount = ValuePromise<Int>(AstraHiddenMessages.count, ignoreRepeated: true)
    let isCheckingUpdates = ValuePromise<Bool>(false, ignoreRepeated: true)
    let isCheckingUpdatesValue = Atomic<Bool>(value: false)

    // Turned on, Local Premium ends as a purchase of Telegram's does: its screen, subscribed, and confetti. An account
    // with real Premium sees nothing, because nothing changes for it.
    let activateLocalPremium: () -> Void = {
        let _ = (context.engine.data.get(TelegramEngine.EngineData.Item.Peer.Peer(id: context.account.peerId))
        |> deliverOnMainQueue).startStandalone(next: { peer in
            guard !AstraLocalPremium.hasServerPremium(peer) else {
                return
            }
            // The account is shown as Premium a moment after the switch.
            Queue.mainQueue().after(0.4, {
                guard AstraGramSettings.current.localPremium else {
                    return
                }
                let controller = context.sharedContext.makePremiumIntroController(context: context, source: .settings, forceDark: false, dismissed: nil)
                pushControllerImpl?(controller)
                Queue.mainQueue().after(0.6, { [weak controller] in
                    (controller as? AstraPremiumScreen)?.animateSuccess()
                })
            })
        })
    }

    let arguments = AstraGramSettingsArguments(
        update: { f in
            let widgetsBefore = AstraGramSettings.current.botWidgets
            let localPremiumBefore = AstraGramSettings.current.localPremium
            AstraGramSettings.update(f)
            if AstraGramSettings.current.localPremium && !localPremiumBefore {
                activateLocalPremium()
            }
            if AstraGramSettings.current.botWidgets != widgetsBefore {
                // Widget bubbles in an open chat lay out again: switched off, running widgets stop at once.
                NotificationCenter.default.post(name: Notification.Name("MessageWidgetAvailabilityDidChange"), object: nil)
            }
        },
        openDeletedMessages: {
            pushControllerImpl?(astraDeletedChatsController(context: context))
        },
        openFilters: {
            pushControllerImpl?(astraMessageFiltersController(context: context))
        },
        openLinked: { section in
            pushControllerImpl?(makeLinked(section))
        },
        clearHistory: {
            let presentationData = context.sharedContext.currentPresentationData.with { $0 }
            let strings = AstraStrings(presentationData.strings)
            let actionSheet = ActionSheetController(presentationData: presentationData)
            actionSheet.setItemGroups([ActionSheetItemGroup(items: [
                ActionSheetTextItem(title: strings.clearHistoryConfirm),
                ActionSheetButtonItem(title: strings.clearHistory, color: .destructive, action: { [weak actionSheet] in
                    actionSheet?.dismissAnimated()
                    store.clearAll(account: context.account, exceptPeerIds: astraConcealedPeerIds())
                    AstraHaptics.success()
                    presentControllerImpl?(UndoOverlayController(presentationData: presentationData, content: .info(title: nil, text: strings.clearHistoryDone, timeout: nil, customUndoText: nil), elevatedLayout: false, action: { _ in return false }))
                })
            ]), ActionSheetItemGroup(items: [
                ActionSheetButtonItem(title: presentationData.strings.Common_Cancel, color: .accent, font: .bold, action: { [weak actionSheet] in
                    actionSheet?.dismissAnimated()
                })
            ])])
            presentControllerImpl?(actionSheet)
        },
        reset: {
            let presentationData = context.sharedContext.currentPresentationData.with { $0 }
            let strings = AstraStrings(presentationData.strings)
            let actionSheet = ActionSheetController(presentationData: presentationData)
            actionSheet.setItemGroups([ActionSheetItemGroup(items: [
                ActionSheetTextItem(title: strings.resetConfirm),
                ActionSheetButtonItem(title: strings.resetSettings, color: .destructive, action: { [weak actionSheet] in
                    actionSheet?.dismissAnimated()
                    AstraGramSettings.reset()
                    AstraHaptics.success()
                    presentControllerImpl?(UndoOverlayController(presentationData: presentationData, content: .info(title: nil, text: strings.resetDone, timeout: nil, customUndoText: nil), elevatedLayout: false, action: { _ in return false }))
                })
            ]), ActionSheetItemGroup(items: [
                ActionSheetButtonItem(title: presentationData.strings.Common_Cancel, color: .accent, font: .bold, action: { [weak actionSheet] in
                    actionSheet?.dismissAnimated()
                })
            ])])
            presentControllerImpl?(actionSheet)
        },
        openPlugins: {
            pushControllerImpl?(astraPluginsController(context: context))
        },
        unhideMessages: {
            let presentationData = context.sharedContext.currentPresentationData.with { $0 }
            let strings = AstraStrings(presentationData.strings)
            AstraHiddenMessages.removeAll()
            hiddenMessageCount.set(AstraHiddenMessages.count)
            AstraHaptics.success()
            presentControllerImpl?(UndoOverlayController(presentationData: presentationData, content: .info(title: nil, text: strings.unhideMessagesDone, timeout: nil, customUndoText: nil), elevatedLayout: false, action: { _ in return false }))
        },
        openApiCredentials: {
            presentNativeControllerImpl?(AstraApiCredentialsController(baseAppBundleId: Bundle.main.bundleIdentifier ?? "", isInitialSetup: false, completion: {}))
        },
        checkUpdates: {
            if let controller = topNativeControllerImpl?(), !isCheckingUpdatesValue.swap(true) {
                isCheckingUpdates.set(true)
                AstraUpdateChecker.checkNow(from: controller, completion: {
                    let _ = isCheckingUpdatesValue.swap(false)
                    isCheckingUpdates.set(false)
                })
            }
        },
        openTool: { kind in
            let presentationData = context.sharedContext.currentPresentationData.with { $0 }
            let strings = AstraStrings(presentationData.strings)
            switch kind {
            case .ai:
                pushControllerImpl?(astraAIController(context: context))
            case .templates:
                pushControllerImpl?(astraStringListController(context: context, title: strings.templates, placeholder: strings.templatePlaceholder, footer: strings.templatesFooter, keyPath: \.messageTemplates, validate: { $0.contains("=") }, invalidText: strings.templateInvalid))
            case .keywordAlerts:
                pushControllerImpl?(astraStringListController(context: context, title: strings.keywordAlerts, placeholder: strings.keywordPlaceholder, footer: strings.keywordAlertsFooter, keyPath: \.keywordAlerts))
            case .bookmarks:
                pushControllerImpl?(astraBookmarksController(context: context))
            case .roundVideoReport:
                guard let report = AstraRoundVideoReport.text else {
                    return
                }
                presentControllerImpl?(textAlertController(context: context, title: strings.roundVideoReport, text: report, actions: [
                    TextAlertAction(type: .genericAction, title: presentationData.strings.Common_Cancel, action: {}),
                    TextAlertAction(type: .defaultAction, title: presentationData.strings.Conversation_ContextMenuCopy, action: {
                        UIPasteboard.general.string = report
                    })
                ]))
            case .installation:
                let guide = UINavigationController(rootViewController: AstraInstallationController(russian: strings.isRussian))
                guide.modalPresentationStyle = .formSheet
                presentNativeControllerImpl?(guide)
            case .bulkSave:
                if AstraRemoteConfig.isOff("bulkSave") {
                    let russian = strings.isRussian
                    let alert = UIAlertController(
                        title: AstraRemoteConfig.text("bulkSave.off.title", russian: russian, fallback: russian ? "Временно недоступно" : "Temporarily Unavailable"),
                        message: AstraRemoteConfig.text("bulkSave.off.text", russian: russian, fallback: russian ? "Сохранение медиа ненадолго выключено, пока мы исправляем ошибку. Включится само, обновлять AstraGram не нужно." : "Saving media is turned off for a while as we fix a bug. It comes back on its own, no update needed."),
                        preferredStyle: .alert)
                    alert.addAction(UIAlertAction(title: "OK", style: .default))
                    alert.astraFollowTheme(context)
                    presentNativeControllerImpl?(alert)
                    break
                }
                let excluded = AstraHiddenChats.all + AstraGramSettings.current.lockedChats
                let picker = context.sharedContext.makePeerSelectionController(PeerSelectionControllerParams(
                    context: context,
                    filter: [.excludeSecretChats, .excludeRecent, .doNotSearchMessages],
                    hasContactSelector: false,
                    hasGlobalSearch: false,
                    title: strings.bulkSave,
                    excludedPeerIds: Set(excluded.map { EnginePeer.Id($0) })
                ))
                picker.peerSelected = { [weak picker] peer, _ in
                    picker?.dismiss()
                    let export = AstraBulkSaveController(context: context, peer: peer, strings: strings)
                    let navigation = UINavigationController(rootViewController: export)
                    navigation.sheetPresentationController?.detents = [.medium(), .large()]
                    navigation.sheetPresentationController?.prefersGrabberVisible = true
                    navigation.sheetPresentationController?.preferredCornerRadius = 32
                    presentNativeControllerImpl?(navigation)
                }
                pushControllerImpl?(picker)
            case .glassMaterial:
                AstraGramSettings.update { $0.glassMaterial = (max(0, min(2, $0.glassMaterial)) + 1) % 3 }
            case .chatListTitle:
                let alert = UIAlertController(title: strings.chatListTitle, message: strings.chatListTitleHint, preferredStyle: .alert)
                alert.addTextField { field in
                    field.text = AstraGramSettings.current.chatListTitle
                    field.placeholder = strings.chatListTitleDefault
                    field.clearButtonMode = .whileEditing
                }
                alert.addAction(UIAlertAction(title: presentationData.strings.Common_Cancel, style: .cancel))
                alert.addAction(UIAlertAction(title: presentationData.strings.Common_Done, style: .default, handler: { [weak alert] _ in
                    let text = (alert?.textFields?.first?.text ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
                    AstraHaptics.toggle()
                    AstraGramSettings.update { $0.chatListTitle = String(text.prefix(32)) }
                }))
                alert.astraFollowTheme(context)
                presentNativeControllerImpl?(alert)
            case .ghostExceptions, .onlineAlerts:
                let isAlerts = kind == .onlineAlerts
                let current = isAlerts ? AstraGramSettings.current.onlineAlertPeerIds : AstraGramSettings.current.ghostExceptions
                let controller = context.sharedContext.makeContactMultiselectionController(ContactMultiselectionControllerParams(context: context, mode: .chatSelection(ContactMultiselectionControllerMode.ChatSelection(
                    title: isAlerts ? strings.onlineAlerts : strings.ghostExceptions,
                    searchPlaceholder: presentationData.strings.Common_Search,
                    selectedChats: Set(current.filter { !AstraHiddenChats.isConcealed($0) }.map { EnginePeer.Id($0) }),
                    additionalCategories: nil,
                    chatListFilters: nil,
                    onlyUsers: isAlerts,
                    disableChannels: true,
                    disableBots: true
                )), alwaysEnabled: true))
                // Opened over the settings, as Telegram opens its own chat pickers: the cross closes it, and the check mark
                // works with nobody picked, so the list can be emptied.
                controller.navigationPresentation = .modal
                let _ = (controller.result
                |> take(1)
                |> deliverOnMainQueue).start(next: { [weak controller] result in
                    if case let .result(peerIds, _) = result {
                        // Not shown in the picker, so still chosen.
                        var ids: [Int64] = current.filter { AstraHiddenChats.isConcealed($0) }
                        for peerId in peerIds {
                            if case let .peer(id) = peerId, id != context.account.peerId {
                                ids.append(id.toInt64())
                            }
                        }
                        AstraGramSettings.update { settings in
                            if isAlerts {
                                settings.onlineAlertPeerIds = ids
                            } else {
                                settings.ghostExceptions = ids
                            }
                        }
                    }
                    if case .result = result {
                        controller?.dismiss()
                    }
                })
                pushControllerImpl?(controller)
            case .ghostSchedule:
                let settings = AstraGramSettings.current
                let presets: [(Int, Int)] = [(23 * 60, 8 * 60), (22 * 60, 7 * 60), (0, 7 * 60), (1 * 60, 9 * 60), (9 * 60, 18 * 60)]
                let actionSheet = ActionSheetController(presentationData: presentationData)
                var items: [ActionSheetItem] = [ActionSheetTextItem(title: strings.ghostScheduleHint)]
                for (start, end) in presets {
                    let title = "\(AstraGhostSchedule.format(minutes: start))–\(AstraGhostSchedule.format(minutes: end))"
                    let selected = settings.ghostScheduleEnabled && settings.ghostScheduleStart == start && settings.ghostScheduleEnd == end
                    items.append(ActionSheetButtonItem(title: selected ? "✓ " + title : title, color: .accent, action: { [weak actionSheet] in
                        actionSheet?.dismissAnimated()
                        AstraHaptics.toggle()
                        AstraGramSettings.update { value in
                            value.ghostScheduleEnabled = true
                            value.ghostScheduleStart = start
                            value.ghostScheduleEnd = end
                        }
                        AstraGhostSchedule.check()
                    }))
                }
                items.append(ActionSheetButtonItem(title: settings.ghostScheduleEnabled ? strings.valueOff : "✓ " + strings.valueOff, color: .accent, action: { [weak actionSheet] in
                    actionSheet?.dismissAnimated()
                    AstraHaptics.toggle()
                    AstraGramSettings.update { $0.ghostScheduleEnabled = false }
                    AstraGhostSchedule.check()
                }))
                actionSheet.setItemGroups([ActionSheetItemGroup(items: items), ActionSheetItemGroup(items: [
                    ActionSheetButtonItem(title: presentationData.strings.Common_Cancel, color: .accent, font: .bold, action: { [weak actionSheet] in
                        actionSheet?.dismissAnimated()
                    })
                ])])
                presentControllerImpl?(actionSheet)
            case .activityStats:
                let accountKey = "\(context.account.peerId.toInt64())"
                let resultController = AstraTextResultController(title: strings.activityStats, isRussian: strings.isRussian, load: { completion in
                    completion(.success(astraActivityStatsText(strings: strings, accountKey: accountKey)))
                })
                presentNativeControllerImpl?(resultController.wrapped())
            case .restoreViewOnce:
                let _ = (AstraViewOnceRestore.restore(account: context.account)
                |> deliverOnMainQueue).startStandalone(next: { result in
                    if result.restored > 0 {
                        AstraHaptics.success()
                    } else {
                        AstraHaptics.warning()
                    }
                    presentControllerImpl?(UndoOverlayController(presentationData: presentationData, content: .info(title: nil, text: strings.restoreViewOnceDone(result.restored), timeout: nil, customUndoText: nil), elevatedLayout: false, action: { _ in return false }))
                })
            case .keptMediaLimit:
                let current = AstraGramSettings.current.keptMediaLimitGB
                let setLimit: (Int) -> Void = { gigabytes in
                    AstraHaptics.toggle()
                    AstraGramSettings.update { $0.keptMediaLimitGB = gigabytes }
                }
                let actionSheet = ActionSheetController(presentationData: presentationData)
                var items: [ActionSheetItem] = [ActionSheetTextItem(title: strings.keptMediaLimitHint)]
                var presets = [1, 2, 5, 10, 20, 50]
                if current > 0 && !presets.contains(current) {
                    presets.append(current)
                    presets.sort()
                }
                for gigabytes in presets {
                    let title = strings.gigabytes(gigabytes)
                    items.append(ActionSheetButtonItem(title: gigabytes == current ? "✓ " + title : title, color: .accent, action: { [weak actionSheet] in
                        actionSheet?.dismissAnimated()
                        setLimit(gigabytes)
                    }))
                }
                items.append(ActionSheetButtonItem(title: strings.keptMediaCustom, color: .accent, action: { [weak actionSheet] in
                    actionSheet?.dismissAnimated()
                    let alert = UIAlertController(title: strings.keptMediaLimit, message: strings.keptMediaCustomHint, preferredStyle: .alert)
                    alert.addTextField { field in
                        field.keyboardType = .numberPad
                        field.placeholder = "10"
                        if current > 0 {
                            field.text = "\(current)"
                        }
                    }
                    alert.addAction(UIAlertAction(title: presentationData.strings.Common_Cancel, style: .cancel))
                    alert.addAction(UIAlertAction(title: presentationData.strings.Common_Done, style: .default, handler: { [weak alert] _ in
                        let text = (alert?.textFields?.first?.text ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
                        if let gigabytes = Int(text), gigabytes >= 1 {
                            setLimit(min(gigabytes, 1000))
                        }
                    }))
                    alert.astraFollowTheme(context)
                    presentNativeControllerImpl?(alert)
                }))
                let noLimitTitle = strings.keptMediaNoLimit
                items.append(ActionSheetButtonItem(title: current <= 0 ? "✓ " + noLimitTitle : noLimitTitle, color: .accent, action: { [weak actionSheet] in
                    actionSheet?.dismissAnimated()
                    setLimit(0)
                }))
                actionSheet.setItemGroups([ActionSheetItemGroup(items: items), ActionSheetItemGroup(items: [
                    ActionSheetButtonItem(title: presentationData.strings.Common_Cancel, color: .accent, font: .bold, action: { [weak actionSheet] in
                        actionSheet?.dismissAnimated()
                    })
                ])])
                presentControllerImpl?(actionSheet)
            case .videoSeek:
                let actionSheet = ActionSheetController(presentationData: presentationData)
                let current = AstraGramSettings.current.videoSeekSeconds
                actionSheet.setItemGroups([ActionSheetItemGroup(items: [ActionSheetTextItem(title: strings.videoSeek)] + [5, 10, 15, 30].map { seconds in
                    return ActionSheetButtonItem(title: seconds == current ? "✓ " + strings.seconds(seconds) : strings.seconds(seconds), color: .accent, action: { [weak actionSheet] in
                        actionSheet?.dismissAnimated()
                        AstraHaptics.toggle()
                        AstraGramSettings.update { $0.videoSeekSeconds = seconds }
                    })
                }), ActionSheetItemGroup(items: [
                    ActionSheetButtonItem(title: presentationData.strings.Common_Cancel, color: .accent, font: .bold, action: { [weak actionSheet] in
                        actionSheet?.dismissAnimated()
                    })
                ])])
                presentControllerImpl?(actionSheet)
            case .soundpad:
                presentNativeControllerImpl?(AstraSoundpadController(strings: presentationData.strings, isMuted: .single(false), ended: .never(), previewAudioSession: context.sharedContext.mediaManager.audioSession).wrapped())
            case .screenEffects:
                presentNativeControllerImpl?(AstraEffectsPickerController(isRussian: strings.isRussian))
            case .keyboards:
                presentNativeControllerImpl?(AstraKeyboardStoreController(isRussian: strings.isRussian))
            case .stickerSize:
                let actionSheet = ActionSheetController(presentationData: presentationData)
                let current = AstraGramSettings.current.stickerSizePercent
                actionSheet.setItemGroups([ActionSheetItemGroup(items: [ActionSheetTextItem(title: strings.stickerSize)] + [60, 80, 100, 120, 140].map { percent in
                    return ActionSheetButtonItem(title: percent == current ? "✓ \(percent)%" : "\(percent)%", color: .accent, action: { [weak actionSheet] in
                        actionSheet?.dismissAnimated()
                        AstraHaptics.toggle()
                        AstraGramSettings.update { $0.stickerSizePercent = percent }
                    })
                }), ActionSheetItemGroup(items: [
                    ActionSheetButtonItem(title: presentationData.strings.Common_Cancel, color: .accent, font: .bold, action: { [weak actionSheet] in
                        actionSheet?.dismissAnimated()
                    })
                ])])
                presentControllerImpl?(actionSheet)
            case .deletedMark:
                let actionSheet = ActionSheetController(presentationData: presentationData)
                let current = AstraGramSettings.current.deletedMark.trimmingCharacters(in: .whitespacesAndNewlines)
                let isCustom = !current.isEmpty && !AstraStrings.deletedMarkChoices.contains(current)
                var items: [ActionSheetItem] = [ActionSheetTextItem(title: strings.deletedMark)]
                for (index, mark) in AstraStrings.deletedMarkChoices.enumerated() {
                    let title = index == 0 ? "\(mark) (\(strings.deletedMarkDefault))" : mark
                    items.append(ActionSheetButtonItem(title: mark == current ? "✓ " + title : title, color: .accent, action: { [weak actionSheet] in
                        actionSheet?.dismissAnimated()
                        AstraHaptics.toggle()
                        AstraGramSettings.update { $0.deletedMark = mark }
                    }))
                }
                items.append(ActionSheetButtonItem(title: isCustom ? "✓ \(strings.deletedMarkCustom) \(current)" : strings.deletedMarkCustom, color: .accent, action: { [weak actionSheet] in
                    actionSheet?.dismissAnimated()
                    let alert = UIAlertController(title: strings.deletedMark, message: strings.deletedMarkHint, preferredStyle: .alert)
                    alert.addTextField { field in
                        // Only the user's own mark is offered for editing: a new one replaces a ready one.
                        field.text = isCustom ? current : ""
                        field.placeholder = current
                        field.clearButtonMode = .whileEditing
                    }
                    alert.addAction(UIAlertAction(title: presentationData.strings.Common_Cancel, style: .cancel))
                    alert.addAction(UIAlertAction(title: presentationData.strings.Common_Done, style: .default, handler: { [weak alert] _ in
                        let text = (alert?.textFields?.first?.text ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
                        guard !text.isEmpty else {
                            return
                        }
                        AstraHaptics.toggle()
                        AstraGramSettings.update { $0.deletedMark = String(text.prefix(24)) }
                    }))
                    alert.astraFollowTheme(context)
                    presentNativeControllerImpl?(alert)
                }))
                items.append(ActionSheetButtonItem(title: current.isEmpty ? "✓ " + strings.deletedMarkNone : strings.deletedMarkNone, color: .accent, action: { [weak actionSheet] in
                    actionSheet?.dismissAnimated()
                    AstraHaptics.toggle()
                    AstraGramSettings.update { $0.deletedMark = "" }
                }))
                actionSheet.setItemGroups([ActionSheetItemGroup(items: items), ActionSheetItemGroup(items: [
                    ActionSheetButtonItem(title: presentationData.strings.Common_Cancel, color: .accent, font: .bold, action: { [weak actionSheet] in
                        actionSheet?.dismissAnimated()
                    })
                ])])
                presentControllerImpl?(actionSheet)
            case .voiceEffect:
                let actionSheet = ActionSheetController(presentationData: presentationData)
                let current = AstraGramSettings.current.voiceEffect
                actionSheet.setItemGroups([ActionSheetItemGroup(items: [ActionSheetTextItem(title: strings.voiceEffect)] + strings.voiceEffectNames.enumerated().map { index, name in
                    return ActionSheetButtonItem(title: index == current ? "✓ " + name : name, color: .accent, action: { [weak actionSheet] in
                        actionSheet?.dismissAnimated()
                        AstraHaptics.toggle()
                        AstraGramSettings.update { $0.voiceEffect = index }
                    })
                }), ActionSheetItemGroup(items: [
                    ActionSheetButtonItem(title: presentationData.strings.Common_Cancel, color: .accent, font: .bold, action: { [weak actionSheet] in
                        actionSheet?.dismissAnimated()
                    })
                ])])
                presentControllerImpl?(actionSheet)
            case .doubleTapAction:
                let actionSheet = ActionSheetController(presentationData: presentationData)
                let current = AstraGramSettings.current.doubleTapAction
                actionSheet.setItemGroups([ActionSheetItemGroup(items: [ActionSheetTextItem(title: strings.doubleTapAction)] + strings.doubleTapActionNames.enumerated().map { index, name in
                    return ActionSheetButtonItem(title: index == current ? "✓ " + name : name, color: .accent, action: { [weak actionSheet] in
                        actionSheet?.dismissAnimated()
                        AstraHaptics.toggle()
                        AstraGramSettings.update { $0.doubleTapAction = index }
                    })
                }), ActionSheetItemGroup(items: [
                    ActionSheetButtonItem(title: presentationData.strings.Common_Cancel, color: .accent, font: .bold, action: { [weak actionSheet] in
                        actionSheet?.dismissAnimated()
                    })
                ])])
                presentControllerImpl?(actionSheet)
            case .securityCheck:
                let resultController = AstraTextResultController(title: strings.securityCheck, isRussian: strings.isRussian, load: { completion in
                    astraSecurityReport(context: context, isRussian: strings.isRussian, completion: { text in
                        completion(.success(text))
                    })
                })
                presentNativeControllerImpl?(resultController.wrapped())
            case .telegramPrivacy:
                pushControllerImpl?(context.sharedContext.makePrivacyAndSecurityController(context: context))
            case .lockedChats:
                // Whoever holds the unlocked phone must not be able to take the lock off: the list opens after Face ID.
                AstraBiometrics.authenticate(reason: strings.lockedChatsReason, completion: { success in
                    guard success else {
                        return
                    }
                    let selected = Set(AstraGramSettings.current.lockedChats.filter { !AstraHiddenChats.isConcealed($0) }.map { EnginePeer.Id($0) })
                    let controller = context.sharedContext.makeContactMultiselectionController(ContactMultiselectionControllerParams(context: context, mode: .chatSelection(ContactMultiselectionControllerMode.ChatSelection(
                        title: strings.lockedChats,
                        searchPlaceholder: presentationData.strings.Common_Search,
                        selectedChats: selected,
                        additionalCategories: nil,
                        chatListFilters: nil,
                        onlyUsers: false,
                        disableChannels: false,
                        disableBots: false
                    )), alwaysEnabled: true))
                    // Opened over the settings, as Telegram opens its own chat pickers: the cross closes it, and the check mark
                    // works with nobody picked, so the list can be emptied.
                    controller.navigationPresentation = .modal
                    let _ = (controller.result
                    |> take(1)
                    |> deliverOnMainQueue).start(next: { [weak controller] result in
                        if case let .result(peerIds, _) = result {
                            // Not shown in the picker, so still locked.
                            var ids: [Int64] = AstraGramSettings.current.lockedChats.filter { AstraHiddenChats.isConcealed($0) }
                            for peerId in peerIds {
                                if case let .peer(id) = peerId {
                                    ids.append(id.toInt64())
                                }
                            }
                            AstraGramSettings.update { $0.lockedChats = ids }
                        }
                        if case .result = result {
                            controller?.dismiss()
                        }
                    })
                    pushControllerImpl?(controller)
                })
            case .hiddenChats:
                // Hidden chats leave the list for good until this screen is opened: it asks for Face ID first.
                guard AstraBiometrics.isAvailable else {
                    presentControllerImpl?(textAlertController(context: context, title: strings.hiddenChats, text: strings.hiddenChatsNeedsPasscode, actions: [
                        TextAlertAction(type: .defaultAction, title: presentationData.strings.Common_OK, action: {})
                    ]))
                    return
                }
                AstraBiometrics.authenticate(reason: strings.hiddenChatsReason, requireDeviceOwner: true, completion: { success in
                    guard success else {
                        return
                    }
                    AstraChatLock.hiddenListUnlocked = true
                    pushControllerImpl?(astraHiddenChatsController(context: context))
                })
            case .secondPasscode:
                astraOpenSecondPasscode(context: context, push: { c in
                    pushControllerImpl?(c)
                }, present: { c in
                    presentControllerImpl?(c)
                })
            case .restartApp:
                AstraAppRestart.perform(title: strings.restartNotificationTitle, text: strings.restartNotificationText, confirmWithoutNotification: { close in
                    presentControllerImpl?(textAlertController(context: context, title: strings.restartApp, text: strings.restartWithoutNotification, actions: [
                        TextAlertAction(type: .genericAction, title: presentationData.strings.Common_Cancel, action: {}),
                        TextAlertAction(type: .defaultAction, title: strings.restartClose, action: close)
                    ]))
                })
            case .pinHistory:
                pushControllerImpl?(astraPinHistoryController(context: context))
            case .hiddenMenus:
                pushControllerImpl?(astraHiddenMenusController(context: context))
            case .streaks:
                pushControllerImpl?(astraStreaksListController(context: context))
            case .plus:
                pushControllerImpl?(astraPlusController(context: context))
            case .askChats:
                pushControllerImpl?(astraAskController(context: context))
            case .giftShop:
                astraOpenGiftShop(context: context)
            case .money:
                pushControllerImpl?(astraMoneyController(context: context))
            case .feedback:
                astraOpenFeedback(context: context, idea: false)
            case .donate:
                astraOpenDonation(context: context, navigationController: navigationControllerImpl?())
            case .shareApp:
                // The user picks where it goes in the system share sheet; nothing is sent on its own.
                guard let controller = topNativeControllerImpl?(), let url = URL(string: AstraLinks.installPage(russian: strings.isRussian)) else {
                    return
                }
                let activityController = UIActivityViewController(activityItems: [strings.shareAppText, url], applicationActivities: nil)
                activityController.popoverPresentationController?.sourceView = controller.view
                activityController.popoverPresentationController?.sourceRect = CGRect(x: controller.view.bounds.midX, y: controller.view.bounds.midY, width: 1.0, height: 1.0)
                controller.present(activityController, animated: true)
            case .newsChannel:
                context.sharedContext.openExternalUrl(context: context, urlContext: .generic, url: AstraLinks.newsChannel, forceExternal: false, presentationData: presentationData, navigationController: navigationControllerImpl?(), dismissInput: {})
            case .clearBadge:
                AstraBadgeSync.clearName(context: context, completion: { removed in
                    let text = removed ? strings.astraBadgeCleared : strings.astraBadgeNothing
                    presentControllerImpl?(UndoOverlayController(presentationData: presentationData, content: .info(title: nil, text: text, timeout: nil, customUndoText: nil), elevatedLayout: false, action: { _ in return false }))
                })
            case .transferSend:
                AstraDeviceTransferUI.send(context: context)
            case .transferTake:
                AstraDeviceTransferUI.receive(context: context)
            case .backupExport:
                guard let data = AstraBackup.exportData() else {
                    return
                }
                let url = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent("AstraGram-backup.json")
                try? data.write(to: url)
                let activityController = UIActivityViewController(activityItems: [url], applicationActivities: nil)
                activityController.completionWithItemsHandler = { _, _, _, _ in
                    try? FileManager.default.removeItem(at: url)
                }
                presentNativeControllerImpl?(activityController)
            case .backupImport:
                let picker = UIDocumentPickerViewController(forOpeningContentTypes: [UTType.json, UTType.item], asCopy: true)
                let delegate = AstraBackupPickerDelegate(completion: { url in
                    guard let url = url else {
                        return
                    }
                    guard let data = try? Data(contentsOf: url), AstraBackup.isBackup(data) else {
                        AstraHaptics.warning()
                        astraToast(context: context, strings.backupInvalid)
                        return
                    }
                    astraConfirm(context: context, title: strings.backupImport, text: strings.backupImportConfirm, action: strings.backupImportAction, confirmed: {
                        astraToast(context: context, AstraBackup.importData(data) ? strings.backupDone : strings.backupInvalid)
                    })
                })
                AstraBackupPickerDelegate.current = delegate
                picker.delegate = delegate
                presentNativeControllerImpl?(picker)
            default:
                break
            }
        },
        openPage: { page in
            pushControllerImpl?(astraGramSettingsController(context: context, page: page, makeLinked: makeLinked))
        }
    )
    arguments.openPrivacyPolicy = {
        pushControllerImpl?(astraPrivacyPolicyController(context: context))
    }
    arguments.showDescription = { title, text in
        let presentationData = context.sharedContext.currentPresentationData.with { $0 }
        presentControllerImpl?(textAlertController(context: context, title: title, text: text, actions: [
            TextAlertAction(type: .defaultAction, title: presentationData.strings.Common_OK, action: {})
        ]))
    }

    let statistics: Signal<AstraMessageStoreStatistics?, NoError> = .single(nil) |> then(store.statistics(exceptPeerIds: astraConcealedPeerIds()) |> map(Optional.init))

    let notificationsDenied: Signal<Bool, NoError> = page == .notifications ? astraNotificationsDenied() : .single(false)

    // The plugin list is part of the state, so the Plugins row's counter follows installs and switches made on the
    // Plugins screen.
    let signal = combineLatest(queue: .mainQueue(),
        context.sharedContext.presentationData,
        AstraGramSettings.signal,
        statistics,
        AstraPluginManager.shared.plugins,
        combineLatest(AstraHiddenChats.changes, AstraHiddenChats.listedChanges, AstraBookmarks.signal, .single(Void()) |> then(PasscodeCredentialStore.shared.changes), Signal<Void, NoError>.single(Void()) |> then(AstraOwnProfile.changes)),
        hiddenMessageCount.get(),
        combineLatest(notificationsDenied, isCheckingUpdates.get(), context.sharedContext.accountManager.sharedData(keys: [ApplicationSpecificSharedDataKeys.experimentalUISettings]))
    )
    |> map { presentationData, settings, statistics, _, _, _, status -> (ItemListControllerState, (ItemListNodeState, Any)) in
        let strings = AstraStrings(presentationData.strings)
        let title: String
        switch page {
        case .root:
            title = strings.title
        case .ghost:
            title = strings.pageGhost
        case .history:
            title = strings.pageHistory
        case .privacy:
            title = strings.pagePrivacy
        case .security:
            title = strings.pageSecurity
        case .appearance:
            title = strings.pageAppearance
        case .chats:
            title = strings.pageChats
        case .notifications:
            title = strings.pageNotifications
        case .tools:
            title = strings.pageTools
        case .about:
            title = strings.pageAbout
        }
        let controllerState = ItemListControllerState(presentationData: ItemListPresentationData(presentationData), title: .text(title), leftNavigationButton: nil, rightNavigationButton: nil, backNavigationButton: ItemListBackButton(title: presentationData.strings.Common_Back))
        let entries = astraGramSettingsEntries(page: page, strings: strings, settings: settings, statistics: statistics, offersPlus: AstraStreakBot.isAvailable && AstraPlus.isOffered(accountPeerId: context.account.peerId), balance: AstraOwnProfile.values(accountPeerId: context.account.peerId).wallet, notificationsDenied: status.0, isCheckingUpdates: status.1, newProfile: (status.2.entries[ApplicationSpecificSharedDataKeys.experimentalUISettings]?.get(ExperimentalUISettings.self) ?? ExperimentalUISettings.defaultSettings).profileV2)
        var initialScrollToItem: ListViewScrollToItem?
        if let focusedRow, !didFocus, let index = entries.firstIndex(where: { $0.stableId == focusedRow }) {
            focusedIndex = index
            initialScrollToItem = ListViewScrollToItem(index: index, position: .center(.top), animated: false, curve: .Default(duration: 0.0), directionHint: .Down)
        }
        let listState = ItemListNodeState(presentationData: ItemListPresentationData(presentationData), entries: entries, style: .blocks, initialScrollToItem: initialScrollToItem, animateChanges: true)
        return (controllerState, (listState, arguments))
    }

    let controller = ItemListController(context: context, state: signal)
    if focusedRow != nil {
        controller.afterTransactionCompleted = { [weak controller] in
            guard !didFocus, let focusedIndex else {
                return
            }
            controller?.forEachItemNode { itemNode in
                if itemNode.index == focusedIndex, let itemNode = itemNode as? ItemListItemNode {
                    didFocus = true
                    itemNode.displayHighlight()
                }
            }
        }
    }
    pushControllerImpl = { [weak controller] c in
        (controller?.navigationController as? NavigationController)?.pushViewController(c)
    }
    navigationControllerImpl = { [weak controller] in
        return controller?.navigationController as? NavigationController
    }
    presentControllerImpl = { [weak controller] c in
        controller?.present(c, in: .window(.root))
    }
    presentNativeControllerImpl = { [weak controller] c in
        var presenter = controller?.view.window?.rootViewController
        while let presented = presenter?.presentedViewController {
            presenter = presented
        }
        // On iPad the share sheet is a popover: without an anchor UIKit raises an exception when it is presented.
        if let presenterView = presenter?.view, let popover = c.popoverPresentationController, popover.sourceView == nil {
            popover.sourceView = presenterView
            popover.sourceRect = CGRect(x: presenterView.bounds.midX, y: presenterView.bounds.midY, width: 1.0, height: 1.0)
            popover.permittedArrowDirections = []
        }
        presenter?.present(c, animated: true)
    }
    topNativeControllerImpl = { [weak controller] in
        var presenter = controller?.view.window?.rootViewController
        while let presented = presenter?.presentedViewController {
            presenter = presented
        }
        return presenter
    }
    return controller
}

private final class AstraBackupPickerDelegate: NSObject, UIDocumentPickerDelegate {
    static var current: AstraBackupPickerDelegate?
    let completion: (URL?) -> Void

    init(completion: @escaping (URL?) -> Void) {
        self.completion = completion
    }

    func documentPicker(_ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) {
        self.completion(urls.first)
        AstraBackupPickerDelegate.current = nil
    }

    func documentPickerWasCancelled(_ controller: UIDocumentPickerViewController) {
        AstraBackupPickerDelegate.current = nil
    }
}


/// The user's own activity of the last 7 days, as text: time AstraGram was open and messages sent (this account and all
/// accounts of this device). Counted on this device only.
private func astraActivityStatsText(strings: AstraStrings, accountKey: String) -> String {
    let days = AstraActivityStats.days()
    let calendar = Calendar.current
    let formatter = DateFormatter()
    formatter.locale = Locale(identifier: strings.isRussian ? "ru_RU" : "en_US")
    formatter.setLocalizedDateFormatFromTemplate("EEEEdMMMM")
    func duration(_ seconds: Double) -> String {
        let minutes = Int(seconds / 60.0)
        let hours = minutes / 60
        if hours > 0 {
            return strings.isRussian ? "\(hours) ч \(minutes % 60) мин" : "\(hours) h \(minutes % 60) min"
        }
        return strings.isRussian ? "\(minutes) мин" : "\(minutes) min"
    }
    var lines: [String] = []
    var totalSeconds = 0.0
    var totalMine = 0
    var totalAll = 0
    for offset in 0 ..< 7 {
        guard let date = calendar.date(byAdding: .day, value: -offset, to: Date()) else {
            continue
        }
        let day = days[AstraActivityStats.dayKey(date)] ?? AstraActivityStats.Day()
        let mine = day.sent[accountKey] ?? 0
        let all = day.sent.values.reduce(0, +)
        totalSeconds += day.openSeconds
        totalMine += mine
        totalAll += all
        let sent = all != mine ? (strings.isRussian ? "\(mine) (всех аккаунтов: \(all))" : "\(mine) (all accounts: \(all))") : "\(mine)"
        lines.append(strings.isRussian ? "\(formatter.string(from: date))\nВ AstraGram: \(duration(day.openSeconds)) · отправлено: \(sent)" : "\(formatter.string(from: date))\nIn AstraGram: \(duration(day.openSeconds)) · sent: \(sent)")
    }
    let header = strings.isRussian ? "За 7 дней: \(duration(totalSeconds)) в AstraGram, отправлено \(totalMine) с этого аккаунта (всего \(totalAll))." : "Last 7 days: \(duration(totalSeconds)) in AstraGram, \(totalMine) sent from this account (\(totalAll) in all)."
    let note = strings.isRussian ? "Считается только на этом устройстве и никуда не отправляется." : "Counted on this device only and never sent anywhere."
    return ([header, ""] + lines + ["", note]).joined(separator: "\n\n").replacingOccurrences(of: "\n\n\n\n", with: "\n\n")
}
