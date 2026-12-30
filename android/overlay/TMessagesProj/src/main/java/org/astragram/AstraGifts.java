package org.astragram;

import android.content.Context;
import android.content.SharedPreferences;
import android.os.SystemClock;
import android.text.TextUtils;

import org.json.JSONArray;
import org.json.JSONObject;
import org.telegram.messenger.AndroidUtilities;
import org.telegram.messenger.ApplicationLoader;
import org.telegram.messenger.ContactsController;
import org.telegram.messenger.MessagesController;
import org.telegram.messenger.NotificationCenter;
import org.telegram.messenger.UserConfig;
import org.telegram.messenger.UserObject;
import org.telegram.messenger.Utilities;
import org.telegram.tgnet.TLRPC;
import org.telegram.tgnet.tl.TL_stars;
import org.telegram.ui.Stars.StarsController;

import java.lang.ref.WeakReference;
import java.util.ArrayList;
import java.util.Collections;
import java.util.HashMap;
import java.util.HashSet;
import java.util.Iterator;
import java.util.LinkedHashSet;

/**
 * AstraGram's gifts: Telegram's gifts put on a profile without buying them; only AstraGram shows them. Those of the
 * account itself are kept here and on the server, those of others are what the server said last. Main thread only.
 */
public class AstraGifts {
    static final int MAX = 100;
    static final int MAX_PINNED = 6;
    static final int MIN_CRAFT = 3;
    static final int MAX_CRAFT = 4;
    static final int CRAFT_STEP = 250;
    private static final long REFRESH = 30 * 60 * 1000L;

    /** One gift on a profile: put there by its owner ("o" + gift) or given by somebody ("r" + id). */
    public static class Entry {
        public long gift;
        public int date;
        /** 0 for one from the owner's own list. */
        public long id;
        public long from;
        String text = "";
        boolean anonymous;
        /** This account gave it and may take it back. */
        boolean canTakeBack;
        int pinned;
        boolean hidden;
        /** {n, m, p, b}: the number, the model, the pattern and the backdrop; null while it is not upgraded. */
        JSONObject look;

        String ref() {
            return id == 0 ? "o" + gift : "r" + id;
        }
    }

    /** An upgraded AstraGram gift. */
    static class Unique extends TL_stars.TL_starGiftUnique {
        String ref;
    }

    /** The gift among a profile's Telegram ones. */
    public static class Saved extends TL_stars.TL_savedStarGift {
        public Entry entry;
        public long owner;
    }

    private static final HashMap<Integer, JSONObject> states = new HashMap<>();
    private static final HashMap<String, ArrayList<Entry>> parsed = new HashMap<>();
    private static final HashMap<String, Long> lookups = new HashMap<>();
    private static final HashMap<Integer, Long> refreshed = new HashMap<>();
    private static final ArrayList<WeakReference<StarsController.GiftsList>> lists = new ArrayList<>();
    public static final ArrayList<Runnable> listeners = new ArrayList<>();
    private static int requests;
    private static int storedRequest;
    private static boolean started;
    private static boolean notifying;

    private static SharedPreferences prefs() {
        return ApplicationLoader.applicationContext.getSharedPreferences("astragram_gifts", Context.MODE_PRIVATE);
    }

    private static long self(int account) {
        return UserConfig.getInstance(account).getClientUserId();
    }

    /** mine, dates, mineMeta, mineReceived, users, usersDate, usersMeta, received, unsent, merge, collections. */
    static JSONObject state(int account) {
        JSONObject state = states.get(account);
        if (state == null) {
            try {
                state = new JSONObject(prefs().getString("" + self(account), "{}"));
            } catch (Exception e) {
                state = new JSONObject();
            }
            states.put(account, state);
        }
        return state;
    }

    static void save(int account) {
        prefs().edit().putString("" + self(account), state(account).toString()).apply();
        parsed.clear();
        changed();
    }

    private static JSONObject map(int account, String key) {
        JSONObject result = state(account).optJSONObject(key);
        return result == null ? new JSONObject() : result;
    }

    private static void put(JSONObject object, String key, Object value) {
        try {
            object.put(key, value);
        } catch (Exception ignore) {
        }
    }

    /** Redraws what shows gifts, worn gifts and the values people set for themselves; many changes make one redraw. */
    static void changed() {
        if (notifying) {
            return;
        }
        notifying = true;
        AndroidUtilities.runOnUIThread(() -> {
            notifying = false;
            AstraLooks.rebuild();
            for (Iterator<WeakReference<StarsController.GiftsList>> i = lists.iterator(); i.hasNext(); ) {
                StarsController.GiftsList list = i.next().get();
                if (list == null) {
                    i.remove();
                } else if (mix(list)) {
                    list.notifyUpdate();
                }
            }
            for (Runnable listener : new ArrayList<>(listeners)) {
                listener.run();
            }
            for (int account = 0; account < UserConfig.MAX_ACCOUNT_COUNT; account++) {
                if (UserConfig.getInstance(account).isClientActivated()) {
                    NotificationCenter.getInstance(account).postNotificationName(NotificationCenter.updateInterfaces, MessagesController.UPDATE_MASK_NAME | MessagesController.UPDATE_MASK_EMOJI_STATUS);
                }
            }
        });
    }

