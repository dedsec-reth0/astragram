package org.astragram;

import android.text.TextUtils;

import org.json.JSONArray;
import org.json.JSONObject;
import org.telegram.messenger.AndroidUtilities;
import org.telegram.messenger.FileLog;
import org.telegram.messenger.MessageObject;
import org.telegram.messenger.MessagesController;
import org.telegram.messenger.NotificationCenter;
import org.telegram.messenger.SendMessagesHelper;
import org.telegram.messenger.UserConfig;
import org.telegram.tgnet.TLRPC;
import org.telegram.tgnet.tl.TL_stars;
import org.telegram.tgnet.tl.TL_wallet;
import org.telegram.tlgen.*;
import org.telegram.ui.ActionBar.BaseFragment;

import java.util.ArrayList;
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
    /** As long as a comment of a transfer gets. */
    public static final int MAX_COMMENT = 120;
    private static final HashSet<String> asked = new HashSet<>();
    /** Per account. 1: the question is about to go, 2: it went, less than 15 seconds ago. */
    private static final int[] checking = new int[UserConfig.MAX_ACCOUNT_COUNT];
    private static final boolean[] missed = new boolean[UserConfig.MAX_ACCOUNT_COUNT];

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
        send(account, to, giftText(account, gift, caption));
    }

    static String giftText(int account, long gift, String caption) {
        TL_stars.StarGift item = AstraGiftCatalog.gift(account, gift);
        String title = item == null ? AstraStrings.t("подарок", "gift") : item.title;
        String mark = GIFT + hidden(gift) + GIFT;
        String text = AstraStrings.t("🎁 Дарю тебе «" + title + "» в AstraGram" + mark + "\nПодарок виден в профиле в AstraGram", "🎁 A gift for you in AstraGram: \"" + title + "\"" + mark + "\nThe gift shows on the profile in AstraGram");
        return TextUtils.isEmpty(caption) ? text : text + "\n\n" + caption;
    }

    /** A typed comment on one line, without the characters that carry the transfer; null when nothing is left. */
    public static String comment(String text) {
        String clean = text == null ? "" : text.replaceAll("[" + GRAM + DIGITS + "]", "").replaceAll("\\s+", " ").trim();
        if (clean.codePointCount(0, clean.length()) > MAX_COMMENT) {
            clean = clean.substring(0, clean.offsetByCodePoints(0, MAX_COMMENT)).trim();
        }
        return clean.isEmpty() ? null : clean;
    }

    /** The comment a transfer's message carries: what follows the fourth mark. */
    private static String commentOf(String text) {
        int marks = 0;
        int end = 0;
        for (int i = text.indexOf(GRAM); i >= 0; i = text.indexOf(GRAM, end)) {
            marks++;
            end = i + GRAM.length();
        }
        return marks == 4 ? comment(text.substring(end)) : null;
    }

    static void sendGram(int account, long to, long id, long amount, String comment) {
        String note = comment(comment);
        String tail = note == null ? "" : GRAM + "\n\n" + note;
        String mark = GRAM + hidden(id) + GRAM + hidden(amount) + GRAM;
        send(account, to, AstraStrings.t("💎 Перевод " + AstraOwn.grams(amount) + " Gram в AstraGram" + mark + "\nЭто игровые Gram из AstraGram, не деньги" + tail,
            "💎 " + AstraOwn.grams(amount) + " Gram sent in AstraGram" + mark + "\nThis is play Gram from AstraGram, not money" + tail));
    }

    /** What the messages of a gift, a transfer look like; null for an ordinary message. Asks the server about new ones. */
    public static class Card {
        public long gift;
        public long gram;
        public String caption = "";
    }

    public static Card card(int account, TLRPC.Message message) {
        if (message == null || message.message == null || message.message.length() < 8 || !(message.media == null || message.media instanceof TLRPC.TL_messageMediaEmpty)
            || message.fwd_from != null || !(message.peer_id instanceof TLGen_Peer_peerUser)) {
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
            if (AstraGiftCatalog.gift(account, card.gift) == null) {
                ask(account, message);
                return null;
            }
            return card;
        }
        card.gram = gram[1];
        String comment = commentOf(message.message);
        card.caption = comment == null ? "" : comment;
        if (from != own) {
            JSONObject transfer = transfer(account, gram[0], from);
            if (transfer == null) {
                ask(account, message);
                return null;
            }
            card.gram = AstraBot.big(transfer, "amount");
        }
        return card.gram > 0 && MessageObject.getDialogId(message) != own ? card : null;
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
        String key = account + "_" + MessageObject.getDialogId(message) + "_" + message.id;
        AndroidUtilities.runOnUIThread(() -> {
            if (!asked.add(key)) {
                return;
            }
            waiting.add(new Waiting(account, message));
            missed[account] |= checking[account] == 2;
            check(account);
        });
    }

    private static void check(int account) {
        if (checking[account] != 0) {
            return;
        }
        checking[account] = 1;
        AndroidUtilities.runOnUIThread(() -> {
            checking[account] = 2;
            AstraGifts.request(account, new JSONObject(), new long[0], (object, status) -> {});
        }, 1000);
        AndroidUtilities.runOnUIThread(() -> {
            checking[account] = 0;
            if (missed[account]) {
                missed[account] = false;
                check(account);
            }
        }, 15000);
    }

    static boolean isWaiting(int account) {
        for (int i = 0; i < waiting.size(); i++) {
            if (waiting.get(i).account == account) {
                return true;
            }
        }
        return false;
    }

    private static class Waiting {
        final int account;
        final TLRPC.Message message;

        Waiting(int account, TLRPC.Message message) {
            this.account = account;
            this.message = message;
        }
    }

    /** The messages the server has not confirmed yet; an open chat draws them again as cards when it does. */
    private static final ArrayList<Waiting> waiting = new ArrayList<>();

    static void confirmedChanged(int account) {
        for (int i = waiting.size() - 1; i >= 0; i--) {
            Waiting each = waiting.get(i);
            if (each.account == account && card(account, each.message) != null) {
                waiting.remove(i);
                ArrayList<MessageObject> cards = new ArrayList<>();
                cards.add(new MessageObject(account, each.message, true, true));
                NotificationCenter.getInstance(account).postNotificationName(NotificationCenter.replaceMessagesObjects, MessageObject.getDialogId(each.message), cards);
            }
        }
        NotificationCenter.getInstance(account).postNotificationName(NotificationCenter.updateInterfaces, MessagesController.UPDATE_MASK_NAME);
    }

    // The cards are Telegram's own: the message keeps its text and gets the action Telegram draws. The action is not stored,
    // since a text message has none in the database.

    /** The address on the card of a play Gram transfer: no wallet has it. */
    public static final String ADDRESS = "AstraGram";

    private static class GramAction extends TLGen_MessageAction_messageActionGramTransfer {
    }

    private static class GiftAction extends TLGen_MessageAction_messageActionStarGift {
    }

    public static boolean isCard(TLRPC.Message message) {
        return message != null && (message.action instanceof GramAction || message.action instanceof GiftAction);
    }

    public static boolean isGramCard(TLRPC.Message message) {
        return message != null && message.action instanceof GramAction;
    }

    public static boolean isGiftCard(TLRPC.Message message) {
        return message != null && message.action instanceof GiftAction;
    }

    public static void restore(int account, TLRPC.Message message) {
        if (!(message instanceof TLRPC.TL_message) || message.action != null && !isCard(message)) {
            return;
        }
        try {
            Card card = message.quick_reply_shortcut_id != 0 ? null : card(account, message);
            message.action = card == null ? null : card.gift != 0 ? giftAction(account, card) : gramAction(card);
        } catch (Throwable e) { // the message shows as the text it is
            FileLog.e(e);
            message.action = null;
        }
    }

    private static TLGen_MessageAction gramAction(Card card) {
        GramAction action = new GramAction();
        action.amount = card.gram;
        action.peer_address = ADDRESS;
        action.transaction_id = "";
        action.comment = card.caption.isEmpty() ? null : card.caption;
        return action;
    }

    private static TLGen_MessageAction giftAction(int account, Card card) {
        GiftAction action = new GiftAction();
        action.gift = AstraGiftCatalog.gift(account, card.gift);
        action.saved = true;
        action.message = new TLRPC.TL_textWithEntities();
        String note = AstraStrings.t("Подарок AstraGram: он уже в профиле, его видят пользователи AstraGram", "An AstraGram gift: it is on the profile already, and AstraGram users see it");
        action.message.text = card.caption.isEmpty() ? note : card.caption + "\n\n" + note;
        return action;
    }

    /** The line above the card, in place of Telegram's. */
    public static CharSequence serviceText(MessageObject message) {
        if (isGiftCard(message.messageOwner)) {
            return AstraStrings.t("🎁 Подарок в AstraGram", "🎁 A gift in AstraGram");
        }
        String amount = AstraOwn.grams(message.messageOwner.action.amount) + " Gram";
        TLGen_User user = MessagesController.getInstance(message.currentAccount).getUser(message.getDialogId());
        String name = user == null ? AstraOwn.userName(message.currentAccount, message.getDialogId()) : "un1";
        String text = message.isOutOwner() ? AstraStrings.t("Вы отправили " + amount + " в AstraGram. Получатель: " + name, "You sent " + amount + " to " + name + " in AstraGram")
            : AstraStrings.t(name + ": вам " + amount + " в AstraGram. Это игровые Gram", name + " sent you " + amount + " in AstraGram. This is play Gram");
        // A tap on the name opens the profile, as in Telegram's lines.
        return user == null ? text : MessageObject.replaceWithLink(text, "un1", user);
    }

    /** The message in the list of chats and in a notification. */
    public static String preview(MessageObject message) {
        if (isGiftCard(message.messageOwner)) {
            return serviceText(message).toString();
        }
        String comment = message.messageOwner.action instanceof TLGen_MessageAction_messageActionGramTransfer ? ((TLGen_MessageAction_messageActionGramTransfer) message.messageOwner.action).comment : null;
        return AstraStrings.t("💎 Перевод " + AstraOwn.grams(message.messageOwner.action.amount) + " игровых Gram", "💎 " + AstraOwn.grams(message.messageOwner.action.amount) + " play Gram") + (comment == null ? "" : ": " + comment);
    }

    /** The transfer's receipt. */
    public static TL_wallet.walletTransaction receipt(MessageObject message) {
        TLGen_MessageAction_messageActionGramTransfer action = (TLGen_MessageAction_messageActionGramTransfer) message.messageOwner.action;
        boolean out = message.isOutOwner();
        TL_wallet.walletTransaction result = new TL_wallet.walletTransaction();
        result.id = AstraWallet.PREFIX + message.messageOwner.date + ":message:" + message.getId();
        result.incoming = !out;
        result.amount = out ? -action.amount : action.amount;
        result.date = message.messageOwner.date;
        result.comment = action.comment;
        result.failed = message.isSendError();
        TL_wallet.walletTransactionPeerUser peer = new TL_wallet.walletTransactionPeerUser();
        peer.user_id = message.getDialogId();
        result.peer = peer;
        return result;
    }

    /** A tap on the card of a gift: the gift itself, or the profile it is on. */
    public static void openGift(BaseFragment from, MessageObject message) {
        if (from == null || !isGiftCard(message.messageOwner)) {
            return;
        }
        int account = message.currentAccount;
        long self = UserConfig.getInstance(account).getClientUserId();
        boolean out = message.isOutOwner();
        long owner = out ? message.getDialogId() : self;
        long giver = out ? self : message.getDialogId();
        long gift = ((GiftAction) message.messageOwner.action).gift.id;
        AstraGifts.Entry found = null;
        for (AstraGifts.Entry entry : AstraGifts.entries(account, owner)) {
            if (entry.gift == gift && (entry.from == giver || entry.anonymous)
                && (found == null || Math.abs(entry.date - message.messageOwner.date) < Math.abs(found.date - message.messageOwner.date))) {
                found = entry;
            }
        }
        if (found == null) {
            AstraUI.toast(from, AstraStrings.t("Этого подарка в профиле уже нет", "The gift is no longer on the profile"));
        } else {
            AstraGiftSheet.open(from, owner, found.ref());
        }
    }
}
