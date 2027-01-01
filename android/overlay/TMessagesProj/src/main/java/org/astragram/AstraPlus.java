package org.astragram;

import org.json.JSONArray;
import org.json.JSONException;
import org.json.JSONObject;
import org.telegram.messenger.AndroidUtilities;
import org.telegram.messenger.MessagesController;
import org.telegram.tgnet.TLRPC;
import org.telegram.tlgen.*;
import org.telegram.ui.ActionBar.BaseFragment;

/** The AstraGram Plus subscription: the server decides who has it and gives out the looks. */
public class AstraPlus {
    static final int MAX_NUMBER = 999999;

    /** name, badge, frame, background, tint, media, effect, layout, number. */
    static JSONObject look(int account, long user) {
        JSONObject look = AstraOwn.others(account, "plus").optJSONObject("" + user);
        return look == null || look.length() == 0 ? null : look;
    }

    static boolean isFirst(int account, long user) {
        return AstraOwn.others(account, "first").has("" + user);
    }

    static boolean isOffered(int account) {
        return AstraBot.prefs().getBoolean("plusOffered" + AstraBot.userId(account), false);
    }

    /** Whether the account had Plus running now when the server was last asked: it may wear nothing. */
    static boolean isActive(int account) {
        return AstraBot.prefs().getLong("plusUntil" + AstraBot.userId(account), 0) > System.currentTimeMillis() / 1000;
    }

    /** Grows when the own look is saved: an answer asked for before that has the older one. */
    static int revision;

    /** What a profile and a name show: nothing beside Telegram's warning of a scam or a fake. */
    static JSONObject shownLook(int account, long user) {
        return isBlamed(account, user) ? null : look(account, user);
    }

    static boolean isBlamed(int account, long user) {
        TLGen_User person = MessagesController.getInstance(account).getUser(user);
        return person != null && (person.scam || person.fake);
    }

