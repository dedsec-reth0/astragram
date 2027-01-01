import Foundation
import UIKit
import UniformTypeIdentifiers
import Display
import SwiftSignalKit
import TelegramCore
import TelegramPresentationData
import ItemListUI
import PresentationDataUtils
import AccountContext
import UndoUI

// MARK: - A list of strings (templates, keyword alerts)

private final class AstraStringListArguments {
    let updateDraft: (String) -> Void
    let add: () -> Void
    let select: (Int) -> Void

    init(updateDraft: @escaping (String) -> Void, add: @escaping () -> Void, select: @escaping (Int) -> Void) {
        self.updateDraft = updateDraft
        self.add = add
        self.select = select
    }
}

private enum AstraStringListEntry: ItemListNodeEntry {
    case draft(String, String)
    case add(String, Bool)
    case value(index: Int, text: String)
    case footer(String)

    var section: ItemListSectionId {
        switch self {
        case .draft, .add:
            return 0
        case .value, .footer:
            return 1
        }
    }

    var stableId: Int {
        switch self {
        case .draft: return 0
        case .add: return 1
        case let .value(index, _): return 100 + index
        case .footer: return 1000000
        }
    }

    static func <(lhs: AstraStringListEntry, rhs: AstraStringListEntry) -> Bool {
        return lhs.stableId < rhs.stableId
    }

    func item(presentationData: ItemListPresentationData, arguments: Any) -> ListViewItem {
        let arguments = arguments as! AstraStringListArguments
        switch self {
        case let .draft(text, placeholder):
            return ItemListSingleLineInputItem(presentationData: presentationData, systemStyle: .glass, title: NSAttributedString(), text: text, placeholder: placeholder, type: .regular(capitalization: false, autocorrection: false), returnKeyType: .done, sectionId: self.section, textUpdated: { text in
                arguments.updateDraft(text)
            }, action: {
                arguments.add()
            })
        case let .add(title, enabled):
            return ItemListActionItem(presentationData: presentationData, systemStyle: .glass, title: title, kind: enabled ? .generic : .disabled, alignment: .natural, sectionId: self.section, style: .blocks, action: {
                arguments.add()
            })
        case let .value(index, text):
            return ItemListDisclosureItem(presentationData: presentationData, systemStyle: .glass, title: text, label: "", sectionId: self.section, style: .blocks, disclosureStyle: .none, action: {
                arguments.select(index)
            })
        case let .footer(text):
            return ItemListTextItem(presentationData: presentationData, text: .plain(text), sectionId: self.section)
        }
    }
}

