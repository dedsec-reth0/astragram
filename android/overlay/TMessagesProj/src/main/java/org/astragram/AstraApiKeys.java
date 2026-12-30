package org.astragram;

import android.content.Context;
import android.content.SharedPreferences;

import org.telegram.messenger.BuildVars;

/** The user's own API ID and hash from my.telegram.org. They are kept on this device only, outside backups. */
public class AstraApiKeys {
    private static SharedPreferences prefs(Context context) {
        return context.getSharedPreferences("astragram_api", Context.MODE_PRIVATE);
    }

    /** Before anything connects to Telegram. */
    public static void load(Context context) {
        if (context == null || !exist(context)) {
            return;
        }
        BuildVars.APP_ID = prefs(context).getInt("id", 0);
        BuildVars.APP_HASH = prefs(context).getString("hash", "");
    }

    public static boolean exist(Context context) {
        SharedPreferences prefs = prefs(context);
        return prefs.getInt("id", 0) > 0 && isHash(prefs.getString("hash", ""));
    }

    static int parseId(String text) {
        try {
            return Math.max(0, Integer.parseInt(text.trim()));
        } catch (NumberFormatException e) {
            return 0;
        }
    }

    static boolean isHash(String text) {
        return text != null && text.matches("[0-9a-fA-F]{32}");
    }

    static boolean save(Context context, int id, String hash) {
        return id > 0 && isHash(hash) && prefs(context).edit().putInt("id", id).putString("hash", hash.toLowerCase(java.util.Locale.US)).commit();
    }

    /** Whether a login error from Telegram means that the keys themselves were refused. */
    public static boolean isError(String error) {
        return "API_ID_INVALID".equals(error) || "API_ID_PUBLISHED_FLOOD".equals(error);
    }

    public static String errorText(String error) {
        if ("API_ID_PUBLISHED_FLOOD".equals(error)) {
            return AstraStrings.t("Telegram не принимает эти API ID и Hash: ими пользуется слишком много людей. Создайте свои на my.telegram.org и введите их заново.", "Telegram refuses this API ID and hash: too many people use them. Create your own at my.telegram.org and enter them again.");
        }
        return AstraStrings.t("Telegram не принял API ID и Hash. Скорее всего, в них опечатка. Скопируйте оба значения с my.telegram.org → API development tools и введите заново.", "Telegram did not accept the API ID and hash. There is probably a typo. Copy both values from my.telegram.org → API development tools and enter them again.");
    }
}
