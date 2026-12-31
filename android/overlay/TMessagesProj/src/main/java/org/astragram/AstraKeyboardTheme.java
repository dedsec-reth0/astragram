package org.astragram;

import android.content.Context;
import android.content.SharedPreferences;
import android.graphics.Bitmap;
import android.graphics.BitmapFactory;
import android.graphics.Typeface;
import android.util.LruCache;

import org.json.JSONArray;
import org.json.JSONObject;
import org.telegram.messenger.AndroidUtilities;
import org.telegram.messenger.ApplicationLoader;
import org.telegram.messenger.FileLog;
import org.telegram.messenger.Utilities;

import java.io.File;
import java.util.ArrayList;
import java.util.HashMap;

/**
 * A look of AstraGram's keyboard: the same JSON as on the iPhone. Some come with the app; more are installed from the
 * store or from a link to a theme file.
 */
class AstraKeyboardTheme {
    static final String STORE = "https://dedsec-reth0.github.io/astragram/keyboards.json";
    private static final int MAX_FILE = 512 * 1024, MAX_IMAGE = 8 * 1024 * 1024;

    final JSONObject json;
    final String id, name, author, backgroundImage, font;
    final int[] background;
    final int key, keyText, special, specialText, accent, accentText, pressed, border, glow;
    final boolean shadow;

    private AstraKeyboardTheme(JSONObject json) {
        this.json = json;
        id = json.optString("id");
        name = json.optString("name");
        author = json.optString("author");
        backgroundImage = json.isNull("backgroundImage") ? "" : json.optString("backgroundImage");
        font = json.optString("font");
        JSONArray colors = json.optJSONArray("background");
        ArrayList<Integer> parsed = new ArrayList<>();
        for (int i = 0; colors != null && i < Math.min(3, colors.length()); i++) {
            Integer color = parse(colors.optString(i));
            if (color != null) {
                parsed.add(color);
            }
        }
        background = new int[parsed.size()];
        for (int i = 0; i < background.length; i++) {
            background[i] = parsed.get(i);
        }
        key = color("key", 0xff555555);
        keyText = color("keyText", 0xffffffff);
        special = color("special", key);
        specialText = color("specialText", keyText);
        accent = color("accent", 0xff0a84ff);
        accentText = color("accentText", 0xffffffff);
        pressed = color("pressed", 0);
        border = color("keyBorder", 0);
        glow = color("glow", 0);
        shadow = json.optBoolean("shadow");
    }

    /** "#RRGGBB" or "#RRGGBBAA"; null for anything else. */
    private static Integer parse(String hex) {
        hex = hex == null ? "" : hex.trim();
        hex = hex.startsWith("#") ? hex.substring(1) : hex;
        if (!hex.matches("[0-9a-fA-F]{6}([0-9a-fA-F]{2})?")) {
            return null;
        }
        long value = Long.parseLong(hex, 16);
        return hex.length() == 6 ? (int) (0xff000000L | value) : (int) (value >> 8 | (value & 0xff) << 24);
    }

    private int color(String name, int otherwise) {
        Integer color = json.isNull(name) ? null : parse(json.optString(name));
        return color == null ? otherwise : color;
    }

    private boolean isValid() {
        return !id.isEmpty() && id.length() <= 64 && !name.isEmpty() && name.length() <= 100 && background.length > 0 && parse(json.optString("keyText")) != null;
    }

    Typeface typeface() {
        switch (font) {
            case "rounded": return Typeface.create("sans-serif-rounded", Typeface.NORMAL);
            case "mono": return Typeface.MONOSPACE;
            case "serif": return Typeface.SERIF;
            default: return Typeface.DEFAULT;
        }
    }

    // MARK: the list

    private static ArrayList<AstraKeyboardTheme> builtIn, installed;

    private static SharedPreferences prefs() {
        return ApplicationLoader.applicationContext.getSharedPreferences("astra_keyboards", Context.MODE_PRIVATE);
    }

    static ArrayList<AstraKeyboardTheme> builtIn() {
        if (builtIn == null) {
            builtIn = parseFile(BUILT_IN);
        }
        return builtIn;
    }

    private static ArrayList<AstraKeyboardTheme> installed() {
        if (installed == null) {
            installed = parseThemes(prefs().getString("installed", "[]"));
        }
        return installed;
    }

    static ArrayList<AstraKeyboardTheme> all() {
        ArrayList<AstraKeyboardTheme> all = new ArrayList<>(builtIn());
        for (AstraKeyboardTheme theme : installed()) {
            if (!isBuiltIn(theme.id)) {
                all.add(theme);
            }
        }
        return all;
    }

    static boolean isBuiltIn(String id) {
        for (AstraKeyboardTheme theme : builtIn()) {
            if (theme.id.equals(id)) {
                return true;
            }
        }
        return false;
    }

    static AstraKeyboardTheme current() {
        for (AstraKeyboardTheme theme : all()) {
            if (theme.id.equals(AstraConfig.keyboardThemeId)) {
                return theme;
            }
        }
        return builtIn().get(0);
    }

