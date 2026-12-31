package org.astragram;

import org.telegram.messenger.AndroidUtilities;
import org.telegram.messenger.ApplicationLoader;
import org.telegram.messenger.FileLog;

import java.io.ByteArrayOutputStream;
import java.io.InputStream;
import java.util.ArrayList;
import java.util.HashMap;
import java.util.HashSet;
import java.util.Locale;

/**
 * A language of AstraGram's keyboard: its rows of letters, what Shift and a held key give, and its most common words.
 * The same layouts and words as on the iPhone.
 */
class AstraKeyboardData {
    final String id, name, shortName, space;
    final String[] rows;

    private AstraKeyboardData(String id, String name, String shortName, String space, String... rows) {
        this.id = id;
        this.name = name;
        this.shortName = shortName;
        this.space = space;
        this.rows = rows;
    }

    static final AstraKeyboardData[] ALL = {
        new AstraKeyboardData("ru", "Русский", "RU", "пробел", "йцукенгшщзх", "фывапролджэ", "ячсмитьбю"),
        new AstraKeyboardData("en", "English", "EN", "space", "qwertyuiop", "asdfghjkl", "zxcvbnm"),
        new AstraKeyboardData("uk", "Українська", "UK", "пробіл", "йцукенгшщзхї", "фівапролджє", "ячсмитьбю"),
        new AstraKeyboardData("be", "Беларуская", "BE", "прабел", "йцукенгшўзх", "фывапролджэ", "ячсмітьбю"),
        new AstraKeyboardData("kk", "Қазақша", "KK", "бос орын", "әіңғүұқөһ", "йцукенгшщзх", "фывапролджэ", "ячсмитьбю"),
        new AstraKeyboardData("hy", "Հայերեն", "HY", "բացատ", "էթփձջւևրչճժ", "քոեռտըիօպխծ", "ասդֆգհյկլշ", "զղցվբնմ"),
        new AstraKeyboardData("ka", "ქართული", "KA", "გამოტოვება", "ქწერტყუიოპ", "ასდფგჰჯკლ", "ზხცვბნმ"),
        new AstraKeyboardData("de", "Deutsch", "DE", "Leerzeichen", "qwertzuiopü", "asdfghjklöä", "yxcvbnmß"),
        new AstraKeyboardData("fr", "Français", "FR", "espace", "azertyuiop", "qsdfghjklm", "wxcvbnéèà"),
        new AstraKeyboardData("es", "Español", "ES", "espacio", "qwertyuiop", "asdfghjklñ", "zxcvbnmá"),
        new AstraKeyboardData("it", "Italiano", "IT", "spazio", "qwertyuiop", "asdfghjklè", "zxcvbnmàò"),
        new AstraKeyboardData("pt", "Português", "PT", "espaço", "qwertyuiop", "asdfghjklç", "zxcvbnmãé"),
        new AstraKeyboardData("pl", "Polski", "PL", "spacja", "qwertyuiop", "asdfghjklł", "zxcvbnmąęś"),
        new AstraKeyboardData("tr", "Türkçe", "TR", "boşluk", "qwertyuıopğü", "asdfghjklşi", "zxcvbnmöç"),
        new AstraKeyboardData("az", "Azərbaycan", "AZ", "boşluq", "qüertyuiopöğ", "asdfghjklıə", "zxcvbnmçş"),
        new AstraKeyboardData("uz", "Oʻzbek", "UZ", "boʻsh joy", "qwertyuiop", "asdfghjkl", "zxcvbnmʻ"),
        new AstraKeyboardData("el", "Ελληνικά", "EL", "διάστημα", "ςερτυθιοπ", "ασδφγηξκλ", "ζχψωβνμ"),
        new AstraKeyboardData("he", "עברית", "HE", "רווח", "קראטוןםפ", "שדגכעיחלךף", "זסבהנמצתץ"),
        new AstraKeyboardData("ar", "العربية", "AR", "مسافة", "ضصثقفغعهخحج", "شسيبلاتنمكط", "ئءؤرىةوزظد")
    };

    static AstraKeyboardData language(String id) {
        for (AstraKeyboardData language : ALL) {
            if (language.id.equals(id)) {
                return language;
            }
        }
        return ALL[0];
    }

    // MARK: Shift and held keys

    private static HashMap<String, String> map(String... pairs) {
        HashMap<String, String> map = new HashMap<>();
        for (int i = 0; i < pairs.length; i += 2) {
            map.put(pairs[i], pairs[i + 1]);
        }
        return map;
    }

