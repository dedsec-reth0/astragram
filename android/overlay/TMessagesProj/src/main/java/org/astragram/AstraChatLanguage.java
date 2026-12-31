package org.astragram;

import java.util.ArrayList;
import java.util.Arrays;
import java.util.HashMap;
import java.util.HashSet;
import java.util.Locale;
import java.util.regex.Matcher;
import java.util.regex.Pattern;

/**
 * Chat language: whole short replies translated on the device, shorthand spelled out before the text goes to Telegram's
 * translation, and a check of what the translation answered. The word lists are those of the iPhone app
 * (AstraChatLanguage.swift).
 */
class AstraChatLanguage {
    private static final int FLAGS = Pattern.CASE_INSENSITIVE | Pattern.UNICODE_CASE;
    private static final String[] LATIN = {"en", "fr", "es", "pt", "de", "it", "tr"};

    private static HashMap<String, String> map(String... pairs) {
        HashMap<String, String> result = new HashMap<>();
        for (int i = 0; i + 1 < pairs.length; i += 2) {
            result.put(pairs[i], pairs[i + 1]);
        }
        return result;
    }

    private static HashSet<String> set(String... words) {
        return new HashSet<>(Arrays.asList(words));
    }

    private static final HashMap<String, String> english = map(
        "хз", "idk", "хуй знает", "fuck if I know", "бля", "fuck", "блять", "fuck", "блядь", "fuck", "пиздец", "holy fuck", "это пиздец", "this is fucked up", "какого хуя", "what the fuck", "какого хрена",
        "what the hell", "ты охуел", "are you out of your fucking mind", "иди нахуй", "fuck off", "иди на хуй", "fuck off", "мне похуй", "I don't give a fuck", "похуй", "fuck it", "заебись", "fucking great",
        "охуенно", "fucking awesome", "заебало", "I'm fucking sick of it", "жиза", "so relatable", "кринж", "cringe", "имба", "overpowered", "чё", "what", "че", "what", "норм", "fine", "спс", "thanks", "пж",
        "please", "щас", "one sec", "ща", "one sec", "рофл", "lol", "пздц", "holy fuck", "ахуеть", "holy fuck", "охуеть", "holy fuck", "ору", "lmao", "пох", "whatever", "ты рофлишь", "are you kidding me",
        "я в ахуе", "I'm fucking shocked", "мб", "maybe", "кст", "btw", "пон", "got it", "понял", "got it", "лан", "ok", "ладно", "ok", "сорян", "my bad", "прив", "hi", "всм", "wdym", "нзч", "np", "споки",
        "gn", "рил", "fr", "крч", "anyway", "ок", "ok", "окей", "ok");

    private static final HashMap<String, String> russian = map(
        "wtf", "какого хуя", "what the fuck", "какого хуя", "fuck off", "иди нахуй", "holy shit", "охренеть", "holy fuck", "пиздец", "fuck", "блядь", "i don't give a fuck", "мне похуй", "idgaf", "мне похуй",
        "fuck it", "похуй", "fucking awesome", "охуенно", "this is fucked up", "это пиздец", "lmao", "ору", "idk", "не знаю", "brb", "щас вернусь", "ngl", "если честно", "fr fr", "реально", "no cap",
        "без шуток", "cringe", "кринж", "bro", "бро", "fuck if i know", "хуй знает", "fucking great", "заебись", "fml", "да пошло всё нахуй", "mdr", "ору", "ptdr", "умираю со смеху", "jpp", "я больше не могу",
        "lwk", "если честно", "lowkey", "если честно", "mb", "моя вина, сорян", "my bad", "моя вина, сорян", "fym", "в смысле, блядь?", "wym", "в смысле?", "wdym", "в смысле?", "wya", "ты где?", "wyd",
        "что делаешь?", "hbu", "а ты?", "wbu", "а ты?", "hru", "как ты?", "sup", "как дела?", "wsp", "как дела?", "wassup", "как дела?", "ty", "спасибо", "thx", "спасибо", "tysm", "спасибо большое", "np",
        "не за что", "ikr", "вот именно", "ik", "знаю", "nvm", "забей", "omw", "уже иду", "otw", "уже в пути", "gtg", "мне пора", "g2g", "мне пора", "ttyl", "до связи", "smh", "ну капец", "ofc", "конечно",
        "bet", "договорились", "fr", "реально", "ong", "клянусь", "istg", "клянусь", "ily", "люблю тебя", "gn", "спокойной ночи", "gm", "доброе утро", "tbh", "если честно", "imo", "по-моему", "idc",
        "мне всё равно", "lol", "ахах", "lmfao", "ору", "stfu", "заткнись нахуй", "tf", "какого хуя", "k", "ок", "kk", "ок", "pls", "пожалуйста", "plz", "пожалуйста", "deadass", "серьёзно", "icl",
        "не буду врать", "fs", "точно", "hmu", "напиши мне", "lmk", "дай знать", "rn", "прямо сейчас", "ion know", "не знаю", "idek", "я даже не знаю", "putain", "блядь", "merde", "дерьмо", "je m'en fous",
        "мне пофиг", "je m'en bats les couilles", "мне похуй", "va te faire foutre", "иди нахуй");