    // Reading.

    static ArrayList<Long> mine(int account) {
        ArrayList<Long> result = new ArrayList<>();
        JSONArray list = state(account).optJSONArray("mine");
        for (int i = 0; list != null && i < list.length(); i++) {
            result.add(Long.parseLong(list.optString(i, "0")));
        }
        return result;
    }

    private static void meta(Entry entry, JSONObject meta) {
        if (meta != null) {
            entry.pinned = meta.optInt("pin");
            entry.hidden = meta.optBoolean("hidden");
            entry.look = meta.optJSONObject("u");
        }
    }

    public static ArrayList<Entry> entries(int account, long user) {
        String key = account + "_" + user;
        ArrayList<Entry> result = parsed.get(key);
        if (result != null) {
            return result;
        }
        result = new ArrayList<>();
        boolean own = user == self(account);
        JSONArray received = own ? state(account).optJSONArray("mineReceived") : map(account, "received").optJSONArray("" + user);
        for (int i = 0; received != null && i < received.length(); i++) {
            JSONObject row = received.optJSONObject(i);
            if (row != null) {
                Entry entry = new Entry();
                entry.id = row.optLong("id");
                entry.gift = AstraBot.big(row, "gift");
                entry.from = row.optLong("from");
                entry.date = row.optInt("date");
                entry.text = row.optString("text");
                entry.anonymous = row.optBoolean("anon");
                entry.canTakeBack = row.optBoolean("back");
                meta(entry, row);
                result.add(entry);
            }
        }
        JSONArray list = own ? state(account).optJSONArray("mine") : map(account, "users").optJSONArray("" + user);
        JSONObject metas = own ? map(account, "mineMeta") : map(account, "usersMeta").optJSONObject("" + user);
        int today = AstraOwn.now() / 86400 * 86400;
        for (int i = 0; list != null && i < list.length(); i++) {
            Entry entry = new Entry();
            entry.gift = Long.parseLong(list.optString(i, "0"));
            entry.date = own ? map(account, "dates").optInt("" + entry.gift) : map(account, "usersDate").optInt("" + user);
            if (entry.date <= 0) {
                entry.date = today;
            }
            meta(entry, metas == null ? null : metas.optJSONObject("" + entry.gift));
            result.add(entry);
        }
        result.sort((a, b) -> {
            if ((a.pinned > 0) != (b.pinned > 0)) {
                return a.pinned > 0 ? -1 : 1;
            }
            return a.pinned > 0 ? Integer.compare(a.pinned, b.pinned) : Integer.compare(b.date, a.date);
        });
        parsed.put(key, result);
        return result;
    }

    /** Whether a profile has gifts to show: for the tab and the row of a profile Telegram knows no gifts of. */
    public static boolean has(int account, long user) {
        if (user <= 0) {
            return false;
        }
        for (Entry entry : entries(account, user)) {
            if (!entry.hidden || user == self(account)) {
                return true;
            }
        }
        return false;
    }

    public static int count(int account, long user) {
        int count = 0;
        if (user > 0) {
            for (Entry entry : entries(account, user)) {
                count += entry.hidden ? 0 : 1;
            }
        }
        return count;
    }

    static Entry find(int account, long user, String ref) {
        for (Entry entry : entries(account, user)) {
            if (entry.ref().equals(ref)) {
                return entry;
            }
        }
        return null;
    }

    /** The latest of these gifts on the profile, or null. */
    static String newest(int account, long user, long gift) {
        Entry found = null;
        for (Entry entry : entries(account, user)) {
            if (entry.gift == gift && (found == null || entry.date > found.date)) {
                found = entry;
            }
        }
        return found == null ? null : found.ref();
    }

    static String wornRef(int account) {
        JSONObject worn = AstraOwn.others(account, "worn").optJSONObject("" + self(account));
        return worn == null ? null : worn.optString("ref");
    }

    // As Telegram's.

    /** The upgraded look as Telegram's own object; null while its parts are not known (they are asked for). */
    static TL_stars.TL_starGiftUnique unique(int account, long id, JSONObject look, long owner) {
        TL_stars.StarGift gift = AstraGiftCatalog.gift(account, id);
        if (gift == null || look == null) {
            return null;
        }
        ArrayList<TL_stars.StarGiftAttribute> all = AstraGiftCatalog.known(account, id);
        if (all == null) {
            AstraGiftCatalog.attributes(account, id, list -> {
                if (!list.isEmpty()) {
                    parsed.clear();
                    changed();
                }
            });
            return null;
        }
        TL_stars.StarGiftAttribute model = null, pattern = null, backdrop = null;
        for (TL_stars.StarGiftAttribute each : all) {
            if (each instanceof TL_stars.starGiftAttributeModel && look.optString("m").equals(each.name)) {
                model = each;
            } else if (each instanceof TL_stars.starGiftAttributePattern && look.optString("p").equals(each.name)) {
                pattern = each;
            } else if (each instanceof TL_stars.starGiftAttributeBackdrop && look.optString("b").equals(each.name)) {
                backdrop = each;
            }
        }
        if (model == null || pattern == null || backdrop == null) {
            return null;
        }
        TL_stars.TL_starGiftUnique result = new Unique();
        result.num = look.optInt("n");
        // What each gift after the first one adds to a craft.
        result.craft_chance_permille = CRAFT_STEP;
        result.id = id * 31 + result.num | Long.MIN_VALUE;
        result.gift_id = id;
        result.title = gift.title;
        result.slug = "";
        result.attributes.add(model);
        result.attributes.add(pattern);
        result.attributes.add(backdrop);
        result.availability_issued = result.num;
        result.availability_total = Math.max(gift.availability_total, Math.max(1, result.num));
        TLRPC.TL_peerUser peer = new TLRPC.TL_peerUser();
        peer.user_id = owner;
        result.owner_id = peer;
        result.flags |= 1;
        return result;
    }

