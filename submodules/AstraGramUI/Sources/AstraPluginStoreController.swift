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

private enum AstraPluginStoreAction: Equatable {
    case open(String)
    case install
    case remove
    case showSource
}

private final class AstraPluginStoreArguments {
    let perform: (AstraPluginStoreAction) -> Void
    let setEnabled: (Bool) -> Void

    init(perform: @escaping (AstraPluginStoreAction) -> Void, setEnabled: @escaping (Bool) -> Void = { _ in }) {
        self.perform = perform
        self.setEnabled = setEnabled
    }
}

/// The rows of both pages, the store and a plugin's own. `id` orders them.
private enum AstraPluginStoreEntry: ItemListNodeEntry {
    case header(id: Int32, section: Int32, text: String)
    case note(id: Int32, section: Int32, text: String)
    case text(id: Int32, section: Int32, text: String)
    case plugin(id: Int32, section: Int32, category: String, title: String, label: String, action: AstraPluginStoreAction)
    case value(id: Int32, section: Int32, title: String, value: String)
    case button(id: Int32, section: Int32, title: String, destructive: Bool, action: AstraPluginStoreAction)
    case toggle(id: Int32, section: Int32, title: String, value: Bool)

    var section: ItemListSectionId {
        switch self {
        case let .header(_, section, _), let .note(_, section, _), let .text(_, section, _), let .plugin(_, section, _, _, _, _), let .value(_, section, _, _), let .button(_, section, _, _, _), let .toggle(_, section, _, _):
            return section
        }
    }

    var stableId: Int32 {
        switch self {
        case let .header(id, _, _), let .note(id, _, _), let .text(id, _, _), let .plugin(id, _, _, _, _, _), let .value(id, _, _, _), let .button(id, _, _, _, _), let .toggle(id, _, _, _):
            return id
        }
    }

    static func <(lhs: AstraPluginStoreEntry, rhs: AstraPluginStoreEntry) -> Bool {
        return lhs.stableId < rhs.stableId
    }

    func item(presentationData: ItemListPresentationData, arguments: Any) -> ListViewItem {
        let arguments = arguments as! AstraPluginStoreArguments
        let section = self.section
        switch self {
        case let .header(_, _, text):
            return ItemListSectionHeaderItem(presentationData: presentationData, text: text, sectionId: section)
        case let .note(_, _, text):
            return ItemListTextItem(presentationData: presentationData, text: .plain(text), sectionId: section)
        case let .text(_, _, text):
            return ItemListMultilineTextItem(presentationData: presentationData, systemStyle: .glass, text: text, enabledEntityTypes: [], sectionId: section, style: .blocks)
        case let .plugin(_, _, category, title, label, action):
            return ItemListDisclosureItem(presentationData: presentationData, systemStyle: .glass, icon: AstraPluginStoreIcons.icon(category: category), title: title, label: label, labelStyle: .multilineDetailText, sectionId: section, style: .blocks, action: {
                arguments.perform(action)
            })
        case let .value(_, _, title, value):
            return ItemListDisclosureItem(presentationData: presentationData, systemStyle: .glass, title: title, label: value, sectionId: section, style: .blocks, disclosureStyle: .none, action: nil)
        case let .button(_, _, title, destructive, action):
            return ItemListActionItem(presentationData: presentationData, systemStyle: .glass, title: title, kind: destructive ? .destructive : .generic, alignment: .natural, sectionId: section, style: .blocks, action: {
                arguments.perform(action)
            })
        case let .toggle(_, _, title, value):
            return ItemListSwitchItem(presentationData: presentationData, systemStyle: .glass, title: title, value: value, sectionId: section, style: .blocks, updated: { value in
                AstraHaptics.toggle()
                arguments.setEnabled(value)
            })
        }
    }
}

/// The icon of a plugin's store category.
public func astraPluginIcon(category: String) -> UIImage? {
    return AstraPluginStoreIcons.icon(category: category)
}

private enum AstraPluginStoreIcons {
    private static let known: [String: UIImage?] = [
        "text": AstraGramSettingsIcons.symbol("textformat", UIColor(rgb: 0x0A84FF)),
        "tools": AstraGramSettingsIcons.symbol("wrench.and.screwdriver.fill", UIColor(rgb: 0xFF9500)),
        "privacy": AstraGramSettingsIcons.symbol("hand.raised.fill", UIColor(rgb: 0x34C759)),
        "filters": AstraGramSettingsIcons.symbol("line.3.horizontal.decrease.circle.fill", UIColor(rgb: 0xFF453A)),
        "fun": AstraGramSettingsIcons.symbol("dice.fill", UIColor(rgb: 0xAF52DE))
    ]
    private static let other = AstraGramSettingsIcons.symbol("puzzlepiece.extension.fill", UIColor(rgb: 0x00C7BE))

