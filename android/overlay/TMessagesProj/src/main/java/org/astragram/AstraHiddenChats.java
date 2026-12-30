package org.astragram;

import android.content.Context;
import android.content.SharedPreferences;

import org.telegram.messenger.AndroidUtilities;
import org.telegram.messenger.ApplicationLoader;
import org.telegram.messenger.FileLog;
import org.telegram.messenger.MessagesController;
import org.telegram.messenger.NotificationCenter;
import org.telegram.messenger.UserConfig;
import org.telegram.messenger.Utilities;

import java.nio.charset.StandardCharsets;
import java.security.SecureRandom;
import java.util.ArrayList;
import java.util.HashMap;
import java.util.HashSet;

import javax.crypto.SecretKeyFactory;
import javax.crypto.spec.PBEKeySpec;

/**
 * Chats that leave the list, search and notifications until their owner opens the list of them, as on the iPhone. Each
 * account has its own.
 *
 * The second passcode adds a second list per account: ordinary chats until the app is opened with that passcode, hidden
 * from then on until the main one is entered. While it is in use the settings do not tell that anything is hidden.
 */
public class AstraHiddenChats {
    private static HashMap<String, ArrayList<Long>> lists;
    private static volatile boolean secondActive;
    /** Account number -> what is hidden there now. */
    private static final HashMap<Integer, HashSet<Long>> hidden = new HashMap<>();

    private static SharedPreferences prefs() {
        return ApplicationLoader.applicationContext.getSharedPreferences("astra_hidden", Context.MODE_PRIVATE);
    }

    private static synchronized void load() {
        if (lists != null) {
            return;
        }
        lists = new HashMap<>();
        for (String key : prefs().getAll().keySet()) {
            if (!key.startsWith("chats_")) {
                continue;
            }
            ArrayList<Long> ids = new ArrayList<>();
            for (String id : prefs().getString(key, "").split(",")) {
                long value = Utilities.parseLong(id);
                if (value != 0) {
                    ids.add(value);
                }
            }
            lists.put(key, ids);
        }
        secondActive = prefs().getBoolean("secondActive", false);
    }

    private static String key(int account, String list) {
        return "chats_" + list + "_" + UserConfig.getInstance(account).getClientUserId();
    }

    private static ArrayList<Long> list(int account, String list) {
        load();
        ArrayList<Long> ids = lists.get(key(account, list));
        return ids == null ? new ArrayList<>() : ids;
    }

    private static void store(int account, String list, ArrayList<Long> ids) {
        load();
        lists.put(key(account, list), ids);
        prefs().edit().putString(key(account, list), android.text.TextUtils.join(",", ids)).commit();
    }

    private static synchronized void changed() {
        hidden.clear();
        AndroidUtilities.runOnUIThread(() -> {
            for (int account = 0; account < UserConfig.MAX_ACCOUNT_COUNT; account++) {
                if (UserConfig.getInstance(account).isClientActivated()) {
                    MessagesController.getInstance(account).sortDialogs(null);
                    org.telegram.messenger.MediaDataController hints = org.telegram.messenger.MediaDataController.getInstance(account);
                    int number = account;
                    hints.hints.removeIf(peer -> isHidden(number, org.telegram.messenger.DialogObject.getPeerDialogId(peer.peer)));
                    NotificationCenter.getInstance(account).postNotificationName(NotificationCenter.dialogsNeedReload);
                    org.telegram.messenger.NotificationsController.getInstance(account).showNotifications();
                }
            }
        });
    }

    public static synchronized boolean isHidden(int account, long dialogId) {
        HashSet<Long> ids = hidden.get(account);
        if (ids == null) {
            if (UserConfig.getInstance(account).getClientUserId() == 0) {
                return false;
            }
            ids = new HashSet<>(list(account, "hidden"));
            if (secondActive) {
                ids.addAll(list(account, "second"));
            }
            hidden.put(account, ids);
        }
        return !ids.isEmpty() && ids.contains(dialogId);
    }

    public static boolean hides(int account, Object peer) {
        if (peer instanceof org.telegram.tgnet.TLRPC.User) {
            return isHidden(account, ((org.telegram.tgnet.TLRPC.User) peer).id);
        }
        return peer instanceof org.telegram.tgnet.TLRPC.Chat && isHidden(account, -((org.telegram.tgnet.TLRPC.Chat) peer).id);
    }

    /** Hidden so that not even the owner's fingerprint opens it: the second passcode is in use. */
    static synchronized boolean isConcealed(int account, long dialogId) {
        return isHidden(account, dialogId) && secondActive && !list(account, "added").contains(dialogId);
    }

