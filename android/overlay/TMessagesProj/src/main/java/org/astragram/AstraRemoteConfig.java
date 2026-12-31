package org.astragram;

import org.json.JSONObject;

import java.util.ArrayList;
import java.util.Arrays;
import java.util.HashSet;
import java.util.Iterator;
import java.util.Set;

/**
 * Remote settings, the file the iPhone app reads too: `off` switches a broken convenience off, `texts` replaces texts,
 * `notice` is shown once. An entry may name a range of builds; those are iPhone build numbers, so on Android an entry
 * applies only when it has an `android` object (its own range) or no range at all.
 */
public class AstraRemoteConfig {
    private static final String URL = "https://github.com/dedsec-reth0/astragram/releases/download/sidestore-source/remote-config.json";

    /** Only conveniences: nothing that protects the user can be changed from outside. */
    private static final Set<String> SWITCHABLE = new HashSet<>(Arrays.asList(
        "newsTabOptIn", "galleryVideoNoteButton", "quietMentionsAndPins", "backgroundNotifications", "keepAliveInBackground",
        "musicCapsule", "foldersAtBottom", "onDeviceTranscription", "showObservedActivity", "inlineCalculator",
        "springPresses", "wideMessages", "channelBadge", "showAstraGiftRibbon", "showAppStoreRestricted"));
    private static final Set<String> FEATURES = new HashSet<>(Arrays.asList("bulkSave", "slangTranslation", "paidPreview", "lostMedia"));

    public static class Notice {
        public String id;
        public String title;
        public String text;
        public String url;
    }

    private static volatile JSONObject config;
    private static volatile Set<String> off;

    private static JSONObject config() {
        JSONObject current = config;
        if (current == null) {
            try {
                current = new JSONObject(AstraConfig.prefs().getString("remoteConfig", "{}"));
            } catch (Throwable e) {
                current = new JSONObject();
            }
            config = current;
        }
        return current;
    }

    private static boolean applies(JSONObject entry) {
        if (entry == null) {
            return true;
        }
        JSONObject android = entry.optJSONObject("android");
        if (android == null) {
            return !entry.has("minBuild") && !entry.has("maxBuild");
        }
        int build = AstraVersion.CODE;
        return build >= android.optInt("minBuild", 0) && build <= android.optInt("maxBuild", Integer.MAX_VALUE);
    }

    private static Set<String> off() {
        Set<String> current = off;
        if (current == null) {
            current = new HashSet<>();
            JSONObject object = config().optJSONObject("off");
            if (object != null) {
                for (Iterator<String> it = object.keys(); it.hasNext(); ) {
                    String key = it.next();
                    if ((SWITCHABLE.contains(key) || FEATURES.contains(key)) && applies(object.optJSONObject(key))) {
                        current.add(key);
                    }
                }
            }
            off = current;
        }
        return current;
    }

    public static boolean isOff(String feature) {
        return off().contains(feature);
    }

    static ArrayList<String> offSettings() {
        ArrayList<String> result = new ArrayList<>();
        for (String name : off()) {
            if (SWITCHABLE.contains(name)) {
                result.add(name);
            }
        }
        return result;
    }

    public static String text(String key, String fallback) {
        JSONObject texts = config().optJSONObject("texts");
        JSONObject entry = texts == null ? null : texts.optJSONObject(key);
        if (entry == null) {
            return fallback;
        }
        String value = entry.optString(AstraStrings.ru() ? "ru" : "en", entry.optString("en", ""));
        return value.isEmpty() ? fallback : value;
    }

    public static Notice notice() {
        JSONObject object = config().optJSONObject("notice");
        if (object == null || !applies(object) || object.optString("id").isEmpty() || object.optString("id").startsWith("closed-")) {
            // "closed-…" is for the versions without the screen of AstraGate.
            return null;
        }
        String en = object.optString("en", object.optString("ru", ""));
        Notice notice = new Notice();
        notice.id = object.optString("id");
        notice.text = AstraStrings.ru() ? object.optString("ru", en) : en;
        String titleEn = object.optString("title_en", "");
        notice.title = AstraStrings.ru() ? object.optString("title_ru", titleEn) : titleEn;
        notice.url = object.optString("url", null);
        return notice.text.isEmpty() ? null : notice;
    }

    /** At most once an hour, a plain GET that carries nothing about the user. */
    public static void refresh(boolean force) {
        long now = System.currentTimeMillis();
        if (!force && Math.abs(now - AstraConfig.prefs().getLong("remoteConfigTime", 0)) < 60 * 60 * 1000L) {
            return;
        }
        AstraHttp.get(URL, null, (code, body) -> {
            String value;
            if (code == 200) {
                try {
                    new JSONObject(body);
                } catch (Throwable e) {
                    return;
                }
                value = body;
            } else if (code == 404) {
                value = "{}";
            } else {
                return;
            }
            boolean changed = !value.equals(AstraConfig.prefs().getString("remoteConfig", "{}"));
            AstraConfig.prefs().edit().putLong("remoteConfigTime", now).putString("remoteConfig", value).apply();
            if (changed) {
                config = null;
                off = null;
                AstraConfig.applyRemote();
                AstraConfig.notifyChanged();
                AstraScreens.callsTabChanged(); // the tabs are among what it can turn off
                AstraPrompts.checkNotice();
            }
        });
    }
}
