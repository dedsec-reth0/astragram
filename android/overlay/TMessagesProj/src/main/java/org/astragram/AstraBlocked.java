package org.astragram;

import android.content.Context;
import android.content.SharedPreferences;
import android.text.TextUtils;

import org.telegram.messenger.AndroidUtilities;
import org.telegram.messenger.ApplicationLoader;
import org.telegram.messenger.MessageObject;
import org.telegram.messenger.UserConfig;
import org.telegram.messenger.Utilities;
import org.telegram.tgnet.ConnectionsManager;
import org.telegram.tgnet.TLRPC;

import java.util.HashSet;
import java.util.concurrent.ConcurrentHashMap;

/** Everybody the accounts have blocked. Telegram loads only the first of them, and only when its own list is opened. */
public class AstraBlocked {
    private static final int PAGE = 100, MOST = 10000;
    private static final long INTERVAL = 10 * 60 * 1000L;

    /** User -> the people that user blocked. A list is never changed, only replaced. */
    private static final ConcurrentHashMap<Long, HashSet<Long>> lists = new ConcurrentHashMap<>();
    private static final HashSet<Long> loading = new HashSet<>();
    /** User -> who was blocked or unblocked while that user's list was loading: its pages may not know. */
    private static final ConcurrentHashMap<Long, ConcurrentHashMap<Long, Boolean>> meanwhile = new ConcurrentHashMap<>();
    private static final Runnable tick = AstraBlocked::refresh;

    static void start() {
        refresh();
    }

    private static SharedPreferences prefs() {
        return ApplicationLoader.applicationContext.getSharedPreferences("astra_blocked", Context.MODE_PRIVATE);
    }

    private static HashSet<Long> list(long user) {
        HashSet<Long> list = lists.get(user);
        if (list == null) {
            list = new HashSet<>();
            for (String id : prefs().getString("" + user, "").split(",")) {
                if (!id.isEmpty()) {
                    list.add(Utilities.parseLong(id));
                }
            }
            lists.put(user, list);
        }
        return list;
    }

    static boolean has(int account, long id) {
        return list(UserConfig.getInstance(account).getClientUserId()).contains(id);
    }

    private static boolean store(long user, HashSet<Long> list) {
        if (list.equals(list(user))) {
            return false;
        }
        lists.put(user, list);
        prefs().edit().putString("" + user, TextUtils.join(",", list)).apply();
        return true;
    }

    /** Somebody was blocked or unblocked, here or on another device. */
    public static void changed(int account, long id, boolean blocked) {
        if (!AstraConfig.hideBlockedUsersMessages) {
            return;
        }
        long user = UserConfig.getInstance(account).getClientUserId();
        ConcurrentHashMap<Long, Boolean> changes = meanwhile.get(user);
        if (changes != null) {
            changes.put(id, blocked);
        }
        if (has(account, id) == blocked) {
            return;
        }
        HashSet<Long> list = new HashSet<>(list(user));
        if (blocked) {
            list.add(id);
        } else {
            list.remove(id);
        }
        store(user, list);
        AstraMessageFilter.changed();
    }

    static void onLogout(int account) {
        long user = UserConfig.getInstance(account).getClientUserId();
        lists.remove(user);
        prefs().edit().remove("" + user).apply();
    }

    /** Loads the lists anew, and again every ten minutes while the setting is on. */
    static void refresh() {
        AndroidUtilities.cancelRunOnUIThread(tick);
        if (!AstraConfig.hideBlockedUsersMessages) {
            return;
        }
        for (int account = 0; account < UserConfig.MAX_ACCOUNT_COUNT; account++) {
            if (UserConfig.getInstance(account).isClientActivated()) {
                long user = UserConfig.getInstance(account).getClientUserId();
                if (loading.add(user)) {
                    meanwhile.put(user, new ConcurrentHashMap<>());
                    load(account, user, 0, new HashSet<>());
                }
            }
        }
        AndroidUtilities.runOnUIThread(tick, INTERVAL);
    }

    private static void load(int account, long user, int offset, HashSet<Long> found) {
        TLRPC.TL_contacts_getBlocked request = new TLRPC.TL_contacts_getBlocked();
        request.offset = offset;
        request.limit = PAGE;
        ConnectionsManager.getInstance(account).sendRequest(request, (response, error) -> AndroidUtilities.runOnUIThread(() -> {
            if (UserConfig.getInstance(account).getClientUserId() != user) {
                loading.remove(user);
                return;
            }
            if (!(response instanceof TLRPC.contacts_Blocked)) {
                loading.remove(user);
                // Without its end the list is better than none, but worse than the one there is.
                if (!found.isEmpty() && list(user).isEmpty() && store(user, found)) {
                    AstraMessageFilter.changed();
                }
                return;
            }
            TLRPC.contacts_Blocked page = (TLRPC.contacts_Blocked) response;
            for (TLRPC.TL_peerBlocked blocked : page.blocked) {
                found.add(MessageObject.getPeerId(blocked.peer_id));
            }
            int next = offset + page.blocked.size();
            if (page instanceof TLRPC.TL_contacts_blockedSlice && !page.blocked.isEmpty() && next < page.count && next < MOST) {
                load(account, user, next, found);
                return;
            }
            loading.remove(user);
            ConcurrentHashMap<Long, Boolean> changes = meanwhile.remove(user);
            if (changes != null) {
                for (java.util.Map.Entry<Long, Boolean> change : changes.entrySet()) {
                    if (change.getValue()) {
                        found.add(change.getKey());
                    } else {
                        found.remove(change.getKey());
                    }
                }
            }
            if (store(user, found)) {
                AstraMessageFilter.changed();
            }
        }));
    }
}
