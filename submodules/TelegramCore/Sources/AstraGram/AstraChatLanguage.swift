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
        "ты рофлишь": "are you kidding me", "я в ахуе": "I'm fucking shocked",
        "мб": "maybe", "кст": "btw", "пон": "got it", "понял": "got it", "лан": "ok", "ладно": "ok", "сорян": "my bad",
        "прив": "hi", "всм": "wdym", "нзч": "np", "споки": "gn", "рил": "fr", "крч": "anyway", "ок": "ok", "окей": "ok"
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
        "lwk": "если честно", "lowkey": "если честно", "mb": "моя вина, сорян", "my bad": "моя вина, сорян",
        "fym": "в смысле, блядь?", "wym": "в смысле?", "wdym": "в смысле?", "wya": "ты где?", "wyd": "что делаешь?",
        "hbu": "а ты?", "wbu": "а ты?", "hru": "как ты?", "sup": "как дела?", "wsp": "как дела?", "wassup": "как дела?",
        "ty": "спасибо", "thx": "спасибо", "tysm": "спасибо большое", "np": "не за что", "ikr": "вот именно",
        "ik": "знаю", "nvm": "забей", "omw": "уже иду", "otw": "уже в пути", "gtg": "мне пора", "g2g": "мне пора",
        "ttyl": "до связи", "smh": "ну капец", "ofc": "конечно", "bet": "договорились", "fr": "реально",
        "ong": "клянусь", "istg": "клянусь", "ily": "люблю тебя", "gn": "спокойной ночи", "gm": "доброе утро",
        "tbh": "если честно", "imo": "по-моему", "idc": "мне всё равно", "lol": "ахах", "lmfao": "ору",
        "stfu": "заткнись нахуй", "tf": "какого хуя", "k": "ок", "kk": "ок", "pls": "пожалуйста", "plz": "пожалуйста",
        "deadass": "серьёзно", "icl": "не буду врать", "fs": "точно", "hmu": "напиши мне", "lmk": "дай знать",
        "rn": "прямо сейчас", "ion know": "не знаю", "idek": "я даже не знаю",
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

    // The Cyrillic slang above is Russian. Other Cyrillic languages share some of its words with another meaning
    // (Bulgarian «че» is "that"), so it is only used for text that reads as Russian; anything else goes to
    // Telegram's translation as it is.
    private static let otherCyrillicLetters: Set<Character> = [
        "і", "ї", "є", "ґ", "ў", "ј", "љ", "њ", "ћ", "ђ", "џ", "ѓ", "ќ", "ѕ", "ә", "ғ", "қ", "ң", "ө", "ұ", "ү", "һ"
    ]
    private static let bulgarianWords: Set<String> = [
        "е", "си", "са", "съм", "сме", "сте", "ще", "какво", "защо", "това", "тази", "този", "тези", "аз", "ние",
        "вие", "той", "тя", "нещо", "сега", "къде", "кога", "вече", "още", "добре", "мисля", "искам", "трябва",
        "може", "няма", "има", "беше", "бях", "във", "със", "най", "кажи", "благодаря", "здравей", "моля", "дали",
        "обаче", "значи", "колко", "кой", "коя", "кое", "които", "който", "която", "знам", "виж", "хайде", "тук",
        "хубаво", "нали", "лошо", "утре", "днес"
    ]

    private static func containsCyrillic<S: StringProtocol>(_ text: S) -> Bool {
        return text.unicodeScalars.contains(where: { (0x0400 ... 0x04FF).contains($0.value) })
    }

    /// Whether Cyrillic text reads as Russian. `fromLang` is the chat's detected language, when known.
    static func isRussian(_ text: String, fromLang: String? = nil) -> Bool {
        // Slang handling can be turned off remotely if it misreads text: everything then goes to plain translation.
        if AstraRemoteConfig.isOff("slangTranslation") {
            return false
        }
        if let fromLang, !fromLang.isEmpty, !fromLang.lowercased().hasPrefix("ru") {
            return false
        }
        let lowered = text.lowercased()
        guard containsCyrillic(lowered) else { return false }
        if lowered.contains(where: { otherCyrillicLetters.contains($0) }) {
            return false
        }
        // Russian «ъ» only comes before е, ё, ю, я; Bulgarian has it inside words («съм», «път»).
        let scalars = Array(lowered.unicodeScalars)
        for (index, scalar) in scalars.enumerated() where scalar == "ъ" && index + 1 < scalars.count {
            let next = scalars[index + 1]
            if CharacterSet.letters.contains(next), !"еёюя".unicodeScalars.contains(next) {
                return false
            }
        }
        let words = lowered.split(whereSeparator: { !$0.isLetter })
        return !words.contains(where: { bulgarianWords.contains(String($0)) })
    }

    static func shortReply(_ text: String, to language: String, fromLang: String? = nil) -> String? {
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
        if containsCyrillic(key), !isRussian(text, fromLang: fromLang) {
            return nil
        }
        if phrase == phrase.uppercased() {
            translation = translation.uppercased()
        } else if phrase.first?.isUppercase == true {
            translation = translation.prefix(1).uppercased() + translation.dropFirst()
        }
        return text.replacingCharacters(in: range, with: translation)
    }

    // Chat shorthand of each language, spelled out before the text goes to Telegram's translation, which leaves most of
    // it as it is ("lwk", "fym", "tkt" came back untranslated). Only the words of the language the text is in are
    // spelled out ("tb" is "también" in Spanish and "também" in Portuguese), and never when the text is translated into
    // that same language. Links, handles and formatted text are left alone so ranges and identifiers stay intact.
    private static let slang: [String: [String: String]] = [
        "ru": [
            "хз": "не знаю", "пж": "пожалуйста", "спс": "спасибо", "щас": "сейчас",
            "ща": "сейчас", "чё": "что", "че": "что", "пздц": "пиздец", "блд": "блядь",
            "мб": "может быть", "кст": "кстати", "оч": "очень", "пон": "понятно", "прив": "привет", "лан": "ладно",
            "крч": "короче", "кароч": "короче", "щя": "сейчас", "всм": "в смысле", "нзч": "не за что",
            "пжлст": "пожалуйста", "плз": "пожалуйста", "сорян": "извини", "споки": "спокойной ночи", "рил": "реально",
            "тя": "тебя", "мя": "меня", "имхо": "по-моему", "чтоль": "что ли", "ваще": "вообще",
            "норм": "нормально", "спок": "спокойной ночи", "збс": "заебись", "нзн": "не знаю", "чд": "что делаешь",
            "кд": "как дела", "мск": "Москва", "др": "день рождения", "сек": "секунду", "инфа": "информация",
            "комп": "компьютер", "тел": "телефон", "универ": "университет", "общага": "общежитие", "хлеще": "хуже",
            "го": "давай", "изи": "легко", "рофлю": "шучу", "кринж": "стыдно", "жиза": "это так жизненно",
            "чел": "человек", "краш": "тот, кто мне нравится", "агришься": "злишься", "сасный": "классный",
            "вайб": "атмосфера", "душнила": "зануда", "трабл": "проблема", "абьюз": "издевательство"
        ],
        "uk": [
            "шо": "що", "дяк": "дякую", "прів": "привіт", "нзщ": "нема за що", "мб": "може бути", "хз": "хто знає",
            "пжлст": "будь ласка", "спс": "дякую", "кст": "до речі", "щас": "зараз", "ща": "зараз", "шось": "щось",
            "ніч": "ніч", "тіпа": "типу", "го": "давай"
        ],
        "en": [
            "idk": "I don't know", "wtf": "what the fuck", "idgaf": "I don't give a fuck",
            "brb": "be right back", "ngl": "not gonna lie",
            "lwk": "lowkey", "mb": "my bad", "fym": "what the fuck do you mean", "wym": "what do you mean",
            "wdym": "what do you mean", "wya": "where are you", "wyd": "what are you doing", "hbu": "how about you",
            "wbu": "what about you", "hru": "how are you", "wsp": "what's up", "sup": "what's up", "tbh": "to be honest",
            "imo": "in my opinion", "imho": "in my opinion", "rn": "right now", "ofc": "of course", "idc": "I don't care",
            "ik": "I know", "ikr": "I know, right", "smh": "shaking my head", "nvm": "never mind", "omw": "on my way",
            "otw": "on the way", "gtg": "got to go", "ttyl": "talk to you later", "lmk": "let me know",
            "hmu": "hit me up", "istg": "I swear to God", "ong": "on God", "fr": "for real", "ily": "I love you",
            "ty": "thank you", "thx": "thanks", "tysm": "thank you so much", "np": "no problem", "pls": "please",
            "plz": "please", "bc": "because", "cuz": "because", "cus": "because", "u": "you", "ur": "your", "r": "are",
            "ya": "you", "yall": "you all", "ion": "I don't", "finna": "going to", "tryna": "trying to",
            "gonna": "going to", "wanna": "want to", "gotta": "have to", "prolly": "probably", "rly": "really",
            "abt": "about", "tho": "though", "thru": "through", "bout": "about", "ppl": "people", "sm": "so much",
            "tmrw": "tomorrow", "tmr": "tomorrow", "tn": "tonight", "stfu": "shut the fuck up",
            "tf": "the fuck", "af": "as fuck", "asf": "as fuck", "deadass": "seriously", "icl": "I can't lie",
            "fs": "for sure", "idek": "I don't even know", "gn": "good night", "gm": "good morning", "lmfao": "lmao",
            "srsly": "seriously", "def": "definitely", "dw": "don't worry", "wtv": "whatever", "fyi": "for your information",
            "btw": "by the way", "irl": "in real life", "dm": "message", "pmo": "pisses me off", "nun": "nothing",
            "wassup": "what's up", "whatchu": "what you", "gimme": "give me", "lemme": "let me", "dunno": "don't know",
            "kinda": "kind of", "sorta": "sort of", "ain't": "isn't", "aint": "isn't", "yk": "you know", "iykyk": "if you know, you know",
            "bffr": "be for real", "frfr": "for real for real", "nah": "no", "yea": "yeah", "ight": "alright",
            "aight": "alright", "bruh": "bro", "fam": "friend", "bestie": "best friend", "sus": "suspicious",
            "cap": "lie", "rizz": "charm", "mid": "mediocre", "goat": "the greatest of all time", "salty": "upset",
            "lit": "great", "bet": "okay", "slay": "do great", "periodt": "period", "ts": "this shit", "hella": "very",
            "yo": "hey", "y": "why", "k": "okay", "kk": "okay", "pic": "picture", "pics": "pictures",
            "convo": "conversation", "bday": "birthday", "fav": "favorite", "fave": "favorite", "luv": "love",
            "cya": "see you", "ttys": "talk to you soon", "gg": "good game", "omg": "oh my God", "jk": "just kidding"
        ],
        "fr": [
            "jpp": "j'en peux plus", "jsp": "je sais pas", "cv": "ça va", "tkt": "t'inquiète", "stp": "s'il te plaît",
            "svp": "s'il vous plaît", "slt": "salut", "cc": "coucou", "bcp": "beaucoup", "pk": "pourquoi",
            "pq": "pourquoi", "jtm": "je t'aime", "dsl": "désolé", "osef": "on s'en fout", "wsh": "wesh",
            "mtn": "maintenant", "tjr": "toujours", "tjrs": "toujours", "qlq": "quelque", "rdv": "rendez-vous",
            "vrmt": "vraiment", "bjr": "bonjour", "bsr": "bonsoir", "dac": "d'accord", "chui": "je suis",
            "chuis": "je suis", "ptn": "putain", "ptdr": "mort de rire", "mdr": "mort de rire", "pr": "pour",
            "ds": "dans", "jvais": "je vais", "jsuis": "je suis", "tqt": "t'inquiète", "jcp": "je sais pas",
            "auj": "aujourd'hui", "ajd": "aujourd'hui", "bg": "beau gosse", "msg": "message", "dmc": "demain",
            "ouf": "fou", "chelou": "bizarre", "relou": "lourd", "frr": "frère", "wesh": "salut", "kiffe": "aime",
            "grv": "grave", "trkl": "tranquille", "tranquillou": "tranquille", "oklm": "au calme", "askip": "à ce qu'il paraît"
        ],
        "es": [
            "q": "que", "xq": "porque", "pq": "porque", "porq": "porque", "tb": "también", "tmb": "también",
            "tqm": "te quiero mucho", "tkm": "te quiero mucho", "ntp": "no te preocupes", "npi": "ni puta idea",
            "alv": "a la verga", "ptm": "puta madre", "wey": "amigo", "we": "amigo", "bn": "bien", "dnd": "dónde",
            "xfa": "por favor", "pls": "por favor", "grax": "gracias", "salu2": "saludos", "nd": "nada", "msj": "mensaje",
            "vdd": "verdad", "x": "por", "k": "que", "ke": "que", "toy": "estoy", "pa": "para", "pana": "amigo",
            "tío": "amigo", "chido": "genial", "chévere": "genial", "guay": "genial", "neta": "en serio",
            "bro": "hermano", "hdp": "hijo de puta", "ctm": "concha tu madre", "jaja": "jaja", "sip": "sí", "nop": "no"
        ],
        "pt": [
            "vc": "você", "vcs": "vocês", "tb": "também", "tbm": "também", "pq": "porque", "blz": "beleza",
            "vlw": "valeu", "tmj": "tamo junto", "mds": "meu Deus", "n": "não", "q": "que", "td": "tudo",
            "obg": "obrigado", "sdd": "saudade", "msm": "mesmo", "hj": "hoje", "cmg": "comigo", "ctz": "certeza",
            "fds": "fim de semana", "dps": "depois", "agr": "agora", "tô": "estou", "to": "estou", "pfv": "por favor",
            "pf": "por favor", "bjs": "beijos", "kd": "cadê", "qnd": "quando", "qm": "quem", "mt": "muito", "mto": "muito",
            "tlgd": "tá ligado", "slk": "sabe", "mano": "irmão", "suave": "tranquilo", "top": "ótimo", "pprt": "papo reto"
        ],
        "de": [
            "lg": "liebe Grüße", "hdl": "hab dich lieb", "hdgdl": "hab dich ganz doll lieb", "vllt": "vielleicht",
            "kp": "keine Ahnung", "ka": "keine Ahnung", "mfg": "mit freundlichen Grüßen", "ggf": "gegebenenfalls",
            "bzw": "beziehungsweise", "gn8": "gute Nacht", "digga": "Kumpel", "alter": "Alter", "nix": "nichts",
            "jz": "jetzt", "iwie": "irgendwie", "iwann": "irgendwann", "dk": "danke", "thx": "danke", "bb": "bis bald",
            "wg": "wegen", "net": "nicht", "nich": "nicht", "hab": "habe", "grad": "gerade", "bissl": "bisschen",
            "krass": "unglaublich", "geil": "toll", "sry": "sorry", "omg": "oh mein Gott"
        ],
        "it": [
            "cmq": "comunque", "nn": "non", "xké": "perché", "xke": "perché", "xché": "perché", "xche": "perché",
            "tvb": "ti voglio bene", "tvtb": "ti voglio tanto bene", "grz": "grazie", "prg": "prego", "qnd": "quando",
            "sn": "sono", "nnt": "niente", "cm": "come", "dv": "dove", "qlc": "qualcosa", "xò": "però", "xo": "però",
            "c6": "ci sei", "tt": "tutto", "msg": "messaggio", "anke": "anche", "ke": "che", "k": "che", "x": "per"
        ],
        "tr": [
            "slm": "selam", "mrb": "merhaba", "nbr": "ne haber", "tmm": "tamam", "tşk": "teşekkürler", "tsk": "teşekkürler",
            "bşk": "başka", "nslsn": "nasılsın", "iyi": "iyi", "kib": "kendine iyi bak", "hş": "hoşça kal", "aq": "amına koyayım",
            "knk": "kanka", "kanka": "arkadaş", "bi": "bir", "napıyon": "ne yapıyorsun", "naber": "ne haber", "sjsj": "haha"
        ]
    ]

    /// Ordinary words that tell which Latin-script language a chat text is in.
    private static let commonWords: [String: Set<String>] = [
        "en": ["i", "you", "the", "is", "are", "it", "to", "and", "my", "me", "what", "where", "this", "that", "didnt", "dont", "im", "see", "not", "do", "with", "for", "of", "in", "on", "was", "we", "they", "he", "she", "be", "have", "just", "know", "like", "your", "can", "will", "how", "why", "yes", "no", "ok", "lol", "lmao", "bro"],
        "fr": ["je", "tu", "le", "la", "les", "de", "et", "est", "pas", "que", "ça", "ca", "oui", "non", "moi", "toi", "il", "elle", "on", "nous", "vous", "un", "une", "des", "du", "en", "mais", "avec", "pour", "c'est", "suis", "t'es", "quoi", "trop", "bien", "fait", "veux", "mon", "ton"],
        "es": ["que", "el", "la", "los", "las", "de", "y", "no", "es", "yo", "tu", "por", "para", "con", "pero", "muy", "estoy", "estas", "qué", "como", "cómo", "donde", "hola", "sí", "bueno", "jaja", "mi", "te", "lo", "un", "una", "eres", "tengo", "quiero", "hace"],
        "pt": ["eu", "você", "voce", "não", "nao", "que", "de", "é", "tá", "ta", "sim", "muito", "com", "pra", "para", "também", "um", "uma", "meu", "minha", "isso", "aqui", "mas", "ele", "ela", "nós", "obrigado", "tudo", "kkk", "kkkk", "oi"],
        "de": ["ich", "du", "und", "nicht", "ist", "das", "der", "die", "ja", "nein", "mir", "dich", "mich", "wir", "was", "wie", "auch", "aber", "bin", "bist", "hast", "ein", "eine", "mit", "zu", "noch", "schon", "doch", "mal", "heute"],
        "it": ["io", "tu", "che", "non", "è", "di", "il", "la", "sono", "ma", "anche", "perché", "ciao", "si", "come", "cosa", "per", "con", "un", "una", "mi", "ti", "ho", "hai", "molto", "bene", "grazie", "questo"],
        "tr": ["ben", "sen", "ve", "bir", "bu", "ne", "değil", "var", "yok", "çok", "mi", "mı", "da", "de", "ama", "evet", "hayır", "nasıl", "neden", "gibi", "için", "şey", "abi", "ya"]
    ]

    private static let word = try! NSRegularExpression(pattern: #"(?<![\w@#/])[\p{L}\p{N}']*\p{L}[\p{L}\p{N}']*(?![\w/])"#)

    /// English shorthand that is also an ordinary word or unit in some texts: not after a number ("5 mb"), and not a
    /// capitalised word inside a sentence (a name).
    private static let ambiguous: Set<String> = ["mb", "r", "u", "ya", "sm", "tn", "fs", "dm", "def", "ion", "nun", "bout", "fr", "af", "q", "n", "x", "k", "y", "to", "we", "ka", "net", "hab", "top", "pa", "tt", "cm", "bi", "iyi", "alter", "cap", "goat", "lit", "mid", "ts", "yo", "pic", "sus"]

    private static func ukrainianLetters(_ text: String) -> Bool {
        if text.contains(where: { "іїєґІЇЄҐ".contains($0) }) {
            return true
        }
        let words = text.lowercased().split(whereSeparator: { !$0.isLetter })
        // Words Russian does not have (Russian "так", "как" are left out).
        return words.contains(where: { ["що", "шо", "ти", "робиш", "дяк", "дякую", "мені", "тобі", "чому", "бо", "вже", "треба", "шось", "щось", "нема", "можна", "зараз", "трохи", "гарно", "привіт", "ласка", "він", "вона", "вони", "ні", "добре", "сьогодні", "завтра"].contains(String($0)) })
    }

    /// The language of a chat text, for its shorthand: `fromLang` when the chat's language is known, else Cyrillic
    /// letters (Russian or Ukrainian), else the Latin-script language with most of its ordinary words and shorthand in
    /// the text (English when nothing tells).
    static func slangLanguage(_ text: String, fromLang: String? = nil) -> String? {
        if AstraRemoteConfig.isOff("slangTranslation") {
            return nil
        }
        let lowered = text.lowercased()
        if containsCyrillic(lowered) {
            if let fromLang, fromLang.lowercased().hasPrefix("uk") { return "uk" }
            if ukrainianLetters(lowered) { return "uk" }
            return isRussian(text, fromLang: fromLang) ? "ru" : nil
        }
        // The chat's language (`fromLang`) is a guess over many messages; a single message decides by its own words,
        // with the chat's language counting a little.
        let chatLanguage = fromLang.map { String($0.lowercased().prefix(2)) }
        let tokens = lowered.split(whereSeparator: { !$0.isLetter && !$0.isNumber && $0 != "'" }).map(String.init)
        if tokens.isEmpty {
            return nil
        }
        var best = "en"
        var bestScore = 0.0
        for language in ["en", "fr", "es", "pt", "de", "it", "tr"] {
            let words = commonWords[language] ?? []
            let shorthand = slang[language] ?? [:]
            var score = 0.0
            for token in tokens {
                if words.contains(token) { score += 1.0 }
                // Shorthand of one language only counts more than shorthand several languages share.
                if shorthand[token] != nil {
                    let owners = ["en", "fr", "es", "pt", "de", "it", "tr"].filter { slang[$0]?[token] != nil }.count
                    score += owners == 1 ? 1.5 : 0.5
                }
            }
            if chatLanguage == language {
                score += 0.75
            }
            // Letters only some languages have.
            if language == "tr", lowered.contains(where: { "ğışçöü".contains($0) }) && !lowered.contains(where: { "äß".contains($0) }) { score += 1.0 }
            if language == "de", lowered.contains(where: { "äß".contains($0) }) { score += 1.0 }
            if language == "es", lowered.contains(where: { "ñ¿¡".contains($0) }) { score += 1.0 }
            if language == "pt", lowered.contains(where: { "ãõ".contains($0) }) { score += 1.0 }
            if language == "fr", lowered.contains(where: { "œèêàù".contains($0) }) { score += 0.5 }
            if score > bestScore {
                best = language
                bestScore = score
            }
        }
        return best
    }

    static func expanded(_ text: String, to language: String, fromLang: String? = nil) -> String {
        guard !text.contains("://"), !text.contains("@"), !text.contains("www.") else { return text }
        guard let source = slangLanguage(text, fromLang: fromLang), source != String(language.prefix(2)), let shorthand = slang[source] else {
            return text
        }
        var result = text
        for match in word.matches(in: text, range: NSRange(text.startIndex..., in: text)).reversed() {
            guard let range = Range(match.range, in: result) else { continue }
            let key = result[range].lowercased()
            guard let spelled = shorthand[key], spelled.lowercased() != key else { continue }
            if ambiguous.contains(key) {
                // "5 mb", "r2", a capitalised name ("Ya", "Fr.") stay as written.
                let before = result[..<range.lowerBound].trimmingCharacters(in: .whitespaces)
                if let last = before.last, last.isNumber {
                    continue
                }
                if result[range].first?.isUppercase == true && result[range].count > 1 && before.isEmpty == false {
                    continue
                }
            }
            var replacement = spelled
            if result[range].first?.isUppercase == true, result[range] != result[range].uppercased() || result[range].count == 1 {
                replacement = replacement.prefix(1).uppercased() + replacement.dropFirst()
            }
            result.replaceSubrange(range, with: replacement)
        }
        return result
    }

    /// Whether a chat text has shorthand that `expanded` would spell out for `language`.
    static func hasShorthand(_ text: String, to language: String, fromLang: String? = nil) -> Bool {
        return expanded(text, to: language, fromLang: fromLang) != text
    }

    private static let informal = try! NSRegularExpression(
        pattern: #"(?i)\b(?:ч[её]|щас?|хз|пж|спс|норм|пздц|блд|жиза|кринж\w*|рофл\w*|имба|бля(?:ть|дь)?|ху[йеяюи]\w*|нахуй|похуй|пизд\w*|(?:за|вы|до|про|от|на|разъ|по)?[её]б\w*|оху\w*|fuck\w*|shit\w*|wtf|idk|idgaf|lmao|lmfao|ngl|brb|lol|bro|no cap|cringe|putain|merde|bordel|jpp|mdr|ptdr|wesh|tkt|jsp|ptn|osef|alv|ptm|wey|npi|vlw|mds|tmj|digga|krass|cmq|knk|aq|lwk|lowkey|fym|wym|wdym|wya|wyd|istg|ong|deadass|stfu|tf|finna|tryna|icl|pmo|smh|fr fr)\b"#
    )

    // MARK: - Checking what the translation returned

    private static let refusalMarkers = [
        "cannot translate", "can't translate", "can’t translate", "unable to translate", "not able to translate",
        "cannot fulfill", "can't fulfill", "can’t fulfill", "unable to fulfill", "cannot fulfil", "can't fulfil",
        "cannot comply", "can't comply", "cannot assist", "can't assist", "can’t assist", "cannot help with",
        "can't help with", "can’t help with", "cannot provide", "can't provide", "i cannot do that", "i can't do that",
        "gibberish", "random characters", "random string", "language i do not recognize", "language i don't recognize",
        "language i don’t recognize", "the input text", "the text you provided", "the provided text", "appears to be gib",
        "appears to be nonsense", "does not appear to be", "doesn't appear to be", "doesn’t appear to be", "as an ai",
        "i'm sorry, but", "i’m sorry, but", "i am sorry, but", "sorry, but i", "i'm sorry, i can", "i’m sorry, i can",
        "i am sorry, i can", "i apologize, but", "please provide", "could you please provide", "here is the translation",
        "here's the translation", "translation:", "не могу перевести", "не могу выполнить", "извините, но я",
        "к сожалению, я не могу", "предоставьте текст"
    ]

    /// Whether Telegram's translation answered with something other than a translation of `original`: a refusal or
    /// remark about the text ("I'm sorry, I cannot fulfill that request"), or a list of words a short phrase was taken
    /// to be the headword of ("Буду исправить" came back as "Fix. Correct. Repair. Amend. Modify. Rectify. Adjust").
    static func isWrongTranslation(original: String, translated: String) -> Bool {
        let answer = translated.lowercased()
        let source = original.lowercased()
        if let marker = refusalMarkers.first(where: { answer.contains($0) }), !source.contains(marker) {
            // A text that itself apologizes or talks about translating may translate to such words.
            let selfReferential = ["translat", "перев", "извин", "прост", "sorry", "текст", "text", "запрос", "request", "помо", "help", "выполн", "жаль", "вибач", "пробач", "désol", "pardon", "excus", "entschuld", "leid", "siento", "perd", "scus", "desculp", "przepr"]
            if !selfReferential.contains(where: { source.contains($0) }) {
                return true
            }
        }
        func words(_ text: String) -> Int {
            return text.split(whereSeparator: { !$0.isLetter && !$0.isNumber }).count
        }
        func lines(_ text: String) -> Int {
            return text.split(whereSeparator: { $0.isNewline }).filter({ !$0.trimmingCharacters(in: .whitespaces).isEmpty }).count
        }
        let sourceWords = max(1, words(original))
        let answerWords = words(translated)
        if lines(original) <= 1 && lines(translated) >= 3 {
            return true
        }
        if answerWords > max(sourceWords * 4, sourceWords + 10) {
            return true
        }
        // One short phrase turned into a run of one-word sentences ("Fix. Correct. Repair. Amend.").
        if sourceWords <= 4 {
            let sentences = translated.split(whereSeparator: { ".;,\n".contains($0) }).map({ $0.trimmingCharacters(in: .whitespaces) }).filter({ !$0.isEmpty })
            if sentences.count >= 4 && sentences.count > sourceWords + 1 && sentences.allSatisfy({ words($0) <= 2 }) {
                return true
            }
        }
        return false
    }

    /// A short fragment without final punctuation ("Буду исправить") is sometimes read as a dictionary entry; asked
    /// again as a sentence it is translated as one. The added full stop is taken off the answer.
    static func asSentence(_ text: String) -> String? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let last = trimmed.last, !".!?…)»\"".contains(last), last.unicodeScalars.first?.properties.isEmojiPresentation != true else {
            return nil
        }
        return trimmed + "."
    }

    static func removingAddedStop(_ translated: String) -> String {
        let trimmed = translated.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.hasSuffix("."), !trimmed.hasSuffix("..") {
            return String(trimmed.dropLast())
        }
        return trimmed
    }

    static func isInformal(_ text: String, fromLang: String? = nil) -> Bool {
        var russian: Bool?
        for match in informal.matches(in: text, range: NSRange(text.startIndex..., in: text)) {
            guard let range = Range(match.range, in: text) else { continue }
            if !containsCyrillic(text[range]) {
                return true
            }
            let isRussianText = russian ?? isRussian(text, fromLang: fromLang)
            russian = isRussianText
            if isRussianText {
                return true
            }
        }
        return false
    }
}
