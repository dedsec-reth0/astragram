package org.astragram;

import android.content.Context;
import android.content.SharedPreferences;

import org.telegram.messenger.ApplicationLoader;

/**
 * What local Premium keeps for single messages. Android writes a file of settings whole after each change, and these
 * grow with every message, so they are spread over several files. Older versions had them all in "astragram_premium".
 */
class AstraLocalStore {
    private static final int FILES = 16;

    private static SharedPreferences file(String name) {
        return ApplicationLoader.applicationContext.getSharedPreferences(name, Context.MODE_PRIVATE);
    }

    private static SharedPreferences old() {
        return file("astragram_premium");
    }

    private static SharedPreferences of(String key) {
        return file("astragram_premium_" + Math.floorMod(key.hashCode(), FILES));
    }

    static String get(String key) {
        String value = of(key).getString(key, null);
        return value != null ? value : old().getString(key, null);
    }

    static boolean contains(String key) {
        return of(key).contains(key) || old().contains(key);
    }

    /** Null forgets it. */
    static void put(String key, String value) {
        if (value != null) {
            of(key).edit().putString(key, value).apply();
        } else if (of(key).contains(key)) {
            of(key).edit().remove(key).apply();
        }
        if (old().contains(key)) {
            old().edit().remove(key).apply();
        }
    }
}
