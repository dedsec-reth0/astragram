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
import org.telegram.messenger.utils.tlutils.TLStarGiftAttributeHelper;
import org.telegram.tgnet.TLRPC;
import org.telegram.tgnet.tl.TL_stars;
import org.telegram.tlgen.*;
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
    public static class Saved extends TLGen_SavedStarGift_savedStarGift {
        public Entry entry;
        public long owner;
    }

    // A message with a gift's card is built off the main thread and asks for these two: only with this class locked.
    private static final HashMap<Long, JSONObject> states = new HashMap<>();
    private static final HashMap<String, ArrayList<Entry>> parsed = new HashMap<>();
    private static final HashMap<String, Long> lookups = new HashMap<>();
    private static final HashMap<Integer, Long> refreshed = new HashMap<>();
    private static final long[] RETRIES = {3000, 15000, 60000, 300000};
    /** How many times in a row the server did not answer. */
    private static final HashMap<Integer, Integer> failures = new HashMap<>();
    /** The accounts whose chats had not come from Telegram yet when their people were asked about. */
    private static final HashSet<Integer> alone = new HashSet<>();
    private static final ArrayList<WeakReference<StarsController.GiftsList>> lists = new ArrayList<>();
    public static final ArrayList<Runnable> listeners = new ArrayList<>();
    private static final int[] requests = new int[UserConfig.MAX_ACCOUNT_COUNT];
    private static final int[] storedRequest = new int[UserConfig.MAX_ACCOUNT_COUNT];
    /** The second try of a change that did not reach the server, 30 seconds later. */
    private static final JSONObject[] retries = new JSONObject[UserConfig.MAX_ACCOUNT_COUNT];
    private static boolean started;
    private static boolean notifying;

    static SharedPreferences prefs() {
        return ApplicationLoader.applicationContext.getSharedPreferences("astragram_gifts", Context.MODE_PRIVATE);
    }

    private static long self(int account) {
        return UserConfig.getInstance(account).getClientUserId();
    }

    /** What the account's server understands: 2 from January 2027 on, 1 before that and until it has answered. */
    static int api(int account) {
        return AstraBot.prefs().getInt("api" + self(account), 1);
    }

    static boolean isApiKnown(int account) {
        return AstraBot.prefs().contains("api" + self(account));
    }

    /** queue: own gifts put on or taken off that the server has not confirmed; lost: what may bring Stars back, see {@link #settle}. mine, dates, mineMeta, mineReceived, users, usersDate, usersMeta, received, unsent, merge, collections. */
    static synchronized JSONObject state(int account) {
        long user = self(account);
        JSONObject state = states.get(user);
        if (state == null) {
            try {
                state = new JSONObject(prefs().getString("" + user, "{}"));
            } catch (Exception e) {
                state = new JSONObject();
            }
            if (state.optBoolean("unsent")) {
                put(state, "merge", true); // since then another device may have changed the server's list
            }
            states.put(user, state);
        }
        return state;
    }

    static synchronized void save(int account) {
        prefs().edit().putString("" + self(account), state(account).toString()).apply();
        parsed.clear();
        changed();
    }

    private static JSONObject map(int account, String key) {
        JSONObject result = state(account).optJSONObject(key);
        return result == null ? new JSONObject() : result;
    }

    private static synchronized void put(JSONObject object, String key, Object value) {
        try {
            object.put(key, value);
        } catch (Exception ignore) {
        }
    }

    private static final int[] catalogs = new int[UserConfig.MAX_ACCOUNT_COUNT];

    /** Telegram's catalog has loaded: until then no gift could be shown. */
    public static void catalogLoaded(int account, int size) {
        if (catalogs[account] == size) {
            return;
        }
        catalogs[account] = size;
        synchronized (AstraGifts.class) {
            parsed.clear();
        }
        changed();
        if (AstraGiftMessages.isWaiting(account)) {
            AstraGiftMessages.confirmedChanged(account);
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

    public static synchronized ArrayList<Entry> entries(int account, long user) {
        String key = self(account) + "_" + user;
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

    /** The gift this account gave with a message of {@code date}, while it can be taken back; null otherwise. */
    static Entry given(int account, long user, long gift, int date) {
        Entry found = null;
        for (Entry entry : entries(account, user)) {
            if (entry.canTakeBack && entry.gift == gift && Math.abs(entry.date - date) <= 600 && (found == null || Math.abs(entry.date - date) < Math.abs(found.date - date))) {
                found = entry;
            }
        }
        return found;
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
        ArrayList<TLGen_StarGiftAttribute> all = AstraGiftCatalog.known(account, id);
        if (all == null) {
            AstraGiftCatalog.attributes(account, id, list -> {
                if (!list.isEmpty()) {
                    synchronized (AstraGifts.class) {
                        parsed.clear();
                    }
                    changed();
                }
            });
            return null;
        }
        TLGen_StarGiftAttribute model = null, pattern = null, backdrop = null;
        for (TLGen_StarGiftAttribute each : all) {
            if (each instanceof TLGen_StarGiftAttribute_starGiftAttributeModel && look.optString("m").equals(each.name)) {
                model = each;
            } else if (each instanceof TLGen_StarGiftAttribute_starGiftAttributePattern && look.optString("p").equals(each.name)) {
                pattern = each;
            } else if (each instanceof TLGen_StarGiftAttribute_starGiftAttributeBackdrop && look.optString("b").equals(each.name)) {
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
        TLGen_Peer_peerUser peer = new TLGen_Peer_peerUser();
        peer.user_id = owner;
        result.owner_id = peer;
        result.flags |= 1;
        return result;
    }

    static long savedId(Entry entry) {
        return Long.MIN_VALUE | (entry.id == 0 ? entry.gift : entry.id);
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
            saved.from_id = new TLGen_Peer_peerUser();
            saved.from_id.user_id = from;
            saved.flags |= 2;
        }
        if (!TextUtils.isEmpty(entry.text)) {
            saved.message = new TLRPC.TL_textWithEntities();
            saved.message.text = entry.text;
            saved.flags |= 4;
        }
        // Tells the own gifts from one another where Telegram compares gifts by their ids.
        saved.saved_id = savedId(entry);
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
                TLGen_StarGiftAttribute_starGiftAttributeOriginalDetails details = new TLGen_StarGiftAttribute_starGiftAttributeOriginalDetails();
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
        for (Iterator<TLGen_SavedStarGift> i = list.gifts.iterator(); i.hasNext(); ) {
            TLGen_SavedStarGift gift = i.next();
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
        for (TLGen_SavedStarGift gift : list.gifts) {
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
    private static long order(StarsController.GiftsList list, TLGen_SavedStarGift saved) {
        if (list.sort_by_date) {
            return saved.date;
        }
        if (saved instanceof Saved) {
            Saved own = (Saved) saved;
            JSONObject prices = own.entry.look == null || own.owner != self(list.currentAccount) ? null : AstraOwn.values(list.currentAccount).optJSONObject("giftPrices");
            long price = prices == null ? 0 : prices.optLong(own.entry.ref());
            if (price > 0) {
                // The own price of an upgraded gift, above what the ordinary ones cost.
                return (1L << 40) + Math.min(price, 1L << 60);
            }
            TL_stars.StarGift gift = AstraGiftCatalog.gift(list.currentAccount, own.entry.gift);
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
            TLGen_SavedStarGift gift = list.gifts.get(i);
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

    public static boolean isOwn(TLGen_SavedStarGift gift) {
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
    public static ArrayList<TLGen_SavedStarGift> collect(int account, int id, ArrayList<TLGen_SavedStarGift> gifts, boolean add) {
        ArrayList<TLGen_SavedStarGift> rest = new ArrayList<>();
        ArrayList<String> own = new ArrayList<>();
        for (TLGen_SavedStarGift gift : gifts) {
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

    /** For the transfer file: the refs in the order they are shown in, by the collection's ID. */
    static JSONObject collectionsToTransfer(int account) {
        JSONObject result = new JSONObject(), all = map(account, "collections");
        for (Iterator<String> i = all.keys(); i.hasNext(); ) {
            String id = i.next();
            ArrayList<String> refs = new ArrayList<>();
            for (Entry entry : collection(account, self(account), Integer.parseInt(id))) {
                refs.add(entry.ref());
            }
            JSONObject places = map(account, "places").optJSONObject(id);
            if (places != null) {
                Collections.sort(refs, (a, b) -> Integer.compare(places.optInt(a, -1), places.optInt(b, -1)));
            }
            if (!refs.isEmpty()) {
                put(result, id, new JSONArray(refs));
            }
        }
        return result;
    }

    static void replaceCollections(int account, JSONObject from) {
        JSONObject all = new JSONObject(), places = map(account, "places");
        for (Iterator<String> i = from.keys(); i.hasNext() && all.length() < 200; ) {
            String id = i.next();
            JSONArray refs = from.optJSONArray(id);
            LinkedHashSet<String> valid = new LinkedHashSet<>();
            for (int j = 0; refs != null && j < refs.length() && valid.size() < 2000; j++) {
                if (refs.optString(j).matches("[or][1-9][0-9]{0,18}")) {
                    valid.add(refs.optString(j));
                }
            }
            if (id.matches("[1-9][0-9]{0,8}") && !valid.isEmpty()) {
                put(all, id, new JSONArray(valid));
                places.remove(id);
            }
        }
        put(state(account), "collections", all);
        save(account);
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
                applyQueue(account, all);
                put(state(account), "mine", new JSONArray(all));
                put(state(account), "unsent", unsent);
                state(account).remove("merge");
                save(account);
                request(account, body, asked, callback);
            });
            return;
        }
        int number = ++requests[account], looks = AstraPlus.revision;
        boolean sendsMine = state.optBoolean("unsent") && !body.has("own") && !body.has("gifts");
        String list = String.valueOf(state.optJSONArray("mine"));
        if (sendsMine) {
            put(body, "gifts", state.optJSONArray("mine") == null ? new JSONArray() : state.optJSONArray("mine"));
            JSONArray queue = state.optJSONArray("queue");
            for (int i = 0; queue != null && i < queue.length(); i++) {
                put(queue.optJSONObject(i), "again", true); // it goes with the list too
            }
        }
        if (asked.length > 0) {
            JSONArray check = new JSONArray();
            for (long id : asked) {
                check.put(id);
            }
            put(body, "check", check);
        }
        boolean isRestored = AstraOwn.isRestored(account);
        if (isRestored) {
            AstraOwn.addTo(account, body);
        }
        AstraBot.request(account, "/api/gifts", body, (object, status) -> {
            if (object != null && self(account) == user) {
                boolean isNew = false;
                if (api(account) != Math.max(1, object.optInt("api"))) {
                    AstraBot.prefs().edit().putInt("api" + user, Math.max(1, object.optInt("api"))).apply();
                }
                // The changes made since are put over the server's list; a list that is unsent as a whole stays.
                if (!state(account).optBoolean("unsent") || list.equals(String.valueOf(state(account).optJSONArray("mine")))) {
                    if (sendsMine) {
                        put(state(account), "unsent", false);
                        isNew = true;
                    }
                    if (number > storedRequest[account]) {
                        storedRequest[account] = number;
                        isNew |= storeOwn(account, object);
                    }
                }
                isNew |= storeOthers(account, object, asked);
                AstraOwn.noteSent(account, body, object);
                AstraPlus.store(account, object, asked, looks);
                if (isNew) {
                    save(account);
                }
                if (!isRestored && !AstraOwn.isRestored(account)) {
                    AstraOwn.restore(account, object);
                    AndroidUtilities.runOnUIThread(() -> sendProfile(account));
                }
                AstraOwn.takeIncoming(account, object.optJSONArray("gramIn"), object.optLong("gramSeen"));
                if (isNew && AstraGiftMessages.isWaiting(account)) {
                    AstraGiftMessages.confirmedChanged(account);
                }
            } else if (object == null && sendsMine) {
                put(state(account), "merge", true);
                retryMine(account, user, body);
            }
            callback.run(object, status);
        });
    }

    /** The own gifts did not get to the server: once more in 30 seconds. */
    private static void retryMine(int account, long user, JSONObject failed) {
        if (retries[account] != null) {
            if (retries[account] == failed) {
                retries[account] = null;
            }
            return;
        }
        JSONObject body = new JSONObject();
        retries[account] = body;
        AndroidUtilities.runOnUIThread(() -> {
            if (self(account) != user || !AstraBot.isLinked(account) || !state(account).optBoolean("unsent")) {
                retries[account] = null;
                return;
            }
            request(account, body, new long[0], (object, status) -> {
                if (object != null) {
                    retries[account] = null;
                }
            });
        }, 30000);
    }

    private static boolean isSame(Object a, Object b) {
        return a == b || a != null && b != null && a.toString().equals(b.toString());
    }

    /** Whether the answer has anything new, as the next one. */
    private static synchronized boolean storeOwn(int account, JSONObject answer) {
        JSONObject state = state(account);
        boolean isNew = false;
        for (String key : new String[]{"mine", "mineReceived"}) {
            if (answer.optJSONArray(key) != null) {
                JSONArray list = answer.optJSONArray(key);
                if (key.equals("mine")) {
                    LinkedHashSet<String> strings = new LinkedHashSet<>();
                    for (int i = 0; i < list.length(); i++) {
                        strings.add(list.optString(i));
                    }
                    applyQueue(account, strings);
                    list = new JSONArray(strings);
                }
                isNew |= !isSame(state.opt(key), list);
                put(state, key, list);
            }
        }
        if (answer.optJSONObject("mineMeta") != null) {
            isNew |= !isSame(state.opt("mineMeta"), answer.opt("mineMeta"));
            put(state, "mineMeta", answer.optJSONObject("mineMeta"));
        }
        JSONObject dates = map(account, "dates");
        for (long id : mine(account)) {
            if (!dates.has("" + id)) {
                put(dates, "" + id, AstraOwn.now());
                isNew = true;
            }
        }
        put(state, "dates", dates);
        return isNew;
    }

    private static synchronized boolean storeOthers(int account, JSONObject answer, long[] asked) {
        boolean isNew = false;
        for (String key : new String[]{"users", "usersDate", "usersMeta", "received"}) {
            JSONObject got = answer.optJSONObject(key);
            JSONObject kept = map(account, key);
            for (long id : asked) {
                Object value = got == null ? null : got.opt("" + id);
                if (!isSame(kept.opt("" + id), value)) {
                    isNew = true;
                    kept.remove("" + id);
                    if (value != null) {
                        put(kept, "" + id, value);
                    }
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
        return isNew;
    }

    /** People in the chats and contacts: whose gifts, badges and looks are shown. */
    static long[] people(int account, int limit) {
        LinkedHashSet<Long> result = new LinkedHashSet<>();
        for (TLGen_Dialog dialog : new ArrayList<>(MessagesController.getInstance(account).getAllDialogs())) {
            if (dialog.id > 0) {
                TLGen_User user = MessagesController.getInstance(account).getUser(dialog.id);
                if (user != null && !user.bot && !UserObject.isUserSelf(user) && user.id != 777000) {
                    result.add(user.id);
                }
            }
        }
        for (TLGen_Contact contact : new ArrayList<>(ContactsController.getInstance(account).contacts)) {
            result.add(contact.user_id);
        }
        result.remove(self(account));
        if (!result.isEmpty()) { // without the chats it counts as not loaded yet
            LinkedHashSet<Long> all = new LinkedHashSet<>(opened(account));
            all.addAll(result);
            result = all;
        }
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
        if (last != null && time - last < (now || alone.contains(account) && people(account, 1).length > 0 ? 5000 : REFRESH)) {
            return;
        }
        refreshed.put(account, time);
        flush(account, null);
        long[] people = people(account, 1200);
        if (people.length == 0) {
            alone.add(account);
        } else {
            alone.remove(account);
        }
        boolean[] tooMany = new boolean[1];
        long[][] first = new long[1][];
        for (int from = 0; from == 0 || from < people.length; from += 300) {
            long[] part = java.util.Arrays.copyOfRange(people, from, Math.min(people.length, from + 300));
            if (from == 0) {
                first[0] = part;
            }
            AndroidUtilities.runOnUIThread(() -> request(account, new JSONObject(), part, (object, status) -> {
                if (object != null) {
                    failures.remove(account);
                    if (part == first[0]) {
                        AstraOwn.settleGram(account);
                        settle(account);
                    }
                } else if (status != 429) {
                    again(account, time);
                } else if (!tooMany[0]) {
                    tooMany[0] = true;
                    // Too many people were asked about this hour, on all devices: the own values come without them.
                    sendProfile(account);
                }
            }), from * 10L);
        }
    }

    /** No network yet, or the server does not know the new token for a moment: soon again, not in half an hour. */
    private static void again(int account, long time) {
        Long last = refreshed.get(account);
        if (last == null || last != time) {
            return;
        }
        int count = failures.containsKey(account) ? failures.get(account) : 0;
        failures.put(account, count + 1);
        long delay = RETRIES[Math.min(count, RETRIES.length - 1)];
        refreshed.put(account, time - REFRESH + (SystemClock.elapsedRealtime() - time) + delay);
        AndroidUtilities.runOnUIThread(() -> refresh(account, false), delay + 50);
    }

    static void refreshAll() {
        for (int account = 0; account < UserConfig.MAX_ACCOUNT_COUNT; account++) {
            if (UserConfig.getInstance(account).isClientActivated()) {
                refresh(account, false);
                AstraOwn.recheckUsernames(account);
            }
        }
    }

    private static final Runnable tick = new Runnable() {
        @Override
        public void run() {
            if (!ApplicationLoader.mainInterfacePaused) { // a return to the app asks by itself
                refreshAll();
            }
            AstraBadges.syncIfOld(false);
            AstraLooks.dropEnded();
            AndroidUtilities.runOnUIThread(this, 60000);
        }
    };

    static void start() {
        if (!started) {
            started = true;
            AstraOwn.startCounting();
            changed();
            AndroidUtilities.runOnUIThread(tick, 6000);
        }
    }

    private static final HashMap<Long, ArrayList<Long>> opened = new HashMap<>();
    private static final int MAX_OPENED = 200;

    /** The people whose profiles were opened last, the newest first: they may be in no chat. */
    private static ArrayList<Long> opened(int account) {
        ArrayList<Long> result = opened.get(self(account));
        if (result == null) {
            result = new ArrayList<>();
            for (String id : prefs().getString("opened" + self(account), "").split(",")) {
                if (!id.isEmpty()) {
                    result.add(Long.parseLong(id));
                }
            }
            opened.put(self(account), result);
        }
        return result;
    }

    private static void noteOpened(int account, long user) {
        TLGen_User found = MessagesController.getInstance(account).getUser(user);
        ArrayList<Long> all = opened(account);
        if (user == self(account) || user == 777000 || found != null && found.bot || !all.isEmpty() && all.get(0) == user) {
            return;
        }
        all.remove(user);
        all.add(0, user);
        while (all.size() > MAX_OPENED) {
            all.remove(all.size() - 1);
        }
        prefs().edit().putString("opened" + self(account), TextUtils.join(",", all)).apply();
    }

    /** A profile was opened: asks about this one person, at most every 20 seconds. */
    public static void lookUp(int account, long user) {
        if (user <= 0 || !AstraBot.isLinked(account)) {
            return;
        }
        noteOpened(account, user);
        String key = account + "_" + user;
        Long last = lookups.get(key);
        long time = SystemClock.elapsedRealtime();
        boolean own = user == self(account);
        // The own look may have been changed on another device just now.
        if (last != null && time - last < (own && AstraPlus.look(account, user) != null ? 5000 : 20000)) {
            return;
        }
        lookups.put(key, time);
        request(account, new JSONObject(), own ? new long[0] : new long[]{user}, (object, status) -> {
            if (object == null) {
                lookups.remove(key);
            }
        });
    }

    /** On a return to the app and in Settings: the own look, when it may be another one now. */
    public static void lookUpOwn(int account) {
        long user = self(account);
        if (user != 0 && AstraBot.isLinked(account)) {
            lookUp(account, user);
        }
    }

    /** The account picks a status of its own: a worn gift must not hide it, on this device and for others. */
    public static void onOwnStatus(int account) {
        if (wornRef(account) == null) {
            return;
        }
        AstraOwn.storeOthers(account, "worn", new JSONObject(), new long[]{self(account)});
        changed();
        wear(account, null, (result, answer) -> {});
    }

    static void onLinked(long userId) {
        for (int account = 0; account < UserConfig.MAX_ACCOUNT_COUNT; account++) {
            if (self(account) == userId) {
                put(state(account), "merge", true);
                save(account);
                int current = account;
                // Whoever connected the account, its gifts and its look come at once.
                AndroidUtilities.runOnUIThread(() -> {
                    refresh(current, true);
                    AstraBadges.onLinked(current);
                }, 300);
            }
        }
    }

    static void onLogout(int account) {
        synchronized (AstraGifts.class) {
            states.remove(self(account));
            parsed.clear();
        }
        refreshed.remove(account);
        failures.remove(account);
        alone.remove(account);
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
        long user = self(account);
        boolean isGram = body.has("gram");
        // The change may be of a gift the server does not have yet.
        flush(account, () -> {
            if (self(account) != user) {
                done.run(Result.FAILED, null);
                return;
            }
            request(account, body, asked, (object, status) -> done.run(object != null ? Result.DONE : status == 429 ? Result.LIMIT : status == 409 || status == 400 ? Result.REFUSED : Result.FAILED,
                object == null && isGram && status == 409 ? AstraBot.json("isKeyUsed", true) : object));
        });
    }

    // The own list: the server gets each change and not the list, which another device may have changed meanwhile.

    private static final boolean[] flushing = new boolean[UserConfig.MAX_ACCOUNT_COUNT], flushLater = new boolean[UserConfig.MAX_ACCOUNT_COUNT];
    private static final HashMap<Integer, ArrayList<Runnable>> afterFlush = new HashMap<>();

    private static void applyQueue(int account, LinkedHashSet<String> list) {
        JSONArray queue = state(account).optJSONArray("queue");
        for (int i = 0; queue != null && i < queue.length(); i++) {
            JSONObject each = queue.optJSONObject(i);
            if (each.has("add")) {
                list.add(each.optString("add"));
            } else {
                list.remove(each.optString("remove"));
            }
        }
    }

    private static void endFlush(int account) {
        ArrayList<Runnable> waiting = afterFlush.remove(account);
        for (int i = 0; waiting != null && i < waiting.size(); i++) {
            waiting.get(i).run();
        }
    }

    private static void flushed(int account) {
        JSONArray queue = state(account).optJSONArray("queue");
        if (queue != null) {
            queue.remove(0);
        }
        save(account);
        flush(account, null);
    }

    private static void flushAgain(int account, JSONObject change) {
        put(change, "again", true);
        save(account);
        endFlush(account);
        if (!flushLater[account]) {
            flushLater[account] = true;
            AndroidUtilities.runOnUIThread(() -> {
                flushLater[account] = false;
                flush(account, null);
            }, 30000);
        }
    }

    /** Sends what was put on and taken off, one by one, then runs {@code then}, also when there was no answer. */
    private static void flush(int account, Runnable then) {
        if (then != null) {
            if (!afterFlush.containsKey(account)) {
                afterFlush.put(account, new ArrayList<>());
            }
            afterFlush.get(account).add(then);
        }
        if (flushing[account]) {
            return;
        }
        JSONArray queue = state(account).optJSONArray("queue");
        if (queue == null || queue.length() == 0 || !AstraBot.isLinked(account)) {
            endFlush(account);
            return;
        }
        flushing[account] = true;
        long user = self(account);
        JSONObject change = queue.optJSONObject(0);
        boolean adds = change.has("add");
        String gift = change.optString(adds ? "add" : "remove");
        boolean again = change.optBoolean("again");
        put(change, "again", true); // the app may be closed before the answer
        save(account);
        request(account, AstraBot.json("own", AstraBot.json(adds ? "add" : "remove", gift)), new long[0], (object, status) -> {
            if (self(account) != user) {
                flushing[account] = false;
                endFlush(account);
                return;
            }
            JSONObject own = object == null ? null : object.optJSONObject("own");
            if (object != null && own == null) {
                // An older server changed nothing and told its list, which is here now with the changes over it.
                request(account, AstraBot.json("gifts", state(account).optJSONArray("mine")), new long[0], (old, oldStatus) -> {
                    flushing[account] = false;
                    if (self(account) != user) {
                        endFlush(account);
                    } else if (old != null) {
                        flushed(account);
                    } else {
                        flushAgain(account, change);
                    }
                });
                return;
            }
            flushing[account] = false;
            if (own != null) {
                boolean had = adds && !own.optBoolean("changed", true) && !again;
                flushed(account);
                if (had) { // another device put it on before: this one is one more of the kind
                    buyMore(account, Long.parseLong(gift), (result, answer) -> {
                        if (result != Result.DONE && self(account) == user) {
                            refund(account, change);
                        }
                    });
                }
            } else if (status == 429 || status == 400) {
                if (adds) {
                    ArrayList<Long> mine = mine(account);
                    mine.remove(Long.valueOf(Long.parseLong(gift)));
                    storeMine(account, mine);
                    refund(account, change);
                }
                flushed(account);
            } else {
                flushAgain(account, change);
            }
        });
    }

    private static void refund(int account, JSONObject change) {
        AstraOwn.giveStarsBack(account, change.optLong("stars"));
        AstraOwn.noteStars(account, "returned", change.optLong("stars"), 0, change.optString("title"));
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
            TL_stars.StarGift bought = AstraGiftCatalog.gift(account, gift);
            // With the price: Telegram's catalog may not be there when the Stars have to come back.
            setMine(account, mine, AstraBot.json("add", "" + gift, "stars", bought == null ? 0 : bought.stars, "title", bought == null || bought.title == null ? "" : bought.title));
            done.run(Result.DONE, null);
            return;
        }
        buyMore(account, gift, done);
    }

    private static void buyMore(int account, long gift, Done done) {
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

    private static void setMine(int account, ArrayList<Long> ids, JSONObject change) {
        storeMine(account, ids);
        if (AstraBot.isLinked(account)) {
            JSONArray queue = state(account).optJSONArray("queue");
            put(state(account), "queue", (queue == null ? new JSONArray() : queue).put(change));
            save(account);
            flush(account, null);
        } else {
            put(state(account), "unsent", true);
            save(account);
        }
    }

    private static void storeMine(int account, ArrayList<Long> ids) {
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
    }

    /** These gifts are gone: one of the same kind got later must not have their price, collection and giver. */
    private static void forget(int account, java.util.List<String> refs) {
        JSONObject prices = AstraOwn.values(account).optJSONObject("giftPrices"), left = AstraPlusArt.copy(prices);
        JSONObject collections = map(account, "collections"), places = map(account, "places");
        for (String ref : refs) {
            left.remove(ref);
            setKeepsOriginal(account, ref, false);
            AstraCard.forget(account, ref);
            for (Iterator<String> i = places.keys(); i.hasNext(); ) {
                JSONObject place = places.optJSONObject(i.next());
                if (place != null) {
                    place.remove(ref);
                }
            }
        }
        for (Iterator<String> i = collections.keys(); i.hasNext(); ) {
            String id = i.next();
            JSONArray kept = new JSONArray(), all = collections.optJSONArray(id);
            for (int j = 0; all != null && j < all.length(); j++) {
                if (!refs.contains(all.optString(j))) {
                    kept.put(all.optString(j));
                }
            }
            put(collections, id, kept);
        }
        if (prices != null && left.length() < prices.length()) {
            AstraOwn.set(account, "giftPrices", left.length() == 0 ? null : left);
        }
        save(account);
    }

    static void remove(int account, Entry entry, Done done) {
        if (entry.id == 0) {
            ArrayList<Long> mine = mine(account);
            mine.remove(entry.gift);
            JSONObject metas = map(account, "mineMeta");
            metas.remove("" + entry.gift);
            put(state(account), "mineMeta", metas);
            forget(account, Collections.singletonList(entry.ref()));
            setMine(account, mine, AstraBot.json("remove", "" + entry.gift));
            done.run(Result.DONE, null);
        } else {
            change(account, AstraBot.json("hide", new JSONArray(Collections.singletonList(entry.id))), new long[0], done);
        }
    }

    private static HashSet<Long> ids(int account, long user) {
        HashSet<Long> result = new HashSet<>();
        for (Entry entry : entries(account, user)) {
            result.add(entry.id);
        }
        return result;
    }

    /** The answer may be lost and the gift be there: only a new gift of this account's counts. */
    private static void checkGiven(int account, long to, long gift, HashSet<Long> before, Done done) {
        request(account, new JSONObject(), new long[]{to}, (object, status) -> {
            boolean given = false;
            for (Entry entry : object == null ? new ArrayList<Entry>() : entries(account, to)) {
                given |= entry.gift == gift && entry.canTakeBack && !before.contains(entry.id);
            }
            done.run(given ? Result.DONE : Result.FAILED, object);
        });
    }

    static void give(int account, long to, long gift, String text, boolean anonymous, Done done) {
        HashSet<Long> before = ids(account, to);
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
                checkGiven(account, to, gift, before, (checked, object) -> {
                    if (checked == Result.DONE && !anonymous) {
                        AstraGiftMessages.sendGift(account, to, gift, text);
                    }
                    done.run(checked, object);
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
        long self = self(account);
        String key = "c" + entry.id;
        boolean isAsked = entry.id != 0 && AstraBot.isLinked(account);
        if (isAsked) { // before the request: the app may be closed until the answer
            lose(account, key, AstraBot.json("user", self, "stars", worth, "from", entry.anonymous ? 0 : entry.from, "title", gift == null ? "" : gift.title, "date", AstraOwn.now()));
        }
        remove(account, entry, (result, answer) -> {
            if (self(account) != self) {
                done.run(Result.FAILED, null);
                return;
            }
            if (isAsked && result == Result.FAILED) {
                check(account, key, done);
                return;
            }
            boolean isPaid = isAsked && !map(account, "lost").has(key); // a refresh saw meanwhile that it is gone
            if (isAsked) {
                lose(account, key, null);
            }
            if (result == Result.DONE && !isPaid) {
                AstraOwn.giveStarsBack(account, worth);
                AstraOwn.noteStars(account, "converted", worth, entry.anonymous ? 0 : entry.from, gift == null ? "" : gift.title);
            }
            done.run(result, answer);
        });
    }

    // An answer that was lost: the gift may be gone although nobody said so, and its Stars are still to come.

    private static final HashSet<String> checked = new HashSet<>();

    private static void lose(int account, String key, JSONObject value) {
        JSONObject lost = map(account, "lost");
        lost.remove(key);
        if (value != null) {
            put(lost, key, value);
        }
        put(state(account), "lost", lost);
        save(account);
    }

    /** At each refresh: whether the gifts whose answer was lost are gone. */
    private static void settle(int account) {
        ArrayList<String> keys = new ArrayList<>();
        for (Iterator<String> i = map(account, "lost").keys(); i.hasNext(); ) {
            keys.add(i.next());
        }
        for (String key : keys) {
            check(account, key, (result, answer) -> {});
        }
    }

    /** DONE: the Stars are back. FAILED: the gift is still there, or nothing is known yet. */
    private static void check(int account, String key, Done done) {
        long self = self(account);
        JSONObject lost = map(account, "lost").optJSONObject(key);
        if (lost == null || !checked.add(self + key)) {
            done.run(Result.FAILED, null);
            return;
        }
        long user = lost.optLong("user"), id = Long.parseLong(key.substring(1));
        Done finish = (result, answer) -> {
            checked.remove(self + key);
            if (self(account) == self && result == Result.DONE && map(account, "lost").has(key)) {
                lose(account, key, null);
                AstraOwn.giveStarsBack(account, lost.optLong("stars"));
                AstraOwn.noteStars(account, key.startsWith("c") ? "converted" : "returned", lost.optLong("stars"), lost.optLong("from"), lost.optString("title"));
            }
            done.run(result, answer);
        };
        request(account, new JSONObject(), user == self ? new long[0] : new long[]{user}, (object, status) -> {
            if (object == null || self(account) != self) {
                finish.run(Result.FAILED, null);
            } else if (ids(account, user).contains(id)) {
                if (Math.abs(AstraOwn.now() - lost.optInt("date")) > 86400) {
                    lose(account, key, null); // the request never got there
                }
                finish.run(Result.FAILED, object);
            } else if (key.startsWith("c")) {
                finish.run(Result.DONE, object);
            } else if (api(account) < 2) {
                finish.run(Result.FAILED, object); // an older server does not say who took it off
            } else {
                request(account, AstraBot.json("takeBack", id, "takeBackAgain", true), new long[0], (taken, takenStatus) -> {
                    if (taken == null && (takenStatus == 400 || takenStatus == 409) && self(account) == self) {
                        lose(account, key, null);
                    }
                    finish.run(taken != null ? Result.DONE : takenStatus == 400 || takenStatus == 409 ? Result.REFUSED : Result.FAILED, taken);
                });
            }
        });
    }

    static void setMeta(int account, Entry entry, String key, boolean value, Done done) {
        change(account, AstraBot.json("meta", new JSONArray().put(AstraBot.json("ref", entry.ref(), key, value))), new long[0], done);
    }

    static void wear(int account, Entry entry, Done done) {
        change(account, AstraBot.json("wear", entry == null ? JSONObject.NULL : AstraBot.json("ref", entry.ref())), new long[0], done);
    }

    private static void removeReceived(int account, long user, long id) {
        JSONObject all = map(account, "received");
        JSONArray list = all.optJSONArray("" + user);
        JSONArray left = new JSONArray();
        for (int i = 0; list != null && i < list.length(); i++) {
            JSONObject row = list.optJSONObject(i);
            if (row != null && row.optLong("id") != id) {
                left.put(row);
            }
        }
        if (list != null) {
            put(all, "" + user, left);
            put(state(account), "received", all);
            save(account);
        }
    }

    /** Takes the gift back with its Stars. */
    static void takeBack(int account, long from, Entry entry, Done done) {
        TL_stars.StarGift gift = AstraGiftCatalog.gift(account, entry.gift);
        long price = gift == null ? 0 : gift.stars;
        String title = gift == null ? "" : gift.title;
        if (AstraStudio.isStudio(account) || !AstraBot.isLinked(account)) {
            change(account, AstraBot.json("takeBack", entry.id), new long[]{from}, (result, answer) -> {
                if (result == Result.DONE) {
                    AstraOwn.giveStarsBack(account, price);
                    AstraOwn.noteStars(account, "returned", price, from, title);
                }
                done.run(result, answer);
            });
            return;
        }
        String key = "t" + entry.id;
        JSONObject body = AstraBot.json("takeBack", entry.id);
        long self = self(account);
        boolean again = map(account, "lost").has(key);
        if (again) {
            put(body, "takeBackAgain", true); // the first answer was lost: taken then or now, the Stars come once
        }
        // Before the request: the app may be closed until the answer.
        lose(account, key, AstraBot.json("user", from, "stars", price, "from", from, "title", title, "date", AstraOwn.now()));
        request(account, body, new long[]{from}, (object, status) -> {
            if (self(account) != self) {
                done.run(Result.FAILED, null);
                return;
            }
            if (object == null && status == 400) { // there is no such gift any more
                removeReceived(account, from, entry.id);
            }
            if (object == null && status != 429 && status != 409 && status != 400) {
                check(account, key, done);
                return;
            }
            boolean isPaid = !map(account, "lost").has(key); // a refresh found out first
            if (status != 429 || !again) {
                lose(account, key, null);
            }
            if (object != null && !isPaid) {
                AstraOwn.giveStarsBack(account, price);
                AstraOwn.noteStars(account, "returned", price, from, title);
            }
            done.run(object != null ? Result.DONE : status == 429 ? Result.LIMIT : status == 409 || status == 400 ? Result.REFUSED : Result.FAILED, object);
        });
    }

    static void transfer(int account, Entry entry, long to, String text, boolean anonymous, Done done) {
        HashSet<Long> before = ids(account, to);
        change(account, AstraBot.json("transfer", AstraBot.json("ref", entry.ref(), "to", to, "text", text, "anonymous", anonymous)), new long[]{to}, (result, answer) -> {
            Done finish = (checked, object) -> {
                if (checked == Result.DONE) {
                    forget(account, Collections.singletonList(entry.ref()));
                    if (!anonymous) {
                        AstraGiftMessages.sendGift(account, to, entry.gift, text);
                    }
                }
                done.run(checked, object);
            };
            if (result == Result.FAILED && AstraBot.isLinked(account)) {
                checkGiven(account, to, entry.gift, before, finish);
            } else {
                finish.run(result, answer);
            }
        });
    }

    static void setNumber(int account, Entry entry, long number, Done done) {
        change(account, AstraBot.json("number", AstraBot.json("ref", entry.ref(), "n", number)), new long[0], (result, answer) -> {
            if (result != Result.FAILED || !AstraBot.isLinked(account)) {
                done.run(result, answer);
                return;
            }
            // The answer may be lost and the number be set.
            request(account, new JSONObject(), new long[0], (object, status) -> {
                Entry now = object == null ? null : find(account, self(account), entry.ref());
                done.run(now != null && now.look != null && now.look.optLong("n") == number ? Result.DONE : Result.FAILED, object);
            });
        });
    }

    /** How often a variant comes, in thousandths or as a share for the named rarities. */
    static int weight(TLGen_StarGiftAttribute attribute) {
        if (attribute.rarity instanceof TLGen_StarGiftAttributeRarity_starGiftAttributeRarityUncommon) {
            return 50;
        } else if (attribute.rarity instanceof TLGen_StarGiftAttributeRarity_starGiftAttributeRarityRare) {
            return 20;
        } else if (attribute.rarity instanceof TLGen_StarGiftAttributeRarity_starGiftAttributeRarityEpic) {
            return 8;
        } else if (attribute.rarity instanceof TLGen_StarGiftAttributeRarity_starGiftAttributeRarityLegendary) {
            return 3;
        }
        return Math.max(1, TLStarGiftAttributeHelper.getRarityPermille(attribute));
    }

    private static String pick(ArrayList<TLGen_StarGiftAttribute> all) {
        int total = 0;
        for (TLGen_StarGiftAttribute each : all) {
            total += weight(each);
        }
        if (total == 0) {
            return null;
        }
        int roll = Utilities.random.nextInt(total);
        for (TLGen_StarGiftAttribute each : all) {
            roll -= weight(each);
            if (roll < 0) {
                return each.name;
            }
        }
        return null;
    }

    private static ArrayList<TLGen_StarGiftAttribute> of(ArrayList<TLGen_StarGiftAttribute> all, Class<?> type) {
        ArrayList<TLGen_StarGiftAttribute> result = new ArrayList<>();
        for (TLGen_StarGiftAttribute each : all) {
            if (type.isInstance(each)) {
                result.add(each);
            }
        }
        return result;
    }

    /** REFUSED: the gift has no unique versions. */
    static void upgrade(int account, Entry entry, Done done) {
        AstraGiftCatalog.attributes(account, entry.gift, all -> {
            ArrayList<TLGen_StarGiftAttribute> models = of(all, TLGen_StarGiftAttribute_starGiftAttributeModel.class);
            models.removeIf(each -> ((TLGen_StarGiftAttribute_starGiftAttributeModel) each).crafted);
            String model = pick(models);
            String pattern = pick(of(all, TLGen_StarGiftAttribute_starGiftAttributePattern.class));
            String backdrop = pick(of(all, TLGen_StarGiftAttribute_starGiftAttributeBackdrop.class));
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
            ArrayList<TLGen_StarGiftAttribute> usual = of(all, TLGen_StarGiftAttribute_starGiftAttributeModel.class);
            ArrayList<TLGen_StarGiftAttribute> models = new ArrayList<>(usual);
            models.removeIf(each -> !((TLGen_StarGiftAttribute_starGiftAttributeModel) each).crafted);
            if (models.isEmpty()) {
                // Telegram has none for this gift: the rarest quarter of its usual ones.
                usual.sort((a, b) -> weight(a) - weight(b));
                models.addAll(usual.subList(0, Math.min(usual.size(), Math.max(3, usual.size() / 4))));
            }
            ArrayList<TLGen_StarGiftAttribute> others = new ArrayList<>(models);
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
            JSONObject craft = AstraBot.json("v", 2, "refs", refs, "model", model, "pattern", passedOn(account, gifts, "p", of(all, TLGen_StarGiftAttribute_starGiftAttributePattern.class)),
                "backdrop", passedOn(account, gifts, "b", of(all, TLGen_StarGiftAttribute_starGiftAttributeBackdrop.class)));
            change(account, AstraBot.json("craft", craft), new long[0], (result, answer) -> {
                JSONObject crafted = result == Result.DONE ? answer.optJSONObject("crafted") : null;
                if (crafted != null) {
                    ArrayList<String> used = new ArrayList<>();
                    for (Entry each : gifts.subList(crafted.optBoolean("success") ? 1 : 0, gifts.size())) {
                        used.add(each.ref());
                    }
                    forget(account, used);
                }
                done.run(crafted != null ? Result.DONE : Result.FAILED, answer);
            });
        });
    }

    private static final int[][] PASSED = {{90}, {80, 200}, {70, 190, 460}, {60, 180, 450, 1000}};

    /** Telegram's own table, which it changes from its server; the usual one where that has no such place. */
    private static int chance(int[][] chances, int gifts, int same) {
        int[] row = chances == null || chances.length < gifts ? null : chances[gifts - 1];
        return row == null || row.length < same ? PASSED[gifts - 1][same - 1] : row[same - 1];
    }

    /** A gift of the same kind may pass its pattern or backdrop on, with Telegram's chances; otherwise any comes. */
    private static String passedOn(int account, ArrayList<Entry> gifts, String part, ArrayList<TLGen_StarGiftAttribute> all) {
        java.util.LinkedHashMap<String, Integer> counts = new java.util.LinkedHashMap<>();
        for (Entry each : gifts) {
            if (each.gift == gifts.get(0).gift && each.look != null) {
                String name = each.look.optString(part);
                counts.put(name, (counts.containsKey(name) ? counts.get(name) : 0) + 1);
            }
        }
        int[][] chances = MessagesController.getInstance(account).stargiftsCraftAttributesPermilles;
        int roll = Utilities.random.nextInt(1000);
        for (java.util.Map.Entry<String, Integer> each : counts.entrySet()) {
            roll -= chance(chances, gifts.size(), each.getValue());
            if (roll < 0) {
                return each.getKey();
            }
        }
        return all.isEmpty() ? gifts.get(0).look.optString(part) : all.get(Utilities.random.nextInt(all.size())).name;
    }
}