    /** What the Hidden Chats screen names. */
    static synchronized ArrayList<Long> listed(int account) {
        return new ArrayList<>(list(account, secondActive ? "added" : "hidden"));
    }

    static void set(int account, ArrayList<Long> ids) {
        synchronized (AstraHiddenChats.class) {
            ArrayList<Long> unique = new ArrayList<>(new java.util.LinkedHashSet<>(ids));
            if (secondActive) {
                unique.removeIf(id -> isConcealed(account, id));
                ArrayList<Long> all = new ArrayList<>(list(account, "hidden"));
                all.removeAll(list(account, "added"));
                all.addAll(unique);
                store(account, "added", unique);
                store(account, "hidden", new ArrayList<>(new java.util.LinkedHashSet<>(all)));
            } else {
                store(account, "hidden", unique);
            }
        }
        changed();
    }

    /** A group that became a supergroup has another id. */
    public static void migrate(int account, long from, long to) {
        boolean any = false;
        synchronized (AstraHiddenChats.class) {
            for (String list : new String[]{"hidden", "second", "added"}) {
                ArrayList<Long> ids = new ArrayList<>(list(account, list));
                if (ids.contains(from) && !ids.contains(to)) {
                    ids.add(to);
                    store(account, list, ids);
                    any = true;
                }
            }
        }
        if (AstraConfig.lockedChats.contains(from) && !AstraConfig.lockedChats.contains(to)) {
            ArrayList<Long> locked = new ArrayList<>(AstraConfig.lockedChats);
            locked.add(to);
            AstraConfig.set("lockedChats", locked);
        }
        if (any) {
            changed();
        }
    }

    // The second passcode.

    public static boolean isSecondActive() {
        load();
        return secondActive;
    }

    public static boolean hasSecondPasscode() {
        return prefs().contains("secondHash");
    }

    private static String derive(String code, byte[] salt) throws Exception {
        PBEKeySpec spec = new PBEKeySpec(code.toCharArray(), salt, 60000, 256);
        return Utilities.bytesToHex(SecretKeyFactory.getInstance("PBKDF2WithHmacSHA1").generateSecret(spec).getEncoded());
    }

    static boolean setSecondPasscode(String code) {
        try {
            byte[] salt = new byte[16];
            new SecureRandom().nextBytes(salt);
            prefs().edit().putString("secondSalt", Utilities.bytesToHex(salt)).putString("secondHash", derive(code, salt)).commit();
            return true;
        } catch (Exception e) {
            FileLog.e(e);
            return false;
        }
    }

    public static void removeSecondPasscode() {
        synchronized (AstraHiddenChats.class) {
            load();
            // Only after the main passcode does one get here.
            secondActive = false;
            SharedPreferences.Editor editor = prefs().edit().putBoolean("secondActive", false).remove("secondHash").remove("secondSalt");
            for (String key : new ArrayList<>(lists.keySet())) {
                if (key.startsWith("chats_second_")) {
                    lists.remove(key);
                    editor.remove(key);
                }
            }
            editor.commit();
        }
        changed();
    }

    static ArrayList<Long> secondChats(int account) {
        return new ArrayList<>(list(account, "second"));
    }

    static void setSecondChats(int account, ArrayList<Long> ids) {
        store(account, "second", new ArrayList<>(ids));
        changed();
    }

    /** The lock screen got a code that is not the main one. True when it is the second: the app opens without its chats. */
    public static boolean open(String code) {
        String hash = prefs().getString("secondHash", null);
        if (hash == null) {
            return false;
        }
        try {
            if (!hash.equals(derive(code, Utilities.hexToBytes(prefs().getString("secondSalt", ""))))) {
                return false;
            }
        } catch (Exception e) {
            FileLog.e(e);
            return false;
        }
        setSecondActive(true);
        return true;
    }

    /** The lock screen got the main code. */
    public static void openedWithMain() {
        setSecondActive(false);
    }

    private static void setSecondActive(boolean active) {
        load();
        if (secondActive == active) {
            return;
        }
        synchronized (AstraHiddenChats.class) {
            secondActive = active;
            SharedPreferences.Editor editor = prefs().edit().putBoolean("secondActive", active);
            for (String key : new ArrayList<>(lists.keySet())) {
                if (key.startsWith("chats_added_")) {
                    lists.remove(key);
                    editor.remove(key);
                }
            }
            editor.commit();
        }
        changed();
        if (active) {
            AstraLock.closeEverything();
        }
    }
}
