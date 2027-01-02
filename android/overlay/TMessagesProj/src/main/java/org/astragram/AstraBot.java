package org.astragram;

import android.content.Context;
import android.content.SharedPreferences;
import android.net.Uri;
import android.os.SystemClock;
import android.text.TextUtils;

import org.json.JSONObject;
import org.telegram.messenger.AndroidUtilities;
import org.telegram.messenger.ApplicationLoader;
import org.telegram.messenger.FileLog;
import org.telegram.messenger.MessagesController;
import org.telegram.messenger.UserConfig;
import org.telegram.messenger.Utilities;
import org.telegram.tgnet.ConnectionsManager;
import org.telegram.tlgen.*;

import java.util.ArrayList;
import java.util.HashMap;
import java.util.Map;

/**
 * AstraGram's bot and its server: streaks, gifts, the badge, Plus, feedback. An account is connected only after its
 * user agreed ({@link AstraBotGate}); with "Connection to the server" off nothing is sent at all. All on the main thread.
 */
public class AstraBot {
    static final String DEFAULT_USERNAME = "infoastragram_bot";
    private static final String DEFAULT_URL = "https://astragram-streak-bot.dedsec-reth0.workers.dev";

    /** {@code object} is null when the call failed or was refused; {@code status} is 0 without an answer. */
    public interface Callback {
        void run(JSONObject object, int status);
    }

    public interface Done {
        void run(boolean ok);
    }

    private static final HashMap<Long, Long> lastTry = new HashMap<>();
    private static final HashMap<Long, Integer> failures = new HashMap<>();
    private static long lastUnlinkTry;

    /** Tokens and what waits for them: not in the settings, so that they are never in a backup file. */
    static SharedPreferences prefs() {
        return ApplicationLoader.applicationContext.getSharedPreferences("astragram_bot", Context.MODE_PRIVATE);
    }

    public static String username() {
        String value = AstraConfig.streakBotUsername.replace("@", "").trim();
        return value.isEmpty() ? DEFAULT_USERNAME : value;
    }

    static String server() {
        String value = AstraConfig.streakBotURL.trim();
        if (value.isEmpty()) {
            value = DEFAULT_URL;
        }
        while (value.endsWith("/")) {
            value = value.substring(0, value.length() - 1);
        }
        return value;
    }

    public static boolean isAvailable() {
        return AstraConfig.serverConnection && server().startsWith("https://");
    }

    static long userId(int account) {
        return UserConfig.getInstance(account).getClientUserId();
    }

    /** Test servers have other people under the same numbers: such an account never goes to AstraGram's server. */
    static boolean isTest(int account) {
        return ConnectionsManager.getInstance(account).isTestBackend() || AstraStudio.isStudio(account);
    }

    static String token(long userId) {
        return prefs().getString("token" + userId, null);
    }

    public static boolean isLinked(int account) {
        return isAvailable() && token(userId(account)) != null;
    }

    private static void setToken(long userId, String token) {
        SharedPreferences.Editor editor = prefs().edit();
        if (token == null) {
            editor.remove("token" + userId).remove("loggedIn" + userId).remove("relinked" + userId).remove("pending" + userId);
        } else {
            editor.putString("token" + userId, token).putLong("loggedIn" + userId, System.currentTimeMillis()).remove("declined" + userId).remove("relinked" + userId).remove("pending" + userId);
            for (String key : prefs().getAll().keySet()) {
                if (key.startsWith("unlink" + userId + "_")) {
                    editor.remove(key);
                }
            }
            AstraGifts.onLinked(userId);
        }
        editor.commit();
    }

    private static ArrayList<Long> linkedUsers() {
        ArrayList<Long> result = new ArrayList<>();
        for (String key : prefs().getAll().keySet()) {
            if (key.startsWith("token")) {
                result.add(Long.parseLong(key.substring(5)));
            }
        }
        return result;
    }

    // Requests.

    /** A call of a connected account. */
    static void request(int account, String path, JSONObject body, Callback callback) {
        String token = token(userId(account));
        if (!isAvailable() || token == null || isTest(account)) {
            callback.run(null, 0);
            return;
        }
        call(path, token, body, false, callback);
    }

