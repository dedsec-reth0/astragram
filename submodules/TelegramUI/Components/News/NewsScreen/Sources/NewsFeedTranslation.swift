import Foundation
import SwiftSignalKit
import AccountContext
import TelegramCore
import TelegramPresentationData
import TelegramUIPreferences
import TranslateUI
import NewsFeedSupport
import NewsFeedComponents

/// A language's name in the app's language: the app's own string where it has one (the chat's translation bar's), else
/// the system's.
func newsTranslationLanguageName(_ code: String, strings: PresentationStrings) -> String {
    if let value = strings.primaryComponent.dict["Translation.Language.\(code)"] {
        return value
    }
    var interfaceLanguage = strings.baseLanguageCode
    let rawSuffix = "-raw"
    if interfaceLanguage.hasSuffix(rawSuffix) {
        interfaceLanguage = String(interfaceLanguage.dropLast(rawSuffix.count))
    }
    let locale = Locale(identifier: interfaceLanguage)
    // "pt-BR" by its region too, beside "pt".
    let name = code.contains("-") ? locale.localizedString(forIdentifier: code) : locale.localizedString(forLanguageCode: code)
    return name.map { $0.capitalized(with: locale) } ?? code.uppercased()
}

/// The language posts are translated into: the one the app's message Translation translates into (the language last
/// picked in its sheet, else the app's), as supported; English otherwise.
func newsTranslationTarget(context: AccountContext, appSettings: TranslationSettings) -> String {
    let strings = context.sharedContext.currentPresentationData.with { $0 }.strings
    let target = translationTargetLanguage(
        storedLanguage: appSettings.translateToLanguage,
        sourceLanguage: "",
        baseLanguage: strings.baseLanguageCode,
        ignoredLanguages: appSettings.ignoredLanguages ?? [],
        systemLanguages: systemLanguageCodes(),
        preferredLanguages: Locale.preferredLanguages
    )
    if supportedTranslationLanguages.contains(target) {
        return target
    }
    let normalized = normalizeTranslationLanguage(target)
    return supportedTranslationLanguages.contains(normalized) ? normalized : "en"
}

/// The languages never translated, as detection names them: the app's Do Not Translate.
func newsExcludedTranslationLanguages(context: AccountContext, appSettings: TranslationSettings) -> Set<String> {
    return Set(effectiveIgnoredTranslationLanguages(context: context, ignoredLanguages: appSettings.ignoredLanguages).map(normalizeTranslationLanguage))
}

/// The device's News settings and the app's translation settings, with their changes.
func newsFeedSettingsSignal(context: AccountContext) -> Signal<(feed: NewsFeedSettings, translation: TranslationSettings), NoError> {
    return context.sharedContext.accountManager.sharedData(keys: [ApplicationSpecificSharedDataKeys.newsFeedSettings, ApplicationSpecificSharedDataKeys.translationSettings])
    |> map { sharedData -> (feed: NewsFeedSettings, translation: TranslationSettings) in
        return (
            sharedData.entries[ApplicationSpecificSharedDataKeys.newsFeedSettings]?.get(NewsFeedSettings.self) ?? .defaultSettings,
            sharedData.entries[ApplicationSpecificSharedDataKeys.translationSettings]?.get(TranslationSettings.self) ?? .defaultSettings
        )
    }
}

/// A post text's language (normalized, `normalizeTranslationLanguage`), or nil: links, mentions, hashtags and code are
/// left out (they read as English), a text with too few letters is too short to tell, and the recognizer must be at
/// least even on a language translation supports.
private func newsDetectedLanguage(text: String, entities: [MessageTextEntity]?) -> String? {
    let hypotheses = translationLanguageHypotheses(text: text, removing: translationLanguageIgnoredRanges(entities))
    guard hypotheses.letterCount >= 10, let best = hypotheses.best(among: Set(supportedTranslationLanguages)), best.probability >= 0.5 else {
        return nil
    }
    return best.code
}

/// A message as its translation shows it: the stored translation's text and entities in place of its own (the entities'
/// attribute replaced where it is: the compact row reads the last one, the bubble the first).
private func newsTranslatedMessage(_ message: EngineMessage, translation: TranslationMessageAttribute) -> EngineMessage {
    var attributes = message.attributes
    if let index = attributes.firstIndex(where: { $0 is TextEntitiesMessageAttribute }) {
        attributes[index] = TextEntitiesMessageAttribute(entities: translation.entities)
    } else if !translation.entities.isEmpty {
        attributes.append(TextEntitiesMessageAttribute(entities: translation.entities))
    }
    return EngineMessage(message._asMessage().withUpdatedText(translation.text).withUpdatedAttributes(attributes))
}

