package org.astragram;

import android.content.Context;
import android.content.SharedPreferences;

import org.json.JSONArray;
import org.json.JSONObject;
import org.telegram.messenger.AndroidUtilities;
import org.telegram.messenger.ApplicationLoader;
import org.telegram.tgnet.tl.TL_wallet;
import org.telegram.tlgen.*;

import java.util.HashMap;

/**
 * The gifts a person put on the card of the play balance. The wallet's screen keeps the own ones in its preferences; the
 * server gets and gives them in parts of the card, the same as the iPhone app does.
 */
public class AstraCard {
    /** A sticker's width in the wallet, a part of the card's, in percent. */
    private static final double WIDTH = 23.1;
    private static final int LIMIT = 10;
    private static final double MIN_SCALE = 32 / 83.4, MAX_SCALE = 1.1;
    private static final HashMap<Integer, Runnable> sending = new HashMap<>();

    private static SharedPreferences places(int account) {
        return ApplicationLoader.applicationContext.getSharedPreferences("wallet_card_stickers_" + account + "_astra_" + AstraOwn.user(account), Context.MODE_PRIVATE);
    }

    /** The own card was changed: the others are told once the finger rests. */
    public static void changed(int account) {
        String now = String.valueOf(read(account));
        if (now.equals(places(account).getString("sent", places(account).contains("touched") ? null : "[]"))) {
            return;
        }
        places(account).edit().putBoolean("touched", true).putString("sent", now).apply();
        Runnable old = sending.remove(account);
        if (old != null) {
            AndroidUtilities.cancelRunOnUIThread(old);
        }
        Runnable send = () -> AstraGifts.sendProfile(account);
        sending.put(account, send);
        AndroidUtilities.runOnUIThread(send, 2000);
    }

    /** What the server is told; null while nobody touched the card here: the one set on an iPhone stays then. */
    static JSONArray shared(int account) {
        return places(account).contains("touched") ? read(account) : null;
    }

    /** Puts the gifts on the own card as they lie on the account's other device, unless they were moved here. */
    static void restore(int account, JSONArray card) {
        SharedPreferences places = places(account);
        if (card == null || card.length() == 0 || places.contains("touched")) {
            return;
        }
        SharedPreferences.Editor editor = places.edit();
        for (int i = 0; i < card.length() && i < LIMIT; i++) {
            JSONObject gift = card.optJSONObject(i);
            if (gift == null || gift.optString("ref").isEmpty()) {
                continue;
            }
            JSONObject place = AstraBot.json("x", gift.optDouble("x", 0.5), "y", gift.optDouble("y", 0.67), "r", Math.toDegrees(gift.optDouble("angle", 0)), "s", gift.optDouble("scale", 0.75));
            editor.putString(gift.optString("ref"), place.toString());
            if (gift.optBoolean("color")) {
                editor.putString("style", gift.optString("ref"));
            }
        }
        // Left untouched: until the gifts are moved here the server keeps the other device's card.
        editor.apply();
    }

    /** For the transfer file; null when nothing was ever put on the card here. */
    static JSONArray toTransfer(int account) {
        JSONArray card = read(account);
        return card.length() > 0 || places(account).contains("touched") ? card : null;
    }

    /** The card of a transfer file in place of the one here. */
    static void replace(int account, JSONArray card) {
        SharedPreferences places = places(account);
        SharedPreferences.Editor editor = places.edit();
        for (String key : places.getAll().keySet()) {
            if (key.matches("[or][0-9]+")) {
                editor.remove(key);
            }
        }
        editor.remove("style").putBoolean("touched", true);
        java.util.HashSet<String> refs = new java.util.HashSet<>();
        boolean colored = false;
        for (int i = 0; i < card.length() && refs.size() < LIMIT; i++) {
            JSONObject gift = card.optJSONObject(i);
            double x = gift == null ? -1 : gift.optDouble("x", -1), y = gift == null ? -1 : gift.optDouble("y", -1);
            double angle = gift == null ? 0 : gift.optDouble("angle", 0), scale = gift == null ? 0 : gift.optDouble("scale", 0);
            if (!(x >= 0 && x <= 1 && y >= 0 && y <= 1 && scale > 0) || Double.isNaN(angle) || Double.isInfinite(angle) || Double.isInfinite(scale)
                || !gift.optString("ref").matches("[or][1-9][0-9]{0,18}") || !refs.add(gift.optString("ref"))) {
                continue;
            }
            editor.putString(gift.optString("ref"), AstraBot.json("x", x, "y", y, "r", Math.toDegrees(angle), "s", Math.max(MIN_SCALE, Math.min(MAX_SCALE, scale))).toString());
            if (gift.optBoolean("color") && !colored) {
                colored = true;
                editor.putString("style", gift.optString("ref"));
            }
        }
        editor.apply();
    }

