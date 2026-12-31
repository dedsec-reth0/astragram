package org.astragram;

import android.app.Activity;
import android.content.Intent;

import org.telegram.messenger.AndroidUtilities;
import org.telegram.messenger.ApplicationLoader;
import org.telegram.messenger.UserConfig;

/** What AstraGram does at launch and when the app comes and goes. */
public class AstraGram {
    public static void onAppCreated() {
        AstraConfig.init();
        AstraStreamer.start();
        AstraDeleted.init();
        AstraKeptMedia.clearShared();
        AstraConfig.addListener(() -> AstraLock.applyRecents(org.telegram.ui.LaunchActivity.instance));
        AstraRemoteConfig.refresh(false);
        AstraPlugins.start();
        AndroidUtilities.runOnUIThread(() -> {
            AstraGhostSchedule.start();
            AstraOnlineAlerts.start();
            AstraBlocked.start();
            AstraStreaks.start();
            AstraGifts.start();
            AstraLocalBusiness.start();
            AstraPins.start();
            AstraShortcuts.start();
        }, 1000);
    }

    public static void onResume(Activity activity) {
        AstraActivityStats.onResume();
        AstraLock.onResume(activity);
        AstraClipboard.onResume();
        AstraGhostSchedule.check();
        AstraGhost.onResume();
        AstraRemoteConfig.refresh(false);
        AstraGate.check();
        later(1500);
    }

    private static final Runnable connect = AstraGram::connect;

    private static void later(long delay) {
        AndroidUtilities.cancelRunOnUIThread(connect);
        AndroidUtilities.runOnUIThread(connect, delay);
    }

    /** An account was added or chosen: it does not wait for the next return to the app. */
    public static void onAccountShown() {
        later(3000);
    }

    /** Asks about the bot, or says hello for the accounts that agreed. */
    private static void connect() {
        AstraUnsent.tell();
        AstraBotGate.showIfNeeded(UserConfig.selectedAccount);
        for (int account = 0; account < UserConfig.MAX_ACCOUNT_COUNT; account++) {
            if (UserConfig.getInstance(account).isClientActivated()) {
                AstraBot.register(account);
                AstraGifts.lookUpOwn(account);
            }
        }
        AstraStreaks.refresh();
        AstraGifts.refreshAll();
        AstraBadges.syncIfOld(true);
        AstraDedsecSilence.sync(); // an account added later is silent too
        AstraPrompts.check();
        AndroidUtilities.runOnUIThread(() -> AstraTransfer.check(UserConfig.selectedAccount), 3000);
    }

    /** Before the account's data is cleared. */
    public static void onLogout(int account) {
        AstraBot.onLogout(account);
        AstraStreaks.onLogout(account);
        AstraBlocked.onLogout(account);
        AstraGifts.onLogout(account);
        AstraDeleted.onLogout(account);
        AstraLostMedia.onLogout(account);
        AstraNews.onLogout(account);
    }

    public static void onPause(Activity activity) {
        AstraGhost.onPause();
        AstraActivityStats.onPause();
        AstraLook.onPause();
    }

    public static void restart(Activity activity) {
        if (activity == null) {
            return;
        }
        Intent intent = ApplicationLoader.applicationContext.getPackageManager().getLaunchIntentForPackage(ApplicationLoader.applicationContext.getPackageName());
        if (intent == null) {
            return;
        }
        ApplicationLoader.applicationContext.startActivity(Intent.makeRestartActivityTask(intent.getComponent()));
        Runtime.getRuntime().exit(0);
    }
}
