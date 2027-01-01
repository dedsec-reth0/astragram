import Foundation
import UIKit
import Postbox
import SwiftSignalKit
import TelegramCore
import TelegramPresentationData
import TelegramUIPreferences
import AccountContext

/// Downloads `resource` of `media` in `message` (it may already be cached) and returns the path of its data.
public func astraDownloadResource(context: AccountContext, message: Message, media: Media, resource: TelegramMediaResource) -> Signal<String?, NoError> {
    let mediaBox = context.account.postbox.mediaBox
    let reference = AnyMediaReference.message(message: MessageReference(message), media: media).resourceReference(resource)
    let fetch = fetchedMediaResource(mediaBox: mediaBox, userLocation: .peer(message.id.peerId), userContentType: .other, reference: reference)
    let completed = mediaBox.resourceData(resource)
    |> filter { $0.complete }
    |> take(1)
    |> map { data -> String? in
        return data.path
    }
    |> timeout(5.0 * 60.0, queue: Queue.concurrentDefaultQueue(), alternate: .single(nil))
    return Signal { subscriber in
        let fetchDisposable = fetch.start()
        let completedDisposable = completed.start(next: { value in
            subscriber.putNext(value)
            subscriber.putCompletion()
        })
        return ActionDisposable {
            fetchDisposable.dispose()
            completedDisposable.dispose()
        }
    }
}

private func astraAuthorName(_ message: Message, strings: PresentationStrings, nameDisplayOrder: PresentationPersonNameOrder) -> String {
    if !message.flags.contains(.Incoming) {
        return AstraStrings(strings).you
    }
    if let author = message.author {
        return EnginePeer(author).displayTitle(strings: strings, displayOrder: nameDisplayOrder)
    }
    if let peer = message.peers[message.id.peerId] {
        return EnginePeer(peer).displayTitle(strings: strings, displayOrder: nameDisplayOrder)
    }
    return "?"
}

private func astraMediaLabel(_ message: Message, isRussian: Bool) -> String? {
    for media in message.media {
        if media is TelegramMediaImage {
            return isRussian ? "[фото]" : "[photo]"
        } else if let file = media as? TelegramMediaFile {
            if file.isVoice {
                return isRussian ? "[голосовое]" : "[voice]"
            } else if file.isInstantVideo {
                return isRussian ? "[видеосообщение]" : "[video message]"
            } else if file.isSticker {
                return isRussian ? "[стикер]" : "[sticker]"
            } else if file.isVideo {
                return isRussian ? "[видео]" : "[video]"
            } else {
                return isRussian ? "[файл]" : "[file]"
            }
        } else if media is TelegramMediaPoll {
            return isRussian ? "[опрос]" : "[poll]"
        } else if media is TelegramMediaMap {
            return isRussian ? "[геопозиция]" : "[location]"
        }
    }
    return nil
}

/// A chat as plain text, "[date] Name: text" per line (chat export and AI summaries).
public func astraChatTranscript(messages: [Message], strings: PresentationStrings, nameDisplayOrder: PresentationPersonNameOrder) -> String {
    let isRussian = AstraStrings(strings).isRussian
    let formatter = DateFormatter()
    formatter.dateFormat = "yyyy-MM-dd HH:mm"
    var lines: [String] = []
    for message in messages {
        var text = message.text
        if let label = astraMediaLabel(message, isRussian: isRussian) {
            text = text.isEmpty ? label : label + " " + text
        }
        if text.isEmpty {
            continue
        }
        let date = formatter.string(from: Date(timeIntervalSince1970: Double(message.timestamp)))
        lines.append("[\(date)] \(astraAuthorName(message, strings: strings, nameDisplayOrder: nameDisplayOrder)): \(text)")
    }
    return lines.joined(separator: "\n")
}

/// Whole percentages of `counts` that add up to 100: the points lost to rounding go to the largest remainders.
func astraPercentages(_ counts: [Int]) -> [Int] {
    let total = counts.reduce(0, +)
    if total <= 0 {
        return counts.map { _ in 0 }
    }
    var result = counts.map { $0 * 100 / total }
    let missing = 100 - result.reduce(0, +)
    let byRemainder = counts.indices.sorted(by: { lhs, rhs in
        let lhsRemainder = counts[lhs] * 100 % total
        let rhsRemainder = counts[rhs] * 100 % total
        return lhsRemainder != rhsRemainder ? lhsRemainder > rhsRemainder : lhs < rhs
    })
    for index in byRemainder.prefix(missing) {
        result[index] += 1
    }
    return result
}

