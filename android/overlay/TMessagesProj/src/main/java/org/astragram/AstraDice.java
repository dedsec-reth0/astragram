package org.astragram;

import android.content.Context;
import android.content.SharedPreferences;

import org.json.JSONArray;
import org.json.JSONObject;
import org.telegram.messenger.AndroidUtilities;
import org.telegram.messenger.ApplicationLoader;
import org.telegram.messenger.MessageObject;
import org.telegram.messenger.MessagesController;
import org.telegram.messenger.SendMessagesHelper;
import org.telegram.messenger.UserConfig;
import org.telegram.tgnet.ConnectionsManager;
import org.telegram.tgnet.TLRPC;
import org.telegram.tlgen.*;
import org.telegram.ui.ActionBar.BaseFragment;
import org.telegram.ui.Stars.StarsController;

import java.util.ArrayList;

/** Play Gram on a dice. The dice is an ordinary one for Telegram and for the others; the stake is this device's. */
public class AstraDice {
    /** What a stake brings for 1 to 6 and for the third six in a row, in thousandths: Telegram's own numbers. */
    private static final int[] RETURNS = {0, 300, 600, 1300, 1600, 2000, 20000};
    private static final byte[] OWN = {0x41};

    private static SharedPreferences prefs() {
        return ApplicationLoader.applicationContext.getSharedPreferences("astragram_dice", Context.MODE_PRIVATE);
    }

    /** The account has play Gram, and no real one: a real game stays Telegram's. */
    public static boolean isOwn(int account) {
        if (AstraOwn.number(account, "wallet") <= 0) {
            return false;
        }
        StarsController real = StarsController.getInstance(account, true);
        return !(MessagesController.getInstance(account).stakeDiceInfo instanceof TLGen_messages_EmojiGameInfo_emojiGameDiceInfo) || !real.getBalance().positive();
    }

    /** Runs {@code then} when it is known whether the account has real TON: before that a play stake could go as a real one. */
    public static void whenKnown(int account, Runnable then) {
        StarsController real = StarsController.getInstance(account, true);
        if (real.balanceAvailable() || AstraOwn.number(account, "wallet") <= 0 || !(MessagesController.getInstance(account).stakeDiceInfo instanceof TLGen_messages_EmojiGameInfo_emojiGameDiceInfo)) {
            then.run();
        } else {
            real.getBalance(false, then, true);
        }
    }

    private static class Flying {
        final int account;
        final TLRPC.Message message;
        final long stake;

        Flying(int account, TLRPC.Message message, long stake) {
            this.account = account;
            this.message = message;
            this.stake = stake;
        }
    }

    /** Dice whose stake is not taken yet: the server has not rolled them. */
    private static final ArrayList<Flying> flying = new ArrayList<>();

    /** The balance without the stakes on their way. */
    private static long free(int account) {
        long left = AstraOwn.number(account, "wallet");
        for (int i = flying.size() - 1; i >= 0; i--) {
            Flying each = flying.get(i);
            if (each.message.send_state != MessageObject.MESSAGE_SEND_STATE_SENDING) {
                flying.remove(i);
            } else if (each.account == account && SendMessagesHelper.getInstance(account).isSendingMessage(each.message.id)) {
                left -= each.stake;
            }
        }
        // AstraGram itself puts a message off for some seconds.
        JSONArray list = pending(account);
        int now = ConnectionsManager.getInstance(account).getCurrentTime();
        for (int i = 0; i < list.length(); i++) {
            JSONObject each = list.optJSONObject(i);
            if (each != null && Math.abs(each.optInt("date") - now) < 120) {
                left -= each.optLong("stake");
            }
        }
        return Math.max(0, left);
    }

    public static void topUp() {
        BaseFragment fragment = org.telegram.ui.LaunchActivity.getSafeLastFragment();
        if (fragment != null && fragment.getParentActivity() != null) {
            AstraMoney.topUpGram(fragment);
        }
    }

    public static TLGen_messages_EmojiGameInfo info(int account, boolean own) {
        if (!own) {
            return MessagesController.getInstance(account).stakeDiceInfo;
        }
        String user = "" + UserConfig.getInstance(account).getClientUserId();
        TLGen_messages_EmojiGameInfo_emojiGameDiceInfo info = new TLGen_messages_EmojiGameInfo_emojiGameDiceInfo();
        info.game_hash = "";
        info.prev_stake = Math.min(prefs().getLong(user + "_stake", 0), free(account));
        info.current_streak = prefs().getInt(user + "_sixes", 0);
        for (int each : RETURNS) {
            info.params.add(each);
        }
        return info;
    }

    /** Whether the balance has the stake; when not, offers to add some. */
    public static boolean covers(int account, long stake) {
        long free = free(account);
        if (free >= stake) {
            return true;
        }
        BaseFragment fragment = org.telegram.ui.LaunchActivity.getSafeLastFragment();
        if (fragment != null) {
            AstraUI.confirm(fragment.getParentActivity(), AstraStrings.t("Не хватает Gram", "Not Enough Gram"), AstraStrings.t("На балансе " + AstraOwn.grams(free) + " Gram.", "The balance has " + AstraOwn.grams(free) + " Gram."),
                AstraStrings.moneyTopUp(), false, () -> AstraMoney.topUpGram(fragment));
        }
        return false;
    }

    public static TLGen_messages_EmojiGameOutcome rolling(int account, TLRPC.Message message, long stake) {
        AndroidUtilities.runOnUIThread(() -> flying.add(new Flying(account, message, stake)));
        return rolling(stake);
    }

    private static TLGen_messages_EmojiGameOutcome rolling(long stake) {
        TLGen_messages_EmojiGameOutcome outcome = new TLGen_messages_EmojiGameOutcome();
        outcome.seed = OWN;
        outcome.stake_ton_amount = stake;
        return outcome;
    }

