import Foundation
import UIKit
import Display
import SwiftSignalKit
import TelegramCore
import TelegramPresentationData
import ItemListUI
import PresentationDataUtils
import AccountContext

/// The questions an account may ask before Plus.
private enum AstraAskTrial {
    static let count = 3

    private static func key(_ accountPeerId: EnginePeer.Id) -> String {
        return "astraAskTrial-\(accountPeerId.toInt64())"
    }

    static func left(accountPeerId: EnginePeer.Id) -> Int {
        return max(0, self.count - UserDefaults.standard.integer(forKey: self.key(accountPeerId)))
    }

    static func use(accountPeerId: EnginePeer.Id) {
        UserDefaults.standard.set(UserDefaults.standard.integer(forKey: self.key(accountPeerId)) + 1, forKey: self.key(accountPeerId))
    }
}

private final class AstraAskArguments {
    let context: AccountContext
    let updateText: (String) -> Void
    let ask: () -> Void
    let askExample: (String) -> Void
    let open: (AstraAskResult) -> Void
    let read: () -> Void
    let forget: () -> Void

    init(context: AccountContext, updateText: @escaping (String) -> Void, ask: @escaping () -> Void, askExample: @escaping (String) -> Void, open: @escaping (AstraAskResult) -> Void, read: @escaping () -> Void, forget: @escaping () -> Void) {
        self.context = context
        self.updateText = updateText
        self.ask = ask
        self.askExample = askExample
        self.open = open
        self.read = read
        self.forget = forget
    }
}

private enum AstraAskEntry: ItemListNodeEntry {
    case input(text: String, placeholder: String)
    case find(String)
    case about(String)
    case examplesHeader(String)
    case example(index: Int, text: String)
    case resultsHeader(text: String, isSearching: Bool)
    case result(index: Int, result: AstraAskResult, title: String, detail: String)
    case noResults(String)
    case readHeader(String)
    case read(String)
    case forget(String)
    case readFooter(String)

    var section: ItemListSectionId {
        switch self {
        case .input, .find, .about:
            return 0
        case .examplesHeader, .example, .resultsHeader, .result, .noResults:
            return 1
        case .readHeader, .read, .forget, .readFooter:
            return 2
        }
    }

    /// In display order.
    var stableId: Int {
        switch self {
        case .input:
            return 0
        case .find:
            return 1
        case .about:
            return 2
        case .examplesHeader:
            return 10
        case let .example(index, _):
            return 11 + index
        case .resultsHeader:
            return 100
        case let .result(index, _, _, _):
            return 101 + index
        case .noResults:
            return 1000
        case .readHeader:
            return 2000
        case .read:
            return 2001
        case .forget:
            return 2002
        case .readFooter:
            return 2003
        }
    }

    static func <(lhs: AstraAskEntry, rhs: AstraAskEntry) -> Bool {
        return lhs.stableId < rhs.stableId
    }

    func item(presentationData: ItemListPresentationData, arguments: Any) -> ListViewItem {
        let arguments = arguments as! AstraAskArguments
        switch self {
        case let .input(text, placeholder):
            return ItemListSingleLineInputItem(context: arguments.context, presentationData: presentationData, systemStyle: .glass, title: NSAttributedString(), text: text, placeholder: placeholder, returnKeyType: .search, clearType: .onFocus, maxLength: 200, sectionId: self.section, textUpdated: { value in
                arguments.updateText(value)
            }, action: {
                arguments.ask()
            })
        case let .find(title):
            return ItemListActionItem(presentationData: presentationData, systemStyle: .glass, title: title, kind: .generic, alignment: .natural, sectionId: self.section, style: .blocks, action: {
                arguments.ask()
            })
        case let .about(text), let .noResults(text), let .readFooter(text):
            return ItemListTextItem(presentationData: presentationData, text: .plain(text), sectionId: self.section)
        case let .examplesHeader(text), let .readHeader(text):
            return ItemListSectionHeaderItem(presentationData: presentationData, text: text, sectionId: self.section)
        case let .example(_, text):
            return ItemListActionItem(presentationData: presentationData, systemStyle: .glass, title: text, kind: .generic, alignment: .natural, sectionId: self.section, style: .blocks, action: {
                arguments.askExample(text)
            })
        case let .resultsHeader(text, isSearching):
            return ItemListSectionHeaderItem(presentationData: presentationData, text: text, activityIndicator: isSearching ? .right : .none, sectionId: self.section)
        case let .result(_, result, title, detail):
            return ItemListDisclosureItem(presentationData: presentationData, systemStyle: .glass, title: title, label: detail, labelStyle: .multilineDetailText, sectionId: self.section, style: .blocks, action: {
                arguments.open(result)
            })
        case let .read(title):
            return ItemListActionItem(presentationData: presentationData, systemStyle: .glass, title: title, kind: .generic, alignment: .natural, sectionId: self.section, style: .blocks, action: {
                arguments.read()
            })
        case let .forget(title):
            return ItemListActionItem(presentationData: presentationData, systemStyle: .glass, title: title, kind: .destructive, alignment: .natural, sectionId: self.section, style: .blocks, action: {
                arguments.forget()
            })
        }
    }
}

