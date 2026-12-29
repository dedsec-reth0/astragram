import Foundation
import UIKit
import Display
import AsyncDisplayKit
import SwiftSignalKit
import TelegramCore
import TelegramPresentationData
import AccountContext
import AvatarNode
import ItemListUI
import ComponentFlow
import ButtonComponent
import MultilineTextComponent
import TelegramStringFormatting
import EmojiStatusComponent

/// What the server says about the account's Plus (`/api/plus`).
private struct AstraPlusState: Equatable {
    var isOnSale: Bool
    var month: Int
    var year: Int
    var yearLater: Int
    /// Places left at the first buyers' price.
    var early: Int
    var isActive: Bool
    var isForever: Bool
    var until: Int32
    var renews: Bool
    /// A year is running with more than a month to go: nothing to buy yet.
    var isPaidAhead: Bool
    /// Stars the last payment can still give back; 0: nothing.
    var refund: Int
    /// That payment was for a gift to someone else.
    var isRefundOfGift: Bool
    /// Which payment that is, for the server to give back this one and no newer one.
    var refundId: Int
    /// When the subscription charges next: before `until` for those who were given Plus too.
    var nextPayment: Int32
    var giftsPaidFrom: Int32
    var look: AstraPlusLook

    init?(_ object: [String: Any]) {
        func int(_ value: Any?) -> Int {
            return (value as? NSNumber)?.intValue ?? 0
        }
        guard let prices = object["prices"] as? [String: Any], int(prices["month"]) > 0, int(prices["year"]) > 0 else {
            return nil
        }
        self.isOnSale = object["sales"] as? Bool ?? false
        self.month = int(prices["month"])
        self.year = int(prices["year"])
        self.yearLater = int(prices["yearLater"])
        self.early = int(prices["yearEarly"])
        self.isActive = object["active"] as? Bool ?? false
        self.isForever = object["forever"] as? Bool ?? false
        self.until = Int32(clamping: int(object["until"]))
        self.renews = object["renews"] as? Bool ?? false
        self.isPaidAhead = object["paidAhead"] as? Bool ?? false
        self.refund = int(object["refund"])
        self.isRefundOfGift = object["refundIsGift"] as? Bool ?? false
        self.refundId = int(object["refundId"])
        self.nextPayment = Int32(clamping: int(object["nextPayment"]))
        self.giftsPaidFrom = Int32(clamping: int(object["giftsPaidFrom"]))
        self.look = AstraStreakBot.plusLook(object["look"] as? [String: Any] ?? [:], number: Int64(int(object["number"])))
        self.look.isFirst = object["first"] as? Bool == true ? true : nil
    }

    var canBuyYear: Bool {
        return self.isOnSale && !self.isForever && !self.isPaidAhead
    }

    /// A month that does not renew can be bought again; one that does renews by itself.
    var canBuyMonth: Bool {
        return self.canBuyYear && !self.renews
    }
}

/// The screen's work with the server. Main queue only.
private final class AstraPlusModel {
    private let context: AccountContext
    private var state: AstraPlusState?
    private var draft: AstraPlusLook

    let statePromise = ValuePromise<AstraPlusState?>(nil, ignoreRepeated: true)
    let draftPromise: ValuePromise<AstraPlusLook>
    let isLinked: ValuePromise<Bool>
    var navigationController: (() -> NavigationController?)?

    private var isSaving = false
    private var isSaveWaiting = false
    /// A photo or clip only this device has so far.
    private var ownMedia: AstraPlusMedia?
    private var isUploading = false
    /// The ids the server gave to this device's files.
    private var uploaded: [String: String] = [:]
    /// Ends the wait for a payment when another one starts or the screen goes.
    private var paymentWait = 0
    private var isBusy = false

    init(context: AccountContext) {
        self.context = context
        let accountPeerId = context.account.peerId
        // Before the first purchase the screen shows what there is to buy.
        var draft = AstraPlus.look(peerId: accountPeerId, accountPeerId: accountPeerId) ?? AstraPlusLook()
        draft.isFirst = nil
        if draft.isEmpty {
            draft = AstraPlusModel.showcase
        }
        self.draft = draft
        self.draftPromise = ValuePromise(draft, ignoreRepeated: true)
        self.isLinked = ValuePromise(AstraStreakBot.isLinked(accountPeerId: accountPeerId), ignoreRepeated: true)
    }

    private static let showcase = AstraPlusLook(name: AstraPlusNameColors.candy.colors, badge: AstraPlus.badge, frame: AstraPlusFrame.neon.rawValue, background: AstraPlusBackground.night.rawValue, effect: "stars")

    private var strings: AstraStrings {
        return AstraStrings(self.context.sharedContext.currentPresentationData.with { $0 }.strings)
    }

    private func request(_ body: [String: Any], completion: @escaping (AstraPlusState?, [String: Any]?, Int) -> Void) {
        guard AstraStreakBot.isAvailable else {
            completion(nil, nil, 0)
            return
        }
        AstraStreakBot.publicRequest(path: "/api/plus", accountPeerId: self.context.account.peerId, body: body, withErrors: true, completion: { object, status in
            Queue.mainQueue().async {
                completion(object.flatMap(AstraPlusState.init), object, status)
            }
        })
    }

    private func apply(_ state: AstraPlusState) {
        let accountPeerId = self.context.account.peerId
        let wasActive = self.state?.isActive
        self.state = state
        self.statePromise.set(state)
        self.isLinked.set(true)

        let first = AstraPlusLook(isFirst: state.look.isFirst)
        AstraPlus.setLook(state.isActive ? state.look : first, userId: accountPeerId.id._internalGetInt64Value(), accountPeerId: accountPeerId)
        if state.isActive {
            AstraPlus.setOffered(true, accountPeerId: accountPeerId)
        }

        if wasActive == false && state.isActive {
            // Just bought: what the person tried on is what others see from now on.
            self.draft.number = state.look.number
            self.draftPromise.set(self.draft)
            self.save()
            self.upload()
        } else if wasActive == nil {
            var look = state.look
            look.isFirst = nil
            if state.isActive || !look.isEmpty {
                self.draft = look
                self.draftPromise.set(look)
            }
        }
    }

    func load() {
        guard AstraStreakBot.isLinked(accountPeerId: self.context.account.peerId) else {
            self.isLinked.set(false)
            return
        }
        self.request([:], completion: { [weak self] state, _, status in
            guard let self else {
                return
            }
            if let state {
                self.apply(state)
            } else if status == 401 {
                self.isLinked.set(false)
            } else {
                astraToast(context: self.context, self.strings.plusFailed)
            }
        })
    }

    func connect() {
        let strings = self.strings
        astraConfirm(context: self.context, title: strings.moneyConnectTitle, text: strings.plusConnectText(bot: AstraStreakBot.username), action: strings.moneyConnect, isDestructive: false, confirmed: { [weak self] in
            guard let self else {
                return
            }
            AstraStreakBot.linkSilently(context: self.context, completion: { [weak self] _ in
                // The server may take a moment to know the new token.
                Queue.mainQueue().after(5.0, {
                    self?.load()
                })
            })
        })
    }

    // MARK: The look

    var currentDraft: AstraPlusLook {
        return self.draft
    }

