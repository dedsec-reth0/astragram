import Foundation

/// AstraGram: a question about the person's own chats ("когда у Вани день рождения?", "where is that address?") as what
/// to look for and what an answer looks like. No AI and no network: words, their endings and the shape of a date, an
/// address, a number. `AstraAskSearch` finds the messages, this says how well each one answers.
public struct AstraAskQuestion: Equatable {
    /// What the question asks for, by its shape in a text.
    public enum Kind: Equatable {
        case date
        case time
        case place
        case phone
        case link
        case amount
        case code
    }

    /// One thing the message has to be about, by any of its forms.
    struct Topic: Equatable {
        /// Beginnings of words, or whole phrases (with a space), or whole short words (`exact`).
        var stems: [String]
        var exact: [String]
        var phrases: [String]
        /// What to ask Telegram's search for.
        var queries: [String]
        /// The word only names the kind of the answer ("адрес"): it helps, but a message may do without it.
        var isCue: Bool
    }

    public let text: String
    public let kind: Kind?
    let topics: [Topic]
    /// Everything that may be a name: compared with the chats' titles.
    public let names: [String]
    let isAboutBirthday: Bool

    public init(_ text: String) {
        self.text = text
        let words = AstraAskText.words(text)
        let joined = " " + words.joined(separator: " ") + " "

        var kind: Kind?
        if joined.contains(" во сколько ") || joined.contains(" what time ") || joined.contains(" время ") {
            kind = .time
        } else {
            for word in words {
                if let found = AstraAskQuestion.kinds.first(where: { $0.stems.contains(where: { word.hasPrefix($0) }) || $0.exact.contains(word) }) {
                    // "где адрес": the noun says more than the question word.
                    if kind == nil || !found.isQuestionWord {
                        kind = found.kind
                    }
                }
            }
        }

        var topics: [Topic] = []
        var used = Set<String>()
        for known in AstraAskQuestion.known {
            let isNamed = known.phrases.contains(where: { joined.contains(" \($0)") }) || words.contains(where: { word in
                known.exact.contains(word) || known.stems.contains(where: { word.hasPrefix($0) })
            })
            if isNamed {
                topics.append(known)
                for word in words where known.exact.contains(word) || known.stems.contains(where: { word.hasPrefix($0) }) || known.phrases.contains(where: { $0.split(separator: " ").contains(where: { word.hasPrefix($0) }) }) {
                    used.insert(word)
                }
            }
        }
        let isAboutBirthday = topics.first == AstraAskQuestion.birthday
        if isAboutBirthday {
            kind = .date
        }
        var names: [String] = []
        for word in words where !used.contains(word) && !AstraAskQuestion.stopWords.contains(word) {
            let stem = AstraAskText.stem(word)
            if topics.contains(where: { $0.stems == [stem] }) {
                continue
            }
            if AstraAskQuestion.kinds.contains(where: { !$0.isQuestionWord && ($0.exact.contains(word) || $0.stems.contains(where: { word.hasPrefix($0) })) }) {
                topics.append(Topic(stems: [stem], exact: [], phrases: [], queries: [word], isCue: true))
                continue
            }
            names.append(word)
            topics.append(Topic(stems: [stem], exact: [], phrases: [], queries: [word], isCue: false))
        }
        self.kind = kind
        self.topics = topics
        self.names = names
        self.isAboutBirthday = isAboutBirthday
    }

    private init(text: String, kind: Kind?, topics: [Topic], names: [String], isAboutBirthday: Bool) {
        self.text = text
        self.kind = kind
        self.topics = topics
        self.names = names
        self.isAboutBirthday = isAboutBirthday
    }

    /// Whether a chat's title is named in the question ("у Вани" for "Ваня Петров").
    public func isNamed(_ title: String) -> Bool {
        return !self.nameWords(title).isEmpty
    }

    private func nameWords(_ title: String) -> Set<String> {
        let title = AstraAskText.words(title)
        return Set(self.names.filter { name in
            title.contains(where: { AstraAskText.isSameName(name, $0) })
        })
    }