    private static final HashMap<String, String> french = map(
        "хз", "jsp", "хуй знает", "j’en sais rien, putain", "пж", "stp", "спс", "merci", "бля", "putain", "блять", "putain", "блядь", "putain", "какого хуя", "c’est quoi ce bordel", "мне похуй",
        "je m’en bats les couilles", "иди нахуй", "va te faire foutre", "иди на хуй", "va te faire foutre", "ты охуел", "t’es complètement taré ou quoi", "пиздец", "putain de merde", "это пиздец",
        "c’est la merde", "ору", "mdr", "заебись", "putain c’est génial", "заебало", "j’en ai plein le cul", "рофл", "mdr");

    private static final HashSet<String> bulgarianWords = set(
        "е", "си", "са", "съм", "сме", "сте", "ще", "какво", "защо", "това", "тази", "този", "тези", "аз", "ние", "вие", "той", "тя", "нещо", "сега", "къде", "кога", "вече", "още", "добре", "мисля", "искам",
        "трябва", "може", "няма", "има", "беше", "бях", "във", "със", "най", "кажи", "благодаря", "здравей", "моля", "дали", "обаче", "значи", "колко", "кой", "коя", "кое", "които", "който", "която", "знам",
        "виж", "хайде", "тук", "хубаво", "нали", "лошо", "утре", "днес");

