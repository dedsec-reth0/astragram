import Foundation
import UIKit
import SwiftSignalKit
import Display
import TelegramCore
import TelegramPresentationData
import AccountContext
import ItemListUI
import PresentationDataUtils
import PasscodeCore
import PasscodeUI

/// AstraGram → Security → Second passcode: a code that opens the app without the chats chosen here. Opened with the main
/// passcode only, and absent from the settings while the second one is in use.
private enum AstraSecondPasscodeEntry: ItemListNodeEntry {
    case enabled(String, Bool)
    case change(String)
    case enabledNote(String)
    case chats(String, String)
    case chatsNote(String)
    case rules(String)

    var section: ItemListSectionId {
        switch self {
        case .enabled, .change, .enabledNote: return 0
        case .chats, .chatsNote: return 1
        case .rules: return 2
        }
    }

    var stableId: Int {
        switch self {
        case .enabled: return 0
        case .change: return 1
        case .enabledNote: return 2
        case .chats: return 3
        case .chatsNote: return 4
        case .rules: return 5
        }
    }

    static func <(lhs: AstraSecondPasscodeEntry, rhs: AstraSecondPasscodeEntry) -> Bool {
        return lhs.stableId < rhs.stableId
    }

    func item(presentationData: ItemListPresentationData, arguments: Any) -> ListViewItem {
        let arguments = arguments as! AstraSecondPasscodeArguments
        switch self {
        case let .enabled(title, value):
            return ItemListSwitchItem(presentationData: presentationData, systemStyle: .glass, title: title, value: value, sectionId: self.section, style: .blocks, updated: { value in
                AstraHaptics.toggle()
                arguments.setEnabled(value)
            })
        case let .change(title):
            return ItemListActionItem(presentationData: presentationData, systemStyle: .glass, title: title, kind: .generic, alignment: .natural, sectionId: self.section, style: .blocks, action: {
                arguments.change()
            })
        case let .chats(title, label):
            return ItemListDisclosureItem(presentationData: presentationData, systemStyle: .glass, title: title, label: label, sectionId: self.section, style: .blocks, action: {
                arguments.selectChats()
            })
        case let .enabledNote(text), let .chatsNote(text), let .rules(text):
            return ItemListTextItem(presentationData: presentationData, text: .plain(text), sectionId: self.section)
        }
    }
}

private final class AstraSecondPasscodeArguments {
    let setEnabled: (Bool) -> Void
    let change: () -> Void
    let selectChats: () -> Void

    init(setEnabled: @escaping (Bool) -> Void, change: @escaping () -> Void, selectChats: @escaping () -> Void) {
        self.setEnabled = setEnabled
        self.change = change
        self.selectChats = selectChats
    }
}

/// Asks for the main passcode and opens the screen in place of the one that asked.
func astraOpenSecondPasscode(context: AccountContext, push: @escaping (ViewController) -> Void, present: @escaping (ViewController) -> Void) {
    guard !AstraHiddenChats.isSecondPasscodeActive else {
        return
    }
    let presentationData = context.sharedContext.currentPresentationData.with { $0 }
    let strings = AstraStrings(presentationData.strings)
    if let settings = try? PasscodeCredentialStore.shared.protectionSettings(), settings.passcode == nil {
        present(textAlertController(context: context, title: strings.secondPasscode, text: strings.secondPasscodeNeedsMain, actions: [
            TextAlertAction(type: .defaultAction, title: presentationData.strings.Common_OK, action: {})
        ]))
        return
    }
    weak var authenticationController: ViewController?
    let controller = settingsPasscodeSessionController(context: context, completion: { result in
        guard case let .success(session) = result else {
            return
        }
        guard let authenticationController, let navigationController = authenticationController.navigationController as? NavigationController else {
            session.invalidate()
            return
        }
        navigationController.replaceTopController(astraSecondPasscodeController(context: context, session: session), animated: true)
    })
    authenticationController = controller
    if let controller {
        push(controller)
    }
}

/// Ends the session with the screen that holds it.
private final class AstraSecondPasscodeSession {
    var value: PasscodeSession

    init(_ value: PasscodeSession) {
        self.value = value
    }

    deinit {
        self.value.invalidate()
    }
}