    static Saved saved(int account, long owner, Entry entry) {
        TL_stars.StarGift gift = entry.look == null ? null : unique(account, entry.gift, entry.look, owner);
        if (gift == null) {
            gift = AstraGiftCatalog.gift(account, entry.gift);
        }
        if (gift == null) {
            return null;
        }
        if (gift instanceof Unique) {
            ((Unique) gift).ref = entry.ref();
        }
        Saved saved = new Saved();
        saved.entry = entry;
        saved.owner = owner;
        saved.gift = gift;
        saved.date = entry.date;
        saved.unsaved = entry.hidden;
        saved.pinned_to_top = entry.pinned > 0;
        saved.name_hidden = entry.anonymous;
        long from = entry.id == 0 ? owner : entry.from;
        if (from != 0) {
            saved.from_id = new TLRPC.TL_peerUser();
            saved.from_id.user_id = from;
            saved.flags |= 2;
        }
        if (!TextUtils.isEmpty(entry.text)) {
            saved.message = new TLRPC.TL_textWithEntities();
            saved.message.text = entry.text;
            saved.flags |= 4;
        }
        // Tells the own gifts from one another where Telegram compares gifts by their ids.
        saved.saved_id = Long.MIN_VALUE | (entry.id == 0 ? entry.gift : entry.id);
        saved.flags |= 2048;
        if (owner == self(account)) {
            saved.can_upgrade = entry.look == null;
            saved.can_craft_at = gift instanceof Unique ? 1 : 0;
            JSONObject collections = map(account, "collections");
            for (Iterator<String> i = collections.keys(); i.hasNext(); ) {
                String id = i.next();
                if (String.valueOf(collections.optJSONArray(id)).contains("\"" + entry.ref() + "\"")) {
                    saved.collection_id.add(Integer.parseInt(id));
                }
            }
            if (gift instanceof Unique && keepsOriginal(account, entry.ref())) {
                TL_stars.starGiftAttributeOriginalDetails details = new TL_stars.starGiftAttributeOriginalDetails();
                details.recipient_id = gift.owner_id;
                details.date = entry.date;
                details.message = saved.message;
                if (entry.id == 0) {
                    details.sender_id = gift.owner_id;
                } else if (!entry.anonymous && saved.from_id != null) {
                    details.sender_id = saved.from_id;
                }
                details.flags = (details.sender_id == null ? 0 : 1) | (details.message == null ? 0 : 2);
                gift.attributes.add(details);
            }
        }
        return saved;
    }

    /** Puts AstraGram's gifts among Telegram's, in the order the list is sorted by; whether the list is another now. */
    public static boolean mix(StarsController.GiftsList list) {
        boolean known = false;
        for (WeakReference<StarsController.GiftsList> reference : lists) {
            known |= reference.get() == list;
        }
        if (!known) {
            lists.add(new WeakReference<>(list));
        }
        int account = list.currentAccount;
        long user = list.dialogId == 0 ? self(account) : list.dialogId;
        // Colors of a profile are taken from Telegram's gifts only, and gifts being dragged stay where they are.
        if (user <= 0 || list.peer_color_available || list.astraReordering) {
            return false;
        }
        ArrayList<String> before = new ArrayList<>();
        for (Iterator<TL_stars.SavedStarGift> i = list.gifts.iterator(); i.hasNext(); ) {
            TL_stars.SavedStarGift gift = i.next();
            if (gift instanceof Saved) {
                before.add(describe((Saved) gift));
                i.remove();
            }
        }
        ArrayList<Saved> added = new ArrayList<>();
        for (Entry entry : list.isCollection ? collection(account, user, list.collectionId) : entries(account, user)) {
            if (entry.hidden && (user != self(account) || !list.isInclude_hidden()) || !entry.hidden && !list.isInclude_displayed() || !isIncluded(account, list, entry)) {
                continue;
            }
            Saved saved = saved(account, user, entry);
            if (saved != null) {
                added.add(saved);
            }
        }
        JSONObject places = user != self(account) ? null : map(account, "places").optJSONObject(placesKey(list));
        ArrayList<Saved> placed = new ArrayList<>();
        ArrayList<Saved> sorted = new ArrayList<>();
        int pinned = 0;
        while (!list.isCollection && pinned < list.gifts.size() && list.gifts.get(pinned).pinned_to_top) {
            pinned++;
        }
        int start = 0;
        for (Saved saved : added) {
            if (places != null && places.has(saved.entry.ref()) && (list.isCollection || saved.pinned_to_top)) {
                placed.add(saved);
            } else if (list.isCollection) {
                list.gifts.add(start++, saved);
            } else if (saved.pinned_to_top) {
                list.gifts.add(pinned++, saved);
            } else {
                sorted.add(saved);
            }
        }
        placed.sort((a, b) -> places.optInt(a.entry.ref()) - places.optInt(b.entry.ref()));
        for (Saved saved : placed) {
            list.gifts.add(Math.min(places.optInt(saved.entry.ref()), list.isCollection ? list.gifts.size() : pinned++), saved);
        }
        sorted.sort((a, b) -> Long.compare(order(list, b), order(list, a)));
        int index = pinned;
        for (Saved saved : sorted) {
            while (index < list.gifts.size() && order(list, list.gifts.get(index)) >= order(list, saved)) {
                index++;
            }
            list.gifts.add(index++, saved);
        }
        list.astraCount = added.size();
        ArrayList<String> after = new ArrayList<>();
        for (TL_stars.SavedStarGift gift : list.gifts) {
            if (gift instanceof Saved) {
                after.add(describe((Saved) gift));
            }
        }
        return !before.equals(after);
    }

