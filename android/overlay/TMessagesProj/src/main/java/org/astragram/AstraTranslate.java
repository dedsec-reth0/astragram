package org.astragram;

import android.content.Context;
import android.content.SharedPreferences;
import android.text.Spanned;
import android.text.TextUtils;

import org.telegram.messenger.AndroidUtilities;
import org.telegram.messenger.ApplicationLoader;
import org.telegram.messenger.DialogObject;
import org.telegram.messenger.FileLog;
import org.telegram.messenger.MediaDataController;
import org.telegram.messenger.MessagesController;
import org.telegram.messenger.NotificationCenter;
import org.telegram.messenger.SendMessagesHelper;
import org.telegram.messenger.TranslateController;
import org.telegram.messenger.UserConfig;
import org.telegram.messenger.Utilities;
import org.telegram.tgnet.ConnectionsManager;
import org.telegram.tgnet.TLRPC;
import org.telegram.tlgen.*;
import org.telegram.ui.ChatActivity;
import org.telegram.ui.Components.ChatAttachAlert;
import org.telegram.ui.Components.TranslateAlert2;
import org.telegram.ui.Components.URLSpanUserMention;

import java.util.ArrayDeque;
import java.util.ArrayList;
import java.util.Arrays;
import java.util.HashMap;
import java.util.HashSet;
import java.util.Locale;

/**
 * Translation in one chat: what the user writes there goes out in the language picked for it, and what the others write
 * is shown in the one picked for them. Both are Telegram's own translation.
 */
public class AstraTranslate {
    public static final int ATTACH = 7207;
    /** Offline a request waits for the network: the text goes out as written then instead of holding the field. */
    private static final int TIMEOUT = 8000;

    private static final HashSet<String> ENGLISH = new HashSet<>(Arrays.asList(
        "i", "im", "i'm", "me", "my", "mine", "you", "your", "you're", "we", "us", "our", "he", "she", "it", "it's", "its",
        "they", "them", "the", "a", "an", "and", "or", "but", "so", "to", "of", "in", "on", "at", "for", "with", "from",
        "is", "are", "was", "were", "be", "been", "am", "do", "does", "did", "didnt", "didn't", "dont", "don't", "cant",
        "can't", "can", "will", "would", "should", "could", "have", "has", "had", "not", "no", "yes", "yeah", "yea", "ok",
        "okay", "what", "where", "when", "why", "how", "who", "this", "that", "there", "here", "just", "now", "see", "saw",
        "go", "going", "come", "get", "got", "know", "think", "want", "need", "like", "love", "good", "bad", "sorry",
        "thanks", "please", "too", "all", "out", "up", "if", "then", "than", "about", "again", "still", "really", "lol",
        "lmao", "lwk", "mb", "fym", "wym", "wdym", "wya", "wyd", "idk", "ngl", "tbh", "imo", "rn", "u", "ur", "r", "ya",
        "tryna", "finna", "gonna", "wanna", "gotta", "bet", "fr", "ong", "istg", "bro", "bruh", "tmrw", "thru", "tho",
        "smh", "omw", "nvm", "ikr", "hbu", "wbu", "pls", "plz", "thx", "ty", "np", "btw", "ofc", "cuz", "bc", "deadass"));

    public interface Result {
        /** Null: the text stays as written. */
        void run(TLRPC.TL_textWithEntities translated);
    }

    public static String title() {
        return AstraStrings.t("Перевод", "Translate");
    }

    // The languages of the chats.

    private static HashMap<String, String> languages;

    private static SharedPreferences prefs() {
        return ApplicationLoader.applicationContext.getSharedPreferences("astragram_translate", Context.MODE_PRIVATE);
    }

    private static synchronized HashMap<String, String> languages() {
        if (languages == null) {
            languages = new HashMap<>();
            for (java.util.Map.Entry<String, ?> entry : prefs().getAll().entrySet()) {
                if (entry.getValue() instanceof String) {
                    languages.put(entry.getKey(), (String) entry.getValue());
                }
            }
        }
        return languages;
    }

    private static synchronized String get(String key) {
        return languages().get(key);
    }

