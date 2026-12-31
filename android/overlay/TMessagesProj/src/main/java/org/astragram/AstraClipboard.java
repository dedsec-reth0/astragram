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

/** Copying, with the clipboard's protection: what was copied here clears itself after a minute, and the system does not preview it. */
public class AstraClipboard {
    private static final long LIFETIME = 60000;
    /** An extra of the clips made here: when they expire. Another app's clip has none, so it is never cleared. */
    private static final String EXPIRES = "org.astragram.expires";
    private static Runnable clear;
    // Android 6 has no extras; there the text tells whose clip it is.
    private static String lastText;
    private static long lastExpires;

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
            ClipData clip = ClipData.newPlainText("label", AstraDoubleBottom.visible(text));
            set(manager, clip);
            return true;
        } catch (Throwable e) {
            FileLog.e(e);
            return false;
        }
    }

    /** In place of {@code setPrimaryClip}. */
    public static void set(ClipboardManager manager, ClipData clip) {
        protect(clip);
        manager.setPrimaryClip(clip);
        scheduleClear(manager);
    }

    public static void protect(ClipData clip) {
        if (clip == null || !AstraConfig.clipboardLocalOnly && !AstraConfig.clipboardExpire) {
            return;
        }
        long expires = AstraConfig.clipboardExpire ? System.currentTimeMillis() + LIFETIME : 0;
        if (Build.VERSION.SDK_INT < 24) {
            lastText = text(clip);
            lastExpires = expires;
            return;
        }
        PersistableBundle extras = new PersistableBundle();
        if (AstraConfig.clipboardLocalOnly) {
            extras.putBoolean(Build.VERSION.SDK_INT >= 33 ? ClipDescription.EXTRA_IS_SENSITIVE : "android.content.extra.IS_SENSITIVE", true);
        }
        if (expires != 0) {
            extras.putLong(EXPIRES, expires);
        }
        clip.getDescription().setExtras(extras);
    }

    private static String text(ClipData clip) {
        CharSequence text = clip == null || clip.getItemCount() == 0 ? null : clip.getItemAt(0).getText();
        return text == null ? null : text.toString();
    }

    public static void scheduleClear(ClipboardManager manager) {
        checkIn(LIFETIME, 5);
    }

    private static void checkIn(long delay, int attempts) {
        AndroidUtilities.runOnUIThread(() -> {
            if (clear != null) {
                AndroidUtilities.cancelRunOnUIThread(clear);
                clear = null;
            }
            if (AstraConfig.clipboardExpire) {
                AndroidUtilities.runOnUIThread(clear = () -> check(attempts), delay);
            }
        });
    }

    /** The app is in use again: what expired meanwhile is cleared now. */
    static void onResume() {
        checkIn(500, 5);
    }

    /** When the current clip expires, 0 if it is not from here, -1 if Android does not tell. */
    private static long expires(ClipboardManager manager) {
        ClipDescription description = manager.getPrimaryClipDescription();
        if (description == null) {
            return -1;
        }
        if (Build.VERSION.SDK_INT < 24) {
            return lastText != null && lastText.equals(text(manager.getPrimaryClip())) ? lastExpires : 0;
        }
        PersistableBundle extras = description.getExtras();
        return extras == null ? 0 : extras.getLong(EXPIRES);
    }

    private static void check(int attempts) {
        clear = null;
        if (!AstraConfig.clipboardExpire) {
            return;
        }
        try {
            ClipboardManager manager = (ClipboardManager) ApplicationLoader.applicationContext.getSystemService(Context.CLIPBOARD_SERVICE);
            long expires = expires(manager);
            if (expires < 0) {
                // Only the app in use may look at the clipboard, and right after a return it is not yet: ask again.
                // In the background this ends here, and onResume goes on.
                if (attempts > 0 && !ApplicationLoader.mainInterfacePaused) {
                    checkIn(1000, attempts - 1);
                }
                return;
            }
            if (expires == 0) {
                return;
            }
            long left = expires - System.currentTimeMillis();
            if (left > 0) {
                checkIn(Math.min(left, LIFETIME), 5);
            } else if (Build.VERSION.SDK_INT >= 28) {
                manager.clearPrimaryClip();
            } else {
                manager.setPrimaryClip(ClipData.newPlainText("", ""));
            }
        } catch (Throwable e) {
            FileLog.e(e);
        }
    }
}