    static func icon(category: String) -> UIImage? {
        return AstraPluginStoreIcons.known[category] ?? AstraPluginStoreIcons.other
    }
}

private enum AstraPluginStoreLoad {
    case loading
    case done
    case failed
}

/// AstraGram → Plugins → Plugin Store.
public func astraPluginStoreController(context: AccountContext) -> ViewController {
    var pushControllerImpl: ((ViewController) -> Void)?

    let arguments = AstraPluginStoreArguments(perform: { action in
        if case let .open(id) = action {
            pushControllerImpl?(astraPluginStoreItemController(context: context, id: id))
        }
    })

    let load = ValuePromise<AstraPluginStoreLoad>(.loading, ignoreRepeated: true)
    AstraPluginStore.refresh(force: true, completion: { success in
        load.set(success ? .done : .failed)
    })

    let signal = combineLatest(queue: .mainQueue(),
        context.sharedContext.presentationData,
        AstraPluginStore.catalog,
        AstraPluginManager.shared.plugins,
        load.get()
    )
    |> map { presentationData, catalog, installed, load -> (ItemListControllerState, (ItemListNodeState, Any)) in
        let strings = AstraStrings(presentationData.strings)
        let russian = strings.isRussian
        var entries: [AstraPluginStoreEntry] = []
        entries.append(.note(id: 0, section: 0, text: strings.pluginStoreIntro))
        if load == .failed {
            entries.append(.note(id: 1, section: 0, text: strings.pluginStoreOffline))
        }
        var id: Int32 = 100
        for (index, category) in catalog.categories.enumerated() {
            let items = catalog.plugins.filter { $0.category == category.id }
            guard !items.isEmpty else {
                continue
            }
            let section = Int32(index + 1)
            entries.append(.header(id: id, section: section, text: (russian ? category.ru : category.en).uppercased()))
            id += 1
            for item in items {
                var label = item.description.text(russian: russian)
                switch AstraPluginStore.status(of: item, installed: installed) {
                case .installed:
                    label = "✓ \(strings.pluginStoreInstalled)\n\(label)"
                case .updateAvailable:
                    label = "↑ \(strings.pluginStoreUpdateAvailable)\n\(label)"
                case .notInstalled, .conflict:
                    break
                }
                entries.append(.plugin(id: id, section: section, category: category.id, title: item.name.text(russian: russian), label: label, action: .open(item.id)))
                id += 1
            }
        }

        let controllerState = ItemListControllerState(presentationData: ItemListPresentationData(presentationData), title: .text(strings.pluginStore), leftNavigationButton: nil, rightNavigationButton: nil, backNavigationButton: ItemListBackButton(title: presentationData.strings.Common_Back))
        let listState = ItemListNodeState(presentationData: ItemListPresentationData(presentationData), entries: entries, style: .blocks, animateChanges: false)
        return (controllerState, (listState, arguments))
    }

    let controller = ItemListController(context: context, state: signal)
    pushControllerImpl = { [weak controller] c in
        (controller?.navigationController as? NavigationController)?.pushViewController(c)
    }
    return controller
}

