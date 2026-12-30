package org.astragram;

import android.text.TextUtils;

import org.json.JSONArray;
import org.json.JSONObject;
import org.telegram.messenger.AndroidUtilities;
import org.telegram.messenger.MessageObject;
import org.telegram.messenger.MessagesController;
import org.telegram.messenger.NotificationCenter;
import org.telegram.messenger.SendMessagesHelper;
import org.telegram.messenger.UserConfig;
import org.telegram.tgnet.TLRPC;
import org.telegram.tgnet.tl.TL_stars;

import java.util.HashSet;

/**
 * The chat message of an AstraGram gift or a play Gram transfer: a plain text with the numbers hidden in invisible
 * characters, the same as the iPhone app's. AstraGram draws it as a card; an incoming one only when the server says that
 * its author really sent it, since anyone can paste a text.
 */
public class AstraGiftMessages {
    private static final String GIFT = "\u2064\u2062\u2063";
    private static final String GRAM = "\u2063\u2062\u2064";
    private static final String DIGITS = "\u200B\u200C\u2060\u2061";
    private static final HashSet<String> asked = new HashSet<>();
    private static boolean checking;

    private static String hidden(long value) {
        StringBuilder result = new StringBuilder();
        do {
            result.insert(0, DIGITS.charAt((int) Long.remainderUnsigned(value, 4)));
            value = Long.divideUnsigned(value, 4);
        } while (value != 0);
        return result.toString();
    }

    /** The numbers between marks, or null. */
    private static long[] read(String text, String mark, int count) {
        int start = text == null ? -1 : text.indexOf(mark);
        while (start >= 0) {
            long[] result = new long[count];
            int position = start + mark.length();
            boolean ok = true;
            for (int n = 0; n < count && ok; n++) {
                int length = 0;
                while (position < text.length() && DIGITS.indexOf(text.charAt(position)) >= 0 && length <= 32) {
                    result[n] = result[n] * 4 + DIGITS.indexOf(text.charAt(position));
                    position++;
                    length++;
                }
                ok = length > 0 && length <= 32 && text.startsWith(mark, position);
                position += mark.length();
            }
            if (ok) {
                return result;
            }
            start = text.indexOf(mark, start + 1);
        }
        return null;
    }

    static void send(int account, long to, String text) {
        SendMessagesHelper.getInstance(account).sendMessage(SendMessagesHelper.SendMessageParams.of(text, to));
    }

    static void sendGift(int account, long to, long gift, String caption) {
        TL_stars.StarGift item = AstraGiftCatalog.gift(account, gift);
        String title = item == null ? AstraStrings.t("подарок", "gift") : item.title;
        String mark = GIFT + hidden(gift) + GIFT;
        String text = AstraStrings.t("🎁 Дарю тебе «" + title + "» в AstraGram" + mark + "\nПодарок виден в профиле в AstraGram", "🎁 A gift for you in AstraGram: \"" + title + "\"" + mark + "\nThe gift shows on the profile in AstraGram");
        send(account, to, TextUtils.isEmpty(caption) ? text : text + "\n\n" + caption);
    }

    static void sendGram(int account, long to, long id, long amount) {
        String mark = GRAM + hidden(id) + GRAM + hidden(amount) + GRAM;
        send(account, to, AstraStrings.t("💎 Перевод " + AstraOwn.grams(amount) + " Gram в AstraGram" + mark + "\nЭто игровые Gram из AstraGram, не деньги",
            "💎 " + AstraOwn.grams(amount) + " Gram sent in AstraGram" + mark + "\nThis is play Gram from AstraGram, not money"));
    }

    /** What the messages of a gift, a transfer look like; null for an ordinary message. Asks the server about new ones. */
    public static class Card {
        public long gift;
        public long gram;
        public String caption = "";
    }

