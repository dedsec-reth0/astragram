package org.astragram;

import android.content.Context;
import android.content.SharedPreferences;
import android.os.SystemClock;
import android.util.SparseArray;

import org.json.JSONArray;
import org.json.JSONObject;
import org.telegram.SQLite.SQLiteCursor;
import org.telegram.messenger.AndroidUtilities;
import org.telegram.messenger.ApplicationLoader;
import org.telegram.messenger.FileLog;
import org.telegram.messenger.MessageObject;
import org.telegram.messenger.MessagesController;
import org.telegram.messenger.MessagesStorage;
import org.telegram.messenger.NotificationCenter;
import org.telegram.messenger.SendMessagesHelper;
import org.telegram.messenger.UserConfig;
import org.telegram.tgnet.ConnectionsManager;
import org.telegram.tgnet.NativeByteBuffer;
import org.telegram.tgnet.TLRPC;

import java.text.SimpleDateFormat;
import java.util.ArrayList;
import java.util.Date;
import java.util.HashMap;
import java.util.HashSet;
import java.util.Iterator;
import java.util.Locale;
import java.util.Map;
import java.util.TimeZone;
import java.util.TreeSet;
import java.util.concurrent.CopyOnWriteArrayList;

/**
 * Streaks ("огоньки"): the days in a row on which both people of a private chat wrote at least {@link #PER_DAY} messages.
 * The rules, the marks and the sync are the ones of the iPhone app, so both count the same. A missed day can be
 * restored the day after it, at most {@link #RESTORES} times a calendar week, and the one missed day that ended a streak
 * within {@link #LATE_DAYS}. State is changed on the main thread only.
 */
public class AstraStreaks {
    public static final int PER_DAY = 3;
    public static final int RESTORES = 5;
    static final int LATE_DAYS = 7;
    /** 16 November 2026, when streaks appeared. */
    static final int FIRST_DAY = 20773;
    private static final int RECENT_DAYS = 9;
    private static final int STOPPED = -1;

    /** A missed day that ended the last run of days. */
    static class Break {
        int day;
        int mine;
        int theirs;
        int before;
        boolean canRestore;
    }

    public static class State {
        public int count;
        public int mine;
        public int theirs;
        public boolean todayDone;
        public int restoresLeft;
        /** Yesterday, when it was missed and can be restored; 0 when not. */
        public int restorableDay;
        public int lostCount;
        public int today;
        public int startDay;
        public boolean loading;
        public boolean outOfRestores;
        public Break lastBreak;

        public int shown() {
            return restorableDay != 0 ? Math.max(count, lostCount) : count;
        }

        /** What the server is told: with the same key nothing is sent again. */
        String key() {
            return count + "," + mine + "," + theirs + "," + todayDone + "," + restoresLeft + "," + restorableDay + "," + lostCount + "," + today + "," + startDay;
        }
    }

    static class Streak {
        final long friend;
        int startDay;
        final TreeSet<Integer> restores = new TreeSet<>();
        /** Finished days that counted, and whether by a restore. They stay counted whatever happens to the messages. */
        final HashMap<Integer, Boolean> days = new HashMap<>();
        State state;
        int knownBreak;
        long loadedAt;
        /** What the server had where this device's history has holes. */
        final SparseArray<int[]> fetched = new SparseArray<>();

        Streak(long friend, int startDay) {
            this.friend = friend;
            this.startDay = startDay;
        }
    }

    private static class Account {
        final int account;
        final long user;
        final HashMap<Long, Streak> streaks = new HashMap<>();
        /** What was done here since the server last took it: friend to start day, or {@link #STOPPED}. */
        final HashMap<Long, Integer> events = new HashMap<>();
        /** Starts made before this device heard whether the account already has a streak with them. */
        final HashSet<Long> unconfirmed = new HashSet<>();
        boolean counting;
        boolean again;
        boolean syncing;
        boolean force;
        long lastSync;
        String lastSynced;
        int refusals;
        final ArrayList<AstraBot.Done> waiting = new ArrayList<>();

        Account(int account, long user) {
            this.account = account;
            this.user = user;
        }
    }

