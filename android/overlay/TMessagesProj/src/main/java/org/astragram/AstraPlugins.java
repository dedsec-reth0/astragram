package org.astragram;

import android.content.Context;
import android.content.SharedPreferences;
import android.os.Looper;
import android.os.SystemClock;

import org.telegram.messenger.AndroidUtilities;
import org.telegram.messenger.ApplicationLoader;
import org.telegram.messenger.DispatchQueue;
import org.telegram.messenger.FileLog;
import org.telegram.messenger.MessageObject;

import java.io.ByteArrayOutputStream;
import java.io.File;
import java.io.FileInputStream;
import java.io.FileOutputStream;
import java.io.InputStream;
import java.nio.charset.StandardCharsets;
import java.security.MessageDigest;
import java.util.ArrayList;
import java.util.Arrays;
import java.util.HashMap;
import java.util.HashSet;
import java.util.Locale;
import java.util.Map;
import java.util.concurrent.ConcurrentHashMap;
import java.util.concurrent.CountDownLatch;
import java.util.concurrent.TimeUnit;

/**
 * The plugins the user installed: the same JavaScript files as on the iPhone (AstraPluginManager), run by QuickJS.
 *
 * A plugin whose header has `@permissions` gets only the hooks it names and cannot make code from text. Each call into a
 * plugin may take half a second. A file names the plugin that runs right now, so one that takes the app down with it is
 * switched off at the next launch.
 */
public class AstraPlugins {
    static final int TIME_LIMIT = 500;
    private static final int STORAGE_LIMIT = 256 * 1024;
    private static final String STORAGE = "astra_plugin_";

    public static class Info {
        public String id;
        public HashMap<String, String> header;
        public String hash;
        public boolean enabled;
        /** Why it does not run, null when it does. */
        public String error;

        public String title() {
            String name = header.get("name");
            String english = header.get("name:en");
            return AstraStrings.ru() || english == null ? (name == null ? id : name) : english;
        }

        public String description() {
            String text = header.get("description");
            String english = header.get("description:en");
            return AstraStrings.ru() || english == null ? (text == null ? "" : text) : english;
        }

        public String get(String key) {
            String value = header.get(key);
            return value == null ? "" : value;
        }

        /** Null when the plugin names none: it was made before permissions and gets every hook. */
        public HashSet<String> permissions() {
            return AstraPlugins.permissions(header);
        }
    }

    public static class Command {
        public String name;
        public Info plugin;
        public String hint;
    }

    private static class Loaded {
        Info info;
        AstraJS js;
        HashSet<String> permissions;
        boolean changesOutgoing;
        boolean hides;
        ArrayList<String> commands = new ArrayList<>();
    }

    /** What to do with a text about to be sent. */
    public static class Outgoing {
        /** Null: send nothing. */
        public final String text;

        Outgoing(String text) {
            this.text = text;
        }
    }

    private static final Object lock = new Object();
    private static ArrayList<Loaded> loaded = new ArrayList<>();
    private static volatile ArrayList<Info> infos = new ArrayList<>();
    private static volatile ArrayList<Command> commands = new ArrayList<>();
    /** Read without the lock, which a running plugin holds; changed only with it. */
    private static final ConcurrentHashMap<String, Boolean> hideCache = new ConcurrentHashMap<>();
    /** What the interface asked about and has no answer for yet; true once it stopped waiting. */
    private static final HashMap<String, Boolean> asked = new HashMap<>();
    private static final DispatchQueue hideQueue = new DispatchQueue("astraPluginHides", false);
    /** How long the interface may wait for plugins within one second. */
    private static final int WAIT_LIMIT = 100;
    private static long waitStart;
    private static long waited;
    private static final HashSet<String> hung = new HashSet<>();
    private static ArrayList<String> notices;
    private static volatile boolean anyHides;
    static final ArrayList<Runnable> listeners = new ArrayList<>();

    private static File directory() {
        File directory = new File(ApplicationLoader.getFilesDirFixed(), "astragram-plugins");
        directory.mkdirs();
        return directory;
    }

