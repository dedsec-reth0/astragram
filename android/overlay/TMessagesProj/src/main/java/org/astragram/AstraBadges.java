package org.astragram;

import android.app.Activity;
import android.os.SystemClock;

import org.json.JSONArray;
import org.json.JSONObject;
import org.telegram.messenger.AndroidUtilities;
import org.telegram.messenger.ApplicationLoader;
import org.telegram.messenger.LocaleController;
import org.telegram.messenger.MessagesController;
import org.telegram.messenger.NotificationCenter;
import org.telegram.messenger.R;
import org.telegram.messenger.SharedConfig;
import org.telegram.messenger.UserConfig;
import org.telegram.tgnet.ConnectionsManager;
import org.telegram.tgnet.TLRPC;
import org.telegram.tgnet.tl.TL_account;

import org.telegram.ui.ActionBar.AlertDialog;
import org.telegram.ui.ActionBar.BaseFragment;
import org.telegram.ui.LaunchActivity;

import java.util.ArrayList;
import java.util.HashSet;
import java.util.Iterator;
import java.util.LinkedHashSet;
import java.util.concurrent.ConcurrentHashMap;

/** The people who show the AstraGram badge: seen only by those who show it too, as the server is told. */
public class AstraBadges {
    private static final String MARK = "\u2063\u2064";
    private static volatile HashSet<Long> users;

    private static HashSet<Long> load() {
        HashSet<Long> result = users;
        if (result == null) {
            result = new HashSet<>();
            for (String id : AstraBot.prefs().getStringSet("badges", new HashSet<>())) {
                result.add(Long.parseLong(id));
            }
            users = result;
        }
        return result;
    }

    static boolean has(int account, long user) {
        if (!AstraConfig.astraBadge) {
            return false;
        }
        noteSeen(account, user);
        for (int i = 0; i < UserConfig.MAX_ACCOUNT_COUNT; i++) {
            if (user == UserConfig.getInstance(i).getClientUserId()) {
                return true;
            }
        }
        return load().contains(user);
    }

    /** Someone known to use AstraGram, whether or not badges are shown here. */
    static boolean uses(long user) {
        return load().contains(user);
    }

    static void store(int account, JSONArray shown, long[] asked) {
        if (shown == null) {
            return;
        }
        HashSet<Long> result = new HashSet<>(load());
        for (long id : asked) {
            result.remove(id);
        }
        for (int i = 0; i < shown.length(); i++) {
            result.add(shown.optLong(i));
        }
        if (!result.equals(load())) {
            users = result;
            HashSet<String> strings = new HashSet<>();
            for (long id : result) {
                strings.add("" + id);
            }
            AstraBot.prefs().edit().putStringSet("badges", strings).apply();
            AstraGifts.changed();
        }
    }

    /** Takes the mark, which older versions put into the name for others to see the badge by, out of it and switches the badge off. */
    static void clearName(org.telegram.ui.ActionBar.BaseFragment from) {
        AstraConfig.set("astraBadge", false);
        AstraConfig.set("astraBadgeAsked", true);
        sync();
        AstraScreens.redrawChats();
        int account = from.getCurrentAccount();
        TLRPC.User user = UserConfig.getInstance(account).getCurrentUser();
        String first = user == null || user.first_name == null ? "" : user.first_name;
        String last = user == null || user.last_name == null ? "" : user.last_name;
        String cleanFirst = first.replace(MARK, ""), cleanLast = last.replace(MARK, "");
        if (cleanFirst.isEmpty() || cleanFirst.equals(first) && cleanLast.equals(last)) {
            AstraUI.done(from, AstraStrings.astraBadgeNothing());
            return;
        }
        TL_account.updateProfile request = new TL_account.updateProfile();
        request.flags = 3;
        request.first_name = cleanFirst;
        request.last_name = cleanLast;
        ConnectionsManager.getInstance(account).sendRequest(request, (response, error) -> AndroidUtilities.runOnUIThread(() -> {
            if (error != null) {
                AstraUI.toast(from, error.text);
                return;
            }
            UserConfig config = UserConfig.getInstance(account);
            TLRPC.User self = config.getCurrentUser();
            if (self != null) {
                self.first_name = cleanFirst;
                self.last_name = cleanLast;
                config.saveConfig(true);
                TLRPC.User known = MessagesController.getInstance(account).getUser(self.id);
                if (known != null) {
                    known.first_name = cleanFirst;
                    known.last_name = cleanLast;
                }
                NotificationCenter.getInstance(account).postNotificationName(NotificationCenter.mainUserInfoChanged);
                NotificationCenter.getInstance(account).postNotificationName(NotificationCenter.updateInterfaces, MessagesController.UPDATE_MASK_NAME);
            }
            AstraUI.done(from, AstraStrings.astraBadgeCleared());
        }));
    }