    public static final CopyOnWriteArrayList<Runnable> listeners = new CopyOnWriteArrayList<>();
    private static final HashMap<Integer, Account> accounts = new HashMap<>();
    /** user_friend to what is shown beside the name; read while drawing. */
    private static volatile HashMap<String, Integer> shown = new HashMap<>();
    private static boolean started;

    private static SharedPreferences prefs() {
        return ApplicationLoader.applicationContext.getSharedPreferences("astragram_streaks", Context.MODE_PRIVATE);
    }

    private static Account of(int account) {
        long user = UserConfig.getInstance(account).getClientUserId();
        Account current = accounts.get(account);
        if (current == null || current.user != user) {
            current = new Account(account, user);
            load(current);
            accounts.put(account, current);
        }
        return current;
    }

    private static void load(Account a) {
        try {
            JSONObject json = new JSONObject(prefs().getString("" + a.user, "{}"));
            JSONObject streaks = json.optJSONObject("streaks");
            if (streaks != null) {
                for (Iterator<String> it = streaks.keys(); it.hasNext(); ) {
                    String key = it.next();
                    JSONObject item = streaks.getJSONObject(key);
                    Streak streak = new Streak(Long.parseLong(key), item.getInt("start"));
                    JSONArray restores = item.optJSONArray("restores");
                    for (int i = 0; restores != null && i < restores.length(); i++) {
                        streak.restores.add(restores.getInt(i));
                    }
                    JSONObject days = item.optJSONObject("days");
                    if (days != null) {
                        for (Iterator<String> d = days.keys(); d.hasNext(); ) {
                            String day = d.next();
                            streak.days.put(Integer.parseInt(day), days.getInt(day) != 0);
                        }
                    }
                    a.streaks.put(streak.friend, streak);
                }
            }
            JSONObject events = json.optJSONObject("events");
            if (events != null) {
                for (Iterator<String> it = events.keys(); it.hasNext(); ) {
                    String key = it.next();
                    a.events.put(Long.parseLong(key), events.getInt(key));
                }
            }
            JSONArray unconfirmed = json.optJSONArray("unconfirmed");
            for (int i = 0; unconfirmed != null && i < unconfirmed.length(); i++) {
                a.unconfirmed.add(unconfirmed.getLong(i));
            }
        } catch (Exception e) {
            FileLog.e(e);
        }
    }

    private static void save(Account a) {
        try {
            JSONObject streaks = new JSONObject();
            for (Streak streak : a.streaks.values()) {
                JSONObject days = new JSONObject();
                for (Map.Entry<Integer, Boolean> day : streak.days.entrySet()) {
                    days.put("" + day.getKey(), day.getValue() ? 1 : 0);
                }
                streaks.put("" + streak.friend, new JSONObject().put("start", streak.startDay).put("restores", new JSONArray(streak.restores)).put("days", days));
            }
            JSONObject events = new JSONObject();
            for (Map.Entry<Long, Integer> event : a.events.entrySet()) {
                events.put("" + event.getKey(), event.getValue());
            }
            prefs().edit().putString("" + a.user, new JSONObject().put("streaks", streaks).put("events", events).put("unconfirmed", new JSONArray(a.unconfirmed)).toString()).apply();
        } catch (Exception e) {
            FileLog.e(e);
        }
    }

    // Days.

    static int day(int timestamp) {
        return (int) Math.floorDiv(timestamp + TimeZone.getDefault().getOffset(timestamp * 1000L) / 1000L, 86400L);
    }

    static int today() {
        return day((int) (System.currentTimeMillis() / 1000));
    }

    /** The calendar week, Monday to Sunday; day 0 is a Thursday. */
    static int week(int day) {
        return Math.floorDiv(day + 3, 7);
    }

    static String dayText(int day) {
        SimpleDateFormat format = new SimpleDateFormat(AstraStrings.ru() ? "d MMMM" : "MMMM d", AstraStrings.ru() ? new Locale("ru") : Locale.US);
        format.setTimeZone(TimeZone.getTimeZone("UTC"));
        return format.format(new Date(day * 86400000L + 43200000L));
    }

    static String daysText(int count) {
        return count + AstraUI.plural(count, " день", " дня", " дней", " day", " days");
    }

    // The restore message: its day is written between two marks with characters nobody sees.

    private static final String MARK = "\u2062\u2063\u2064";
    private static final String DIGITS = "\u200B\u200C\u2060\u2061";