    /** Georgian has no capital letters: Shift gives the letters that have no key of their own. */
    private static final HashMap<String, String> GEORGIAN = map("წ", "ჭ", "რ", "ღ", "ტ", "თ", "ს", "შ", "ჯ", "ჟ", "ზ", "ძ", "ც", "ჩ");
    private static final HashMap<String, String> LATIN = map("a", "àáâäæãåāą", "c", "çćč", "e", "èéêëēėę", "g", "ğ", "i", "ìíîïīį", "l", "ł", "n", "ñń", "o", "òóôöõœøō", "s", "ßśšş", "u", "ùúûüū", "y", "ÿý", "z", "žźż");
    private static final HashMap<String, String> SYMBOLS = map("-", "–—•", "\"", "«»“”„", "'", "’‘`", "?", "¿", "!", "¡", ".", "…", "₽", "$€£¥", "&", "§", "0", "°", "%", "‰");
    private static final String LATIN_LANGUAGES = " en de fr es it pt pl tr az uz ";
    private static final HashMap<String, HashMap<String, String>> OWN = new HashMap<>();
    static {
        OWN.put("ru", map("е", "ё", "ь", "ъ"));
        OWN.put("uk", map("г", "ґ", "ь", "ʼ"));
        OWN.put("be", map("е", "ё", "г", "ґ", "ь", "ʼ"));
        OWN.put("kk", map("е", "ё", "ь", "ъ"));
        OWN.put("fr", map("a", "âæ", "c", "ç", "e", "êë", "i", "îï", "o", "ôœ", "u", "ùûü", "y", "ÿ"));
        OWN.put("es", map("a", "á", "e", "é", "i", "í", "o", "ó", "u", "úü"));
        OWN.put("it", map("a", "àá", "e", "èé", "i", "ìí", "o", "òó", "u", "ùú"));
        OWN.put("pt", map("a", "áâãà", "e", "éê", "i", "í", "o", "óôõ", "u", "úü"));
        OWN.put("pl", map("a", "ą", "c", "ć", "e", "ę", "l", "ł", "n", "ń", "o", "ó", "s", "ś", "z", "żź"));
        OWN.put("tr", map("a", "â", "ı", "îi", "i", "îı", "u", "ûü"));
        OWN.put("az", map("ü", "w", "ı", "i", "i", "ı"));
        OWN.put("uz", map("ʻ", "ʼ’"));
        OWN.put("el", map("α", "ά", "ε", "έ", "η", "ή", "ι", "ίϊΐ", "ο", "ό", "υ", "ύϋΰ", "ω", "ώ"));
        OWN.put("ar", map("ا", "أإآء", "د", "ذ", "ي", "ئى", "ه", "ة", "و", "ؤ"));
    }

    boolean hasCapitals() {
        return !id.equals("ka") && !id.equals("he") && !id.equals("ar");
    }

    String shifted(String letter) {
        if (id.equals("ka")) {
            String other = GEORGIAN.get(letter);
            return other == null ? letter : other;
        }
        if ((id.equals("tr") || id.equals("az")) && letter.equals("i")) {
            return "\u0130";
        }
        if (letter.equals("\u00df")) {
            return "\u1e9e";
        }
        // A letter whose capital form is several characters stays as it is.
        String upper = letter.toUpperCase(Locale.ROOT);
        return upper.length() == letter.length() ? upper : letter;
    }

    String capitalized(String word) {
        return !hasCapitals() || word.isEmpty() ? word : shifted(word.substring(0, 1)) + word.substring(1);
    }

    /** What holding a key offers besides its own letter, the likeliest first. */
    ArrayList<String> alternates(String key, boolean shift) {
        ArrayList<String> result = new ArrayList<>();
        String symbols = SYMBOLS.get(key);
        if (symbols != null) {
            for (char c : symbols.toCharArray()) {
                result.add(String.valueOf(c));
            }
            return result;
        }
        if (id.equals("ka")) {
            String other = GEORGIAN.get(key);
            if (other != null) {
                result.add(shift ? key : other);
            }
            return result;
        }
        HashMap<String, String> own = OWN.get(id);
        String list = own == null || own.get(key) == null ? "" : own.get(key);
        if (LATIN_LANGUAGES.contains(" " + id + " ") && LATIN.get(key) != null) {
            list += LATIN.get(key);
        }
        HashSet<Character> seen = new HashSet<>();
        for (String row : rows) {
            for (char c : row.toCharArray()) {
                seen.add(c);
            }
        }
        for (char c : list.toCharArray()) {
            if (seen.add(c)) {
                result.add(shift ? shifted(String.valueOf(c)) : String.valueOf(c));
            }
        }
        return result;
    }

    // MARK: words

    /** What the bar offers at the start of a sentence. */
    String[] starters() {
        switch (id) {
            case "ru": return new String[] {"Я", "Привет", "Да"};
            case "uk": return new String[] {"Я", "Привіт", "Так"};
            case "be": return new String[] {"Я", "Прывітанне", "Так"};
            case "en": return new String[] {"I", "Hi", "The"};
            case "de": return new String[] {"Ich", "Hallo", "Das"};
            case "fr": return new String[] {"Je", "Salut", "Le"};
            case "es": return new String[] {"Hola", "Yo", "El"};
            case "it": return new String[] {"Ciao", "Io", "Il"};
            case "pt": return new String[] {"Olá", "Eu", "O"};
            case "pl": return new String[] {"Cześć", "Ja", "To"};
            case "tr": return new String[] {"Merhaba", "Ben", "Bu"};
            default: return new String[0];
        }
    }