    /// The question once it is asked in the chat of `title`: the name says where to look, not what for.
    public func inside(title: String) -> AstraAskQuestion {
        let named = self.nameWords(title)
        guard !named.isEmpty else {
            return self
        }
        let stems = Set(named.map(AstraAskText.stem))
        return AstraAskQuestion(text: self.text, kind: self.kind, topics: self.topics.filter { topic in
            return !(topic.stems.count == 1 && topic.exact.isEmpty && topic.phrases.isEmpty && !topic.isCue && stems.contains(topic.stems[0]))
        }, names: self.names.filter { !named.contains($0) }, isAboutBirthday: self.isAboutBirthday)
    }

    /// Whether there is anything to look for.
    public var isEmpty: Bool {
        return self.topics.isEmpty && self.kind == nil
    }

    /// What Telegram's own search is asked, the most telling first.
    public var queries: [String] {
        var result: [String] = []
        let main = self.topics.filter { !$0.isCue }
        if main.count > 1 {
            result.append(main.compactMap { $0.queries.first }.joined(separator: " "))
        }
        // Every topic's first word before anybody's second.
        for index in 0 ..< 4 {
            for topic in main + self.topics.filter({ $0.isCue }) where index < topic.queries.count {
                result.append(topic.queries[index])
            }
        }
        if main.isEmpty, let kind = self.kind {
            result.append(contentsOf: AstraAskQuestion.shapeQueries(kind))
        }
        var seen = Set<String>()
        return Array(result.filter { seen.insert($0).inserted }.prefix(6))
    }

    private static func shapeQueries(_ kind: Kind) -> [String] {
        switch kind {
        case .place:
            return ["адрес", "улица", "ул", "address"]
        case .phone:
            return ["номер", "телефон", "+7"]
        case .link:
            return ["https"]
        case .code:
            return ["пароль", "код", "password"]
        case .amount, .date, .time:
            return []
        }
    }

    // MARK: The answer

    public struct Answer: Equatable {
        /// Above 0; a message that answers nothing has no `Answer`.
        public var score: Double
        /// The date, the address or the number itself, as it stands in the message.
        public var span: String?
    }

    /// How well a message answers. `isCongratulation` marks a wish on the day itself: its own date is the answer.
    public func answer(in text: String) -> Answer? {
        guard !text.isEmpty else {
            return nil
        }
        let words = AstraAskText.words(text)
        let joined = " " + words.joined(separator: " ") + " "
        func isIn(_ topic: Topic) -> Bool {
            return topic.phrases.contains(where: { joined.contains(" \($0)") }) || words.contains(where: { word in
                topic.exact.contains(word) || topic.stems.contains(where: { AstraAskText.isSame(stem: $0, word: word) })
            })
        }
        let main = self.topics.filter { !$0.isCue }
        let found = main.filter(isIn).count
        let hasCue = self.topics.contains(where: { $0.isCue && isIn($0) })
        // The person pasted or sent the same question before.
        if words == AstraAskText.words(self.text) {
            return nil
        }
        // Looked for only in what is about the question: it is the slow part.
        guard main.isEmpty || found > 0 else {
            return nil
        }
        var span = self.kind.flatMap { AstraAskText.span($0, in: text) }
        // "вайфай kot12345": what the password is for is named, the word "password" is not.
        if span == nil && self.kind == .code && !main.isEmpty {
            span = AstraAskText.loneCode(in: text)
        }

        var score: Double
        if main.isEmpty {
            // "где тот адрес?": anything that looks like one.
            if self.kind != nil {
                guard span != nil || hasCue else {
                    return nil
                }
                score = span != nil ? 0.7 : 0.2
            } else {
                guard hasCue else {
                    return nil
                }
                score = 0.5
            }
        } else {
            score = Double(found) / Double(main.count)
            // With several words asked about, one of them alone is mostly chance.
            if main.count > 1 && found == 1 {
                score *= 0.6
            }
            if span != nil {
                score += 0.6
            }
        }
        if hasCue {
            score += 0.2
        }
        if text.trimmingCharacters(in: .whitespacesAndNewlines).hasSuffix("?") {
            score *= 0.6
        }
        // A long text has everything in it.
        if words.count > 120 {
            score *= 0.7
        }
        return Answer(score: score, span: span)
    }

