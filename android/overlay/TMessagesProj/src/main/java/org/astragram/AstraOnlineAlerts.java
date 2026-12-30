package org.astragram;

import android.app.NotificationChannel;
import android.app.NotificationManager;
import android.app.PendingIntent;
import android.content.Context;
import android.content.Intent;
import android.os.Build;

import androidx.core.app.NotificationCompat;

import org.telegram.messenger.ApplicationLoader;
import org.telegram.messenger.FileLog;
import org.telegram.messenger.MessagesController;
import org.telegram.messenger.NotificationCenter;
import org.telegram.messenger.R;
import org.telegram.messenger.SharedConfig;
import org.telegram.messenger.UserConfig;
import org.telegram.messenger.UserObject;
import org.telegram.tgnet.ConnectionsManager;
import org.telegram.tgnet.TLRPC;
import org.telegram.ui.LaunchActivity;

import java.util.HashMap;

/**
 * A notification when one of the chosen people comes online. It relies only on the presence Telegram itself sends:
 * someone who hides their last seen is never reported.
 */
public class AstraOnlineAlerts {
    private static final String CHANNEL = "astragram_online";
    private static final long INTERVAL = 5 * 60 * 1000L;
    private static final HashMap<String, Boolean> wasOnline = new HashMap<>();
    private static final HashMap<Long, Long> lastAlert = new HashMap<>();
    private static boolean started;

    public static void start() {
        if (started) {
            return;
        }
        started = true;
        for (int i = 0; i < UserConfig.MAX_ACCOUNT_COUNT; i++) {
            final int account = i;
            NotificationCenter.getInstance(account).addObserver((id, acc, args) -> {
                if (id == NotificationCenter.updateInterfaces && args.length > 0 && ((Integer) args[0] & MessagesController.UPDATE_MASK_STATUS) != 0) {
                    check(account);
                }
            }, NotificationCenter.updateInterfaces);
        }
    }

    private static void check(int account) {
        if (AstraConfig.onlineAlertPeerIds.isEmpty() || !UserConfig.getInstance(account).isClientActivated()) {
            return;
        }
        MessagesController controller = MessagesController.getInstance(account);
        int now = ConnectionsManager.getInstance(account).getCurrentTime();
        for (Long id : AstraConfig.onlineAlertPeerIds) {
            TLRPC.User user = controller.getUser(id);
            if (user == null || user.status == null || user.self) {
                continue;
            }
            Integer privacy = controller.onlinePrivacy.get(id);
            boolean online = user.status.expires > now || privacy != null && privacy > now;
            Boolean was = wasOnline.put(account + "_" + id, online);
            // The first value seen for someone only records the state.
            if (was == null || was || !online) {
                continue;
            }
            long time = System.currentTimeMillis();
            Long last = lastAlert.get(id);
            if (last == null || time - last >= INTERVAL) {
                lastAlert.put(id, time);
                show(account, user);
            }
        }
    }

    private static void show(int account, TLRPC.User user) {
        if (AstraScreens.isConcealed(account, user.id)) {
            return;
        }
        try {
            Context context = ApplicationLoader.applicationContext;
            NotificationManager manager = (NotificationManager) context.getSystemService(Context.NOTIFICATION_SERVICE);
            if (Build.VERSION.SDK_INT >= 26) {
                manager.createNotificationChannel(new NotificationChannel(CHANNEL, AstraStrings.onlineAlerts(), NotificationManager.IMPORTANCE_DEFAULT));
            }
            boolean hidden = !SharedConfig.passcodeHash.isEmpty();
            Intent intent = new Intent(context, LaunchActivity.class).setAction("com.tmessages.openchat" + user.id)
                .putExtra("userId", user.id).putExtra("currentAccount", account).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK);
            manager.notify("astragram.online." + user.id, 1, new NotificationCompat.Builder(context, CHANNEL)
                .setSmallIcon(R.drawable.notification)
                .setContentTitle(hidden ? "AstraGram" : UserObject.getUserName(user))
                .setContentText(hidden ? AstraStrings.onlineAlertHiddenBody() : AstraStrings.onlineAlertBody())
                .setContentIntent(PendingIntent.getActivity(context, (int) user.id, intent, PendingIntent.FLAG_IMMUTABLE | PendingIntent.FLAG_UPDATE_CURRENT))
                .setAutoCancel(true)
                .build());
        } catch (Throwable e) {
            FileLog.e(e);
        }
    }
}