private func astraSecondPasscodeController(context: AccountContext, session initialSession: PasscodeSession) -> ViewController {
    let session = AstraSecondPasscodeSession(initialSession)
    var pushControllerImpl: ((ViewController) -> Void)?
    var presentControllerImpl: ((ViewController) -> Void)?
    /// Pushes, or replaces the passcode screen that has just let the owner through.
    var showControllerImpl: ((ViewController, ViewController?) -> Void)?
    /// Where the switch was moved to while that is not decided yet. nil shows what is stored: without this in between the
    /// list sees no change and leaves the switch where the finger put it.
    let refresh = ValuePromise<Bool?>(nil, ignoreRepeated: false)

    let presentError: (String) -> Void = { text in
        let presentationData = context.sharedContext.currentPresentationData.with { $0 }
        presentControllerImpl?(textAlertController(context: context, title: nil, text: text, actions: [
            TextAlertAction(type: .defaultAction, title: presentationData.strings.Common_OK, action: {})
        ]))
    }

    // The session lasts five minutes and ends when the app is left, so the passcode may have to be entered again.
    let withSession: (@escaping (PasscodeSession, ViewController?) -> Void) -> Void = { f in
        if (try? PasscodeCredentialStore.shared.validate(session.value, scope: .settings)) != nil {
            f(session.value, nil)
            return
        }
        weak var authenticationController: ViewController?
        let controller = settingsPasscodeSessionController(context: context, completion: { result in
            guard case let .success(value) = result else {
                refresh.set(nil)
                return
            }
            session.value.invalidate()
            session.value = value
            f(value, authenticationController)
        })
        authenticationController = controller
        if let controller {
            pushControllerImpl?(controller)
        } else {
            refresh.set(nil)
        }
    }

    let selectChats: () -> Void = {
        guard !AstraHiddenChats.isSecondPasscodeActive else {
            return
        }
        let presentationData = context.sharedContext.currentPresentationData.with { $0 }
        let strings = AstraStrings(presentationData.strings)
        let controller = context.sharedContext.makeContactMultiselectionController(ContactMultiselectionControllerParams(context: context, mode: .chatSelection(ContactMultiselectionControllerMode.ChatSelection(
            title: strings.secondPasscodeChats,
            searchPlaceholder: presentationData.strings.Common_Search,
            selectedChats: Set(AstraHiddenChats.secondPasscodeChats.map { EnginePeer.Id($0) }),
            additionalCategories: nil,
            chatListFilters: nil,
            onlyUsers: false,
            disableChannels: false,
            disableBots: false
        )), alwaysEnabled: true))
        controller.navigationPresentation = .modal
        let _ = (controller.result
        |> take(1)
        |> deliverOnMainQueue).start(next: { [weak controller] result in
            guard case let .result(peerIds, _) = result else {
                return
            }
            if !AstraHiddenChats.isSecondPasscodeActive {
                AstraHiddenChats.setSecondPasscodeChats(peerIds.compactMap { peerId -> Int64? in
                    if case let .peer(id) = peerId {
                        return id.toInt64()
                    }
                    return nil
                })
                refresh.set(nil)
            }
            controller?.dismiss()
        })
        pushControllerImpl?(controller)
    }

    let setUp: (Bool) -> Void = { change in
        withSession { _, authenticationController in
            guard let kind = (try? PasscodeCredentialStore.shared.protectionSettings())?.passcode?.kind else {
                refresh.set(nil)
                return
            }
            let type: PasscodeEntryFieldType
            switch kind {
            case .digits4: type = .digits4
            case .digits6: type = .digits6
            case .alphanumeric: type = .alphanumeric
            }
            let controller = PasscodeSetupController(context: context, mode: .setup(change: change, type), allowsTypeSelection: false)
            controller.title = AstraStrings(context.sharedContext.currentPresentationData.with { $0 }.strings).secondPasscode
            controller.setupCancelled = {
                // The switch goes back when nothing was set.
                refresh.set(nil)
            }
            var isSaving = false
            controller.complete = { [weak controller] code, _ in
                guard let controller, !isSaving else {
                    return
                }
                isSaving = true
                controller.updateSetupInputEnabled(false)
                let currentSession = session.value
                DispatchQueue.global(qos: .userInitiated).async { [weak controller] in
                    let result = Result { try PasscodeCredentialStore.shared.setSecondPasscode(code, kind: kind, session: currentSession) }
                    DispatchQueue.main.async {
                        guard let controller, let navigationController = controller.navigationController as? NavigationController else {
                            return
                        }
                        let strings = AstraStrings(context.sharedContext.currentPresentationData.with { $0 }.strings)
                        let _ = navigationController.popViewController(animated: true)
                        refresh.set(nil)
                        switch result {
                        case .success:
                            if AstraHiddenChats.secondPasscodeChats.isEmpty {
                                // Without chats the second passcode hides nothing.
                                Queue.mainQueue().after(0.6, {
                                    selectChats()
                                })
                            }
                        case let .failure(error):
                            presentError((error as? PasscodeError) == .invalidCode ? strings.secondPasscodeSame : strings.secondPasscodeFailed)
                        }
                    }
                }
            }
            showControllerImpl?(controller, authenticationController)
        }
    }

    let arguments = AstraSecondPasscodeArguments(setEnabled: { value in
        refresh.set(value)
        if value {
            setUp(false)
            return
        }
        let presentationData = context.sharedContext.currentPresentationData.with { $0 }
        let strings = AstraStrings(presentationData.strings)
        presentControllerImpl?(textAlertController(context: context, title: strings.secondPasscodeTurnOff, text: strings.secondPasscodeTurnOffText, actions: [
            TextAlertAction(type: .genericAction, title: presentationData.strings.Common_Cancel, action: {
                refresh.set(nil)
            }),
            TextAlertAction(type: .destructiveAction, title: strings.secondPasscodeTurnOff, action: {
                withSession { value, authenticationController in
                    do {
                        try PasscodeCredentialStore.shared.removeSecondPasscode(session: value)
                        AstraHiddenChats.removeSecondPasscodeChats()
                    } catch {
                        presentError(strings.secondPasscodeFailed)
                    }
                    if let authenticationController, let navigationController = authenticationController.navigationController as? NavigationController {
                        let _ = navigationController.popViewController(animated: true)
                    }
                    refresh.set(nil)
                }
            })
        ], dismissOnOutsideTap: false))
    }, change: {
        setUp(true)
    }, selectChats: selectChats)

    let signal = combineLatest(queue: .mainQueue(), context.sharedContext.presentationData, refresh.get())
    |> map { presentationData, movedTo -> (ItemListControllerState, (ItemListNodeState, Any)) in
        let strings = AstraStrings(presentationData.strings)
        let isOn = (try? PasscodeCredentialStore.shared.hasSecondPasscode()) ?? false
        let count = AstraHiddenChats.secondPasscodeChats.count
        var entries: [AstraSecondPasscodeEntry] = []
        entries.append(.enabled(strings.secondPasscode, movedTo ?? isOn))
        if isOn {
            entries.append(.change(strings.secondPasscodeChange))
        }
        entries.append(.enabledNote(strings.secondPasscodeNote))
        // Changing the kind of the main passcode turns the second one off and keeps its chats.
        if isOn || count != 0 {
            entries.append(.chats(strings.secondPasscodeChats, count == 0 ? strings.lockedChatsNone : "\(count)"))
            entries.append(.chatsNote(strings.secondPasscodeChatsNote))
        }
        entries.append(.rules(strings.secondPasscodeRules))
        let controllerState = ItemListControllerState(presentationData: ItemListPresentationData(presentationData), title: .text(strings.secondPasscode), leftNavigationButton: nil, rightNavigationButton: nil, backNavigationButton: ItemListBackButton(title: presentationData.strings.Common_Back))
        let listState = ItemListNodeState(presentationData: ItemListPresentationData(presentationData), entries: entries, style: .blocks, animateChanges: true)
        return (controllerState, (listState, arguments))
    }

    let controller = ItemListController(context: context, state: signal)
    pushControllerImpl = { [weak controller] c in
        (controller?.navigationController as? NavigationController)?.pushViewController(c)
    }
    showControllerImpl = { [weak controller] c, replaced in
        guard let navigationController = controller?.navigationController as? NavigationController else {
            return
        }
        if let replaced, navigationController.topViewController === replaced {
            navigationController.replaceTopController(c, animated: true)
        } else {
            navigationController.pushViewController(c)
        }
    }
    presentControllerImpl = { [weak controller] c in
        controller?.present(c, in: .window(.root))
    }
    return controller
}