    /// Shows a change at once; with Plus others see it too.
    func change(_ f: (inout AstraPlusLook) -> Void) {
        self.tryOn(f)
        AstraHaptics.toggle()
        self.saveIfActive()
    }

    func changeLayout(_ f: @escaping (inout AstraPlusLayout) -> Void) {
        self.change { look in
            var layout = look.layout ?? AstraPlusLayout()
            f(&layout)
            look.layout = layout.isEmpty ? nil : layout
        }
    }

    func changeChat(_ f: @escaping (inout AstraPlusChat) -> Void) {
        self.change { look in
            var chat = look.chat ?? AstraPlusChat()
            f(&chat)
            look.chat = chat.isEmpty ? nil : chat
        }
    }

    /// A word with the emoji after it, in one line: "ура 🎉".
    func addWord() {
        let strings = self.strings
        astraOwnProfilePrompt(context: self.context, title: strings.plusWords, message: strings.plusWordPrompt, value: nil, keyboardType: .default, apply: { [weak self] text in
            guard let self, let emoji = text.last, let word = AstraPlusChat.Word(word: String(text.dropLast()), emoji: String(emoji)) else {
                return false
            }
            self.changeChat { chat in
                var words = chat.words ?? []
                words.removeAll(where: { $0.w.lowercased() == word.w.lowercased() })
                words.append(word)
                chat.words = Array(words.suffix(AstraPlusChat.maxWords))
            }
            return true
        }, clear: {})
    }

    /// Shows a change on this screen only, such as a colour still being picked.
    func tryOn(_ f: (inout AstraPlusLook) -> Void) {
        f(&self.draft)
        self.draftPromise.set(self.draft)
    }

    func saveIfActive() {
        if self.state?.isActive == true {
            self.save()
        }
    }

    /// A photo, GIF or video behind the profile. Without Plus it stays on this screen until Plus is bought.
    func pickMedia() {
        let context = self.context
        astraPickPlusMedia(context: context, completion: { [weak self] asset in
            astraToast(context: context, AstraStrings(context.sharedContext.currentPresentationData.with { $0 }.strings).plusMediaPreparing)
            AstraPlusMediaMaker.make(asset: asset, completion: { [weak self] media in
                guard let self else {
                    return
                }
                guard let media else {
                    astraToast(context: self.context, self.strings.plusMediaUnreadable)
                    return
                }
                astraPresentPlusCrop(context: self.context, media: media, completion: { [weak self] crop in
                    guard let self else {
                        return
                    }
                    var media = media
                    media.crop = crop
                    self.ownMedia = media
                    self.tryOn {
                        $0.media = media
                        $0.background = nil
                        $0.tint = nil
                    }
                    self.upload()
                })
            })
        })
    }

    /// Another part of the background there is, without sending the file again.
    func cropMedia() {
        guard let media = self.draft.media else {
            return
        }
        astraPresentPlusCrop(context: self.context, media: media, completion: { [weak self] crop in
            // The file may have got its server's id meanwhile, or gone.
            guard let self, let current = self.draft.media, current.id == media.id || current.id == self.uploaded[media.id], current.crop != crop else {
                return
            }
            self.tryOn { $0.media?.crop = crop }
            if self.ownMedia?.id == current.id {
                // It goes with the file, or right after it.
                self.ownMedia?.crop = crop
            } else {
                self.saveIfActive()
            }
        })
    }

    private func upload() {
        guard self.state?.isActive == true, !self.isUploading, let media = self.ownMedia, self.draft.media?.id == media.id else {
            return
        }
        self.isUploading = true
        AstraStreakBot.uploadPlusMedia(media, file: AstraPlusMediaStore.url(id: media.id, kind: media.kind), accountPeerId: self.context.account.peerId, completion: { [weak self] object, status in
            Queue.mainQueue().async {
                guard let self else {
                    return
                }
                self.isUploading = false
                let isWanted = self.draft.media?.id == media.id
                let crop = self.draft.media?.crop
                if self.ownMedia?.id == media.id {
                    self.ownMedia = nil
                }
                if let state = object.flatMap(AstraPlusState.init), let uploaded = state.look.media {
                    AstraPlusMediaStore.rename(media, to: uploaded)
                    self.uploaded[media.id] = uploaded.id
                    if isWanted {
                        self.tryOn {
                            $0.media = uploaded
                            $0.media?.crop = crop
                        }
                    }
                    self.apply(state)
                    if isWanted {
                        if crop != media.crop {
                            self.save()
                        }
                        AstraHaptics.success()
                        astraToast(context: self.context, self.strings.plusMediaDone)
                    }
                } else if isWanted {
                    self.tryOn {
                        $0.media = self.state?.look.media
                        $0.background = self.state?.look.background
                        $0.tint = self.state?.look.tint
                    }
                    astraToast(context: self.context, status == 429 ? self.strings.plusMediaLimit : self.strings.plusFailed)
                }
                if let ownMedia = self.ownMedia, self.draft.media?.id == ownMedia.id {
                    // Another one was picked meanwhile.
                    self.upload()
                } else if !isWanted {
                    // Something else took its place while it was on its way.
                    self.save()
                }
            }
        })
    }

    /// One save at a time, so an older look cannot land after a newer one.
    private func save() {
        if self.isSaving {
            self.isSaveWaiting = true
            return
        }
        self.isSaving = true
        var look: [String: Any] = [:]
        if let name = self.draft.name {
            look["name"] = name.map { NSNumber(value: $0) }
        }
        look["badge"] = self.draft.badge
        look["frame"] = self.draft.frame
        look["background"] = self.draft.background
        look["tint"] = self.draft.tint.map { NSNumber(value: $0) }
        look["effect"] = self.draft.effect
        // Always there, so that the server tells the usual layout from an older app, which knows of none.
        look["layout"] = self.draft.layout?.words ?? [:]
        look["chat"] = self.draft.chat?.object ?? [:]
        var body: [String: Any] = ["look": look]
        if let media = self.draft.media {
            let crop = (media.crop ?? .standard).thousandths
            body["crop"] = ["id": media.id, "zoom": crop.zoom, "x": crop.x, "y": crop.y] as [String: Any]
        } else {
            body["media"] = false
        }
        self.request(body, completion: { [weak self] state, _, _ in
            guard let self else {
                return
            }
            self.isSaving = false
            if self.isSaveWaiting {
                self.isSaveWaiting = false
                self.save()
                return
            }
            if let state {
                self.apply(state)
            } else {
                astraToast(context: self.context, self.strings.plusFailed)
                // Back to what others really see.
                if var look = self.state?.look {
                    look.isFirst = nil
                    if let ownMedia = self.ownMedia, self.draft.media?.id == ownMedia.id {
                        look.media = ownMedia
                        look.background = nil
                        look.tint = nil
                    }
                    self.draft = look
                    self.draftPromise.set(look)
                }
            }
        })
    }

