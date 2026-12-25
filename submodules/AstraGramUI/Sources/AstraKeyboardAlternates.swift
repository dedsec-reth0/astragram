import Foundation

/// The letters behind a key of AstraGram's keyboard: what Shift gives, and what holding the key offers, as on the iOS
/// keyboard. Every letter of a language's alphabet is on a key, on Shift, or behind a held key.
enum AstraKeyboardAlternates {
    /// Georgian has no capital letters: Shift gives the letters that have no key of their own.
    private static let georgianShift: [String: String] = [
        "წ": "ჭ", "რ": "ღ", "ტ": "თ", "ს": "შ", "ჯ": "ჟ", "ზ": "ძ", "ც": "ჩ"
    ]

    /// Languages whose script has no capitals: a sentence there does not begin with Shift on.
    static func hasCapitals(language: String) -> Bool {
        return language != "ka" && language != "he" && language != "ar"
    }

    /// The key's letter with Shift on.
    static func shifted(_ letter: String, language: String) -> String {
        switch language {
        case "ka":
            return georgianShift[letter] ?? letter
        case "tr", "az":
            if letter == "i" {
                return "İ"
            }
        default:
            break
        }
        if letter == "ß" {
            return "ẞ"
        }
        // A letter whose capital form is several characters (և, ΐ) stays as it is.
        let upper = letter.uppercased()
        return upper.unicodeScalars.count == letter.unicodeScalars.count ? upper : letter
    }

    /// The same for a whole word or label; Georgian letters are left alone.
    static func capitalized(_ text: String, language: String) -> String {
        guard hasCapitals(language: language), let first = text.first else {
            return text
        }
        return shifted(String(first), language: language) + String(text.dropFirst())
    }

    private static let latin: [String: String] = [
        "a": "àáâäæãåāą", "c": "çćč", "e": "èéêëēėę", "g": "ğ", "i": "ìíîïīį", "l": "ł", "n": "ñń",
        "o": "òóôöõœøō", "s": "ßśšş", "u": "ùúûüū", "y": "ÿý", "z": "žźż"
    ]

    /// What a language puts first, before the other Latin letters, or all it has when it is not written in Latin.
    private static let own: [String: [String: String]] = [
        "ru": ["е": "ё", "ь": "ъ"],
        "uk": ["г": "ґ", "ь": "ʼ"],
        "be": ["е": "ё", "г": "ґ", "ь": "ʼ"],
        "kk": ["е": "ё", "ь": "ъ"],
        "fr": ["a": "âæ", "c": "ç", "e": "êë", "i": "îï", "o": "ôœ", "u": "ùûü", "y": "ÿ"],
        "es": ["a": "á", "e": "é", "i": "í", "o": "ó", "u": "úü"],
        "it": ["a": "àá", "e": "èé", "i": "ìí", "o": "òó", "u": "ùú"],
        "pt": ["a": "áâãà", "e": "éê", "i": "í", "o": "óôõ", "u": "úü"],
        "pl": ["a": "ą", "c": "ć", "e": "ę", "l": "ł", "n": "ń", "o": "ó", "s": "ś", "z": "żź"],
        "tr": ["a": "â", "ı": "îi", "i": "îı", "u": "ûü"],
        "az": ["ü": "w", "ı": "i", "i": "ı"],
        "uz": ["ʻ": "ʼ’"],
        "el": ["α": "ά", "ε": "έ", "η": "ή", "ι": "ίϊΐ", "ο": "ό", "υ": "ύϋΰ", "ω": "ώ"],
        "ar": ["ا": "أإآء", "د": "ذ", "ي": "ئى", "ه": "ة", "و": "ؤ"]
    ]

    private static let symbols: [String: String] = [
        "-": "–—•", "\"": "«»“”„", "'": "’‘`", "?": "¿", "!": "¡", ".": "…", "₽": "$€£¥", "&": "§", "0": "°", "%": "‰"
    ]

    private static let latinLanguages: Set<String> = ["en", "de", "fr", "es", "it", "pt", "pl", "tr", "az", "uz"]

    /// What holding a key offers besides its own letter, the likeliest first. Letters with a key of their own are left out.
    static func alternates(for key: String, language: String, rows: [String], shift: Bool) -> [String] {
        if let list = symbols[key] {
            return list.map { String($0) }
        }
        if language == "ka" {
            guard let other = georgianShift[key] else {
                return []
            }
            return [shift ? key : other]
        }
        var list = own[language]?[key] ?? ""
        if latinLanguages.contains(language) {
            list += latin[key] ?? ""
        }
        var seen = Set<Character>(rows.joined())
        var result: [String] = []
        for letter in list where seen.insert(letter).inserted {
            result.append(shift ? shifted(String(letter), language: language) : String(letter))
        }
        return result
    }
}