    private static SharedPreferences prefs() {
        return ApplicationLoader.applicationContext.getSharedPreferences("astra_plugins", Context.MODE_PRIVATE);
    }

    private static HashSet<String> enabledIds() {
        return new HashSet<>(prefs().getStringSet("enabled", new HashSet<>()));
    }

    private static void setEnabledIds(HashSet<String> ids) {
        prefs().edit().putStringSet("enabled", ids).commit();
    }

    static void start() {
        AstraHttp.executor.execute(() -> {
            File marker = new File(directory(), ".running");
            if (marker.exists()) {
                String id = read(marker);
                marker.delete();
                HashSet<String> ids = enabledIds();
                if (id != null && ids.remove(id)) {
                    hung.add(id);
                    setEnabledIds(ids);
                }
            }
            reload();
            if (!infos.isEmpty()) {
                AstraPluginStore.refresh(false, null);
            }
        });
    }

    // Files.

    static String read(File file) {
        try (InputStream input = new FileInputStream(file)) {
            return read(input);
        } catch (Exception e) {
            FileLog.e(e);
            return null;
        }
    }

    static String read(InputStream input) throws Exception {
        ByteArrayOutputStream bytes = new ByteArrayOutputStream();
        byte[] buffer = new byte[16384];
        int count;
        while ((count = input.read(buffer)) > 0) {
            bytes.write(buffer, 0, count);
        }
        return new String(bytes.toByteArray(), StandardCharsets.UTF_8);
    }

    static String asset(String name) {
        try (InputStream input = ApplicationLoader.applicationContext.getAssets().open("astragram/plugins/" + name)) {
            return read(input);
        } catch (Exception e) {
            FileLog.e(e);
            return "";
        }
    }

    static boolean write(File file, String text) {
        try (FileOutputStream output = new FileOutputStream(file)) {
            output.write(text.getBytes(StandardCharsets.UTF_8));
            return true;
        } catch (Exception e) {
            FileLog.e(e);
            return false;
        }
    }

    static String hash(String source) {
        try {
            StringBuilder result = new StringBuilder();
            for (byte b : MessageDigest.getInstance("SHA-256").digest(source.getBytes(StandardCharsets.UTF_8))) {
                result.append(String.format(Locale.US, "%02x", b));
            }
            return result.toString();
        } catch (Exception e) {
            throw new RuntimeException(e);
        }
    }

    // Headers.

    private static final int HEADER_LINES = 40;

    static HashMap<String, String> parseHeader(String source) {
        HashMap<String, String> result = new HashMap<>();
        String[] lines = source.split("\r\n|\r|\n", HEADER_LINES + 1);
        for (int i = 0; i < Math.min(HEADER_LINES, lines.length); i++) {
            String line = lines[i].trim();
            if (!line.startsWith("//")) {
                continue;
            }
            line = line.substring(2).trim();
            if (!line.startsWith("@")) {
                continue;
            }
            String[] parts = line.substring(1).trim().split("\\s+", 2);
            if (parts.length == 2) {
                result.put(parts[0].toLowerCase(Locale.ROOT), parts[1].trim());
            } else if (parts[0].equalsIgnoreCase("permissions")) {
                // Named and left empty: the plugin asks for nothing. Without the line it would get everything.
                result.put("permissions", "");
            }
        }
        return result;
    }

    static HashSet<String> permissions(HashMap<String, String> header) {
        String text = header.get("permissions");
        if (text == null) {
            return null;
        }
        HashSet<String> result = new HashSet<>();
        for (String word : text.toLowerCase(Locale.ROOT).split("[,\\s]+")) {
            if (word.equals("commands") || word.equals("outgoing") || word.equals("incoming")) {
                result.add(word);
            }
        }
        return result;
    }

    static ArrayList<String> usage(String source, String key) {
        ArrayList<String> result = new ArrayList<>();
        String[] lines = source.split("\r\n|\r|\n", HEADER_LINES + 1);
        for (int i = 0; i < Math.min(HEADER_LINES, lines.length); i++) {
            String[] parts = lines[i].trim().split("\\s+", 3);
            if (parts.length == 3 && parts[0].equals("//") && parts[1].equalsIgnoreCase("@" + key)) {
                result.add(parts[2].trim());
            }
        }
        return result;
    }