    static String restoreText(int day) {
        StringBuilder digits = new StringBuilder();
        int value = day;
        do {
            digits.insert(0, DIGITS.charAt(value % 4));
            value /= 4;
        } while (value > 0);
        return AstraStrings.t("🔥 Восстанавливаю наш огонёк за ", "🔥 Restoring our streak for ") + dayText(day) + MARK + digits + MARK;
    }

    /** The day a message restores, or 0. */
    static int restoredDay(String text) {
        int from = text == null ? -1 : text.indexOf(MARK);
        while (from >= 0) {
            int position = from + MARK.length();
            long value = 0;
            int count = 0;
            while (position < text.length() && DIGITS.indexOf(text.charAt(position)) >= 0 && count <= 16) {
                value = value * 4 + DIGITS.indexOf(text.charAt(position));
                count++;
                position++;
            }
            if (count > 0 && count <= 16 && text.startsWith(MARK, position)) {
                return (int) Math.min(value, Integer.MAX_VALUE);
            }
            from = text.indexOf(MARK, from + 1);
        }
        return 0;
    }

    // The rules.

    static State state(int today, int start, SparseArray<int[]> counts, HashSet<Integer> restored, HashSet<Integer> finished) {
        class Rules {
            boolean written(int day) {
                int[] c = counts.get(day);
                return finished.contains(day) || c != null && c[0] >= PER_DAY && c[1] >= PER_DAY;
            }

            boolean done(int day) {
                return day >= start && (written(day) || restored.contains(day));
            }

            int chain(int day) {
                int count = 0;
                while (done(day - count)) {
                    count++;
                }
                return count;
            }

            int used(int week) {
                int count = 0;
                for (int day : restored) {
                    count += day >= start && week(day) == week && !written(day) ? 1 : 0;
                }
                return count;
            }
        }
        Rules rules = new Rules();
        State state = new State();
        int[] now = counts.get(today);
        state.today = today;
        state.startDay = start;
        state.mine = now == null ? 0 : now[0];
        state.theirs = now == null ? 0 : now[1];
        state.todayDone = rules.done(today);
        state.count = rules.chain(state.todayDone ? today : today - 1);
        state.restoresLeft = Math.max(0, RESTORES - rules.used(week(today - 1)));
        int yesterday = today - 1;
        if (!rules.done(yesterday) && yesterday > start) {
            int before = rules.chain(yesterday - 1);
            if (before > 0 && state.restoresLeft > 0) {
                state.restorableDay = yesterday;
                state.lostCount = before + (state.todayDone ? 1 : 0);
            } else if (before > 0) {
                state.outOfRestores = true;
            }
        }
        int missed = (state.todayDone ? today : yesterday) - state.count;
        if (missed < yesterday && missed >= today - LATE_DAYS && missed > start) {
            Break last = new Break();
            int[] c = counts.get(missed);
            last.day = missed;
            last.mine = c == null ? 0 : c[0];
            last.theirs = c == null ? 0 : c[1];
            last.before = rules.chain(missed - 1);
            last.canRestore = last.before > 0 && rules.used(week(missed)) < RESTORES;
            state.lastBreak = last;
        }
        return state;
    }

    // Counting.

    private static class Result {
        State state;
        final HashMap<Integer, Boolean> newDays = new HashMap<>();
        int knownBreak;
        boolean hole;
        int from;
    }

    /** date, 0 mine / 1 theirs, the day it restores. */
    private static int[] entry(TLRPC.Message message) {
        if (message instanceof TLRPC.TL_messageService || message instanceof TLRPC.TL_messageEmpty || message.action != null && !(message.action instanceof TLRPC.TL_messageActionEmpty)) {
            return null;
        }
        return new int[]{message.date, MessageObject.isOut(message) ? 0 : 1, restoredDay(message.message)};
    }

