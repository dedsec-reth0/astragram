package org.astragram;

import org.json.JSONObject;
import org.telegram.messenger.FileLog;
import org.telegram.messenger.LocaleController;
import org.telegram.messenger.UserConfig;

import java.text.SimpleDateFormat;
import java.util.ArrayList;
import java.util.Calendar;
import java.util.Collections;
import java.util.Date;
import java.util.Iterator;
import java.util.Locale;

/** The user's own activity, counted on this device only: messages sent and the time AstraGram was open, per day. */
public class AstraActivityStats {
    private static final int KEPT_DAYS = 60;
    private static long openedAt;

    private static String key(Date date) {
        return new SimpleDateFormat("yyyy-MM-dd", Locale.US).format(date);
    }

    private static JSONObject load() {
        try {
            return new JSONObject(AstraConfig.prefs().getString("activityStats", "{}"));
        } catch (Throwable e) {
            return new JSONObject();
        }
    }

    private static void store(JSONObject days) {
        ArrayList<String> keys = new ArrayList<>();
        for (Iterator<String> it = days.keys(); it.hasNext(); ) {
            keys.add(it.next());
        }
        Collections.sort(keys);
        for (int i = 0; i < keys.size() - KEPT_DAYS; i++) {
            days.remove(keys.get(i));
        }
        AstraConfig.prefs().edit().putString("activityStats", days.toString()).apply();
    }

    private static JSONObject day(JSONObject days, String key) throws Exception {
        JSONObject day = days.optJSONObject(key);
        if (day == null) {
            days.put(key, day = new JSONObject().put("open", 0).put("sent", new JSONObject()));
        }
        return day;
    }

    public static synchronized void noteSent(int account) {
        try {
            JSONObject days = load();
            JSONObject sent = day(days, key(new Date())).getJSONObject("sent");
            String user = "" + UserConfig.getInstance(account).getClientUserId();
            sent.put(user, sent.optInt(user) + 1);
            store(days);
        } catch (Throwable e) {
            FileLog.e(e);
        }
    }

    public static synchronized void onResume() {
        openedAt = System.currentTimeMillis();
    }

    public static synchronized void onPause() {
        long from = openedAt;
        openedAt = 0;
        long to = System.currentTimeMillis();
        if (from == 0 || to <= from || to - from > 24 * 3600 * 1000L) {
            return;
        }
        try {
            JSONObject days = load();
            while (from < to) {
                Calendar midnight = Calendar.getInstance();
                midnight.setTimeInMillis(from);
                midnight.add(Calendar.DAY_OF_YEAR, 1);
                midnight.set(Calendar.HOUR_OF_DAY, 0);
                midnight.set(Calendar.MINUTE, 0);
                midnight.set(Calendar.SECOND, 0);
                midnight.set(Calendar.MILLISECOND, 0);
                long until = Math.min(to, midnight.getTimeInMillis());
                JSONObject day = day(days, key(new Date(from)));
                day.put("open", day.optDouble("open", 0) + (until - from) / 1000.0);
                from = until;
            }
            store(days);
        } catch (Throwable e) {
            FileLog.e(e);
        }
    }

    private static String duration(double seconds) {
        long minutes = Math.round(seconds / 60);
        if (minutes < 60) {
            return minutes + AstraStrings.t(" мин", " min");
        }
        return minutes / 60 + AstraStrings.t(" ч ", " h ") + minutes % 60 + AstraStrings.t(" мин", " min");
    }

    static String text(int account) {
        onPause();
        onResume();
        JSONObject days = load();
        String user = "" + UserConfig.getInstance(account).getClientUserId();
        StringBuilder lines = new StringBuilder();
        double totalSeconds = 0;
        int totalMine = 0;
        int totalAll = 0;
        SimpleDateFormat format = new SimpleDateFormat("EEEE, d MMMM", LocaleController.getInstance().getCurrentLocale());
        for (int offset = 0; offset < 7; offset++) {
            Calendar date = Calendar.getInstance();
            date.add(Calendar.DAY_OF_YEAR, -offset);
            JSONObject day = days.optJSONObject(key(date.getTime()));
            double open = day == null ? 0 : day.optDouble("open", 0);
            JSONObject sent = day == null ? null : day.optJSONObject("sent");
            int mine = sent == null ? 0 : sent.optInt(user);
            int all = 0;
            if (sent != null) {
                for (Iterator<String> it = sent.keys(); it.hasNext(); ) {
                    all += sent.optInt(it.next());
                }
            }
            totalSeconds += open;
            totalMine += mine;
            totalAll += all;
            String count = all != mine ? mine + AstraStrings.t(" (всех аккаунтов: ", " (all accounts: ") + all + ")" : "" + mine;
            lines.append("\n\n").append(format.format(date.getTime())).append(AstraStrings.t("\nВ AstraGram: ", "\nIn AstraGram: ")).append(duration(open))
                .append(AstraStrings.t(" · отправлено: ", " · sent: ")).append(count);
        }
        String header = AstraStrings.ru()
            ? "За 7 дней: " + duration(totalSeconds) + " в AstraGram, отправлено " + totalMine + " с этого аккаунта (всего " + totalAll + ")."
            : "Last 7 days: " + duration(totalSeconds) + " in AstraGram, " + totalMine + " sent from this account (" + totalAll + " in all).";
        return header + lines + "\n\n" + AstraStrings.t("Считается только на этом устройстве и никуда не отправляется.", "Counted on this device only and never sent anywhere.");
    }
}