    private static synchronized void put(String key, String language) {
        if (language == null) {
            languages().remove(key);
            prefs().edit().remove(key).apply();
        } else {
            languages().put(key, language);
            prefs().edit().putString(key, language).apply();
        }
    }

    /** A group that became a supergroup has another id. */
    static void migrate(long from, long to) {
        for (String side : new String[]{"mine", "theirs"}) {
            String language = get(side + from);
            if (language != null) {
                if (get(side + to) == null) {
                    put(side + to, language);
                }
                put(side + from, null);
            }
        }
    }

    /** The language the user's messages in this chat go out in, null when they go as written. */
    public static String outgoing(long dialogId) {
        return get("mine" + dialogId);
    }

    private static android.graphics.Path sparkles;
    private static android.graphics.Paint sparklesPaint;

    /** Stars by the arrow of the send button whose circle is `button`: messages go out translated. */
    public static void drawSparkles(android.graphics.Canvas canvas, android.graphics.RectF button, int color) {
        if (sparkles == null) {
            sparkles = new android.graphics.Path();
            star(-7.5f, -8f, 3.4f);
            star(-11.5f, -3f, 1.9f);
            sparkles.addCircle(AndroidUtilities.dpf2(8.4f), AndroidUtilities.dpf2(7.9f), AndroidUtilities.dpf2(.9f), android.graphics.Path.Direction.CW);
            sparklesPaint = new android.graphics.Paint(android.graphics.Paint.ANTI_ALIAS_FLAG);
        }
        sparklesPaint.setColor(color);
        canvas.save();
        canvas.translate(button.right - button.height() / 2, button.centerY());
        canvas.drawPath(sparkles, sparklesPaint);
        canvas.restore();
    }

    private static void star(float x, float y, float radius) {
        for (int i = 0; i < 8; i++) {
            double angle = i * Math.PI / 4 - Math.PI / 2;
            float length = i % 2 == 0 ? radius : radius * .28f;
            float pointX = AndroidUtilities.dpf2(x + (float) Math.cos(angle) * length);
            float pointY = AndroidUtilities.dpf2(y + (float) Math.sin(angle) * length);
            if (i == 0) {
                sparkles.moveTo(pointX, pointY);
            } else {
                sparkles.lineTo(pointX, pointY);
            }
        }
        sparkles.close();
    }

    static void setOutgoing(long dialogId, String language) {
        put("mine" + dialogId, language);
    }

    /** The language the others' messages in this chat are shown in, null when Telegram's own choice stands. */
    public static String incoming(long dialogId) {
        return dialogId == 0 ? null : get("theirs" + dialogId);
    }

    static void setIncoming(int account, long dialogId, String language) {
        TranslateController controller = MessagesController.getInstance(account).getTranslateController();
        controller.astraCancel(dialogId);
        put("theirs" + dialogId, language);
        if (language == null) {
            controller.toggleTranslatingDialog(dialogId, false);
        }
        NotificationCenter.getInstance(account).postNotificationName(NotificationCenter.dialogTranslate, dialogId, language != null);
    }

    /** Telegram's own panel over the chat turned its translation off, or picked another language. */
    public static void pickedIncoming(long dialogId, String language) {
        put("theirs" + dialogId, language);
    }

    public static boolean canOpen(ChatActivity chat) {
        return chat.getDialogId() != 0 && !DialogObject.isEncryptedDialog(chat.getDialogId()) && chat.getChatMode() == ChatActivity.MODE_DEFAULT
            && chat.getDialogId() != UserConfig.getInstance(chat.getCurrentAccount()).getClientUserId();
    }

    public static void open(ChatAttachAlert alert, ChatActivity chat) {
        alert.dismiss(true);
        chat.presentFragment(new Page(chat.getDialogId(), chat.getCurrentChat() != null ? chat.getCurrentChat().title : org.telegram.messenger.UserObject.getUserName(chat.getCurrentUser())));
    }

    // One text.

    /** What of the text goes to the translator, null when it goes out as it is. */
    private static String source(String text) {
        if (TextUtils.isEmpty(text) || AstraPlugins.isCommand(text) || AstraDoubleBottom.secret(text) != null) {
            return null;
        }
        if (text.startsWith("/") && !text.contains(" ")) {
            return null; // a bot's command
        }
        String expanded = AstraSend.template(text);
        for (int i = 0; i < expanded.length(); i++) {
            if (Character.isLetter(expanded.charAt(i))) {
                return expanded;
            }
        }
        return null;
    }