    /** The filters of a profile's gifts, by Telegram's rules. */
    private static boolean isIncluded(int account, StarsController.GiftsList list, Entry entry) {
        TL_stars.StarGift gift = AstraGiftCatalog.gift(account, entry.gift);
        if (entry.look != null) {
            return list.isInclude_unique();
        } else if (gift == null || !gift.limited) {
            return list.isInclude_unlimited();
        }
        return gift.upgrade_stars > 0 ? list.isInclude_upgradable() : list.isInclude_limited();
    }

    /** What a list is sorted by, the greatest first: the date or the price. */
    private static long order(StarsController.GiftsList list, TL_stars.SavedStarGift saved) {
        if (list.sort_by_date) {
            return saved.date;
        }
        if (saved instanceof Saved) {
            TL_stars.StarGift gift = AstraGiftCatalog.gift(list.currentAccount, ((Saved) saved).entry.gift);
            return gift == null ? 0 : gift.stars;
        }
        // Telegram puts its collectibles by a value of its own, above what ordinary gifts cost.
        return saved.gift instanceof TL_stars.TL_starGiftUnique ? Long.MAX_VALUE : saved.gift == null ? 0 : saved.gift.stars;
    }

    private static String placesKey(StarsController.GiftsList list) {
        return list.isCollection ? "" + list.collectionId : "pinned";
    }

    /** The own gifts were dragged to new places among Telegram's, which has only its own ones in its order. */
    public static void saveOrder(StarsController.GiftsList list) {
        int account = list.currentAccount;
        JSONObject places = new JSONObject();
        JSONArray refs = new JSONArray();
        for (int i = 0; i < list.gifts.size(); i++) {
            TL_stars.SavedStarGift gift = list.gifts.get(i);
            if (gift instanceof Saved && (list.isCollection || gift.pinned_to_top)) {
                put(places, ((Saved) gift).entry.ref(), i);
                refs.put(((Saved) gift).entry.ref());
            }
        }
        if (refs.length() == 0) {
            return;
        }
        JSONObject all = map(account, "places");
        put(all, placesKey(list), places);
        put(state(account), "places", all);
        save(account);
        if (!list.isCollection && refs.length() > 1) {
            change(account, AstraBot.json("pinOrder", refs), new long[0], (result, answer) -> {});
        }
    }

    private static String describe(Saved saved) {
        return saved.entry.ref() + saved.entry.pinned + saved.entry.hidden + saved.entry.look + (saved.gift instanceof TL_stars.TL_starGiftUnique) + saved.gift.attributes.size();
    }

    public static boolean isOwn(TL_stars.SavedStarGift gift) {
        return gift instanceof Saved;
    }

    // Collections: Telegram's collections cannot hold AstraGram's gifts, so which are in one is kept here.

    private static ArrayList<Entry> collection(int account, long user, int id) {
        ArrayList<Entry> result = new ArrayList<>();
        JSONArray refs = user == self(account) ? map(account, "collections").optJSONArray("" + id) : null;
        for (int i = 0; refs != null && i < refs.length(); i++) {
            Entry entry = find(account, user, refs.optString(i));
            if (entry != null) {
                result.add(entry);
            }
        }
        return result;
    }

    /** Puts the own ones of {@code gifts} into a collection or takes them out; the rest, for Telegram, come back. */
    public static ArrayList<TL_stars.SavedStarGift> collect(int account, int id, ArrayList<TL_stars.SavedStarGift> gifts, boolean add) {
        ArrayList<TL_stars.SavedStarGift> rest = new ArrayList<>();
        ArrayList<String> own = new ArrayList<>();
        for (TL_stars.SavedStarGift gift : gifts) {
            if (gift instanceof Saved) {
                own.add(((Saved) gift).entry.ref());
            } else {
                rest.add(gift);
            }
        }
        if (own.isEmpty()) {
            return rest;
        }
        JSONObject all = map(account, "collections");
        JSONArray refs = all.optJSONArray("" + id);
        JSONArray result = add ? new JSONArray(own) : new JSONArray();
        for (int i = 0; refs != null && i < refs.length(); i++) {
            if (!own.contains(refs.optString(i))) {
                result.put(refs.optString(i));
            }
        }
        JSONObject places = map(account, "places");
        for (String ref : own) {
            if (places.optJSONObject("" + id) != null) {
                places.optJSONObject("" + id).remove(ref);
            }
        }
        put(all, "" + id, result);
        put(state(account), "collections", all);
        save(account);
        return rest;
    }

