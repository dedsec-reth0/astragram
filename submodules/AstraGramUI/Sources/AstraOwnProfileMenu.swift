import Foundation
import UIKit
import Display
import SwiftSignalKit
import TelegramCore
import TelegramPresentationData
import AccountContext
import ItemListUI
import PresentationDataUtils
import ComponentFlow
import AlertComponent
import AlertInputFieldComponent

private enum AstraOwnProfileRow: Int {
    case stars
    case grams
    case wallet
    case money
    case rating
    case progress
    case phone
    case phonePrice
    case channel
    case checkStyle
    case usernames
    case check
    case awards
    case plugins
    case reset
}

private final class AstraOwnProfileArguments {
    let context: AccountContext
    let open: (AstraOwnProfileRow) -> Void
    let openAward: (AstraVisualAward) -> Void
    let openTag: () -> Void
    let setChecked: (Bool) -> Void

    init(context: AccountContext, open: @escaping (AstraOwnProfileRow) -> Void = { _ in }, openAward: @escaping (AstraVisualAward) -> Void = { _ in }, openTag: @escaping () -> Void = {}, setChecked: @escaping (Bool) -> Void = { _ in }) {
        self.context = context
        self.open = open
        self.openAward = openAward
        self.openTag = openTag
        self.setChecked = setChecked
    }
}

/// The rows of both screens, in the order they are listed (`index`).
private enum AstraOwnProfileEntry: ItemListNodeEntry {
    case header(section: Int32, index: Int, text: String)
    case value(section: Int32, index: Int, row: AstraOwnProfileRow, title: String, label: String)
    case check(section: Int32, index: Int, title: String, value: Bool)
    case award(section: Int32, index: Int, award: AstraVisualAward, title: String, label: String)
    case tag(section: Int32, index: Int, title: String, label: String)
    case reset(section: Int32, index: Int, title: String)
    case footer(section: Int32, index: Int, text: String)

    var section: ItemListSectionId {
        switch self {
        case let .header(section, _, _), let .value(section, _, _, _, _), let .check(section, _, _, _), let .award(section, _, _, _, _), let .tag(section, _, _, _), let .reset(section, _, _), let .footer(section, _, _):
            return section
        }
    }

    var stableId: Int {
        switch self {
        case let .header(_, index, _), let .value(_, index, _, _, _), let .check(_, index, _, _), let .award(_, index, _, _, _), let .tag(_, index, _, _), let .reset(_, index, _), let .footer(_, index, _):
            return index
        }
    }

    static func <(lhs: AstraOwnProfileEntry, rhs: AstraOwnProfileEntry) -> Bool {
        return lhs.stableId < rhs.stableId
    }

