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

private final class AstraPluginsArguments {
    let openStore: () -> Void
    let installFromFile: () -> Void
    let installFromClipboard: () -> Void
    let setEnabled: (String, Bool) -> Void
    let remove: (String) -> Void

    init(openStore: @escaping () -> Void, installFromFile: @escaping () -> Void, installFromClipboard: @escaping () -> Void, setEnabled: @escaping (String, Bool) -> Void, remove: @escaping (String) -> Void) {
        self.openStore = openStore
        self.installFromFile = installFromFile
        self.installFromClipboard = installFromClipboard
        self.setEnabled = setEnabled
        self.remove = remove
    }
}

private enum AstraPluginsEntry: ItemListNodeEntry {
    case store(title: String, label: String)
    case installFromFile(String)
    case installFromClipboard(String)
    case installFooter(String)
    case empty(String)
    case pluginHeader(index: Int, text: String)
    case pluginSwitch(index: Int, id: String, title: String, value: Bool)
    case pluginInfo(index: Int, text: String)
    case pluginDelete(index: Int, id: String, title: String)

    var section: ItemListSectionId {
        switch self {
        case .store, .installFromFile, .installFromClipboard, .installFooter:
            return 0
        case .empty:
            return 1
        case let .pluginHeader(index, _), let .pluginSwitch(index, _, _, _), let .pluginInfo(index, _), let .pluginDelete(index, _, _):
            return Int32(2 + index)
        }
    }

    var stableId: Int32 {
        switch self {
        case .store:
            return -1
        case .installFromFile:
            return 0
        case .installFromClipboard:
            return 1
        case .installFooter:
            return 2
        case .empty:
            return 3
        case let .pluginHeader(index, _):
            return Int32(100 + index * 4)
        case let .pluginSwitch(index, _, _, _):
            return Int32(101 + index * 4)
        case let .pluginInfo(index, _):
            return Int32(102 + index * 4)
        case let .pluginDelete(index, _, _):
            return Int32(103 + index * 4)
        }
    }

    static func <(lhs: AstraPluginsEntry, rhs: AstraPluginsEntry) -> Bool {
        return lhs.stableId < rhs.stableId
    }

    func item(presentationData: ItemListPresentationData, arguments: Any) -> ListViewItem {
        let arguments = arguments as! AstraPluginsArguments
        let section = self.section
        switch self {
        case let .store(title, label):
            return ItemListDisclosureItem(presentationData: presentationData, systemStyle: .glass, icon: AstraGramSettingsIcons.symbol("puzzlepiece.extension.fill", UIColor(rgb: 0x00C7BE)), title: title, label: label, sectionId: section, style: .blocks, action: {
                arguments.openStore()
            })
        case let .installFromFile(title):
            return ItemListActionItem(presentationData: presentationData, systemStyle: .glass, title: title, kind: .generic, alignment: .natural, sectionId: section, style: .blocks, action: {
                arguments.installFromFile()
            })
        case let .installFromClipboard(title):
            return ItemListActionItem(presentationData: presentationData, systemStyle: .glass, title: title, kind: .generic, alignment: .natural, sectionId: section, style: .blocks, action: {
                arguments.installFromClipboard()
            })
        case let .installFooter(text), let .empty(text), let .pluginInfo(_, text):
            return ItemListTextItem(presentationData: presentationData, text: .plain(text), sectionId: section)
        case let .pluginHeader(_, text):
            return ItemListSectionHeaderItem(presentationData: presentationData, text: text, sectionId: section)
        case let .pluginSwitch(_, id, title, value):
            return ItemListSwitchItem(presentationData: presentationData, systemStyle: .glass, title: title, value: value, sectionId: section, style: .blocks, updated: { value in
                AstraHaptics.toggle()
                arguments.setEnabled(id, value)
            })
        case let .pluginDelete(_, id, title):
            return ItemListActionItem(presentationData: presentationData, systemStyle: .glass, title: title, kind: .destructive, alignment: .natural, sectionId: section, style: .blocks, action: {
                arguments.remove(id)
            })
        }
    }
}

private final class AstraDocumentPickerDelegate: NSObject, UIDocumentPickerDelegate {
    let completion: (URL?) -> Void

    init(completion: @escaping (URL?) -> Void) {
        self.completion = completion
    }

    func documentPicker(_ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) {
        self.completion(urls.first)
    }

    func documentPickerWasCancelled(_ controller: UIDocumentPickerViewController) {
        self.completion(nil)
    }
}