    private static final HashMap<String, HashMap<String, String>> slang = new HashMap<>();
    static {
        slang.put("ru", map(
            "хз", "не знаю", "пж", "пожалуйста", "спс", "спасибо", "щас", "сейчас", "ща", "сейчас", "чё", "что", "че", "что", "пздц", "пиздец", "блд", "блядь", "мб", "может быть", "кст", "кстати", "оч", "очень",
            "пон", "понятно", "прив", "привет", "лан", "ладно", "крч", "короче", "кароч", "короче", "щя", "сейчас", "всм", "в смысле", "нзч", "не за что", "пжлст", "пожалуйста", "плз", "пожалуйста", "сорян",
            "извини", "споки", "спокойной ночи", "рил", "реально", "тя", "тебя", "мя", "меня", "имхо", "по-моему", "чтоль", "что ли", "ваще", "вообще", "норм", "нормально", "спок", "спокойной ночи", "збс",
            "заебись", "нзн", "не знаю", "чд", "что делаешь", "кд", "как дела", "мск", "Москва", "др", "день рождения", "сек", "секунду", "инфа", "информация", "комп", "компьютер", "тел", "телефон", "универ",
            "университет", "общага", "общежитие", "хлеще", "хуже", "го", "давай", "изи", "легко", "рофлю", "шучу", "кринж", "стыдно", "жиза", "это так жизненно", "чел", "человек", "краш", "тот, кто мне нравится",
            "агришься", "злишься", "сасный", "классный", "вайб", "атмосфера", "душнила", "зануда", "трабл", "проблема", "абьюз", "издевательство"));
        slang.put("uk", map(
            "шо", "що", "дяк", "дякую", "прів", "привіт", "нзщ", "нема за що", "мб", "може бути", "хз", "хто знає", "пжлст", "будь ласка", "спс", "дякую", "кст", "до речі", "щас", "зараз", "ща", "зараз", "шось",
            "щось", "ніч", "ніч", "тіпа", "типу", "го", "давай"));
        slang.put("en", map(
            "idk", "I don't know", "wtf", "what the fuck", "idgaf", "I don't give a fuck", "brb", "be right back", "ngl", "not gonna lie", "lwk", "lowkey", "mb", "my bad", "fym", "what the fuck do you mean",
            "wym", "what do you mean", "wdym", "what do you mean", "wya", "where are you", "wyd", "what are you doing", "hbu", "how about you", "wbu", "what about you", "hru", "how are you", "wsp", "what's up",
            "sup", "what's up", "tbh", "to be honest", "imo", "in my opinion", "imho", "in my opinion", "rn", "right now", "ofc", "of course", "idc", "I don't care", "ik", "I know", "ikr", "I know, right", "smh",
            "shaking my head", "nvm", "never mind", "omw", "on my way", "otw", "on the way", "gtg", "got to go", "ttyl", "talk to you later", "lmk", "let me know", "hmu", "hit me up", "istg", "I swear to God",
            "ong", "on God", "fr", "for real", "ily", "I love you", "ty", "thank you", "thx", "thanks", "tysm", "thank you so much", "np", "no problem", "pls", "please", "plz", "please", "bc", "because", "cuz",
            "because", "cus", "because", "u", "you", "ur", "your", "r", "are", "ya", "you", "yall", "you all", "ion", "I don't", "finna", "going to", "tryna", "trying to", "gonna", "going to", "wanna", "want to",
            "gotta", "have to", "prolly", "probably", "rly", "really", "abt", "about", "tho", "though", "thru", "through", "bout", "about", "ppl", "people", "sm", "so much", "tmrw", "tomorrow", "tmr", "tomorrow",
            "tn", "tonight", "stfu", "shut the fuck up", "tf", "the fuck", "af", "as fuck", "asf", "as fuck", "deadass", "seriously", "icl", "I can't lie", "fs", "for sure", "idek", "I don't even know", "gn",
            "good night", "gm", "good morning", "lmfao", "lmao", "srsly", "seriously", "def", "definitely", "dw", "don't worry", "wtv", "whatever", "fyi", "for your information", "btw", "by the way", "irl",
            "in real life", "dm", "message", "pmo", "pisses me off", "nun", "nothing", "wassup", "what's up", "whatchu", "what you", "gimme", "give me", "lemme", "let me", "dunno", "don't know", "kinda",
            "kind of", "sorta", "sort of", "ain't", "isn't", "aint", "isn't", "yk", "you know", "iykyk", "if you know, you know", "bffr", "be for real", "frfr", "for real for real", "nah", "no", "yea", "yeah",
            "ight", "alright", "aight", "alright", "bruh", "bro", "fam", "friend", "bestie", "best friend", "sus", "suspicious", "cap", "lie", "rizz", "charm", "mid", "mediocre", "goat",
            "the greatest of all time", "salty", "upset", "lit", "great", "bet", "okay", "slay", "do great", "periodt", "period", "ts", "this shit", "hella", "very", "yo", "hey", "y", "why", "k", "okay", "kk",
            "okay", "pic", "picture", "pics", "pictures", "convo", "conversation", "bday", "birthday", "fav", "favorite", "fave", "favorite", "luv", "love", "cya", "see you", "ttys", "talk to you soon", "gg",
            "good game", "omg", "oh my God", "jk", "just kidding"));
        slang.put("fr", map(
            "jpp", "j'en peux plus", "jsp", "je sais pas", "cv", "ça va", "tkt", "t'inquiète", "stp", "s'il te plaît", "svp", "s'il vous plaît", "slt", "salut", "cc", "coucou", "bcp", "beaucoup", "pk", "pourquoi",
            "pq", "pourquoi", "jtm", "je t'aime", "dsl", "désolé", "osef", "on s'en fout", "wsh", "wesh", "mtn", "maintenant", "tjr", "toujours", "tjrs", "toujours", "qlq", "quelque", "rdv", "rendez-vous", "vrmt",
            "vraiment", "bjr", "bonjour", "bsr", "bonsoir", "dac", "d'accord", "chui", "je suis", "chuis", "je suis", "ptn", "putain", "ptdr", "mort de rire", "mdr", "mort de rire", "pr", "pour", "ds", "dans",
            "jvais", "je vais", "jsuis", "je suis", "tqt", "t'inquiète", "jcp", "je sais pas", "auj", "aujourd'hui", "ajd", "aujourd'hui", "bg", "beau gosse", "msg", "message", "dmc", "demain", "ouf", "fou",
            "chelou", "bizarre", "relou", "lourd", "frr", "frère", "wesh", "salut", "kiffe", "aime", "grv", "grave", "trkl", "tranquille", "tranquillou", "tranquille", "oklm", "au calme", "askip",
            "à ce qu'il paraît"));
        slang.put("es", map(
            "q", "que", "xq", "porque", "pq", "porque", "porq", "porque", "tb", "también", "tmb", "también", "tqm", "te quiero mucho", "tkm", "te quiero mucho", "ntp", "no te preocupes", "npi", "ni puta idea",
            "alv", "a la verga", "ptm", "puta madre", "wey", "amigo", "we", "amigo", "bn", "bien", "dnd", "dónde", "xfa", "por favor", "pls", "por favor", "grax", "gracias", "salu2", "saludos", "nd", "nada",
            "msj", "mensaje", "vdd", "verdad", "x", "por", "k", "que", "ke", "que", "toy", "estoy", "pa", "para", "pana", "amigo", "tío", "amigo", "chido", "genial", "chévere", "genial", "guay", "genial", "neta",
            "en serio", "bro", "hermano", "hdp", "hijo de puta", "ctm", "concha tu madre", "jaja", "jaja", "sip", "sí", "nop", "no"));
        slang.put("pt", map(
            "vc", "você", "vcs", "vocês", "tb", "também", "tbm", "também", "pq", "porque", "blz", "beleza", "vlw", "valeu", "tmj", "tamo junto", "mds", "meu Deus", "n", "não", "q", "que", "td", "tudo", "obg",
            "obrigado", "sdd", "saudade", "msm", "mesmo", "hj", "hoje", "cmg", "comigo", "ctz", "certeza", "fds", "fim de semana", "dps", "depois", "agr", "agora", "tô", "estou", "to", "estou", "pfv", "por favor",
            "pf", "por favor", "bjs", "beijos", "kd", "cadê", "qnd", "quando", "qm", "quem", "mt", "muito", "mto", "muito", "tlgd", "tá ligado", "slk", "sabe", "mano", "irmão", "suave", "tranquilo", "top",
            "ótimo", "pprt", "papo reto"));
        slang.put("de", map(
            "lg", "liebe Grüße", "hdl", "hab dich lieb", "hdgdl", "hab dich ganz doll lieb", "vllt", "vielleicht", "kp", "keine Ahnung", "ka", "keine Ahnung", "mfg", "mit freundlichen Grüßen", "ggf",
            "gegebenenfalls", "bzw", "beziehungsweise", "gn8", "gute Nacht", "digga", "Kumpel", "alter", "Alter", "nix", "nichts", "jz", "jetzt", "iwie", "irgendwie", "iwann", "irgendwann", "dk", "danke", "thx",
            "danke", "bb", "bis bald", "wg", "wegen", "net", "nicht", "nich", "nicht", "hab", "habe", "grad", "gerade", "bissl", "bisschen", "krass", "unglaublich", "geil", "toll", "sry", "sorry", "omg",
            "oh mein Gott"));
        slang.put("it", map(
            "cmq", "comunque", "nn", "non", "xké", "perché", "xke", "perché", "xché", "perché", "xche", "perché", "tvb", "ti voglio bene", "tvtb", "ti voglio tanto bene", "grz", "grazie", "prg", "prego", "qnd",
            "quando", "sn", "sono", "nnt", "niente", "cm", "come", "dv", "dove", "qlc", "qualcosa", "xò", "però", "xo", "però", "c6", "ci sei", "tt", "tutto", "msg", "messaggio", "anke", "anche", "ke", "che", "k",
            "che", "x", "per"));
        slang.put("tr", map(
            "slm", "selam", "mrb", "merhaba", "nbr", "ne haber", "tmm", "tamam", "tşk", "teşekkürler", "tsk", "teşekkürler", "bşk", "başka", "nslsn", "nasılsın", "iyi", "iyi", "kib", "kendine iyi bak", "hş",
            "hoşça kal", "aq", "amına koyayım", "knk", "kanka", "kanka", "arkadaş", "bi", "bir", "napıyon", "ne yapıyorsun", "naber", "ne haber", "sjsj", "haha"));
    }