    /** `asRevision` is the revision at the time of asking. */
    static void store(int account, JSONObject answer, long[] asked, int asRevision) {
        long[] withSelf = java.util.Arrays.copyOf(asked, asked.length + 1);
        withSelf[asked.length] = AstraBot.userId(account);
        AstraOwn.storeOthers(account, "plus", answer.optJSONObject("plus"), asRevision == revision ? withSelf : asked);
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
            String key = "plusOffered" + AstraBot.userId(account);
            if (AstraBot.prefs().getBoolean(key, false) != answer.optBoolean("plusOffered")) {
                AstraBot.prefs().edit().putBoolean(key, answer.optBoolean("plusOffered")).apply();
                AstraGifts.changed();
            }
        }
    }

    /** The status of an emoji whose colours are those of a Plus background: the profile takes its own from it. */
    public static TLRPC.TL_emojiStatusCollectible profileColors(int account, long user) {
        int[] colors = AstraPlusArt.background(shownLook(account, user));
        if (colors == null) {
            return null;
        }
        TLRPC.TL_emojiStatusCollectible status = new TLRPC.TL_emojiStatusCollectible();
        status.center_color = colors[0];
        status.edge_color = colors[1];
        status.pattern_color = AstraPlusArt.scaled(colors[0], 1.5) | 0xff000000;
        status.text_color = 0xffffffff;
        return status;
    }

    // The server.

    interface StateCallback {
        /** {@code state} is null unless the answer is one; {@code object} is whatever came. */
        void run(State state, JSONObject object, int status);
    }

    /** What the server says of the account's subscription. */
    static class State {
        final JSONObject object;
        final boolean isOnSale, isActive, isForever, renews, isPaidAhead, isRefundOfGift;
        final int month, year, yearLater, early, refund;
        final long until, nextPayment, giftsPaidFrom;

        private State(JSONObject object, JSONObject prices) {
            this.object = object;
            isOnSale = object.optBoolean("sales");
            isActive = object.optBoolean("active");
            isForever = object.optBoolean("forever");
            renews = object.optBoolean("renews");
            isPaidAhead = object.optBoolean("paidAhead");
            isRefundOfGift = object.optBoolean("refundIsGift");
            month = prices.optInt("month");
            year = prices.optInt("year");
            yearLater = prices.optInt("yearLater");
            early = prices.optInt("yearEarly");
            refund = object.optInt("refund");
            until = object.optLong("until");
            nextPayment = object.optLong("nextPayment");
            giftsPaidFrom = object.optLong("giftsPaidFrom");
        }

        static State of(JSONObject object) {
            JSONObject prices = object == null ? null : object.optJSONObject("prices");
            return prices == null || prices.optInt("month") <= 0 || prices.optInt("year") <= 0 ? null : new State(object, prices);
        }

        boolean canBuyYear() {
            return isOnSale && !isForever && !isPaidAhead;
        }

        /** A month that does not renew can be bought again; one that does renews by itself. */
        boolean canBuyMonth() {
            return canBuyYear() && !renews;
        }

        JSONObject look() {
            JSONObject look = AstraPlusArt.copy(object.optJSONObject("look"));
            try {
                if (object.optLong("number") > 0) {
                    look.put("number", object.optLong("number"));
                }
            } catch (JSONException ignore) {
            }
            return look;
        }
    }

    static void request(int account, JSONObject body, StateCallback callback) {
        String token = AstraBot.token(AstraBot.userId(account));
        if (!AstraBot.isAvailable() || token == null || AstraBot.isTest(account)) {
            callback.run(null, null, 0);
            return;
        }
        AstraBot.call("/api/plus", token, body, true, (object, status) -> {
            State state = status == 200 ? State.of(object) : null;
            if (state != null && !body.has("giftTo") && !body.has("gifted")) {
                apply(account, state);
            }
            callback.run(state, object, status);
        });
    }

    static void apply(int account, State state) {
        revision++;
        long user = AstraBot.userId(account);
        // Plus for good is asked about again in a month, as everything else the server may change.
        long until = !state.isActive ? 0 : state.isForever ? System.currentTimeMillis() / 1000 + 30 * 86400 : state.until;
        AstraBot.prefs().edit().putLong("plusUntil" + user, until).putBoolean("plusOffered" + user, state.isOnSale || state.isActive).putBoolean("plusRenews" + user, state.isActive && state.renews).apply();
        AstraOwn.storeOthers(account, "plus", state.isActive ? AstraBot.json("" + user, state.look()) : new JSONObject(), new long[]{user});
    }

    /** Runs `action` for an account with Plus. Without it says what the feature is and offers Plus. */
    static void require(BaseFragment fragment, CharSequence title, CharSequence text, Runnable action) {
        int account = fragment.getCurrentAccount();
        if (isActive(account) || AstraStudio.isStudio(account)) {
            action.run();
            return;
        }
        Runnable offer = () -> AstraUI.confirm(fragment.getParentActivity(), title, text, AstraStrings.plusOpen(), false, () -> fragment.presentFragment(new AstraPlusPage()));
        if (!AstraBot.isLinked(account)) {
            offer.run();
            return;
        }
        request(account, new JSONObject(), (state, object, status) -> {
            if (state != null && state.isActive) {
                action.run();
            } else if (state != null || status == 401) {
                offer.run();
            } else {
                AstraUI.toast(fragment, AstraStrings.plusFailed());
            }
        });
    }

    /** For the question before disconnecting from the server: a monthly Plus goes on being charged. Empty without one. */
    static String staysNote() {
        for (int account = 0; account < org.telegram.messenger.UserConfig.MAX_ACCOUNT_COUNT; account++) {
            String key = "plusRenews" + AstraBot.userId(account);
            if (AstraBot.isLinked(account) && AstraBot.prefs().getBoolean(key, isActive(account) && !AstraBot.prefs().contains(key))) {
                return "\n\n" + AstraStrings.t("Plus останется. Если он помесячный, списания продолжатся: отключить их можно в приложении бота @" + AstraBot.username() + " или в Telegram → Мои звёзды.",
                    "Plus stays. If it is monthly, it keeps renewing: turn that off in the app of the bot @" + AstraBot.username() + " or in Telegram → My Stars.");
            }
        }
        return "";
    }

    /** Connects the account after its user agreed, then runs `then`. */
    static void connect(BaseFragment fragment, Runnable then) {
        int account = fragment.getCurrentAccount();
        AstraUI.confirm(fragment.getParentActivity(), AstraStrings.moneyConnectTitle(), AstraStrings.t(
            "Plus работает через сервер AstraGram, бота @" + AstraBot.username() + " (без сообщений в его чат). Сервер получит ваш Telegram ID, имя и username.",
            "Plus runs on the AstraGram server, the bot @" + AstraBot.username() + " (with no message in its chat). The server gets your Telegram ID, name and username."), AstraStrings.moneyConnect(), false, () -> {
            AstraConfig.set("serverConnection", true);
            AstraBot.link(account, ok -> {
                if (!ok) {
                    AstraBot.tellNotLinked(fragment, AstraStrings.plusFailed());
                    return;
                }
                // The server may take a moment to know the new token.
                AndroidUtilities.runOnUIThread(then, 2000);
            });
        });
    }
}
