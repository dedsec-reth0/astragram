package org.astragram;

import android.content.SharedPreferences;

import org.telegram.messenger.AndroidUtilities;

import java.util.Calendar;

/**
 * Ghost mode on a schedule: on between the start and end times, then the switches as they were before. A change made
 * by hand inside the window stays until the window ends.
 */
public class AstraGhostSchedule {
    private static boolean started;

    static boolean isInWindow(int minute, int start, int end) {
        if (start == end) {
            return false;
        }
        return start < end ? minute >= start && minute < end : minute >= start || minute < end;
    }

    public static void start() {
        if (started) {
            return;
        }
        started = true;
        Runnable tick = new Runnable() {
            @Override
            public void run() {
                check();
                AndroidUtilities.runOnUIThread(this, 30000);
            }
        };
        tick.run();
    }

    /** The user's own switches instead of those the schedule turned on: what a backup saves. */
    static void putOwn(org.json.JSONObject settings) throws org.json.JSONException {
        String saved = AstraConfig.prefs().getBoolean("ghostScheduleApplied", false) ? AstraConfig.prefs().getString("ghostScheduleSaved", null) : null;
        for (int i = 0; saved != null && i < AstraConfig.GHOST_FLAGS.length; i++) {
            settings.put(AstraConfig.GHOST_FLAGS[i], i < saved.length() && saved.charAt(i) == '1');
        }
    }

    /** Settings from a file are about to replace these: the schedule starts anew with them at the next check. */
    static void restoreOwn() {
        SharedPreferences prefs = AstraConfig.prefs();
        if (!prefs.getBoolean("ghostScheduleApplied", false)) {
            return;
        }
        String saved = prefs.getString("ghostScheduleSaved", "");
        prefs.edit().putBoolean("ghostScheduleApplied", false).remove("ghostScheduleSaved").apply();
        for (int i = 0; i < AstraConfig.GHOST_FLAGS.length; i++) {
            AstraConfig.set(AstraConfig.GHOST_FLAGS[i], i < saved.length() && saved.charAt(i) == '1');
        }
    }

    public static void check() {
        Calendar now = Calendar.getInstance();
        int minute = now.get(Calendar.HOUR_OF_DAY) * 60 + now.get(Calendar.MINUTE);
        boolean on = AstraConfig.ghostScheduleEnabled && isInWindow(minute, AstraConfig.ghostScheduleStart, AstraConfig.ghostScheduleEnd);
        SharedPreferences prefs = AstraConfig.prefs();
        if (on == prefs.getBoolean("ghostScheduleApplied", false)) {
            return;
        }
        if (on) {
            StringBuilder saved = new StringBuilder();
            for (String flag : AstraConfig.GHOST_FLAGS) {
                saved.append(AstraConfig.getBool(flag) ? '1' : '0');
            }
            prefs.edit().putBoolean("ghostScheduleApplied", true).putString("ghostScheduleSaved", saved.toString()).apply();
            AstraConfig.setGhostMode(true);
        } else {
            String saved = prefs.getString("ghostScheduleSaved", "00000");
            prefs.edit().putBoolean("ghostScheduleApplied", false).remove("ghostScheduleSaved").apply();
            // Ghost mode turned off by hand together with the schedule stays off.
            if (AstraConfig.ghostScheduleEnabled || AstraConfig.isGhostModePartlyEnabled()) {
                AstraConfig.hideOnlineStatus = saved.charAt(0) == '1';
                AstraConfig.hideReadReceipts = saved.charAt(1) == '1';
                AstraConfig.hideStoryViews = saved.charAt(2) == '1';
                AstraConfig.hideTyping = saved.charAt(3) == '1';
                AstraConfig.hideMessageContentsRead = saved.charAt(4) == '1';
                AstraConfig.save();
                AstraGhost.onSettingsChanged();
            }
        }
    }
}
