package org.astragram;

import android.content.Context;
import android.content.SharedPreferences;

import org.json.JSONArray;
import org.json.JSONObject;
import org.telegram.messenger.ApplicationLoader;
import org.telegram.messenger.MessagesController;
import org.telegram.messenger.UserConfig;

import java.util.ArrayList;
import java.util.HashMap;
import java.util.Iterator;
import java.util.Locale;

/**
 * The values people set for themselves in AstraGram: balances, a rating, a check mark, usernames, awards. They are only
 * drawn, with the ✎ mark; nothing changes on Telegram. A part of them is shared with other AstraGram users through the
 * server. Also the play Gram of Money and the AstraGram Stars gifts cost.
 */
public class AstraOwn {
    public static final String MARK = "✎";
    static final long MAX_STARS = 999_999_999_999L;
    static final long MAX_GRAMS = 999_999_999L;
    static final int MAX_RATING = 999;
    static final long NANO = 1_000_000_000L;
    static final String[] AWARDS = {"boost", "auction", "giveaway", "premium", "channel", "partner"};
    static final String[] CHECK_STYLES = {"", "star", "crown", "heart", "bolt", "flame", "diamond", "moon", "music"};
    static final String[] CHECK_SYMBOLS = {"✔️", "⭐️", "👑", "❤️", "⚡️", "🔥", "♦️", "🌙", "🎵"};

    /** Keys as in the iPhone app: stars, nanograms, rating, phone, wallet, isWalletPrivate, isChecked, usernames, ... */
    private static final HashMap<Long, JSONObject> cache = new HashMap<>();

    static SharedPreferences prefs() {
        return ApplicationLoader.applicationContext.getSharedPreferences("astragram_own", Context.MODE_PRIVATE);
    }

    private static JSONObject load(String key) {
        try {
            return new JSONObject(prefs().getString(key, "{}"));
        } catch (Exception e) {
            return new JSONObject();
        }
    }

    static long user(int account) {
        return UserConfig.getInstance(account).getClientUserId();
    }

    static synchronized JSONObject values(int account) {
        long user = user(account);
        JSONObject values = cache.get(user);
        if (values == null) {
            cache.put(user, values = load("values" + user));
        }
        return values;
    }

    static long number(int account, String key) {
        return values(account).optLong(key, 0);
    }

    static boolean has(int account, String key) {
        return values(account).has(key);
    }

    /** Pairs of a key and its value, null to clear it. */
    static void set(int account, Object... pairs) {
        long user = user(account);
        if (java.util.Arrays.asList(pairs).contains("rating")) {
            prefs().edit().remove("sentRating" + user).apply(); // the same one again must go too: another device may have changed it
        }
        JSONObject copy;
        try {
            copy = new JSONObject(values(account).toString());
            for (int i = 0; i + 1 < pairs.length; i += 2) {
                if (pairs[i + 1] == null) {
                    copy.remove((String) pairs[i]);
                } else {
                    copy.put((String) pairs[i], pairs[i + 1]);
                }
            }
        } catch (Exception e) {
            return;
        }
        if (!copy.has("wallet")) {
            copy.remove("isWalletPrivate");
        }
        synchronized (AstraOwn.class) {
            cache.put(user, copy);
        }
        SharedPreferences.Editor editor = prefs().edit().putString("values" + user, copy.toString());
        if (copy.has("rating")) {
            editor.putBoolean("ratingSent" + user, true);
        }
        if (shared(copy).length() > 0) {
            editor.putBoolean("profileSent" + user, true);
        }
        editor.apply();
        changed();
    }

    static void changed() {
        AstraGifts.changed();
    }

    // What others get.

    private static JSONObject shared(JSONObject values) {
        JSONObject result = new JSONObject();
        try {
            if (!values.optBoolean("isWalletPrivate") && values.optLong("wallet") > 0) {
                result.put("wallet", String.valueOf(values.optLong("wallet")));
            }
            if (values.optBoolean("isChecked")) {
                result.put("check", true);
                if (!values.optString("checkStyle").isEmpty()) {
                    result.put("style", values.optString("checkStyle"));
                }
            }
            JSONArray free = values.optJSONArray("freeUsernames");
            if (free != null && free.length() > 0) {
                result.put("names", free);
            }
            JSONObject awards = values.optJSONObject("awards");
            for (String award : new String[]{"boost", "auction"}) {
                if (awards != null && awards.has(award)) {
                    result.put(award, awards.optLong(award));
                }
            }
            if (!values.optString("tag").isEmpty()) {
                result.put("tag", values.optString("tag"));
            }
        } catch (Exception ignore) {
        }
        return result;
    }