    static void call(String path, String token, JSONObject body, boolean withErrors, Callback callback) {
        Map<String, String> headers = new HashMap<>();
        // The version, for the admin's list of people.
        headers.put("x-astra-app", "android " + AstraVersion.NAME);
        if (!TextUtils.isEmpty(token)) {
            headers.put("Authorization", "Bearer " + token);
        }
        AstraHttp.request("POST", server() + path, headers, body == null ? "{}" : body.toString(), 30000, (code, text) -> {
            if (code == 410 && !TextUtils.isEmpty(token)) {
                dataWasDeleted(token);
            }
            JSONObject object = null;
            if (code == 200 || withErrors) {
                try {
                    object = new JSONObject(text);
                } catch (Exception ignore) {
                }
            }
            callback.run(object, code);
        });
    }

    /** A long that may come as text: optLong reads text as a double, which changes the last digits of a gift's id. */
    static long big(JSONObject object, String key) {
        try {
            return Long.parseLong(object.optString(key, "0"));
        } catch (NumberFormatException e) {
            return object.optLong(key);
        }
    }

    static JSONObject json(Object... pairs) {
        JSONObject object = new JSONObject();
        try {
            for (int i = 0; i + 1 < pairs.length; i += 2) {
                object.put((String) pairs[i], pairs[i + 1]);
            }
        } catch (Exception e) {
            FileLog.e(e);
        }
        return object;
    }

    // Connecting.

    private static String newToken() {
        byte[] bytes = new byte[24];
        Utilities.random.nextBytes(bytes);
        return Utilities.bytesToHex(bytes).toLowerCase();
    }

    interface UserCallback {
        void run(TLGen_User user);
    }

    static void findBot(int account, UserCallback callback) {
        boolean[] finished = new boolean[1];
        UserCallback once = user -> {
            if (!finished[0]) {
                finished[0] = true;
                callback.run(user);
            }
        };
        AndroidUtilities.runOnUIThread(() -> once.run(null), 12000);
        MessagesController controller = MessagesController.getInstance(account);
        controller.getUserNameResolver().resolve(username(), id -> AndroidUtilities.runOnUIThread(() -> {
            TLGen_User user = id == null || id <= 0 ? null : controller.getUser(id);
            once.run(user != null && user.bot ? user : null);
        }));
    }

    /** The data Telegram signs for the bot's web app: it names this account and proves it to the server. */
    private static void signedData(int account, TLGen_User bot, Utilities.Callback<String> callback) {
        TLMethod_messages_requestWebView req = new TLMethod_messages_requestWebView();
        req.peer = MessagesController.getInstance(account).getInputPeer(bot.id);
        req.bot = MessagesController.getInstance(account).getInputUser(bot);
        req.url = server() + "/webapp";
        req.platform = "android";
        ConnectionsManager.getInstance(account).sendRequest(req, (response, error) -> {
            String result = null;
            if (response instanceof TLGen_WebViewResult) {
                String fragment = Uri.parse(((TLGen_WebViewResult) response).url).getEncodedFragment();
                if (fragment != null) {
                    for (String part : fragment.split("&")) {
                        if (part.startsWith("tgWebAppData=")) {
                            result = Uri.decode(part.substring(13));
                        }
                    }
                }
            }
            final String data = result;
            AndroidUtilities.runOnUIThread(() -> callback.run(data));
        }, ConnectionsManager.RequestFlagFailOnServerErrors);
    }

    /**
     * Connects the account without a message in the bot's chat. When that fails the bot gets what pressing Start would
     * send and asks there: the account is connected once its user confirms, until then {@code callback} hears no.
     */
    static void link(int account, Done callback) {
        link(account, true, callback);
    }

    /** The bot asked to confirm the connection, less than a day ago. */
    private static String pending(long userId) {
        String[] parts = prefs().getString("pending" + userId, "").split(" ");
        return parts.length == 2 && Math.abs(System.currentTimeMillis() - Long.parseLong(parts[1])) < 24 * 3600000L && !AstraBotGate.isDeclined(userId) ? parts[0] : null;
    }

