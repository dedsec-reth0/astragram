package org.astragram;

import android.content.Context;
import android.content.SharedPreferences;

import org.telegram.messenger.ApplicationLoader;
import org.telegram.messenger.MessagesController;
import org.telegram.messenger.UserConfig;
import org.telegram.tgnet.TLRPC;
import org.telegram.ui.ActionBar.BaseFragment;
import org.telegram.ui.Stars.StarsController;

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
        return !(MessagesController.getInstance(account).stakeDiceInfo instanceof TLRPC.TL_emojiGameDiceInfo) || !real.getBalance().positive();
    }

    public static TLRPC.EmojiGameInfo info(int account) {
        if (!isOwn(account)) {
            return MessagesController.getInstance(account).stakeDiceInfo;
        }
        String user = "" + UserConfig.getInstance(account).getClientUserId();
        TLRPC.TL_emojiGameDiceInfo info = new TLRPC.TL_emojiGameDiceInfo();
        info.game_hash = "";
        info.prev_stake = Math.min(prefs().getLong(user + "_stake", 0), AstraOwn.number(account, "wallet"));
        info.current_streak = prefs().getInt(user + "_sixes", 0);
        for (int each : RETURNS) {
            info.params.add(each);
        }
        return info;
    }

    /** Whether the balance has the stake; when not, offers to add some. */
    public static boolean covers(int account, long stake) {
        if (AstraOwn.number(account, "wallet") >= stake) {
            return true;
        }
        BaseFragment fragment = org.telegram.ui.LaunchActivity.getSafeLastFragment();
        if (fragment != null) {
            AstraUI.confirm(fragment.getParentActivity(), AstraStrings.t("Не хватает Gram", "Not Enough Gram"), AstraStrings.t("На балансе " + AstraOwn.grams(AstraOwn.number(account, "wallet")) + " Gram.", "The balance has " + AstraOwn.grams(AstraOwn.number(account, "wallet")) + " Gram."),
                AstraStrings.moneyTopUp(), false, () -> AstraMoney.topUpGram(fragment));
        }
        return false;
    }

    public static TLRPC.TL_messages_emojiGameOutcome rolling(long stake) {
        TLRPC.TL_messages_emojiGameOutcome outcome = new TLRPC.TL_messages_emojiGameOutcome();
        outcome.seed = OWN;
        outcome.stake_ton_amount = stake;
        return outcome;
    }

    private static boolean isOwn(TLRPC.MessageMedia media) {
        TLRPC.TL_messages_emojiGameOutcome outcome = media instanceof TLRPC.TL_messageMediaDice ? ((TLRPC.TL_messageMediaDice) media).game_outcome : null;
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
        String key = key(account, sent);
        long stake = ((TLRPC.TL_messageMediaDice) local.media).game_outcome.stake_ton_amount;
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
        long payout = stake / 1000 * returned;
        prefs().edit().putString(key, stake + " " + payout).putLong(user + "_stake", stake).putInt(user + "_sixes", sixes).apply();
        AstraOwn.noteGram(account, "sent", stake, 0, true);
        if (payout > 0) {
            AstraOwn.set(account, "wallet", AstraOwn.add(AstraOwn.number(account, "wallet"), payout));
            AstraOwn.noteGram(account, "received", payout, 0, true);
        }
        AstraGifts.sendProfile(account);
    }

    /** The game of a dice, Telegram's or this device's. */
    public static TLRPC.TL_messages_emojiGameOutcome outcome(int account, TLRPC.Message message, TLRPC.TL_messageMediaDice media) {
        if (message == null || !message.out || media.game_outcome != null && !isOwn(media)) {
            return media.game_outcome;
        }
        String saved = prefs().getString(key(account, message), null);
        if (saved == null) {
            return media.game_outcome;
        }
        String[] parts = saved.split(" ");
        TLRPC.TL_messages_emojiGameOutcome outcome = rolling(Long.parseLong(parts[0]));
        outcome.ton_amount = Long.parseLong(parts[1]);
        return outcome;
    }
}