    // Who gave an upgraded gift: kept on it when the owner asked for that, as on the iPhone, on this device only.

    static boolean keepsOriginal(int account, String ref) {
        JSONArray refs = state(account).optJSONArray("original");
        for (int i = 0; refs != null && i < refs.length(); i++) {
            if (ref.equals(refs.optString(i))) {
                return true;
            }
        }
        return false;
    }

    static void setKeepsOriginal(int account, String ref, boolean keeps) {
        JSONArray refs = state(account).optJSONArray("original");
        JSONArray result = new JSONArray();
        for (int i = 0; refs != null && i < refs.length(); i++) {
            if (!ref.equals(refs.optString(i))) {
                result.put(refs.optString(i));
            }
        }
        if (keeps) {
            result.put(ref);
        }
        put(state(account), "original", result);
        save(account);
    }

    // The server.

    /** Sends a change (or only asks) and keeps what the answer says. `asked` are the people to look up. */
    static void request(int account, JSONObject body, long[] asked, AstraBot.Callback callback) {
        long user = self(account);
        JSONObject state = state(account);
        if (state.optBoolean("merge")) {
            // A new connection: the server may have gifts put on elsewhere, which this device's list must not wipe out.
            AstraBot.request(account, "/api/gifts", new JSONObject(), (object, status) -> {
                if (object == null || self(account) != user) {
                    callback.run(null, status);
                    return;
                }
                LinkedHashSet<String> all = new LinkedHashSet<>();
                JSONArray server = object.optJSONArray("mine");
                for (int i = 0; server != null && i < server.length(); i++) {
                    all.add(server.optString(i));
                }
                boolean unsent = false;
                for (long id : mine(account)) {
                    unsent |= all.size() < MAX && all.add("" + id);
                }
                put(state(account), "mine", new JSONArray(all));
                put(state(account), "unsent", unsent);
                state(account).remove("merge");
                save(account);
                request(account, body, asked, callback);
            });
            return;
        }
        int number = ++requests;
        boolean sendsMine = state.optBoolean("unsent");
        String list = String.valueOf(state.optJSONArray("mine"));
        if (sendsMine) {
            put(body, "gifts", state.optJSONArray("mine") == null ? new JSONArray() : state.optJSONArray("mine"));
        }
        if (asked.length > 0) {
            JSONArray check = new JSONArray();
            for (long id : asked) {
                check.put(id);
            }
            put(body, "check", check);
        }
        AstraOwn.addTo(account, body);
        AstraBot.request(account, "/api/gifts", body, (object, status) -> {
            if (object != null && self(account) == user) {
                if (list.equals(String.valueOf(state(account).optJSONArray("mine")))) {
                    if (sendsMine) {
                        put(state(account), "unsent", false);
                    }
                    if (number > storedRequest) {
                        storedRequest = number;
                        storeOwn(account, object);
                    }
                }
                storeOthers(account, object, asked);
                AstraOwn.noteSent(account, body, object);
                AstraPlus.store(account, object, asked);
                save(account);
                AstraOwn.takeIncoming(account, object.optJSONArray("gramIn"));
            }
            callback.run(object, status);
        });
    }

    private static void storeOwn(int account, JSONObject answer) {
        JSONObject state = state(account);
        for (String key : new String[]{"mine", "mineReceived"}) {
            if (answer.optJSONArray(key) != null) {
                JSONArray list = answer.optJSONArray(key);
                if (key.equals("mine")) {
                    JSONArray strings = new JSONArray();
                    for (int i = 0; i < list.length(); i++) {
                        strings.put(list.optString(i));
                    }
                    list = strings;
                }
                put(state, key, list);
            }
        }
        if (answer.optJSONObject("mineMeta") != null) {
            put(state, "mineMeta", answer.optJSONObject("mineMeta"));
        }
        JSONObject dates = map(account, "dates");
        for (long id : mine(account)) {
            if (!dates.has("" + id)) {
                put(dates, "" + id, AstraOwn.now());
            }
        }
        put(state, "dates", dates);
    }

    private static void storeOthers(int account, JSONObject answer, long[] asked) {
        for (String key : new String[]{"users", "usersDate", "usersMeta", "received"}) {
            JSONObject got = answer.optJSONObject(key);
            JSONObject kept = map(account, key);
            for (long id : asked) {
                kept.remove("" + id);
                if (got != null && got.has("" + id)) {
                    put(kept, "" + id, got.opt("" + id));
                }
            }
            put(state(account), key, kept);
        }
        long[] withSelf = java.util.Arrays.copyOf(asked, asked.length + 1);
        withSelf[asked.length] = self(account);
        AstraOwn.storeOthers(account, "worn", answer.optJSONObject("worn"), withSelf);
        AstraOwn.storeOthers(account, "premiumLooks", answer.optJSONObject("premiumLooks"), withSelf);
        AstraOwn.storeOthers(account, "ratings", answer.optJSONObject("ratings"), asked);
        AstraOwn.storeOthers(account, "profiles", answer.optJSONObject("profiles"), asked);
        AstraBadges.store(account, answer.optJSONArray("badges"), asked);
    }