    public static Card card(int account, TLRPC.Message message) {
        if (message == null || message.message == null || message.message.length() < 8 || !(message.media == null || message.media instanceof TLRPC.TL_messageMediaEmpty)
            || message.fwd_from != null || !(message.peer_id instanceof TLRPC.TL_peerUser)) {
            return null;
        }
        long[] gift = read(message.message, GIFT, 1);
        long[] gram = gift == null ? read(message.message, GRAM, 2) : null;
        if (gift == null && gram == null) {
            return null;
        }
        long from = MessageObject.getFromChatId(message);
        long own = UserConfig.getInstance(account).getClientUserId();
        Card card = new Card();
        if (gift != null) {
            card.gift = gift[0];
            int end = message.message.lastIndexOf(GIFT);
            int caption = message.message.indexOf("\n\n", end);
            card.caption = caption < 0 ? "" : message.message.substring(caption + 2).trim();
            if (from != own && !isGiven(account, from, gift[0])) {
                ask(account, message);
                return null;
            }
            return AstraGiftCatalog.gift(account, card.gift) == null ? null : card;
        }
        card.gram = gram[1];
        if (from != own) {
            JSONObject transfer = transfer(account, gram[0], from);
            if (transfer == null) {
                ask(account, message);
                return null;
            }
            card.gram = transfer.optLong("amount");
        }
        return card.gram > 0 && message.dialog_id != own ? card : null;
    }

    private static boolean isGiven(int account, long from, long gift) {
        for (AstraGifts.Entry entry : AstraGifts.entries(account, UserConfig.getInstance(account).getClientUserId())) {
            if (entry.gift == gift && entry.from == from) {
                return true;
            }
        }
        return false;
    }

    private static JSONObject transfer(int account, long id, long from) {
        JSONArray list = AstraOwn.incoming(account);
        for (int i = 0; i < list.length(); i++) {
            JSONObject item = list.optJSONObject(i);
            if (item != null && item.optLong("id") == id && item.optLong("from") == from) {
                return item;
            }
        }
        return null;
    }

    private static void ask(int account, TLRPC.Message message) {
        if (!AstraBot.isLinked(account)) {
            return;
        }
        String key = account + "_" + message.dialog_id + "_" + message.id;
        AndroidUtilities.runOnUIThread(() -> {
            if (!asked.add(key) || checking) {
                return;
            }
            checking = true;
            AndroidUtilities.runOnUIThread(() -> AstraGifts.request(account, new JSONObject(), new long[0], (object, status) -> {}), 1000);
            AndroidUtilities.runOnUIThread(() -> checking = false, 15000);
        });
    }

    static void confirmedChanged(int account) {
        NotificationCenter.getInstance(account).postNotificationName(NotificationCenter.updateInterfaces, MessagesController.UPDATE_MASK_NAME);
    }

    /** The card of the message, with the gift's animation; null when the message is not one. */
    public static CharSequence cardText(MessageObject message) {
        Card card = message.messageOwner == null || message.isQuickReply() ? null : card(message.currentAccount, message.messageOwner);
        if (card == null) {
            return null;
        }
        String text = cardText(message.currentAccount, card, message.isOutOwner(), AstraOwn.userName(message.currentAccount, message.getDialogId()));
        TL_stars.StarGift gift = card.gift == 0 ? null : AstraGiftCatalog.gift(message.currentAccount, card.gift);
        TLRPC.Document document = gift == null ? null : gift.getDocument();
        if (document == null || document.id == 0 || document.access_hash == 0) {
            return text;
        }
        android.text.SpannableStringBuilder result = new android.text.SpannableStringBuilder("🎁\n" + text.substring(text.indexOf(' ') + 1));
        android.graphics.Paint.FontMetricsInt metrics = new android.graphics.Paint.FontMetricsInt();
        metrics.ascent = metrics.top = -AndroidUtilities.dp(100);
        metrics.descent = metrics.bottom = AndroidUtilities.dp(12);
        result.setSpan(new org.telegram.ui.Components.AnimatedEmojiSpan(document, 1f, metrics), 0, 2, android.text.Spanned.SPAN_EXCLUSIVE_EXCLUSIVE);
        return result;
    }

    /** The text of the card in a chat. */
    public static String cardText(int account, Card card, boolean out, String name) {
        if (card.gift != 0) {
            TL_stars.StarGift gift = AstraGiftCatalog.gift(account, card.gift);
            String title = gift == null ? "" : gift.title;
            String note = AstraStrings.t("Подарок AstraGram: он уже в профиле, его видят пользователи AstraGram", "An AstraGram gift: it is on the profile already, and AstraGram users see it");
            return "🎁 " + title + (card.caption.isEmpty() ? "" : "\n" + card.caption) + "\n\n" + note;
        }
        String amount = AstraOwn.grams(card.gram) + " Gram";
        return "💎 " + (out ? AstraStrings.t("Вы отправили " + amount + " в AstraGram", "You sent " + amount + " in AstraGram")
            : AstraStrings.t(name + ": вам " + amount + " в AstraGram. Это игровые Gram", name + " sent you " + amount + " in AstraGram. This is play Gram"));
    }
}
