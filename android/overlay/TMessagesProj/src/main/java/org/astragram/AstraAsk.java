package org.astragram;

import java.util.ArrayList;
import java.util.Arrays;
import java.util.HashSet;
import java.util.LinkedHashSet;
import java.util.List;
import java.util.regex.Matcher;
import java.util.regex.Pattern;

/**
 * A question about one's own chats ("когда у Вани день рождения?", "where is that address?") as what to look for and
 * what an answer looks like. No AI and no network: words, their endings and the shape of a date, an address, a number.
 */
class AstraAsk {
    enum Kind { DATE, TIME, PLACE, PHONE, LINK, AMOUNT, CODE }

    /** One thing the message has to be about, by any of its forms. */
    private static class Topic {
        /** Beginnings of words, whole short words, and phrases. */
        final List<String> stems, exact, phrases;
        /** What to ask Telegram's search for. */
        final List<String> queries;
        /** The word only names the kind of the answer ("адрес"): it helps, but a message may do without it. */
        final boolean cue;

        Topic(List<String> stems, List<String> exact, List<String> phrases, List<String> queries, boolean cue) {
            this.stems = stems;
            this.exact = exact;
            this.phrases = phrases;
            this.queries = queries;
            this.cue = cue;
        }

        static Topic word(String word, boolean cue) {
            return new Topic(list(stem(word)), list(), list(), list(word), cue);
        }

        boolean isIn(List<String> words, String joined) {
            for (String each : phrases) {
                if (joined.contains(" " + each)) {
                    return true;
                }
            }
            for (String word : words) {
                if (exact.contains(word)) {
                    return true;
                }
                for (String stem : stems) {
                    if (isSame(stem, word)) {
                        return true;
                    }
                }
            }
            return false;
        }
    }

    private static class KindWords {
        final Kind kind;
        final List<String> stems, exact;
        final boolean question;

        KindWords(Kind kind, List<String> stems, List<String> exact, boolean question) {
            this.kind = kind;
            this.stems = stems;
            this.exact = exact;
            this.question = question;
        }

        boolean has(String word) {
            return exact.contains(word) || startsWithAny(word, stems);
        }
    }

    static class Answer {
        double score;
        /** The date, the address or the number itself, as it stands in the message. */
        String span;
    }

    final String text;
    Kind kind;
    private ArrayList<Topic> topics = new ArrayList<>();
    /** Everything that may be a name: compared with the chats' titles. */
    private ArrayList<String> names = new ArrayList<>();
    private boolean birthday;

    AstraAsk(String text) {
        this.text = text;
        ArrayList<String> words = words(text);
        String joined = " " + String.join(" ", words) + " ";
        if (joined.contains(" во сколько ") || joined.contains(" what time ") || joined.contains(" время ")) {
            kind = Kind.TIME;
        } else {
            for (String word : words) {
                for (KindWords each : KINDS) {
                    if (each.has(word)) {
                        // "где адрес": the noun says more than the question word.
                        if (kind == null || !each.question) {
                            kind = each.kind;
                        }
                        break;
                    }
                }
            }
        }
        HashSet<String> used = new HashSet<>();
        for (Topic known : KNOWN) {
            boolean named = false;
            for (String phrase : known.phrases) {
                named |= joined.contains(" " + phrase);
            }
            for (String word : words) {
                named |= known.exact.contains(word) || startsWithAny(word, known.stems);
            }
            if (!named) {
                continue;
            }
            topics.add(known);
            for (String word : words) {
                boolean of = known.exact.contains(word) || startsWithAny(word, known.stems);
                for (String phrase : known.phrases) {
                    of |= startsWithAny(word, Arrays.asList(phrase.split(" ")));
                }
                if (of) {
                    used.add(word);
                }
            }
        }
        birthday = !topics.isEmpty() && topics.get(0) == BIRTHDAY;
        if (birthday) {
            kind = Kind.DATE;
        }
        for (String word : words) {
            if (used.contains(word) || STOP.contains(word)) {
                continue;
            }
            String stem = stem(word);
            boolean known = false;
            for (Topic each : topics) {
                known |= each.stems.size() == 1 && each.stems.get(0).equals(stem);
            }
            if (known) {
                continue;
            }
            boolean cue = false;
            for (KindWords each : KINDS) {
                cue |= !each.question && each.has(word);
            }
            if (!cue) {
                names.add(word);
            }
            topics.add(Topic.word(word, cue));
        }
    }