    func item(presentationData: ItemListPresentationData, arguments: Any) -> ListViewItem {
        let arguments = arguments as! AstraOwnProfileArguments
        switch self {
        case let .header(_, _, text):
            return ItemListSectionHeaderItem(presentationData: presentationData, text: text, sectionId: self.section)
        case let .value(_, _, row, title, label):
            let icon: UIImage?
            switch row {
            case .stars:
                icon = PresentationResourcesSettings.stars
            case .grams:
                icon = PresentationResourcesSettings.ton
            case .wallet:
                icon = PresentationResourcesSettings.balance
            case .rating:
                icon = PresentationResourcesSettings.stats
            case .phone:
                icon = PresentationResourcesSettings.recentCalls
            case .usernames:
                icon = PresentationResourcesSettings.links
            case .awards:
                icon = PresentationResourcesSettings.premiumGift
            case .plugins:
                icon = PresentationResourcesSettings.astraGram
            case .money:
                icon = PresentationResourcesSettings.money
            case .progress:
                icon = PresentationResourcesSettings.stats
            case .phonePrice:
                icon = PresentationResourcesSettings.ton
            case .channel:
                icon = PresentationResourcesSettings.channels
            case .checkStyle:
                icon = PresentationResourcesSettings.astraCheck
            case .check, .reset:
                icon = nil
            }
            // A price stands under its title: beside it, AstraGram's name would be cut off.
            let labelStyle: ItemListDisclosureLabelStyle = row == .phonePrice && !label.isEmpty ? .detailText : .text
            return ItemListDisclosureItem(presentationData: presentationData, systemStyle: .glass, icon: icon, title: title, label: label, labelStyle: labelStyle, sectionId: self.section, style: .blocks, action: {
                arguments.open(row)
            })
        case let .check(_, _, title, value):
            return ItemListSwitchItem(presentationData: presentationData, systemStyle: .glass, icon: PresentationResourcesSettings.astraCheck, title: title, value: value, sectionId: self.section, style: .blocks, updated: { value in
                arguments.setChecked(value)
            })
        case let .award(_, _, award, title, label):
            let icon: UIImage?
            switch award {
            case .boost:
                icon = PresentationResourcesSettings.powerSaving
            case .auction:
                icon = PresentationResourcesSettings.stats
            case .giveaway:
                icon = PresentationResourcesSettings.premiumGift
            case .premium:
                icon = PresentationResourcesSettings.premium
            case .channel:
                icon = PresentationResourcesSettings.earnStars
            case .partner:
                icon = PresentationResourcesSettings.affiliateProgram
            }
            return ItemListDisclosureItem(presentationData: presentationData, systemStyle: .glass, icon: icon, title: title, label: label, sectionId: self.section, style: .blocks, action: {
                arguments.openAward(award)
            })
        case let .tag(_, _, title, label):
            return ItemListDisclosureItem(presentationData: presentationData, systemStyle: .glass, icon: PresentationResourcesSettings.privateChats, title: title, label: label, sectionId: self.section, style: .blocks, action: {
                arguments.openTag()
            })
        case let .reset(_, _, title):
            return ItemListActionItem(presentationData: presentationData, systemStyle: .glass, title: title, kind: .destructive, alignment: .natural, sectionId: self.section, style: .blocks, action: {
                arguments.open(.reset)
            })
        case let .footer(_, _, text):
            return ItemListTextItem(presentationData: presentationData, text: .plain(text), sectionId: self.section)
        }
    }
}

/// A screen of `AstraOwnProfileEntry` rows that follows the values.
private func astraOwnProfileListController(context: AccountContext, arguments: AstraOwnProfileArguments, title: @escaping (AstraStrings) -> String, entries: @escaping (AstraOwnProfileValues, PresentationData) -> [AstraOwnProfileEntry]) -> ItemListController {
    let accountPeerId = context.account.peerId
    let signal = combineLatest(queue: .mainQueue(),
        context.sharedContext.presentationData,
        Signal<Void, NoError>.single(Void()) |> then(AstraOwnProfile.changes)
    )
    |> map { presentationData, _ -> (ItemListControllerState, (ItemListNodeState, Any)) in
        let listPresentationData = ItemListPresentationData(presentationData)
        let controllerState = ItemListControllerState(presentationData: listPresentationData, title: .text(title(AstraStrings(presentationData.strings))), leftNavigationButton: nil, rightNavigationButton: nil, backNavigationButton: ItemListBackButton(title: presentationData.strings.Common_Back))
        let listState = ItemListNodeState(presentationData: listPresentationData, entries: entries(AstraOwnProfile.values(accountPeerId: accountPeerId), presentationData), style: .blocks, animateChanges: false)
        return (controllerState, (listState, arguments))
    }
    return ItemListController(context: context, state: signal)
}

