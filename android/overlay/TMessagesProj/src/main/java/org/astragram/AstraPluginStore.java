package org.astragram;

import android.content.Context;
import android.content.SharedPreferences;

import org.json.JSONArray;
import org.json.JSONObject;
import org.telegram.messenger.AndroidUtilities;
import org.telegram.messenger.ApplicationLoader;
import org.telegram.messenger.FileLog;

import java.io.File;
import java.nio.charset.StandardCharsets;
import java.util.ArrayList;
import java.util.HashMap;
import java.util.HashSet;

/**
 * The plugin store's catalogue, the same file as on the iPhone. The app does not take its word: a plugin whose hash,
 * header or permissions do not match its entry is left out, and an older catalogue never replaces a newer one.
 */
class AstraPluginStore {
    private static final String URL = "https://github.com/dedsec-reth0/astragram/releases/download/sidestore-source/plugins.json";
    private static final int MAX_SOURCE = 64 * 1024;

    static class Item {
        AstraPlugins.Info info;
        String category;
        String source;
        ArrayList<String> usage = new ArrayList<>();
    }

    static class Catalog {
        int revision;
        /** Category id -> its name, in the catalogue's order. */
        java.util.LinkedHashMap<String, String> categories = new java.util.LinkedHashMap<>();
        ArrayList<Item> items = new ArrayList<>();
        HashMap<String, String> revoked = new HashMap<>();
    }

    private static Catalog catalog;

    private static SharedPreferences prefs() {
        return ApplicationLoader.applicationContext.getSharedPreferences("astra_plugins", Context.MODE_PRIVATE);
    }

    private static File cache() {
        return new File(ApplicationLoader.getFilesDirFixed(), "astragram-plugin-store.json");
    }

    static synchronized Catalog current() {
        if (catalog == null) {
            catalog = parse(AstraPlugins.asset("plugins.json"));
            if (catalog == null) {
                catalog = new Catalog();
            }
            if (cache().exists()) {
                Catalog cached = parse(AstraPlugins.read(cache()));
                if (cached != null && cached.revision > catalog.revision) {
                    catalog = cached;
                }
            }
        }
        return catalog;
    }

    private static String localized(JSONObject object) {
        return object == null ? "" : object.optString(AstraStrings.ru() ? "ru" : "en");
    }

    private static Catalog parse(String text) {
        if (text == null || text.length() > 4 * 1024 * 1024) {
            return null;
        }
        try {
            JSONObject json = new JSONObject(text);
            if (!json.getString("format").equals("astragram-plugins") || json.getInt("version") != 1) {
                return null;
            }
            Catalog result = new Catalog();
            result.revision = json.getInt("revision");
            JSONArray categories = json.getJSONArray("categories");
            for (int i = 0; i < categories.length(); i++) {
                result.categories.put(categories.getJSONObject(i).getString("id"), localized(categories.getJSONObject(i)));
            }
            JSONObject revoked = json.getJSONObject("revoked");
            for (java.util.Iterator<String> keys = revoked.keys(); keys.hasNext(); ) {
                String key = keys.next();
                result.revoked.put(key, localized(revoked.optJSONObject(key)));
            }
            JSONArray plugins = json.getJSONArray("plugins");
            for (int i = 0; i < plugins.length(); i++) {
                Item item = item(plugins.getJSONObject(i));
                if (item != null && !result.revoked.containsKey(item.info.hash)) {
                    result.items.add(item);
                }
            }
            return result;
        } catch (Exception e) {
            FileLog.e(e);
            return null;
        }
    }

    /** `minBuild` counts the iPhone's builds, which go together with the version: 1.0.134 is 103917. */
    private static boolean isTooNew(JSONObject json) {
        JSONObject android = json.optJSONObject("android");
        if (android != null) {
            return android.optInt("minBuild", 0) > AstraVersion.CODE;
        }
        int minimum = json.optInt("minBuild", 0);
        return minimum > 0 && minimum > 103783 + org.telegram.messenger.Utilities.parseInt(AstraVersion.NAME.substring(AstraVersion.NAME.lastIndexOf('.') + 1));
    }

    private static Item item(JSONObject json) throws Exception {
        if (isTooNew(json)) {
            return null;
        }
        String source = json.getString("source");
        AstraPlugins.Info info = AstraPlugins.info(source);
        if (info == null || source.getBytes(StandardCharsets.UTF_8).length > MAX_SOURCE || !info.hash.equals(json.getString("sha256"))
            || !info.id.equals(json.getString("id")) || !info.get("version").equals(json.getString("version")) || !info.get("author").equals(json.getString("author"))) {
            return null;
        }
        HashSet<String> permissions = new HashSet<>();
        JSONArray listed = json.getJSONArray("permissions");
        for (int i = 0; i < listed.length(); i++) {
            permissions.add(listed.getString(i));
        }
        // One that reads other people's messages and writes into the user's could pass the first on in the second.
        if (permissions.isEmpty() || !permissions.equals(info.permissions()) || permissions.contains("incoming") && permissions.contains("outgoing")) {
            return null;
        }
        Item item = new Item();
        item.info = info;
        item.source = source;
        item.category = json.getString("category");
        info.header.put("name", json.getJSONObject("name").getString("ru"));
        info.header.put("name:en", json.getJSONObject("name").getString("en"));
        info.header.put("description", json.getJSONObject("description").getString("ru"));
        info.header.put("description:en", json.getJSONObject("description").getString("en"));
        JSONArray usage = json.getJSONObject("usage").getJSONArray(AstraStrings.ru() ? "ru" : "en");
        for (int i = 0; i < usage.length(); i++) {
            item.usage.add(usage.getString(i));
        }
        return item;
    }

    static String revocation(String hash) {
        return current().revoked.get(hash);
    }

    static Item item(String id) {
        for (Item item : current().items) {
            if (item.info.id.equals(id)) {
                return item;
            }
        }
        return null;
    }

    static boolean isVerified(AstraPlugins.Info plugin) {
        Item item = item(plugin.id);
        return item != null && item.info.hash.equals(plugin.hash);
    }

    interface Done {
        void run(boolean ok);
    }

    static void refresh(boolean force, Done done) {
        Done finish = ok -> AndroidUtilities.runOnUIThread(() -> {
            if (done != null) {
                done.run(ok);
            }
        });
        long now = System.currentTimeMillis();
        if (!force && Math.abs(now - prefs().getLong("lastFetch", 0)) < 12 * 60 * 60 * 1000L) {
            finish.run(true);
            return;
        }
        AstraHttp.get(URL, null, (code, body) -> AstraHttp.executor.execute(() -> {
            Catalog fresh = code == 200 ? parse(body) : null;
            if (fresh == null) {
                finish.run(code == 404); // nothing is published
                return;
            }
            prefs().edit().putLong("lastFetch", now).apply();
            Catalog old = current();
            if (fresh.revision > old.revision) {
                AstraPlugins.write(cache(), body);
                synchronized (AstraPluginStore.class) {
                    catalog = fresh;
                }
                if (!fresh.revoked.equals(old.revoked)) {
                    AstraPlugins.reload();
                }
            }
            finish.run(true);
        }));
    }
}