    private AstraAsk(AstraAsk from) {
        text = from.text;
        kind = from.kind;
        birthday = from.birthday;
    }

    /** Whether a chat's title is named in the question ("у Вани" for "Ваня Петров"). */
    boolean isNamed(String title) {
        return !nameWords(title).isEmpty();
    }

    private HashSet<String> nameWords(String title) {
        ArrayList<String> words = words(title);
        HashSet<String> result = new HashSet<>();
        for (String name : names) {
            for (String word : words) {
                if (isSameName(name, word)) {
                    result.add(name);
                }
            }
        }
        return result;
    }

    /** The question once it is asked in the chat of {@code title}: the name says where to look, not what for. */
    AstraAsk inside(String title) {
        HashSet<String> named = nameWords(title);
        if (named.isEmpty()) {
            return this;
        }
        HashSet<String> stems = new HashSet<>();
        for (String each : named) {
            stems.add(stem(each));
        }
        AstraAsk result = new AstraAsk(this);
        for (Topic each : topics) {
            if (each.stems.size() != 1 || !each.exact.isEmpty() || !each.phrases.isEmpty() || each.cue || !stems.contains(each.stems.get(0))) {
                result.topics.add(each);
            }
        }
        for (String each : names) {
            if (!named.contains(each)) {
                result.names.add(each);
            }
        }
        return result;
    }

    boolean isEmpty() {
        return topics.isEmpty() && kind == null;
    }

    /** What Telegram's own search is asked, the most telling first. */
    ArrayList<String> queries() {
        LinkedHashSet<String> result = new LinkedHashSet<>();
        ArrayList<Topic> ordered = new ArrayList<>();
        ArrayList<String> main = new ArrayList<>();
        for (Topic each : topics) {
            if (!each.cue) {
                ordered.add(each);
                main.add(each.queries.get(0));
            }
        }
        if (main.size() > 1) {
            result.add(String.join(" ", main));
        }
        for (Topic each : topics) {
            if (each.cue) {
                ordered.add(each);
            }
        }
        // Every topic's first word before anybody's second.
        for (int i = 0; i < 4; i++) {
            for (Topic each : ordered) {
                if (i < each.queries.size()) {
                    result.add(each.queries.get(i));
                }
            }
        }
        if (main.isEmpty() && kind != null) {
            switch (kind) {
                case PLACE: result.addAll(list("адрес", "улица", "ул", "address")); break;
                case PHONE: result.addAll(list("номер", "телефон", "+7")); break;
                case LINK: result.add("https"); break;
                case CODE: result.addAll(list("пароль", "код", "password")); break;
            }
        }
        ArrayList<String> all = new ArrayList<>(result);
        return new ArrayList<>(all.subList(0, Math.min(6, all.size())));
    }

    /** How well a message answers; null: it does not. */
    Answer answer(String text) {
        if (text == null || text.isEmpty()) {
            return null;
        }
        ArrayList<String> words = words(text);
        String joined = " " + String.join(" ", words) + " ";
        int main = 0, found = 0;
        boolean cue = false;
        for (Topic each : topics) {
            boolean in = each.isIn(words, joined);
            if (each.cue) {
                cue |= in;
            } else {
                main++;
                found += in ? 1 : 0;
            }
        }
        // The same question, asked or pasted before; or nothing of what is asked about.
        if (words.equals(words(this.text)) || main > 0 && found == 0) {
            return null;
        }
        String span = kind == null ? null : span(kind, text);
        // "вайфай kot12345": what the password is for is named, the word "password" is not.
        if (span == null && kind == Kind.CODE && main > 0) {
            span = loneCode(text);
        }
        double score;
        if (main == 0) {
            // "где тот адрес?": anything that looks like one.
            if (kind != null) {
                if (span == null && !cue) {
                    return null;
                }
                score = span != null ? 0.7 : 0.2;
            } else {
                if (!cue) {
                    return null;
                }
                score = 0.5;
            }
        } else {
            score = (double) found / main;
            // With several words asked about, one of them alone is mostly chance.
            if (main > 1 && found == 1) {
                score *= 0.6;
            }
            if (span != null) {
                score += 0.6;
            }
        }
        if (cue) {
            score += 0.2;
        }
        if (text.trim().endsWith("?")) {
            score *= 0.6;
        }
        // A long text has everything in it.
        if (words.size() > 120) {
            score *= 0.7;
        }
        Answer answer = new Answer();
        answer.score = score;
        answer.span = span;
        return answer;
    }