    /** What a usage line says after the command: ".calc 2+2 → 4" gives "2+2 → 4". */
    private static String example(String command, ArrayList<String> usage) {
        String prefix = "." + command + " ";
        for (String line : usage) {
            if (line.startsWith(prefix)) {
                String text = line.substring(prefix.length()).trim();
                return text.startsWith("— ") ? text.substring(2) : text;
            }
        }
        return "";
    }

    static Info info(String source) {
        HashMap<String, String> header = parseHeader(source);
        String id = header.get("id");
        if (id == null || !id.matches("[A-Za-z0-9._-]{1,64}") || id.startsWith(".")) {
            return null;
        }
        Info info = new Info();
        info.id = id;
        info.header = header;
        info.hash = hash(source);
        return info;
    }

    // Management.

    public static ArrayList<Info> all() {
        return infos;
    }

    public static ArrayList<Command> commands() {
        return commands;
    }

    static Info installed(String id) {
        for (Info info : infos) {
            if (info.id.equals(id)) {
                return info;
            }
        }
        return null;
    }

    static int enabledCount() {
        int count = 0;
        for (Info info : infos) {
            if (info.enabled && info.error == null) {
                count++;
            }
        }
        return count;
    }

    static String source(String id) {
        return read(new File(directory(), id + ".js"));
    }

    static ArrayList<String> sources() {
        ArrayList<String> result = new ArrayList<>();
        for (Info info : infos) {
            String source = source(info.id);
            if (source != null) {
                result.add(source);
            }
        }
        return result;
    }

    /** Installs or replaces a plugin. `done` runs on the main thread with the plugin as it is now, null if it is none. */
    static void install(String source, boolean enable, AndroidUtilitiesCallback done) {
        AstraHttp.executor.execute(() -> {
            Info info = info(source);
            if (info != null) {
                File file = new File(directory(), info.id + ".js");
                if (file.exists()) {
                    String previous = read(file);
                    // Another author's plugin under the same id must not get what the old one kept.
                    if (previous != null && !info.get("author").equals(info(previous) == null ? "" : info(previous).get("author"))) {
                        storage(info.id).edit().clear().commit();
                    }
                }
                hung.remove(info.id);
                if (write(file, source)) {
                    HashSet<String> ids = enabledIds();
                    if (enable) {
                        ids.add(info.id);
                    } else {
                        ids.remove(info.id);
                    }
                    setEnabledIds(ids);
                    reload();
                }
            }
            Info result = info == null ? null : installed(info.id);
            if (done != null) {
                AndroidUtilities.runOnUIThread(() -> done.run(result));
            }
        });
    }

    interface AndroidUtilitiesCallback {
        void run(Info info);
    }

    static void setEnabled(String id, boolean enabled) {
        AstraHttp.executor.execute(() -> {
            hung.remove(id);
            HashSet<String> ids = enabledIds();
            if (enabled) {
                ids.add(id);
            } else {
                ids.remove(id);
            }
            setEnabledIds(ids);
            reload();
        });
    }

    static void remove(String id) {
        AstraHttp.executor.execute(() -> {
            new File(directory(), id + ".js").delete();
            storage(id).edit().clear().commit();
            HashSet<String> ids = enabledIds();
            ids.remove(id);
            setEnabledIds(ids);
            reload();
        });
    }