    /**
     * Whether the server has not taken this value from this device: one that did not change here is not sent again, as the
     * account's other device may have a newer one. An older server drops what nobody sent for 90 days.
     */
    private static boolean isNew(int account, String kind, Object value) {
        long user = user(account);
        return !value.toString().equals(prefs().getString("sent" + kind + user, null)) || AstraGifts.api(account) < 2 && Math.abs(now() - prefs().getInt("sent" + kind + "At" + user, 0)) > 30 * 86400;
    }

    private static void markSent(int account, String kind, Object value) {
        long user = user(account);
        if (value != null && value != JSONObject.NULL) {
            prefs().edit().putString("sent" + kind + user, value.toString()).putInt("sent" + kind + "At" + user, now()).apply();
        } else {
            prefs().edit().remove("sent" + kind + user).apply();
        }
    }

    /** Adds the rating and the profile to a request, when there is something to tell or to take back. */
    static void addTo(int account, JSONObject body) {
        long user = user(account);
        JSONObject values = values(account);
        try {
            Object look = AstraLocalPremium.shared(account);
            if (look != JSONObject.NULL) {
                if (isNew(account, "Look", look)) {
                    body.put("premiumLook", look);
                }
                if (!prefs().getBoolean("lookSent" + user, false)) {
                    prefs().edit().putBoolean("lookSent" + user, true).apply();
                }
            } else if (prefs().getBoolean("lookSent" + user, false)) {
                // Only what this device sent is taken back: the look may be the one of the account's iPhone.
                body.put("premiumLook", look);
            }
            if (values.has("rating")) {
                if (isNew(account, "Rating", values.optInt("rating"))) {
                    body.put("rating", values.optInt("rating"));
                }
            } else if (prefs().getBoolean("ratingSent" + user, false)) {
                body.put("rating", JSONObject.NULL);
            }
            JSONObject profile = shared(values);
            JSONArray card = profile.has("wallet") ? AstraCard.shared(account) : null;
            if (card != null) {
                profile.put("card", card);
            }
            if (profile.length() > 0) {
                if (isNew(account, "Profile", profile)) {
                    body.put("profile", profile);
                }
            } else if (prefs().getBoolean("profileSent" + user, false)) {
                body.put("profile", JSONObject.NULL);
            }
            long counted = prefs().getLong("gramLast" + user, 0);
            if (prefs().getBoolean("counting" + user, false) && counted > prefs().getLong("gramSeen" + user, 0)) {
                body.put("gramSeen", counted);
            }
        } catch (Exception ignore) {
        }
    }

    /** The server took {@code body}: what it took back need not be sent again. */
    static void noteSent(int account, JSONObject body, JSONObject answer) {
        long user = user(account);
        if (body.has("premiumLook") && answer.has("premiumLooks")) {
            markSent(account, "Look", body.opt("premiumLook"));
        }
        if (body.has("rating") && answer.has("ratings")) {
            markSent(account, "Rating", body.opt("rating"));
        }
        if (body.has("profile") && answer.has("profiles")) {
            markSent(account, "Profile", body.opt("profile"));
        }
        if (body.has("gramSeen") && AstraGifts.api(account) >= 2) {
            prefs().edit().putLong("gramSeen" + user, body.optLong("gramSeen")).apply();
        }
        if (body.isNull("premiumLook") && body.has("premiumLook") && answer.has("premiumLooks")) {
            prefs().edit().remove("lookSent" + user).apply();
        }
        if (body.isNull("rating") && body.has("rating") && answer.has("ratings") && !has(account, "rating")) {
            prefs().edit().remove("ratingSent" + user).apply();
        }
        if (body.isNull("profile") && body.has("profile") && answer.has("profiles") && shared(values(account)).length() == 0) {
            prefs().edit().remove("profileSent" + user).apply();
        }
    }

    // The account's own values from its other device.

    static boolean isRestored(int account) {
        return prefs().getBoolean("restored" + user(account), false);
    }

