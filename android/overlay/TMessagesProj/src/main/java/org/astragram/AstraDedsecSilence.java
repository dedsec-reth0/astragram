package org.astragram;

import android.content.SharedPreferences;

import org.telegram.messenger.AccountInstance;
import org.telegram.messenger.NotificationsController;
import org.telegram.messenger.UserConfig;
import org.telegram.tgnet.ConnectionsManager;

/**
 * DEDSEC silence: one switch for the notifications of every group and channel, through Telegram's own two categories.
 * What they were is remembered per account and comes back when the silence ends.
 */
public class AstraDedsecSilence {
    public static void sync() {
        for (int account = 0; account < UserConfig.MAX_ACCOUNT_COUNT; account++) {
            if (UserConfig.getInstance(account).isClientActivated()) {
                apply(account);
            }
        }
    }

    private static void apply(int account) {
        SharedPreferences prefs = AstraConfig.prefs();
        String key = "dedsecPrevious" + UserConfig.getInstance(account).getClientUserId();
        String previous = prefs.getString(key, null);
        NotificationsController controller = NotificationsController.getInstance(account);
        SharedPreferences settings = AccountInstance.getInstance(account).getNotificationsSettings();
        int[] types = {NotificationsController.TYPE_GROUP, NotificationsController.TYPE_CHANNEL};
        if (AstraConfig.dedsecSilence) {
            if (previous != null) {
                return;
            }
            StringBuilder saved = new StringBuilder();
            for (int type : types) {
                saved.append(settings.getInt(NotificationsController.getGlobalNotificationsKey(type), 0)).append(' ');
                controller.setGlobalNotificationsEnabled(type, Integer.MAX_VALUE);
            }
            prefs.edit().putString(key, saved.toString()).apply();
        } else if (previous != null) {
            String[] values = previous.trim().split(" ");
            for (int i = 0; i < types.length && i < values.length; i++) {
                int time = Integer.parseInt(values[i]);
                // A pause that has run out in the meantime means "on".
                if (time != Integer.MAX_VALUE && time < ConnectionsManager.getInstance(account).getCurrentTime()) {
                    time = 0;
                }
                controller.setGlobalNotificationsEnabled(types[i], time);
            }
            prefs.edit().remove(key).apply();
        }
    }
}