    /// Whether the message wishes a happy birthday, so that it was sent on the day.
    public func isWish(_ text: String) -> Bool {
        guard self.isAboutBirthday else {
            return false
        }
        let joined = " " + AstraAskText.words(text).joined(separator: " ")
        return [" с днем рождения", " с др", " с днюхой", " с прошедшим днем рождения", " happy birthday", " happy bday"].contains(where: { joined.hasPrefix($0) || joined.contains($0 + " ") || joined.hasSuffix($0) }) && !joined.contains(" с прошедшим") && !joined.contains(" с наступающим")
    }

    // MARK: The words

    private struct KindWords {
        let kind: Kind
        let stems: [String]
        let exact: [String]
        let isQuestionWord: Bool
    }

    private static let kinds: [KindWords] = [
        KindWords(kind: .date, stems: [], exact: ["когда", "when"], isQuestionWord: true),
        KindWords(kind: .place, stems: [], exact: ["где", "куда", "where"], isQuestionWord: true),
        KindWords(kind: .amount, stems: [], exact: ["сколько", "почем"], isQuestionWord: true),
        KindWords(kind: .date, stems: [], exact: ["дата", "дату", "date"], isQuestionWord: false),
        KindWords(kind: .place, stems: ["адрес", "address"], exact: [], isQuestionWord: false),
        KindWords(kind: .phone, stems: ["телефон", "phone"], exact: ["номер", "номера"], isQuestionWord: false),
        KindWords(kind: .link, stems: ["ссылк"], exact: ["сайт", "link", "url", "website"], isQuestionWord: false),
        KindWords(kind: .amount, stems: ["стоит", "стоил", "цена", "цену", "стоимост"], exact: ["price", "cost"], isQuestionWord: false),
        KindWords(kind: .code, stems: ["парол", "password"], exact: ["код", "пин", "pin", "code"], isQuestionWord: false)
    ]

    private static let birthday = Topic(stems: ["днюх", "birthday"], exact: ["др", "bday"], phrases: ["день рожд", "дня рожд", "днем рожд", "дню рожд"], queries: ["день рождения", "рождения", "днюха", "birthday"], isCue: false)
    private static let known: [Topic] = [
        birthday,
        Topic(stems: ["вайфа", "wifi"], exact: ["wi"], phrases: ["wi fi", "вай фа"], queries: ["wifi", "вайфай", "wi-fi"], isCue: false),
        Topic(stems: ["домофон", "подъезд"], exact: [], phrases: [], queries: ["домофон", "подъезд"], isCue: false)
    ]

    private static let stopWords: Set<String> = [
        "когда", "где", "куда", "откуда", "кто", "кого", "кому", "что", "чего", "чем", "какой", "какая", "какое", "какие", "каком", "какую", "какого", "сколько", "почему", "зачем", "как", "ли", "чей", "чья",
        "я", "ты", "он", "она", "оно", "мы", "вы", "они", "мне", "меня", "мной", "тебе", "тебя", "ему", "его", "ей", "ее", "им", "их", "нам", "нас", "вам", "вас", "мой", "моя", "мое", "мои", "твой", "твоя", "твои", "наш", "наша", "свой",
        "у", "в", "во", "на", "с", "со", "к", "ко", "о", "об", "обо", "от", "до", "за", "из", "по", "под", "над", "при", "про", "для", "без", "и", "а", "но", "или", "же", "бы", "не", "ни", "то",
        "тот", "та", "те", "того", "той", "тому", "ту", "этот", "эта", "это", "эти", "этого", "этой", "эту", "там", "тут", "здесь", "был", "была", "было", "были", "есть", "будет", "быть",
        "сказал", "сказала", "говорил", "говорила", "говорили", "писал", "писала", "писали", "написал", "написала", "скинул", "скинула", "скидывал", "скидывала", "кинул", "кинула", "прислал", "прислала", "присылал", "присылала", "отправил", "отправила", "отправлял",
        "найди", "найти", "покажи", "напомни", "помнишь", "подскажи", "пожалуйста", "последний", "раз", "мы", "время",
        "when", "where", "who", "whom", "what", "which", "why", "how", "is", "are", "was", "were", "do", "does", "did", "the", "a", "an", "my", "your", "his", "her", "their", "our", "me", "you", "he", "she", "they", "we", "i", "it", "to", "of", "in", "on", "at", "for", "from", "with", "and", "or", "that", "this", "s", "much", "many", "time", "find", "show", "send", "sent", "said", "say", "tell", "told", "please", "last"
    ]
}

