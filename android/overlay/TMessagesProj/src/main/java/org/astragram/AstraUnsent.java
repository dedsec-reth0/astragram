package org.astragram;

import android.content.Context;
import android.content.SharedPreferences;
import android.text.TextUtils;

import org.telegram.messenger.ApplicationLoader;
import org.telegram.messenger.DialogObject;
import org.telegram.messenger.SharedConfig;
import org.telegram.messenger.UserConfig;
import org.telegram.messenger.Utilities;
import org.telegram.ui.LaunchActivity;

import java.util.LinkedHashSet;
import java.util.Map;

/**
 * Messages that AstraGram holds back for a moment (a caption is being translated, a file is being loaded for a copy).
 * Telegram does not know of them yet, so if the app is closed meanwhile they are gone: the next launch says so.
 */
class AstraUnsent {
    private static final long LAUNCH = Utilities.random.nextLong();
    private static boolean told;

    private static SharedPreferences prefs() {
        return ApplicationLoader.applicationContext.getSharedPreferences("astra_unsent", Context.MODE_PRIVATE);
    }

    static String add(int account, long peer, int count) {
        String key = UserConfig.getInstance(account).getClientUserId() + "_" + peer + "_" + Utilities.random.nextLong();
        prefs().edit().putString(key, count + " " + LAUNCH).apply();
        return key;
    }

    static void done(String key) {
        if (key != null) {
            prefs().edit().remove(key).apply();
        }
    }

    /** Once in a launch, when the chosen account is on screen. */
    static void tell() {
        if (told || LaunchActivity.instance == null || LaunchActivity.instance.isFinishing() || SharedConfig.appLocked || AstraHiddenChats.isSecondActive()) {
            return;
        }
        told = true;
        int account = UserConfig.selectedAccount;
        String user = "" + UserConfig.getInstance(account).getClientUserId();
        int count = 0;
        LinkedHashSet<String> names = new LinkedHashSet<>();
        SharedPreferences.Editor editor = prefs().edit();
        for (Map.Entry<String, ?> entry : prefs().getAll().entrySet()) {
            String[] key = entry.getKey().split("_");
            String[] value = String.valueOf(entry.getValue()).split(" ");
            if (key.length != 3 || value.length != 2) {
                editor.remove(entry.getKey());
                continue;
            }
            if (!key[0].equals(user) || value[1].equals("" + LAUNCH)) {
                continue;
            }
            editor.remove(entry.getKey());
            count += Utilities.parseInt(value[0]);
            long peer = Utilities.parseLong(key[1]);
            String name = AstraHiddenChats.isHidden(account, peer) || AstraLock.isLocked(account, peer) ? null : DialogObject.getName(account, peer);
            if (!TextUtils.isEmpty(name)) {
                names.add(name);
            }
        }
        editor.apply();
        if (count == 0) {
            return;
        }
        String chats = names.isEmpty() ? "" : AstraStrings.t("\n\nЧаты: ", "\n\nChats: ") + TextUtils.join(", ", names);
        AstraUI.message(LaunchActivity.instance, AstraStrings.t("Не отправлено", "Not Sent"), AstraStrings.t(
            "Приложение закрылось раньше, чем сообщения ушли: они ждали перевода или файла. Сообщений: " + count + ". Отправьте их ещё раз.",
            "The app was closed before these messages left: they were waiting for a translation or a file. Messages: " + count + ". Please send them again.") + chats);
    }
}