/// Edits a list of strings in the AstraGram settings (message templates, keyword alerts).
public func astraStringListController(context: AccountContext, title: String, placeholder: String, footer: String, keyPath: WritableKeyPath<AstraGramSettingsValues, [String]>, validate: @escaping (String) -> Bool = { _ in true }, invalidText: String? = nil) -> ViewController {
    var presentControllerImpl: ((ViewController) -> Void)?
    let draft = ValuePromise<String>("", ignoreRepeated: true)
    let draftValue = Atomic<String>(value: "")

    let arguments = AstraStringListArguments(
        updateDraft: { text in
            let _ = draftValue.swap(text)
            draft.set(text)
        },
        add: {
            let text = draftValue.with { $0 }.trimmingCharacters(in: .whitespacesAndNewlines)
            if text.isEmpty {
                return
            }
            if !validate(text) {
                AstraHaptics.warning()
                if let invalidText {
                    astraToast(context: context, invalidText)
                }
                return
            }
            AstraGramSettings.update { settings in
                if !settings[keyPath: keyPath].contains(text) {
                    settings[keyPath: keyPath].append(text)
                }
            }
            AstraHaptics.success()
            let _ = draftValue.swap("")
            draft.set("")
        },
        select: { index in
            let presentationData = context.sharedContext.currentPresentationData.with { $0 }
            let actionSheet = ActionSheetController(presentationData: presentationData)
            actionSheet.setItemGroups([ActionSheetItemGroup(items: [
                ActionSheetButtonItem(title: presentationData.strings.Common_Delete, color: .destructive, action: { [weak actionSheet] in
                    actionSheet?.dismissAnimated()
                    AstraGramSettings.update { settings in
                        if index >= 0 && index < settings[keyPath: keyPath].count {
                            settings[keyPath: keyPath].remove(at: index)
                        }
                    }
                })
            ]), ActionSheetItemGroup(items: [
                ActionSheetButtonItem(title: presentationData.strings.Common_Cancel, color: .accent, font: .bold, action: { [weak actionSheet] in
                    actionSheet?.dismissAnimated()
                })
            ])])
            presentControllerImpl?(actionSheet)
        }
    )

    let signal = combineLatest(queue: .mainQueue(), context.sharedContext.presentationData, AstraGramSettings.signal, draft.get())
    |> map { presentationData, settings, draftText -> (ItemListControllerState, (ItemListNodeState, Any)) in
        let strings = AstraStrings(presentationData.strings)
        var entries: [AstraStringListEntry] = []
        entries.append(.draft(draftText, placeholder))
        entries.append(.add(strings.listAdd, !draftText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty))
        for (index, item) in settings[keyPath: keyPath].enumerated() {
            entries.append(.value(index: index, text: item))
        }
        entries.append(.footer(footer))
        let controllerState = ItemListControllerState(presentationData: ItemListPresentationData(presentationData), title: .text(title), leftNavigationButton: nil, rightNavigationButton: nil, backNavigationButton: ItemListBackButton(title: presentationData.strings.Common_Back))
        let listState = ItemListNodeState(presentationData: ItemListPresentationData(presentationData), entries: entries, style: .blocks, animateChanges: true)
        return (controllerState, (listState, arguments))
    }

    let controller = ItemListController(context: context, state: signal)
    presentControllerImpl = { [weak controller] c in
        controller?.present(c, in: .window(.root))
    }
    return controller
}

// MARK: - AI settings

private final class AstraAIArguments {
    let update: ((inout AstraGramSettingsValues) -> Void) -> Void
    let test: () -> Void

    init(update: @escaping ((inout AstraGramSettingsValues) -> Void) -> Void, test: @escaping () -> Void) {
        self.update = update
        self.test = test
    }
}

private enum AstraAIEntry: ItemListNodeEntry {
    case header(String)
    case endpoint(String, String)
    case apiKey(String, String)
    case model(String, String)
    case test(String, Bool)
    case footer(String)

    var section: ItemListSectionId {
        switch self {
        case .header, .endpoint, .apiKey, .model:
            return 0
        case .test, .footer:
            return 1
        }
    }

    var stableId: Int {
        switch self {
        case .header: return 0
        case .endpoint: return 1
        case .apiKey: return 2
        case .model: return 3
        case .test: return 4
        case .footer: return 5
        }
    }

    static func <(lhs: AstraAIEntry, rhs: AstraAIEntry) -> Bool {
        return lhs.stableId < rhs.stableId
    }

    func item(presentationData: ItemListPresentationData, arguments: Any) -> ListViewItem {
        let arguments = arguments as! AstraAIArguments
        switch self {
        case let .header(text):
            return ItemListSectionHeaderItem(presentationData: presentationData, text: text, sectionId: self.section)
        case let .endpoint(title, value):
            return ItemListSingleLineInputItem(presentationData: presentationData, systemStyle: .glass, title: NSAttributedString(string: title, textColor: presentationData.theme.list.itemPrimaryTextColor), text: value, placeholder: "https://api.openai.com/v1", type: .regular(capitalization: false, autocorrection: false), spacing: 16.0, sectionId: self.section, textUpdated: { text in
                arguments.update { $0.aiEndpoint = text }
            }, action: {})
        case let .apiKey(title, value):
            return ItemListSingleLineInputItem(presentationData: presentationData, systemStyle: .glass, title: NSAttributedString(string: title, textColor: presentationData.theme.list.itemPrimaryTextColor), text: value, placeholder: "sk-…", type: .password, spacing: 16.0, sectionId: self.section, textUpdated: { text in
                arguments.update { $0.aiApiKey = text }
            }, action: {})
        case let .model(title, value):
            return ItemListSingleLineInputItem(presentationData: presentationData, systemStyle: .glass, title: NSAttributedString(string: title, textColor: presentationData.theme.list.itemPrimaryTextColor), text: value, placeholder: "gpt-4o-mini", type: .regular(capitalization: false, autocorrection: false), spacing: 16.0, sectionId: self.section, textUpdated: { text in
                arguments.update { $0.aiModel = text }
            }, action: {})
        case let .test(title, isEnabled):
            return ItemListActionItem(presentationData: presentationData, systemStyle: .glass, title: title, kind: isEnabled ? .generic : .disabled, alignment: .natural, sectionId: self.section, style: .blocks, action: {
                arguments.test()
            })
        case let .footer(text):
            return ItemListTextItem(presentationData: presentationData, text: .plain(text), sectionId: self.section)
        }
    }
}