    private static void checkConfirmed(int account, int tries) {
        long userId = userId(account);
        String token = pending(userId);
        if (token == null || !isAvailable()) {
            return;
        }
        call("/api/hello", token, json(), false, (object, status) -> {
            if (userId(account) != userId || !token.equals(pending(userId))) {
                return;
            }
            if (status == 200) {
                setToken(userId, token);
                AstraBotGate.done(userId);
                AstraStreaks.syncNow(account, null);
            } else if (tries > 0) {
                AndroidUtilities.runOnUIThread(() -> checkConfirmed(account, tries - 1), 10000);
            }
        });
    }

    /** What to say after {@link #link} did not connect: to confirm in the bot, or {@code otherwise}. */
    static void tellNotLinked(org.telegram.ui.ActionBar.BaseFragment from, String otherwise) {
        if (pending(userId(from.getCurrentAccount())) == null || from.getParentActivity() == null) {
            AstraUI.toast(from, otherwise);
            return;
        }
        AstraUI.confirm(from.getParentActivity(), AstraStrings.t("Подтвердите в боте", "Confirm in the Bot"),
            AstraStrings.t("Бот @" + username() + " прислал вопрос о подключении. Откройте его и подтвердите, AstraGram подключится сам.", "The bot @" + username() + " sent a question about the connection. Open it and confirm, AstraGram connects by itself."),
            AstraStrings.t("Открыть бота", "Open the Bot"), false, () -> org.telegram.messenger.browser.Browser.openUrl(from.getParentActivity(), "https://t.me/" + username()));
    }

    private static void link(int account, boolean byHand, Done callback) {
        long userId = userId(account);
        if (!isAvailable() || isTest(account) || userId == 0) {
            callback.run(false);
            return;
        }
        String token = newToken();
        findBot(account, bot -> {
            if (bot == null) {
                callback.run(false);
                return;
            }
            Runnable fallback = () -> {
                if (!byHand) {
                    callback.run(false);
                    return;
                }
                TLMethod_messages_startBot req = new TLMethod_messages_startBot();
                req.bot = MessagesController.getInstance(account).getInputUser(bot);
                req.peer = MessagesController.getInstance(account).getInputPeer(bot.id);
                req.start_param = "l" + token;
                req.random_id = Utilities.random.nextLong();
                ConnectionsManager.getInstance(account).sendRequest(req, (response, error) -> AndroidUtilities.runOnUIThread(() -> {
                    if (error == null) {
                        MessagesController.getInstance(account).processUpdates((TLGen_Updates) response, false);
                        prefs().edit().putString("pending" + userId, token + " " + System.currentTimeMillis()).apply();
                        AndroidUtilities.runOnUIThread(() -> checkConfirmed(account, 18), 10000);
                    }
                    callback.run(false);
                }), ConnectionsManager.RequestFlagFailOnServerErrors);
            };
            signedData(account, bot, data -> {
                if (data == null) {
                    fallback.run();
                    return;
                }
                call("/api/login", token, json("initData", data), false, (object, status) -> {
                    if (object != null && object.optBoolean("ok")) {
                        setToken(userId, token);
                        callback.run(true);
                    } else {
                        fallback.run();
                    }
                });
            });
        });
    }

    /** At launch and on a return to the app: connects an account whose user agreed, or says hello at most once an hour. */
    static void register(int account) {
        sendUnlinks(false);
        if (!UserConfig.getInstance(account).isClientActivated() || !isAvailable() || isTest(account)) {
            return;
        }
        long userId = userId(account);
        String token = token(userId);
        checkConfirmed(account, 0);
        if (token == null && (!AstraBotGate.isDone(userId) || AstraBotGate.isDeclined(userId))) {
            return;
        }
        long now = SystemClock.elapsedRealtime();
        Long last = lastTry.get(userId);
        if (last != null && now - last < 3600000) {
            return;
        }
        lastTry.put(userId, now);
        Runnable relink = () -> {
            // The server did take this token: it may not know it yet.
            if (token != null && Math.abs(System.currentTimeMillis() - prefs().getLong("loggedIn" + userId, 0)) < 24 * 3600000L) {
                return;
            }
            link(account, false, ok -> {
                if (ok) {
                    failures.remove(userId);
                    AstraGifts.refresh(account, true);
                    AstraStreaks.syncNow(account, null);
                    return;
                }
                // Again in 1, 4, 16 and 64 minutes, then every 4 hours.
                int count = failures.containsKey(userId) ? failures.get(userId) : 0;
                failures.put(userId, count + 1);
                long delay = Math.min(60000L << (2 * Math.min(count, 5)), 4 * 3600000L);
                lastTry.put(userId, SystemClock.elapsedRealtime() - 3600000 + delay);
                AndroidUtilities.runOnUIThread(() -> register(account), delay + 5000);
            });
        };
        if (token == null) {
            relink.run();
        } else {
            call("/api/hello", token, json(), false, (object, status) -> {
                if (status == 401) {
                    relink.run();
                }
            });
        }
    }

