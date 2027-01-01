package org.astragram;

import android.appwidget.AppWidgetManager;
import android.content.ComponentName;
import android.content.Context;
import android.content.SharedPreferences;

import org.telegram.messenger.AndroidUtilities;
import org.telegram.messenger.ApplicationLoader;
import org.telegram.messenger.ChatsWidgetProvider;
import org.telegram.messenger.ContactsController;
import org.telegram.messenger.ContactsWidgetProvider;
import org.telegram.messenger.DialogObject;
import org.telegram.messenger.FeedWidgetProvider;
import org.telegram.messenger.FileLog;
import org.telegram.messenger.MessagesController;
import org.telegram.messenger.MessagesStorage;
import org.telegram.messenger.NotificationCenter;
import org.telegram.messenger.R;
import org.telegram.messenger.SharedConfig;
import org.telegram.messenger.UserConfig;
import org.telegram.messenger.Utilities;
import org.telegram.tgnet.TLRPC;
import org.telegram.tgnet.tl.TL_stories;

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
    /** User id of the account -> what is hidden there now. */
    private static final HashMap<Long, HashSet<Long>> hidden = new HashMap<>();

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

    /** Grows with every change of what is hidden. */
    public static volatile int version;

    private static synchronized void changed() {
        hidden.clear();
        version++;
        AndroidUtilities.runOnUIThread(() -> {
            for (int account = 0; account < UserConfig.MAX_ACCOUNT_COUNT; account++) {
                if (UserConfig.getInstance(account).isClientActivated()) {
                    MessagesController.getInstance(account).sortDialogs(null);
                    org.telegram.messenger.MediaDataController hints = org.telegram.messenger.MediaDataController.getInstance(account);
                    int number = account;
                    for (ArrayList<TLRPC.TL_topPeer> peers : java.util.Arrays.asList(hints.hints, hints.inlineBots, hints.guestBots, hints.webapps)) {
                        peers.removeIf(peer -> isHidden(number, org.telegram.messenger.DialogObject.getPeerDialogId(peer.peer)));
                    }
                    // The attach menu and the search read these lists as they are: without this their rows would not match.
                    NotificationCenter.getInstance(account).postNotificationName(NotificationCenter.reloadInlineHints);
                    NotificationCenter.getInstance(account).postNotificationName(NotificationCenter.reloadWebappsHints);
                    NotificationCenter.getInstance(account).postNotificationName(NotificationCenter.premiumPromoUpdated); // the birthdays above the list
                    NotificationCenter.getInstance(account).postNotificationName(NotificationCenter.dialogsNeedReload);
                    NotificationCenter.getInstance(account).postNotificationName(NotificationCenter.storiesUpdated);
                    ContactsController.getInstance(account).astraRebuildSections();
                    // The counters pass over hidden chats as they go, so everything is counted anew only here, when the hidden chats change.
                    MessagesStorage storage = MessagesStorage.getInstance(account);
                    storage.getStorageQueue().postRunnable(() -> storage.resetAllUnreadCounters(false));
                    storage.loadUnreadMessages();
                }
            }
            closedChanged();
        });
    }

    /** The home screen and the launcher's shortcuts show other chats after a chat was hidden or locked. */
    static void closedChanged() {
        AndroidUtilities.runOnUIThread(() -> {
            org.telegram.messenger.MediaDataController.getInstance(UserConfig.selectedAccount).buildShortcuts();
            AstraNotifications.removeShortcuts();
            org.telegram.messenger.TelegramMediaSession.closedChanged();
            try {
                Context context = ApplicationLoader.applicationContext;
                AppWidgetManager manager = AppWidgetManager.getInstance(context);
                if (manager == null) {
                    return;
                }
                for (Class<?> widget : new Class<?>[]{ChatsWidgetProvider.class, ContactsWidgetProvider.class, FeedWidgetProvider.class}) {
                    manager.notifyAppWidgetViewDataChanged(manager.getAppWidgetIds(new ComponentName(context, widget)), R.id.list_view);
                }
            } catch (Throwable e) {
                FileLog.e(e);
            }
        });
    }

    private static HashSet<Long> hiddenNow(int account) {
        long owner = UserConfig.getInstance(account).getClientUserId();
        HashSet<Long> ids = hidden.get(owner);
        if (ids == null) {
            if (owner == 0) {
                return new HashSet<>();
            }
            ids = new HashSet<>(list(account, "hidden"));
            if (secondActive) {
                ids.addAll(list(account, "second"));
            }
            hidden.put(owner, ids);
        }
        return ids;
    }

    public static synchronized boolean isHidden(int account, long dialogId) {
        HashSet<Long> ids = hiddenNow(account);
        return !ids.isEmpty() && ids.contains(dialogId);
    }

    private static synchronized boolean hidesAnything(int account) {
        return !hiddenNow(account).isEmpty();
    }

    /** Hidden after one of the passcodes. The home screen is seen without any, so nothing of such a chat may be there. */
    public static synchronized boolean isHiddenByAny(int account, long dialogId) {
        return isHidden(account, dialogId) || list(account, "second").contains(dialogId);
    }

    /** What {@link #isHiddenByAny} hides. */
    static synchronized ArrayList<Long> allHidden(int account) {
        ArrayList<Long> ids = new ArrayList<>(list(account, "hidden"));
        ids.addAll(list(account, "second"));
        return ids;
    }

    // Lists of Telegram without the hidden chats. While nothing is hidden these are Telegram's own lists.

    public static ArrayList<TLRPC.Dialog> dialogs(int account) {
        ArrayList<TLRPC.Dialog> all = MessagesController.getInstance(account).getAllDialogs();
        if (!hidesAnything(account)) {
            return all;
        }
        ArrayList<TLRPC.Dialog> result = new ArrayList<>(all);
        result.removeIf(dialog -> dialog == null || isHidden(account, dialog.id));
        return result;
    }

    /** For showing and counting only: what is saved is the whole list, or a hidden chat would lose its exception. */
    public static ArrayList<org.telegram.messenger.CacheByChatsController.KeepMediaException> keepMedia(int account, ArrayList<org.telegram.messenger.CacheByChatsController.KeepMediaException> all) {
        if (all == null || !hidesAnything(account)) {
            return all;
        }
        ArrayList<org.telegram.messenger.CacheByChatsController.KeepMediaException> result = new ArrayList<>(all);
        result.removeIf(exception -> exception == null || isHidden(account, exception.dialogId));
        return result;
    }

    public static ArrayList<TLRPC.TL_contact> contacts(int account) {
        ArrayList<TLRPC.TL_contact> all = ContactsController.getInstance(account).contacts;
        if (all == null || !hidesAnything(account)) {
            return all;
        }
        ArrayList<TLRPC.TL_contact> result = new ArrayList<>(all);
        result.removeIf(contact -> contact == null || isHidden(account, contact.user_id));
        return result;
    }

    public static HashMap<String, ArrayList<Object>> phoneBook(int account, HashMap<String, ArrayList<Object>> all) {
        if (all == null || !hidesAnything(account)) {
            return all;
        }
        HashMap<String, ArrayList<Object>> result = new HashMap<>();
        for (java.util.Map.Entry<String, ArrayList<Object>> section : all.entrySet()) {
            ArrayList<Object> shown = new ArrayList<>(section.getValue());
            shown.removeIf(contact -> hides(account, contact));
            result.put(section.getKey(), shown);
        }
        return result;
    }

    public static ArrayList<TL_stories.PeerStories> stories(int account, ArrayList<TL_stories.PeerStories> all) {
        if (all == null || !hidesAnything(account)) {
            return all;
        }
        ArrayList<TL_stories.PeerStories> result = new ArrayList<>(all);
        result.removeIf(stories -> isHidden(account, DialogObject.getPeerDialogId(stories.peer)));
        return result;
    }

    // Lists that keep a concealed chat but must not name it.

    public static ArrayList<Long> withoutConcealed(int account, ArrayList<Long> ids) {
        if (!isSecondActive() || shownCount(account, ids) == ids.size()) {
            return ids;
        }
        ArrayList<Long> result = new ArrayList<>(ids);
        result.removeIf(id -> isConcealed(account, id));
        return result;
    }

    public static ArrayList<Long> concealedLast(int account, ArrayList<Long> ids) {
        ArrayList<Long> result = withoutConcealed(account, ids);
        if (result != ids) {
            for (Long id : ids) {
                if (isConcealed(account, id)) {
                    result.add(id);
                }
            }
        }
        return result;
    }

    public static int shownCount(int account, ArrayList<Long> ids) {
        if (!isSecondActive()) {
            return ids.size();
        }
        int count = 0;
        for (Long id : ids) {
            if (!isConcealed(account, id)) {
                count++;
            }
        }
        return count;
    }

    public static boolean hides(int account, Object peer) {
        if (peer instanceof ContactsController.Contact) {
            peer = ((ContactsController.Contact) peer).user; // somebody of the phone book who is in Telegram
        }
        if (peer instanceof org.telegram.tgnet.TLRPC.User) {
            return isHidden(account, ((org.telegram.tgnet.TLRPC.User) peer).id);
        }
        return peer instanceof org.telegram.tgnet.TLRPC.Chat && isHidden(account, -((org.telegram.tgnet.TLRPC.Chat) peer).id);
    }

    /** Hidden so that not even the owner's fingerprint opens it: the second passcode is in use. */
    public static synchronized boolean isConcealed(int account, long dialogId) {
        return isHidden(account, dialogId) && secondActive && !list(account, "added").contains(dialogId);
    }

    /** What the Hidden Chats screen names. */
    static synchronized ArrayList<Long> listed(int account) {
        return new ArrayList<>(list(account, secondActive ? "added" : "hidden"));
    }

    static void set(int account, ArrayList<Long> ids) {
        synchronized (AstraHiddenChats.class) {
            ArrayList<Long> unique = new ArrayList<>(new java.util.LinkedHashSet<>(withoutUpgraded(ids)));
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

    private static final java.util.Set<String> upgraded = java.util.Collections.synchronizedSet(new HashSet<>());

    /** A group the server now calls upgraded: once for each, as soon as it is known. */
    public static void upgraded(int account, TLRPC.Chat chat) {
        long to = chat.migrated_to == null ? 0 : chat.migrated_to.channel_id;
        if (to != 0 && upgraded.add(UserConfig.getInstance(account).getClientUserId() + "_" + chat.id)) {
            long from = chat.id;
            AndroidUtilities.runOnUIThread(() -> migrate(account, -from, -to));
        }
    }

    /** The user took a supergroup off a list: the group it was goes too, or it would bring the supergroup back. */
    static ArrayList<Long> withoutUpgraded(ArrayList<Long> ids) {
        ArrayList<Long> result = new ArrayList<>(ids);
        result.removeIf(id -> {
            for (int account = 0; id < 0 && account < UserConfig.MAX_ACCOUNT_COUNT; account++) {
                TLRPC.Chat chat = UserConfig.getInstance(account).isClientActivated() ? MessagesController.getInstance(account).getChat(-id) : null;
                if (chat != null && chat.migrated_to != null && chat.migrated_to.channel_id != 0 && !ids.contains(-chat.migrated_to.channel_id)) {
                    return true;
                }
            }
            return false;
        });
        return result;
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
            closedChanged();
        }
        if (AstraConfig.ghostExceptions.contains(from) && !AstraConfig.ghostExceptions.contains(to)) {
            ArrayList<Long> exceptions = new ArrayList<>(AstraConfig.ghostExceptions);
            exceptions.add(to);
            AstraConfig.set("ghostExceptions", exceptions);
        }
        AstraTranslate.migrate(from, to);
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
        store(account, "second", withoutUpgraded(ids));
        changed();
    }

    /** While the second passcode is not in use, a fingerprint would show its chats. Once it is, a fingerprint shows no more than it does. */
    public static boolean blocksFingerprint() {
        return hasSecondPasscode() && !isSecondActive();
    }

    /** After three wrong codes, as at the lock screen, which alone counts the time down otherwise. */
    static boolean mustWait() {
        long now = android.os.SystemClock.elapsedRealtime();
        if (now > SharedConfig.lastUptimeMillis) {
            SharedConfig.passcodeRetryInMs = Math.max(0, SharedConfig.passcodeRetryInMs - (now - SharedConfig.lastUptimeMillis));
        }
        SharedConfig.lastUptimeMillis = now;
        return SharedConfig.passcodeRetryInMs > 0;
    }

    /** The passcode settings opened with the second code change that one. Each try counts as one at the lock screen: a refusal gives the main code away. */
    public static boolean changeSecondPasscode(String code) {
        if (mustWait()) {
            return false;
        }
        SharedConfig.increaseBadPasscodeTries();
        return !SharedConfig.checkPasscode(code) && setSecondPasscode(code);
    }

    /** The lock screen got a code that is not the main one: is it the second? The answer takes a moment and comes on the main thread. */
    public static void checkSecond(String code, Utilities.Callback<Boolean> done) {
        Utilities.globalQueue.postRunnable(() -> {
            boolean accepted = isSecondPasscode(code);
            AndroidUtilities.runOnUIThread(() -> done.run(accepted));
        });
    }

    /** The lock screen got the second code: the app opens without its chats. */
    public static void openedWithSecond() {
        setSecondActive(true);
    }

    public static boolean isSecondPasscode(String code) {
        String hash = prefs().getString("secondHash", null);
        if (hash == null) {
            return false;
        }
        try {
            return hash.equals(derive(code, Utilities.hexToBytes(prefs().getString("secondSalt", ""))));
        } catch (Exception e) {
            FileLog.e(e);
            return false;
        }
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