    /** People in the chats and contacts: whose gifts, badges and looks are shown. */
    static long[] people(int account, int limit) {
        LinkedHashSet<Long> result = new LinkedHashSet<>();
        for (TLRPC.Dialog dialog : new ArrayList<>(MessagesController.getInstance(account).getAllDialogs())) {
            if (dialog.id > 0) {
                TLRPC.User user = MessagesController.getInstance(account).getUser(dialog.id);
                if (user != null && !user.bot && !UserObject.isUserSelf(user) && user.id != 777000) {
                    result.add(user.id);
                }
            }
        }
        for (TLRPC.TL_contact contact : new ArrayList<>(ContactsController.getInstance(account).contacts)) {
            result.add(contact.user_id);
        }
        result.remove(self(account));
        long[] ids = new long[Math.min(limit, result.size())];
        int i = 0;
        for (long id : result) {
            if (i < ids.length) {
                ids[i++] = id;
            }
        }
        return ids;
    }

    static void refresh(int account, boolean now) {
        if (!AstraBot.isLinked(account)) {
            return;
        }
        long time = SystemClock.elapsedRealtime();
        Long last = refreshed.get(account);
        if (last != null && time - last < (now ? 5000 : REFRESH)) {
            return;
        }
        refreshed.put(account, time);
        long[] people = people(account, 1200);
        for (int from = 0; from == 0 || from < people.length; from += 300) {
            long[] part = java.util.Arrays.copyOfRange(people, from, Math.min(people.length, from + 300));
            AndroidUtilities.runOnUIThread(() -> request(account, new JSONObject(), part, (object, status) -> {}), from * 10L);
        }
    }

    static void refreshAll() {
        for (int account = 0; account < UserConfig.MAX_ACCOUNT_COUNT; account++) {
            if (UserConfig.getInstance(account).isClientActivated()) {
                refresh(account, false);
            }
        }
    }

    private static final Runnable tick = new Runnable() {
        @Override
        public void run() {
            refreshAll();
            AndroidUtilities.runOnUIThread(this, 60000);
        }
    };

    static void start() {
        if (!started) {
            started = true;
            changed();
            AndroidUtilities.runOnUIThread(tick, 6000);
        }
    }

    /** A profile was opened: asks about this one person, at most every 20 seconds. */
    public static void lookUp(int account, long user) {
        if (user <= 0 || !AstraBot.isLinked(account)) {
            return;
        }
        String key = account + "_" + user;
        Long last = lookups.get(key);
        long time = SystemClock.elapsedRealtime();
        if (last != null && time - last < 20000) {
            return;
        }
        lookups.put(key, time);
        request(account, new JSONObject(), user == self(account) ? new long[0] : new long[]{user}, (object, status) -> {});
    }

    static void onLinked(long userId) {
        for (int account = 0; account < UserConfig.MAX_ACCOUNT_COUNT; account++) {
            if (self(account) == userId) {
                put(state(account), "merge", true);
                save(account);
            }
        }
    }

    static void onLogout(int account) {
        states.remove(account);
        parsed.clear();
        refreshed.remove(account);
        changed();
    }

    /** The rating and the other values a person set for themselves have changed. */
    static void sendProfile(int account) {
        if (AstraBot.isLinked(account)) {
            request(account, new JSONObject(), new long[0], (object, status) -> {});
        }
    }

    // Changes.

    enum Result {
        DONE, LIMIT, REFUSED, FAILED
    }

    interface Done {
        void run(Result result, JSONObject answer);
    }

    static void change(int account, JSONObject body, long[] asked, Done done) {
        if (AstraStudio.isStudio(account)) {
            JSONObject answer = AstraStudio.change(account, state(account), body);
            save(account);
            AndroidUtilities.runOnUIThread(() -> done.run(Result.DONE, answer), 700);
            return;
        }
        if (!AstraBot.isLinked(account)) {
            done.run(Result.FAILED, null);
            return;
        }
        request(account, body, asked, (object, status) -> done.run(object != null ? Result.DONE : status == 429 ? Result.LIMIT : status == 409 || status == 400 ? Result.REFUSED : Result.FAILED, object));
    }

    /** One of each kind is in the account's own list, which works without the server; more of a kind are kept there. */
    static void buy(int account, long gift, Done done) {
        ArrayList<Long> mine = mine(account);
        if (!mine.contains(gift)) {
            if (mine.size() >= MAX) {
                done.run(Result.LIMIT, null);
                return;
            }
            mine.add(gift);
            setMine(account, mine);
            done.run(Result.DONE, null);
            return;
        }
        change(account, AstraBot.json("send", AstraBot.json("to", self(account), "gift", "" + gift)), new long[0], (result, answer) -> {
            if (result != Result.FAILED) {
                done.run(result, answer);
                return;
            }
            // The answer may be lost and the gift be there.
            int before = entries(account, self(account)).size();
            request(account, new JSONObject(), new long[0], (object, status) -> done.run(object != null && entries(account, self(account)).size() > before ? Result.DONE : Result.FAILED, object));
        });
    }