    func pickNumber() {
        let strings = self.strings
        guard self.state?.isActive == true else {
            astraToast(context: self.context, strings.plusNumberNeeds)
            return
        }
        astraOwnProfilePrompt(context: self.context, title: strings.plusNumber, message: strings.plusNumberHint, value: self.draft.number.map { "\($0)" }, keyboardType: .numberPad, apply: { [weak self] text in
            guard let number = Int32(text), number > 0, number <= AstraPlus.maxNumber else {
                return false
            }
            self?.request(["number": Int(number)], completion: { [weak self] state, _, status in
                guard let self else {
                    return
                }
                if let state {
                    self.draft.number = state.look.number
                    self.draftPromise.set(self.draft)
                    self.apply(state)
                    AstraHaptics.success()
                } else {
                    astraToast(context: self.context, status == 409 ? self.strings.plusNumberTaken : self.strings.plusFailed)
                }
            })
            return true
        }, clear: {})
    }

    // MARK: Payments

    /// Telegram's own payment sheet for the server's invoice. The server learns of the payment from Telegram, so it is asked
    /// until it knows.
    func buy(_ kind: String) {
        guard AstraStreakBot.isLinked(accountPeerId: self.context.account.peerId) else {
            self.connect()
            return
        }
        if self.isBusy {
            return
        }
        self.isBusy = true
        let isRussian = self.context.sharedContext.currentPresentationData.with { $0 }.strings.baseLanguageCode.astraUsesRussianTexts
        let before = self.state
        self.request(["buy": kind, "lang": isRussian ? "ru" : "en"], completion: { [weak self] state, object, status in
            guard let self else {
                return
            }
            self.isBusy = false
            guard let link = object?["link"] as? String, link.hasPrefix("https://t.me/") else {
                // The server says why it does not sell.
                astraToast(context: self.context, (object?["message"] as? String) ?? self.strings.plusFailed)
                if status == 409 {
                    // The price or the sale has changed.
                    self.load()
                }
                return
            }
            if let state {
                self.apply(state)
            }
            let presentationData = self.context.sharedContext.currentPresentationData.with { $0 }
            self.context.sharedContext.openExternalUrl(context: self.context, urlContext: .generic, url: link, forceExternal: false, presentationData: presentationData, navigationController: self.navigationController?(), dismissInput: {})
            self.paymentWait += 1
            self.waitForPayment(self.paymentWait, before: state ?? before, attempt: 0)
        })
    }

    private func waitForPayment(_ id: Int, before: AstraPlusState?, attempt: Int) {
        // About three minutes; opening the screen again asks too.
        guard attempt < 60 else {
            return
        }
        Queue.mainQueue().after(3.0, { [weak self] in
            guard let self, self.paymentWait == id else {
                return
            }
            self.request([:], completion: { [weak self] state, _, _ in
                guard let self, self.paymentWait == id else {
                    return
                }
                if let state, state.isActive, before?.isActive != true || state.isForever != before?.isForever || state.until != before?.until {
                    self.paymentWait += 1
                    self.apply(state)
                    AstraHaptics.success()
                    astraToast(context: self.context, self.strings.plusBought)
                } else {
                    self.waitForPayment(id, before: before, attempt: attempt + 1)
                }
            })
        })
    }

    private func confirm(title: String, text: String, isDestructive: Bool, body: [String: Any], done: String) {
        astraConfirm(context: self.context, title: title, text: text, action: title, isDestructive: isDestructive, confirmed: { [weak self] in
            guard let self, !self.isBusy else {
                return
            }
            self.isBusy = true
            self.request(body, completion: { [weak self] state, object, status in
                guard let self else {
                    return
                }
                self.isBusy = false
                if let state {
                    self.apply(state)
                    astraToast(context: self.context, done)
                } else {
                    astraToast(context: self.context, (object?["message"] as? String) ?? self.strings.plusFailed)
                    if status == 409 {
                        // What there is to give back has changed.
                        self.load()
                    }
                }
            })
        })
    }

    func cancelRenewal() {
        let strings = self.strings
        // Gifted time goes on after the paid month.
        let isGiftedAhead = self.state.map { $0.nextPayment > 0 && $0.until > $0.nextPayment + 86400 } ?? false
        self.confirm(title: strings.plusCancel, text: isGiftedAhead ? strings.plusCancelTextGifted : strings.plusCancelText, isDestructive: false, body: ["cancel": true], done: strings.plusCanceled)
    }

    func refund() {
        guard let state = self.state, state.refund > 0 else {
            return
        }
        let strings = self.strings
        self.confirm(title: state.isRefundOfGift ? strings.plusRefundGift(state.refund) : strings.plusRefund(state.refund), text: state.isRefundOfGift ? strings.plusRefundGiftText : strings.plusRefundText, isDestructive: true, body: ["refund": true, "refundId": state.refundId, "lang": strings.isRussian ? "ru" : "en"], done: strings.plusRefunded)
    }
}

// MARK: - The screen

private enum AstraPlusRow: Int {
    case template
    case avatar
    case gifts
    case side
    case font
    case entrance
    case name
    case frame
    case background
    case effect
    case number
    case chatBackground
    case chatWords
}

extension AstraPlusRow: ItemListItemTag {
    var isLayout: Bool {
        return self.rawValue < AstraPlusRow.name.rawValue
    }

    var isChat: Bool {
        return self == .chatBackground || self == .chatWords
    }

    func isEqual(to other: ItemListItemTag) -> Bool {
        return (other as? AstraPlusRow) == self
    }
}

/// Layouts to start from; every part can be changed afterwards.
enum AstraPlusTemplate: CaseIterable {
    case usual
    case nameOnly
    case nameAndGifts
    case left
    case right
    case showcase
    case poster

    var layout: AstraPlusLayout? {
        switch self {
        case .usual:
            return nil
        case .nameOnly:
            return AstraPlusLayout(avatar: .hidden, gifts: .hidden, entrance: .type)
        case .nameAndGifts:
            return AstraPlusLayout(avatar: .hidden)
        case .left:
            return AstraPlusLayout(avatar: .left, gifts: .row)
        case .right:
            return AstraPlusLayout(avatar: .right, gifts: .row)
        case .showcase:
            return AstraPlusLayout(avatar: .hidden, gifts: .one, font: .book, entrance: .up)
        case .poster:
            return AstraPlusLayout(avatar: .hidden, gifts: .hidden, name: .left, font: .poster, entrance: .drop)
        }
    }
}

private enum AstraPlusCommand: Int {
    case gift
    case connect
    case terms
    case cancel
    case refund
}

private final class AstraPlusArguments {
    let context: AccountContext
    let buy: (String) -> Void
    let open: (AstraPlusRow) -> Void
    let setBadge: (Bool) -> Void
    let run: (AstraPlusCommand) -> Void

    init(context: AccountContext, buy: @escaping (String) -> Void, open: @escaping (AstraPlusRow) -> Void, setBadge: @escaping (Bool) -> Void, run: @escaping (AstraPlusCommand) -> Void) {
        self.context = context
        self.buy = buy
        self.open = open
        self.setBadge = setBadge
        self.run = run
    }
}

private struct AstraPlusButton: Equatable {
    var kind: String
    var title: String
}

private enum AstraPlusEntry: ItemListNodeEntry {
    case preview(peer: EnginePeer?, look: AstraPlusLook, buttons: [AstraPlusButton])
    case about(text: String)
    case layoutHeader(text: String)
    case layoutFooter(text: String)
    case lookHeader(text: String)
    case badge(title: String, value: Bool)
    case row(kind: AstraPlusRow, title: String, value: String)
    case lookFooter(text: String)
    case chatHeader(text: String)
    case chatFooter(text: String)
    case command(kind: AstraPlusCommand, title: String)
    case footer(text: String)