    /** On the storage's own thread. The copies are the streak's data as it was on the main thread. */
    private static Result count(int account, long friend, int start, HashSet<Integer> restores, HashMap<Integer, Boolean> days, int knownBreak, SparseArray<int[]> fetched) throws Exception {
        Result result = new Result();
        int today = today();
        boolean settled = knownBreak >= today - RECENT_DAYS;
        if (!settled) {
            int day = today - RECENT_DAYS - 1;
            while (day >= start && days.containsKey(day)) {
                day--;
            }
            settled = day < start || day == knownBreak;
        }
        int from = settled ? Math.max(start, today - RECENT_DAYS) : start;
        result.from = from;
        int fromTime = (from - 2) * 86400;
        SparseArray<int[]> messages = new SparseArray<>();
        for (int i = 0; i < fetched.size(); i++) {
            messages.put(fetched.keyAt(i), fetched.valueAt(i));
        }
        MessagesStorage storage = MessagesStorage.getInstance(account);
        SQLiteCursor cursor = storage.getDatabase().queryFinalized("SELECT mid, data, out FROM messages_v2 WHERE uid = " + friend + " AND mid > 0 AND send_state = 0 AND date >= " + fromTime);
        long self = UserConfig.getInstance(account).getClientUserId();
        while (cursor.next()) {
            NativeByteBuffer data = cursor.byteBufferValue(1);
            if (data == null) {
                continue;
            }
            TLRPC.Message message = TLRPC.Message.TLdeserialize(data, data.readInt32(false), false);
            if (message != null) {
                message.readAttachPath(data, self);
            }
            data.reuse();
            int mid = cursor.intValue(0);
            if (message == null) {
                continue;
            }
            int[] entry = AstraDeleted.deletedAt(account, friend, mid) != 0 ? null : entry(message);
            if (entry == null) {
                messages.remove(mid);
            } else {
                messages.put(mid, entry);
            }
        }
        cursor.dispose();
        int floor = 1;
        cursor = storage.getDatabase().queryFinalized("SELECT max(mid) FROM messages_v2 WHERE uid = " + friend + " AND mid > 0 AND date < " + fromTime);
        if (cursor.next()) {
            floor = Math.max(1, cursor.intValue(0));
        }
        cursor.dispose();
        cursor = storage.getDatabase().queryFinalized("SELECT count(*) FROM messages_holes WHERE uid = " + friend + " AND end > " + floor);
        result.hole = cursor.next() && cursor.intValue(0) > 0;
        cursor.dispose();

        SparseArray<int[]> counts = new SparseArray<>();
        HashSet<Integer> restored = new HashSet<>();
        HashSet<Integer> finished = new HashSet<>();
        for (int day : restores) {
            if (day >= start) {
                restored.add(day);
            }
        }
        for (Map.Entry<Integer, Boolean> day : days.entrySet()) {
            if (day.getKey() >= start) {
                (day.getValue() ? restored : finished).add(day.getKey());
            }
        }
        TreeSet<Integer> asked = new TreeSet<>();
        for (int i = 0; i < messages.size(); i++) {
            int[] entry = messages.valueAt(i);
            int day = day(entry[0]);
            if (entry[2] != 0) {
                if (entry[2] >= day - LATE_DAYS - 1 && entry[2] <= day - 1 && entry[2] >= start) {
                    asked.add(entry[2]);
                }
            } else if (day >= from) {
                int[] c = counts.get(day);
                if (c == null) {
                    counts.put(day, c = new int[2]);
                }
                c[entry[1]]++;
            }
        }
        HashMap<Integer, Integer> perWeek = new HashMap<>();
        for (int day : restored) {
            Integer used = perWeek.get(week(day));
            perWeek.put(week(day), used == null ? 1 : used + 1);
        }
        for (int day : asked) {
            Integer used = perWeek.get(week(day));
            if (!restored.contains(day) && (used == null || used < RESTORES)) {
                perWeek.put(week(day), used == null ? 1 : used + 1);
                restored.add(day);
                if (day < today && !days.containsKey(day) && !result.hole) {
                    result.newDays.put(day, true);
                }
            }
        }
        for (int i = 0; i < counts.size(); i++) {
            int day = counts.keyAt(i);
            int[] c = counts.valueAt(i);
            if (day >= start && day < today && c[0] >= PER_DAY && c[1] >= PER_DAY && !days.containsKey(day)) {
                result.newDays.put(day, false);
            }
        }
        result.state = state(today, start, counts, restored, finished);
        if (!result.hole) {
            int day = today - RECENT_DAYS;
            while (day >= start) {
                int[] c = counts.get(day);
                if (!restored.contains(day) && !finished.contains(day) && !(c != null && c[0] >= PER_DAY && c[1] >= PER_DAY)) {
                    result.knownBreak = day;
                    break;
                }
                day--;
            }
        }
        return result;
    }