    static void reload() {
        synchronized (lock) {
            for (Loaded plugin : loaded) {
                plugin.js.close();
            }
            loaded = new ArrayList<>();
            ArrayList<Info> newInfos = new ArrayList<>();
            ArrayList<Command> newCommands = new ArrayList<>();
            HashSet<String> names = new HashSet<>();
            HashSet<String> enabled = enabledIds();
            boolean hides = false;
            File[] files = directory().listFiles((dir, name) -> name.endsWith(".js"));
            if (files == null) {
                files = new File[0];
            }
            Arrays.sort(files);
            for (File file : files) {
                String source = read(file);
                Info info = source == null ? null : info(source);
                if (info == null || !file.getName().equals(info.id + ".js")) {
                    continue;
                }
                info.enabled = enabled.contains(info.id);
                newInfos.add(info);
                String revoked = AstraPluginStore.revocation(info.hash);
                if (revoked != null) {
                    info.error = AstraStrings.t("Отключён AstraGram: ", "Switched off by AstraGram: ") + revoked;
                    continue;
                }
                if (!info.enabled) {
                    if (hung.contains(info.id)) {
                        info.error = AstraStrings.t("Отключён: приложение зависло или закрылось в этом плагине", "Switched off: the app hung or closed in this plugin");
                    }
                    continue;
                }
                try {
                    Loaded plugin = guarded(info.id, () -> load(info, source));
                    loaded.add(plugin);
                    hides |= plugin.hides;
                    ArrayList<String> usage = usage(source, "usage");
                    ArrayList<String> english = usage(source, "usage:en");
                    for (String name : plugin.commands) {
                        if (names.add(name)) {
                            Command command = new Command();
                            command.name = name;
                            command.plugin = info;
                            command.hint = example(name, AstraStrings.ru() || english.isEmpty() ? usage : english);
                            if (command.hint.isEmpty()) {
                                command.hint = info.title();
                            }
                            newCommands.add(command);
                        }
                    }
                } catch (Throwable e) {
                    info.error = e.getMessage() == null ? "error" : e.getMessage();
                }
            }
            infos = newInfos;
            commands = newCommands;
            anyHides = hides;
            hideCache.clear();
        }
        AndroidUtilities.runOnUIThread(() -> {
            for (Runnable listener : new ArrayList<>(listeners)) {
                listener.run();
            }
        });
    }

    // Running.

    private interface Call<T> {
        T run() throws AstraJS.Failure;
    }

    private static <T> T guarded(String id, Call<T> call) throws AstraJS.Failure {
        File marker = new File(directory(), ".running");
        write(marker, id);
        try {
            return call.run();
        } finally {
            marker.delete();
        }
    }

    private static SharedPreferences storage(String id) {
        return ApplicationLoader.applicationContext.getSharedPreferences(STORAGE + id, Context.MODE_PRIVATE);
    }

    private static String host(String id, int function, String first, String second) {
        if (first == null) {
            return null;
        }
        switch (function) {
            case AstraJS.LOG:
                FileLog.d("[AstraPlugin " + id + "] " + first);
                return null;
            case AstraJS.NOTIFY:
                if (notices != null) {
                    notices.add(first);
                }
                return null;
            case AstraJS.STORAGE_GET:
                return storage(id).getString(first, null);
            case AstraJS.STORAGE_SET: {
                SharedPreferences storage = storage(id);
                if (second == null) {
                    storage.edit().remove(first).apply();
                    return null;
                }
                long size = first.length() + second.length();
                for (Map.Entry<String, ?> entry : storage.getAll().entrySet()) {
                    if (!entry.getKey().equals(first)) {
                        size += entry.getKey().length() + String.valueOf(entry.getValue()).length();
                    }
                }
                if (size <= STORAGE_LIMIT) {
                    storage.edit().putString(first, second).apply();
                }
                return null;
            }
        }
        return null;
    }