    private static void setMine(int account, ArrayList<Long> ids) {
        JSONArray list = new JSONArray();
        JSONObject dates = map(account, "dates");
        for (long id : ids) {
            list.put("" + id);
            if (!dates.has("" + id)) {
                put(dates, "" + id, AstraOwn.now());
            }
        }
        for (Iterator<String> i = dates.keys(); i.hasNext(); ) {
            if (!ids.contains(Long.parseLong(i.next()))) {
                i.remove();
            }
        }
        put(state(account), "mine", list);
        put(state(account), "dates", dates);
        put(state(account), "unsent", true);
        save(account);
        if (AstraBot.isLinked(account)) {
            request(account, new JSONObject(), new long[0], (object, status) -> {});
        }
    }

    static void remove(int account, Entry entry, Done done) {
        if (entry.id == 0) {
            ArrayList<Long> mine = mine(account);
            mine.remove(entry.gift);
            JSONObject metas = map(account, "mineMeta");
            metas.remove("" + entry.gift);
            put(state(account), "mineMeta", metas);
            setMine(account, mine);
            done.run(Result.DONE, null);
        } else {
            change(account, AstraBot.json("hide", new JSONArray(Collections.singletonList(entry.id))), new long[0], done);
        }
    }

    static void give(int account, long to, long gift, String text, boolean anonymous, Done done) {
        HashSet<Long> before = new HashSet<>();
        for (Entry entry : entries(account, to)) {
            before.add(entry.id);
        }
        JSONObject send = AstraBot.json("to", to, "gift", "" + gift, "text", text, "anonymous", anonymous);
        change(account, AstraBot.json("send", send), new long[]{to}, (result, answer) -> {
            if (result == Result.DONE) {
                // Telling of an anonymous gift in the chat would name its giver.
                if (!anonymous) {
                    AstraGiftMessages.sendGift(account, to, gift, text);
                }
                done.run(result, answer);
            } else if (result != Result.FAILED) {
                done.run(result, answer);
            } else {
                // The answer may be lost and the gift be there: only a new gift of this account's counts.
                request(account, new JSONObject(), new long[]{to}, (object, status) -> {
                    boolean given = false;
                    for (Entry entry : object == null ? new ArrayList<Entry>() : entries(account, to)) {
                        given |= entry.gift == gift && entry.canTakeBack && !before.contains(entry.id);
                    }
                    if (given && !anonymous) {
                        AstraGiftMessages.sendGift(account, to, gift, text);
                    }
                    done.run(given ? Result.DONE : Result.FAILED, object);
                });
            }
        });
    }

    /** What an ordinary gift is exchanged for, by Telegram's rule. */
    static long worth(int account, Entry entry) {
        TL_stars.StarGift gift = AstraGiftCatalog.gift(account, entry.gift);
        return gift == null ? 0 : gift.convert_stars > 0 ? gift.convert_stars : gift.stars * 85 / 100;
    }

    /** Exchanges the gift for the own Stars. */
    static void convert(int account, Entry entry, Done done) {
        long worth = worth(account, entry);
        TL_stars.StarGift gift = AstraGiftCatalog.gift(account, entry.gift);
        remove(account, entry, (result, answer) -> {
            if (result == Result.DONE) {
                AstraOwn.giveStarsBack(account, worth);
                AstraOwn.noteStars(account, "converted", worth, entry.anonymous ? 0 : entry.from, gift == null ? "" : gift.title);
            }
            done.run(result, answer);
        });
    }

    static void setMeta(int account, Entry entry, String key, boolean value, Done done) {
        change(account, AstraBot.json("meta", new JSONArray().put(AstraBot.json("ref", entry.ref(), key, value))), new long[0], done);
    }

    static void wear(int account, Entry entry, Done done) {
        change(account, AstraBot.json("wear", entry == null ? JSONObject.NULL : AstraBot.json("ref", entry.ref())), new long[0], done);
    }

    static void takeBack(int account, long from, Entry entry, Done done) {
        change(account, AstraBot.json("takeBack", entry.id), new long[]{from}, done);
    }

    static void transfer(int account, Entry entry, long to, String text, boolean anonymous, Done done) {
        change(account, AstraBot.json("transfer", AstraBot.json("ref", entry.ref(), "to", to, "text", text, "anonymous", anonymous)), new long[]{to}, (result, answer) -> {
            if (result == Result.DONE && !anonymous) {
                AstraGiftMessages.sendGift(account, to, entry.gift, text);
            }
            done.run(result, answer);
        });
    }

    static void setNumber(int account, Entry entry, long number, Done done) {
        change(account, AstraBot.json("number", AstraBot.json("ref", entry.ref(), "n", number)), new long[0], done);
    }

    /** How often a variant comes, in thousandths or as a share for the named rarities. */
    static int weight(TL_stars.StarGiftAttribute attribute) {
        if (attribute.rarity instanceof TL_stars.TL_starGiftAttributeRarityUncommon) {
            return 50;
        } else if (attribute.rarity instanceof TL_stars.TL_starGiftAttributeRarityRare) {
            return 20;
        } else if (attribute.rarity instanceof TL_stars.TL_starGiftAttributeRarityEpic) {
            return 8;
        } else if (attribute.rarity instanceof TL_stars.TL_starGiftAttributeRarityLegendary) {
            return 3;
        }
        return Math.max(1, attribute.getRarityPermille());
    }