    /**
     * The first answer on this device: what the account set on another one and the server keeps is taken over where
     * nothing is set here. Until then nothing of the profile is sent, as it would wipe out the other device's.
     */
    static void restore(int account, JSONObject answer) {
        long user = user(account);
        JSONObject ratings = answer.optJSONObject("ratings"), profiles = answer.optJSONObject("profiles"), looks = answer.optJSONObject("premiumLooks");
        if (ratings == null || profiles == null || looks == null) {
            return;
        }
        JSONObject profile = profiles.optJSONObject("" + user);
        boolean hadRating = has(account, "rating"), hadProfile = shared(values(account)).length() > 0, hadLook = AstraLocalPremium.get(account, "look") != null;
        ArrayList<Object> pairs = new ArrayList<>();
        int rating = ratings.optInt("" + user);
        if (rating >= 1 && rating <= MAX_RATING && !has(account, "rating")) {
            pairs.add("rating");
            pairs.add((long) rating);
        }
        if (profile != null) {
            long wallet = AstraBot.big(profile, "wallet");
            if (wallet > 0 && !has(account, "wallet")) {
                pairs.addAll(java.util.Arrays.asList("wallet", Math.min(wallet, MAX_GRAMS * NANO + NANO - 1)));
                skipIncoming(account, answer.optJSONArray("gramIn"));
            }
            if (profile.optBoolean("check") && !has(account, "isChecked")) {
                pairs.addAll(java.util.Arrays.asList("isChecked", true, "checkStyle", profile.optString("style").isEmpty() ? null : profile.optString("style")));
            }
            JSONArray names = profile.optJSONArray("names");
            if (names != null && names.length() > 0 && !has(account, "usernames")) {
                pairs.addAll(java.util.Arrays.asList("usernames", names, "freeUsernames", names));
            }
            if (!profile.optString("tag").isEmpty() && !has(account, "tag")) {
                pairs.addAll(java.util.Arrays.asList("tag", profile.optString("tag")));
            }
            JSONObject awards = AstraPlusArt.copy(values(account).optJSONObject("awards"));
            boolean isNew = false;
            for (String award : new String[]{"boost", "auction"}) {
                if (profile.optLong(award) > 0 && !awards.has(award)) {
                    try {
                        awards.put(award, profile.optLong(award));
                        isNew = true;
                    } catch (Exception ignore) {
                    }
                }
            }
            if (isNew) {
                pairs.addAll(java.util.Arrays.asList("awards", awards));
            }
            AstraCard.restore(account, profile.optJSONArray("card"));
        }
        if (!pairs.isEmpty()) {
            set(account, pairs.toArray());
        }
        AstraLocalPremium.restore(account, looks.optJSONObject("" + user));
        // What just came from the server need not go back.
        if (!hadRating && has(account, "rating")) {
            markSent(account, "Rating", values(account).optInt("rating"));
        }
        if (!hadProfile && shared(values(account)).length() > 0) {
            markSent(account, "Profile", shared(values(account)));
        }
        if (!hadLook && AstraLocalPremium.get(account, "look") != null) {
            markSent(account, "Look", AstraLocalPremium.shared(account));
        }
        prefs().edit().putBoolean("restored" + user, true).apply();
        changed();
    }

    /** The balance from the other device has these transfers in it: they are only listed. */
    private static void skipIncoming(int account, JSONArray list) {
        long user = user(account);
        long last = prefs().getLong("gramLast" + user, 0), newest = last;
        ArrayList<JSONObject> fresh = new ArrayList<>();
        for (int i = 0; list != null && i < list.length(); i++) {
            JSONObject item = list.optJSONObject(i);
            if (item != null && item.optLong("id") > last && item.optLong("from") > 0 && AstraBot.big(item, "amount") > 0) {
                fresh.add(item);
                newest = Math.max(newest, item.optLong("id"));
            }
        }
        prefs().edit().putBoolean("counting" + user, true).apply();
        if (fresh.isEmpty()) {
            return;
        }
        prefs().edit().putString("gramIn" + user, list.toString()).putLong("gramLast" + user, newest).apply();
        fresh.sort((a, b) -> Long.compare(a.optLong("id"), b.optLong("id")));
        for (JSONObject item : fresh) {
            addOperation(account, "gram", AstraBot.json("kind", "received", "amount", AstraBot.big(item, "amount"), "date", item.optInt("date"), "user", item.optLong("from")));
        }
    }

    // What others have, as the server says; by the account that asked.

    private static final HashMap<String, JSONObject> others = new HashMap<>();

    static synchronized JSONObject others(int account, String kind) {
        String key = kind + user(account);
        JSONObject result = others.get(key);
        if (result == null) {
            others.put(key, result = load(key));
        }
        return result;
    }

    /** What the server said of the asked people: whoever is not in the answer has nothing now. */
    static void storeOthers(int account, String kind, JSONObject answer, long[] asked) {
        if (answer == null) {
            return;
        }
        JSONObject result;
        try {
            JSONObject known = others(account, kind);
            boolean isNew = false;
            for (long id : asked) {
                Object before = known.opt("" + id), after = answer.opt("" + id);
                isNew |= before == null ? after != null : after == null || !before.toString().equals(after.toString());
            }
            if (!isNew) {
                return;
            }
            result = new JSONObject(known.toString());
            for (long id : asked) {
                result.remove("" + id);
                if (answer.has("" + id)) {
                    result.put("" + id, answer.get("" + id));
                }
            }
        } catch (Exception e) {
            return;
        }
        String key = kind + user(account);
        synchronized (AstraOwn.class) {
            others.put(key, result);
        }
        prefs().edit().putString(key, result.toString()).apply();
        changed();
    }

