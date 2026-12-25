import Foundation

/// Checks of what an AI answered, apart from the network and the screens, so tests can run them.
public enum AstraAIAnswer {
    private static let refusalMarkers = [
        "i cannot fulfill", "i can't fulfill", "i cannot help with", "i can't help with",
        "i'm sorry, but i can", "i am programmed to be", "harmless ai", "as an ai language model",
        "i cannot assist", "i can't assist", "offensive and inappropriate", "inappropriate language",
        "не могу выполнить", "не могу помочь с", "я не могу обработать"
    ]

    /// Words of a text that itself refuses, apologizes or asks for help: its translation or correction may well read
    /// like a refusal.
    private static let sourceStems = [
        "can't", "cannot", "can not", "unable", "sorry", "help", "assist", "fulfil", "inappropriate", "offensive",
        "не могу", "не може", "не смогу", "помо", "допомо", "выполн", "викон", "обработ", "извин", "прост", "вибач", "пробач",
        "жаль", "désol", "pardon", "excus", "aider", "entschuld", "leid", "helfen", "siento", "perd", "ayud",
        "scus", "aiut", "desculp", "ajud", "przepr", "pomóc", "pomoc"
    ]

    /// A canned "I can't help with that" instead of an answer about `source`.
    public static func isRefusal(_ answer: String, to source: String) -> Bool {
        let lower = AstraAIAnswer.normalized(answer)
        guard lower.count < 600, AstraAIAnswer.refusalMarkers.contains(where: { lower.contains($0) }) else {
            return false
        }
        let original = AstraAIAnswer.normalized(source)
        return !AstraAIAnswer.sourceStems.contains(where: { original.contains($0) })
    }

    private static func normalized(_ text: String) -> String {
        return text.lowercased().replacingOccurrences(of: "’", with: "'")
    }
}

/// Formatting of a text that a plugin changed.
enum AstraEntityEdits {
    /// The entities that still hold after `old` became `new`: those wholly before or wholly after the changed part (the
    /// latter moved along with it). One that touches the change is dropped, as its text is no longer the same.
    static func preserved(_ entities: [MessageTextEntity], from old: String, to new: String) -> [MessageTextEntity] {
        let oldUnits = Array(old.utf16)
        let newUnits = Array(new.utf16)
        let shorter = min(oldUnits.count, newUnits.count)
        var prefix = 0
        while prefix < shorter, oldUnits[prefix] == newUnits[prefix] {
            prefix += 1
        }
        // Not between the halves of an emoji.
        if prefix > 0, UTF16.isLeadSurrogate(oldUnits[prefix - 1]) {
            prefix -= 1
        }
        var suffix = 0
        while suffix < shorter - prefix, oldUnits[oldUnits.count - 1 - suffix] == newUnits[newUnits.count - 1 - suffix] {
            suffix += 1
        }
        if suffix > 0, UTF16.isTrailSurrogate(oldUnits[oldUnits.count - suffix]) {
            suffix -= 1
        }
        let suffixStart = oldUnits.count - suffix
        let shift = newUnits.count - oldUnits.count
        var result: [MessageTextEntity] = []
        for entity in entities where !entity.range.isEmpty && entity.range.upperBound <= oldUnits.count {
            if entity.range.upperBound <= prefix {
                result.append(entity)
            } else if entity.range.lowerBound >= suffixStart {
                result.append(MessageTextEntity(range: (entity.range.lowerBound + shift) ..< (entity.range.upperBound + shift), type: entity.type))
            }
        }
        return result
    }
}