    private static void recount(Account a) {
        if (a.counting) {
            a.again = true;
            return;
        }
        a.counting = true;
        a.again = false;
        next(a, new ArrayList<>(a.streaks.keySet()));
    }

    private static void next(Account a, ArrayList<Long> left) {
        if (accounts.get(a.account) != a) {
            return;
        }
        if (left.isEmpty()) {
            a.counting = false;
            changed(a);
            sync(a);
            if (a.again) {
                recount(a);
            }
            return;
        }
        Streak streak = a.streaks.get(left.remove(left.size() - 1));
        if (streak == null) {
            next(a, left);
            return;
        }
        HashSet<Integer> restores = new HashSet<>(streak.restores);
        HashMap<Integer, Boolean> days = new HashMap<>(streak.days);
        SparseArray<int[]> fetched = streak.fetched.clone();
        int start = streak.startDay;
        int knownBreak = streak.knownBreak;
        MessagesStorage.getInstance(a.account).getStorageQueue().postRunnable(() -> {
            Result result = null;
            try {
                result = count(a.account, streak.friend, start, restores, days, knownBreak, fetched);
            } catch (Throwable e) {
                FileLog.e(e);
            }
            final Result counted = result;
            AndroidUtilities.runOnUIThread(() -> {
                if (counted == null || a.streaks.get(streak.friend) != streak || streak.startDay != start) {
                    next(a, left);
                    return;
                }
                boolean due = streak.loadedAt == 0 || SystemClock.elapsedRealtime() - streak.loadedAt > 5 * 60000;
                if (counted.hole && due) {
                    counted.state.loading = true;
                    streak.state = counted.state;
                    fetch(a, streak, (counted.from - 2) * 86400, 0, 0, () -> {
                        streak.loadedAt = SystemClock.elapsedRealtime();
                        left.add(streak.friend);
                        next(a, left);
                    });
                    return;
                }
                streak.state = counted.state;
                streak.knownBreak = counted.knownBreak;
                if (!counted.newDays.isEmpty()) {
                    streak.days.putAll(counted.newDays);
                    save(a);
                }
                next(a, left);
            });
        });
    }

    /** The history this device does not have, newest first, back to {@code fromTime}. */
    private static void fetch(Account a, Streak streak, int fromTime, int offset, int page, Runnable done) {
        TLRPC.TL_messages_getHistory req = new TLRPC.TL_messages_getHistory();
        req.peer = MessagesController.getInstance(a.account).getInputPeer(streak.friend);
        req.limit = 100;
        req.offset_id = offset;
        ConnectionsManager.getInstance(a.account).sendRequest(req, (response, error) -> AndroidUtilities.runOnUIThread(() -> {
            if (!(response instanceof TLRPC.messages_Messages)) {
                done.run();
                return;
            }
            int last = 0;
            boolean reached = false;
            for (TLRPC.Message message : ((TLRPC.messages_Messages) response).messages) {
                last = last == 0 ? message.id : Math.min(last, message.id);
                reached |= message.date < fromTime;
                int[] entry = entry(message);
                if (entry != null && message.date >= fromTime) {
                    streak.fetched.put(message.id, entry);
                }
            }
            if (last == 0 || reached || page >= 200) {
                done.run();
            } else {
                fetch(a, streak, fromTime, last, page + 1, done);
            }
        }));
    }

    private static void changed(Account a) {
        HashMap<String, Integer> values = new HashMap<>(shown);
        for (Iterator<String> it = values.keySet().iterator(); it.hasNext(); ) {
            if (it.next().startsWith(a.user + "_")) {
                it.remove();
            }
        }
        for (Streak streak : a.streaks.values()) {
            if (streak.state != null && streak.state.shown() > 0) {
                values.put(a.user + "_" + streak.friend, streak.state.shown());
            }
        }
        boolean redraw = !values.equals(shown);
        shown = values;
        for (Runnable listener : listeners) {
            listener.run();
        }
        if (redraw && UserConfig.getInstance(a.account).isClientActivated()) {
            NotificationCenter.getInstance(a.account).postNotificationName(NotificationCenter.updateInterfaces, MessagesController.UPDATE_MASK_NAME);
        }
    }