    private static final HashMap<String, HashSet<String>> commonWords = new HashMap<>();
    static {
        commonWords.put("en", set("i", "you", "the", "is", "are", "it", "to", "and", "my", "me", "what", "where", "this", "that", "didnt", "dont", "im", "see", "not", "do", "with", "for", "of", "in", "on", "was", "we", "they", "he",
            "she", "be", "have", "just", "know", "like", "your", "can", "will", "how", "why", "yes", "no", "ok", "lol", "lmao", "bro"));
        commonWords.put("fr", set("je", "tu", "le", "la", "les", "de", "et", "est", "pas", "que", "ça", "ca", "oui", "non", "moi", "toi", "il", "elle", "on", "nous", "vous", "un", "une", "des", "du", "en", "mais", "avec", "pour",
            "c'est", "suis", "t'es", "quoi", "trop", "bien", "fait", "veux", "mon", "ton"));
        commonWords.put("es", set("que", "el", "la", "los", "las", "de", "y", "no", "es", "yo", "tu", "por", "para", "con", "pero", "muy", "estoy", "estas", "qué", "como", "cómo", "donde", "hola", "sí", "bueno", "jaja", "mi", "te",
            "lo", "un", "una", "eres", "tengo", "quiero", "hace"));
        commonWords.put("pt", set("eu", "você", "voce", "não", "nao", "que", "de", "é", "tá", "ta", "sim", "muito", "com", "pra", "para", "também", "um", "uma", "meu", "minha", "isso", "aqui", "mas", "ele", "ela", "nós", "obrigado",
            "tudo", "kkk", "kkkk", "oi"));
        commonWords.put("de", set("ich", "du", "und", "nicht", "ist", "das", "der", "die", "ja", "nein", "mir", "dich", "mich", "wir", "was", "wie", "auch", "aber", "bin", "bist", "hast", "ein", "eine", "mit", "zu", "noch", "schon",
            "doch", "mal", "heute"));
        commonWords.put("it", set("io", "tu", "che", "non", "è", "di", "il", "la", "sono", "ma", "anche", "perché", "ciao", "si", "come", "cosa", "per", "con", "un", "una", "mi", "ti", "ho", "hai", "molto", "bene", "grazie", "questo"));
        commonWords.put("tr", set("ben", "sen", "ve", "bir", "bu", "ne", "değil", "var", "yok", "çok", "mi", "mı", "da", "de", "ama", "evet", "hayır", "nasıl", "neden", "gibi", "için", "şey", "abi", "ya"));
    }

