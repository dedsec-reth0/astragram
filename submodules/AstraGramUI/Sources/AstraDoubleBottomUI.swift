import Foundation
import UIKit
import Display
import SwiftSignalKit
import TelegramCore
import TelegramPresentationData
import AccountContext
import PresentationDataUtils
import ComponentFlow
import AlertComponent
import AlertMultilineInputFieldComponent

/// Writing and reading a message with a second bottom (`AstraDoubleBottom`).

private let astraDoubleBottomNoteKey = "astragram.doubleBottom.noteShown"
/// What fits in one message beside a short cover, in Russian or English.
private let astraDoubleBottomMaxLength = 1500

/// Asks for the text to hide inside `cover` and gives `send` what to put after it. With Plus only.
public func astraComposeDoubleBottom(context: AccountContext, cover: String, send: @escaping (String) -> Void) {
    let strings = AstraStrings(context.sharedContext.currentPresentationData.with { $0 }.strings)
    astraWithPlus(context: context, title: strings.doubleBottom, text: strings.doubleBottomNeedsPlus, action: {
        if UserDefaults.standard.bool(forKey: astraDoubleBottomNoteKey) {
            astraPromptDoubleBottom(context: context, cover: cover, send: send)
        } else {
            astraConfirm(context: context, title: strings.doubleBottom, text: strings.doubleBottomNote, action: strings.doubleBottomNext, isDestructive: false, confirmed: {
                UserDefaults.standard.set(true, forKey: astraDoubleBottomNoteKey)
                // While the note is still closing, the keyboard would close with it.
                Queue.mainQueue().after(0.4, {
                    astraPromptDoubleBottom(context: context, cover: cover, send: send)
                })
            })
        }
    })
}

private func astraPromptDoubleBottom(context: AccountContext, cover: String, send: @escaping (String) -> Void) {
    let presentationData = context.sharedContext.currentPresentationData.with { $0 }
    let strings = AstraStrings(presentationData.strings)
    let inputState = AlertMultilineInputFieldComponent.ExternalState()
    let shownCover = cover.count > 60 ? String(cover.prefix(60)) + "…" : cover
    let content: [AnyComponentWithIdentity<AlertComponentEnvironment>] = [
        AnyComponentWithIdentity(id: "title", component: AnyComponent(AlertTitleComponent(title: strings.doubleBottom))),
        AnyComponentWithIdentity(id: "text", component: AnyComponent(AlertTextComponent(content: .plain(strings.doubleBottomPrompt(cover: shownCover))))),
        AnyComponentWithIdentity(id: "input", component: AnyComponent(AlertMultilineInputFieldComponent(
            context: context,
            placeholder: strings.doubleBottomPlaceholder,
            characterLimit: astraDoubleBottomMaxLength,
            // A long text scrolls inside: the buttons stay above the keyboard.
            maxHeight: 120.0,
            isInitiallyFocused: true,
            externalState: inputState
        )))
    ]
    let controller = AlertScreen(
        configuration: AlertScreen.Configuration(allowInputInset: true),
        content: content,
        actions: [
            .init(title: presentationData.strings.Common_Cancel),
            .init(title: strings.send, type: .default, action: {
                guard let tail = AstraDoubleBottom.tail(secret: inputState.value.string) else {
                    return
                }
                guard AstraDoubleBottom.fits(cover: cover, tail: tail) else {
                    astraToast(context: context, strings.doubleBottomTooLong)
                    return
                }
                send(tail)
            })
        ],
        updatedPresentationData: (presentationData, context.sharedContext.presentationData)
    )
    context.sharedContext.mainWindow?.present(controller, on: .root, blockInteraction: false, completion: {})
}

/// Shows the hidden text. Closed with one tap, and nothing of it stays on the screen.
public func astraShowDoubleBottom(context: AccountContext, secret: String, canCopy: Bool) {
    let presentationStrings = context.sharedContext.currentPresentationData.with { $0 }.strings
    let strings = AstraStrings(presentationStrings)
    // An alert does not scroll.
    if secret.count > 400 || secret.filter({ $0 == "\n" }).count > 10 {
        let controller = AstraTextResultController(title: strings.doubleBottom, isRussian: strings.isRussian, load: { completion in
            completion(.success(secret))
        })
        astraPresentNative(controller.wrapped(), in: context.sharedContext.mainWindow?.viewController?.view.window)
        return
    }
    var actions: [TextAlertAction] = []
    if canCopy {
        actions.append(TextAlertAction(type: .genericAction, title: presentationStrings.Conversation_ContextMenuCopy, action: {
            UIPasteboard.general.string = secret
            astraToast(context: context, strings.copied)
        }))
    }
    actions.append(TextAlertAction(type: .defaultAction, title: presentationStrings.Common_OK, action: {}))
    context.sharedContext.mainWindow?.present(textAlertController(context: context, title: strings.doubleBottom, text: secret, actions: actions), on: .root, blockInteraction: false, completion: {})
}