/// AstraGram → AI: the API used by the AI actions in the message menu.
public func astraAIController(context: AccountContext) -> ViewController {
    var presentControllerImpl: ((ViewController) -> Void)?
    let isTesting = ValuePromise<Bool>(false, ignoreRepeated: true)
    let isTestingValue = Atomic<Bool>(value: false)
    let arguments = AstraAIArguments(update: { f in
        AstraGramSettings.update(f)
    }, test: {
        if isTestingValue.swap(true) {
            return
        }
        isTesting.set(true)
        let presentationData = context.sharedContext.currentPresentationData.with { $0 }
        let strings = AstraStrings(presentationData.strings)
        AstraAI.complete(system: "You are a test. Answer with one short sentence.", user: strings.isRussian ? "Скажи, что всё работает." : "Say that everything works.", completion: { result in
            let _ = isTestingValue.swap(false)
            isTesting.set(false)
            let text: String
            switch result {
            case let .success(answer):
                text = answer
            case let .failure(error):
                text = AstraAI.describe(error, isRussian: strings.isRussian)
            }
            presentControllerImpl?(textAlertController(context: context, title: nil, text: text, actions: [TextAlertAction(type: .defaultAction, title: presentationData.strings.Common_OK, action: {})]))
        })
    })

    let signal = combineLatest(queue: .mainQueue(), context.sharedContext.presentationData, AstraGramSettings.signal |> map { settings -> [String] in
        return [settings.aiEndpoint, settings.aiApiKey, settings.aiModel]
    } |> distinctUntilChanged, isTesting.get())
    |> map { presentationData, values, isTesting -> (ItemListControllerState, (ItemListNodeState, Any)) in
        let strings = AstraStrings(presentationData.strings)
        let entries: [AstraAIEntry] = [
            .header(strings.aiHeader),
            .endpoint("URL", values[0]),
            .apiKey(strings.aiKey, values[1]),
            .model(strings.aiModel, values[2]),
            .test(isTesting ? strings.aiTesting : strings.aiTest, !isTesting),
            .footer(strings.aiFooter)
        ]
        let controllerState = ItemListControllerState(presentationData: ItemListPresentationData(presentationData), title: .text("AI"), leftNavigationButton: nil, rightNavigationButton: nil, backNavigationButton: ItemListBackButton(title: presentationData.strings.Common_Back))
        let listState = ItemListNodeState(presentationData: ItemListPresentationData(presentationData), entries: entries, style: .blocks, animateChanges: false)
        return (controllerState, (listState, arguments))
    }

    let controller = ItemListController(context: context, state: signal)
    presentControllerImpl = { [weak controller] c in
        controller?.present(c, in: .window(.root))
    }
    return controller
}

// MARK: - Bookmarks

private final class AstraBookmarksArguments {
    let select: (AstraBookmark) -> Void
    let move: () -> Void
    let clear: () -> Void

    init(select: @escaping (AstraBookmark) -> Void, move: @escaping () -> Void, clear: @escaping () -> Void) {
        self.select = select
        self.move = move
        self.clear = clear
    }
}

private enum AstraBookmarksEntry: ItemListNodeEntry {
    case bookmark(index: Int, AstraBookmark, String)
    case empty(String)
    case move(String, Bool)
    case moveFooter(String)
    case clear(String)

    var section: ItemListSectionId {
        switch self {
        case .move, .moveFooter:
            return 0
        case .bookmark, .empty:
            return 1
        case .clear:
            return 2
        }
    }