    /** Whether the message wishes a happy birthday, so that it was sent on the day. */
    boolean isWish(String text) {
        if (!birthday) {
            return false;
        }
        String joined = " " + String.join(" ", words(text));
        if (joined.contains(" с прошедшим") || joined.contains(" с наступающим")) {
            return false;
        }
        for (String each : new String[]{" с днем рождения", " с др", " с днюхой", " happy birthday", " happy bday"}) {
            if (joined.startsWith(each) || joined.contains(each + " ") || joined.endsWith(each)) {
                return true;
            }
        }
        return false;
    }

    // Words, their endings, and the shapes of an answer.

    private static List<String> list(String... values) {
        return Arrays.asList(values);
    }

    private static boolean startsWithAny(String word, List<String> stems) {
        for (String each : stems) {
            if (word.startsWith(each)) {
                return true;
            }
        }
        return false;
    }

    static ArrayList<String> words(String text) {
        ArrayList<String> result = new ArrayList<>();
        String source = text.toLowerCase().replace('ё', 'е');
        int start = -1;
        for (int i = 0; i <= source.length(); ) {
            int point = i < source.length() ? source.codePointAt(i) : ' ';
            boolean in = Character.isLetterOrDigit(point);
            if (in && start < 0) {
                start = i;
            } else if (!in && start >= 0) {
                result.add(source.substring(start, i));
                start = -1;
            }
            i += Character.charCount(point);
        }
        return result;
    }

    /** The word without its ending; at least three letters stay. */
    static String stem(String word) {
        for (String ending : ENDINGS) {
            if (word.endsWith(ending) && word.length() - ending.length() >= 3) {
                return word.substring(0, word.length() - ending.length());
            }
        }
        return word;
    }

    private static boolean isSame(String stem, String word) {
        return word.equals(stem) || stem(word).equals(stem) || stem.length() >= 4 && word.startsWith(stem) && word.length() - stem.length() <= 4;
    }

    /** "вани" and "ваня", "олегу" and "олег", but not "вани" and "ванесса". */
    static boolean isSameName(String a, String b) {
        if (a.equals(b)) {
            return true;
        }
        if (a.length() < 3 || b.length() < 3) {
            return false;
        }
        HashSet<String> shared = nameStems(a);
        shared.retainAll(nameStems(b));
        int length = 0;
        for (String each : shared) {
            length = Math.max(length, each.length());
        }
        // Two letters are enough only between short names ("оля", "оле").
        return length >= 3 || length == 2 && Math.max(a.length(), b.length()) <= 4;
    }

    /** "андрея" may be of "андрей" or "андре": every way to take an ending off. */
    private static HashSet<String> nameStems(String word) {
        HashSet<String> result = new HashSet<>();
        result.add(word);
        for (String ending : new String[]{"ем", "ей", "ой", "ом", "а", "я", "ы", "и", "е", "у", "ю", "ь", "й"}) {
            if (word.endsWith(ending) && word.length() - ending.length() >= 2) {
                result.add(word.substring(0, word.length() - ending.length()));
            }
        }
        return result;
    }

    /** The first word made of both letters and digits, a link aside. */
    private static String loneCode(String text) {
        for (String each : text.substring(0, Math.min(2000, text.length())).split("\\s+")) {
            String word = each.replaceAll("^[,;:.()\"«»]+|[,;:.()\"«»]+$", "");
            boolean digit = false, letter = false;
            for (int i = 0; i < word.length(); i++) {
                digit |= Character.isDigit(word.charAt(i));
                letter |= Character.isLetter(word.charAt(i));
            }
            if (word.length() >= 6 && !word.contains("/") && digit && letter) {
                return word;
            }
        }
        return null;
    }

    /** The first piece of {@code text} with the shape of {@code kind}. */
    static String span(Kind kind, String text) {
        // The start of a message is enough, and a long one would cost much.
        String source = text.substring(0, Math.min(2000, text.length()));
        Pattern[] patterns = kind == Kind.DATE ? DATES : kind == Kind.TIME ? TIMES : kind == Kind.PLACE ? PLACES : kind == Kind.PHONE ? PHONES : kind == Kind.LINK ? LINKS : kind == Kind.AMOUNT ? AMOUNTS : CODES;
        for (Pattern pattern : patterns) {
            Matcher matcher = pattern.matcher(source);
            if (matcher.find()) {
                String found = (matcher.groupCount() > 0 && matcher.group(1) != null ? matcher.group(1) : matcher.group()).replaceAll("^[\\s,;]+|[\\s,;]+$", "");
                if (!found.isEmpty()) {
                    return found;
                }
            }
        }
        return null;
    }