    private static Loaded load(Info info, String source) throws AstraJS.Failure {
        Loaded plugin = new Loaded();
        plugin.info = info;
        plugin.js = new AstraJS((function, first, second) -> host(info.id, function, first, second));
        try {
            HashSet<String> asked = info.permissions();
            plugin.permissions = asked != null ? asked : new HashSet<>(Arrays.asList("commands", "outgoing", "incoming"));
            plugin.js.eval("var __astraVersion = " + AstraJS.quote(AstraVersion.NAME), TIME_LIMIT);
            plugin.js.eval(asset("api.js"), TIME_LIMIT);
            if (asked != null) {
                plugin.js.eval(asset("strict.js"), TIME_LIMIT);
            }
            plugin.js.eval(source, TIME_LIMIT);
            if (!Boolean.TRUE.equals(plugin.js.eval("typeof plugin === 'object' && plugin !== null", TIME_LIMIT))) {
                throw new AstraJS.Failure("plugin object is missing");
            }
            if (plugin.permissions.contains("commands")) {
                Object names = plugin.js.eval("typeof plugin.commands !== 'object' || !plugin.commands ? '' : Object.keys(plugin.commands).slice(0, 100).filter(function (k) { return typeof plugin.commands[k] === 'function' }).join('\\n')", TIME_LIMIT);
                if (names instanceof String) {
                    for (String name : ((String) names).split("\n")) {
                        if (!name.isEmpty() && name.length() <= 32 && !name.matches(".*\\s.*")) {
                            plugin.commands.add(name);
                        }
                    }
                }
            }
            plugin.changesOutgoing = plugin.permissions.contains("outgoing") && Boolean.TRUE.equals(plugin.js.eval("typeof plugin.onOutgoing === 'function'", TIME_LIMIT));
            plugin.hides = plugin.permissions.contains("incoming") && Boolean.TRUE.equals(plugin.js.eval("typeof plugin.shouldHide === 'function'", TIME_LIMIT));
            return plugin;
        } catch (AstraJS.Failure e) {
            plugin.js.close();
            throw e;
        }
    }

    /** The commands to offer for what was typed after the dot, ".plugins" among them. */
    public static void suggest(String typed, ArrayList<String> names, ArrayList<String> hints) {
        String start = typed.toLowerCase();
        for (Command command : commands) {
            if (command.name.toLowerCase().startsWith(start)) {
                names.add("." + command.name);
                hints.add(command.hint == null || command.hint.isEmpty() ? command.plugin.title() : command.hint);
            }
        }
        if ("plugins".startsWith(start)) {
            names.add(".plugins");
            hints.add(AstraStrings.pluginStoreCommandsHint());
        }
    }

    /** The plugin whose command it is, with the dot; null for none. */
    static Info owner(String command) {
        for (Command each : commands) {
            if (command.length() == each.name.length() + 1 && command.endsWith(each.name)) {
                return each.plugin;
            }
        }
        return null;
    }

    public static boolean isCommand(CharSequence text) {
        if (text == null || text.length() < 2 || text.charAt(0) != '.') {
            return false;
        }
        String name = text.toString().substring(1).split(" ", 2)[0];
        for (Command command : commands) {
            if (command.name.equals(name)) {
                return true;
            }
        }
        return false;
    }

    /** What the plugins make of a text about to be sent, null when they leave it alone. Slow at most half a second a plugin. */
    static Outgoing outgoing(String text, long chatId) {
        if (loaded.isEmpty()) {
            return null;
        }
        synchronized (lock) {
            String chat = "{id: " + chatId + "}";
            if (text.startsWith(".")) {
                String[] parts = text.substring(1).split(" ", 2);
                for (Loaded plugin : loaded) {
                    if (!plugin.commands.contains(parts[0])) {
                        continue;
                    }
                    notices = new ArrayList<>();
                    Object result;
                    try {
                        result = guarded(plugin.info.id, () -> plugin.js.eval("plugin.commands[" + AstraJS.quote(parts[0]) + "](" + AstraJS.quote(parts.length > 1 ? parts[1] : "") + ", " + chat + ")", TIME_LIMIT));
                    } catch (AstraJS.Failure e) {
                        // The command failed: the user's text goes out as written, not lost.
                        FileLog.d("[AstraPlugin " + plugin.info.id + "] error: " + e.getMessage());
                        return null;
                    } finally {
                        ArrayList<String> said = notices;
                        notices = null;
                        // The command may have changed what the plugin hides.
                        hideCache.clear();
                        if (!said.isEmpty()) {
                            String notice = android.text.TextUtils.join("\n", said);
                            // Under the plugin's name, so that it cannot pass for the app's own words.
                            AndroidUtilities.runOnUIThread(() -> {
                                AstraUI.message(AstraUI.context(), plugin.info.title(), notice.length() > 2000 ? notice.substring(0, 2000) : notice);
                                AstraScreens.redrawChats();
                            });
                        }
                    }
                    return new Outgoing(result instanceof String && !((String) result).isEmpty() ? (String) result : null);
                }
            }
            String current = text;
            for (Loaded plugin : loaded) {
                if (!plugin.changesOutgoing) {
                    continue;
                }
                String before = current;
                try {
                    Object result = guarded(plugin.info.id, () -> plugin.js.eval("plugin.onOutgoing(" + AstraJS.quote(before) + ", " + chat + ")", TIME_LIMIT));
                    if (result == null) {
                        return new Outgoing(null);
                    }
                    if (result instanceof String) {
                        current = (String) result;
                    }
                } catch (AstraJS.Failure e) {
                    FileLog.d("[AstraPlugin " + plugin.info.id + "] error: " + e.getMessage());
                }
            }
            return current.equals(text) ? null : new Outgoing(current);
        }
    }

