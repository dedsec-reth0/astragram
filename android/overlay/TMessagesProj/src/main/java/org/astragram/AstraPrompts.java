package org.astragram;

import android.app.Activity;

import org.telegram.messenger.AndroidUtilities;
import org.telegram.messenger.ApplicationLoader;
import org.telegram.messenger.SharedConfig;
import org.telegram.messenger.UserConfig;
import org.telegram.messenger.browser.Browser;
import org.telegram.ui.ActionBar.AlertDialog;
import org.telegram.ui.ActionBar.BaseFragment;
import org.telegram.ui.LaunchActivity;
import org.telegram.ui.VoIPFragment;

import java.util.Iterator;
import java.util.LinkedHashMap;

/**
 * What AstraGram asks or tells on its own at launch: one thing at a time, and never over the passcode, the screen of a
 * closed app, the question about the bot or anything else that is open. Main thread only.
 */
class AstraPrompts {
    private static final LinkedHashMap<String, Runnable> waiting = new LinkedHashMap<>();
    private static final Runnable next = AstraPrompts::next;

    /** The passcode or the screen of a closed app covers the chats, or is about to. */
    static boolean isLocked() {
        return SharedConfig.appLocked || SharedConfig.isWaitingForPasscodeEnter || AndroidUtilities.needShowPasscode(false) || AstraGate.isClosed();
    }

    static boolean isFree() {
        Activity activity = LaunchActivity.instance;
        if (activity == null || activity.isFinishing() || ApplicationLoader.mainInterfacePaused || !activity.hasWindowFocus() // a dialog has it
            || !UserConfig.getInstance(UserConfig.selectedAccount).isClientActivated() || isLocked() || AstraBotGate.isOpen() || AstraHiddenChats.isSecondActive()
            || VoIPFragment.getInstance() != null) {
            return false;
        }
        BaseFragment fragment = LaunchActivity.getLastFragment();
        return fragment != null && !fragment.hasShownSheet() && !fragment.hasStoryViewer();
    }

    /** Shows it as soon as nothing is in the way; the later one of the same key replaces the earlier. */
    static void add(String key, Runnable show) {
        waiting.put(key, show);
        schedule(300);
    }

    private static void schedule(long delay) {
        AndroidUtilities.cancelRunOnUIThread(next);
        AndroidUtilities.runOnUIThread(next, delay);
    }

    private static void next() {
        // In the background it stops; a return to the app goes on.
        if (waiting.isEmpty() || ApplicationLoader.mainInterfacePaused) {
            return;
        }
        if (isFree()) {
            Iterator<Runnable> first = waiting.values().iterator();
            Runnable show = first.next();
            first.remove();
            show.run();
        }
        schedule(1500);
    }

    /** At launch, on a return to the app and after an account was added. */
    static void check() {
        if (!AstraConfig.astraBadgeAsked && !AstraConfig.astraBadge) {
            add("badge", () -> AstraBadges.askIfNeeded(UserConfig.selectedAccount));
        }
        AstraUpdates.checkWhatsNew();
        checkNotice();
        schedule(300);
    }

    /** The notice of the remote settings, each one once. */
    static void checkNotice() {
        AstraRemoteConfig.Notice notice = AstraRemoteConfig.notice();
        if (notice == null || notice.id.equals(AstraConfig.prefs().getString("noticeSeen", null))) {
            waiting.remove("notice");
            return;
        }
        add("notice", () -> {
            Activity activity = LaunchActivity.instance;
            AstraConfig.prefs().edit().putString("noticeSeen", notice.id).apply();
            AlertDialog.Builder builder = new AlertDialog.Builder(activity)
                .setTitle(notice.title == null || notice.title.isEmpty() ? "AstraGram" : notice.title)
                .setMessage(notice.text)
                .setPositiveButton("OK", null);
            if (notice.url != null && (notice.url.startsWith("https://") || notice.url.startsWith("tg://"))) {
                builder.setNegativeButton(AstraStrings.t("Подробнее", "Learn More"), (dialog, which) -> Browser.openUrl(activity, notice.url));
            }
            builder.show();
        });
    }
}