    /** The gift is gone: one of the same kind got later does not lie on the card by itself. */
    static void forget(int account, String ref) {
        SharedPreferences places = places(account);
        if (places.contains(ref)) {
            SharedPreferences.Editor editor = places.edit().remove(ref);
            if (ref.equals(places.getString("style", null))) {
                editor.remove("style");
            }
            editor.apply();
        }
    }

    private static JSONArray read(int account) {
        JSONArray result = new JSONArray();
        SharedPreferences places = places(account);
        String color = places.getString("style", null);
        for (AstraGifts.Entry entry : AstraGifts.entries(account, AstraOwn.user(account))) {
            Object saved = entry.look == null ? null : places.getAll().get(entry.ref());
            if (!(saved instanceof String) || result.length() >= LIMIT) {
                continue;
            }
            try {
                JSONObject place = new JSONObject((String) saved);
                double x = place.getDouble("x"), y = place.getDouble("y");
                if (x < 0 || x > 1 || y < 0 || y > 1) {
                    continue;
                }
                JSONObject gift = new JSONObject();
                gift.put("ref", entry.ref());
                gift.put("x", round(x));
                gift.put("y", round(y));
                gift.put("angle", round(Math.toRadians(Math.IEEEremainder(place.optDouble("r", 0), 360))));
                gift.put("scale", round(Math.max(MIN_SCALE, Math.min(MAX_SCALE, place.optDouble("s", 1)))));
                if (entry.ref().equals(color)) {
                    gift.put("color", true);
                }
                result.put(gift);
            } catch (Exception ignore) {
            }
        }
        return result;
    }

    private static double round(double value) {
        return Math.round(value * 10000) / 10000.0;
    }

    /** Puts the person's gifts on the card a profile shows. */
    static void fill(int account, long user, TL_wallet.card card) {
        JSONArray places = user == AstraOwn.user(account) ? read(account) : AstraOwn.profile(account, user).optJSONArray("card");
        if (places == null) {
            return;
        }
        HashMap<String, AstraGifts.Entry> entries = new HashMap<>();
        for (AstraGifts.Entry entry : AstraGifts.entries(account, user)) {
            if (entry.look != null && !entry.hidden) {
                entries.put(entry.ref(), entry);
            }
        }
        for (int i = 0; i < places.length() && card.stickers.size() < LIMIT; i++) {
            JSONObject place = places.optJSONObject(i);
            // Each gift once: it is taken out of the map.
            AstraGifts.Entry entry = place == null ? null : entries.remove(place.optString("ref"));
            double x = place == null ? -1 : place.optDouble("x", -1), y = place == null ? -1 : place.optDouble("y", -1);
            if (entry == null || !(x >= 0 && x <= 1 && y >= 0 && y <= 1)) {
                continue;
            }
            TL_wallet.nftItem item = new TL_wallet.nftItem();
            item.address = entry.ref();
            item.owner_address = item.index = "";
            item.name = AstraGiftSheet.title(account, entry);
            item.gift = AstraGifts.unique(account, entry.gift, entry.look, user);
            if (item.gift == null) {
                continue;
            }
            double scale = place.optDouble("scale", 0.75), angle = place.optDouble("angle", 0);
            TLGen_MediaAreaCoordinates_mediaAreaCoordinates at = new TLGen_MediaAreaCoordinates_mediaAreaCoordinates();
            at.x = x * 100;
            at.y = y * 100;
            at.w = WIDTH * Math.max(MIN_SCALE, Math.min(MAX_SCALE, scale));
            at.h = at.w;
            at.rotation = Double.isNaN(angle) || Double.isInfinite(angle) ? 0 : Math.toDegrees(angle);
            TLGen_wallet_CardSticker sticker = new TLGen_wallet_CardSticker();
            sticker.coordinates = at;
            sticker.nft = item;
            card.stickers.add(sticker);
            if (place.optBoolean("color") && card.bg_nft_item == null) {
                card.bg_nft_item = item;
            }
        }
    }
}