    // The people whose names are drawn in groups and searches: asked about a second later, together.

    private static final long HALF_HOUR = 30 * 60000L, HOUR = 60 * 60000L;
    private static final int BATCH = 300, PER_HOUR = 1000;

    private static class Seen {
        /** When each one was asked about last. */
        final ConcurrentHashMap<Long, Long> asked = new ConcurrentHashMap<>();
        final LinkedHashSet<Long> waiting = new LinkedHashSet<>();
        boolean isScheduled;
        long hour = -HOUR;
        int count;
    }

    private static final Seen[] seen = new Seen[UserConfig.MAX_ACCOUNT_COUNT];

    static {
        for (int i = 0; i < seen.length; i++) {
            seen[i] = new Seen();
        }
    }

    private static void noteSeen(int account, long user) {
        if (account < 0 || account >= seen.length || user <= 0) {
            return;
        }
        Seen all = seen[account];
        Long last = all.asked.get(user);
        long now = SystemClock.elapsedRealtime();
        if (last != null && now - last < HALF_HOUR) {
            return;
        }
        all.asked.put(user, now);
        synchronized (all) {
            all.waiting.add(user);
        }
        schedule(account, 1000);
    }

    private static void schedule(int account, long delay) {
        Seen all = seen[account];
        synchronized (all) {
            if (all.isScheduled) {
                return;
            }
            all.isScheduled = true;
        }
        AndroidUtilities.runOnUIThread(() -> {
            synchronized (all) {
                all.isScheduled = false;
            }
            askSeen(account);
        }, delay);
    }

    private static void askSeen(int account) {
        Seen all = seen[account];
        if (!AstraConfig.astraBadge || !AstraBot.isLinked(account) || AstraBot.isTest(account)) {
            synchronized (all) {
                all.waiting.clear();
            }
            return;
        }
        long now = SystemClock.elapsedRealtime();
        if (now - all.hour >= HOUR) {
            all.hour = now;
            all.count = 0;
        }
        if (all.count >= PER_HOUR) {
            schedule(account, all.hour + HOUR - now + 1000);
            return;
        }
        ArrayList<Long> people = new ArrayList<>();
        boolean isMore;
        synchronized (all) {
            for (Iterator<Long> i = all.waiting.iterator(); i.hasNext() && people.size() < Math.min(BATCH, PER_HOUR - all.count); ) {
                long id = i.next();
                i.remove();
                TLRPC.User user = MessagesController.getInstance(account).getUser(id);
                if (user == null || !user.bot && !user.self) {
                    people.add(id);
                }
            }
            isMore = !all.waiting.isEmpty();
        }
        if (!people.isEmpty()) {
            all.count += people.size();
            long[] ids = new long[people.size()];
            for (int i = 0; i < ids.length; i++) {
                ids[i] = people.get(i);
            }
            AstraBot.request(account, "/api/badge", AstraBot.json("show", true, "check", new JSONArray(people)), (object, status) -> {
                if (object != null) {
                    store(account, object.optJSONArray("users"), ids);
                } else {
                    // Again in five minutes, when they are drawn.
                    for (long id : ids) {
                        all.asked.put(id, SystemClock.elapsedRealtime() - HALF_HOUR + 5 * 60000);
                    }
                }
            });
        }
        if (isMore) {
            schedule(account, 1000);
        }
    }

    // The list of the chats and contacts.

    private static long synced = -HOUR;
    private static int syncedCount;

    /** At launch, every half hour and on a return to the app after five minutes; with many people the hourly allowance is for more than this. */
    static void syncIfOld(boolean isReturn) {
        if (AstraConfig.astraBadge && SystemClock.elapsedRealtime() - synced > (isReturn && syncedCount <= BATCH ? 5 * 60000 : HALF_HOUR)) {
            sync();
        }
    }

    static void onLinked(int account) {
        seen[account].asked.clear();
        if (AstraConfig.astraBadge) {
            sync();
        }
    }

    private static boolean asked;