    /** What the bar offers between words. */
    String[] middles() {
        switch (id) {
            case "ru": return new String[] {"и", "в", "не"};
            case "uk": return new String[] {"і", "в", "не"};
            case "be": return new String[] {"і", "ў", "не"};
            case "en": return new String[] {"the", "and", "to"};
            case "de": return new String[] {"und", "ich", "die"};
            case "fr": return new String[] {"et", "de", "la"};
            case "es": return new String[] {"que", "de", "y"};
            case "it": return new String[] {"e", "di", "che"};
            case "pt": return new String[] {"que", "de", "e"};
            case "pl": return new String[] {"i", "w", "nie"};
            case "tr": return new String[] {"ve", "bir", "bu"};
            default: return new String[0];
        }
    }

    private String[] words, lower;
    private HashSet<String> known;
    private boolean loading;

    /** Reads the words in the background; {@code then} runs once they are there. */
    void loadWords(Runnable then) {
        if (words != null || loading) {
            return;
        }
        loading = true;
        AstraHttp.executor.execute(() -> {
            String[] list = {};
            try (InputStream input = ApplicationLoader.applicationContext.getAssets().open("astragram/keyboard/" + id + ".txt")) {
                ByteArrayOutputStream output = new ByteArrayOutputStream();
                byte[] buffer = new byte[65536];
                int read;
                while ((read = input.read(buffer)) > 0) {
                    output.write(buffer, 0, read);
                }
                list = output.toString("UTF-8").split(" ");
            } catch (java.io.FileNotFoundException ignore) { // no list for this language
            } catch (Exception e) {
                FileLog.e(e);
            }
            String[] small = new String[list.length];
            HashSet<String> set = new HashSet<>();
            for (int i = 0; i < list.length; i++) {
                small[i] = list[i].toLowerCase(Locale.ROOT);
                set.add(small[i]);
            }
            String[] result = list;
            AndroidUtilities.runOnUIThread(() -> {
                words = result;
                lower = small;
                known = set;
                then.run();
            });
        });
    }

    /** The words of languages that are not chosen any more leave the memory. */
    static void forgetWords(java.util.List<String> chosen) {
        for (AstraKeyboardData each : ALL) {
            if (each.words != null && !chosen.contains(each.id)) {
                each.words = each.lower = null;
                each.known = null;
                each.loading = false;
            }
        }
    }

    /** Whether the list says nothing against the word. */
    boolean knows(String word) {
        return words == null || words.length == 0 || known.contains(word.toLowerCase(Locale.ROOT));
    }

    ArrayList<String> completions(String typed, int limit) {
        ArrayList<String> result = new ArrayList<>();
        String prefix = typed.toLowerCase(Locale.ROOT);
        for (int i = 0; words != null && i < words.length && result.size() < limit; i++) {
            if (lower[i].length() > prefix.length() && lower[i].startsWith(prefix)) {
                result.add(words[i]);
            }
        }
        return result;
    }

    /** Likely intended words: the same first letter, one edit away (two for longer words), the closest first. */
    ArrayList<String> corrections(String typed, int limit) {
        ArrayList<String> close = new ArrayList<>(), far = new ArrayList<>();
        String source = typed.toLowerCase(Locale.ROOT);
        int most = source.length() >= 6 ? 2 : 1;
        for (int i = 0; words != null && source.length() >= 2 && i < words.length && close.size() < limit; i++) {
            String target = lower[i];
            if (target.isEmpty() || target.charAt(0) != source.charAt(0) || Math.abs(target.length() - source.length()) > most || target.equals(source)) {
                continue;
            }
            int distance = distance(source, target, most);
            if (distance == 1) {
                close.add(words[i]);
            } else if (distance == 2 && far.size() < limit) {
                far.add(words[i]);
            }
        }
        close.addAll(far);
        return close.size() > limit ? new ArrayList<>(close.subList(0, limit)) : close;
    }

    /** Edit distance with adjacent swaps counted as one edit; more than {@code limit} when it exceeds it. */
    private static int distance(String a, String b, int limit) {
        int m = b.length();
        int[] before = new int[m + 1], previous = new int[m + 1], current = new int[m + 1];
        for (int j = 0; j <= m; j++) {
            previous[j] = j;
        }
        for (int i = 1; i <= a.length(); i++) {
            current[0] = i;
            int least = i;
            for (int j = 1; j <= m; j++) {
                int value = Math.min(Math.min(previous[j], current[j - 1]) + 1, previous[j - 1] + (a.charAt(i - 1) == b.charAt(j - 1) ? 0 : 1));
                if (i > 1 && j > 1 && a.charAt(i - 1) == b.charAt(j - 2) && a.charAt(i - 2) == b.charAt(j - 1)) {
                    value = Math.min(value, before[j - 2] + 1);
                }
                current[j] = value;
                least = Math.min(least, value);
            }
            if (least > limit) {
                return limit + 1;
            }
            int[] spare = before;
            before = previous;
            previous = current;
            current = spare;
        }
        return previous[m];
    }
}