    private static boolean isOwn(TLRPC.MessageMedia media) {
        TLGen_messages_EmojiGameOutcome outcome = media instanceof TLRPC.TL_messageMediaDice ? ((TLRPC.TL_messageMediaDice) media).game_outcome : null;
        return outcome != null && outcome.seed != null && outcome.seed.length == 1 && outcome.seed[0] == OWN[0];
    }

    private static String key(int account, TLRPC.Message message) {
        return UserConfig.getInstance(account).getClientUserId() + "_" + (message.peer_id == null || message.peer_id.channel_id == 0 ? 0 : message.peer_id.channel_id) + "_" + message.id;
    }

    /** The server rolled the dice: the stake is counted, once. */
    public static void sent(int account, TLRPC.Message local, TLRPC.Message sent) {
        if (local == null || sent == null || !isOwn(local.media) || !(sent.media instanceof TLRPC.TL_messageMediaDice)) {
            return;
        }
        TLRPC.TL_messageMediaDice dice = (TLRPC.TL_messageMediaDice) sent.media;
        long stake = ((TLRPC.TL_messageMediaDice) local.media).game_outcome.stake_ton_amount;
        if (dice.value == 0) {
            // It waits in the schedule: the roll comes with the message the server sends from there.
            JSONArray list = pending(account);
            list.put(AstraBot.json("dialog", MessageObject.getDialogId(sent), "emoji", dice.emoticon, "date", sent.date, "from", ConnectionsManager.getInstance(account).getCurrentTime(), "stake", stake));
            while (list.length() > 30) {
                list.remove(0);
            }
            store(account, list);
            return;
        }
        count(account, sent, dice, stake);
    }

    private static JSONArray pending(int account) {
        try {
            return new JSONArray(prefs().getString(UserConfig.getInstance(account).getClientUserId() + "_pending", "[]"));
        } catch (Exception e) {
            return new JSONArray();
        }
    }

    private static void store(int account, JSONArray list) {
        prefs().edit().putString(UserConfig.getInstance(account).getClientUserId() + "_pending", list.toString()).apply();
    }

    /** New messages: a dice of the account that came from the schedule gets the stake it was scheduled with. */
    public static void arrived(int account, long dialogId, ArrayList<MessageObject> messages) {
        for (int i = 0; i < messages.size(); i++) {
            TLRPC.Message message = messages.get(i).messageOwner;
            if (message == null || !message.out || message.id <= 0 || !(message.media instanceof TLRPC.TL_messageMediaDice) || message.fwd_from != null) {
                continue;
            }
            TLRPC.TL_messageMediaDice dice = (TLRPC.TL_messageMediaDice) message.media;
            if (dice.value <= 0 || prefs().contains(key(account, message))) {
                continue;
            }
            JSONArray list = pending(account);
            int found = -1;
            for (int j = 0; j < list.length(); j++) {
                JSONObject each = list.optJSONObject(j);
                if (each != null && each.optLong("dialog") == dialogId && each.optString("emoji").equals(dice.emoticon) && message.date >= each.optInt("from") - 5 && message.date <= each.optInt("date") + 600
                    && (found < 0 || each.optInt("date") < list.optJSONObject(found).optInt("date"))) {
                    found = j;
                }
            }
            if (found >= 0) {
                long stake = list.optJSONObject(found).optLong("stake");
                list.remove(found);
                store(account, list);
                count(account, message, dice, stake);
            }
        }
    }

    /** The own values were reset: the last stake and the sixes too. What was rolled keeps its outcome. */
    static void reset(int account) {
        String user = "" + UserConfig.getInstance(account).getClientUserId();
        prefs().edit().remove(user + "_stake").remove(user + "_sixes").apply();
    }

    private static void count(int account, TLRPC.Message sent, TLRPC.TL_messageMediaDice dice, long stake) {
        String key = key(account, sent);
        if (dice.value < 1 || dice.value > 6 || prefs().contains(key) || !AstraOwn.takeGram(account, stake)) {
            return;
        }
        String user = "" + UserConfig.getInstance(account).getClientUserId();
        int sixes = prefs().getLong(user + "_stake", 0) == stake ? prefs().getInt(user + "_sixes", 0) : 0;
        int returned = RETURNS[dice.value - 1];
        sixes = dice.value == 6 ? sixes + 1 : 0;
        if (sixes >= 3) {
            returned = RETURNS[6];
            sixes = 0;
        }
        long payout = stake / 1000 * returned + stake % 1000 * returned / 1000;
        prefs().edit().putString(key, stake + " " + payout).putLong(user + "_stake", stake).putInt(user + "_sixes", sixes).apply();
        AstraOwn.noteGram(account, "sent", stake, 0, true);
        if (payout > 0) {
            AstraOwn.set(account, "wallet", AstraOwn.add(AstraOwn.number(account, "wallet"), payout));
            AstraOwn.noteGram(account, "received", payout, 0, true);
        }
        AstraGifts.sendProfile(account);
    }

    /** The game of a dice, Telegram's or this device's. */
    public static TLGen_messages_EmojiGameOutcome outcome(int account, TLRPC.Message message, TLRPC.TL_messageMediaDice media) {
        if (message == null || !message.out || media.game_outcome != null && !isOwn(media)) {
            return media.game_outcome;
        }
        String saved = prefs().getString(key(account, message), null);
        if (saved == null) {
            return media.game_outcome;
        }
        String[] parts = saved.split(" ");
        TLGen_messages_EmojiGameOutcome outcome = rolling(Long.parseLong(parts[0]));
        outcome.ton_amount = Long.parseLong(parts[1]);
        return outcome;
    }
}