    /** Whether to show the badge is asked once, not together with the question about the bot. True: it is on the screen now. */
    static boolean askIfNeeded(int account) {
        Activity activity = LaunchActivity.instance;
        if (asked || AstraConfig.astraBadgeAsked || AstraConfig.astraBadge || !AstraBot.isLinked(account) || AstraBot.isTest(account) || AstraBotGate.wasShown
            || activity == null || activity.isFinishing() || UserConfig.selectedAccount != account || ApplicationLoader.mainInterfacePaused
            || AstraHiddenChats.isSecondActive() || SharedConfig.appLocked || AndroidUtilities.needShowPasscode(false)) {
            return false;
        }
        asked = true;
        new AlertDialog.Builder(activity).setTitle(AstraStrings.t("Значок AstraGram", "AstraGram Badge"))
            .setMessage(AstraStrings.t(
                "Другие пользователи AstraGram увидят рядом с вашим именем значок AstraGram, а вы — у них.\n\nДля этого AstraGram сообщит серверу бота @" + AstraBot.username() + ", что у вашего Telegram ID есть значок. Сервер отдаёт список ID со значком только приложениям AstraGram, у которых значок тоже включён. Ваше имя не меняется.\n\nЗначок ничего не подтверждает: не доверяйте человеку только из-за него.\n\nИзменить можно в настройках AstraGram.",
                "Other AstraGram users will see an AstraGram badge beside your name, and you beside theirs.\n\nFor this AstraGram tells the server of the bot @" + AstraBot.username() + " that your Telegram ID has the badge. The server gives the list of IDs with the badge only to AstraGram apps that show the badge too. Your name is not changed.\n\nThe badge proves nothing: do not trust someone because of it alone.\n\nYou can change this in AstraGram settings."))
            .setPositiveButton(AstraStrings.t("Показывать", "Show"), (dialog, which) -> {
                AstraConfig.set("astraBadgeAsked", true);
                AstraConfig.set("astraBadge", true);
                sync();
            })
            .setNegativeButton(AstraStrings.t("Не показывать", "Don't Show"), (dialog, which) -> AstraConfig.set("astraBadgeAsked", true))
            .show();
        return true;
    }

    /** The switch was turned: the badge goes through the server, so an account that is not connected is asked first. */
    static void onSwitch(BaseFragment from, Runnable changed) {
        AstraConfig.set("astraBadgeAsked", true);
        int account = from.getCurrentAccount();
        if (!AstraConfig.astraBadge || AstraBot.isLinked(account) || !AstraBot.isAvailable() || AstraBot.isTest(account) || from.getParentActivity() == null) {
            sync();
            return;
        }
        boolean[] agreed = new boolean[1];
        Runnable off = () -> {
            AstraConfig.set("astraBadge", false);
            sync();
            changed.run();
        };
        AlertDialog dialog = new AlertDialog.Builder(from.getParentActivity()).setTitle(AstraStrings.moneyConnectTitle()).setMessage(AstraStrings.t(
            "Значок работает через сервер AstraGram, бота @" + AstraBot.username() + " (без сообщений в его чат). Сервер получит ваш Telegram ID, имя и username.",
            "The badge runs on the AstraGram server, the bot @" + AstraBot.username() + " (with no message in its chat). The server gets your Telegram ID, name and username."))
            .setPositiveButton(AstraStrings.moneyConnect(), (d, which) -> {
                agreed[0] = true;
                AstraBot.link(account, ok -> {
                    if (!ok) {
                        off.run();
                        AstraBot.tellNotLinked(from, AstraStrings.plusFailed());
                    }
                });
            })
            .setNegativeButton(LocaleController.getString(R.string.Cancel), null).create();
        dialog.setOnDismissListener(d -> {
            if (!agreed[0]) {
                off.run();
            }
        });
        dialog.show();
    }

    /** Tells the server whether the badge is shown, and gets who shows theirs. */
    static void sync() {
        synced = SystemClock.elapsedRealtime();
        syncedCount = 0;
        for (int account = 0; account < UserConfig.MAX_ACCOUNT_COUNT; account++) {
            if (!AstraBot.isLinked(account)) {
                continue;
            }
            boolean show = AstraConfig.astraBadge;
            String key = "badgeShown" + AstraBot.userId(account);
            if (!show && !AstraBot.prefs().getBoolean(key, false)) {
                continue;
            }
            int current = account;
            long[] people = AstraGifts.people(account, 500);
            syncedCount = Math.max(syncedCount, people.length);
            JSONArray check = new JSONArray();
            for (long id : people) {
                check.put(id);
            }
            JSONObject body = show ? AstraBot.json("show", true, "check", check) : AstraBot.json("show", false);
            AstraBot.request(account, "/api/badge", body, (object, status) -> {
                if (object != null) {
                    AstraBot.prefs().edit().putBoolean(key, show).apply();
                    store(current, object.optJSONArray("users"), people);
                }
            });
        }
        AstraGifts.changed();
    }
}