    // What the app shows and does.

    static void start() {
        if (started) {
            return;
        }
        started = true;
        NotificationCenter.NotificationCenterDelegate delegate = (id, account, args) -> {
            Account a = accounts.get(account);
            if (a == null || a.streaks.isEmpty()) {
                return;
            }
            if (id == NotificationCenter.didReceiveNewMessages && a.streaks.containsKey((Long) args[0]) || id == NotificationCenter.messageReceivedByServer || id == NotificationCenter.messagesDeleted) {
                AndroidUtilities.cancelRunOnUIThread(refreshSoon);
                AndroidUtilities.runOnUIThread(refreshSoon, 1500);
            }
        };
        for (int account = 0; account < UserConfig.MAX_ACCOUNT_COUNT; account++) {
            NotificationCenter center = NotificationCenter.getInstance(account);
            center.addObserver(delegate, NotificationCenter.didReceiveNewMessages);
            center.addObserver(delegate, NotificationCenter.messageReceivedByServer);
            center.addObserver(delegate, NotificationCenter.messagesDeleted);
        }
        tick.run();
    }

    private static final Runnable refreshSoon = AstraStreaks::refresh;
    /** The day changes, and the server has to hear from time to time. */
    private static final Runnable tick = new Runnable() {
        @Override
        public void run() {
            refresh();
            AndroidUtilities.runOnUIThread(this, 60000);
        }
    };

    static void refresh() {
        for (int account = 0; account < UserConfig.MAX_ACCOUNT_COUNT; account++) {
            if (UserConfig.getInstance(account).isClientActivated()) {
                Account a = of(account);
                if (a.streaks.isEmpty()) {
                    sync(a);
                } else {
                    recount(a);
                }
            }
        }
    }

    /** The number beside a name, 0 without one. Any thread. */
    public static int shown(int account, long dialogId) {
        if (dialogId <= 0 || shown.isEmpty()) {
            return 0;
        }
        Integer value = shown.get(UserConfig.getInstance(account).getClientUserId() + "_" + dialogId);
        return value == null ? 0 : value;
    }

    static Streak get(int account, long friend) {
        return of(account).streaks.get(friend);
    }

    static ArrayList<Streak> all(int account) {
        ArrayList<Streak> result = new ArrayList<>(of(account).streaks.values());
        result.sort((x, y) -> (y.state == null ? 0 : y.state.shown()) - (x.state == null ? 0 : x.state.shown()));
        return result;
    }

    interface StateCallback {
        void run(State state);
    }

    /** The count as if the streak had started on the first possible day: the days before it was turned on. */
    static void whole(int account, long friend, StateCallback callback) {
        Account a = of(account);
        Streak streak = a.streaks.get(friend);
        if (streak != null) {
            Streak copy = new Streak(friend, FIRST_DAY);
            copy.restores.addAll(streak.restores);
            whole(a, copy, true, callback);
        }
    }

    private static void whole(Account a, Streak streak, boolean load, StateCallback callback) {
        HashSet<Integer> restores = new HashSet<>(streak.restores);
        SparseArray<int[]> fetched = streak.fetched.clone();
        MessagesStorage.getInstance(a.account).getStorageQueue().postRunnable(() -> {
            try {
                Result result = count(a.account, streak.friend, FIRST_DAY, restores, new HashMap<>(), 0, fetched);
                AndroidUtilities.runOnUIThread(() -> {
                    if (result.hole && load) {
                        fetch(a, streak, (FIRST_DAY - 2) * 86400, 0, 0, () -> whole(a, streak, false, callback));
                    } else {
                        callback.run(result.state);
                    }
                });
            } catch (Throwable e) {
                FileLog.e(e);
            }
        });
    }

    static String summary(int account, long friend) {
        Streak streak = get(account, friend);
        if (streak == null) {
            return AstraStrings.t("Не начат", "Not started");
        }
        State state = streak.state;
        if (state == null) {
            return "🔥";
        }
        if (state.restorableDay != 0) {
            return "🔥 " + state.shown() + AstraStrings.t(" · можно восстановить", " · can be restored");
        }
        if (state.count == 0) {
            return "🔥 0 · " + AstraStrings.t("сегодня ", "today ") + Math.min(state.mine, PER_DAY) + "/" + PER_DAY;
        }
        return "🔥 " + daysText(state.count);
    }