/// Chat statistics over `messages`: totals, per author, media and active hours.
public func astraChatStatistics(messages: [Message], strings: PresentationStrings, nameDisplayOrder: PresentationPersonNameOrder) -> String {
    let isRussian = AstraStrings(strings).isRussian
    // By the author, not the name: two people may have the same one. Nil is the user.
    var perAuthor: [PeerId?: (name: String, count: Int)] = [:]
    var perHour = [Int](repeating: 0, count: 24)
    var mediaCount = 0
    var characters = 0
    let calendar = Calendar.current
    for message in messages {
        let authorId: PeerId? = message.flags.contains(.Incoming) ? (message.author?.id ?? message.id.peerId) : nil
        perAuthor[authorId, default: (name: astraAuthorName(message, strings: strings, nameDisplayOrder: nameDisplayOrder), count: 0)].count += 1
        if astraMediaLabel(message, isRussian: isRussian) != nil {
            mediaCount += 1
        }
        characters += message.text.count
        let hour = calendar.component(.hour, from: Date(timeIntervalSince1970: Double(message.timestamp)))
        perHour[hour] += 1
    }
    var lines: [String] = []
    lines.append((isRussian ? "Сообщений: " : "Messages: ") + "\(messages.count)")
    if let first = messages.first, let last = messages.last {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: isRussian ? "ru_RU" : "en_US")
        formatter.dateStyle = .medium
        lines.append((isRussian ? "Период: " : "Period: ") + formatter.string(from: Date(timeIntervalSince1970: Double(first.timestamp))) + " — " + formatter.string(from: Date(timeIntervalSince1970: Double(last.timestamp))))
    }
    lines.append((isRussian ? "Медиа: " : "Media: ") + "\(mediaCount)")
    lines.append((isRussian ? "Символов: " : "Characters: ") + "\(characters)")
    lines.append("")
    lines.append(isRussian ? "По участникам:" : "By author:")
    let authors = perAuthor.values.sorted(by: { $0.count != $1.count ? $0.count > $1.count : $0.name < $1.name })
    let percentages = astraPercentages(authors.map { $0.count })
    for (index, author) in authors.enumerated() {
        lines.append("• \(author.name): \(author.count) (\(percentages[index])%)")
    }
    if let busiest = perHour.enumerated().max(by: { $0.element < $1.element }), busiest.element > 0 {
        lines.append("")
        lines.append((isRussian ? "Самый активный час: " : "Busiest hour: ") + String(format: "%02d:00", busiest.offset))
    }
    return lines.joined(separator: "\n")
}

/// The AI actions of the message menu.
public enum AstraAIAction {
    case translate
    case summarize
    case explain
    case reply
    case improve
    case formal
    case friendly
    case chatSummary
    case actionPoints

    /// What Telegram's AI editor does for this action; nil: only AstraGram's AI does it.
    public var telegramMode: TelegramComposeAIMessageMode? {
        switch self {
        case .improve:
            return .proofread
        case .formal:
            return .stylize(emojify: false, style: .prompt("Rewrite the text in a polite, formal tone, keeping its meaning and language."))
        case .friendly:
            return .stylize(emojify: false, style: .prompt("Rewrite the text in a warm, friendly, casual tone, keeping its meaning and language."))
        case .translate, .summarize, .explain, .reply, .chatSummary, .actionPoints:
            return nil
        }
    }

    public func prompt(languageName: String) -> String {
        let answerLanguage = "Answer in \(languageName)."
        switch self {
        case .translate:
            return "Translate the user's message into \(languageName). Translate slang, abbreviations, idioms and swear words by meaning in context. Match the intensity and register of a native speaker in a chat, including the difference between an insult, a joke and an intensifier. Avoid literal calques, censorship, and adding profanity. Keep names, links, mentions, emoji and line breaks intact. Reply with the translation only."
        case .summarize:
            return "Summarize the user's message in 1-3 short sentences. \(answerLanguage)"
        case .explain:
            return "Explain the user's message simply: meaning, context, slang or terms. \(answerLanguage)"
        case .reply:
            return "Suggest three short, natural replies to this chat message, each on its own line, numbered. Use the message's language."
        case .improve:
            return "Fix grammar, spelling and punctuation and make the text read naturally, keeping its meaning and language. Reply with the improved text only."
        case .formal:
            return "Rewrite the text in a polite, formal tone, keeping its meaning and language. Reply with the rewritten text only."
        case .friendly:
            return "Rewrite the text in a warm, friendly, casual tone, keeping its meaning and language. Reply with the rewritten text only."
        case .chatSummary:
            return "The user gives a chat transcript. Summarize what was discussed: main topics, decisions and open questions, as a short list. \(answerLanguage)"
        case .actionPoints:
            return "The user gives a chat transcript. List the key points, the tasks and promises (who, what, when) and the questions still waiting for an answer. \(answerLanguage)"
        }
    }
}

/// The name of the interface language, for AI prompts.
public func astraLanguageName(_ strings: PresentationStrings) -> String {
    let code = strings.baseLanguageCode.lowercased()
    if code.hasPrefix("ru") {
        return "Russian"
    }
    if let name = Locale(identifier: "en").localizedString(forLanguageCode: code) {
        return name
    }
    return "English"
}
