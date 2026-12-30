package org.astragram;

import android.annotation.SuppressLint;
import android.app.Activity;
import android.app.Notification;
import android.app.NotificationChannel;
import android.app.NotificationManager;
import android.app.PendingIntent;
import android.app.Service;
import android.content.Context;
import android.content.Intent;
import android.content.pm.ServiceInfo;
import android.net.Uri;
import android.os.Build;
import android.os.PowerManager;
import android.provider.Settings;

import androidx.core.app.NotificationCompat;

import org.telegram.messenger.ApplicationLoader;
import org.telegram.messenger.FileLog;
import org.telegram.messenger.R;
import org.telegram.ui.LaunchActivity;

/**
 * Messages in the background. Google delivers pushes only to Telegram's own app, so AstraGram keeps its connection
 * open: Telegram's own background service, which Android lets run only with a (silent) notification.
 */
public class AstraBackground {
    private static final String CHANNEL = "astragram_background";
    private static final int ID = 7302;

    public static void startForeground(Service service) {
        try {
            if (Build.VERSION.SDK_INT >= 26) {
                NotificationChannel channel = new NotificationChannel(CHANNEL, AstraStrings.t("Работа в фоне", "Background Work"), NotificationManager.IMPORTANCE_MIN);
                channel.setShowBadge(false);
                channel.setSound(null, null);
                service.getSystemService(NotificationManager.class).createNotificationChannel(channel);
            }
            PendingIntent open = PendingIntent.getActivity(service, 0, new Intent(service, LaunchActivity.class).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK), PendingIntent.FLAG_IMMUTABLE);
            Notification notification = new NotificationCompat.Builder(service, CHANNEL)
                .setSmallIcon(R.drawable.notification)
                .setContentTitle(AstraStrings.t("AstraGram ждёт сообщения", "AstraGram is waiting for messages"))
                .setPriority(NotificationCompat.PRIORITY_MIN)
                .setCategory(NotificationCompat.CATEGORY_SERVICE)
                .setShowWhen(false)
                .setOngoing(true)
                .setContentIntent(open)
                .build();
            if (Build.VERSION.SDK_INT >= 34) {
                service.startForeground(ID, notification, ServiceInfo.FOREGROUND_SERVICE_TYPE_SPECIAL_USE);
            } else {
                service.startForeground(ID, notification);
            }
        } catch (Throwable e) {
            FileLog.e(e);
        }
    }

    public static void start(Context context, Intent service) {
        try {
            if (Build.VERSION.SDK_INT >= 26) {
                context.startForegroundService(service);
            } else {
                context.startService(service);
            }
        } catch (Throwable e) {
            // From the background Android may refuse; the next launch of the app starts it.
            FileLog.e(e);
        }
    }

    public static boolean isUnrestricted() {
        PowerManager manager = (PowerManager) ApplicationLoader.applicationContext.getSystemService(Context.POWER_SERVICE);
        return Build.VERSION.SDK_INT < 23 || manager.isIgnoringBatteryOptimizations(ApplicationLoader.applicationContext.getPackageName());
    }

    @SuppressLint("BatteryLife")
    public static void requestUnrestricted(Activity activity) {
        if (activity == null || Build.VERSION.SDK_INT < 23) {
            return;
        }
        try {
            activity.startActivity(isUnrestricted()
                ? new Intent(Settings.ACTION_IGNORE_BATTERY_OPTIMIZATION_SETTINGS)
                : new Intent(Settings.ACTION_REQUEST_IGNORE_BATTERY_OPTIMIZATIONS, Uri.parse("package:" + activity.getPackageName())));
        } catch (Throwable e) {
            FileLog.e(e);
        }
    }
}
