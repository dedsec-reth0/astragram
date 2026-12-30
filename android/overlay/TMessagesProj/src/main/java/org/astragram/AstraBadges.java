package org.astragram;

import org.json.JSONArray;
import org.json.JSONObject;
import org.telegram.messenger.UserConfig;

import java.util.HashSet;

/** The people who show the AstraGram badge: seen only by those who show it too, as the server is told. */
public class AstraBadges {
    private static volatile HashSet<Long> users;

    private static HashSet<Long> load() {
        HashSet<Long> result = users;
        if (result == null) {
            result = new HashSet<>();
            for (String id : AstraBot.prefs().getStringSet("badges", new HashSet<>())) {
                result.add(Long.parseLong(id));
            }
            users = result;
        }
        return result;
    }

    static boolean has(long user) {
        if (!AstraConfig.astraBadge) {
            return false;
        }
        for (int account = 0; account < UserConfig.MAX_ACCOUNT_COUNT; account++) {
            if (user == UserConfig.getInstance(account).getClientUserId()) {
                return true;
            }
        }
        return load().contains(user);
    }

    static void store(int account, JSONArray shown, long[] asked) {
        if (shown == null) {
            return;
        }
        HashSet<Long> result = new HashSet<>(load());
        for (long id : asked) {
            result.remove(id);
        }
        for (int i = 0; i < shown.length(); i++) {
            result.add(shown.optLong(i));
        }
        if (!result.equals(load())) {
            users = result;
            HashSet<String> strings = new HashSet<>();
            for (long id : result) {
                strings.add("" + id);
            }
            AstraBot.prefs().edit().putStringSet("badges", strings).apply();
            AstraGifts.changed();
        }
    }

    /** Tells the server whether the badge is shown, and gets who shows theirs. */
    static void sync() {
        for (int account = 0; account < UserConfig.MAX_ACCOUNT_COUNT; account++) {
            if (!AstraBot.isLinked(account)) {
                continue;
            }
            boolean show = AstraConfig.astraBadge;
            String key = "badgeShown" + AstraBot.userId(account);
            if (!show && !AstraBot.prefs().getBoolean(key, false)) {
                continue;
            }
            int current = account;
            long[] people = AstraGifts.people(account, 500);
            JSONArray check = new JSONArray();
            for (long id : people) {
                check.put(id);
            }
            JSONObject body = show ? AstraBot.json("show", true, "check", check) : AstraBot.json("show", false);
            AstraBot.request(account, "/api/badge", body, (object, status) -> {
                if (object != null) {
                    AstraBot.prefs().edit().putBoolean(key, show).apply();
                    store(current, object.optJSONArray("users"), people);
                }
            });
        }
        AstraGifts.changed();
    }
}
