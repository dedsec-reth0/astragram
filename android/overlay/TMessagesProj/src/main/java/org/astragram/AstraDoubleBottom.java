package org.astragram;

import android.text.TextUtils;

import org.telegram.messenger.LocaleController;
import org.telegram.messenger.MessageObject;
import org.telegram.messenger.R;
import org.telegram.ui.ActionBar.AlertDialog;
import org.telegram.ui.ActionBar.BaseFragment;

import java.nio.ByteBuffer;
import java.nio.CharBuffer;
import java.nio.charset.CharacterCodingException;
import java.nio.charset.Charset;
import java.nio.charset.CodingErrorAction;
import java.nio.charset.StandardCharsets;
import java.security.SecureRandom;
import java.util.ArrayList;

/**
 * A message with a second bottom, in the iPhone app's format. The text everybody sees stays as written, and another one
 * rides at its end in characters that no app draws. It hides a text from whoever looks at the screen; it is no
 * encryption, and the app's own texts must not say otherwise.
 *
 * A byte is one character, U+E0100...U+E01EF; the 17 values those do not reach take two (the last one, then the rest).
 * The bytes: format, a random byte the others are scrambled with, two of a checksum, then the text.
 */
public class AstraDoubleBottom {
    private static final int MAX_MESSAGE = 4096;
    private static final int MAX_SECRET = 1500;
    private static final int FIRST = 0xE0100;
    private static final int LAST = 0xEF;
    private static final int UTF8 = 1;
    private static final int CYRILLIC = 2;
    private static final Charset CP1251 = Charset.forName("windows-1251");

    public static String tail(String secret) {
        return tail(secret, new SecureRandom().nextInt(256));
    }

    static String tail(String secret, int salt) {
        secret = secret.trim();
        if (secret.isEmpty()) {
            return null;
        }
        int format;
        byte[] text;
        try {
            ByteBuffer buffer = CP1251.newEncoder().onUnmappableCharacter(CodingErrorAction.REPORT).encode(CharBuffer.wrap(secret));
            text = new byte[buffer.remaining()];
            buffer.get(text);
            format = CYRILLIC;
        } catch (CharacterCodingException e) {
            text = secret.getBytes(StandardCharsets.UTF_8);
            format = UTF8;
        }
        int sum = checksum(text, 0);
        byte[] body = new byte[text.length + 2];
        body[0] = (byte) (sum >> 8);
        body[1] = (byte) sum;
        System.arraycopy(text, 0, body, 2, text.length);
        scramble(body, salt);
        StringBuilder result = new StringBuilder();
        append(result, format);
        append(result, salt);
        for (byte value : body) {
            append(result, value & 0xff);
        }
        return result.toString();
    }

    private static void append(StringBuilder result, int value) {
        if (value >= LAST) {
            result.appendCodePoint(FIRST + LAST);
            value -= LAST;
        }
        result.appendCodePoint(FIRST + value);
    }

    public static boolean fits(String cover, String tail) {
        return cover.length() + tail.length() <= MAX_MESSAGE;
    }

    /** The text under the second bottom of a message; null for one without it. */
    public static String secret(String text) {
        if (text == null || text.indexOf(0xDB40) < 0) {
            return null;
        }
        ArrayList<Integer> run = new ArrayList<>();
        for (int i = 0; i <= text.length(); ) {
            int point = i < text.length() ? text.codePointAt(i) : 0;
            if (point >= FIRST && point <= FIRST + LAST) {
                run.add(point - FIRST);
            } else if (!run.isEmpty()) {
                String secret = decode(run);
                if (secret != null) {
                    return secret;
                }
                run.clear();
            }
            i += Math.max(1, Character.charCount(point));
        }
        return null;
    }

    private static String decode(ArrayList<Integer> values) {
        ArrayList<Integer> bytes = new ArrayList<>();
        for (int i = 0; i < values.size(); i++) {
            int value = values.get(i);
            if (value == LAST) {
                if (++i >= values.size() || values.get(i) > 255 - LAST) {
                    return null;
                }
                value += values.get(i);
            }
            bytes.add(value);
        }
        if (bytes.size() <= 4 || bytes.get(0) != UTF8 && bytes.get(0) != CYRILLIC) {
            return null;
        }
        byte[] body = new byte[bytes.size() - 2];
        for (int i = 0; i < body.length; i++) {
            body[i] = (byte) (int) bytes.get(i + 2);
        }
        scramble(body, bytes.get(1));
        if (checksum(body, 2) != ((body[0] & 0xff) << 8 | body[1] & 0xff)) {
            return null;
        }
        return new String(body, 2, body.length - 2, bytes.get(0) == UTF8 ? StandardCharsets.UTF_8 : CP1251);
    }

