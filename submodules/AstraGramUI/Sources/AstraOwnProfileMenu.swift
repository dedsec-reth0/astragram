import Foundation
import UIKit
import Display
import SwiftSignalKit
import TelegramCore
import TelegramPresentationData
import AccountContext
import UndoUI

/// AstraGram: the menu a triple tap on the own name opens (Settings and "My Profile"): made-up balances, rating and
/// number, and the plugins. `present` shows a sheet over the screen, `push` opens a screen.
public func astraOwnProfileMenu(context: AccountContext, present: @escaping (ViewController) -> Void, push: @escaping (ViewController) -> Void) {
    let presentationData = context.sharedContext.currentPresentationData.with { $0 }
    let strings = AstraStrings(presentationData.strings)
    let accountPeerId = context.account.peerId
    let values = AstraOwnProfile.values(accountPeerId: accountPeerId)

    func title(_ name: String, _ value: String?) -> String {
        return value.map { "\(name): \($0) \(AstraOwnProfile.mark)" } ?? name
    }

    let sheet = ActionSheetController(presentationData: presentationData)
    func button(_ title: String, color: ActionSheetButtonColor = .accent, _ action: @escaping () -> Void) -> ActionSheetButtonItem {
        return ActionSheetButtonItem(title: title, color: color, action: { [weak sheet] in
            sheet?.dismissAnimated()
            action()
        })
    }
    var items: [ActionSheetItem] = [
        ActionSheetTextItem(title: strings.ownProfileMenuText),
        button(title(strings.ownProfileStars, values.stars.map { "\($0)" }), {
            astraOwnProfilePrompt(context: context, title: strings.ownProfileStars, message: strings.ownProfileLocalHint, value: values.stars.map { "\($0)" }, keyboardType: .numberPad, apply: { text in
                guard let stars = AstraOwnProfile.parseStars(text) else {
                    return false
                }
                AstraOwnProfile.update(accountPeerId: accountPeerId, { $0.stars = stars })
                return true
            }, clear: {
                AstraOwnProfile.update(accountPeerId: accountPeerId, { $0.stars = nil })
            })
        }),
        button(title(strings.ownProfileGrams, values.nanograms.map { AstraOwnProfile.gramsText($0, decimalSeparator: presentationData.dateTimeFormat.decimalSeparator) }), {
            astraOwnProfilePrompt(context: context, title: strings.ownProfileGrams, message: strings.ownProfileLocalHint, value: values.nanograms.map { AstraOwnProfile.gramsText($0, decimalSeparator: presentationData.dateTimeFormat.decimalSeparator) }, keyboardType: .decimalPad, apply: { text in
                guard let nanograms = AstraOwnProfile.parseGrams(text) else {
                    return false
                }
                AstraOwnProfile.update(accountPeerId: accountPeerId, { $0.nanograms = nanograms })
                return true
            }, clear: {
                AstraOwnProfile.update(accountPeerId: accountPeerId, { $0.nanograms = nil })
            })
        }),
        button(title(strings.ownProfileRating, values.rating.map { "\($0)" }), {
            astraOwnProfilePrompt(context: context, title: strings.ownProfileRating, message: strings.ownProfileRatingHint, value: values.rating.map { "\($0)" }, keyboardType: .numberPad, apply: { text in
                guard let rating = AstraOwnProfile.parseRating(text) else {
                    return false
                }
                AstraOwnProfile.update(accountPeerId: accountPeerId, { $0.rating = rating })
                AstraVisualGifts.sendRating(context: context)
                return true
            }, clear: {
                AstraOwnProfile.update(accountPeerId: accountPeerId, { $0.rating = nil })
                AstraVisualGifts.sendRating(context: context)
            })
        }),
        button(title(values.phone == nil ? strings.ownProfileAddPhone : strings.ownProfilePhone, values.phone), {
            astraOwnProfilePrompt(context: context, title: strings.ownProfilePhone, message: strings.ownProfileLocalHint, value: values.phone, keyboardType: .numbersAndPunctuation, apply: { text in
                guard let phone = AstraOwnProfile.parsePhone(text) else {
                    return false
                }
                AstraOwnProfile.update(accountPeerId: accountPeerId, { $0.phone = phone })
                return true
            }, clear: {
                AstraOwnProfile.update(accountPeerId: accountPeerId, { $0.phone = nil })
            })
        }),
        button(strings.plugins, {
            push(astraPluginsController(context: context))
        })
    ]
    if !values.isEmpty {
        items.append(button(strings.ownProfileReset, color: .destructive, {
            let hadRating = values.rating != nil
            AstraOwnProfile.update(accountPeerId: accountPeerId, { $0 = AstraOwnProfileValues() })
            if hadRating {
                AstraVisualGifts.sendRating(context: context)
            }
            AstraHaptics.success()
        }))
    }
    sheet.setItemGroups([ActionSheetItemGroup(items: items), ActionSheetItemGroup(items: [
        ActionSheetButtonItem(title: presentationData.strings.Common_Cancel, color: .accent, font: .bold, action: { [weak sheet] in
            sheet?.dismissAnimated()
        })
    ])])
    AstraHaptics.toggle()
    present(sheet)
}

/// Asks for one value; an empty field brings Telegram's own back (`clear`). `apply` returns false for a text it cannot
/// take, and nothing changes then.
private func astraOwnProfilePrompt(context: AccountContext, title: String, message: String, value: String?, keyboardType: UIKeyboardType, apply: @escaping (String) -> Bool, clear: @escaping () -> Void) {
    guard let top = astraTopViewController() else {
        return
    }
    let presentationData = context.sharedContext.currentPresentationData.with { $0 }
    let strings = AstraStrings(presentationData.strings)
    let alert = UIAlertController(title: title, message: message, preferredStyle: .alert)
    alert.addTextField(configurationHandler: { field in
        field.text = value
        field.keyboardType = keyboardType
        field.clearButtonMode = .whileEditing
        field.autocorrectionType = .no
    })
    alert.addAction(UIAlertAction(title: presentationData.strings.Common_Cancel, style: .cancel))
    alert.addAction(UIAlertAction(title: presentationData.strings.Common_Done, style: .default, handler: { [weak alert] _ in
        let text = (alert?.textFields?.first?.text ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        if text.isEmpty {
            clear()
        } else if !apply(text) {
            astraToast(context: context, strings.ownProfileBadValue)
            return
        }
        AstraHaptics.success()
    }))
    top.present(alert, animated: true)
}

/// A tap on a made-up rating: whose it is, and Telegram's own level when there is one.
public func astraExplainCustomRating(context: AccountContext, isOwn: Bool, realLevel: Int32?) {
    let strings = AstraStrings(context.sharedContext.currentPresentationData.with { $0 }.strings)
    astraToast(context: context, strings.customRatingExplanation(isOwn: isOwn, realLevel: realLevel))
}

/// The "copied" note under a made-up number.
public func astraCopiedToast(context: AccountContext, _ text: String) {
    let presentationData = context.sharedContext.currentPresentationData.with { $0 }
    context.sharedContext.mainWindow?.present(UndoOverlayController(presentationData: presentationData, content: .copy(text: text), elevatedLayout: false, action: { _ in return false }), on: .root, blockInteraction: false, completion: {})
}