    /** Turned on or off by the user: the account's other devices follow. */
    static void set(int account, long friend, boolean on) {
        Account a = of(account);
        if (on == a.streaks.containsKey(friend)) {
            return;
        }
        if (on) {
            int today = today();
            a.streaks.put(friend, new Streak(friend, today));
            if (!Integer.valueOf(STOPPED).equals(a.events.get(friend))) {
                a.unconfirmed.add(friend);
            }
            a.events.put(friend, today);
        } else {
            a.streaks.remove(friend);
            a.unconfirmed.remove(friend);
            a.events.put(friend, STOPPED);
        }
        save(a);
        changed(a);
        recount(a);
    }

    static void moveStart(int account, long friend, int day) {
        Account a = of(account);
        Streak streak = a.streaks.get(friend);
        if (streak == null) {
            return;
        }
        streak.startDay = day;
        streak.knownBreak = 0;
        a.unconfirmed.remove(friend);
        a.events.put(friend, day);
        save(a);
        recount(a);
    }

    /** Restores a day here and tells the other side with a message. */
    static void restore(int account, long friend, int day) {
        Account a = of(account);
        Streak streak = a.streaks.get(friend);
        if (streak == null || !streak.restores.add(day)) {
            return;
        }
        save(a);
        SendMessagesHelper.getInstance(account).sendMessage(SendMessagesHelper.SendMessageParams.of(restoreText(day), friend));
        recount(a);
    }

    // The server's shared list.

    static void syncNow(int account, AstraBot.Done done) {
        Account a = of(account);
        a.force = true;
        a.refusals = 0;
        if (done != null) {
            a.waiting.add(done);
        }
        sync(a);
    }

    private static void finish(Account a, boolean ok) {
        ArrayList<AstraBot.Done> waiting = new ArrayList<>(a.waiting);
        a.waiting.clear();
        for (AstraBot.Done done : waiting) {
            done.run(ok);
        }
    }

    private static void sync(Account a) {
        if (a.syncing) {
            return;
        }
        if (!AstraBot.isLinked(a.account) || AstraBot.isTest(a.account)) {
            finish(a, false);
            return;
        }
        StringBuilder key = new StringBuilder(AstraBot.token(a.user));
        JSONArray pairs = new JSONArray();
        JSONArray starts = new JSONArray();
        JSONArray stops = new JSONArray();
        HashMap<Long, State> sent = new HashMap<>();
        HashMap<Long, Integer> events = new HashMap<>(a.events);
        try {
            for (Streak streak : a.streaks.values()) {
                State state = streak.state;
                if (state == null || state.loading) { // a count still growing would look like a short streak
                    continue;
                }
                sent.put(streak.friend, state);
                key.append(streak.friend).append(':').append(state.key()).append(';');
                JSONObject pair = AstraBot.json("friend", streak.friend, "count", state.count, "mine", state.mine, "theirs", state.theirs, "todayDone", state.todayDone,
                    "restoresLeft", state.restoresLeft, "lostCount", state.lostCount, "day", state.today, "startDay", streak.startDay);
                if (state.restorableDay != 0) {
                    pair.put("restorableDay", state.restorableDay);
                }
                if (!streak.restores.isEmpty()) {
                    ArrayList<Integer> restored = new ArrayList<>(streak.restores);
                    pair.put("restored", new JSONArray(restored.subList(Math.max(0, restored.size() - 60), restored.size())));
                }
                pairs.put(pair);
            }
            for (Map.Entry<Long, Integer> event : events.entrySet()) {
                if (a.unconfirmed.contains(event.getKey())) {
                    continue; // as a pair only: the server keeps the start day of a streak it knows
                }
                if (event.getValue() == STOPPED) {
                    stops.put(event.getKey().longValue());
                } else {
                    starts.put(AstraBot.json("friend", event.getKey(), "startDay", event.getValue()));
                }
            }
        } catch (Exception e) {
            FileLog.e(e);
        }
        long now = SystemClock.elapsedRealtime();
        boolean changed = !key.toString().equals(a.lastSynced) || !events.isEmpty();
        long wait = Math.min(60000L << Math.min(Math.max(a.refusals - 1, 0), 4), 15 * 60000L);
        if (!a.force && a.lastSync != 0 && !(changed && now - a.lastSync > wait) && now - a.lastSync < 15 * 60000L) {
            return;
        }
        a.force = false;
        a.lastSync = now;
        a.lastSynced = key.toString();
        a.syncing = true;
        JSONObject body = AstraBot.json("v", 2, "pairs", pairs, "starts", starts, "stops", stops, "need", PER_DAY, "tz", TimeZone.getDefault().getOffset(System.currentTimeMillis()) / 1000);
        AstraBot.request(a.account, "/api/sync", body, (object, status) -> {
            a.syncing = false;
            if (object == null) {
                a.lastSynced = null;
                a.refusals = status == 0 ? 0 : a.refusals + 1;
                finish(a, false);
                return;
            }
            a.refusals = 0;
            boolean applied = merge(a, object, sent, events);
            finish(a, true);
            if (applied) {
                a.lastSync = 0;
                recount(a);
            }
        });
    }