/// AstraGram: the screen a triple tap on the own name opens (Settings and "My Profile"): made-up balances, rating and
/// number, and the plugins, laid out as Telegram's settings.
public func astraOwnProfileController(context: AccountContext) -> ViewController {
    let accountPeerId = context.account.peerId
    var pushImpl: ((ViewController) -> Void)?

    let arguments = AstraOwnProfileArguments(context: context, open: { row in
        let presentationData = context.sharedContext.currentPresentationData.with { $0 }
        let strings = AstraStrings(presentationData.strings)
        let decimalSeparator = presentationData.dateTimeFormat.decimalSeparator
        let values = AstraOwnProfile.values(accountPeerId: accountPeerId)
        switch row {
        case .stars:
            astraEditOwnStars(context: context)
        case .grams:
            astraOwnProfilePrompt(context: context, title: strings.ownProfileGrams, message: strings.ownProfileLocalHint, value: values.nanograms.map { AstraOwnProfile.gramsText($0, decimalSeparator: decimalSeparator) }, keyboardType: .decimalPad, apply: { text in
                guard let nanograms = AstraOwnProfile.parseGrams(text) else {
                    return false
                }
                AstraOwnProfile.update(accountPeerId: accountPeerId, { $0.nanograms = nanograms })
                return true
            }, clear: {
                AstraOwnProfile.update(accountPeerId: accountPeerId, {
                    $0.nanograms = nil
                    $0.withdrawnNanograms = nil
                })
            })
        case .wallet:
            astraOwnProfilePrompt(context: context, title: strings.ownProfileWallet, message: strings.ownProfileWalletHint, value: values.wallet.map { AstraOwnProfile.gramsText($0, decimalSeparator: decimalSeparator) }, keyboardType: .decimalPad, apply: { text in
                guard let nanograms = AstraOwnProfile.parseGrams(text), nanograms > 0 else {
                    return false
                }
                AstraOwnProfile.update(accountPeerId: accountPeerId, {
                    $0.wallet = nanograms
                    $0.isWalletPrivate = nil
                })
                AstraVisualGifts.sendProfile(context: context)
                return true
            }, clear: {
                AstraOwnProfile.update(accountPeerId: accountPeerId, { $0.wallet = nil })
                AstraVisualGifts.sendProfile(context: context)
            })
        case .rating:
            astraOwnProfilePrompt(context: context, title: strings.ownProfileRating, message: strings.ownProfileRatingHint, value: values.rating.map { "\($0)" }, keyboardType: .numberPad, apply: { text in
                guard let rating = AstraOwnProfile.parseRating(text) else {
                    return false
                }
                AstraOwnProfile.update(accountPeerId: accountPeerId, { $0.rating = rating })
                AstraVisualGifts.sendRating(context: context)
                return true
            }, clear: {
                AstraOwnProfile.update(accountPeerId: accountPeerId, {
                    $0.rating = nil
                    $0.ratingPoints = nil
                    $0.ratingNext = nil
                })
                AstraVisualGifts.sendRating(context: context)
            })
        case .progress:
            astraOwnProfilePrompt(context: context, title: strings.ownProfileProgress, message: strings.ownProfileProgressHint, value: AstraOwnProfile.ratingProgress(accountPeerId: accountPeerId).map { "\($0.points)/\($0.next)" }, keyboardType: .numbersAndPunctuation, apply: { text in
                guard let progress = AstraOwnProfile.parseProgress(text) else {
                    return false
                }
                AstraOwnProfile.update(accountPeerId: accountPeerId, {
                    $0.ratingPoints = progress.points
                    $0.ratingNext = progress.next
                })
                return true
            }, clear: {
                AstraOwnProfile.update(accountPeerId: accountPeerId, {
                    $0.ratingPoints = nil
                    $0.ratingNext = nil
                })
            })
        case .money:
            pushImpl?(astraMoneyController(context: context))
        case .phonePrice:
            astraAskPhonePrice(context: context)
        case .channel:
            astraOwnProfilePrompt(context: context, title: strings.ownProfileChannel, message: strings.ownProfileChannelHint, value: values.channelName.map { "@\($0)" }, keyboardType: .asciiCapable, apply: { text in
                guard let name = AstraOwnProfile.parseChannel(text) else {
                    return false
                }
                astraSetOwnChannel(context: context, name: name)
                return true
            }, clear: {
                AstraOwnProfile.update(accountPeerId: accountPeerId, {
                    $0.channelId = nil
                    $0.channelName = nil
                })
            })
        case .checkStyle:
            astraPickCheckStyle(context: context)
        case .phone:
            astraEditOwnPhone(context: context)
        case .usernames:
            astraEditOwnUsernames(context: context)
        case .awards:
            pushImpl?(astraVisualAwardsController(context: context))
        case .plugins:
            pushImpl?(astraPluginsController(context: context))
        case .reset:
            let alert = textAlertController(context: context, title: strings.ownProfileResetTitle, text: strings.ownProfileResetText, actions: [
                TextAlertAction(type: .genericAction, title: presentationData.strings.Common_Cancel, action: {}),
                TextAlertAction(type: .destructiveAction, title: strings.ownProfileResetConfirm, action: {
                    let hadRating = AstraOwnProfile.values(accountPeerId: accountPeerId).rating != nil
                    AstraOwnProfile.update(accountPeerId: accountPeerId, { $0 = AstraOwnProfileValues() })
                    AstraGramTransfer.reset(accountPeerId: accountPeerId)
                    AstraStarsHistory.reset(accountPeerId: accountPeerId)
                    if hadRating {
                        AstraVisualGifts.sendRating(context: context)
                    }
                    AstraVisualGifts.sendProfile(context: context)
                    AstraHaptics.success()
                })
            ])
            context.sharedContext.mainWindow?.present(alert, on: .root, blockInteraction: false, completion: {})
        case .check:
            break
        }
    }, setChecked: { isChecked in
        AstraOwnProfile.update(accountPeerId: accountPeerId, {
            $0.isChecked = isChecked ? true : nil
            if !isChecked {
                $0.checkStyle = nil
            }
        })
        AstraVisualGifts.sendProfile(context: context)
        AstraHaptics.success()
        if isChecked {
            let strings = AstraStrings(context.sharedContext.currentPresentationData.with { $0 }.strings)
            astraToast(context: context, strings.ownProfileCheckAdded)
        }
    })

    let controller = astraOwnProfileListController(context: context, arguments: arguments, title: { $0.ownProfileTitle }, entries: { values, presentationData in
        let strings = AstraStrings(presentationData.strings)
        let decimalSeparator = presentationData.dateTimeFormat.decimalSeparator
        let mark = AstraOwnProfile.markSuffix(isOwn: true)
        func label(_ value: String?) -> String {
            return value.map { "\($0)\(mark)" } ?? ""
        }
        let awardCount = (values.awards?.count ?? 0) + (values.tag == nil ? 0 : 1)
        var entries: [AstraOwnProfileEntry] = [
            .header(section: 0, index: 0, text: strings.ownProfileBalancesHeader),
            .value(section: 0, index: 10, row: .stars, title: strings.ownProfileStars, label: label(values.stars.map { "\($0)" })),
            .value(section: 0, index: 20, row: .grams, title: strings.ownProfileGrams, label: label(values.nanograms.map { AstraOwnProfile.gramsText($0, decimalSeparator: decimalSeparator) })),
            .value(section: 0, index: 30, row: .wallet, title: strings.ownProfileWallet, label: label(values.wallet.map { AstraOwnProfile.gramsText($0, decimalSeparator: decimalSeparator) })),
            .header(section: 1, index: 40, text: strings.ownProfileProfileHeader),
            .check(section: 1, index: 50, title: strings.ownProfileCheck, value: values.isChecked == true),
            .value(section: 1, index: 60, row: .rating, title: strings.ownProfileRating, label: label(values.rating.map { "\($0)" })),
            .value(section: 1, index: 70, row: .phone, title: strings.ownProfilePhone, label: label(values.phone)),
            .value(section: 1, index: 80, row: .usernames, title: strings.ownProfileUsernames, label: label(values.usernames.map { names in names.count == 1 ? "@\(names[0])" : "\(names.count)" })),
            .value(section: 1, index: 90, row: .awards, title: strings.ownProfileAwards, label: label(awardCount == 0 ? nil : "\(awardCount)")),
            .footer(section: 1, index: 100, text: strings.ownProfileMenuText),
            .value(section: 2, index: 110, row: .plugins, title: strings.plugins, label: "")
        ]
        // Each beside the row it belongs to; the indices leave room for them.
        entries.append(.value(section: 0, index: 35, row: .money, title: strings.money, label: ""))
        entries.append(.value(section: 1, index: 85, row: .channel, title: strings.ownProfileChannel, label: label(values.channelName.map { "@\($0)" })))
        if values.isChecked == true {
            entries.append(.value(section: 1, index: 55, row: .checkStyle, title: strings.ownProfileCheckStyle, label: strings.checkStyleName(values.checkStyle.flatMap(AstraCheckStyle.init(rawValue:)))))
        }
        if values.rating != nil {
            entries.append(.value(section: 1, index: 65, row: .progress, title: strings.ownProfileProgress, label: label(AstraOwnProfile.ratingProgress(accountPeerId: accountPeerId).map { "\($0.points)/\($0.next)" })))
        }
        if values.phone != nil {
            entries.append(.value(section: 1, index: 75, row: .phonePrice, title: strings.ownProfilePhonePrice, label: astraPhonePriceText(context: context) ?? ""))
        }
        entries.sort()
        if !values.isEmpty {
            entries.append(.reset(section: 3, index: 120, title: strings.ownProfileReset))
        }
        return entries
    })
    pushImpl = { [weak controller] c in
        controller?.push(c)
    }
    return controller
}