    var section: ItemListSectionId {
        switch self {
        case .preview, .about:
            return 0
        case .command(.gift, _):
            return 1
        case .layoutHeader, .layoutFooter:
            return 2
        case let .row(kind, _, _):
            return kind.isLayout ? 2 : (kind.isChat ? 4 : 3)
        case .lookHeader, .badge, .lookFooter:
            return 3
        case .chatHeader, .chatFooter:
            return 4
        case .command, .footer:
            return 5
        }
    }

    var stableId: Int {
        switch self {
        case .preview:
            return 0
        case .about:
            return 1
        case .command(.gift, _):
            return 2
        case .layoutHeader:
            return 3
        case let .row(kind, _, _):
            return (kind.isLayout ? 10 : (kind.isChat ? 41 : 30)) + kind.rawValue
        case .layoutFooter:
            return 20
        case .lookHeader:
            return 21
        case .badge:
            return 22
        case .lookFooter:
            return 50
        case .chatHeader:
            return 51
        case .chatFooter:
            return 59
        case let .command(kind, _):
            return 60 + kind.rawValue
        case .footer:
            return 70
        }
    }

    static func <(lhs: AstraPlusEntry, rhs: AstraPlusEntry) -> Bool {
        return lhs.stableId < rhs.stableId
    }

    func item(presentationData: ItemListPresentationData, arguments: Any) -> ListViewItem {
        let arguments = arguments as! AstraPlusArguments
        switch self {
        case let .preview(peer, look, buttons):
            return AstraPlusPreviewItem(context: arguments.context, presentationData: presentationData, peer: peer, look: look, buttons: buttons, sectionId: self.section, buy: arguments.buy)
        case let .about(text), let .layoutFooter(text), let .lookFooter(text), let .chatFooter(text), let .footer(text):
            return ItemListTextItem(presentationData: presentationData, text: .plain(text), sectionId: self.section)
        case let .layoutHeader(text), let .lookHeader(text), let .chatHeader(text):
            return ItemListSectionHeaderItem(presentationData: presentationData, text: text, sectionId: self.section)
        case let .badge(title, value):
            return ItemListSwitchItem(presentationData: presentationData, systemStyle: .glass, title: title, value: value, sectionId: self.section, style: .blocks, updated: { value in
                arguments.setBadge(value)
            })
        case let .row(kind, title, value):
            return ItemListDisclosureItem(presentationData: presentationData, systemStyle: .glass, title: title, label: value, sectionId: self.section, style: .blocks, action: {
                arguments.open(kind)
            }, tag: kind)
        case let .command(kind, title):
            return ItemListActionItem(presentationData: presentationData, systemStyle: .glass, title: title, kind: kind == .refund ? .destructive : .generic, alignment: .natural, sectionId: self.section, style: .blocks, action: {
                arguments.run(kind)
            })
        }
    }
}

private func astraFullName(_ peer: EnginePeer?) -> String {
    guard case let .user(user) = peer else {
        return " "
    }
    return [user.firstName, user.lastName].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " ")
}

private func astraPlusNameColors(_ look: AstraPlusLook) -> AstraPlusNameColors? {
    return AstraPlusNameColors.allCases.first(where: { $0.colors == look.name })
}