    /** Asked to "translate" English into English, the server rewrites it: such a text goes out as written. */
    private static void isAlready(String text, String language, Utilities.Callback<Boolean> done) {
        if ("en".equals(language)) {
            int words = 0, known = 0;
            boolean latin = true;
            for (int i = 0; i < text.length(); i++) {
                latin &= !Character.isLetter(text.charAt(i)) || text.charAt(i) < 128;
            }
            if (!latin) {
                done.run(false);
                return;
            }
            for (String word : text.toLowerCase(Locale.ROOT).replace('’', '\'').split("[^a-z']+")) {
                if (!word.isEmpty()) {
                    words++;
                    known += ENGLISH.contains(word) ? 1 : 0;
                }
            }
            // Chat English reads as another language to a recognizer ("wyd rn u tryna come thru").
            if (known >= words * 0.4) {
                done.run(true);
                return;
            }
        }
        try {
            com.google.mlkit.nl.languageid.LanguageIdentification.getClient().identifyPossibleLanguages(text)
                .addOnSuccessListener(found -> {
                    boolean already = false;
                    if (!found.isEmpty()) {
                        String code = found.get(0).getLanguageTag();
                        float confidence = found.get(0).getConfidence();
                        already = base(code).equals(base(language)) && !code.contains("Latn") && (confidence >= 0.8f || "en".equals(language) && confidence >= 0.5f);
                    }
                    done.run(already);
                })
                .addOnFailureListener(e -> done.run(false));
        } catch (Throwable e) {
            FileLog.e(e);
            done.run(false);
        }
    }

    private static String base(String code) {
        String result = code.split("[-_]")[0].toLowerCase(Locale.ROOT);
        return "nb".equals(result) ? "no" : result;
    }

    /** Translates a text written in the chat. The answer comes once, within eight seconds, on the UI thread. */
    private static void translate(int account, String text, ArrayList<TLRPC.MessageEntity> entities, String language, Result result) {
        boolean[] answered = new boolean[1];
        Result once = translated -> AndroidUtilities.runOnUIThread(() -> {
            if (!answered[0]) {
                answered[0] = true;
                result.run(translated == null || TextUtils.isEmpty(translated.text) || translated.text.equals(text) ? null : translated);
            }
        });
        AndroidUtilities.runOnUIThread(() -> once.run(null), TIMEOUT);
        isAlready(text, language, already -> {
            if (already) {
                once.run(null);
                return;
            }
            boolean plain = entities == null || entities.isEmpty();
            String reply = plain ? AstraChatLanguage.shortReply(text, language) : null;
            if (reply != null) {
                once.run(of(reply, null));
                return;
            }
            // Shorthand is spelled out; a formatted text is sent as written, as its ranges would move.
            String sent = plain ? AstraChatLanguage.expanded(text, language) : text;
            boolean casual = AstraChatLanguage.isInformal(text);
            request(account, of(sent, entities), language, casual, (translated, refused) -> {
                if (translated == null && casual && refused) {
                    // Some languages only have the default tone.
                    request(account, of(sent, entities), language, false, (again, ignored) -> check(account, text, sent, entities, language, false, again, once));
                } else {
                    check(account, text, sent, entities, language, casual, translated, once);
                }
            });
        });
    }

    /** A refusal or a list of synonyms is asked for again, once, as a sentence and in the default tone. */
    private static void check(int account, String text, String sent, ArrayList<TLRPC.MessageEntity> entities, String language, boolean casual, TLRPC.TL_textWithEntities translated, Result once) {
        if (translated == null || !AstraChatLanguage.isWrongTranslation(text, translated.text)) {
            once.run(translated);
            return;
        }
        String sentence = entities == null || entities.isEmpty() ? AstraChatLanguage.asSentence(sent) : null;
        if (sentence == null && !casual) {
            once.run(null);
            return;
        }
        request(account, of(sentence != null ? sentence : sent, entities), language, false, (again, ignored) -> {
            if (again != null && sentence != null) {
                again.text = AstraChatLanguage.removingAddedStop(again.text);
            }
            once.run(again == null || AstraChatLanguage.isWrongTranslation(text, again.text) ? null : again);
        });
    }