/// Asks for the Stars balance; Telegram opens its purchase screen in the same places.
func astraEditOwnStars(context: AccountContext) {
    let accountPeerId = context.account.peerId
    let strings = AstraStrings(context.sharedContext.currentPresentationData.with { $0 }.strings)
    let values = AstraOwnProfile.values(accountPeerId: accountPeerId)
    astraOwnProfilePrompt(context: context, title: strings.ownProfileStars, message: strings.ownProfileLocalHint, value: values.stars.map { "\($0)" }, keyboardType: .numberPad, apply: { text in
        guard let stars = AstraOwnProfile.parseStars(text) else {
            return false
        }
        // As it is now: a purchase may have gone through while the question was open.
        let previous = AstraVisualStars.balance(accountPeerId: accountPeerId)
        AstraOwnProfile.update(accountPeerId: accountPeerId, { $0.stars = stars })
        AstraStarsHistory.noteBalance(from: previous, to: stars, date: Int32(Date().timeIntervalSince1970), accountPeerId: accountPeerId)
        return true
    }, clear: {
        let previous = AstraVisualStars.balance(accountPeerId: accountPeerId)
        AstraOwnProfile.update(accountPeerId: accountPeerId, { $0.stars = nil })
        AstraStarsHistory.noteBalance(from: previous, to: 0, date: Int32(Date().timeIntervalSince1970), accountPeerId: accountPeerId)
    })
}