    private static final HashSet<String> ambiguous = set(
        "mb", "r", "u", "ya", "sm", "tn", "fs", "dm", "def", "ion", "nun", "bout", "fr", "af", "q", "n", "x", "k", "y", "to", "we", "ka", "net", "hab", "top", "pa", "tt", "cm", "bi", "iyi", "alter", "cap",
        "goat", "lit", "mid", "ts", "yo", "pic", "sus");

    private static final HashSet<String> ukrainianWords = set(
        "що", "шо", "ти", "робиш", "дяк", "дякую", "мені", "тобі", "чому", "бо", "вже", "треба", "шось", "щось", "нема", "можна", "зараз", "трохи", "гарно", "привіт", "ласка", "він", "вона", "вони", "ні",
        "добре", "сьогодні");

    private static final String[] refusalMarkers = {
        "cannot translate", "can't translate", "can’t translate", "unable to translate", "not able to translate", "cannot fulfill", "can't fulfill", "can’t fulfill", "unable to fulfill", "cannot fulfil",
        "can't fulfil", "cannot comply", "can't comply", "cannot assist", "can't assist", "can’t assist", "cannot help with", "can't help with", "can’t help with", "cannot provide", "can't provide",
        "i cannot do that", "i can't do that", "gibberish", "random characters", "random string", "language i do not recognize", "language i don't recognize", "language i don’t recognize", "the input text",
        "the text you provided", "the provided text", "appears to be gib", "appears to be nonsense", "does not appear to be", "doesn't appear to be", "doesn’t appear to be", "as an ai", "i'm sorry, but",
        "i’m sorry, but", "i am sorry, but", "sorry, but i", "i'm sorry, i can", "i’m sorry, i can", "i am sorry, i can", "i apologize, but", "please provide", "could you please provide",
        "here is the translation", "here's the translation", "translation:", "не могу перевести", "не могу выполнить", "извините, но я", "к сожалению, я не могу", "предоставьте текст"
    };