private struct AstraAskState: Equatable {
    var text = ""
    /// nil: nothing was asked yet.
    var results: [AstraAskResult]?
    var isSearching = false
    /// Changes when the free questions or the texts read do.
    var revision = 0
}

/// The words around the answer, on one line.
private func astraAskSnippet(_ result: AstraAskResult) -> String {
    let text = result.text.split(whereSeparator: { $0.isWhitespace }).joined(separator: " ")
    let limit = 160
    guard text.count > limit else {
        return text
    }
    var start = text.startIndex
    if let span = result.span, let range = text.range(of: span) {
        start = text.index(range.lowerBound, offsetBy: -60, limitedBy: text.startIndex) ?? text.startIndex
    }
    let end = text.index(start, offsetBy: limit, limitedBy: text.endIndex) ?? text.endIndex
    return (start == text.startIndex ? "" : "…") + String(text[start ..< end]) + (end == text.endIndex ? "" : "…")
}

private func astraAskDay(_ timestamp: Int32, strings: AstraStrings) -> String {
    let formatter = DateFormatter()
    formatter.locale = Locale(identifier: strings.isRussian ? "ru_RU" : "en_US")
    formatter.setLocalizedDateFormatFromTemplate("dMMMM")
    return formatter.string(from: Date(timeIntervalSince1970: Double(timestamp)))
}

private func astraAskEntries(state: AstraAskState, progress: AstraAskReader.Progress?, readCount: Int, trialLeft: Int?, oneChat: Bool, strings: AstraStrings) -> [AstraAskEntry] {
    var entries: [AstraAskEntry] = [
        .input(text: state.text, placeholder: strings.askPlaceholder),
        .find(strings.askFind),
        .about(strings.askAbout + (trialLeft.flatMap { "\n\n" + strings.askTrial(left: $0) } ?? ""))
    ]
    if let results = state.results {
        entries.append(.resultsHeader(text: state.isSearching ? strings.askSearching : strings.askResultsHeader, isSearching: state.isSearching))
        for (index, result) in results.enumerated() {
            let snippet = astraAskSnippet(result)
            // Without a date or a number of its own, a short message is the answer itself.
            let isShort = !snippet.isEmpty && snippet.count <= 40 && (result.span ?? "").isEmpty && !result.isWish
            let title: String
            if result.isWish {
                title = strings.askWish(astraAskDay(result.timestamp, strings: strings))
            } else if let span = result.span, !span.isEmpty {
                title = span
            } else {
                title = isShort ? snippet : result.chatTitle
            }
            var about: [String] = []
            about.append(result.isOutgoing ? strings.you : result.authorName)
            if result.chatTitle != result.authorName {
                about.append(result.chatTitle)
            }
            switch result.source {
            case .text:
                break
            case .voice:
                about.append(strings.askVoice)
            case .photo:
                about.append(strings.askPhoto)
            }
            about.append(astraFormatDate(result.timestamp))
            entries.append(.result(index: index, result: result, title: title, detail: about.filter { !$0.isEmpty }.joined(separator: " · ") + (isShort ? "" : "\n" + snippet)))
        }
        if results.isEmpty && !state.isSearching {
            entries.append(.noResults(strings.askNothing))
        }
    } else {
        entries.append(.examplesHeader(strings.askExamplesHeader))
        for (index, text) in strings.askExamples(oneChat: oneChat).enumerated() {
            entries.append(.example(index: index, text: text))
        }
    }

    entries.append(.readHeader(strings.askReadHeader))
    let read: String
    if let progress {
        if progress.isRunning {
            read = progress.total == 0 ? strings.askCounting : strings.askReading(done: progress.done, total: progress.total)
        } else if progress.done < progress.total {
            read = strings.askReadOn(left: progress.total - progress.done)
        } else {
            read = strings.askReadAll
        }
    } else {
        read = readCount > 0 ? strings.askReadAll : strings.askRead
    }
    entries.append(.read(read))
    if readCount > 0 && progress?.isRunning != true {
        entries.append(.forget(strings.askForget))
    }
    entries.append(.readFooter(strings.askReadFooter(oneChat: oneChat, count: readCount)))
    return entries
}