    var stableId: Int {
        switch self {
        case let .bookmark(index, _, _): return 10 + index
        case .move: return 0
        case .moveFooter: return 1
        case .empty: return 2
        case .clear: return 1000000
        }
    }

    static func <(lhs: AstraBookmarksEntry, rhs: AstraBookmarksEntry) -> Bool {
        return lhs.stableId < rhs.stableId
    }

    func item(presentationData: ItemListPresentationData, arguments: Any) -> ListViewItem {
        let arguments = arguments as! AstraBookmarksArguments
        switch self {
        case let .bookmark(_, bookmark, dateText):
            let preview = bookmark.text.isEmpty ? (presentationData.strings.baseLanguageCode.astraUsesRussianTexts ? "Медиа" : "Media") : String(bookmark.text.prefix(80)).replacingOccurrences(of: "\n", with: " ")
            return ItemListDisclosureItem(presentationData: presentationData, systemStyle: .glass, title: preview, label: bookmark.chatTitle + " · " + dateText, labelStyle: .detailText, sectionId: self.section, style: .blocks, action: {
                arguments.select(bookmark)
            })
        case let .empty(text):
            return ItemListTextItem(presentationData: presentationData, text: .plain(text), sectionId: self.section)
        case let .move(title, isEnabled):
            return ItemListActionItem(presentationData: presentationData, systemStyle: .glass, title: title, kind: isEnabled ? .generic : .disabled, alignment: .natural, sectionId: self.section, style: .blocks, action: {
                arguments.move()
            })
        case let .moveFooter(text):
            return ItemListTextItem(presentationData: presentationData, text: .plain(text), sectionId: self.section)
        case let .clear(title):
            return ItemListActionItem(presentationData: presentationData, systemStyle: .glass, title: title, kind: .destructive, alignment: .natural, sectionId: self.section, style: .blocks, action: {
                arguments.clear()
            })
        }
    }
}