    private static TLRPC.TL_textWithEntities of(String text, ArrayList<TLRPC.MessageEntity> entities) {
        TLRPC.TL_textWithEntities result = new TLRPC.TL_textWithEntities();
        result.text = text;
        if (entities != null) {
            result.entities = new ArrayList<>(entities);
        }
        return result;
    }

    private static void request(int account, TLRPC.TL_textWithEntities text, String language, boolean casual, Utilities.Callback2<TLRPC.TL_textWithEntities, Boolean> done) {
        if (AstraStudio.isStudio(account)) {
            // The made-up account has no server: the answer names the language it was asked for.
            AndroidUtilities.runOnUIThread(() -> done.run(of("[" + language + (casual ? ", casual" : "") + "] " + text.text, null), false), 1500);
            return;
        }
        TLMethod_messages_translateText request = new TLMethod_messages_translateText();
        request.flags = 2;
        request.text.add(text);
        request.to_lang = TranslateController.normalizeLanguage("nb".equals(language) ? "no" : language);
        if (casual) {
            request.flags |= 4;
            request.tone = "casual";
        }
        ConnectionsManager.getInstance(account).sendRequest(request, (response, error) -> AndroidUtilities.runOnUIThread(() -> {
            TLRPC.TL_textWithEntities translated = null;
            if (response instanceof TLGen_messages_TranslatedText && !((TLGen_messages_TranslatedText) response).result.isEmpty()) {
                translated = TranslateAlert2.preprocess(text, ((TLGen_messages_TranslatedText) response).result.get(0));
            }
            done.run(translated, error != null);
        }));
    }

    // The message field.

    public interface Field {
        CharSequence text();

        void translating(boolean on);

        void replace(TLRPC.TL_textWithEntities text);
    }

    /** True: the text in the field is being translated, `send` sends what is in it afterwards. */
    public static boolean field(int account, long dialogId, Field field, Runnable send) {
        String language = DialogObject.isEncryptedDialog(dialogId) ? null : outgoing(dialogId);
        CharSequence typed = field.text();
        if (language == null || TextUtils.isEmpty(typed) || TextUtils.getTrimmedLength(typed) == 0) {
            return false;
        }
        if (typed instanceof Spanned && ((Spanned) typed).getSpans(0, typed.length(), URLSpanUserMention.class).length > 0) {
            return false; // a person's name with a link to them would be lost
        }
        CharSequence[] text = {AndroidUtilities.getTrimmedString(new android.text.SpannableStringBuilder(typed))};
        ArrayList<TLRPC.MessageEntity> entities = MediaDataController.getInstance(account).getEntities(text, true);
        String written = text[0].toString();
        String source = source(written);
        if (source == null) {
            return false;
        }
        String before = typed.toString();
        field.translating(true);
        translate(account, source, source.equals(written) ? entities : null, language, translated -> {
            field.translating(false);
            CharSequence now = field.text();
            if (now == null || !before.equals(now.toString())) {
                return; // the field changed meanwhile: neither text is sent in its place
            }
            if (translated != null && translated.text.length() <= MessagesController.getInstance(account).getMaxMessageLength()) {
                field.replace(translated);
                AndroidUtilities.runOnUIThread(() -> {
                    CharSequence shown = field.text();
                    if (shown != null && shown.toString().equals(translated.text)) {
                        send.run();
                    }
                }, 350);
            } else {
                send.run();
            }
        });
        return true;
    }

    // Captions.

    private static class Held {
        final int account;
        final SendMessagesHelper.SendMessageParams message;
        final String unsent;

        Held(int account, SendMessagesHelper.SendMessageParams message) {
            this.account = account;
            this.message = message;
            unsent = AstraUnsent.add(account, message.peer, 1);
        }
    }

    /** What waits for a caption's translation, by chat: the rest of its album must not overtake it. */
    private static final HashMap<Long, ArrayDeque<Held>> held = new HashMap<>();
    private static boolean releasing;