/// The translation stored on a message, by the feed or by its chat. One with no text (a rich message's page) has nothing
/// for a row to show, and one that is the text itself translated nothing.
private func newsStoredTranslation(_ message: EngineMessage) -> TranslationMessageAttribute? {
    guard let translation = message.attributes.first(where: { $0 is TranslationMessageAttribute }) as? TranslationMessageAttribute else {
        return nil
    }
    return translation.text.isEmpty || astraTranslationIsText(translation, text: message.text) ? nil : translation
}

/// AstraGram: the translation of the feed's posts. The rules are Telegram's (NewsFeedSupport's
/// `NewsForYouTranslation.swift`); the requests are our chat's own (`translateMessageIds`), not the server feed's, and so
/// are the settings (`TranslationSettings`). What each post shows (`shown`), the requests for the posts near the screen
/// (`scan`), and "Show Original".
final class NewsFeedTranslation {
    private let context: AccountContext
    /// nil: translation off, or the settings not read yet.
    private var rules: NewsForYouTranslationSettings?
    /// Detected languages by message, for the text they were detected in.
    private var detected: [EngineMessage.Id: (textHash: Int, language: String?)] = [:]
    private var requests = NewsTranslationRequests()
    /// One request at a time (the server rations them); the next scan takes the rest.
    private var isTranslating = false
    private let translateDisposable = MetaDisposable()
    /// Posts switched to their original ("Show Original"), for the screen's lifetime.
    private var originalPosts = Set<AnyHashable>()
    /// The messages near the screen whose translation is on its way, from the last scan: their rows shimmer.
    private var pendingMessageIds = Set<EngineMessage.Id>()
    /// What each post's row showed at its last build, and the posts whose row switched since `takeSwitchedPosts`.
    private var shownStates: [AnyHashable: ShownState] = [:]
    private var switchedPosts = Set<AnyHashable>()
    private var settingsDisposable: Disposable?
    private var isUpdateScheduled = false

    /// What posts show changed (their translation pending included): the rows are laid out again.
    var updated: (() -> Void)?
    /// What a scan decides by changed (the settings, a request's answer): the posts near the screen are scanned again.
    var needsScan: (() -> Void)?
    /// Bumped with every change a scan reads beyond the feed.
    private(set) var scanVersion = 0

    init(context: AccountContext) {
        self.context = context
    }

    deinit {
        self.settingsDisposable?.dispose()
        self.translateDisposable.dispose()
    }

    /// News is first shown: until then nothing is read or asked.
    func start() {
        guard self.settingsDisposable == nil else {
            return
        }
        self.settingsDisposable = (newsFeedSettingsSignal(context: self.context)
        |> deliverOnMainQueue).start(next: { [weak self] settings in
            guard let self else {
                return
            }
            var rules: NewsForYouTranslationSettings?
            if settings.feed.translatesPosts {
                let target = newsTranslationTarget(context: self.context, appSettings: settings.translation)
                rules = NewsForYouTranslationSettings(target: target, targetLanguage: normalizeTranslationLanguage(target), excludedLanguages: newsExcludedTranslationLanguages(context: self.context, appSettings: settings.translation))
            }
            guard self.rules != rules else {
                return
            }
            if self.rules?.target != rules?.target {
                // A late answer for the old target must not replace a translation for the new one.
                self.translateDisposable.set(nil)
                self.isTranslating = false
                self.requests.cancelInFlight()
            }
            self.rules = rules
            self.pendingMessageIds = []
            self.updated?()
            self.scanInputsChanged()
        })
    }

    private func scanInputsChanged() {
        self.scanVersion += 1
        self.needsScan?()
    }

    /// A message's language, detected once for its text.
    private func language(of message: EngineMessage, textHash: Int) -> String? {
        if let cached = self.detected[message.id], cached.textHash == textHash {
            return cached.language
        }
        let language = newsDetectedLanguage(text: message.text, entities: message.textEntitiesAttribute?.entities)
        self.detected[message.id] = (textHash, language)
        return language
    }

    /// `detectsAlways`: detect its language even with no translation stored for the target (the requests need it; what a
    /// row shows does not).
    private func translationMessage(_ message: EngineMessage, rules: NewsForYouTranslationSettings, detectsAlways: Bool) -> NewsTranslationMessage {
        let stored = newsStoredTranslation(message)?.toLang
        let hasText = !message.text.isEmpty
        let needsLanguage = hasText && (detectsAlways || stored == rules.target)
        let textHash = needsLanguage ? message.text.hashValue : 0
        return NewsTranslationMessage(id: message.id, textHash: textHash, hasText: hasText, language: needsLanguage ? self.language(of: message, textHash: textHash) : nil, storedTranslation: stored)
    }