/// AstraGram → Bookmarks: messages bookmarked on this device in earlier versions, to be moved to Saved Messages.
public func astraBookmarksController(context: AccountContext) -> ViewController {
    var presentControllerImpl: ((ViewController) -> Void)?
    var navigationControllerImpl: (() -> NavigationController?)?
    let isMoving = ValuePromise<Bool>(false, ignoreRepeated: true)
    let isMovingValue = Atomic<Bool>(value: false)

    let open: (AstraBookmark) -> Void = { bookmark in
        let _ = (context.engine.data.get(TelegramEngine.EngineData.Item.Peer.Peer(id: bookmark.engineMessageId.peerId))
        |> deliverOnMainQueue).start(next: { peer in
            guard let peer = peer, let navigationController = navigationControllerImpl?() else {
                return
            }
            context.sharedContext.navigateToChatController(NavigateToChatControllerParams(navigationController: navigationController, context: context, chatLocation: .peer(peer), subject: .message(id: .id(bookmark.engineMessageId), highlight: ChatControllerSubject.MessageHighlight(quote: nil), timecode: nil, setupReply: false), keepStack: .always))
        })
    }

    let arguments = AstraBookmarksArguments(select: { bookmark in
        let presentationData = context.sharedContext.currentPresentationData.with { $0 }
        let strings = AstraStrings(presentationData.strings)
        let actionSheet = ActionSheetController(presentationData: presentationData)
        actionSheet.setItemGroups([ActionSheetItemGroup(items: [
            ActionSheetButtonItem(title: strings.openInChat, color: .accent, action: { [weak actionSheet] in
                actionSheet?.dismissAnimated()
                open(bookmark)
            }),
            ActionSheetButtonItem(title: strings.bookmarkRemove, color: .destructive, action: { [weak actionSheet] in
                actionSheet?.dismissAnimated()
                AstraBookmarks.remove(id: bookmark.engineMessageId)
            })
        ]), ActionSheetItemGroup(items: [
            ActionSheetButtonItem(title: presentationData.strings.Common_Cancel, color: .accent, font: .bold, action: { [weak actionSheet] in
                actionSheet?.dismissAnimated()
            })
        ])])
        presentControllerImpl?(actionSheet)
    }, move: {
        if isMovingValue.swap(true) {
            return
        }
        isMoving.set(true)
        let _ = (AstraBookmarks.moveToSavedMessages(context: context, bookmarks: AstraBookmarks.all.filter { AstraChatLock.canShow($0.peerId) })
        |> deliverOnMainQueue).start(next: { result in
            let _ = isMovingValue.swap(false)
            isMoving.set(false)
            let presentationData = context.sharedContext.currentPresentationData.with { $0 }
            presentControllerImpl?(UndoOverlayController(presentationData: presentationData, content: .forward(savedMessages: result.moved != 0, text: AstraStrings(presentationData.strings).bookmarksMoved(result.moved, kept: result.kept)), elevatedLayout: false, action: { _ in return false }))
        })
    }, clear: {
        let presentationData = context.sharedContext.currentPresentationData.with { $0 }
        let strings = AstraStrings(presentationData.strings)
        presentControllerImpl?(textAlertController(context: context, title: nil, text: strings.bookmarksClearConfirm, actions: [
            TextAlertAction(type: .genericAction, title: presentationData.strings.Common_Cancel, action: {}),
            TextAlertAction(type: .destructiveAction, title: strings.bookmarksClear, action: {
                AstraBookmarks.replaceAll([])
            })
        ]))
    })

    let signal = combineLatest(queue: .mainQueue(), context.sharedContext.presentationData, AstraBookmarks.signal, isMoving.get())
    |> map { presentationData, bookmarks, isMoving -> (ItemListControllerState, (ItemListNodeState, Any)) in
        // AstraGram security: bookmarks from a chat locked with Face ID show once it is unlocked.
        let bookmarks = bookmarks.filter { AstraChatLock.canShow($0.peerId) }
        let strings = AstraStrings(presentationData.strings)
        let formatter = DateFormatter()
        formatter.dateStyle = .short
        formatter.timeStyle = .short
        var entries: [AstraBookmarksEntry] = []
        if bookmarks.isEmpty {
            entries.append(.empty(strings.bookmarksEmpty))
        } else {
            entries.append(.move(strings.bookmarksMove, !isMoving))
            entries.append(.moveFooter(strings.bookmarksMoveFooter))
            for (index, bookmark) in bookmarks.enumerated() {
                entries.append(.bookmark(index: index, bookmark, formatter.string(from: Date(timeIntervalSince1970: Double(bookmark.date)))))
            }
            entries.append(.clear(strings.bookmarksClear))
        }
        let controllerState = ItemListControllerState(presentationData: ItemListPresentationData(presentationData), title: .text(strings.bookmarks), leftNavigationButton: nil, rightNavigationButton: nil, backNavigationButton: ItemListBackButton(title: presentationData.strings.Common_Back))
        let listState = ItemListNodeState(presentationData: ItemListPresentationData(presentationData), entries: entries, style: .blocks, animateChanges: true)
        return (controllerState, (listState, arguments))
    }

    let controller = ItemListController(context: context, state: signal)
    presentControllerImpl = { [weak controller] c in
        controller?.present(c, in: .window(.root))
    }
    navigationControllerImpl = { [weak controller] in
        return controller?.navigationController as? NavigationController
    }
    return controller
}

// MARK: - Backup

/// AstraGram settings, templates, keyword alerts, bookmarks and plugins in one JSON file.
public enum AstraBackup {
    private static let format = "ayugram-ios-backup"

    public static func exportData() -> Data? {
        return try? JSONSerialization.data(withJSONObject: AstraBackup.exportObject(isForTransfer: false), options: [.prettyPrinted, .sortedKeys])
    }

