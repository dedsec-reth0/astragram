package org.astragram;

import java.util.Locale;
import java.util.regex.Pattern;

/**
 * A regular expression of a message filter, stopped after 20 ms as on the iPhone. Android's own Matcher cannot be stopped,
 * and one like (a+)+$ keeps it busy for minutes. So Android runs only what cannot repeat or try again; the rest goes to
 * the engine of the plugins, which stops by itself.
 */
class AstraRegex {
    private static final int LIMIT = 20;
    /** After so many texts it had no time for, an expression is off until the filters change or the app starts again. */
    private static final int MAX_OVERRUNS = 5;
    private static final String WORD = "_\\p{L}\\p{M}\\p{N}";

    private static AstraJS engine;
    private static int count;

    private Pattern simple;
    private int index;
    private int overruns;

    /** Null when the expression is wrong. */
    static synchronized AstraRegex compile(String source) {
        AstraRegex result = new AstraRegex();
        try {
            Pattern pattern = Pattern.compile(source, Pattern.CASE_INSENSITIVE | Pattern.UNICODE_CASE);
            if (isSimple(source)) {
                result.simple = pattern;
                return result;
            }
            String[] script = script(source);
            if (script == null) {
                return null;
            }
            if (engine == null) {
                engine = new AstraJS((function, first, second) -> null);
                engine.eval("var r = {}", 200);
            }
            result.index = ++count;
            engine.eval("r[" + result.index + "] = new RegExp(" + AstraJS.quote(script[0]) + ", '" + script[1] + "'); true", 200);
            return result;
        } catch (Throwable e) {
            return null;
        }
    }

    boolean find(String text) {
        if (simple != null) {
            return simple.matcher(text).find();
        }
        synchronized (AstraRegex.class) {
            if (overruns >= MAX_OVERRUNS) {
                return false;
            }
            try {
                return Boolean.TRUE.equals(engine.eval("r[" + index + "].test(" + AstraJS.quote(text) + ")", LIMIT));
            } catch (Throwable e) {
                overruns++;
                return false;
            }
        }
    }

    void release() {
        if (simple == null) {
            synchronized (AstraRegex.class) {
                try {
                    engine.eval("delete r[" + index + "]", 200);
                } catch (Throwable ignore) {
                }
            }
        }
    }

    private static boolean isSimple(String source) {
        for (int i = 0; i < source.length(); i++) {
            if ("*+?{".indexOf(source.charAt(i)) >= 0) {
                return false;
            }
        }
        return source.indexOf('(') < 0 || source.indexOf('|') < 0;
    }

    /** The expression and its flags as JavaScript writes them, null for what it has no way to say. */
    static String[] script(String source) {
        StringBuilder out = new StringBuilder();
        String flags = "iu";
        int i = 0;
        int end = source.indexOf(')');
        if (source.startsWith("(?") && end > 2 && source.substring(2, end).matches("[ims]+")) {
            flags += (source.substring(2, end).contains("m") ? "m" : "") + (source.substring(2, end).contains("s") ? "s" : "");
            i = end + 1;
        }
        boolean set = false;
        boolean repeated = false; // a quantifier stands right before
        boolean kind = false; // \w or another set of characters stands right before
        for (; i < source.length(); i++) {
            char c = source.charAt(i);
            char next = i + 1 < source.length() ? source.charAt(i + 1) : 0;
            boolean wasRepeated = repeated;
            boolean wasKind = kind;
            repeated = false;
            kind = false;
            if (c == '\\') {
                i++;
                if (next == 0) {
                    return null;
                } else if (next == 'w') {
                    out.append(set ? WORD : "[" + WORD + "]");
                    kind = true;
                } else if (next == 'W' && !set) {
                    out.append("[^").append(WORD).append(']');
                } else if ((next == 'b' || next == 'B') && !set) {
                    String in = "[" + WORD + "]";
                    out.append(next == 'b' ? "(?:(?<=" + in + ")(?!" + in + ")|(?<!" + in + ")(?=" + in + "))" : "(?:(?<=" + in + ")(?=" + in + ")|(?<!" + in + ")(?!" + in + "))");
                } else if (next == 'h') {
                    out.append(set ? " \\t\\u00a0" : "[ \\t\\u00a0]");
                    kind = true;
                } else if (next == 'A' && !set) {
                    out.append("(?<![^])");
                } else if ((next == 'z' || next == 'Z') && !set) {
                    out.append("(?![^])");
                } else if (next == 'R' && !set) {
                    out.append("(?:\\r\\n|[\\n\\r\\u2028\\u2029])");
                } else if (next == 'x' && source.startsWith("{", i + 1)) {
                    int close = source.indexOf('}', i);
                    if (close < 0) {
                        return null;
                    }
                    out.append("\\u").append(source, i + 1, close + 1);
                    i = close;
                } else if (next == 'p' || next == 'P') {
                    int close = source.startsWith("{", i + 1) ? source.indexOf('}', i) : i + 1;
                    if (close < 0 || close >= source.length()) {
                        return null;
                    }
                    String name = close == i + 1 ? source.substring(close, close + 1) : source.substring(i + 2, close);
                    out.append('\\').append(next).append('{').append(property(name)).append('}');
                    i = close;
                    kind = true;
                } else if ("dDsSW".indexOf(next) >= 0) {
                    out.append('\\').append(next);
                    kind = true;
                } else if (next < 128 && Character.isLetterOrDigit(next)) {
                    if ("aeGNQEUXyY".indexOf(next) >= 0) {
                        return null;
                    }
                    out.append('\\').append(next);
                } else if ("^$\\.*+?()[]{}|/".indexOf(next) >= 0 || next == '-' && set) {
                    out.append('\\').append(next);
                } else {
                    out.append(next);
                }
            } else if (set) {
                if (c == ']') {
                    set = false;
                } else if (c == '[' || c == '&' && next == '&') {
                    return null;
                } else if (c == '-' && next != ']' && (wasKind || out.charAt(out.length() - 1) == '[')) {
                    out.append('\\');
                }
                out.append(c);
            } else if (c == '[') {
                set = true;
                out.append(c);
                if (next == '^') {
                    out.append(next);
                    i++;
                }
            } else if (c == '(' && next == '?') {
                if (source.startsWith("(?#", i)) {
                    return null;
                }
                boolean atomic = source.startsWith("(?>", i);
                out.append(atomic ? "(?:" : "(?");
                i += atomic ? 2 : 1;
            } else if (c == '+' && wasRepeated) {
                // a++ only saves steps: a+ finds no less.
            } else if (c == '*' || c == '+' || c == '?') {
                out.append(c);
                repeated = !wasRepeated;
            } else if (c == '{') {
                int close = source.indexOf('}', i);
                if (close > 0 && source.substring(i, close + 1).matches("\\{\\d+(,\\d*)?\\}")) {
                    out.append(source, i, close + 1);
                    i = close;
                    repeated = true;
                } else {
                    out.append("\\{");
                }
            } else {
                if (c == '}' || c == ']') {
                    out.append('\\');
                }
                out.append(c);
            }
        }
        return new String[]{out.toString(), flags};
    }

    private static String property(String name) {
        String lower = name.toLowerCase(Locale.ROOT);
        if (name.length() <= 2 || name.contains("=") || lower.startsWith("emoji") || lower.startsWith("extended") || lower.equals("alphabetic") || lower.equals("uppercase") || lower.equals("lowercase")) {
            return name;
        }
        return "Script=" + (name.startsWith("Is") ? name.substring(2) : name);
    }
}