    public static int rating(int account, long userId) {
        int value = userId == user(account) ? values(account).optInt("rating") : others(account, "ratings").optInt("" + userId);
        return value >= 1 && value <= MAX_RATING ? value : 0;
    }

    /** What is drawn on a profile: wallet, check, style, names, boost, auction, tag. */
    static JSONObject profile(int account, long userId) {
        if (userId != user(account)) {
            JSONObject result = others(account, "profiles").optJSONObject("" + userId);
            return result == null ? new JSONObject() : result;
        }
        JSONObject values = values(account);
        JSONObject result = shared(values);
        try {
            if (values.optLong("wallet") > 0) {
                result.put("wallet", String.valueOf(values.optLong("wallet")));
            }
            if (values.has("usernames")) {
                result.put("names", values.optJSONArray("usernames"));
            }
            JSONObject awards = values.optJSONObject("awards");
            for (Iterator<String> i = awards == null ? null : awards.keys(); i != null && i.hasNext(); ) {
                String award = i.next();
                result.put(award, awards.optLong(award));
            }
        } catch (Exception ignore) {
        }
        return result;
    }

    static boolean showsMark(int account, long userId) {
        return userId == user(account) ? AstraConfig.getBool("showOwnVisualMarks") : AstraConfig.getBool("showOthersVisualMarks");
    }

    /** The real number is hidden or another one is shown for it: no row, code or link tells it then. */
    public static boolean coversPhone(int account) {
        return AstraConfig.hideOwnPhone || !values(account).optString("phone").isEmpty();
    }

    /** The own number as the settings show it; null for none. */
    public static String shownPhone(int account, org.telegram.tgnet.TLRPC.User user) {
        String own = values(account).optString("phone");
        return !own.isEmpty() ? own : AstraConfig.hideOwnPhone || android.text.TextUtils.isEmpty(user.phone) ? null : org.telegram.PhoneFormat.PhoneFormat.getInstance().format("+" + user.phone);
    }

    public static String phoneRow(int account, org.telegram.tgnet.TLRPC.User user) {
        String shown = shownPhone(account, user);
        return shown == null ? AstraStrings.t("Номер скрыт", "Number Hidden") : shown + phoneMark(account);
    }

    /** The balance for the settings' Money row; null when none is set. */
    public static CharSequence walletRow(int account) {
        return !has(account, "wallet") ? null : grams(number(account, "wallet")) + mark(account, user(account));
    }

    /** The username the settings show: Telegram's, or without one the first of the own ones. */
    public static String shownUsername(int account, org.telegram.tgnet.TLRPC.User user) {
        String real = org.telegram.messenger.UserObject.getPublicUsername(user);
        JSONArray own = real != null || user == null ? null : values(account).optJSONArray("usernames");
        return own == null || own.length() == 0 ? real : own.optString(0);
    }

    /** The mark after the shown number or username when it is the own one. */
    public static String phoneMark(int account) {
        return values(account).optString("phone").isEmpty() ? "" : mark(account, user(account));
    }

    public static String usernameMark(int account, org.telegram.tgnet.TLRPC.User user) {
        return org.telegram.messenger.UserObject.getPublicUsername(user) != null || shownUsername(account, user) == null ? "" : mark(account, user(account));
    }

    static String mark(int account, long userId) {
        return showsMark(account, userId) ? " " + MARK : "";
    }

    /** The style of the sign a person put beside their name themselves; -1 without one, or with Telegram's own check mark. */
    static int checkOf(int account, long userId) {
        JSONObject profile = userId <= 0 ? null : profile(account, userId);
        if (profile == null || !profile.optBoolean("check")) {
            return -1;
        }
        org.telegram.tgnet.TLRPC.User user = MessagesController.getInstance(account).getUser(userId);
        return user != null && user.verified ? -1 : style(profile.optString("style"));
    }

    static int style(String name) {
        for (int i = 0; i < CHECK_STYLES.length; i++) {
            if (CHECK_STYLES[i].equals(name)) {
                return i;
            }
        }
        return 0;
    }

