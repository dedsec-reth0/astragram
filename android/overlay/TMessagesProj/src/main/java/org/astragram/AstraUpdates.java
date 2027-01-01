package org.astragram;

import android.app.Activity;
import android.content.Intent;
import android.net.Uri;
import android.os.Build;
import android.provider.Settings;

import androidx.core.content.FileProvider;

import org.json.JSONObject;
import org.telegram.messenger.ApplicationLoader;
import org.telegram.messenger.FileLog;
import org.telegram.ui.ActionBar.AlertDialog;
import org.telegram.ui.ActionBar.BaseFragment;
import org.telegram.ui.LaunchActivity;

import java.io.File;

/**
 * New versions, from a file on AstraGram's GitHub page. The APK is downloaded and handed to Android's own installer,
 * which installs it only when it is signed with the same key.
 */
public class AstraUpdates {
    private static final String RELEASES = "https://github.com/dedsec-reth0/astragram/releases/download/";
    private static final String SOURCE = RELEASES + "android/update.json";
    private static final long INTERVAL = 12 * 60 * 60 * 1000L;

    private static boolean downloading;

    private static class Update {
        int build;
        String version;
        String url;
        String notes;
    }

    private interface Callback {
        void run(Update update, boolean failed);
    }

    private static void fetch(Callback callback) {
        AstraHttp.get(SOURCE, null, (code, body) -> {
            if (code == 404) { // nothing published yet
                callback.run(null, false);
                return;
            }
            Update update = null;
            try {
                JSONObject json = code == 200 ? new JSONObject(body) : null;
                if (json != null) {
                    update = new Update();
                    update.build = json.getInt("build");
                    update.version = json.getString("version");
                    update.url = json.getString("url");
                    update.notes = json.optString(AstraStrings.ru() ? "notes_ru" : "notes_en", "");
                    if (!update.url.startsWith(RELEASES) || !update.url.endsWith(".apk")) {
                        update = null;
                    }
                }
            } catch (Throwable e) {
                FileLog.e(e);
                update = null;
            }
            callback.run(update, update == null);
        });
    }

    /** At launch and on a return to the app, at most twice a day. */
    public static void check() {
        offerReady();
        long now = System.currentTimeMillis();
        if (!AstraConfig.checkForUpdates || Math.abs(now - AstraConfig.prefs().getLong("updateCheckTime", 0)) < INTERVAL) {
            return;
        }
        fetch((update, failed) -> {
            if (failed) {
                return;
            }
            // Only after a check that worked: without a network the next launch checks again.
            AstraConfig.prefs().edit().putLong("updateCheckTime", now).apply();
            if (update != null && update.build > AstraVersion.CODE && update.build != AstraConfig.prefs().getInt("updateSkipped", 0)) {
                AstraPrompts.add("update", () -> show(LaunchActivity.instance, update, true));
            }
        });
    }

    private static File file(int build) {
        return new File(new File(ApplicationLoader.applicationContext.getCacheDir(), "updates"), "AstraGram-" + build + ".apk");
    }

    /** The app was closed on the way from "Allow installing" to "Install", as Android itself does with that switch. */
    private static boolean readyOffered;

    private static void offerReady() {
        int build = AstraConfig.prefs().getInt("updateReady", 0);
        if (build == 0 || readyOffered) {
            return;
        }
        if (build <= AstraVersion.CODE || !file(build).exists()) {
            file(build).delete();
            AstraConfig.prefs().edit().remove("updateReady").apply();
            return;
        }
        if (Build.VERSION.SDK_INT >= 26 && !ApplicationLoader.applicationContext.getPackageManager().canRequestPackageInstalls()) {
            return;
        }
        readyOffered = true;
        AstraPrompts.add("updateReady", () -> {
            AstraConfig.prefs().edit().remove("updateReady").apply();
            offerInstall(LaunchActivity.instance, file(build));
        });
    }

    private static void offerInstall(Activity activity, File file) {
        AstraUI.confirm(activity, "AstraGram", AstraStrings.t("Обновление загружено.", "The update is downloaded."), AstraStrings.t("Установить", "Install"), false, () -> launch(activity, file));
    }

    private static boolean whatsNewAsked;

    /**
     * After an update, once: what changed in this version. A fresh install shows nothing. The version counts as seen only
     * once its notes were shown or there are none, so a launch without a network tries again.
     */
    static void checkWhatsNew() {
        int seen = AstraConfig.prefs().getInt("whatsNewSeen", 0);
        if (seen == 0) {
            // Versions up to 1.0.134 did not note this: there Android itself knows whether it is an update.
            if (isUpdated()) {
                seen = AstraVersion.CODE - 1;
            } else {
                sawWhatsNew();
            }
        }
        if (seen == 0 || seen >= AstraVersion.CODE || whatsNewAsked) {
            return;
        }
        whatsNewAsked = true;
        fetch((update, failed) -> {
            if (failed) {
                whatsNewAsked = false;
                return;
            }
            // The file tells of the newest version only.
            String changes = update == null || update.build != AstraVersion.CODE ? "" : changes(update.notes);
            if (changes.isEmpty()) {
                sawWhatsNew();
                return;
            }
            AstraPrompts.add("whatsNew", () -> {
                Activity activity = LaunchActivity.instance;
                sawWhatsNew();
                new AlertDialog.Builder(activity)
                    .setTitle(AstraStrings.t("Что нового", "What's New") + "\n" + update.version)
                    .setMessage(changes)
                    .setPositiveButton("OK", null)
                    .setNegativeButton(AstraStrings.t("Канал новостей", "News Channel"), (dialog, which) -> org.telegram.messenger.browser.Browser.openUrl(activity, AstraLinks.NEWS_CHANNEL))
                    .show();
            });
        });
    }