/// Words, their endings, and the shapes of an answer.
enum AstraAskText {
    static func words(_ text: String) -> [String] {
        return text.lowercased().replacingOccurrences(of: "ё", with: "е").split(whereSeparator: { !$0.isLetter && !$0.isNumber }).map(String.init)
    }

    private static let endings: [String] = [
        "иями", "ями", "ами", "ией", "иям", "ием", "иях", "ого", "его", "ому", "ему", "ыми", "ими", "ала", "ила", "али", "или", "ать", "ить", "еть",
        "ая", "яя", "ое", "ее", "ые", "ие", "ый", "ий", "ой", "ей", "ую", "юю", "ам", "ям", "ах", "ях", "ов", "ев", "ом", "ем", "ал", "ил", "ия", "ию", "ии",
        "а", "я", "о", "е", "ы", "и", "у", "ю", "ь", "й",
        "ing", "ed", "es", "s"
    ]

    /// The word without its ending; at least three letters stay.
    static func stem(_ word: String) -> String {
        for ending in endings where word.hasSuffix(ending) && word.count - ending.count >= 3 {
            return String(word.dropLast(ending.count))
        }
        return word
    }

    static func isSame(stem: String, word: String) -> Bool {
        if word == stem || self.stem(word) == stem {
            return true
        }
        return stem.count >= 4 && word.hasPrefix(stem) && word.count - stem.count <= 4
    }

    /// "вани" and "ваня", "олегу" and "олег", but not "вани" and "ванесса".
    static func isSameName(_ lhs: String, _ rhs: String) -> Bool {
        if lhs == rhs {
            return true
        }
        guard lhs.count >= 3, rhs.count >= 3 else {
            return false
        }
        let shared = nameStems(lhs).intersection(nameStems(rhs)).map { $0.count }.max() ?? 0
        // Two letters are enough only between short names ("оля", "оле").
        return shared >= 3 || (shared == 2 && max(lhs.count, rhs.count) <= 4)
    }

    /// "андрея" may be of "андрей" or "андре": every way to take an ending off.
    private static func nameStems(_ word: String) -> Set<String> {
        var result: Set<String> = [word]
        for ending in ["ем", "ей", "ой", "ом", "а", "я", "ы", "и", "е", "у", "ю", "ь", "й"] where word.hasSuffix(ending) && word.count - ending.count >= 2 {
            result.insert(String(word.dropLast(ending.count)))
        }
        return result
    }