    private static void store() {
        JSONArray list = new JSONArray();
        for (AstraKeyboardTheme theme : installed()) {
            list.put(theme.json);
        }
        prefs().edit().putString("installed", list.toString()).apply();
    }

    static void install(AstraKeyboardTheme theme) {
        installed().removeIf(other -> other.id.equals(theme.id));
        installed().add(theme);
        store();
    }

    static void remove(String id) {
        installed().removeIf(theme -> theme.id.equals(id));
        store();
    }

    /** One theme, a list of them, or {"themes": […]}. */
    static ArrayList<AstraKeyboardTheme> parseFile(String text) {
        return text == null || text.length() > MAX_FILE ? new ArrayList<>() : parseThemes(text);
    }

    private static ArrayList<AstraKeyboardTheme> parseThemes(String text) {
        ArrayList<AstraKeyboardTheme> result = new ArrayList<>();
        try {
            JSONArray list;
            if (text.trim().startsWith("[")) {
                list = new JSONArray(text);
            } else {
                JSONObject object = new JSONObject(text);
                list = object.optJSONArray("themes");
                if (list == null) {
                    list = new JSONArray().put(object);
                }
            }
            for (int i = 0; i < list.length(); i++) {
                JSONObject json = list.optJSONObject(i);
                AstraKeyboardTheme theme = json == null ? null : new AstraKeyboardTheme(json);
                if (theme != null && theme.isValid()) {
                    result.add(theme);
                }
            }
        } catch (Exception ignore) {
        }
        return result;
    }

    // MARK: background pictures

    interface ImageCallback {
        void run(Bitmap image);
    }

    private static final LruCache<String, Bitmap> images = new LruCache<String, Bitmap>(24 * 1024 * 1024) {
        @Override
        protected int sizeOf(String key, Bitmap image) {
            return image.getAllocationByteCount();
        }
    };
    private static final HashMap<String, ArrayList<ImageCallback>> waiting = new HashMap<>();

    /** The picture under the keys, in the cache after the first download; {@code small} is for the list of themes. */
    void loadImage(boolean small, ImageCallback callback) {
        String key = (small ? "small " : "") + backgroundImage;
        Bitmap known = images.get(key);
        if (known != null || !backgroundImage.startsWith("https://")) {
            callback.run(known);
            return;
        }
        ArrayList<ImageCallback> others = waiting.get(key);
        if (others != null) {
            others.add(callback);
            return;
        }
        waiting.put(key, others = new ArrayList<>());
        others.add(callback);
        File file = new File(AndroidUtilities.getCacheDir(), "astra-keyboard-" + Utilities.MD5(backgroundImage) + ".img");
        AstraHttp.executor.execute(() -> {
            if (file.exists()) {
                decode(file, key, small);
            } else {
                AstraHttp.download(backgroundImage, file, MAX_IMAGE, null, result -> AstraHttp.executor.execute(() -> decode(file, key, small)));
            }
        });
    }

    private static void decode(File file, String key, boolean small) {
        Bitmap image = null;
        try {
            if (file.exists() && file.length() < MAX_IMAGE) {
                BitmapFactory.Options options = new BitmapFactory.Options();
                options.inJustDecodeBounds = true;
                BitmapFactory.decodeFile(file.getAbsolutePath(), options);
                int sample = Math.max(1, Integer.highestOneBit(Math.max(1, Math.max(options.outWidth, options.outHeight) / 1440)));
                // No more pixels than the keys cover: the picture fills them and is cut.
                int x = AndroidUtilities.displaySize.x, y = AndroidUtilities.displaySize.y;
                int width = small ? Math.min(x, y) : Math.max(x, y), height = AndroidUtilities.dp(small ? 190 : 400);
                while (width > 0 && options.outWidth / (sample * 2) >= width && options.outHeight / (sample * 2) >= height) {
                    sample *= 2;
                }
                options.inSampleSize = sample;
                options.inJustDecodeBounds = false;
                image = BitmapFactory.decodeFile(file.getAbsolutePath(), options);
            }
        } catch (Throwable e) {
            FileLog.e(e);
        }
        if (image == null) {
            file.delete();
        }
        Bitmap result = image;
        AndroidUtilities.runOnUIThread(() -> {
            if (result != null) {
                images.put(key, result);
            }
            ArrayList<ImageCallback> callbacks = waiting.remove(key);
            for (int i = 0; callbacks != null && i < callbacks.size(); i++) {
                callbacks.get(i).run(result);
            }
        });
    }