    private static final String[] selfReferential = {
        "translat", "перев", "извин", "прост", "sorry", "текст", "text", "запрос", "request", "помо", "help", "выполн", "жаль", "вибач", "пробач", "désol", "pardon", "excus", "entschuld", "leid", "siento",
        "perd", "scus", "desculp", "przepr"
    };

    private static final Pattern informal = Pattern.compile("\\b(?:ч[её]|щас?|хз|пж|спс|норм|пздц|блд|жиза|кринж\\w*|рофл\\w*|имба|бля(?:ть|дь)?|ху[йеяюи]\\w*|нахуй|похуй|пизд\\w*|(?:за|вы|до|про|от|на|разъ|по)?[её]б\\w*|оху\\w*|fuck\\w*|shit\\w*|wtf|idk|idgaf|lmao|lmfao|ngl|brb|lol|bro|no cap|cringe|putain|merde|bordel|jpp|mdr|ptdr|wesh|tkt|jsp|ptn|osef|alv|ptm|wey|npi|vlw|mds|tmj|digga|krass|cmq|knk|aq|lwk|lowkey|fym|wym|wdym|wya|wyd|istg|ong|deadass|stfu|tf|finna|tryna|icl|pmo|smh|fr fr)\\b", FLAGS);

    private static final Pattern word = Pattern.compile("(?<![\\w@#/])[\\p{L}\\p{N}']*\\p{L}[\\p{L}\\p{N}']*(?![\\w/])");

    private static boolean containsCyrillic(String text) {
        for (int i = 0; i < text.length(); i++) {
            if (text.charAt(i) >= 0x0400 && text.charAt(i) <= 0x04FF) {
                return true;
            }
        }
        return false;
    }

    private static boolean hasAny(String text, String letters) {
        for (int i = 0; i < text.length(); i++) {
            if (letters.indexOf(text.charAt(i)) >= 0) {
                return true;
            }
        }
        return false;
    }

    /** The words of a text; digits and apostrophes are part of them when asked. */
    private static ArrayList<String> words(String text, boolean digits, boolean apostrophes) {
        ArrayList<String> result = new ArrayList<>();
        int start = -1;
        for (int i = 0; i <= text.length(); i++) {
            char c = i < text.length() ? text.charAt(i) : ' ';
            boolean part = Character.isLetter(c) || digits && Character.isDigit(c) || apostrophes && c == '\'';
            if (part && start < 0) {
                start = i;
            } else if (!part && start >= 0) {
                result.add(text.substring(start, i));
                start = -1;
            }
        }
        return result;
    }

    private static boolean isOff() {
        return AstraRemoteConfig.isOff("slangTranslation");
    }

