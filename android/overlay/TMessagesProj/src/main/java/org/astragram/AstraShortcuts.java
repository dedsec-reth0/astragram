package org.astragram;

import android.content.Context;
import android.content.Intent;

import androidx.core.content.pm.ShortcutInfoCompat;
import androidx.core.content.pm.ShortcutManagerCompat;
import androidx.core.graphics.drawable.IconCompat;

import org.telegram.messenger.ApplicationLoader;
import org.telegram.messenger.FileLog;
import org.telegram.messenger.R;
import org.telegram.messenger.Utilities;
import org.telegram.ui.LaunchActivity;

/** Ghost mode and DEDSEC silence in the menu of the app's icon on the home screen. */
public class AstraShortcuts {
    private static final String GHOST = "org.astragram.GHOST_MODE";
    private static final String DEDSEC = "org.astragram.DEDSEC_SILENCE";
    private static volatile Boolean ghost;
    private static Boolean dedsec;

    /** Only the shortcuts made here carry it: another app must not switch ghost mode off by the same action. */
    private static String token() {
        return AstraConfig.prefs().getString("shortcutToken", "");
    }

    static void start() {
        if (token().isEmpty()) {
            AstraConfig.prefs().edit().putString("shortcutToken", java.util.UUID.randomUUID().toString()).apply();
            Utilities.globalQueue.postRunnable(AstraShortcuts::push);
        }
        AstraConfig.addListener(() -> {
            if (ghost == null || ghost != AstraConfig.isGhostModeFullyEnabled() || dedsec != AstraConfig.dedsecSilence) {
                Utilities.globalQueue.postRunnable(AstraShortcuts::push);
            }
        });
    }

    /** Telegram's code calls this whenever it makes its own shortcuts anew. */
    public static void push() {
        // The listener reads both once ghost is there.
        dedsec = AstraConfig.dedsecSilence;
        ghost = AstraConfig.isGhostModeFullyEnabled();
        try {
            Context context = ApplicationLoader.applicationContext;
            add(context, GHOST, ghost ? AstraStrings.shortcutGhostOff() : AstraStrings.shortcutGhostOn(), R.drawable.astra_shortcut_ghost, 1);
            add(context, DEDSEC, dedsec ? AstraStrings.shortcutDedsecOff() : AstraStrings.shortcutDedsecOn(), R.drawable.astra_shortcut_silence, 2);
        } catch (Throwable e) {
            FileLog.e(e);
        }
    }

    private static void add(Context context, String action, String title, int icon, int rank) {
        ShortcutManagerCompat.pushDynamicShortcut(context, new ShortcutInfoCompat.Builder(context, action)
            .setShortLabel(title)
            .setLongLabel(title)
            .setIcon(IconCompat.createWithResource(context, icon))
            .setRank(rank)
            .setIntent(new Intent(context, LaunchActivity.class).setAction(action).putExtra("astraToken", token()))
            .build());
    }

    private static void toast(String text) {
        org.telegram.messenger.AndroidUtilities.runOnUIThread(() -> AstraUI.toast(text), 700);
    }

    /** The app was opened by one of them. */
    public static boolean handle(Intent intent) {
        String action = intent.getAction();
        if (!GHOST.equals(action) && !DEDSEC.equals(action)) {
            return false;
        }
        String token = token();
        if (token.isEmpty() || !token.equals(intent.getStringExtra("astraToken"))) {
            intent.setAction(null);
            return true;
        }
        if (GHOST.equals(action)) {
            boolean enabled = !AstraConfig.isGhostModeFullyEnabled();
            AstraConfig.setGhostMode(enabled);
            toast(enabled ? AstraStrings.t("Режим призрака включён", "Ghost mode is on") : AstraStrings.t("Режим призрака выключен", "Ghost mode is off"));
        } else {
            boolean enabled = AstraConfig.toggle("dedsecSilence");
            AstraDedsecSilence.sync();
            toast(enabled ? AstraStrings.shortcutDedsecSubtitleOn() : AstraStrings.t("Звук групп и каналов вернулся", "Groups and channels are unmuted"));
        }
        intent.setAction(null);
        return true;
    }
}