    /// The post's state under the current rules, which is its menu item too: Show Original while it shows its
    /// translation, Show Translation while switched to its original; nil when there is nothing to switch.
    func state(post: AnyHashable, messages: [EngineMessage]) -> NewsPostTranslationState? {
        guard let rules = self.rules else {
            return nil
        }
        return newsPostTranslationState(messages.map { self.translationMessage($0, rules: rules, detectsAlways: false) }, settings: rules, showsOriginal: self.originalPosts.contains(post))
    }

    /// A post's messages as its row shows them, its badge, and whether its translation is on its way; nil when shown as
    /// stored.
    func shown(post: AnyHashable, messages: [EngineMessage], strings: PresentationStrings) -> NewsShownPost? {
        guard let rules = self.rules else {
            self.noteShown(post: post, state: ShownState(target: nil, indices: []))
            return nil
        }
        let isPending = !self.originalPosts.contains(post) && messages.contains(where: { self.pendingMessageIds.contains($0.id) && newsStoredTranslation($0)?.toLang != rules.target })
        let pendingTranslation = isPending ? rules.target : nil
        guard case let .translated(indices, source, target)? = self.state(post: post, messages: messages) else {
            self.noteShown(post: post, state: ShownState(target: nil, indices: []))
            return pendingTranslation.map { NewsShownPost(messages: messages, translationBadge: nil, pendingTranslation: $0, chatTranslation: nil) }
        }
        self.noteShown(post: post, state: ShownState(target: target, indices: indices))
        var shownMessages = messages
        for index in indices {
            if let translation = newsStoredTranslation(messages[index]) {
                shownMessages[index] = newsTranslatedMessage(messages[index], translation: translation)
            }
        }
        let badge = NewsPostTranslationBadge(
            title: "\(source.uppercased()) \u{2192} \(target.uppercased())",
            accessibilityLabel: strings.News_Post_Translated(newsTranslationLanguageName(source, strings: strings), newsTranslationLanguageName(target, strings: strings)).string
        )
        return NewsShownPost(messages: shownMessages, translationBadge: badge, pendingTranslation: pendingTranslation, chatTranslation: nil)
    }

    /// What a post's row shows of a translation: its target and the messages that show it (none: the original).
    private struct ShownState: Equatable {
        let target: String?
        let indices: [Int]
    }

    private func noteShown(post: AnyHashable, state: ShownState) {
        if let previous = self.shownStates.updateValue(state, forKey: post), previous != state {
            self.switchedPosts.insert(post)
        }
    }

    /// The posts whose row switched between its original and its translation since the last call.
    func takeSwitchedPosts() -> Set<AnyHashable> {
        let result = self.switchedPosts
        self.switchedPosts.removeAll()
        return result
    }

    /// Show Original / Show Translation: the post's choice for the screen's lifetime.
    func toggleOriginal(post: AnyHashable) {
        if self.originalPosts.remove(post) == nil {
            self.originalPosts.insert(post)
        }
        self.updated?()
    }

    /// The messages of the posts near the screen (`newsTranslationWindow`, in the feed's order): those to translate are
    /// asked for, a request at a time.
    func scan(messages: [EngineMessage]) {
        var pending = Set<EngineMessage.Id>()
        if let rules = self.rules {
            let translationMessages = messages.map { self.translationMessage($0, rules: rules, detectsAlways: true) }
            if !self.isTranslating {
                let keys = self.requests.take(translationMessages, settings: rules)
                if !keys.isEmpty {
                    self.translate(keys, target: rules.target)
                }
            }
            for message in translationMessages where self.requests.isPending(message, settings: rules) {
                pending.insert(message.id)
            }
        }
        guard self.pendingMessageIds != pending else {
            return
        }
        self.pendingMessageIds = pending
        // The rows are being laid out: their pass runs on the next turn.
        guard !self.isUpdateScheduled else {
            return
        }
        self.isUpdateScheduled = true
        DispatchQueue.main.async { [weak self] in
            guard let self else {
                return
            }
            self.isUpdateScheduled = false
            self.updated?()
        }
    }

    private func translate(_ keys: [NewsTranslationRequestKey], target: String) {
        self.isTranslating = true
        // Answered on a later turn: a request with nothing to ask completes at once, inside the scan.
        self.translateDisposable.set((translateMessageIds(context: self.context, messageIds: keys.map(\.id), fromLang: nil, toLang: target)
        |> then(.complete() |> delay(0.05, queue: .mainQueue()))
        |> deliverOnMainQueue).start(completed: { [weak self] in
            guard let self else {
                return
            }
            self.isTranslating = false
            self.requests.complete(keys)
            // An answer that stored nothing changes no row: the next posts are taken now, not at the next scroll.
            self.scanInputsChanged()
        }))
    }
}