    private static final int FLAGS = Pattern.CASE_INSENSITIVE | Pattern.UNICODE_CASE;

    private static Pattern[] patterns(String... sources) {
        Pattern[] result = new Pattern[sources.length];
        for (int i = 0; i < sources.length; i++) {
            result[i] = Pattern.compile(sources[i], FLAGS);
        }
        return result;
    }

    private static final HashSet<String> STOP = new HashSet<>(Arrays.asList(
        "когда", "где", "куда", "откуда", "кто", "кого", "кому", "что", "чего", "чем", "какой", "какая", "какое", "какие", "каком", "какую", "какого", "сколько", "почему", "зачем", "как", "ли", "чей", "чья",
        "я", "ты", "он", "она", "оно", "мы", "вы", "они", "мне", "меня", "мной", "тебе", "тебя", "ему", "его", "ей", "ее", "им", "их", "нам", "нас", "вам", "вас", "мой", "моя", "мое", "мои", "твой", "твоя", "твои", "наш", "наша", "свой",
        "у", "в", "во", "на", "с", "со", "к", "ко", "о", "об", "обо", "от", "до", "за", "из", "по", "под", "над", "при", "про", "для", "без", "и", "а", "но", "или", "же", "бы", "не", "ни", "то",
        "тот", "та", "те", "того", "той", "тому", "ту", "этот", "эта", "это", "эти", "этого", "этой", "эту", "там", "тут", "здесь", "был", "была", "было", "были", "есть", "будет", "быть",
        "сказал", "сказала", "говорил", "говорила", "говорили", "писал", "писала", "писали", "написал", "написала", "скинул", "скинула", "скидывал", "скидывала", "кинул", "кинула", "прислал", "прислала", "присылал", "присылала", "отправил", "отправила", "отправлял",
        "найди", "найти", "покажи", "напомни", "помнишь", "подскажи", "пожалуйста", "последний", "раз", "мы", "время",
        "when", "where", "who", "whom", "what", "which", "why", "how", "is", "are", "was", "were", "do", "does", "did", "the", "a", "an", "my", "your", "his", "her", "their", "our", "me", "you", "he", "she", "they", "we", "i", "it", "to", "of", "in", "on", "at", "for", "from", "with", "and", "or", "that", "this", "s", "much", "many", "time", "find", "show", "send", "sent", "said", "say", "tell", "told", "please", "last"));
    private static final String[] ENDINGS = {
        "иями", "ями", "ами", "ией", "иям", "ием", "иях", "ого", "его", "ому", "ему", "ыми", "ими", "ала", "ила", "али", "или", "ать", "ить", "еть",
        "ая", "яя", "ое", "ее", "ые", "ие", "ый", "ий", "ой", "ей", "ую", "юю", "ам", "ям", "ах", "ях", "ов", "ев", "ом", "ем", "ал", "ил", "ия", "ию", "ии",
        "а", "я", "о", "е", "ы", "и", "у", "ю", "ь", "й",
        "ing", "ed", "es", "s"
    };
    private static final String MONTH = "(?:январ|феврал|март|апрел|ма[йя]|июн|июл|август|сентябр|октябр|ноябр|декабр|january|february|march|april|may|june|july|august|september|october|november|december)\\w*";
    private static final Pattern[] DATES = patterns(
        "(?<![\\d.])\\d{1,2}(?:-?го)?\\s+" + MONTH + "(?:\\s+\\d{4})?",
        "\\b(?:january|february|march|april|may|june|july|august|september|october|november|december)\\s+\\d{1,2}\\b",
        "(?<![\\d.,/])(?:0?[1-9]|[12]\\d|3[01])[./](?:0?[1-9]|1[0-2])(?:[./](?:19|20)?\\d{2})?(?![\\d%/])",
        "\\b(?:завтра|послезавтра|tomorrow|(?:в|во)\\s+(?:понедельник|вторник|среду|четверг|пятницу|субботу|воскресенье)|on\\s+(?:monday|tuesday|wednesday|thursday|friday|saturday|sunday))\\b");
    private static final Pattern[] TIMES = patterns(
        "(?<![\\d:.])(?:[01]?\\d|2[0-3]):[0-5]\\d(?![\\d:])",
        "\\b(?:в|к|at)\\s+\\d{1,2}(?:\\s*(?:час\\w*|утра|дня|вечера|ночи|am|pm))?\\b(?![.:/]\\d)");
    private static final Pattern[] PLACES = patterns(
        "\\b(?:ул\\.?|улиц\\w*|просп\\w*\\.?|пр-т|пер\\.|переул\\w*|шоссе|наб\\.|набережн\\w*|бульвар\\w*|бул\\.|площад\\w*|мкр\\.?|микрорайон\\w*)\\s*[\\w\\-]+[^\\n!?]{0,60}?\\d+\\w?(?:[,\\s]+(?:кв|квартира|подъезд|этаж|корп|к|стр)\\.?\\s*\\d+)*",
        "\\b\\d{1,5}(?:\\s?(?:bis|ter))?,?\\s+(?:rue|avenue|av\\.?|boulevard|bd|place|quai|chemin|impasse)\\s+[^\\n!?,]{2,50}",
        "\\b\\d{1,5}\\s+(?:[\\w']+\\s+){1,4}(?:street|st|avenue|ave|road|rd|lane|ln|drive|dr|boulevard|blvd|square)\\b\\.?",
        "https?://(?:maps\\.google|goo\\.gl/maps|maps\\.app\\.goo\\.gl|yandex\\.\\w+/maps|maps\\.apple|2gis)\\S*");
    private static final Pattern[] PHONES = patterns(
        "(?<![\\d+])\\+?\\d(?:[\\s()\\-]{0,2}\\d){8,13}(?!\\d)");
    private static final Pattern[] LINKS = patterns(
        "https?://[^\\s<>]+",
        "(?<![@\\w])(?:[a-z0-9-]+\\.)+(?:com|ru|org|net|io|me|app|fr|de|uk|ua|kz|by|рф|dev|tv|shop|online|site)\\b(?:/[^\\s<>]*)?");
    private static final Pattern[] AMOUNTS = patterns(
        "(?<![\\d.,])\\d[\\d\\s.,]*\\s?(?:к|k|тыс\\.?|тысяч\\w*|млн)?\\s?(?:€|\\$|£|₽|₴|₸|евро|euros?|eur\\b|долл\\w*|usd\\b|бакс\\w*|руб\\w*|р\\.|р\\b|грн\\b|тенге)",
        "(?:€|\\$|£)\\s?\\d[\\d.,]*",
        "(?<![\\d.,])\\d[\\d.,]*\\s?(?:к|k|тыс\\.?|тысяч\\w*)\\b");
    private static final Pattern[] CODES = patterns(
        "\\b(?:парол\\w*|код\\w*|пин\\w*|password|pass|code|pin)\\b(?:\\s+(?:от|для|на|for|is|to|к)(?:\\s+[^\\s:\\d]+(?=[\\s:])){0,3}?)?\\s*[:\\-–—=]?\\s*(\\S*\\d\\S*|(?<=[:\\-–—=]\\s?)\\S{4,})");