    public static boolean hides(MessageObject message) {
        if (!anyHides || message == null || message.messageOwner == null) {
            return false;
        }
        String text = message.messageOwner.message == null ? "" : message.messageOwner.message;
        String key = message.getDialogId() + ":" + message.getId() + ":" + text.hashCode();
        Boolean known = hideCache.get(key);
        if (known != null) {
            return known;
        }
        String object = "{text: " + AstraJS.quote(text) + ", id: " + message.getId() + ", chatId: " + AstraMessageDetails.botApiId(message.currentAccount, message.getDialogId())
            + ", authorId: " + AstraMessageDetails.botApiId(message.currentAccount, message.getFromChatId()) + "}";
        if (Looper.myLooper() != Looper.getMainLooper()) {
            return hides(key, object);
        }
        synchronized (asked) {
            if (asked.containsKey(key)) {
                return false;
            }
            asked.put(key, false);
        }
        if (!hideQueue.isAlive()) {
            hideQueue.start();
        }
        CountDownLatch latch = new CountDownLatch(1);
        hideQueue.postRunnable(() -> {
            boolean hide = false;
            try {
                hide = hides(key, object);
            } catch (Throwable e) {
                FileLog.e(e);
            }
            boolean late;
            synchronized (asked) {
                late = Boolean.TRUE.equals(asked.remove(key));
            }
            latch.countDown();
            if (hide && late) {
                AndroidUtilities.cancelRunOnUIThread(hideLate);
                AndroidUtilities.runOnUIThread(hideLate, 50);
            }
        });
        long now = SystemClock.elapsedRealtime();
        if (now - waitStart > 1000) {
            waitStart = now;
            waited = 0;
        }
        try {
            latch.await(Math.max(0, WAIT_LIMIT - waited), TimeUnit.MILLISECONDS);
        } catch (InterruptedException e) {
            FileLog.e(e);
        }
        waited += SystemClock.elapsedRealtime() - now;
        synchronized (asked) {
            if (asked.containsKey(key)) {
                asked.put(key, true);
            }
        }
        return Boolean.TRUE.equals(hideCache.get(key));
    }

    /** The interface showed a message before a slow plugin said to hide it. */
    private static final Runnable hideLate = AstraMessageFilter::changed;

    private static boolean hides(String key, String object) {
        synchronized (lock) {
            Boolean cached = hideCache.get(key);
            if (cached != null) {
                return cached;
            }
            boolean hide = false;
            for (Loaded plugin : loaded) {
                if (!plugin.hides) {
                    continue;
                }
                try {
                    if (Boolean.TRUE.equals(guarded(plugin.info.id, () -> plugin.js.eval("!!plugin.shouldHide(" + object + ")", TIME_LIMIT)))) {
                        hide = true;
                        break;
                    }
                } catch (AstraJS.Failure e) {
                    FileLog.d("[AstraPlugin " + plugin.info.id + "] error: " + e.getMessage());
                }
            }
            if (hideCache.size() > 5000) {
                hideCache.clear();
            }
            hideCache.put(key, hide);
            return hide;
        }
    }
}