/// Asks for the number on the own profile, as Telegram's "Change Number".
public func astraEditOwnPhone(context: AccountContext) {
    let accountPeerId = context.account.peerId
    let strings = AstraStrings(context.sharedContext.currentPresentationData.with { $0 }.strings)
    let values = AstraOwnProfile.values(accountPeerId: accountPeerId)
    astraOwnProfilePrompt(context: context, title: strings.ownProfilePhone, message: strings.ownProfileLocalHint, value: values.phone, keyboardType: .numbersAndPunctuation, apply: { text in
        guard let phone = AstraOwnProfile.parsePhone(text) else {
            return false
        }
        AstraOwnProfile.update(accountPeerId: accountPeerId, { $0.phone = phone })
        return true
    }, clear: {
        AstraOwnProfile.update(accountPeerId: accountPeerId, {
            $0.phone = nil
            $0.phonePrice = nil
        })
    })
}

/// Asks for the added usernames, as Telegram's "Edit Username".
public func astraEditOwnUsernames(context: AccountContext) {
    let accountPeerId = context.account.peerId
    let strings = AstraStrings(context.sharedContext.currentPresentationData.with { $0 }.strings)
    let values = AstraOwnProfile.values(accountPeerId: accountPeerId)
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
}

/// The signs that can stand beside the name in place of the check mark.
func astraPickCheckStyle(context: AccountContext) {
    let accountPeerId = context.account.peerId
    let presentationData = context.sharedContext.currentPresentationData.with { $0 }
    let strings = AstraStrings(presentationData.strings)
    let current = AstraOwnProfile.values(accountPeerId: accountPeerId).checkStyle.flatMap(AstraCheckStyle.init(rawValue:))
    let actionSheet = ActionSheetController(presentationData: presentationData)
    var items: [ActionSheetItem] = [ActionSheetTextItem(title: strings.ownProfileCheckStyleHint)]
    let styles: [AstraCheckStyle?] = [nil] + AstraCheckStyle.allCases.map { $0 }
    for style in styles {
        let symbol: String
        switch style {
        case nil:
            symbol = "✔️"
        case .star:
            symbol = "⭐️"
        case .crown:
            symbol = "👑"
        case .heart:
            symbol = "❤️"
        case .bolt:
            symbol = "⚡️"
        case .flame:
            symbol = "🔥"
        case .diamond:
            symbol = "♦️"
        case .moon:
            symbol = "🌙"
        case .music:
            symbol = "🎵"
        }
        items.append(ActionSheetButtonItem(title: "\(symbol) \(strings.checkStyleName(style))", font: style == current ? .bold : .default, action: { [weak actionSheet] in
            actionSheet?.dismissAnimated()
            AstraOwnProfile.update(accountPeerId: accountPeerId, { $0.checkStyle = style?.rawValue })
            AstraVisualGifts.sendProfile(context: context)
            AstraHaptics.success()
        }))
    }
    actionSheet.setItemGroups([ActionSheetItemGroup(items: items), ActionSheetItemGroup(items: [
        ActionSheetButtonItem(title: presentationData.strings.Common_Cancel, font: .bold, action: { [weak actionSheet] in
            actionSheet?.dismissAnimated()
        })
    ])])
    context.sharedContext.mainWindow?.present(actionSheet, on: .root, blockInteraction: false, completion: {})
}

