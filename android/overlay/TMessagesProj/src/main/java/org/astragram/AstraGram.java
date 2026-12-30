package org.astragram;

import android.app.Activity;
import android.content.Intent;

import org.telegram.messenger.AndroidUtilities;
import org.telegram.messenger.ApplicationLoader;

/** What AstraGram does at launch and when the app comes and goes. */
public class AstraGram {
    public static void onAppCreated() {
        AstraConfig.init();
        AstraDeleted.init();
        AstraRemoteConfig.refresh(false);
        AstraPlugins.start();
        AndroidUtilities.runOnUIThread(() -> {
            AstraGhostSchedule.start();
            AstraOnlineAlerts.start();
        }, 1000);
    }

    public static void onResume(Activity activity) {
        AstraActivityStats.onResume();
        AstraLock.onResume(activity);
        AstraGhostSchedule.check();
        AstraRemoteConfig.refresh(false);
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
