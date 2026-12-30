package org.astragram;

import org.json.JSONArray;
import org.json.JSONObject;
import org.telegram.ui.ActionBar.BaseFragment;


/** The AstraGram Plus subscription: the server decides who has it and gives out the looks. */
public class AstraPlus {

    static JSONObject look(int account, long user) {
        JSONObject look = AstraOwn.others(account, "plus").optJSONObject("" + user);
        return look == null || look.length() == 0 ? null : look;
    }

    static boolean isOffered(int account) {
        return AstraBot.prefs().getBoolean("plusOffered" + AstraBot.userId(account), false);
    }

    /** Whether the account had Plus running now when the server was last asked: it may wear nothing. */
    static boolean isActive(int account) {
        return AstraBot.prefs().getLong("plusUntil" + AstraBot.userId(account), 0) > System.currentTimeMillis() / 1000;
    }

    static void addTo(int account, JSONObject body) {
    }

    static void store(int account, JSONObject answer, long[] asked) {
        long[] withSelf = java.util.Arrays.copyOf(asked, asked.length + 1);
        withSelf[asked.length] = AstraBot.userId(account);
        AstraOwn.storeOthers(account, "plus", answer.optJSONObject("plus"), withSelf);
        JSONArray first = answer.optJSONArray("first");
        if (first != null) {
            JSONObject map = new JSONObject();
            for (int i = 0; i < first.length(); i++) {
                try {
                    map.put("" + first.optLong(i), true);
                } catch (Exception ignore) {
                }
            }
            AstraOwn.storeOthers(account, "first", map, withSelf);
        }
        if (answer.has("plusOffered")) {
            AstraBot.prefs().edit().putBoolean("plusOffered" + AstraBot.userId(account), answer.optBoolean("plusOffered")).apply();
        }
    }

    static void require(BaseFragment fragment, CharSequence title, CharSequence text, Runnable action) {
        action.run();
    }
}