    private static final String BUILT_IN =
        "[{\"id\": \"astra\", \"name\": \"AstraGram\", \"author\": \"AstraGram\", \"background\": [\"#1a1033\", \"#0c1a3a\"], \"key\": \"#ffffff1f\", \"keyText\": \"#ffffff\", \"special\": \"#ffffff12\", \"specialText\": \"#ffffffcc\", \"accent\": \"#8b5cf6\", \"accentText\": \"#ffffff\", \"keyBorder\": \"#ffffff22\", \"cornerRadius\": 9, \"shadow\": false, \"font\": \"rounded\", \"pressed\": \"#8b5cf666\"}," +
        "{\"id\": \"neon\", \"name\": \"Neon\", \"author\": \"AstraGram\", \"background\": [\"#05050a\"], \"key\": \"#00000000\", \"keyText\": \"#5ff7ff\", \"special\": \"#00000000\", \"specialText\": \"#ff4fd8\", \"accent\": \"#ff4fd833\", \"accentText\": \"#ff4fd8\", \"keyBorder\": \"#5ff7ff88\", \"glow\": \"#5ff7ff\", \"cornerRadius\": 8, \"shadow\": false, \"font\": \"rounded\", \"pressed\": \"#5ff7ff33\"}," +
        "{\"id\": \"sakura\", \"name\": \"Sakura\", \"author\": \"AstraGram\", \"background\": [\"#ffd6e5\", \"#f7a8c4\"], \"key\": \"#ffffffd9\", \"keyText\": \"#7a2848\", \"special\": \"#ffffff80\", \"specialText\": \"#7a2848\", \"accent\": \"#e0457b\", \"accentText\": \"#ffffff\", \"cornerRadius\": 12, \"shadow\": true, \"font\": \"rounded\", \"pressed\": \"#ffb3cc\"}," +
        "{\"id\": \"ocean\", \"name\": \"Ocean\", \"author\": \"AstraGram\", \"background\": [\"#0b3d5c\", \"#1b7fa6\", \"#3ec1d3\"], \"key\": \"#ffffff2e\", \"keyText\": \"#ffffff\", \"special\": \"#00000026\", \"specialText\": \"#e6fbff\", \"accent\": \"#ffffff\", \"accentText\": \"#0b3d5c\", \"keyBorder\": \"#ffffff33\", \"cornerRadius\": 10, \"shadow\": false, \"font\": \"default\", \"pressed\": \"#ffffff55\"}," +
        "{\"id\": \"matrix\", \"name\": \"Matrix\", \"author\": \"AstraGram\", \"background\": [\"#000000\", \"#001a08\"], \"key\": \"#00ff4114\", \"keyText\": \"#33ff66\", \"special\": \"#00ff410a\", \"specialText\": \"#1fcc4f\", \"accent\": \"#00ff41\", \"accentText\": \"#000000\", \"keyBorder\": \"#00ff4155\", \"glow\": \"#00ff41\", \"cornerRadius\": 3, \"shadow\": false, \"font\": \"mono\", \"pressed\": \"#00ff4144\"}," +
        "{\"id\": \"gold\", \"name\": \"Gold\", \"author\": \"AstraGram\", \"background\": [\"#0d0b07\", \"#1f1a10\"], \"key\": \"#ffffff0d\", \"keyText\": \"#f2cf75\", \"special\": \"#ffffff08\", \"specialText\": \"#c9a24a\", \"accent\": \"#d4a740\", \"accentText\": \"#1a1408\", \"keyBorder\": \"#d4a74066\", \"cornerRadius\": 7, \"shadow\": false, \"font\": \"serif\", \"pressed\": \"#d4a74044\"}," +
        "{\"id\": \"candy\", \"name\": \"Candy\", \"author\": \"AstraGram\", \"background\": [\"#a1c4fd\", \"#c2e9fb\", \"#fbc2eb\"], \"key\": \"#ffffffcc\", \"keyText\": \"#5b3fa0\", \"special\": \"#ffffff73\", \"specialText\": \"#5b3fa0\", \"accent\": \"#ff7eb3\", \"accentText\": \"#ffffff\", \"cornerRadius\": 14, \"shadow\": true, \"font\": \"rounded\", \"pressed\": \"#ffffff\"}," +
        "{\"id\": \"graphite\", \"name\": \"Graphite\", \"author\": \"AstraGram\", \"background\": [\"#1c1c1e\"], \"key\": \"#3a3a3c\", \"keyText\": \"#ffffff\", \"special\": \"#2c2c2e\", \"specialText\": \"#ffffff\", \"accent\": \"#0a84ff\", \"accentText\": \"#ffffff\", \"cornerRadius\": 6, \"shadow\": true, \"font\": \"default\", \"pressed\": \"#5a5a5e\"}," +
        "{\"id\": \"paper\", \"name\": \"Paper\", \"author\": \"AstraGram\", \"background\": [\"#d1d3d9\"], \"key\": \"#ffffff\", \"keyText\": \"#111111\", \"special\": \"#adb1bb\", \"specialText\": \"#111111\", \"accent\": \"#007aff\", \"accentText\": \"#ffffff\", \"cornerRadius\": 6, \"shadow\": true, \"font\": \"default\", \"pressed\": \"#e5e5ea\"}," +
        "{\"id\": \"sunset\", \"name\": \"Sunset\", \"author\": \"AstraGram\", \"background\": [\"#2b1055\", \"#d53369\", \"#ffb347\"], \"key\": \"#ffffff26\", \"keyText\": \"#ffffff\", \"special\": \"#00000026\", \"specialText\": \"#fff1e0\", \"accent\": \"#ffffff\", \"accentText\": \"#d53369\", \"keyBorder\": \"#ffffff30\", \"cornerRadius\": 11, \"shadow\": false, \"font\": \"rounded\", \"pressed\": \"#ffffff50\"}]";
}