    static String styleName(int style) {
        String[] ru = {"Галочка", "Звезда", "Корона", "Сердце", "Молния", "Огонь", "Алмаз", "Луна", "Нота"};
        String[] en = {"Check Mark", "Star", "Crown", "Heart", "Bolt", "Flame", "Diamond", "Moon", "Note"};
        return AstraStrings.t(ru[style], en[style]);
    }

    // Text and numbers.

    private static Long digits(String text) {
        try {
            return text.isEmpty() || !text.matches("[0-9]{1,18}") ? null : Long.parseLong(text);
        } catch (Exception e) {
            return null;
        }
    }

    static Long parse(String text, long min, long max) {
        Long value = digits(text.replaceAll("\\s", ""));
        return value == null || value < min || value > max ? null : value;
    }

    static Long parseGrams(String text) {
        String[] parts = text.replaceAll("\\s", "").replace(',', '.').split("\\.", -1);
        Long whole = digits(parts[0]);
        if (parts.length > 2 || whole == null || whole > MAX_GRAMS) {
            return null;
        }
        long fraction = 0;
        if (parts.length == 2) {
            if (parts[1].isEmpty() || parts[1].length() > 9 || !parts[1].matches("[0-9]+")) {
                return null;
            }
            fraction = Long.parseLong((parts[1] + "000000000").substring(0, 9));
        }
        return whole * NANO + fraction;
    }

    static String grams(long nano) {
        String fraction = String.format(Locale.US, "%09d", nano % NANO).replaceAll("0+$", "");
        return grouped(nano / NANO) + (fraction.isEmpty() ? "" : "." + fraction);
    }

    static String grouped(long value) {
        return String.format(Locale.US, "%,d", value).replace(',', '\u00a0');
    }

    static long add(long a, long b) {
        return Math.min(MAX_GRAMS * NANO, a + b);
    }

    static boolean isUsername(String name) {
        return name.matches("[A-Za-z][A-Za-z0-9_]{3,31}");
    }

    static JSONArray parseUsernames(String text) {
        ArrayList<String> names = new ArrayList<>();
        for (String part : text.split("[\\s,;]+")) {
            String name = part.startsWith("@") ? part.substring(1) : part;
            if (name.isEmpty()) {
                continue;
            }
            if (!isUsername(name)) {
                return null;
            }
            boolean known = false;
            for (String other : names) {
                known |= other.equalsIgnoreCase(name);
            }
            if (!known) {
                names.add(name);
            }
        }
        return names.isEmpty() || names.size() > 5 ? null : new JSONArray(names);
    }

    // AstraGram Stars: what AstraGram gifts cost. Telegram's Stars are never touched.

    static long stars(int account) {
        return number(account, "stars");
    }

    static boolean takeStars(int account, long price) {
        long balance = stars(account);
        if (price < 0 || balance < price) {
            return false;
        }
        if (price > 0) {
            set(account, "stars", balance - price);
        }
        return true;
    }

    static void giveStarsBack(int account, long price) {
        if (price > 0) {
            set(account, "stars", Math.min(MAX_STARS, stars(account) + price));
        }
    }

    /** {@code kind}: topUp, reduced, bought, given, returned, number. */
    static void noteStars(int account, String kind, long amount, long user, String gift) {
        noteStars(account, kind, amount, user, gift, null);
    }

    /** {@code ref}: the gift itself, which the receipt opens. */
    static void noteStars(int account, String kind, long amount, long user, String gift, String ref) {
        if (amount > 0) {
            addOperation(account, "starsHistory", AstraBot.json("kind", kind, "amount", amount, "date", now(), "user", user, "gift", gift == null ? "" : gift, "ref", ref == null ? "" : ref));
        }
    }

    static int now() {
        return (int) (System.currentTimeMillis() / 1000);
    }

    static JSONArray operations(int account, String list) {
        try {
            return new JSONArray(prefs().getString(list + user(account), "[]"));
        } catch (Exception e) {
            return new JSONArray();
        }
    }

    private static String addOperation(int account, String list, JSONObject operation) {
        String id = Long.toHexString(org.telegram.messenger.Utilities.random.nextLong() | Long.MIN_VALUE);
        try {
            operation.put("id", id);
        } catch (Exception ignore) {
        }
        JSONArray old = operations(account, list);
        JSONArray result = new JSONArray();
        result.put(operation);
        for (int i = 0; i < old.length(); i++) {
            JSONObject each = old.optJSONObject(i);
            if (result.length() < 200 || each != null && each.optString("state").equals("pending")) { // its Gram may have to come back
                result.put(old.opt(i));
            }
        }
        prefs().edit().putString(list + user(account), result.toString()).apply();
        changed();
        return id;
    }