/// AstraGram Plus: the look tried on, bought with Telegram Stars and set up. What is tried on before buying stays on this
/// screen.
public func astraPlusController(context: AccountContext) -> ViewController {
    let model = AstraPlusModel(context: context)
    var findRow: ((AstraPlusRow) -> ItemListDisclosureItemNode?)?

    let arguments = AstraPlusArguments(context: context, buy: { kind in
        model.buy(kind)
    }, open: { row in
        let presentationStrings = context.sharedContext.currentPresentationData.with { $0 }.strings
        let strings = AstraStrings(presentationStrings)
        let isRussian = presentationStrings.baseLanguageCode.astraUsesRussianTexts
        let look = model.currentDraft
        func present(_ groups: [[AstraPlusMenuChoice]]) {
            if let node = findRow?(row) {
                astraPresentPlusMenu(context: context, from: node, groups: groups)
            }
        }
        func none(_ isSelected: Bool, _ f: @escaping (inout AstraPlusLook) -> Void) -> [AstraPlusMenuChoice] {
            return [AstraPlusMenuChoice(title: strings.plusNone, isSelected: isSelected, icon: astraPlusMenuCheck(isSelected), action: {
                model.change(f)
            })]
        }
        /// The usual one first, then the layout's own.
        func presentLayout<T: Equatable>(_ choices: [T], current: T?, title: (T?) -> String, set: @escaping (inout AstraPlusLayout, T?) -> Void) {
            present([([nil] + choices.map(Optional.some)).map { (choice: T?) in
                return AstraPlusMenuChoice(title: title(choice), isSelected: choice == current, icon: astraPlusMenuCheck(choice == current), action: {
                    model.changeLayout { set(&$0, choice) }
                })
            }])
        }
        switch row {
        case .template:
            present([AstraPlusTemplate.allCases.map { template in
                let isSelected = template.layout == look.layout
                return AstraPlusMenuChoice(title: strings.plusTemplate(template), isSelected: isSelected, icon: astraPlusMenuCheck(isSelected), action: {
                    model.change { $0.layout = template.layout }
                })
            }])
        case .avatar:
            presentLayout(AstraPlusLayout.Avatar.allCases, current: look.layout?.avatarStyle, title: strings.plusAvatar, set: { $0.avatar = $1?.rawValue })
        case .gifts:
            presentLayout(AstraPlusLayout.Gifts.allCases, current: look.layout?.giftsStyle, title: strings.plusGiftsPlace, set: { $0.gifts = $1?.rawValue })
        case .side:
            presentLayout(AstraPlusLayout.Side.allCases, current: look.layout?.nameSide, title: strings.plusSide, set: { $0.name = $1?.rawValue })
        case .font:
            presentLayout(AstraPlusLayout.Font.allCases, current: look.layout?.fontStyle, title: strings.plusFont, set: { $0.font = $1?.rawValue })
        case .entrance:
            presentLayout(AstraPlusLayout.Entrance.allCases, current: look.layout?.entranceStyle, title: strings.plusEntrance, set: { $0.entrance = $1?.rawValue })
        case .name:
            let current = astraPlusNameColors(look)
            let isOwn = look.name != nil && current == nil
            present([
                AstraPlusNameColors.allCases.map { style in
                    return AstraPlusMenuChoice(title: strings.plusNameColors(style), isSelected: style == current, icon: astraPlusColorSample(style.colors.map { UIColor(rgb: UInt32(bitPattern: $0)) }, isSelected: style == current), action: {
                        model.change { $0.name = style.colors }
                    })
                },
                [AstraPlusMenuChoice(title: strings.plusOwnColor, isSelected: isOwn, icon: astraPlusMenuIcon(isOwn ? "Check" : "Palette"), action: {
                    astraPickPlusColor(context: context, title: strings.plusName, current: look.name?.first.map { UInt32(bitPattern: $0) }, changed: { color in
                        model.tryOn { $0.name = astraPlusOwnNameColors(color) }
                    }, finished: {
                        model.saveIfActive()
                    })
                })],
                none(look.name == nil) { $0.name = nil }
            ])
        case .frame:
            present([
                AstraPlusFrame.allCases.map { style in
                    return AstraPlusMenuChoice(title: strings.plusFrameName(style), isSelected: style == look.frameStyle, icon: astraPlusFrameSample(style, isSelected: style == look.frameStyle), action: {
                        model.change { $0.frame = style.rawValue }
                    })
                },
                none(look.frameStyle == nil) { $0.frame = nil }
            ])
        case .background:
            let current = look.media == nil && look.tint == nil ? look.backgroundStyle : nil
            let isBlack = look.media == nil && look.tint == 0
            var plain = [AstraPlusMenuChoice(title: strings.plusBackgroundBlack, isSelected: isBlack, icon: astraPlusColorSample([.black], isSelected: isBlack), action: {
                model.change {
                    $0.tint = 0
                    $0.background = nil
                    $0.media = nil
                }
            })]
            plain.append(contentsOf: AstraPlusBackground.allCases.map { style in
                let colors = style.colors
                return AstraPlusMenuChoice(title: strings.plusBackgroundName(style), isSelected: style == current, icon: astraPlusColorSample([UIColor(rgb: colors.inner), UIColor(rgb: colors.outer)], isSelected: style == current), action: {
                    model.change {
                        $0.background = style.rawValue
                        $0.tint = nil
                        $0.media = nil
                    }
                })
            })
            present([
                [
                    AstraPlusMenuChoice(title: strings.plusMedia, isSelected: look.media != nil, icon: astraPlusMenuIcon(look.media != nil ? "Check" : "Image"), action: {
                        model.pickMedia()
                    })
                ] + (look.media == nil ? [] : [
                    AstraPlusMenuChoice(title: strings.plusMediaCrop, isSelected: false, icon: astraPlusMenuIcon("MediaSizeExpand"), action: {
                        model.cropMedia()
                    })
                ]) + [
                    AstraPlusMenuChoice(title: strings.plusOwnColor, isSelected: look.media == nil && look.tint != nil && !isBlack, icon: astraPlusMenuIcon(look.media == nil && look.tint != nil && !isBlack ? "Check" : "Palette"), action: {
                        astraPickPlusColor(context: context, title: strings.plusBackground, current: look.tint.map { UInt32(bitPattern: $0) }, changed: { color in
                            model.tryOn {
                                $0.tint = Int32(bitPattern: color)
                                $0.background = nil
                                $0.media = nil
                            }
                        }, finished: {
                            model.saveIfActive()
                        })
                    })
                ],
                plain,
                none(look.backgroundColors == nil) {
                    $0.background = nil
                    $0.tint = nil
                    $0.media = nil
                }
            ])
        case .effect:
            let effects = AstraPlus.effects.compactMap { key in
                return AstraScreenEffect(plusEffect: key).map { (key, $0) }
            }
            present([
                effects.map { key, effect in
                    return AstraPlusMenuChoice(title: effect.title(isRussian: isRussian), isSelected: key == look.effect, icon: astraPlusEffectSample(effect, isSelected: key == look.effect), action: {
                        model.change { $0.effect = key }
                    })
                },
                none(look.effect == nil) { $0.effect = nil }
            ])
        case .number:
            model.pickNumber()
        case .chatBackground:
            let current = look.chat?.backgroundStyle
            present([([nil] + AstraPlusChat.Background.allCases.map(Optional.some)).map { (choice: AstraPlusChat.Background?) in
                return AstraPlusMenuChoice(title: strings.plusChatBackground(choice), isSelected: choice == current, icon: astraPlusMenuCheck(choice == current), action: {
                    model.changeChat { $0.background = choice?.rawValue }
                    if choice != nil && model.currentDraft.media == nil {
                        astraToast(context: context, strings.plusChatNeedsMedia)
                    }
                })
            }])
        case .chatWords:
            let words = look.chat?.words ?? []
            if words.isEmpty {
                model.addWord()
                return
            }
            present([
                words.count < AstraPlusChat.maxWords ? [AstraPlusMenuChoice(title: strings.plusWordAdd, isSelected: false, icon: astraPlusMenuIcon("Add"), action: {
                    model.addWord()
                })] : [],
                words.map { word in
                    return AstraPlusMenuChoice(title: strings.plusWordRemove(word.w, emoji: word.e), isSelected: false, icon: astraPlusMenuIcon("Delete"), action: {
                        model.changeChat { chat in
                            let rest = (chat.words ?? []).filter { $0 != word }
                            chat.words = rest.isEmpty ? nil : rest
                        }
                    })
                }
            ])
        }
    }, setBadge: { value in
        model.change { $0.badge = value ? AstraPlus.badge : nil }
    }, run: { command in
        switch command {
        case .gift:
            astraPickPlusGift(context: context, push: { model.navigationController?()?.pushViewController($0) })
        case .connect:
            model.connect()
        case .terms:
            context.sharedContext.applicationBindings.openUrl("\(AstraStreakBot.link)?text=/terms")
        case .cancel:
            model.cancelRenewal()
        case .refund:
            model.refund()
        }
    })

    let signal = combineLatest(queue: .mainQueue(),
        context.sharedContext.presentationData,
        model.statePromise.get(),
        model.draftPromise.get(),
        model.isLinked.get(),
        context.engine.data.subscribe(TelegramEngine.EngineData.Item.Peer.Peer(id: context.account.peerId))
    )
    |> map { presentationData, state, look, isLinked, peer -> (ItemListControllerState, (ItemListNodeState, Any)) in
        let strings = AstraStrings(presentationData.strings)
        func date(_ timestamp: Int32) -> String {
            return stringForMediumDate(timestamp: timestamp, strings: presentationData.strings, dateTimeFormat: presentationData.dateTimeFormat, withTime: false)
        }

        var buttons: [AstraPlusButton] = []
        if let state {
            if state.canBuyMonth {
                buttons.append(AstraPlusButton(kind: "month", title: strings.plusMonth(state.month)))
            }
            if state.canBuyYear {
                buttons.append(AstraPlusButton(kind: "year", title: strings.plusYear(state.year)))
            }
        }

        var about = strings.plusAbout
        if let state {
            if state.isActive {
                if state.isForever {
                    about = strings.plusActiveForever
                } else if state.renews && state.nextPayment > 0 && state.until > state.nextPayment + 86400 {
                    about = strings.plusActiveGifted(until: date(state.until), payment: date(state.nextPayment))
                } else {
                    about = strings.plusActiveUntil(date(state.until), renews: state.renews)
                }
            } else if !state.isOnSale {
                about = strings.plusNotOnSale
            }
            if state.canBuyYear && state.early > 0 {
                about += "\n\n" + strings.plusEarly(price: state.year, later: state.yearLater, left: state.early)
            }
        } else if isLinked {
            about += "\n\n" + strings.plusLoading
        }

        let background: String
        if let media = look.media {
            background = media.kind == .photo ? strings.plusMediaPhoto : strings.plusMediaVideo
        } else if let tint = look.tint {
            background = tint == 0 ? strings.plusBackgroundBlack : strings.plusOwnColor
        } else {
            background = look.backgroundStyle.map(strings.plusBackgroundName) ?? strings.plusNone
        }

        let layout = look.layout
        var entries: [AstraPlusEntry] = [
            .preview(peer: peer, look: look, buttons: buttons),
            .about(text: about),
            .layoutHeader(text: strings.plusLayoutHeader),
            .row(kind: .template, title: strings.plusTemplates, value: AstraPlusTemplate.allCases.first(where: { $0.layout == layout }).map(strings.plusTemplate) ?? strings.plusOwnLayout),
            .row(kind: .avatar, title: strings.plusAvatarTitle, value: strings.plusAvatar(layout?.avatarStyle)),
            .row(kind: .gifts, title: strings.plusGiftsPlaceTitle, value: strings.plusGiftsPlace(layout?.giftsStyle))
        ]
        if layout?.avatarStyle == .hidden {
            entries.append(.row(kind: .side, title: strings.plusSideTitle, value: strings.plusSide(layout?.nameSide)))
        }
        entries.append(contentsOf: [
            .row(kind: .font, title: strings.plusFontTitle, value: strings.plusFont(layout?.fontStyle)),
            .row(kind: .entrance, title: strings.plusEntranceTitle, value: strings.plusEntrance(layout?.entranceStyle)),
            .layoutFooter(text: strings.plusLayoutHint),
            .lookHeader(text: strings.plusLookHeader),
            .badge(title: strings.plusBadge, value: look.hasBadge),
            .row(kind: .name, title: strings.plusName, value: look.name == nil ? strings.plusNone : (astraPlusNameColors(look).map(strings.plusNameColors) ?? strings.plusOwnColors)),
            .row(kind: .frame, title: strings.plusFrame, value: look.frameStyle.map(strings.plusFrameName) ?? strings.plusNone),
            .row(kind: .background, title: strings.plusBackground, value: background),
            .row(kind: .effect, title: strings.plusEffect, value: look.effect.flatMap(AstraScreenEffect.init(plusEffect:))?.title(isRussian: presentationData.strings.baseLanguageCode.astraUsesRussianTexts) ?? strings.plusNone),
            .row(kind: .number, title: strings.plusNumber, value: look.number.map { "№\($0)" } ?? strings.plusNone),
            .lookFooter(text: strings.plusMediaHint + "\n\n" + strings.plusNumberHint),
            .chatHeader(text: strings.plusChatHeader),
            .row(kind: .chatBackground, title: strings.plusChatBackgroundTitle, value: strings.plusChatBackground(look.chat?.backgroundStyle)),
            .row(kind: .chatWords, title: strings.plusWords, value: look.chat?.words?.map { $0.e }.joined(separator: " ") ?? strings.plusNone),
            .chatFooter(text: strings.plusChatHint)
        ])
        if state?.isOnSale == true {
            // Under what the screen says of Plus, before the look.
            entries.insert(.command(kind: .gift, title: strings.plusGift), at: 2)
        }
        if !isLinked {
            entries.append(.command(kind: .connect, title: strings.moneyConnect))
        }
        entries.append(.command(kind: .terms, title: strings.plusTerms))
        var footer: [String] = []
        if let state {
            if state.isActive && !state.isForever && state.renews {
                entries.append(.command(kind: .cancel, title: strings.plusCancel))
            }
            if state.refund > 0 {
                entries.append(.command(kind: .refund, title: state.isRefundOfGift ? strings.plusRefundGift(state.refund) : strings.plusRefund(state.refund)))
            }
            if !buttons.isEmpty {
                footer.append(strings.plusPaymentHint)
            }
            if state.giftsPaidFrom > 0 {
                footer.append(state.isActive ? strings.plusGiftsActive : strings.plusGifts(from: date(state.giftsPaidFrom)))
            }
        }
        footer.append(strings.plusOthersFree)
        entries.append(.footer(text: footer.joined(separator: "\n\n")))

        let listPresentationData = ItemListPresentationData(presentationData)
        let controllerState = ItemListControllerState(presentationData: listPresentationData, title: .text(strings.plus), leftNavigationButton: nil, rightNavigationButton: nil, backNavigationButton: ItemListBackButton(title: presentationData.strings.Common_Back))
        let listState = ItemListNodeState(presentationData: listPresentationData, entries: entries, style: .blocks, animateChanges: false)
        return (controllerState, (listState, arguments))
    }
    let controller = ItemListController(context: context, state: signal)
    model.navigationController = { [weak controller] in
        return controller?.navigationController as? NavigationController
    }
    findRow = { [weak controller] row in
        var found: ItemListDisclosureItemNode?
        controller?.forEachItemNode { node in
            if let node = node as? ItemListDisclosureItemNode, let tag = node.tag, tag.isEqual(to: row) {
                found = node
            }
        }
        return found
    }
    model.load()
    return controller
}

