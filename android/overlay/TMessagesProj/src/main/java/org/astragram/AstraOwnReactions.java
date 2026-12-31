package org.astragram;

import android.content.Context;
import android.content.SharedPreferences;

import org.telegram.messenger.ApplicationLoader;
import org.telegram.messenger.MessageObject;
import org.telegram.messenger.UserConfig;
import org.telegram.tgnet.TLRPC;
import org.telegram.ui.ActionBar.BaseFragment;
import org.telegram.ui.Stars.StarsController;
import org.telegram.ui.Stars.StarsIntroActivity;

import java.util.ArrayList;

/**
 * Paid reactions from AstraGram's own Stars. They never go to the server, and only this phone shows them. Telegram's
 * Stars always come first: with any of those a reaction is a real one.
 */
public class AstraOwnReactions {
    private static SharedPreferences prefs() {
        return ApplicationLoader.applicationContext.getSharedPreferences("astra_own_reactions", Context.MODE_PRIVATE);
    }

    private static String key(int account, long dialog, int id) {
        return UserConfig.getInstance(account).getClientUserId() + "_" + dialog + "_" + id;
    }

    /** Whether a paid reaction is given from the own Stars: there are some, and none of Telegram's. */
    public static boolean pays(int account) {
        StarsController stars = StarsController.getInstance(account);
        return AstraOwn.stars(account) > 0 && (AstraStudio.isStudio(account) || stars.balanceAvailable() && stars.getBalance(false) <= 0);
    }

    public static boolean lacks(int account, long stars) {
        return AstraOwn.stars(account) < stars;
    }

    public static void need(BaseFragment from, long stars, String name, Runnable then) {
        AstraStars.need(from, stars, StarsIntroActivity.StarsNeededSheet.TYPE_REACTIONS, name, then);
    }

    /** The reaction is already drawn on the message; false when there are not that many Stars any more. */
    public static boolean give(int account, MessageObject message, long amount, long peer) {
        if (amount <= 0 || !AstraOwn.takeStars(account, amount)) {
            return false;
        }
        AstraOwn.noteStars(account, "reaction", amount, 0, null);
        String key = key(account, message.getDialogId(), message.getId());
        long given = count(prefs().getString(key, null));
        prefs().edit().putString(key, given + amount + " " + peer).apply();
        if (message.messageOwner.reactions != null) {
            message.messageOwner.reactions.astraOwn += amount;
        }
        return true;
    }

    private static int count(String kept) {
        return kept == null ? 0 : Integer.parseInt(kept.split(" ")[0]);
    }

    /** Puts the own Stars on the message once more: the server and the storage know nothing of them. */
    public static void put(int account, TLRPC.Message message) {
        if (message == null || message.id <= 0 || message.reactions != null && message.reactions.astraOwn != 0) {
            return;
        }
        String kept = prefs().getString(key(account, MessageObject.getDialogId(message), message.id), null);
        if (kept == null) {
            return;
        }
        if (message.reactions == null) {
            message.reactions = new TLRPC.TL_messageReactions();
            message.flags |= 1048576;
        }
        MessageObject.addPaidReactions(account, message.reactions, count(kept), Long.parseLong(kept.split(" ")[1]), true);
        message.reactions.astraOwn = count(kept);
    }

    /** The reactions as the storage gets them. */
    public static TLRPC.TL_messageReactions without(TLRPC.TL_messageReactions from) {
        TLRPC.TL_messageReactions result = new TLRPC.TL_messageReactions();
        result.min = from.min;
        result.can_see_list = from.can_see_list;
        result.reactions_as_tags = from.reactions_as_tags;
        result.recent_reactions = from.recent_reactions;
        result.flags = from.flags;
        boolean chosen = false;
        for (TLRPC.MessageReactor each : new ArrayList<>(from.top_reactors)) {
            if (!each.my) {
                result.top_reactors.add(each);
            } else if (each.count > from.astraOwn) {
                TLRPC.TL_messageReactor copy = new TLRPC.TL_messageReactor();
                copy.flags = each.flags;
                copy.top = each.top;
                copy.my = chosen = true;
                copy.anonymous = each.anonymous;
                copy.peer_id = each.peer_id;
                copy.count = each.count - from.astraOwn;
                result.top_reactors.add(copy);
            }
        }
        for (TLRPC.ReactionCount each : new ArrayList<>(from.results)) {
            if (!(each.reaction instanceof TLRPC.TL_reactionPaid)) {
                result.results.add(each);
            } else if (each.count > from.astraOwn) {
                TLRPC.TL_reactionCount copy = new TLRPC.TL_reactionCount();
                copy.reaction = each.reaction;
                copy.count = each.count - from.astraOwn;
                copy.chosen = chosen;
                copy.chosen_order = each.chosen_order;
                copy.flags = chosen ? each.flags : each.flags & ~1;
                result.results.add(copy);
            }
        }
        return result;
    }
}
