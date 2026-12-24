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
        return value.map { "\(name): \($0)\(AstraOwnProfile.markSuffix(isOwn: true))" } ?? name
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
        button(title(strings.ownProfileWallet, values.wallet.map { AstraOwnProfile.gramsText($0, decimalSeparator: presentationData.dateTimeFormat.decimalSeparator) }), {
            astraOwnProfilePrompt(context: context, title: strings.ownProfileWallet, message: strings.ownProfileWalletHint, value: values.wallet.map { AstraOwnProfile.gramsText($0, decimalSeparator: presentationData.dateTimeFormat.decimalSeparator) }, keyboardType: .decimalPad, apply: { text in
                guard let nanograms = AstraOwnProfile.parseGrams(text), nanograms > 0 else {
                    return false
                }
                AstraOwnProfile.update(accountPeerId: accountPeerId, { $0.wallet = nanograms })
                AstraVisualGifts.sendProfile(context: context)
                return true
            }, clear: {
                AstraOwnProfile.update(accountPeerId: accountPeerId, { $0.wallet = nil })
                AstraVisualGifts.sendProfile(context: context)
            })
        }),
        button(title(strings.ownProfileUsernames, values.usernames.map { names in names.count == 1 ? "@\(names[0])" : "\(names.count)" }), {
            astraOwnProfilePrompt(context: context, title: strings.ownProfileUsernames, message: strings.ownProfileUsernamesHint, value: values.usernames.map { $0.map { "@\($0)" }.joined(separator: " ") }, keyboardType: .asciiCapable, apply: { text in
                guard let names = AstraOwnProfile.parseUsernames(text) else {
                    return false
                }
                astraSetVisualUsernames(context: context, names: names)
                return true
            }, clear: {
                AstraOwnProfile.update(accountPeerId: accountPeerId, {
                    $0.usernames = nil
                    $0.freeUsernames = nil
                })
                AstraVisualGifts.sendProfile(context: context)
            })
        }),
        button(values.isChecked == true ? strings.ownProfileCheckOff : strings.ownProfileCheckOn, {
            let isChecked = values.isChecked != true
            AstraOwnProfile.update(accountPeerId: accountPeerId, { $0.isChecked = isChecked ? true : nil })
            AstraVisualGifts.sendProfile(context: context)
            AstraHaptics.success()
            if isChecked {
                astraToast(context: context, strings.ownProfileCheckAdded)
            }
        }),
        button(title(strings.ownProfileAwards, (values.awards?.count ?? 0) + (values.tag == nil ? 0 : 1) == 0 ? nil : "\((values.awards?.count ?? 0) + (values.tag == nil ? 0 : 1))"), {
            Queue.mainQueue().after(0.35, {
                astraVisualAwardsMenu(context: context, present: present)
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
            AstraVisualGifts.sendProfile(context: context)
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

/// The awards Telegram gives, each a number of the user's own (`AstraVisualAward`), and a member tag.
private func astraVisualAwardsMenu(context: AccountContext, present: @escaping (ViewController) -> Void) {
    let presentationData = context.sharedContext.currentPresentationData.with { $0 }
    let strings = AstraStrings(presentationData.strings)
    let accountPeerId = context.account.peerId
    let values = AstraOwnProfile.values(accountPeerId: accountPeerId)
    let sheet = ActionSheetController(presentationData: presentationData)
    func set(_ award: AstraVisualAward, _ value: Int64?) {
        AstraOwnProfile.update(accountPeerId: accountPeerId, { values in
            var awards = values.awards ?? [:]
            awards[award.rawValue] = value
            values.awards = awards.isEmpty ? nil : awards
        })
        if award.isShared {
            AstraVisualGifts.sendProfile(context: context)
        }
    }
    var items: [ActionSheetItem] = [ActionSheetTextItem(title: strings.ownProfileAwardsText)]
    for award in AstraVisualAward.allCases {
        let value = values.awards?[award.rawValue]
        let name = strings.awardName(award)
        items.append(ActionSheetButtonItem(title: value.map { "\(name): \($0)\(AstraOwnProfile.markSuffix(isOwn: true))" } ?? name, color: .accent, action: { [weak sheet] in
            sheet?.dismissAnimated()
            astraOwnProfilePrompt(context: context, title: name, message: strings.ownProfileAwardHint(award), value: value.map { "\($0)" }, keyboardType: .numberPad, apply: { text in
                guard let number = AstraOwnProfile.parseAward(text, award) else {
                    return false
                }
                set(award, number)
                return true
            }, clear: {
                set(award, nil)
            })
        }))
    }
    items.append(ActionSheetButtonItem(title: values.tag.map { "\(strings.ownProfileTag): \($0)\(AstraOwnProfile.markSuffix(isOwn: true))" } ?? strings.ownProfileTag, color: .accent, action: { [weak sheet] in
        sheet?.dismissAnimated()
        astraOwnProfilePrompt(context: context, title: strings.ownProfileTag, message: strings.ownProfileTagHint, value: values.tag, keyboardType: .default, apply: { text in
            guard let tag = AstraOwnProfile.parseTag(text) else {
                return false
            }
            AstraOwnProfile.update(accountPeerId: accountPeerId, { $0.tag = tag })
            AstraVisualGifts.sendProfile(context: context)
            return true
        }, clear: {
            AstraOwnProfile.update(accountPeerId: accountPeerId, { $0.tag = nil })
            AstraVisualGifts.sendProfile(context: context)
        })
    }))
    sheet.setItemGroups([ActionSheetItemGroup(items: items), ActionSheetItemGroup(items: [
        ActionSheetButtonItem(title: presentationData.strings.Common_Cancel, color: .accent, font: .bold, action: { [weak sheet] in
            sheet?.dismissAnimated()
        })
    ])])
    present(sheet)
}

/// Shows `names` on the own profile at once, then asks Telegram about each: only a name nobody has goes to other people, so
/// nobody can pass for somebody else with it.
private func astraSetVisualUsernames(context: AccountContext, names: [String]) {
    let accountPeerId = context.account.peerId
    AstraOwnProfile.update(accountPeerId: accountPeerId, {
        $0.usernames = names
        $0.freeUsernames = nil
    })
    let checks = names.map { name in
        return context.engine.peers.addressNameAvailability(domain: .account, name: name)
        |> take(1)
        |> map { result -> String? in
            return result == .available ? name : nil
        }
        |> timeout(15.0, queue: Queue.mainQueue(), alternate: .single(nil))
    }
    let _ = (combineLatest(checks)
    |> take(1)
    |> deliverOnMainQueue).start(next: { result in
        // Changed again meanwhile: the later check answers.
        guard AstraOwnProfile.values(accountPeerId: accountPeerId).usernames == names else {
            return
        }
        let free = result.compactMap { $0 }
        AstraOwnProfile.update(accountPeerId: accountPeerId, { $0.freeUsernames = free.isEmpty ? nil : free })
        AstraVisualGifts.sendProfile(context: context)
        let taken = names.filter { !free.contains($0) }
        if !taken.isEmpty {
            let strings = AstraStrings(context.sharedContext.currentPresentationData.with { $0 }.strings)
            astraToast(context: context, strings.ownProfileUsernamesTaken(taken.map { "@\($0)" }.joined(separator: ", ")))
        }
    })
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

/// A tap on a made-up balance: that it is one, and the real balance (`real`, with its currency).
public func astraExplainCustomBalance(context: AccountContext, real: String) {
    let strings = AstraStrings(context.sharedContext.currentPresentationData.with { $0 }.strings)
    astraToast(context: context, strings.ownProfileBalanceExplanation(real: real))
}