// MARK: - The preview and the buttons

private final class AstraPlusPreviewItem: ListViewItem, ItemListItem {
    let context: AccountContext
    let presentationData: ItemListPresentationData
    let peer: EnginePeer?
    let look: AstraPlusLook
    let buttons: [AstraPlusButton]
    let sectionId: ItemListSectionId
    let buy: (String) -> Void
    let isAlwaysPlain: Bool = true

    init(context: AccountContext, presentationData: ItemListPresentationData, peer: EnginePeer?, look: AstraPlusLook, buttons: [AstraPlusButton], sectionId: ItemListSectionId, buy: @escaping (String) -> Void) {
        self.context = context
        self.presentationData = presentationData
        self.peer = peer
        self.look = look
        self.buttons = buttons
        self.sectionId = sectionId
        self.buy = buy
    }

    func nodeConfiguredForParams(async: @escaping (@escaping () -> Void) -> Void, params: ListViewItemLayoutParams, synchronousLoads: Bool, neighbors: ListViewItemNeighbors, completion: @escaping (ListViewItemNode, @escaping () -> (Signal<Void, NoError>?, (ListViewItemApply) -> Void)) -> Void) {
        async {
            let node = AstraPlusPreviewItemNode()
            let layout = AstraPlusPreviewItemNode.layout(item: self, params: params)
            node.contentSize = layout.contentSize
            node.insets = layout.insets
            Queue.mainQueue().async {
                completion(node, {
                    return (nil, { _ in
                        node.apply(item: self, params: params)
                    })
                })
            }
        }
    }

    func updateNode(async: @escaping (@escaping () -> Void) -> Void, node: @escaping () -> ListViewItemNode, params: ListViewItemLayoutParams, neighbors: ListViewItemNeighbors, animation: ListViewItemUpdateAnimation, completion: @escaping (ListViewItemNodeLayout, @escaping (ListViewItemApply) -> Void) -> Void) {
        Queue.mainQueue().async {
            guard let nodeValue = node() as? AstraPlusPreviewItemNode else {
                assertionFailure()
                return
            }
            completion(AstraPlusPreviewItemNode.layout(item: self, params: params), { _ in
                nodeValue.apply(item: self, params: params)
            })
        }
    }
}

private final class AstraPlusPreviewItemNode: ListViewItemNode, ItemListItemNode {
    private static let topInset: CGFloat = 8.0
    private static let cardHeight: CGFloat = 212.0
    private static let avatarSize: CGFloat = 96.0
    private static let buttonHeight: CGFloat = 50.0
    private static let spacing: CGFloat = 12.0