    // Play Gram: the balance of Money. Not money, and told so wherever it is sent.

    static void topUp(int account, long amount) {
        set(account, "wallet", add(number(account, "wallet"), amount), "isWalletPrivate", null);
        addOperation(account, "gram", AstraBot.json("kind", "topUp", "amount", amount, "date", now()));
    }

    /** The own Gram income goes to the play wallet, as a withdrawal does on Telegram. What was moved; 0 when there is none. */
    static long withdrawGrams(int account) {
        long amount = number(account, "nanograms");
        if (amount <= 0) {
            return 0;
        }
        set(account, "nanograms", 0L, "withdrawnNanograms", add(number(account, "withdrawnNanograms"), amount), "wallet", add(number(account, "wallet"), amount), "isWalletPrivate", null);
        addOperation(account, "gram", AstraBot.json("kind", "topUp", "amount", amount, "date", now(), "withdrawal", true));
        return amount;
    }

    static boolean takeGram(int account, long amount) {
        long wallet = number(account, "wallet");
        if (amount <= 0 || wallet < amount) {
            return false;
        }
        set(account, "wallet", wallet - amount);
        return true;
    }

    /** The transfers whose answer this run of the app still waits for. */
    private static final java.util.HashSet<String> flying = new java.util.HashSet<>();

    /** Takes the Gram and puts the transfer into the history as pending; null when there are not enough. */
    static String startGram(int account, long amount, long user, String comment) {
        if (!takeGram(account, amount)) {
            return null;
        }
        String id = addOperation(account, "gram", AstraBot.json("kind", "sent", "amount", amount, "date", now(), "user", user, "comment", comment == null ? "" : comment, "state", "pending", "key", java.util.UUID.randomUUID().toString()));
        flying.add(id);
        changed();
        return id;
    }

    /** {@code state}: null when the server took the transfer; else the Gram come back and the row stays as failed. */
    static void endGram(int account, String id, String state) {
        flying.remove(id);
        JSONArray list = operations(account, "gram");
        for (int i = 0; i < list.length(); i++) {
            JSONObject each = list.optJSONObject(i);
            if (each == null || !id.equals(each.optString("id")) || !each.optString("state").equals("pending")) {
                continue;
            }
            try {
                each.put("state", state);
            } catch (Exception ignore) {
            }
            prefs().edit().putString("gram" + user(account), list.toString()).apply();
            if (state != null) {
                set(account, "wallet", add(number(account, "wallet"), each.optLong("amount")));
            }
            changed();
            return;
        }
    }

    /** A transfer waits for its answer: the balance is already without it. */
    static boolean isSending(int account) {
        JSONArray list = operations(account, "gram");
        for (int i = 0; i < list.length(); i++) {
            JSONObject each = list.optJSONObject(i);
            if (each != null && each.optString("state").equals("pending")) {
                return true;
            }
        }
        return false;
    }

    static boolean isFlying(String id) {
        return flying.contains(id);
    }

    /**
     * The transfers whose answer was lost or whose app was closed: asked about again with the same key, which pays once.
     * An older server knows no keys, there they count as failed.
     */
    static void settleGram(int account) {
        JSONArray list = operations(account, "gram");
        for (int i = 0; i < list.length(); i++) {
            JSONObject each = list.optJSONObject(i);
            if (each == null || !each.optString("state").equals("pending") || flying.contains(each.optString("id"))) {
                continue;
            }
            boolean isKnown = AstraGifts.isApiKnown(account);
            if (each.optString("key").isEmpty() || isKnown && AstraGifts.api(account) < 2) {
                endGram(account, each.optString("id"), "failed");
            } else if (isKnown && AstraBot.isLinked(account)) { // otherwise it waits for the account to be connected again
                flying.add(each.optString("id"));
                AstraMoney.request(account, each, null);
            }
        }
    }

    /**
     * The account was disconnected, and the server deletes what it has of it, the transfers' keys too. The same key would
     * pay again after a new connection, so what had no answer comes back; what was shared goes anew then.
     */
    static void disconnected(long user) {
        SharedPreferences.Editor editor = prefs().edit();
        for (String kind : new String[]{"Look", "Rating", "Profile"}) {
            editor.remove("sent" + kind + user).remove("sent" + kind + "At" + user);
        }
        editor.remove("gramSeen" + user);
        try {
            JSONArray list = new JSONArray(prefs().getString("gram" + user, "[]"));
            for (int i = 0; i < list.length(); i++) {
                JSONObject each = list.optJSONObject(i);
                if (each != null && each.optString("state").equals("pending")) {
                    each.put("key", "");
                }
            }
            editor.putString("gram" + user, list.toString());
        } catch (Exception ignore) {
        }
        editor.apply();
        for (int account = 0; user != 0 && account < UserConfig.MAX_ACCOUNT_COUNT; account++) {
            if (user(account) == user) {
                settleGram(account);
            }
        }
    }

