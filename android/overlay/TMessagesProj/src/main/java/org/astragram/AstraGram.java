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
        AstraIOS.installFont();
        AstraDeleted.init();
        AstraRemoteConfig.refresh(false);
        AstraPlugins.start();
        AndroidUtilities.runOnUIThread(() -> {
            AstraGhostSchedule.start();
            AstraOnlineAlerts.start();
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
        AstraGhostSchedule.check();
        AstraRemoteConfig.refresh(false);
        AstraGate.check();
        AndroidUtilities.runOnUIThread(AstraGram::connect, 1500);
    }

    /** Asks about the bot, or says hello for the accounts that agreed. */
    private static void connect() {
        AstraBotGate.showIfNeeded(UserConfig.selectedAccount);
        for (int account = 0; account < UserConfig.MAX_ACCOUNT_COUNT; account++) {
            if (UserConfig.getInstance(account).isClientActivated()) {
                AstraBot.register(account);
            }
        }
        AstraStreaks.refresh();
        AstraGifts.refreshAll();
    }

    /** Before the account's data is cleared. */
    public static void onLogout(int account) {
        AstraBot.onLogout(account);
        AstraStreaks.onLogout(account);
        AstraGifts.onLogout(account);
    }

    public static void onPause(Activity activity) {
        AstraActivityStats.onPause();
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
