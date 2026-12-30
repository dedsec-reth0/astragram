package org.astragram;

import android.content.ClipData;
import android.content.ClipDescription;
import android.content.ClipboardManager;
import android.content.Context;
import android.os.Build;
import android.os.PersistableBundle;

import org.telegram.messenger.AndroidUtilities;
import org.telegram.messenger.ApplicationLoader;
import org.telegram.messenger.FileLog;

/** Copying, with the clipboard's protection: text clears itself after two minutes, and the system does not preview it. */
public class AstraClipboard {
    private static final long LIFETIME = 120000;
    private static Runnable clear;

    static String read() {
        try {
            ClipboardManager manager = (ClipboardManager) ApplicationLoader.applicationContext.getSystemService(Context.CLIPBOARD_SERVICE);
            ClipData clip = manager.getPrimaryClip();
            return clip == null || clip.getItemCount() == 0 ? null : String.valueOf(clip.getItemAt(0).coerceToText(ApplicationLoader.applicationContext));
        } catch (Throwable e) {
            FileLog.e(e);
            return null;
        }
    }

    public static boolean copy(CharSequence text) {
        try {
            ClipboardManager manager = (ClipboardManager) ApplicationLoader.applicationContext.getSystemService(Context.CLIPBOARD_SERVICE);
            ClipData clip = ClipData.newPlainText("label", text);
            protect(clip);
            manager.setPrimaryClip(clip);
            scheduleClear(manager);
            return true;
        } catch (Throwable e) {
            FileLog.e(e);
            return false;
        }
    }

    public static void protect(ClipData clip) {
        if (!AstraConfig.clipboardLocalOnly) {
            return;
        }
        PersistableBundle extras = new PersistableBundle();
        extras.putBoolean(Build.VERSION.SDK_INT >= 33 ? ClipDescription.EXTRA_IS_SENSITIVE : "android.content.extra.IS_SENSITIVE", true);
        clip.getDescription().setExtras(extras);
    }

    public static void scheduleClear(ClipboardManager manager) {
        if (clear != null) {
            AndroidUtilities.cancelRunOnUIThread(clear);
            clear = null;
        }
        if (!AstraConfig.clipboardExpire) {
            return;
        }
        final boolean[] changed = {false};
        final ClipboardManager.OnPrimaryClipChangedListener listener = () -> changed[0] = true;
        AndroidUtilities.runOnUIThread(() -> manager.addPrimaryClipChangedListener(listener), 500);
        clear = () -> {
            manager.removePrimaryClipChangedListener(listener);
            clear = null;
            // Something else was copied since: it is not ours to remove.
            if (changed[0]) {
                return;
            }
            try {
                if (Build.VERSION.SDK_INT >= 28) {
                    manager.clearPrimaryClip();
                } else {
                    manager.setPrimaryClip(ClipData.newPlainText("", ""));
                }
            } catch (Throwable e) {
                FileLog.e(e);
            }
        };
        AndroidUtilities.runOnUIThread(clear, LIFETIME);
    }
}
