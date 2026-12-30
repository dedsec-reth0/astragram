package org.astragram;

import org.json.JSONArray;
import org.json.JSONObject;

import java.util.ArrayList;
import java.util.HashSet;

/** The backup file, in the iPhone app's format: a file made on one opens on the other. */
public class AstraBackup {
    private static final String FORMAT = "ayugram-ios-backup";

    /** Protection a file from someone else must not switch off. */
    private static final String[] PROTECTION = {"biometricForAstraGram", "hideInAppSwitcher", "blockThirdPartyKeyboards", "warnSuspiciousLinks",
        "stripLinkTrackers", "clipboardExpire", "clipboardLocalOnly", "hideOwnPhone", "showOthersVisualMarks"};
    private static final String[] TURNED_OFF = {"serverConnection", "botWidgets"};
    /** Addresses the user's key and messages go to, and the badge that changes the account's name: this device's own. */
    private static final String[] OWN = {"aiEndpoint", "aiConsentEndpoint", "aiApiKey", "streakBotUsername", "streakBotURL", "astraBadge", "astraBadgeAsked"};

    public static JSONObject export() throws Exception {
        JSONObject object = new JSONObject();
        object.put("format", FORMAT);
        object.put("version", 1);
        JSONObject settings = AstraConfig.toJson(false);
        settings.put("aiApiKey", "");
        object.put("settings", settings);
        object.put("plugins", new JSONArray(AstraScreens.pluginSources()));
        return object;
    }

    public static boolean importFrom(JSONObject object) throws Exception {
        if (!FORMAT.equals(object.optString("format"))) {
            return false;
        }
        JSONObject settings = object.optJSONObject("settings");
        if (settings != null) {
            for (String name : OWN) {
                settings.remove(name);
            }
            for (String name : PROTECTION) {
                if (AstraConfig.getBool(name)) {
                    settings.put(name, true);
                }
            }
            for (String name : TURNED_OFF) {
                if (!AstraConfig.getBool(name)) {
                    settings.put(name, false);
                }
            }
            ArrayList<Long> locked = new ArrayList<>(AstraConfig.lockedChats);
            HashSet<Long> known = new HashSet<>(locked);
            JSONArray added = settings.optJSONArray("lockedChats");
            for (int i = 0; added != null && i < added.length(); i++) {
                if (known.add(added.getLong(i))) {
                    locked.add(added.getLong(i));
                }
            }
            settings.put("lockedChats", new JSONArray(locked));
            settings.put("keptMediaLimitGB", Math.max(0, Math.min(1000, settings.optInt("keptMediaLimitGB", 1))));
            AstraConfig.importJson(settings);
        }
        JSONArray plugins = object.optJSONArray("plugins");
        if (plugins != null) {
            ArrayList<String> sources = new ArrayList<>();
            for (int i = 0; i < plugins.length(); i++) {
                sources.add(plugins.getString(i));
            }
            AstraScreens.importPlugins(sources);
        }
        return true;
    }
}