    private static boolean isUpdated() {
        try {
            android.content.Context context = org.telegram.messenger.ApplicationLoader.applicationContext;
            android.content.pm.PackageInfo info = context.getPackageManager().getPackageInfo(context.getPackageName(), 0);
            return info.lastUpdateTime - info.firstInstallTime > 60000;
        } catch (Exception e) {
            return false;
        }
    }

    private static void sawWhatsNew() {
        AstraConfig.prefs().edit().putInt("whatsNewSeen", AstraVersion.CODE).apply();
    }

    /** The first lines of the notes, up to a heading. */
    private static String changes(String notes) {
        StringBuilder result = new StringBuilder();
        int count = 0;
        for (String line : notes.split("\n")) {
            String text = line.trim();
            if (text.startsWith("#") || count == 12) {
                break;
            }
            if (!text.isEmpty()) {
                result.append(count++ == 0 ? "" : "\n").append(text);
            }
        }
        return result.toString();
    }

    static void checkNow(BaseFragment fragment) {
        AlertDialog spinner = AstraUI.spinner(fragment);
        fetch((update, failed) -> {
            AstraUI.hide(spinner);
            if (update != null && update.build > AstraVersion.CODE) {
                show(fragment.getParentActivity(), update, false);
            } else {
                AstraUI.toast(fragment, failed
                    ? AstraStrings.t("Не удалось проверить обновления. Проверьте подключение к интернету.", "Could not check for updates. Check your connection.")
                    : AstraStrings.t("У вас последняя версия AstraGram", "You have the latest AstraGram"));
            }
        });
    }

    private static void show(Activity activity, Update update, boolean allowSkip) {
        if (activity == null || activity.isFinishing()) {
            return;
        }
        String text = AstraStrings.t("Версия ", "Version ") + update.version + AstraStrings.t(". Данные и вход сохранятся.", ". Your data and login are kept.");
        if (!update.notes.isEmpty()) {
            text += "\n\n" + update.notes;
        }
        AlertDialog.Builder builder = new AlertDialog.Builder(activity)
            .setTitle(AstraStrings.t("Доступно обновление AstraGram", "AstraGram Update Available"))
            .setMessage(text)
            .setPositiveButton(AstraStrings.t("Обновить", "Update"), (d, which) -> download(activity, update))
            .setNegativeButton(AstraStrings.t("Позже", "Later"), null);
        if (allowSkip) {
            builder.setNeutralButton(AstraStrings.t("Пропустить", "Skip"), (d, which) -> AstraConfig.prefs().edit().putInt("updateSkipped", update.build).apply());
        }
        builder.show();
    }

    private static void download(Activity activity, Update update) {
        if (downloading) {
            return;
        }
        File target = file(update.build);
        if (target.exists()) { // it gets this name only when it is complete
            install(activity, target, update.build);
            return;
        }
        downloading = true;
        File folder = target.getParentFile();
        File[] old = folder.listFiles();
        if (old != null) {
            for (File file : old) {
                file.delete();
            }
        }
        folder.mkdirs();
        AlertDialog progress = new AlertDialog(activity, AlertDialog.ALERT_TYPE_LOADING);
        progress.setMessage(AstraStrings.t("Загрузка…", "Downloading…"));
        progress.show();
        AstraHttp.download(update.url, target,
            (loaded, total) -> progress.setProgress(total > 0 ? (int) (loaded * 100 / total) : 0),
            file -> {
                downloading = false;
                try {
                    progress.dismiss();
                } catch (Exception e) {
                    FileLog.e(e);
                }
                if (file == null) {
                    AstraUI.toast(AstraStrings.t("Обновление не загрузилось. Попробуйте ещё раз.", "The update did not download. Try again."));
                } else {
                    install(activity, file, update.build);
                }
            });
    }

    private static void install(Activity activity, File file, int build) {
        try {
            if (Build.VERSION.SDK_INT >= 26 && !activity.getPackageManager().canRequestPackageInstalls()) {
                AstraConfig.prefs().edit().putInt("updateReady", build).apply();
                readyOffered = true; // below, unless the app is closed by then
                AstraUI.confirm(activity, AstraStrings.t("Разрешите установку", "Allow Installing"),
                    AstraStrings.t("Включите для AstraGram «Разрешить установку из этого источника», вернитесь и нажмите «Установить».", "Turn on Allow from This Source for AstraGram, come back and tap Install."),
                    AstraStrings.t("Открыть", "Open"), false, () -> {
                        activity.startActivity(new Intent(Settings.ACTION_MANAGE_UNKNOWN_APP_SOURCES, Uri.parse("package:" + activity.getPackageName())));
                        offerInstall(activity, file);
                    });
                return;
            }
            launch(activity, file);
        } catch (Exception e) {
            FileLog.e(e);
        }
    }

    private static void launch(Activity activity, File file) {
        try {
            Uri uri = FileProvider.getUriForFile(activity, ApplicationLoader.getApplicationId() + ".provider", file);
            activity.startActivity(new Intent(Intent.ACTION_VIEW).setDataAndType(uri, "application/vnd.android.package-archive")
                .addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION));
        } catch (Exception e) {
            FileLog.e(e);
            AstraUI.toast(AstraStrings.t("Не удалось открыть установщик. Попробуйте ещё раз.", "Could not open the installer. Try again."));
        }
    }
}