    /// The backup as an object. A file for the user's other device (`AstraDeviceTransfer`) stays in a chat of theirs: no
    /// chat hidden with a passcode is named in it.
    static func exportObject(isForTransfer: Bool) -> [String: Any] {
        var object: [String: Any] = ["format": AstraBackup.format, "version": 1]
        // The user's own choices: a feature turned off remotely is not saved as turned off by the user.
        if let settingsData = try? JSONEncoder().encode(AstraGhostSchedule.settingsOutsideWindow(AstraGramSettings.stored)), let settings = try? JSONSerialization.jsonObject(with: settingsData) {
            // The AI key is a secret: it does not leave the device in a file that may be shared.
            if var settingsObject = settings as? [String: Any] {
                settingsObject["aiApiKey"] = ""
                if isForTransfer {
                    for key in ["lockedChats", "ghostExceptions", "onlineAlertPeerIds"] {
                        if let peerIds = settingsObject[key] as? [NSNumber] {
                            settingsObject[key] = peerIds.filter { !AstraHiddenChats.isHiddenByAnyPasscode($0.int64Value) }
                        }
                    }
                }
                object["settings"] = settingsObject
            } else {
                object["settings"] = settings
            }
        }
        // Bookmarks from a chat locked with Face ID leave in a file only while it is unlocked.
        if let bookmarksData = try? JSONEncoder().encode(AstraBookmarks.all.filter { AstraChatLock.canShow($0.peerId) && !(isForTransfer && AstraHiddenChats.isHiddenByAnyPasscode($0.peerId)) }), let bookmarks = try? JSONSerialization.jsonObject(with: bookmarksData) {
            object["bookmarks"] = bookmarks
        }
        object["plugins"] = AstraPluginManager.shared.exportSources()
        return object
    }

    /// Restores a backup. Returns false when the data is not an AstraGram backup.
    public static func importData(_ data: Data) -> Bool {
        guard let object = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else {
            return false
        }
        return AstraBackup.importObject(object)
    }

    static func isBackup(_ data: Data) -> Bool {
        return ((try? JSONSerialization.jsonObject(with: data)) as? [String: Any]).map { AstraBackup.isBackup($0) } ?? false
    }

    static func isBackup(_ object: [String: Any]) -> Bool {
        return object["format"] as? String == AstraBackup.format
    }

    /// The same for a file already read.
    static func importObject(_ object: [String: Any]) -> Bool {
        guard AstraBackup.isBackup(object) else {
            return false
        }
        // JSONSerialization raises an Objective-C exception (which `try?` does not catch) for a value that is not an
        // object or an array: the types are checked first.
        // Only Android's files have `iosLook`; its versions after 1.0.134 write `peerIds` and this app's numbers.
        let fileSettings = (object["settings"] as? [String: Any]).map { settings in
            return object["peerIds"] == nil && settings["iosLook"] != nil ? AstraGramSettingsValues.convertingAndroidPeerIds(settings) : settings
        }
        if let settings = fileSettings, let settingsData = try? JSONSerialization.data(withJSONObject: settings) {
            // A backup neither wipes the AI key (it carries none) nor takes protection off.
            // One step: the file's values are adjusted before anything sees them (an observer reacting to the file's
            // streak-bot address would send the account's token there before it was put back).
            let replaced = AstraGramSettings.replace(withJSON: settingsData, adjusting: { previous, settings in
                settings.adjustForImport(replacing: previous)
            })
            guard replaced else {
                return false
            }
            AstraGhostSchedule.settingsReplaced()
        }
        // Bookmarks are merged: the ones added since the backup was made stay.
        if let bookmarks = object["bookmarks"] as? [Any], let bookmarksData = try? JSONSerialization.data(withJSONObject: bookmarks), let decoded = try? JSONDecoder().decode([AstraBookmark].self, from: bookmarksData) {
            var merged = AstraBookmarks.all
            for bookmark in decoded where !merged.contains(where: { $0.engineMessageId == bookmark.engineMessageId }) {
                merged.append(bookmark)
            }
            AstraBookmarks.replaceAll(merged.sorted(by: { $0.savedAt > $1.savedAt }))
        }
        // Plugins from a file arrive switched off: each is turned on by hand in Plugins, after reading what it is. A
        // plugin already installed is not replaced by the (older) copy in the file.
        if let plugins = object["plugins"] as? [String] {
            let installed = Set(AstraPluginManager.shared.exportSources().compactMap { AstraPluginManager.pluginId(of: $0) })
            for source in plugins {
                if let id = AstraPluginManager.pluginId(of: source), installed.contains(id) {
                    continue
                }
                AstraPluginManager.shared.install(source: source, enable: false)
            }
        }
        return true
    }
}