/// AstraGram → Plugins.
public func astraPluginsController(context: AccountContext) -> ViewController {
    var presentControllerImpl: ((ViewController) -> Void)?
    var presentNativeControllerImpl: ((UIViewController) -> Void)?
    var pushControllerImpl: ((ViewController) -> Void)?
    final class DelegateHolder {
        var delegate: AstraDocumentPickerDelegate?
    }
    let pickerDelegate = DelegateHolder()

    let manager = AstraPluginManager.shared

    // AstraGram security: a plugin is code that sees messages and may change what is sent: it is installed after a
    // clear yes.
    func install(source: String?) {
        let presentationData = context.sharedContext.currentPresentationData.with { $0 }
        let strings = AstraStrings(presentationData.strings)
        guard let source = source, !source.isEmpty else {
            performInstall(source: nil)
            return
        }
        // A plugin that takes the id of an installed one replaces it: said in so many words, with both names and authors.
        var warning = strings.pluginInstallWarning
        if let new = AstraPluginManager.info(of: source), let existing = manager.installed(id: new.id) {
            warning = strings.pluginReplaceWarning(oldName: existing.name, oldAuthor: existing.author, newName: new.name, newAuthor: new.author)
        }
        presentControllerImpl?(textAlertController(context: context, title: strings.pluginInstallTitle, text: warning, actions: [
            TextAlertAction(type: .defaultAction, title: presentationData.strings.Common_Cancel, action: {
            }),
            TextAlertAction(type: .genericAction, title: strings.pluginInstallConfirm, action: {
                performInstall(source: source)
            })
        ]))
    }

    func performInstall(source: String?) {
        let presentationData = context.sharedContext.currentPresentationData.with { $0 }
        let strings = AstraStrings(presentationData.strings)
        if let source = source, manager.install(source: source) != nil {
            AstraHaptics.success()
            presentControllerImpl?(UndoOverlayController(presentationData: presentationData, content: .info(title: nil, text: strings.pluginsInstalledDone, timeout: nil, customUndoText: nil), elevatedLayout: false, action: { _ in return false }))
        } else {
            // Say why: nothing to read (empty clipboard, or iOS refused the paste) is not the same as a file that is not
            // a plugin.
            let text: String
            if source?.isEmpty ?? true {
                text = strings.pluginsNoSource
            } else if !(source?.contains("@id") ?? false) {
                text = strings.pluginsNoHeader
            } else {
                text = strings.pluginsInvalid
            }
            presentControllerImpl?(textAlertController(context: context, title: nil, text: text, actions: [TextAlertAction(type: .defaultAction, title: presentationData.strings.Common_OK, action: {})]))
        }
    }

    let arguments = AstraPluginsArguments(
        openStore: {
            pushControllerImpl?(astraPluginStoreController(context: context))
        },
        installFromFile: {
            let picker = UIDocumentPickerViewController(forOpeningContentTypes: [UTType.item], asCopy: true)
            let delegate = AstraDocumentPickerDelegate(completion: { url in
                pickerDelegate.delegate = nil
                guard let url = url else {
                    return
                }
                let accessing = url.startAccessingSecurityScopedResource()
                let source = try? String(contentsOf: url, encoding: .utf8)
                if accessing {
                    url.stopAccessingSecurityScopedResource()
                }
                install(source: source)
            })
            pickerDelegate.delegate = delegate
            picker.delegate = delegate
            presentNativeControllerImpl?(picker)
        },
        installFromClipboard: {
            install(source: UIPasteboard.general.string)
        },
        setEnabled: { id, enabled in
            manager.setEnabled(id: id, enabled: enabled)
        },
        remove: { id in
            let strings = AstraStrings(context.sharedContext.currentPresentationData.with { $0 }.strings)
            let title = manager.installed(id: id)?.title(russian: strings.isRussian) ?? id
            astraConfirm(context: context, title: strings.pluginsDeleteTitle, text: strings.pluginsDeleteText(title), action: strings.pluginsDelete, confirmed: {
                manager.remove(id: id)
            })
        }
    )

    let signal = combineLatest(queue: .mainQueue(),
        context.sharedContext.presentationData,
        manager.plugins,
        AstraPluginStore.catalog
    )
    |> map { presentationData, plugins, catalog -> (ItemListControllerState, (ItemListNodeState, Any)) in
        let strings = AstraStrings(presentationData.strings)
        var entries: [AstraPluginsEntry] = []
        let russian = strings.isRussian
        entries.append(.store(title: strings.pluginStore, label: "\(catalog.plugins.count)"))
        entries.append(.installFromFile(strings.pluginsInstall))
        entries.append(.installFromClipboard(strings.pluginsInstallFromClipboard))
        entries.append(.installFooter(strings.pluginsFooter))
        if plugins.isEmpty {
            entries.append(.empty(strings.pluginsEmpty))
        }
        for (index, plugin) in plugins.enumerated() {
            var header = plugin.title(russian: russian)
            if !plugin.version.isEmpty {
                header += " " + plugin.version
            }
            entries.append(.pluginHeader(index: index, text: header.uppercased()))
            entries.append(.pluginSwitch(index: index, id: plugin.id, title: plugin.title(russian: russian), value: plugin.isEnabled))
            var info: [String] = []
            if !plugin.author.isEmpty {
                info.append(strings.pluginStoreAuthor + ": " + plugin.author)
            }
            if !plugin.description.isEmpty {
                info.append(plugin.details(russian: russian))
            }
            info.append(AstraPluginStore.isVerified(plugin) ? strings.pluginVerified : strings.pluginNotVerified)
            if let error = plugin.error {
                info.append(error)
            }
            entries.append(.pluginInfo(index: index, text: info.joined(separator: "\n")))
            entries.append(.pluginDelete(index: index, id: plugin.id, title: strings.pluginsDelete))
        }

        let controllerState = ItemListControllerState(presentationData: ItemListPresentationData(presentationData), title: .text(strings.plugins), leftNavigationButton: nil, rightNavigationButton: nil, backNavigationButton: ItemListBackButton(title: presentationData.strings.Common_Back))
        let listState = ItemListNodeState(presentationData: ItemListPresentationData(presentationData), entries: entries, style: .blocks, animateChanges: true)
        return (controllerState, (listState, arguments))
    }

    let controller = ItemListController(context: context, state: signal)
    presentControllerImpl = { [weak controller] c in
        controller?.present(c, in: .window(.root))
    }
    pushControllerImpl = { [weak controller] c in
        (controller?.navigationController as? NavigationController)?.pushViewController(c)
    }
    presentNativeControllerImpl = { [weak controller] c in
        var presenter = controller?.view.window?.rootViewController
        while let presented = presenter?.presentedViewController {
            presenter = presented
        }
        presenter?.present(c, animated: true)
    }
    return controller
}