    /** `text` as it looks, for copying. */
    public static String visible(String text) {
        if (secret(text) == null) {
            return text;
        }
        StringBuilder result = new StringBuilder();
        for (int i = 0; i < text.length(); ) {
            int point = text.codePointAt(i);
            if (point < FIRST || point > FIRST + LAST) {
                result.appendCodePoint(point);
            }
            i += Character.charCount(point);
        }
        return result.toString();
    }

    /** The same with the formatting kept, for the clipboard: pasted elsewhere, the hidden text would go along unnoticed. */
    public static CharSequence visible(CharSequence text) {
        if (text == null || secret(text.toString()) == null) {
            return text;
        }
        if (!(text instanceof android.text.Spanned)) {
            return visible(text.toString());
        }
        android.text.SpannableStringBuilder result = new android.text.SpannableStringBuilder(text);
        for (int i = 0; i < result.length(); ) {
            int point = Character.codePointAt(result, i);
            int length = Character.charCount(point);
            if (point < FIRST || point > FIRST + LAST) {
                i += length;
            } else {
                result.delete(i, i + length);
            }
        }
        return result;
    }

    private static void scramble(byte[] bytes, int salt) {
        int state = salt * 0x01000193 ^ 0x811C9DC5;
        for (int i = 0; i < bytes.length; i++) {
            state ^= state << 13;
            state ^= state >>> 17;
            state ^= state << 5;
            bytes[i] ^= (byte) (state >>> 11);
        }
    }

    /** CRC-16/CCITT. */
    private static int checksum(byte[] bytes, int from) {
        int result = 0xFFFF;
        for (int i = from; i < bytes.length; i++) {
            result ^= (bytes[i] & 0xff) << 8;
            for (int j = 0; j < 8; j++) {
                result = ((result & 0x8000) != 0 ? result << 1 ^ 0x1021 : result << 1) & 0xFFFF;
            }
        }
        return result;
    }

    // The screens.

    /** A plain text on its way to a chat can hide another one. */
    public static boolean canHide(BaseFragment chat, CharSequence text) {
        return chat instanceof org.telegram.ui.ChatActivity && !TextUtils.isEmpty(text) && !TextUtils.isEmpty(text.toString().trim())
            && !AstraSend.isTemplate((org.telegram.ui.ChatActivity) chat) && secret(text.toString()) == null;
    }

    /** Asks for the text to hide inside `cover` and gives back what to put after it. With Plus only. */
    public static void compose(BaseFragment fragment, String cover, AstraUI.TextCallback send) {
        AstraPlus.require(fragment, AstraStrings.doubleBottom(), AstraStrings.doubleBottomNeedsPlus(), () -> {
            if (AstraConfig.prefs().getBoolean("doubleBottomNote", false)) {
                ask(fragment, cover, send);
            } else {
                AstraUI.confirm(fragment.getParentActivity(), AstraStrings.doubleBottom(), AstraStrings.doubleBottomNote(), AstraStrings.doubleBottomNext(), false, () -> {
                    AstraConfig.prefs().edit().putBoolean("doubleBottomNote", true).apply();
                    ask(fragment, cover, send);
                });
            }
        });
    }

    private static void ask(BaseFragment fragment, String cover, AstraUI.TextCallback send) {
        AstraUI.input(fragment.getParentActivity(), AstraStrings.doubleBottom(), AstraStrings.t("Все увидят: «", "Everyone will see: “") + TextUtils.ellipsize(cover, new android.text.TextPaint(), 400, TextUtils.TruncateAt.END) + AstraStrings.t("». Второй текст прочтут в AstraGram, удержав сообщение.", "”. The other text is read in AstraGram by holding the message."), AstraStrings.doubleBottomPlaceholder(), "", android.text.InputType.TYPE_CLASS_TEXT | android.text.InputType.TYPE_TEXT_FLAG_MULTI_LINE | android.text.InputType.TYPE_TEXT_FLAG_CAP_SENTENCES, MAX_SECRET, value -> {
            String tail = tail(value);
            if (tail == null) {
                return;
            }
            if (!fits(cover, tail)) {
                AstraUI.toast(fragment, AstraStrings.doubleBottomTooLong());
                return;
            }
            send.run(tail);
        });
    }

    static void show(BaseFragment fragment, MessageObject message, boolean canCopy) {
        String secret = secret(message.messageOwner.message);
        if (secret == null || fragment.getParentActivity() == null) {
            return;
        }
        if (secret.length() > 400 && canCopy) {
            fragment.presentFragment(new AstraTextActivity(AstraStrings.doubleBottom(), secret));
            return;
        }
        AlertDialog.Builder dialog = new AlertDialog.Builder(fragment.getParentActivity(), fragment.getResourceProvider())
            .setTitle(AstraStrings.doubleBottom())
            .setMessage(secret)
            .setPositiveButton(LocaleController.getString(R.string.OK), null);
        if (canCopy) {
            dialog.setNegativeButton(LocaleController.getString(R.string.Copy), (d, which) -> AstraUI.copy(fragment, secret));
        }
        fragment.showDialog(dialog.create());
    }
}