/// Finds the channel and puts it on the own profile, on this device only.
private func astraSetOwnChannel(context: AccountContext, name: String) {
    let accountPeerId = context.account.peerId
    let _ = (context.engine.peers.resolvePeerByName(name: name, referrer: nil)
    |> mapToSignal { result -> Signal<EnginePeer?, NoError> in
        guard case let .result(peer) = result else {
            return .complete()
        }
        return .single(peer)
    }
    |> take(1)
    |> timeout(15.0, queue: Queue.mainQueue(), alternate: .single(nil))
    |> deliverOnMainQueue).start(next: { peer in
        guard let peer, case let .channel(channel) = peer, case .broadcast = channel.info else {
            astraToast(context: context, AstraStrings(context.sharedContext.currentPresentationData.with { $0 }.strings).ownProfileChannelNotFound)
            return
        }
        AstraOwnProfile.update(accountPeerId: accountPeerId, {
            $0.channelId = peer.id.toInt64()
            $0.channelName = name
        })
    })
}

/// Asks for an award's number, or for the member tag (`award` is nil).
func astraEditOwnAward(context: AccountContext, award: AstraVisualAward?) {
    let accountPeerId = context.account.peerId
    let strings = AstraStrings(context.sharedContext.currentPresentationData.with { $0 }.strings)
    guard let award else {
        astraOwnProfilePrompt(context: context, title: strings.ownProfileTag, message: strings.ownProfileTagHint, value: AstraOwnProfile.values(accountPeerId: accountPeerId).tag, keyboardType: .default, apply: { text in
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
        return
    }
    func set(_ value: Int64?) {
        AstraOwnProfile.update(accountPeerId: accountPeerId, { values in
            var awards = values.awards ?? [:]
            awards[award.rawValue] = value
            values.awards = awards.isEmpty ? nil : awards
        })
        if award.isShared {
            AstraVisualGifts.sendProfile(context: context)
        }
    }
    let value = AstraOwnProfile.values(accountPeerId: accountPeerId).awards?[award.rawValue]
    astraOwnProfilePrompt(context: context, title: strings.awardName(award), message: strings.ownProfileAwardHint(award), value: value.map { "\($0)" }, keyboardType: .numberPad, apply: { text in
        guard let number = AstraOwnProfile.parseAward(text, award) else {
            return false
        }
        set(number)
        return true
    }, clear: {
        set(nil)
    })
}

/// The awards Telegram gives, each a number of the user's own (`AstraVisualAward`), and a member tag.
private func astraVisualAwardsController(context: AccountContext) -> ViewController {
    let arguments = AstraOwnProfileArguments(context: context, openAward: { award in
        astraEditOwnAward(context: context, award: award)
    }, openTag: {
        astraEditOwnAward(context: context, award: nil)
    })
    return astraOwnProfileListController(context: context, arguments: arguments, title: { $0.ownProfileAwards }, entries: { values, presentationData in
        let strings = AstraStrings(presentationData.strings)
        let mark = AstraOwnProfile.markSuffix(isOwn: true)
        var entries: [AstraOwnProfileEntry] = []
        for award in AstraVisualAward.allCases {
            entries.append(.award(section: 0, index: entries.count, award: award, title: strings.awardName(award), label: values.awards?[award.rawValue].map { "\($0)\(mark)" } ?? ""))
        }
        entries.append(.tag(section: 0, index: entries.count, title: strings.ownProfileTag, label: values.tag.map { "\($0)\(mark)" } ?? ""))
        entries.append(.footer(section: 0, index: entries.count, text: strings.ownProfileAwardsText))
        return entries
    })
}

/// Asks Telegram about each of `names`, in their order: whether nobody has it (nil: no clear answer).
private func astraCheckVisualUsernames(context: AccountContext, names: [String]) -> Signal<[Bool?], NoError> {
    return combineLatest(names.map { name in
        return context.engine.peers.addressNameAvailability(domain: .account, name: name)
        |> take(1)
        |> map { result -> Bool? in
            switch result {
            case .available:
                return true
            case .taken, .purchaseAvailable:
                return false
            case .invalid:
                // Any other error too, such as too many requests.
                return nil
            }
        }
        |> timeout(15.0, queue: Queue.mainQueue(), alternate: .single(nil))
    })
    |> take(1)
}

/// When each account's names are due to be checked again (main queue).
private var astraUsernamesCheckAt: [EnginePeer.Id: CFAbsoluteTime] = [:]

/// A day later, or in an hour when Telegram gave no clear answer about some.
private func astraNoteUsernamesChecked(accountPeerId: EnginePeer.Id, result: [Bool?]) {
    let hours = result.contains(where: { $0 == nil }) ? 1.0 : 24.0
    astraUsernamesCheckAt[accountPeerId] = CFAbsoluteTimeGetCurrent() + hours * 60.0 * 60.0
}

/// Asks about the own profile's names again, at launch and once a day: somebody may have taken one since, and then it
/// must not go to other people any more.
func astraRecheckVisualUsernames(context: AccountContext) {
    let accountPeerId = context.account.peerId
    guard let names = AstraOwnProfile.values(accountPeerId: accountPeerId).usernames, !names.isEmpty else {
        return
    }
    let now = CFAbsoluteTimeGetCurrent()
    if let next = astraUsernamesCheckAt[accountPeerId], now < next {
        return
    }
    astraUsernamesCheckAt[accountPeerId] = now + 60.0
    let _ = (astraCheckVisualUsernames(context: context, names: names)
    |> deliverOnMainQueue).start(next: { result in
        let values = AstraOwnProfile.values(accountPeerId: accountPeerId)
        guard values.usernames == names else {
            return
        }
        astraNoteUsernamesChecked(accountPeerId: accountPeerId, result: result)
        let free = AstraOwnProfile.freeUsernames(names: names, known: values.freeUsernames, isFree: result)
        if free != values.freeUsernames {
            AstraOwnProfile.update(accountPeerId: accountPeerId, { $0.freeUsernames = free })
            AstraVisualGifts.sendProfile(context: context)
        }
    })
}

/// Shows `names` on the own profile at once, then asks Telegram about each: only a name nobody has goes to other people, so
/// nobody can pass for somebody else with it.
private func astraSetVisualUsernames(context: AccountContext, names: [String]) {
    let accountPeerId = context.account.peerId
    AstraOwnProfile.update(accountPeerId: accountPeerId, {
        $0.usernames = names
        $0.freeUsernames = nil
    })
    let _ = (astraCheckVisualUsernames(context: context, names: names)
    |> deliverOnMainQueue).start(next: { result in
        // Changed again meanwhile: the later check answers.
        guard AstraOwnProfile.values(accountPeerId: accountPeerId).usernames == names else {
            return
        }
        let free = AstraOwnProfile.freeUsernames(names: names, known: nil, isFree: result) ?? []
        AstraOwnProfile.update(accountPeerId: accountPeerId, { $0.freeUsernames = free.isEmpty ? nil : free })
        AstraVisualGifts.sendProfile(context: context)
        astraNoteUsernamesChecked(accountPeerId: accountPeerId, result: result)
        let taken = names.filter { !free.contains($0) }
        if !taken.isEmpty {
            let strings = AstraStrings(context.sharedContext.currentPresentationData.with { $0 }.strings)
            astraToast(context: context, strings.ownProfileUsernamesTaken(taken.map { "@\($0)" }.joined(separator: ", ")))
        }
    })
}

/// Asks for one value in Telegram's own alert; an empty field brings Telegram's value back (`clear`). `apply` returns false
/// for a text it cannot take, and nothing changes then.
func astraOwnProfilePrompt(context: AccountContext, title: String, message: String, value: String?, keyboardType: UIKeyboardType, apply: @escaping (String) -> Bool, clear: @escaping () -> Void) {
    let presentationData = context.sharedContext.currentPresentationData.with { $0 }
    let inputState = AlertInputFieldComponent.ExternalState()
    let content: [AnyComponentWithIdentity<AlertComponentEnvironment>] = [
        AnyComponentWithIdentity(id: "title", component: AnyComponent(AlertTitleComponent(title: title))),
        AnyComponentWithIdentity(id: "text", component: AnyComponent(AlertTextComponent(content: .plain(message)))),
        AnyComponentWithIdentity(id: "input", component: AnyComponent(AlertInputFieldComponent(
            context: context,
            initialValue: value,
            placeholder: title,
            hasClearButton: true,
            keyboardType: keyboardType,
            autocapitalizationType: .none,
            autocorrectionType: .no,
            isInitiallyFocused: true,
            externalState: inputState
        )))
    ]
    let controller = AlertScreen(
        configuration: AlertScreen.Configuration(allowInputInset: true),
        content: content,
        actions: [
            .init(title: presentationData.strings.Common_Cancel),
            .init(title: presentationData.strings.Common_Done, type: .default, action: {
                let text = inputState.value.trimmingCharacters(in: .whitespacesAndNewlines)
                if text.isEmpty {
                    clear()
                } else if !apply(text) {
                    astraToast(context: context, AstraStrings(presentationData.strings).ownProfileBadValue)
                    return
                }
                AstraHaptics.success()
            })
        ],
        updatedPresentationData: (presentationData, context.sharedContext.presentationData)
    )
    context.sharedContext.mainWindow?.present(controller, on: .root, blockInteraction: false, completion: {})
}

/// The made-up Gram balance goes to the made-up wallet, as a withdrawal does on Telegram. No real Gram is touched.
public func astraWithdrawVisualGrams(context: AccountContext) {
    let accountPeerId = context.account.peerId
    guard let amount = AstraOwnProfile.values(accountPeerId: accountPeerId).nanograms, amount > 0 else {
        return
    }
    AstraOwnProfile.update(accountPeerId: accountPeerId, { values in
        values.nanograms = 0
        values.withdrawnNanograms = AstraOwnProfile.addingGrams(values.withdrawnNanograms ?? 0, amount)
        values.wallet = AstraOwnProfile.addingGrams(values.wallet ?? 0, amount)
        values.isWalletPrivate = nil
    })
    AstraVisualGifts.sendProfile(context: context)
    AstraHaptics.success()
    let presentationData = context.sharedContext.currentPresentationData.with { $0 }
    astraToast(context: context, AstraStrings(presentationData.strings).ownProfileWithdrawn(AstraOwnProfile.gramsText(amount, decimalSeparator: presentationData.dateTimeFormat.decimalSeparator)))
}

/// A tap on a made-up balance: that it is one, and the real balance (`real`, with its currency).
public func astraExplainCustomBalance(context: AccountContext, real: String) {
    let strings = AstraStrings(context.sharedContext.currentPresentationData.with { $0 }.strings)
    astraToast(context: context, strings.ownProfileBalanceExplanation(real: real))
}