/// "Ask Your Chats": a question in one's own words, answered with the messages that answer it. With `peerId`, about one
/// chat.
public func astraAskController(context: AccountContext, peerId: EnginePeer.Id? = nil) -> ViewController {
    let accountPeerId = context.account.peerId
    let store = AstraMessageStore.forAccount(context.account)
    let reader = AstraAskReader(context: context, peerId: peerId)
    let initialState = AstraAskState()
    let stateValue = Atomic<AstraAskState>(value: initialState)
    let statePromise = ValuePromise<AstraAskState>(initialState, ignoreRepeated: true)
    let updateState: ((inout AstraAskState) -> Void) -> Void = { update in
        statePromise.set(stateValue.modify { state in
            var state = state
            update(&state)
            return state
        })
    }
    let searchDisposable = MetaDisposable()
    var dismissInputImpl: (() -> Void)?
    var navigationControllerImpl: (() -> NavigationController?)?

    // A question without an answer does not use up a free one.
    let search: (AstraAskQuestion, Bool) -> Void = { question, isTrial in
        var isTrialUsed = !isTrial
        updateState { state in
            state.results = []
            state.isSearching = true
        }
        searchDisposable.set((AstraAskSearch.results(account: context.account, question: question, peerId: peerId, excluded: astraConcealedPeerIds())
        |> deliverOnMainQueue).start(next: { found in
            if !isTrialUsed && !found.results.isEmpty {
                isTrialUsed = true
                AstraAskTrial.use(accountPeerId: accountPeerId)
            }
            updateState { state in
                state.revision += 1
                state.results = found.results
                state.isSearching = !found.isFinal
            }
        }))
    }
    // Where Plus is not on sale there is nothing to offer after the free questions.
    let offersPlus: () -> Bool = {
        return AstraStreakBot.isAvailable && AstraPlus.isOffered(accountPeerId: accountPeerId)
    }
    let ask: () -> Void = {
        let strings = AstraStrings(context.sharedContext.currentPresentationData.with { $0 }.strings)
        let question = AstraAskQuestion(stateValue.with { $0.text }.trimmingCharacters(in: .whitespacesAndNewlines))
        guard !question.isEmpty else {
            astraToast(context: context, strings.askTooShort)
            return
        }
        dismissInputImpl?()
        if !offersPlus() {
            search(question, false)
        } else if !AstraPlus.isActive(accountPeerId: accountPeerId), AstraAskTrial.left(accountPeerId: accountPeerId) > 0 {
            search(question, true)
        } else {
            astraWithPlus(context: context, title: strings.askChats, text: strings.askNeedsPlus, action: {
                search(question, false)
            })
        }
    }

    let arguments = AstraAskArguments(context: context, updateText: { text in
        updateState { state in
            state.text = text
            if text.isEmpty {
                state.results = nil
                state.isSearching = false
            }
        }
        if text.isEmpty {
            searchDisposable.set(nil)
        }
    }, ask: ask, askExample: { text in
        updateState { $0.text = text }
        ask()
    }, open: { result in
        guard let navigationController = navigationControllerImpl?() else {
            return
        }
        let _ = (context.engine.data.get(TelegramEngine.EngineData.Item.Peer.Peer(id: result.messageId.peerId))
        |> deliverOnMainQueue).start(next: { peer in
            guard let peer else {
                return
            }
            // A new screen even if the chat is open below: "back" returns to the answers.
            context.sharedContext.navigateToChatController(NavigateToChatControllerParams(navigationController: navigationController, context: context, chatLocation: .peer(peer), subject: .message(id: .id(result.messageId), highlight: nil, timecode: nil, setupReply: false), keepStack: .always, useExisting: false))
        })
    }, read: {
        reader.toggle()
    }, forget: {
        let presentationData = context.sharedContext.currentPresentationData.with { $0 }
        let strings = AstraStrings(presentationData.strings)
        astraConfirm(context: context, title: strings.askForget, text: strings.askForgetConfirm, action: strings.askForget, isDestructive: true, confirmed: {
            reader.reset()
            store.clearAskTexts()
            // The answers on the screen may be made of the texts just erased.
            searchDisposable.set(nil)
            updateState { state in
                state.results = nil
                state.isSearching = false
                state.revision += 1
            }
        })
    })

    let readCount = combineLatest(queue: .mainQueue(), statePromise.get() |> map { $0.revision } |> distinctUntilChanged, reader.progress.get())
    |> mapToSignal { _ -> Signal<Int, NoError> in
        return store.askReadIds()
        |> map { $0.count }
    }
    let signal = combineLatest(queue: .mainQueue(), context.sharedContext.presentationData, statePromise.get(), reader.progress.get(), readCount)
    |> map { presentationData, state, progress, readCount -> (ItemListControllerState, (ItemListNodeState, Any)) in
        let strings = AstraStrings(presentationData.strings)
        let trialLeft = AstraPlus.isActive(accountPeerId: accountPeerId) || !offersPlus() ? nil : AstraAskTrial.left(accountPeerId: accountPeerId)
        let entries = astraAskEntries(state: state, progress: progress, readCount: readCount, trialLeft: trialLeft, oneChat: peerId != nil, strings: strings)
        let controllerState = ItemListControllerState(presentationData: ItemListPresentationData(presentationData), title: .text(peerId == nil ? strings.askChats : strings.askThisChat), leftNavigationButton: nil, rightNavigationButton: nil, backNavigationButton: ItemListBackButton(title: presentationData.strings.Common_Back))
        let listState = ItemListNodeState(presentationData: ItemListPresentationData(presentationData), entries: entries, style: .blocks, animateChanges: false)
        return (controllerState, (listState, arguments))
    }
    |> afterDisposed {
        searchDisposable.dispose()
        Queue.mainQueue().async {
            reader.stop()
        }
    }

    let controller = ItemListController(context: context, state: signal)
    dismissInputImpl = { [weak controller] in
        controller?.view.endEditing(true)
    }
    navigationControllerImpl = { [weak controller] in
        return controller?.navigationController as? NavigationController
    }
    return controller
}