    // Disconnecting.

    private static void forget(long userId) {
        setToken(userId, null);
        lastTry.remove(userId);
        failures.remove(userId);
    }

    static boolean anotherLinked(long userId) {
        for (long id : linkedUsers()) {
            if (id != userId) {
                return true;
            }
        }
        return false;
    }

    /** The server deletes what it has of the account. Without a network the token waits until it could be sent. */
    static void unlink(long userId) {
        String token = token(userId);
        if (token != null) {
            prefs().edit().putString("unlink" + userId + "_" + System.currentTimeMillis(), token).commit();
        }
        forget(userId);
        AstraOwn.disconnected(userId);
        sendUnlinks(true);
    }

    static void unlinkAll() {
        for (long id : linkedUsers()) {
            unlink(id);
        }
    }

    private static void sendUnlinks(boolean now) {
        long time = SystemClock.elapsedRealtime();
        if (!now && lastUnlinkTry != 0 && time - lastUnlinkTry < 60000) {
            return;
        }
        lastUnlinkTry = time;
        for (Map.Entry<String, ?> entry : prefs().getAll().entrySet()) {
            if (entry.getKey().startsWith("unlink")) {
                call("/api/unlink", (String) entry.getValue(), json(), false, (object, status) -> {
                    if (status == 200 || status == 401 || status == 410) {
                        prefs().edit().remove(entry.getKey()).apply();
                    }
                });
            }
        }
    }

    /** 410: the account's data was deleted on another device or on the site, and must not come back by itself. */
    private static void dataWasDeleted(String token) {
        for (long id : linkedUsers()) {
            if (token.equals(token(id))) {
                forget(id);
                AstraOwn.disconnected(id);
                AstraBotGate.decline(id);
                if (linkedUsers().isEmpty()) {
                    AstraConfig.set("serverConnection", false);
                }
            }
        }
    }

    /** "Delete my data": the server forgets everything about the account. */
    static void deleteData(int account, Done callback) {
        long userId = userId(account);
        Callback finish = (object, status) -> {
            boolean ok = object != null && object.optBoolean("ok");
            if (ok) {
                forget(userId);
                AstraOwn.disconnected(userId);
            }
            callback.run(ok);
            if (ok && object.optBoolean("renewalPending") && AstraUI.fragment() != null) {
                AstraUI.message(AstraUI.fragment().getParentActivity(), "AstraGram Plus", AstraStrings.t("Продление Plus пока не отключилось. Проверьте в Telegram: Настройки → «Мои звёзды».", "The renewal of Plus is not off yet. Check Telegram Settings → My Stars."));
            }
        };
        Runnable signed = () -> findBot(account, bot -> {
            if (bot == null) {
                callback.run(false);
                return;
            }
            signedData(account, bot, data -> {
                if (data == null) {
                    callback.run(false);
                } else {
                    call("/api/delete", "", json("initData", data), false, finish);
                }
            });
        });
        String token = token(userId);
        if (token == null) {
            signed.run();
            return;
        }
        call("/api/delete", token, json(), false, (object, status) -> {
            if (status == 401 || status == 403) {
                signed.run();
            } else {
                finish.run(object, status);
            }
        });
    }

    public static void onLogout(int account) {
        long userId = userId(account);
        if (userId != 0) {
            forget(userId);
        }
    }
}