/// A plugin's page in the store: what it does, what it can see, its code, and Install.
private func astraPluginStoreItemController(context: AccountContext, id: String) -> ViewController {
    var presentControllerImpl: ((ViewController) -> Void)?
    let manager = AstraPluginManager.shared

    func currentItem() -> AstraPluginStore.Item? {
        return AstraPluginStore.current.plugins.first(where: { $0.id == id })
    }

    func install(_ item: AstraPluginStore.Item) {
        let presentationData = context.sharedContext.currentPresentationData.with { $0 }
        let strings = AstraStrings(presentationData.strings)
        // An update keeps the switch as the user left it; one that asks for more is asked about below.
        let enable = manager.installed(id: item.id)?.isEnabled ?? true
        guard manager.install(source: item.source, enable: enable) != nil else {
            presentControllerImpl?(textAlertController(context: context, title: nil, text: strings.pluginsInvalid, actions: [TextAlertAction(type: .defaultAction, title: presentationData.strings.Common_OK, action: {})]))
            return
        }
        AstraHaptics.success()
        presentControllerImpl?(UndoOverlayController(presentationData: presentationData, content: .info(title: nil, text: strings.pluginsInstalledDone, timeout: nil, customUndoText: nil), elevatedLayout: false, action: { _ in return false }))
    }

    func confirmInstall() {
        guard let item = currentItem() else {
            return
        }
        let presentationData = context.sharedContext.currentPresentationData.with { $0 }
        let strings = AstraStrings(presentationData.strings)
        let russian = strings.isRussian
        let existing = manager.installed(id: item.id)
        var text: String?
        if let existing, existing.author != item.author {
            text = strings.pluginStoreReplaceWarning(oldName: existing.title(russian: russian), oldAuthor: existing.author)
        } else {
            let known = existing.map { $0.permissions ?? Set(AstraPluginPermission.allCases) } ?? Set([.commands])
            let new = AstraPluginPermission.allCases.filter { item.permissionSet.contains($0) && !known.contains($0) }
            if !new.isEmpty {
                text = strings.pluginStorePermissionWarning(new.map { strings.pluginPermission($0) })
            }
        }
        guard let text else {
            // Sees only its own commands: nothing to ask about.
            install(item)
            return
        }
        presentControllerImpl?(textAlertController(context: context, title: item.name.text(russian: russian), text: text, actions: [
            TextAlertAction(type: .genericAction, title: presentationData.strings.Common_Cancel, action: {
            }),
            TextAlertAction(type: .defaultAction, title: strings.pluginInstallConfirm, action: {
                install(item)
            })
        ]))
    }

    let arguments = AstraPluginStoreArguments(perform: { action in
        switch action {
        case .open:
            break
        case .install:
            confirmInstall()
        case .remove:
            let strings = AstraStrings(context.sharedContext.currentPresentationData.with { $0 }.strings)
            let title = manager.installed(id: id)?.title(russian: strings.isRussian) ?? id
            astraConfirm(context: context, title: strings.pluginsDeleteTitle, text: strings.pluginsDeleteText(title), action: strings.pluginsDelete, confirmed: {
                manager.remove(id: id)
            })
        case .showSource:
            guard let item = currentItem() else {
                return
            }
            let strings = AstraStrings(context.sharedContext.currentPresentationData.with { $0 }.strings)
            astraTopViewController()?.present(AstraTextResultController(title: strings.pluginStoreSource, isRussian: strings.isRussian, isCode: true, load: { completion in
                completion(.success(item.source))
            }).wrapped(), animated: true)
        }
    }, setEnabled: { enabled in
        manager.setEnabled(id: id, enabled: enabled)
    })

    let signal = combineLatest(queue: .mainQueue(),
        context.sharedContext.presentationData,
        AstraPluginStore.catalog,
        manager.plugins
    )
    |> map { presentationData, catalog, installed -> (ItemListControllerState, (ItemListNodeState, Any)) in
        let strings = AstraStrings(presentationData.strings)
        let russian = strings.isRussian
        var entries: [AstraPluginStoreEntry] = []
        var title = strings.pluginStore
        if let item = catalog.plugins.first(where: { $0.id == id }) {
            title = item.name.text(russian: russian)
            let status = AstraPluginStore.status(of: item, installed: installed)
            let plugin = installed.first(where: { $0.id == id })

            entries.append(.text(id: 0, section: 0, text: item.description.text(russian: russian)))
            switch status {
            case .notInstalled, .conflict:
                entries.append(.button(id: 1, section: 0, title: strings.pluginInstallConfirm, destructive: false, action: .install))
            case .updateAvailable:
                entries.append(.button(id: 1, section: 0, title: strings.pluginStoreUpdate(item.version), destructive: false, action: .install))
            case .installed:
                break
            }
            if let plugin, status != .conflict {
                entries.append(.toggle(id: 2, section: 0, title: strings.pluginStoreEnabled, value: plugin.isEnabled))
                entries.append(.button(id: 3, section: 0, title: strings.pluginsDelete, destructive: true, action: .remove))
                if let error = plugin.error {
                    entries.append(.note(id: 4, section: 0, text: error))
                }
            }

            entries.append(.header(id: 10, section: 1, text: strings.pluginStoreUsage))
            entries.append(.text(id: 11, section: 1, text: (russian ? item.usage.ru : item.usage.en).joined(separator: "\n")))
            entries.append(.note(id: 12, section: 1, text: strings.pluginStoreUsageFooter(hasCommands: item.permissionSet.contains(.commands))))

            entries.append(.header(id: 20, section: 2, text: strings.pluginStoreAccess))
            let allowed = AstraPluginPermission.allCases.filter { item.permissionSet.contains($0) }.map { "✓ " + strings.pluginPermission($0) }
            let denied = AstraPluginPermission.allCases.filter { !item.permissionSet.contains($0) }.map { "✕ " + strings.pluginPermissionDenied($0) }
            entries.append(.text(id: 21, section: 2, text: (allowed + denied + ["✕ " + strings.pluginStoreNoNetwork]).joined(separator: "\n")))
            entries.append(.note(id: 22, section: 2, text: strings.pluginStoreAccessFooter))

            entries.append(.value(id: 30, section: 3, title: strings.pluginStoreVersion, value: item.version))
            entries.append(.value(id: 31, section: 3, title: strings.pluginStoreAuthor, value: item.author))
            entries.append(.button(id: 32, section: 3, title: strings.pluginStoreSource, destructive: false, action: .showSource))
        } else {
            entries.append(.note(id: 0, section: 0, text: strings.pluginStoreGone))
        }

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