    /** The Cyrillic shorthand is Russian: other Cyrillic languages use some of its words with another meaning. */
    static boolean isRussian(String text) {
        if (isOff()) {
            return false;
        }
        String lowered = text.toLowerCase(Locale.ROOT);
        if (!containsCyrillic(lowered) || hasAny(lowered, "іїєґўјљњћђџѓќѕәғқңөұүһ")) {
            return false;
        }
        for (int i = 0; i + 1 < lowered.length(); i++) {
            // Russian «ъ» only comes before е, ё, ю, я; Bulgarian has it inside words.
            char next = lowered.charAt(i + 1);
            if (lowered.charAt(i) == 'ъ' && Character.isLetter(next) && "еёюя".indexOf(next) < 0) {
                return false;
            }
        }
        for (String each : words(lowered, false, false)) {
            if (bulgarianWords.contains(each)) {
                return false;
            }
        }
        return true;
    }

    private static boolean decoration(int c) {
        return Character.isWhitespace(c) || "!?.,…".indexOf(c) >= 0 || c >= 0x1F000 || c >= 0x2600 && c <= 0x27BF || c == 0x200D || c == 0xFE0F;
    }

    /** A whole phrase with its own translation, the punctuation and emoji round it kept; null when it has none. */
    static String shortReply(String text, String language) {
        if (text.length() > 80) {
            return null;
        }
        int start = 0, end = text.length();
        while (start < end && decoration(text.codePointAt(start))) {
            start += Character.charCount(text.codePointAt(start));
        }
        while (end > start && decoration(text.codePointBefore(end))) {
            end -= Character.charCount(text.codePointBefore(end));
        }
        if (start >= end) {
            return null;
        }
        String phrase = text.substring(start, end);
        String key = phrase.toLowerCase(Locale.ROOT).trim().replaceAll("\\s+", " ").replace('’', '\'');
        HashMap<String, String> phrases = "en".equals(language) ? english : "ru".equals(language) ? russian : "fr".equals(language) ? french : null;
        String translation = phrases == null ? null : phrases.get(key);
        if (translation == null || containsCyrillic(key) && !isRussian(text)) {
            return null;
        }
        if (phrase.equals(phrase.toUpperCase(Locale.ROOT))) {
            translation = translation.toUpperCase(Locale.ROOT);
        } else if (Character.isUpperCase(phrase.charAt(0))) {
            translation = capitalized(translation);
        }
        return text.substring(0, start) + translation + text.substring(end);
    }

    private static String capitalized(String text) {
        return text.isEmpty() ? text : text.substring(0, 1).toUpperCase(Locale.ROOT) + text.substring(1);
    }

    private static boolean ukrainian(String lowered) {
        if (hasAny(lowered, "іїєґ")) {
            return true;
        }
        for (String each : words(lowered, false, false)) {
            if (ukrainianWords.contains(each)) {
                return true;
            }
        }
        return false;
    }

    /** The language of a chat text, for its shorthand; null when it is unknown. */
    private static String slangLanguage(String text) {
        if (isOff()) {
            return null;
        }
        String lowered = text.toLowerCase(Locale.ROOT);
        if (containsCyrillic(lowered)) {
            return ukrainian(lowered) ? "uk" : isRussian(text) ? "ru" : null;
        }
        ArrayList<String> tokens = words(lowered, true, true);
        if (tokens.isEmpty()) {
            return null;
        }
        String best = "en";
        double bestScore = 0;
        for (String language : LATIN) {
            HashSet<String> common = commonWords.get(language);
            HashMap<String, String> shorthand = slang.get(language);
            double score = 0;
            for (String token : tokens) {
                if (common != null && common.contains(token)) {
                    score += 1;
                }
                if (shorthand != null && shorthand.containsKey(token)) {
                    int owners = 0;
                    for (String other : LATIN) {
                        HashMap<String, String> theirs = slang.get(other);
                        if (theirs != null && theirs.containsKey(token)) {
                            owners++;
                        }
                    }
                    score += owners == 1 ? 1.5 : 0.5;
                }
            }
            if ("tr".equals(language) && hasAny(lowered, "ğışçöü") && !hasAny(lowered, "äß") || "de".equals(language) && hasAny(lowered, "äß")
                || "es".equals(language) && hasAny(lowered, "ñ¿¡") || "pt".equals(language) && hasAny(lowered, "ãõ")) {
                score += 1;
            } else if ("fr".equals(language) && hasAny(lowered, "œèêàù")) {
                score += 0.5;
            }
            if (score > bestScore) {
                best = language;
                bestScore = score;
            }
        }
        return best;
    }