    private static func expression(_ pattern: String) -> NSRegularExpression? {
        return try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive])
    }

    private static let month = "(?:январ|феврал|март|апрел|ма[йя]|июн|июл|август|сентябр|октябр|ноябр|декабр|january|february|march|april|may|june|july|august|september|october|november|december)\\w*"
    private static let dates = [
        expression("(?<![\\d.])\\d{1,2}(?:-?го)?\\s+\(month)(?:\\s+\\d{4})?"),
        expression("\\b(?:january|february|march|april|may|june|july|august|september|october|november|december)\\s+\\d{1,2}\\b"),
        expression("(?<![\\d.,/])(?:0?[1-9]|[12]\\d|3[01])[./](?:0?[1-9]|1[0-2])(?:[./](?:19|20)?\\d{2})?(?![\\d%/])"),
        expression("\\b(?:завтра|послезавтра|tomorrow|(?:в|во)\\s+(?:понедельник|вторник|среду|четверг|пятницу|субботу|воскресенье)|on\\s+(?:monday|tuesday|wednesday|thursday|friday|saturday|sunday))\\b")
    ]
    private static let times = [
        expression("(?<![\\d:.])(?:[01]?\\d|2[0-3]):[0-5]\\d(?![\\d:])"),
        expression("\\b(?:в|к|at)\\s+\\d{1,2}(?:\\s*(?:час\\w*|утра|дня|вечера|ночи|am|pm))?\\b(?![.:/]\\d)")
    ]
    private static let places = [
        expression("\\b(?:ул\\.?|улиц\\w*|просп\\w*\\.?|пр-т|пер\\.|переул\\w*|шоссе|наб\\.|набережн\\w*|бульвар\\w*|бул\\.|площад\\w*|мкр\\.?|микрорайон\\w*)\\s*[\\w\\-]+[^\\n!?]{0,60}?\\d+\\w?(?:[,\\s]+(?:кв|квартира|подъезд|этаж|корп|к|стр)\\.?\\s*\\d+)*"),
        expression("\\b\\d{1,5}(?:\\s?(?:bis|ter))?,?\\s+(?:rue|avenue|av\\.?|boulevard|bd|place|quai|chemin|impasse)\\s+[^\\n!?,]{2,50}"),
        expression("\\b\\d{1,5}\\s+(?:[\\w']+\\s+){1,4}(?:street|st|avenue|ave|road|rd|lane|ln|drive|dr|boulevard|blvd|square)\\b\\.?"),
        expression("https?://(?:maps\\.google|goo\\.gl/maps|maps\\.app\\.goo\\.gl|yandex\\.\\w+/maps|maps\\.apple|2gis)\\S*")
    ]
    private static let phones = [expression("(?<![\\d+])\\+?\\d(?:[\\s()\\-]{0,2}\\d){8,13}(?!\\d)")]
    private static let links = [expression("https?://[^\\s<>]+"), expression("(?<![@\\w])(?:[a-z0-9-]+\\.)+(?:com|ru|org|net|io|me|app|fr|de|uk|ua|kz|by|рф|dev|tv|shop|online|site)\\b(?:/[^\\s<>]*)?")]
    private static let amounts = [
        expression("(?<![\\d.,])\\d[\\d\\s.,]*\\s?(?:к|k|тыс\\.?|тысяч\\w*|млн)?\\s?(?:€|\\$|£|₽|₴|₸|евро|euros?|eur\\b|долл\\w*|usd\\b|бакс\\w*|руб\\w*|р\\.|р\\b|грн\\b|тенге)"),
        expression("(?:€|\\$|£)\\s?\\d[\\d.,]*"),
        expression("(?<![\\d.,])\\d[\\d.,]*\\s?(?:к|k|тыс\\.?|тысяч\\w*)\\b")
    ]
    private static let codes = [expression("\\b(?:парол\\w*|код\\w*|пин\\w*|password|pass|code|pin)\\b(?:\\s+(?:от|для|на|for|is|to|к)(?:\\s+[^\\s:\\d]+(?=[\\s:])){0,3}?)?\\s*[:\\-–—=]?\\s*(\\S*\\d\\S*|(?<=[:\\-–—=]\\s?)\\S{4,})")]

    /// The first piece of `text` with the shape of `kind`.
    /// The first word made of both letters and digits, a link aside.
    static func loneCode(in text: String) -> String? {
        for word in text.prefix(2000).split(whereSeparator: { $0.isWhitespace }) {
            let word = word.trimmingCharacters(in: CharacterSet(charactersIn: ",;:.()\"«»"))
            if word.count >= 6 && !word.contains("/") && word.contains(where: { $0.isNumber }) && word.contains(where: { $0.isLetter }) {
                return word
            }
        }
        return nil
    }

    static func span(_ kind: AstraAskQuestion.Kind, in text: String) -> String? {
        // The start of a message is enough, and a long one would cost much.
        let source = String(text.prefix(2000))
        let expressions: [NSRegularExpression?]
        switch kind {
        case .date:
            expressions = dates
        case .time:
            expressions = times
        case .place:
            expressions = places
        case .phone:
            expressions = phones
        case .link:
            expressions = links
        case .amount:
            expressions = amounts
        case .code:
            expressions = codes
        }
        let range = NSRange(source.startIndex..., in: source)
        for case let expression? in expressions {
            guard let match = expression.firstMatch(in: source, options: [], range: range) else {
                continue
            }
            let group = match.numberOfRanges > 1 && match.range(at: 1).location != NSNotFound ? match.range(at: 1) : match.range
            guard let found = Range(group, in: source) else {
                continue
            }
            let result = source[found].trimmingCharacters(in: CharacterSet.whitespacesAndNewlines.union(CharacterSet(charactersIn: ",;")))
            if !result.isEmpty {
                return String(result)
            }
        }
        return nil
    }
}
