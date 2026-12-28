import Foundation
import UIKit
import Display
import SwiftSignalKit
import TelegramPresentationData
import TelegramUIPreferences
import ItemListUI
import PresentationDataUtils
import AccountContext

private final class AstraHiddenMenusArguments {
    let toggle: (AstraHiddenMenuSwitch, Bool) -> Void
    let openDebug: () -> Void

    init(toggle: @escaping (AstraHiddenMenuSwitch, Bool) -> Void, openDebug: @escaping () -> Void) {
        self.toggle = toggle
        self.openDebug = openDebug
    }
}

/// What Telegram has in the app but shows only in its hidden debug menu, or not at all.
private enum AstraHiddenMenuSwitch: Int32, CaseIterable {
    case newProfile
    case newSettings
    case springSend
    case keepChats
    case clearGlass

    var keyPath: WritableKeyPath<ExperimentalUISettings, Bool> {
        switch self {
        case .newProfile:
            return \.profileV2
        case .newSettings:
            return \.settingsV2
        case .springSend:
            return \.springSendAnimation
        case .keepChats:
            return \.keepChatNavigationStack
        case .clearGlass:
            return \.forceClearGlass
        }
    }

    func title(_ strings: AstraStrings) -> String {
        switch self {
        case .newProfile:
            return strings.hiddenMenuNewProfile
        case .newSettings:
            return strings.hiddenMenuNewSettings
        case .springSend:
            return strings.hiddenMenuSpringSend
        case .keepChats:
            return strings.hiddenMenuKeepChats
        case .clearGlass:
            return strings.hiddenMenuClearGlass
        }
    }
}

private enum AstraHiddenMenusEntry: ItemListNodeEntry {
    case toggle(AstraHiddenMenuSwitch, String, Bool)
    case toggleFooter(String)
    case gesturesHeader(String)
    case gesture(Int32, String, String)
    case debug(String)
    case debugFooter(String)

    var section: ItemListSectionId {
        switch self {
        case .toggle, .toggleFooter:
            return 0
        case .gesturesHeader, .gesture:
            return 1
        case .debug, .debugFooter:
            return 2
        }
    }

    var stableId: Int32 {
        switch self {
        case let .toggle(item, _, _):
            return item.rawValue
        case .toggleFooter:
            return 100
        case .gesturesHeader:
            return 101
        case let .gesture(index, _, _):
            return 102 + index
        case .debug:
            return 200
        case .debugFooter:
            return 201
        }
    }

    static func <(lhs: AstraHiddenMenusEntry, rhs: AstraHiddenMenusEntry) -> Bool {
        return lhs.stableId < rhs.stableId
    }

    func item(presentationData: ItemListPresentationData, arguments: Any) -> ListViewItem {
        let arguments = arguments as! AstraHiddenMenusArguments
        switch self {
        case let .toggle(item, title, value):
            return ItemListSwitchItem(presentationData: presentationData, systemStyle: .glass, title: title, value: value, sectionId: self.section, style: .blocks, updated: { value in
                arguments.toggle(item, value)
            })
        case let .toggleFooter(text), let .debugFooter(text):
            return ItemListTextItem(presentationData: presentationData, text: .plain(text), sectionId: self.section)
        case let .gesturesHeader(text):
            return ItemListSectionHeaderItem(presentationData: presentationData, text: text, sectionId: self.section)
        case let .gesture(_, title, text):
            return ItemListMultilineTextItem(presentationData: presentationData, systemStyle: .glass, text: "\(title)\n\(text)", enabledEntityTypes: [], sectionId: self.section, style: .blocks)
        case let .debug(title):
            return ItemListDisclosureItem(presentationData: presentationData, systemStyle: .glass, title: title, label: "", sectionId: self.section, style: .blocks, action: {
                arguments.openDebug()
            })
        }
    }
}

/// The hidden menus of Telegram in one place: its switched-off screens, the gestures that open its menus, and its debug menu.
func astraHiddenMenusController(context: AccountContext) -> ViewController {
    var pushControllerImpl: ((ViewController) -> Void)?

    let arguments = AstraHiddenMenusArguments(toggle: { item, value in
        let _ = updateExperimentalUISettingsInteractively(accountManager: context.sharedContext.accountManager, { settings in
            var settings = settings
            settings[keyPath: item.keyPath] = value
            return settings
        }).startStandalone()
    }, openDebug: {
        if let controller = context.sharedContext.makeDebugSettingsController(context: context) {
            pushControllerImpl?(controller)
        }
    })

    let signal = combineLatest(queue: .mainQueue(), context.sharedContext.presentationData, context.sharedContext.accountManager.sharedData(keys: [ApplicationSpecificSharedDataKeys.experimentalUISettings]))
    |> map { presentationData, sharedData -> (ItemListControllerState, (ItemListNodeState, Any)) in
        let strings = AstraStrings(presentationData.strings)
        let settings = sharedData.entries[ApplicationSpecificSharedDataKeys.experimentalUISettings]?.get(ExperimentalUISettings.self) ?? ExperimentalUISettings.defaultSettings

        var entries: [AstraHiddenMenusEntry] = AstraHiddenMenuSwitch.allCases.map { .toggle($0, $0.title(strings), settings[keyPath: $0.keyPath]) }
        entries.append(.toggleFooter(strings.hiddenMenuSwitchesFooter))
        entries.append(.gesturesHeader(strings.hiddenMenuGestures))
        for (index, gesture) in strings.hiddenMenuGestureList.enumerated() {
            entries.append(.gesture(Int32(index), gesture.title, gesture.text))
        }
        entries.append(.debug(strings.hiddenMenuDebug))
        entries.append(.debugFooter(strings.hiddenMenuDebugFooter))

        let controllerState = ItemListControllerState(presentationData: ItemListPresentationData(presentationData), title: .text(strings.hiddenMenus), leftNavigationButton: nil, rightNavigationButton: nil, backNavigationButton: ItemListBackButton(title: presentationData.strings.Common_Back))
        let listState = ItemListNodeState(presentationData: ItemListPresentationData(presentationData), entries: entries, style: .blocks, animateChanges: true)
        return (controllerState, (listState, arguments))
    }

    let controller = ItemListController(context: context, state: signal)
    pushControllerImpl = { [weak controller] pushed in
        controller?.push(pushed)
    }
    return controller
}