    /** The text with its shorthand spelled out ("мб" is "может быть"): the translation leaves shorthand as it is. */
    static String expanded(String text, String language) {
        if (text.contains("://") || text.contains("@") || text.contains("www.")) {
            return text;
        }
        String source = slangLanguage(text);
        HashMap<String, String> shorthand = source == null ? null : slang.get(source);
        if (shorthand == null || source.equals(language.substring(0, Math.min(2, language.length())))) {
            return text;
        }
        StringBuilder result = new StringBuilder();
        int from = 0;
        Matcher matcher = word.matcher(text);
        while (matcher.find()) {
            String found = matcher.group();
            String key = found.toLowerCase(Locale.ROOT);
            String spelled = shorthand.get(key);
            if (spelled == null || spelled.toLowerCase(Locale.ROOT).equals(key)) {
                continue;
            }
            boolean upper = Character.isUpperCase(found.charAt(0));
            if (ambiguous.contains(key)) {
                // "5 mb" and a name inside a sentence stay as written.
                String before = text.substring(0, matcher.start()).trim();
                if (!before.isEmpty() && (Character.isDigit(before.charAt(before.length() - 1)) || upper && found.length() > 1)) {
                    continue;
                }
            }
            if (upper && (found.length() == 1 || !found.equals(found.toUpperCase(Locale.ROOT)))) {
                spelled = capitalized(spelled);
            }
            result.append(text, from, matcher.start()).append(spelled);
            from = matcher.end();
        }
        return result.append(text, from, text.length()).toString();
    }

    /** Whether the text is chat talk, which is translated in the casual tone. */
    static boolean isInformal(String text) {
        Matcher matcher = informal.matcher(text);
        while (matcher.find()) {
            if (!containsCyrillic(matcher.group()) || isRussian(text)) {
                return true;
            }
        }
        return false;
    }

    private static int lines(String text) {
        int count = 0;
        for (String line : text.split("\n")) {
            if (!line.trim().isEmpty()) {
                count++;
            }
        }
        return count;
    }

    /** Whether the answer is something else than a translation: a refusal, a remark, or a list of synonyms. */
    static boolean isWrongTranslation(String original, String translated) {
        String answer = translated.toLowerCase(Locale.ROOT), source = original.toLowerCase(Locale.ROOT);
        for (String marker : refusalMarkers) {
            if (answer.contains(marker)) {
                boolean own = source.contains(marker);
                for (String word : selfReferential) {
                    own |= source.contains(word);
                }
                if (!own) {
                    return true;
                }
                break;
            }
        }
        int sourceWords = Math.max(1, words(original, true, false).size());
        int answerWords = words(translated, true, false).size();
        if (lines(original) <= 1 && lines(translated) >= 3 || answerWords > Math.max(sourceWords * 4, sourceWords + 10)) {
            return true;
        }
        if (sourceWords <= 4) {
            int sentences = 0;
            boolean tiny = true;
            for (String sentence : translated.split("[.;,\n]")) {
                if (!sentence.trim().isEmpty()) {
                    sentences++;
                    tiny &= words(sentence, true, false).size() <= 2;
                }
            }
            return sentences >= 4 && sentences > sourceWords + 1 && tiny;
        }
        return false;
    }

    /** A fragment as a sentence, so that it is not read as a dictionary entry; null when it already ends as one. */
    static String asSentence(String text) {
        String trimmed = text.trim();
        if (trimmed.isEmpty() || ".!?…)»\"".indexOf(trimmed.charAt(trimmed.length() - 1)) >= 0 || decoration(trimmed.codePointBefore(trimmed.length()))) {
            return null;
        }
        return trimmed + ".";
    }

    static String removingAddedStop(String translated) {
        String trimmed = translated.trim();
        return trimmed.endsWith(".") && !trimmed.endsWith("..") ? trimmed.substring(0, trimmed.length() - 1) : trimmed;
    }
}