    private struct Views {
        let card = UIView()
        let gradient = CAGradientLayer()
        let scene = AstraPlusSceneView(frame: CGRect())
        let avatar = UIImageView()
        let frame = AstraPlusFrameView(frame: CGRect())
        let name = UILabel()
        let badge = UIImageView()
        let number = UILabel()
        /// Stand for the gifts, to show where they go.
        let gifts: [UILabel] = (0 ..< 5).map { _ in UILabel() }
    }

    /// Made on the main queue: the node itself is not.
    private var views: Views?
    private var buttonViews: [String: ComponentView<Empty>] = [:]
    private var avatarPeer: EnginePeer?
    /// How the name came last; it comes again when another way is chosen.
    private var entrance: AstraPlusLayout.Entrance??
    private let avatarDisposable = MetaDisposable()

    var tag: ItemListItemTag? {
        return nil
    }

    init() {
        super.init(layerBacked: false)
    }

    deinit {
        self.avatarDisposable.dispose()
    }

    static func layout(item: AstraPlusPreviewItem, params: ListViewItemLayoutParams) -> ListViewItemNodeLayout {
        var height = topInset + cardHeight + 8.0
        if !item.buttons.isEmpty {
            height += spacing + buttonHeight
        }
        return ListViewItemNodeLayout(contentSize: CGSize(width: params.width, height: height), insets: UIEdgeInsets())
    }

    private func makeViews() -> Views {
        if let views = self.views {
            return views
        }
        let views = Views()
        views.card.clipsToBounds = true
        views.card.layer.cornerRadius = 26.0
        views.card.layer.cornerCurve = .continuous
        views.gradient.type = .radial
        views.gradient.startPoint = CGPoint(x: 0.5, y: 0.38)
        views.gradient.endPoint = CGPoint(x: 1.1, y: 1.25)
        views.card.layer.addSublayer(views.gradient)
        views.card.addSubview(views.scene)
        views.card.addSubview(views.frame)
        views.card.addSubview(views.avatar)
        views.card.addSubview(views.name)
        views.card.addSubview(views.badge)
        views.card.addSubview(views.number)
        for gift in views.gifts {
            gift.text = "🎁"
            gift.textAlignment = .center
            gift.backgroundColor = UIColor(white: 1.0, alpha: 0.18)
            gift.clipsToBounds = true
            views.card.addSubview(gift)
        }
        self.view.addSubview(views.card)
        self.views = views
        return views
    }

    func apply(item: AstraPlusPreviewItem, params: ListViewItemLayoutParams) {
        let theme = item.presentationData.theme
        let views = self.makeViews()
        let sideInset: CGFloat = 16.0
        let contentX = params.leftInset + sideInset
        let contentWidth = max(1.0, params.width - params.leftInset - params.rightInset - sideInset * 2.0)
        let background = item.look.backgroundColors

        CATransaction.begin()
        CATransaction.setDisableActions(true)
        views.card.frame = CGRect(x: contentX, y: AstraPlusPreviewItemNode.topInset, width: contentWidth, height: AstraPlusPreviewItemNode.cardHeight)
        views.card.backgroundColor = theme.list.itemBlocksBackgroundColor
        views.gradient.frame = views.card.bounds
        views.gradient.isHidden = background == nil
        if let colors = background {
            views.gradient.colors = [UIColor(rgb: colors.inner).cgColor, UIColor(rgb: colors.outer).cgColor]
        }
        views.scene.frame = views.card.bounds
        views.scene.update(look: item.look, isOnDark: background != nil || theme.overallDarkAppearance)
        CATransaction.commit()

        // The name and its badge stand together.
        let layout = item.look.layout
        let isOnDark = background != nil || theme.overallDarkAppearance
        let textColor: UIColor = background != nil ? .white : theme.list.itemPrimaryTextColor
        let badgeWidth: CGFloat = item.look.hasBadge ? 30.0 : 0.0
        func nameText(size: CGFloat) -> NSAttributedString {
            let font = layout?.fontStyle.map { astraPlusFont($0, size: size) } ?? Font.semibold(size)
            let name = NSMutableAttributedString(string: astraFullName(item.peer), attributes: [.font: font, .foregroundColor: textColor])
            if let colors = item.look.name {
                astraApplyPlusColors(colors, to: name, brightness: isOnDark ? 1.0 : 0.68)
            }
            return name
        }
        let usualNameWidth = min(contentWidth - 32.0 - badgeWidth, ceil(nameText(size: 24.0).size().width)) + badgeWidth
        let avatarSize = AstraPlusPreviewItemNode.avatarSize
        let avatarY: CGFloat = 24.0 + avatarSize / 2.0
        let places = AstraPlusHeaderPlaces(layout: layout, minX: 0.0, maxX: contentWidth, avatarY: avatarY, nameWidth: usualNameWidth, hasGifts: layout?.giftsStyle != .hidden)
        let avatarCenter = places?.avatarCenter ?? CGPoint(x: floor(contentWidth / 2.0), y: avatarY)
        let avatarFrame = CGRect(x: avatarCenter.x - avatarSize / 2.0, y: avatarCenter.y - avatarSize / 2.0, width: avatarSize, height: avatarSize)
        let isAvatarHidden = places?.isAvatarHidden == true
        views.avatar.isHidden = isAvatarHidden
        views.avatar.frame = avatarFrame
        if let peer = item.peer, self.avatarPeer != peer {
            self.avatarPeer = peer
            self.avatarDisposable.set((peerAvatarCompleteImage(account: item.context.account, peer: peer, size: CGSize(width: avatarSize, height: avatarSize), font: avatarPlaceholderFont(size: 40.0), fullSize: true)
            |> deliverOnMainQueue).start(next: { [weak self] image in
                if let image {
                    self?.views?.avatar.image = image
                }
            }))
        }
        if let style = item.look.frameStyle, !isAvatarHidden {
            views.frame.isHidden = false
            views.frame.frame = avatarFrame.insetBy(dx: -AstraPlusFrameView.outset, dy: -AstraPlusFrameView.outset)
            views.frame.update(style: style)
        } else {
            views.frame.isHidden = true
        }

        let nameScale = places?.nameScale ?? 1.0
        views.name.attributedText = nameText(size: 24.0 * nameScale)
        let nameWidth = (usualNameWidth - badgeWidth) * nameScale
        let nameY = places?.nameY ?? (avatarFrame.maxY + 31.0)
        let nameX = (places?.centerX(width: usualNameWidth * nameScale) ?? contentWidth / 2.0) - usualNameWidth * nameScale / 2.0
        let nameHeight = ceil(max(30.0 * nameScale, views.name.sizeThatFits(CGSize(width: CGFloat.greatestFiniteMagnitude, height: 100.0)).height))
        views.name.frame = CGRect(x: nameX, y: nameY - nameHeight / 2.0, width: ceil(nameWidth) + 1.0, height: nameHeight)
        views.badge.isHidden = !item.look.hasBadge
        if item.look.hasBadge {
            // By bounds and centre: the badge's pulse scales it.
            let badgeSize: CGFloat = 26.0 * nameScale
            views.badge.bounds = CGRect(x: 0.0, y: 0.0, width: badgeSize, height: badgeSize)
            views.badge.center = CGPoint(x: nameX + nameWidth + 4.0 * nameScale + badgeSize / 2.0, y: nameY)
            views.badge.image = astraPlusBadgeImage(name: item.look.name, size: badgeSize)
        }
        astraUpdatePlusBadgeMotion(views.badge.layer, isOn: item.look.hasBadge)

        views.number.text = item.look.number.map { "№\($0)" } ?? "AstraGram Plus"
        views.number.font = Font.regular(16.0)
        views.number.textAlignment = .center
        views.number.textColor = background != nil ? UIColor(white: 1.0, alpha: 0.75) : theme.list.itemSecondaryTextColor
        let numberWidth = min(contentWidth - 32.0, ceil(views.number.sizeThatFits(CGSize(width: CGFloat.greatestFiniteMagnitude, height: 22.0)).width))
        let numberX = (places?.centerX(width: numberWidth) ?? contentWidth / 2.0) - numberWidth / 2.0
        views.number.frame = CGRect(x: numberX, y: (places?.textY ?? (nameY + 28.0)) - 11.0, width: numberWidth, height: 22.0)

        let textRect = CGRect(x: min(nameX, numberX), y: views.name.frame.minY, width: max(usualNameWidth * nameScale, numberWidth), height: views.number.frame.maxY - views.name.frame.minY)
        let gifts = layout == nil ? [] : self.giftPlaces(layout: layout, places: places, count: views.gifts.count, avatarCenter: avatarCenter, avatarY: avatarY, width: contentWidth, textRect: textRect)
        for (index, gift) in views.gifts.enumerated() {
            gift.isHidden = index >= gifts.count
            if index < gifts.count {
                let radius = gifts[index].radius
                gift.frame = CGRect(x: gifts[index].center.x - radius, y: gifts[index].center.y - radius, width: radius * 2.0, height: radius * 2.0)
                gift.layer.cornerRadius = radius
                gift.font = Font.regular(radius * 1.1)
                gift.backgroundColor = isOnDark ? UIColor(white: 1.0, alpha: 0.18) : UIColor(white: 0.0, alpha: 0.07)
            }
        }

        let entrance = layout?.entranceStyle
        if let last = self.entrance, last != entrance {
            if let entrance, let text = views.name.attributedText {
                astraPlayNameEntrance(entrance, on: views.name.layer, text: text, rect: CGRect(origin: CGPoint(), size: CGSize(width: nameWidth, height: nameHeight)))
            } else {
                astraStopNameEntrance(on: views.name.layer)
            }
        }
        self.entrance = .some(entrance)

        self.updateButtons(item: item, x: contentX, width: contentWidth)
    }