    private static boolean merge(Account a, JSONObject object, HashMap<Long, State> sent, HashMap<Long, Integer> events) {
        for (Map.Entry<Long, Integer> event : events.entrySet()) {
            if (event.getValue().equals(a.events.get(event.getKey())) && !a.unconfirmed.contains(event.getKey())) {
                a.events.remove(event.getKey());
            }
        }
        boolean applied = false;
        HashMap<Long, Integer> shared = new HashMap<>();
        HashSet<Long> stopped = new HashSet<>();
        JSONArray list = object.optJSONArray("streaks");
        for (int i = 0; list != null && i < list.length(); i++) {
            JSONObject item = list.optJSONObject(i);
            if (item != null && item.optLong("friend") > 0 && item.optInt("startDay") > 0) {
                shared.put(item.optLong("friend"), item.optInt("startDay"));
            }
        }
        JSONArray off = object.optJSONArray("stopped");
        for (int i = 0; off != null && i < off.length(); i++) {
            stopped.add(off.optLong(i));
        }
        if (list != null) {
            for (long friend : new ArrayList<>(a.unconfirmed)) {
                if (shared.containsKey(friend)) {
                    a.events.remove(friend);
                    a.unconfirmed.remove(friend);
                } else if (stopped.contains(friend)) {
                    a.unconfirmed.remove(friend);
                }
            }
            for (Map.Entry<Long, Integer> item : shared.entrySet()) {
                if (a.events.containsKey(item.getKey())) {
                    continue;
                }
                Streak streak = a.streaks.get(item.getKey());
                if (streak == null) {
                    a.streaks.put(item.getKey(), new Streak(item.getKey(), item.getValue()));
                    applied = true;
                } else if (streak.startDay != item.getValue()) {
                    streak.startDay = item.getValue();
                    streak.knownBreak = 0;
                    applied = true;
                }
            }
            for (long friend : stopped) {
                if (!a.events.containsKey(friend) && !shared.containsKey(friend) && a.streaks.remove(friend) != null) {
                    applied = true;
                }
            }
        }
        JSONArray restores = object.optJSONArray("restores");
        for (int i = 0; restores != null && i < restores.length(); i++) {
            JSONObject item = restores.optJSONObject(i);
            State state = item == null ? null : sent.get(item.optLong("friend"));
            Streak streak = state == null ? null : a.streaks.get(item.optLong("friend"));
            int day = item == null ? 0 : item.optInt("day");
            // Only what the rules still allow: the friend asked the bot, maybe days ago.
            if (streak != null && day != 0 && (state.restorableDay == day && state.restoresLeft > 0 || state.lastBreak != null && state.lastBreak.day == day && state.lastBreak.canRestore)) {
                applied |= streak.restores.add(day);
            }
        }
        JSONArray restored = object.optJSONArray("restored");
        for (int i = 0; restored != null && i < restored.length(); i++) {
            JSONObject item = restored.optJSONObject(i);
            Streak streak = item == null ? null : a.streaks.get(item.optLong("friend"));
            if (streak != null) {
                applied |= streak.restores.add(item.optInt("day"));
            }
        }
        save(a);
        return applied;
    }

    static void onLogout(int account) {
        accounts.remove(account);
    }
}