    private static final KindWords[] KINDS = {
        new KindWords(Kind.DATE, list(), list("когда", "when"), true),
        new KindWords(Kind.PLACE, list(), list("где", "куда", "where"), true),
        new KindWords(Kind.AMOUNT, list(), list("сколько", "почем"), true),
        new KindWords(Kind.DATE, list(), list("дата", "дату", "date"), false),
        new KindWords(Kind.PLACE, list("адрес", "address"), list(), false),
        new KindWords(Kind.PHONE, list("телефон", "phone"), list("номер", "номера"), false),
        new KindWords(Kind.LINK, list("ссылк"), list("сайт", "link", "url", "website"), false),
        new KindWords(Kind.AMOUNT, list("стоит", "стоил", "цена", "цену", "стоимост"), list("price", "cost"), false),
        new KindWords(Kind.CODE, list("парол", "password"), list("код", "пин", "pin", "code"), false)
    };
    private static final Topic BIRTHDAY = new Topic(list("днюх", "birthday"), list("др", "bday"), list("день рожд", "дня рожд", "днем рожд", "дню рожд"), list("день рождения", "рождения", "днюха", "birthday"), false);
    private static final Topic[] KNOWN = {
        BIRTHDAY,
        new Topic(list("вайфа", "wifi"), list("wi"), list("wi fi", "вай фа"), list("wifi", "вайфай", "wi-fi"), false),
        new Topic(list("домофон", "подъезд"), list(), list(), list("домофон", "подъезд"), false)
    };
}