    /// Where the gifts stand in the example; on the profile those that go round find their own places.
    private func giftPlaces(layout: AstraPlusLayout?, places: AstraPlusHeaderPlaces?, count: Int, avatarCenter: CGPoint, avatarY: CGFloat, width: CGFloat, textRect: CGRect) -> [(center: CGPoint, radius: CGFloat)] {
        if let gifts = AstraPlusHeaderPlaces.gifts(layout?.giftsStyle, places: places, count: layout?.giftsStyle == .one ? 1 : count, minX: 0.0, maxX: width, avatarY: avatarY) {
            return gifts
        }
        let radius: CGFloat = 16.0
        let area = CGRect(x: 0.0, y: 0.0, width: width, height: AstraPlusPreviewItemNode.cardHeight).insetBy(dx: radius + 6.0, dy: radius + 6.0)
        let keepOut = textRect.insetBy(dx: -radius - 4.0, dy: -radius - 4.0)
        var result: [(center: CGPoint, radius: CGFloat)] = []
        // Nearest rings first, until all have a place.
        for distance in [CGFloat(76.0), 118.0, 160.0] {
            for step in 0 ..< 8 {
                let angle = CGFloat(step) * 3.0 * .pi / 4.0 - .pi * 0.85
                let point = CGPoint(x: avatarCenter.x + cos(angle) * distance, y: avatarCenter.y + sin(angle) * distance * 0.8)
                guard result.count < count, area.contains(point), !keepOut.contains(point) else {
                    continue
                }
                if places?.isAvatarHidden != true && hypot(point.x - avatarCenter.x, point.y - avatarCenter.y) < 72.0 {
                    continue
                }
                if result.contains(where: { hypot($0.center.x - point.x, $0.center.y - point.y) < radius * 2.0 + 6.0 }) {
                    continue
                }
                result.append((point, radius))
            }
        }
        return result
    }

    private func updateButtons(item: AstraPlusPreviewItem, x: CGFloat, width: CGFloat) {
        let theme = item.presentationData.theme
        for (kind, view) in self.buttonViews where !item.buttons.contains(where: { $0.kind == kind }) {
            view.view?.removeFromSuperview()
            self.buttonViews[kind] = nil
        }
        guard !item.buttons.isEmpty else {
            return
        }
        let buttonSpacing: CGFloat = 10.0
        let buttonWidth = floor((width - buttonSpacing * CGFloat(item.buttons.count - 1)) / CGFloat(item.buttons.count))
        let y = AstraPlusPreviewItemNode.topInset + AstraPlusPreviewItemNode.cardHeight + AstraPlusPreviewItemNode.spacing
        // One size for both titles, smaller where a narrow screen would cut the price off.
        let titleWidth = item.buttons.map { NSAttributedString(string: $0.title, font: Font.semibold(15.0)).size().width }.max() ?? 0.0
        let titleFont = Font.semibold(min(15.0, floor(15.0 * (buttonWidth - 20.0) / max(1.0, titleWidth) * 2.0) / 2.0))
        for (index, button) in item.buttons.enumerated() {
            // The year is the main one.
            let isProminent = button.kind == "year" || item.buttons.count == 1
            let color = isProminent ? theme.list.itemCheckColors.fillColor : theme.list.itemBlocksBackgroundColor
            let foreground = isProminent ? theme.list.itemCheckColors.foregroundColor : theme.list.itemPrimaryTextColor
            let view = self.buttonViews[button.kind] ?? ComponentView<Empty>()
            self.buttonViews[button.kind] = view
            let buy = item.buy
            let size = view.update(transition: .immediate, component: AnyComponent(ButtonComponent(
                background: ButtonComponent.Background(
                    style: .glass,
                    color: color,
                    foreground: foreground,
                    pressedColor: color.withMultipliedAlpha(0.9)
                ),
                content: AnyComponentWithIdentity(
                    id: AnyHashable(button.title),
                    component: AnyComponent(MultilineTextComponent(text: .plain(NSAttributedString(string: button.title, font: titleFont, textColor: foreground))))
                ),
                contentInsets: UIEdgeInsets(),
                action: {
                    buy(button.kind)
                }
            )), environment: {}, containerSize: CGSize(width: buttonWidth, height: AstraPlusPreviewItemNode.buttonHeight))
            if let buttonView = view.view {
                if buttonView.superview == nil {
                    self.view.addSubview(buttonView)
                }
                buttonView.frame = CGRect(origin: CGPoint(x: x + CGFloat(index) * (buttonWidth + buttonSpacing), y: y), size: size)
            }
        }
    }
}
