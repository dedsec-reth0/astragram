import Foundation
import NaturalLanguage
import UIKit
import Display
import TelegramCore
import AccountContext

/// AstraGram: "Translate my messages" in chosen chats. What the user sends there is translated (by Telegram's
/// translation) into the language picked for that chat, and the translation is sent in its place.
public enum AstraOutgoingTranslation {
    private static let storageKey = "astragram.outgoingTranslation"

    /// The languages offered: a code Telegram's translation takes, and its name in Russian and English.
    public static let languages: [(code: String, ru: String, en: String)] = [
        ("en", "Английский", "English"),
        ("ru", "Русский", "Russian"),
        ("uk", "Украинский", "Ukrainian"),
        ("de", "Немецкий", "German"),
        ("fr", "Французский", "French"),
        ("es", "Испанский", "Spanish"),
        ("it", "Итальянский", "Italian"),
        ("pt", "Португальский", "Portuguese"),
        ("pl", "Польский", "Polish"),
        ("tr", "Турецкий", "Turkish"),
        ("ar", "Арабский", "Arabic"),
        ("zh", "Китайский", "Chinese"),
        ("ja", "Японский", "Japanese"),
        ("ko", "Корейский", "Korean"),
        ("hi", "Хинди", "Hindi"),
        ("kk", "Казахский", "Kazakh"),
        ("uz", "Узбекский", "Uzbek")
    ]

    private static func load() -> [String: String] {
        return (UserDefaults.standard.dictionary(forKey: AstraOutgoingTranslation.storageKey) as? [String: String]) ?? [:]
    }

    /// The language the user's messages in this chat are translated into (nil: not translated).
    public static func language(peerId: EnginePeer.Id) -> String? {
        return AstraOutgoingTranslation.load()["\(peerId.toInt64())"]
    }

    public static func setLanguage(_ code: String?, peerId: EnginePeer.Id) {
        var current = AstraOutgoingTranslation.load()
        current["\(peerId.toInt64())"] = code
        UserDefaults.standard.set(current, forKey: AstraOutgoingTranslation.storageKey)
    }

    /// Whether the translator answered with a refusal ("I cannot translate this text…") instead of a translation, as it
    /// does for text it cannot make sense of. Such an answer must never be sent in place of the user's message. A text
    /// that itself says so is translated to the same words, so the original is checked too.
    public static func isRefusal(original: String, translated: String) -> Bool {
        let answer = translated.lowercased()
        let markers = ["cannot translate", "can't translate", "can’t translate", "unable to translate", "not able to translate", "gibberish", "random characters", "random string", "language i do not recognize", "language i don't recognize", "language i don’t recognize", "the input text", "the text you provided", "the provided text", "appears to be gib", "appears to be nonsense", "does not appear to be", "doesn't appear to be", "doesn’t appear to be", "as an ai", "cannot fulfill", "can't fulfill", "can’t fulfill", "cannot assist", "can't assist", "cannot help with", "can't help with", "i'm sorry, i can", "i’m sorry, i can", "i apologize, but", "i'm sorry, but", "i’m sorry, but", "i am sorry, but", "sorry, but i"]
        guard markers.contains(where: { answer.contains($0) }) else {
            return false
        }
        let source = original.lowercased()
        // A message that itself apologizes or talks about text and translation may translate to such words.
        return !["translat", "gibberish", "random", "перев", "бессмысл", "извин", "прост", "sorry", "текст", "text", "input", "жаль", "вибач", "пробач", "désol", "pardon", "excus", "entschuld", "leid", "siento", "perd", "scus", "desculp", "przepr"].contains(where: { source.contains($0) })
    }

    /// What of `text` goes to the translator, or nil when it goes out as it is: a message template (";name") is
    /// translated as the text it stands for, a plugin's command is left for the plugin.
    public static func textToTranslate(_ text: String, to language: String) -> String? {
        if AstraPluginManager.shared.isCommand(text) {
            return nil
        }
        // A translation would drop the text hidden in the message ("Double Bottom").
        if AstraDoubleBottom.secret(in: text) != nil {
            return nil
        }
        let expanded = AstraPluginHooks.templateText(text) ?? text
        return AstraOutgoingTranslation.isAlready(expanded, in: language) ? nil : expanded
    }

    /// Whether the text is already in `language`, so it goes out as written. Asked to "translate" English into
    /// English, the server rewrites it ("mb didnt see it lwk" came back as "mb didn't see it, lol.").
    public static func isAlready(_ text: String, in language: String) -> Bool {
        let letters = text.unicodeScalars.filter { CharacterSet.letters.contains($0) }
        guard !letters.isEmpty else {
            return true
        }
        if language == "en" {
            guard letters.allSatisfy({ $0.isASCII }) else {
                return false
            }
            // The system recognizer reads chat English as another language ("wyd rn u tryna come thru" as Polish), so
            // common English and chat words decide first.
            let tokens = text.lowercased().split(whereSeparator: { !$0.isLetter && $0 != "'" && $0 != "’" }).map { String($0).replacingOccurrences(of: "’", with: "'") }
            let known = tokens.filter { AstraOutgoingTranslation.englishChatWords.contains($0) }.count
            if Double(known) >= Double(tokens.count) * 0.4 {
                return true
            }
        }
        let recognizer = NLLanguageRecognizer()
        recognizer.processString(text)
        let hypotheses = recognizer.languageHypotheses(withMaximum: 3)
        guard let top = hypotheses.max(by: { $0.value < $1.value }) else {
            return false
        }
        let code = top.key.rawValue.lowercased()
        let matches = code == language || code.hasPrefix(language + "-")
        return matches && (top.value >= 0.8 || (language == "en" && top.value >= 0.5))
    }

    private static let englishChatWords: Set<String> = [
        "i", "im", "i'm", "me", "my", "mine", "you", "your", "you're", "we", "us", "our", "he", "she", "it", "it's", "its",
        "they", "them", "the", "a", "an", "and", "or", "but", "so", "to", "of", "in", "on", "at", "for", "with", "from",
        "is", "are", "was", "were", "be", "been", "am", "do", "does", "did", "didnt", "didn't", "dont", "don't", "cant",
        "can't", "can", "will", "would", "should", "could", "have", "has", "had", "not", "no", "yes", "yeah", "yea", "ok",
        "okay", "what", "where", "when", "why", "how", "who", "this", "that", "there", "here", "just", "now", "see", "saw",
        "go", "going", "come", "get", "got", "know", "think", "want", "need", "like", "love", "good", "bad", "sorry",
        "thanks", "please", "too", "all", "out", "up", "if", "then", "than", "about", "again", "still", "really", "lol",
        "lmao", "lwk", "mb", "fym", "wym", "wdym", "wya", "wyd", "idk", "ngl", "tbh", "imo", "rn", "u", "ur", "r", "ya",
        "tryna", "finna", "gonna", "wanna", "gotta", "bet", "fr", "ong", "istg", "bro", "bruh", "tmrw", "thru", "tho",
        "smh", "omw", "nvm", "ikr", "hbu", "wbu", "pls", "plz", "thx", "ty", "np", "btw", "ofc", "cuz", "bc", "deadass"
    ]

    public static func languageName(_ code: String, russian: Bool) -> String {
        guard let language = AstraOutgoingTranslation.languages.first(where: { $0.code == code }) else {
            return code
        }
        return russian ? language.ru : language.en
    }
}