    /** True: the message is sent later, once its caption is translated. */
    static boolean hold(int account, SendMessagesHelper.SendMessageParams message) {
        if (android.os.Looper.myLooper() != android.os.Looper.getMainLooper()) {
            return false;
        }
        ArrayDeque<Held> queue = held.get(message.peer);
        if (queue != null && !releasing) {
            queue.add(new Held(account, message));
            return true;
        }
        String language = message.astraReady || message.scheduleDate != 0 || message.sendingStory != null || DialogObject.isEncryptedDialog(message.peer) || TextUtils.isEmpty(message.caption) ? null : outgoing(message.peer);
        String source = language == null ? null : source(message.caption);
        if (source == null) {
            return false;
        }
        if (message.entities != null) {
            for (TLRPC.MessageEntity entity : message.entities) {
                if (entity instanceof TLRPC.TL_inputMessageEntityMentionName || entity instanceof TLRPC.TL_messageEntityMentionName) {
                    return false;
                }
            }
        }
        if (queue == null) {
            held.put(message.peer, new ArrayDeque<>());
        }
        message.astraReady = true;
        final String unsent = AstraUnsent.add(account, message.peer, 1);
        translate(account, source, source.equals(message.caption) ? message.entities : null, language, translated -> {
            AstraUnsent.done(unsent);
            if (translated != null && translated.text.length() <= MessagesController.getInstance(account).getCaptionMaxLengthLimit()) {
                message.caption = translated.text;
                message.entities = translated.entities;
            }
            release(account, message);
        });
        return true;
    }

    private static void release(int account, SendMessagesHelper.SendMessageParams first) {
        ArrayDeque<Held> queue = held.get(first.peer);
        releasing = true;
        try {
            SendMessagesHelper.getInstance(account).sendMessage(first);
            while (queue != null && !queue.isEmpty()) {
                Held next = queue.poll();
                AstraUnsent.done(next.unsent);
                boolean waits = !next.message.astraReady;
                SendMessagesHelper.getInstance(next.account).sendMessage(next.message);
                if (waits && next.message.astraReady) {
                    return; // this one is being translated now, the rest waits for it
                }
            }
        } finally {
            releasing = false;
        }
        held.remove(first.peer);
    }

    // The page.

    private static class Page extends AstraPage {
        private final long dialogId;
        private final String name;
        private boolean theirs;

        Page(long dialogId, String name) {
            this.dialogId = dialogId;
            this.name = name;
        }

        @Override
        protected CharSequence getTitle() {
            return title();
        }

        private String name(String code) {
            if (code == null) {
                return AstraStrings.t("Не переводить", "Off");
            }
            String result = TranslateAlert2.capitalFirst(TranslateAlert2.languageName(code));
            return result == null ? code : result;
        }

        private void pick(String code) {
            if (theirs) {
                setIncoming(getCurrentAccount(), dialogId, code);
            } else {
                setOutgoing(dialogId, code);
            }
            update();
        }

        @Override
        protected void rows() {
            String mine = outgoing(dialogId), others = incoming(dialogId), current = theirs ? others : mine;
            header(AstraStrings.t("Что переводить в этом чате", "Translate in this chat"));
            radio(AstraStrings.t("Мои сообщения", "My Messages"), name(mine), !theirs, () -> {
                theirs = false;
                update();
            });
            radio(AstraStrings.t("Сообщения собеседника", "Their Messages"), name(others), theirs, () -> {
                theirs = true;
                update();
            });
            String footer = theirs
                ? AstraStrings.t("Сообщения собеседника в этом чате показываются переведёнными на выбранный язык.", "The other side's messages in this chat are shown translated into this language.")
                : AstraStrings.t("Перед отправкой ваше сообщение переводится на выбранный язык, и в чат уходит перевод.", "Your message is translated into this language before it is sent, and the translation goes to the chat.");
            footer(footer + " " + AstraStrings.t("Только для чата «" + name + "».", "Only for the chat “" + name + "”."));
            header(AstraStrings.t("Язык", "Language"));
            radio(name(null), "", current == null, () -> pick(null));
            for (TranslateController.Language language : TranslateController.getLanguages()) {
                radio(language.displayName, "", language.code.equals(current), () -> pick(language.code));
            }
            footer("");
        }
    }
}
