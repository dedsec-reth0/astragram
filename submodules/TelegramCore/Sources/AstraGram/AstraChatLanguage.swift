import Foundation

/// Telegram often detects the wrong language for one-word replies. Only translate a
/// whole phrase locally: the same words inside a sentence can mean something else.
enum AstraChatLanguage {
    private static let english: [String: String] = [
        "хз": "idk", "хуй знает": "fuck if I know", "бля": "fuck", "блять": "fuck",
        "блядь": "fuck", "пиздец": "holy fuck", "это пиздец": "this is fucked up",
        "какого хуя": "what the fuck", "какого хрена": "what the hell",
        "ты охуел": "are you out of your fucking mind", "иди нахуй": "fuck off",
        "иди на хуй": "fuck off", "мне похуй": "I don't give a fuck", "похуй": "fuck it",
        "заебись": "fucking great", "охуенно": "fucking awesome", "заебало": "I'm fucking sick of it",
        "жиза": "so relatable", "кринж": "cringe", "имба": "overpowered",
        "чё": "what", "че": "what", "норм": "fine", "спс": "thanks", "пж": "please",
        "щас": "one sec", "ща": "one sec", "рофл": "lol", "пздц": "holy fuck",
        "ахуеть": "holy fuck", "охуеть": "holy fuck", "ору": "lmao", "пох": "whatever",
        "ты рофлишь": "are you kidding me", "я в ахуе": "I'm fucking shocked"
    ]

    private static let russian: [String: String] = [
        "wtf": "какого хуя", "what the fuck": "какого хуя", "fuck off": "иди нахуй",
        "holy shit": "охренеть", "holy fuck": "пиздец", "fuck": "блядь",
        "i don't give a fuck": "мне похуй", "idgaf": "мне похуй", "fuck it": "похуй",
        "fucking awesome": "охуенно", "this is fucked up": "это пиздец",
        "lmao": "ору", "idk": "не знаю", "brb": "щас вернусь", "ngl": "если честно",
        "fr fr": "реально", "no cap": "без шуток", "cringe": "кринж", "bro": "бро",
        "fuck if i know": "хуй знает", "fucking great": "заебись", "fml": "да пошло всё нахуй",
        "mdr": "ору", "ptdr": "умираю со смеху", "jpp": "я больше не могу",
        "putain": "блядь", "merde": "дерьмо", "je m'en fous": "мне пофиг",
        "je m'en bats les couilles": "мне похуй", "va te faire foutre": "иди нахуй"
    ]

    private static let french: [String: String] = [
        "хз": "jsp", "хуй знает": "j’en sais rien, putain", "пж": "stp", "спс": "merci",
        "бля": "putain", "блять": "putain", "блядь": "putain", "какого хуя": "c’est quoi ce bordel",
        "мне похуй": "je m’en bats les couilles", "иди нахуй": "va te faire foutre",
        "иди на хуй": "va te faire foutre", "ты охуел": "t’es complètement taré ou quoi",
        "пиздец": "putain de merde", "это пиздец": "c’est la merde", "ору": "mdr",
        "заебись": "putain c’est génial", "заебало": "j’en ai plein le cul", "рофл": "mdr"
    ]

    static func shortReply(_ text: String, to language: String) -> String? {
        guard text.utf8.count <= 160 else { return nil }
        // Preserve the original punctuation and emoji on both sides, including joined emoji.
        func decoration(_ character: Character) -> Bool {
            return character.isWhitespace || "!?.,…".contains(character) ||
                character.unicodeScalars.first?.properties.isEmojiPresentation == true
        }
        guard let start = text.firstIndex(where: { !decoration($0) }),
              let end = text.lastIndex(where: { !decoration($0) }) else { return nil }
        let range = start ..< text.index(after: end)
        let phrase = text[range]
        let key = phrase.lowercased().split(whereSeparator: { $0.isWhitespace }).joined(separator: " ").replacingOccurrences(of: "’", with: "'")
        let translation: String?
        switch language {
        case "en": translation = english[key]
        case "ru": translation = russian[key]
        case "fr": translation = french[key]
        default: return nil
        }
        guard var translation else { return nil }
        if phrase == phrase.uppercased() {
            translation = translation.uppercased()
        } else if phrase.first?.isUppercase == true {
            translation = translation.prefix(1).uppercased() + translation.dropFirst()
        }
        return text.replacingCharacters(in: range, with: translation)
    }

    // Expand shorthand in context before language detection. Skip links, handles
    // and formatted text so ranges and literal identifiers remain intact.
    private static let shorthand = [
        "хз": "не знаю", "пж": "пожалуйста", "спс": "спасибо", "щас": "сейчас",
        "ща": "сейчас", "чё": "что", "че": "что", "пздц": "пиздец", "блд": "блядь",
        "idk": "I don't know", "wtf": "what the fuck", "idgaf": "I don't give a fuck",
        "brb": "be right back", "ngl": "not gonna lie", "jpp": "j'en peux plus"
    ]
    private static let word = try! NSRegularExpression(pattern: #"(?<![\w@#/])\p{L}+(?![\w/])"#)

    static func expanded(_ text: String, to language: String) -> String {
        guard !text.contains("://"), !text.contains("@"), !text.contains("www.") else { return text }
        var result = text
        for match in word.matches(in: text, range: NSRange(text.startIndex..., in: text)).reversed() {
            guard let range = Range(match.range, in: result) else { continue }
            let key = result[range].lowercased()
            guard let replacement = shorthand[key] else { continue }
            let source = key == "jpp" ? "fr" : (key.first?.isASCII == true ? "en" : "ru")
            if source != language {
                result.replaceSubrange(range, with: replacement)
            }
        }
        return result
    }

    private static let informal = try! NSRegularExpression(
        pattern: #"(?i)\b(?:ч[её]|щас?|хз|пж|спс|норм|пздц|блд|жиза|кринж\w*|рофл\w*|имба|бля(?:ть|дь)?|ху[йеяюи]\w*|нахуй|похуй|пизд\w*|(?:за|вы|до|про|от|на|разъ|по)?[её]б\w*|оху\w*|fuck\w*|shit\w*|wtf|idk|idgaf|lmao|ngl|brb|lol|bro|no cap|cringe|putain|merde|bordel|jpp|mdr|ptdr|wesh)\b"#
    )

    static func isInformal(_ text: String) -> Bool {
        return informal.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)) != nil
    }
}