    private static String pick(ArrayList<TL_stars.StarGiftAttribute> all) {
        int total = 0;
        for (TL_stars.StarGiftAttribute each : all) {
            total += weight(each);
        }
        if (total == 0) {
            return null;
        }
        int roll = Utilities.random.nextInt(total);
        for (TL_stars.StarGiftAttribute each : all) {
            roll -= weight(each);
            if (roll < 0) {
                return each.name;
            }
        }
        return null;
    }

    private static ArrayList<TL_stars.StarGiftAttribute> of(ArrayList<TL_stars.StarGiftAttribute> all, Class<?> type) {
        ArrayList<TL_stars.StarGiftAttribute> result = new ArrayList<>();
        for (TL_stars.StarGiftAttribute each : all) {
            if (type.isInstance(each)) {
                result.add(each);
            }
        }
        return result;
    }

    /** REFUSED: the gift has no unique versions. */
    static void upgrade(int account, Entry entry, Done done) {
        AstraGiftCatalog.attributes(account, entry.gift, all -> {
            ArrayList<TL_stars.StarGiftAttribute> models = of(all, TL_stars.starGiftAttributeModel.class);
            models.removeIf(each -> each.crafted);
            String model = pick(models);
            String pattern = pick(of(all, TL_stars.starGiftAttributePattern.class));
            String backdrop = pick(of(all, TL_stars.starGiftAttributeBackdrop.class));
            if (model == null || pattern == null || backdrop == null) {
                done.run(Result.REFUSED, null);
                return;
            }
            change(account, AstraBot.json("upgrade", AstraBot.json("ref", entry.ref(), "model", model, "pattern", pattern, "backdrop", backdrop)), new long[0],
                (result, answer) -> done.run(result == Result.DONE && answer.optJSONObject("upgraded") != null ? Result.DONE : Result.FAILED, answer));
        });
    }

    /** The first gift gets a model only crafting gives; the others are used up, and without luck all of them. */
    static void craft(int account, ArrayList<Entry> gifts, Done done) {
        Entry first = gifts.get(0);
        if (gifts.size() < MIN_CRAFT || gifts.size() > MAX_CRAFT || first.look == null) {
            done.run(Result.FAILED, null);
            return;
        }
        AstraGiftCatalog.attributes(account, first.gift, all -> {
            ArrayList<TL_stars.StarGiftAttribute> usual = of(all, TL_stars.starGiftAttributeModel.class);
            ArrayList<TL_stars.StarGiftAttribute> models = new ArrayList<>(usual);
            models.removeIf(each -> !each.crafted);
            if (models.isEmpty()) {
                // Telegram has none for this gift: the rarest quarter of its usual ones.
                usual.sort((a, b) -> weight(a) - weight(b));
                models.addAll(usual.subList(0, Math.min(usual.size(), Math.max(3, usual.size() / 4))));
            }
            ArrayList<TL_stars.StarGiftAttribute> others = new ArrayList<>(models);
            others.removeIf(each -> first.look.optString("m").equals(each.name));
            String model = pick(others.isEmpty() ? models : others);
            if (model == null) {
                done.run(Result.REFUSED, null);
                return;
            }
            JSONArray refs = new JSONArray();
            for (Entry each : gifts) {
                refs.put(each.ref());
            }
            JSONObject craft = AstraBot.json("v", 2, "refs", refs, "model", model, "pattern", passedOn(gifts, "p", of(all, TL_stars.starGiftAttributePattern.class)),
                "backdrop", passedOn(gifts, "b", of(all, TL_stars.starGiftAttributeBackdrop.class)));
            change(account, AstraBot.json("craft", craft), new long[0], (result, answer) -> done.run(result == Result.DONE && answer.optJSONObject("crafted") != null ? Result.DONE : Result.FAILED, answer));
        });
    }

    private static final int[][] PASSED = {{90}, {80, 200}, {70, 190, 460}, {60, 180, 450, 1000}};

    /** A gift of the same kind may pass its pattern or backdrop on, with Telegram's chances; otherwise any comes. */
    private static String passedOn(ArrayList<Entry> gifts, String part, ArrayList<TL_stars.StarGiftAttribute> all) {
        java.util.LinkedHashMap<String, Integer> counts = new java.util.LinkedHashMap<>();
        for (Entry each : gifts) {
            if (each.gift == gifts.get(0).gift && each.look != null) {
                String name = each.look.optString(part);
                counts.put(name, (counts.containsKey(name) ? counts.get(name) : 0) + 1);
            }
        }
        int roll = Utilities.random.nextInt(1000);
        for (java.util.Map.Entry<String, Integer> each : counts.entrySet()) {
            roll -= PASSED[gifts.size() - 1][each.getValue() - 1];
            if (roll < 0) {
                return each.getKey();
            }
        }
        return all.isEmpty() ? gifts.get(0).look.optString(part) : all.get(Utilities.random.nextInt(all.size())).name;
    }
}
