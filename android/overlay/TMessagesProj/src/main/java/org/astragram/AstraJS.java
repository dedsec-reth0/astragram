package org.astragram;

import java.nio.charset.StandardCharsets;

/** One plugin's JavaScript, with nothing of the app in reach but four functions. Not safe for use by two threads at once. */
class AstraJS {
    static final int LOG = 0;
    static final int NOTIFY = 1;
    static final int STORAGE_GET = 2;
    static final int STORAGE_SET = 3;

    interface Host {
        String call(int function, String first, String second);
    }

    static class Failure extends Exception {
        Failure(String message) {
            super(message);
        }
    }

    static {
        System.loadLibrary("astrajs");
    }

    private final Host host;
    private long pointer;

    AstraJS(Host host) throws Failure {
        this.host = host;
        pointer = nativeCreate();
        if (pointer == 0) {
            throw new Failure("no memory");
        }
    }

    /** What the code gives: a String, a Boolean, null for null; {@link #OTHER} for anything else. */
    static final Object OTHER = new Object();

    Object eval(String code, int limit) throws Failure {
        byte[] answer = nativeEval(pointer, code.getBytes(StandardCharsets.UTF_8), limit);
        if (answer == null || answer.length == 0) {
            throw new Failure("no memory");
        }
        String text = new String(answer, 1, answer.length - 1, StandardCharsets.UTF_8);
        switch (answer[0]) {
            case 's':
                return text;
            case 'b':
                return text.equals("1");
            case 'n':
                return null;
            case 'e':
                throw new Failure(text.isEmpty() ? "error" : text);
            default:
                return OTHER;
        }
    }

    void close() {
        if (pointer != 0) {
            nativeFree(pointer);
            pointer = 0;
        }
    }

    /** Called from native code. */
    private byte[] onHost(int function, byte[] first, byte[] second) {
        String result = host.call(function, first == null ? null : new String(first, StandardCharsets.UTF_8), second == null ? null : new String(second, StandardCharsets.UTF_8));
        return result == null ? null : result.getBytes(StandardCharsets.UTF_8);
    }

    /** `text` as a JavaScript string. */
    static String quote(String text) {
        StringBuilder result = new StringBuilder("\"");
        for (int i = 0; i < text.length(); i++) {
            char c = text.charAt(i);
            if (c == '"' || c == '\\') {
                result.append('\\').append(c);
            } else if (c < 0x20 || c == 0x2028 || c == 0x2029 || c == 0x7f) {
                result.append(String.format(java.util.Locale.US, "\\u%04x", (int) c));
            } else {
                result.append(c);
            }
        }
        return result.append('"').toString();
    }

    private native long nativeCreate();

    private native byte[] nativeEval(long pointer, byte[] code, int limit);

    private native void nativeFree(long pointer);
}