    static JSONObject gramOperation(int account, String id) {
        JSONArray list = operations(account, "gram");
        for (int i = 0; i < list.length(); i++) {
            JSONObject each = list.optJSONObject(i);
            if (each != null && id.equals(each.optString("id"))) {
                return each;
            }
        }
        return null;
    }

    /** No answer: the transfer stays pending and is asked about again. */
    static void landGram(String id) {
        flying.remove(id);
    }

    static void noteGram(int account, String kind, long amount, long user, String comment) {
        addOperation(account, "gram", AstraBot.json("kind", kind, "amount", amount, "date", now(), "user", user, "comment", comment == null ? "" : comment));
    }

    static void noteGram(int account, String kind, long amount, long user, boolean dice) {
        addOperation(account, "gram", AstraBot.json("kind", kind, "amount", amount, "date", now(), "user", user, "dice", dice));
    }

    private static String incomingText;
    private static JSONArray incoming;

    /** Only to be read. Each card of a transfer asks for it. */
    static synchronized JSONArray incoming(int account) {
        String text = prefs().getString("gramIn" + user(account), "[]");
        if (!text.equals(incomingText)) {
            incoming = operations(account, "gramIn");
            incomingText = text;
        }
        return incoming;
    }

    /** Once: the accounts an earlier version had here go on counting from where they were. A new install asks the server. */
    static void startCounting() {
        if (prefs().getBoolean("countingStarted", false)) {
            return;
        }
        SharedPreferences.Editor editor = prefs().edit().putBoolean("countingStarted", true);
        for (SharedPreferences each : new SharedPreferences[]{prefs(), AstraGifts.prefs(), AstraBot.prefs()}) {
            for (String key : each.getAll().keySet()) {
                String user = key.replaceAll("\\D", "");
                if (!user.isEmpty()) {
                    editor.putBoolean("counting" + user, true);
                }
            }
        }
        editor.apply();
    }

    /** The transfers to this account the server knows of: the new ones go to the balance. {@code seen}: the last one the account ever counted. */
    static void takeIncoming(int account, JSONArray list, long seen) {
        long user = user(account);
        startCounting();
        if (list != null && !prefs().getBoolean("counting" + user, false)) {
            prefs().edit().putBoolean("counting" + user, true).putLong("gramLast" + user, Math.max(seen, prefs().getLong("gramLast" + user, 0))).apply();
        }
        if (list == null || list.toString().equals(incoming(account).toString())) {
            return;
        }
        long last = prefs().getLong("gramLast" + user, 0);
        long newest = last;
        long sum = 0;
        ArrayList<JSONObject> fresh = new ArrayList<>();
        for (int i = 0; i < list.length(); i++) {
            JSONObject item = list.optJSONObject(i);
            long id = item == null ? 0 : item.optLong("id");
            long amount = item == null ? 0 : AstraBot.big(item, "amount");
            if (id > last && item.optLong("from") > 0 && amount > 0 && amount <= MAX_GRAMS * NANO + NANO - 1) {
                fresh.add(item);
                newest = Math.max(newest, id);
                sum = add(sum, amount);
            }
        }
        prefs().edit().putString("gramIn" + user, list.toString()).putLong("gramLast" + user, newest).apply();
        fresh.sort((a, b) -> Long.compare(a.optLong("id"), b.optLong("id")));
        for (JSONObject item : fresh) {
            addOperation(account, "gram", AstraBot.json("kind", "received", "amount", AstraBot.big(item, "amount"), "date", item.optInt("date"), "user", item.optLong("from")));
        }
        if (sum > 0) {
            boolean had = has(account, "wallet");
            set(account, "wallet", add(number(account, "wallet"), sum));
            if (!had) {
                set(account, "isWalletPrivate", true);
            }
            AstraGifts.sendProfile(account);
        }
        AstraGiftMessages.confirmedChanged(account);
    }

    /** All own values and histories as they are on another device of the account. A history that is null and a negative number were not in the file. */
    static void replace(int account, JSONObject values, JSONArray stars, JSONArray gram, long lastIncoming) {
        long user = user(account);
        ArrayList<Object> pairs = new ArrayList<>();
        for (Iterator<String> i = values(account).keys(); i.hasNext(); ) {
            String key = i.next();
            if (!values.has(key)) {
                pairs.add(key);
                pairs.add(null);
            }
        }
        for (Iterator<String> i = values.keys(); i.hasNext(); ) {
            String key = i.next();
            pairs.add(key);
            pairs.add(values.opt(key));
        }
        JSONArray list = incoming(account);
        SharedPreferences.Editor editor = prefs().edit().putBoolean("restored" + user, true);
        if (stars != null) {
            editor.putString("starsHistory" + user, stars.toString());
        }
        if (gram != null) {
            editor.putString("gram" + user, gram.toString());
        }
        if (lastIncoming >= 0) {
            editor.putLong("gramLast" + user, lastIncoming).putBoolean("counting" + user, true).remove("gramIn" + user);
        }
        editor.apply();
        set(account, pairs.toArray());
        if (lastIncoming >= 0) {
            takeIncoming(account, list, 0); // what came here after the file was made is not in its balance
        }
    }

    static void reset(int account) {
        long user = user(account);
        ArrayList<Object> pairs = new ArrayList<>();
        for (Iterator<String> i = values(account).keys(); i.hasNext(); ) {
            pairs.add(i.next());
            pairs.add(null);
        }
        set(account, pairs.toArray());
        prefs().edit().remove("gram" + user).remove("starsHistory" + user).apply();
        AstraDice.reset(account);
        AstraGifts.sendProfile(account);
    }

    /** When each account's usernames are due to be checked again. */
    private static final HashMap<Long, Long> usernamesCheck = new HashMap<>();

    /** Asks about the usernames again, at launch and once a day: somebody may have taken one since. */
    static void recheckUsernames(int account) {
        JSONArray names = values(account).optJSONArray("usernames");
        if (names == null || names.length() == 0) {
            return;
        }
        long time = android.os.SystemClock.elapsedRealtime();
        Long next = usernamesCheck.get(user(account));
        if (next == null || time >= next) {
            usernamesCheck.put(user(account), time + 10 * 60000L);
            checkUsernames(account, names, values(account).optJSONArray("freeUsernames"), null);
        }
    }

    static void checkUsernames(int account, JSONArray names, Runnable done) {
        checkUsernames(account, names, null, done);
    }

    /** Which of the usernames are free on Telegram: only those are shown to others. Without a clear answer a name stays as in {@code known}. */
    static void checkUsernames(int account, JSONArray names, JSONArray known, Runnable done) {
        long user = user(account);
        java.util.HashSet<String> free = new java.util.HashSet<>();
        for (int i = 0; known != null && i < known.length(); i++) {
            free.add(known.optString(i));
        }
        boolean[] unclear = {false};
        int[] left = {names.length()};
        for (int i = 0; i < names.length(); i++) {
            String name = names.optString(i);
            org.telegram.tgnet.tl.TL_account.checkUsername req = new org.telegram.tgnet.tl.TL_account.checkUsername();
            req.username = name;
            org.telegram.tgnet.ConnectionsManager.getInstance(account).sendRequest(req, (response, error) -> org.telegram.messenger.AndroidUtilities.runOnUIThread(() -> {
                if (response instanceof org.telegram.tgnet.TLRPC.TL_boolTrue) {
                    free.add(name);
                } else if (response instanceof org.telegram.tgnet.TLRPC.TL_boolFalse || error != null && ("USERNAME_OCCUPIED".equals(error.text) || "USERNAME_PURCHASE_AVAILABLE".equals(error.text))) {
                    free.remove(name);
                } else {
                    unclear[0] = true;
                }
                if (--left[0] == 0 && user(account) == user) {
                    JSONArray now = values(account).optJSONArray("usernames");
                    if (now != null && now.toString().equals(names.toString())) {
                        usernamesCheck.put(user, android.os.SystemClock.elapsedRealtime() + (unclear[0] ? 1 : 24) * 3600000L);
                        JSONArray list = new JSONArray();
                        for (int j = 0; j < names.length(); j++) {
                            if (free.contains(names.optString(j))) {
                                list.put(names.optString(j));
                            }
                        }
                        JSONArray old = values(account).optJSONArray("freeUsernames");
                        if (done != null || !list.toString().equals(old == null ? "[]" : old.toString())) {
                            set(account, "freeUsernames", list.length() == 0 ? null : list);
                            AstraGifts.sendProfile(account);
                        }
                        if (done != null) {
                            done.run();
                        }
                    }
                }
            }));
        }
    }

    static String userName(int account, long user) {
        org.telegram.tgnet.TLRPC.User found = MessagesController.getInstance(account).getUser(user);
        return found == null ? "ID " + user : org.telegram.messenger.UserObject.getUserName(found);
    }
}
