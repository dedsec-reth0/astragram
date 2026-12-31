package org.astragram;

import android.annotation.SuppressLint;
import android.content.Context;
import android.view.View;
import android.view.WindowManager;

import org.telegram.messenger.AndroidUtilities;
import org.telegram.messenger.ApplicationLoader;
import org.telegram.messenger.FileLog;
import org.telegram.messenger.FlagSecureReason;
import org.telegram.ui.LaunchActivity;

import java.lang.reflect.Field;
import java.util.ArrayList;
import java.util.Collection;
import java.util.Collections;
import java.util.List;
import java.util.Map;
import java.util.WeakHashMap;

/** Streamer mode: screenshots, recordings and casts show none of the app's windows, sheets and menus included. */
public class AstraStreamer {
    private static final int SECURE = WindowManager.LayoutParams.FLAG_SECURE;
    /** Root views of the windows that have the flag only because of this mode. */
    private static final Map<View, Boolean> ours = Collections.synchronizedMap(new WeakHashMap<>());
    private static boolean on;
    private static boolean watching;

    static void start() {
        AstraConfig.addListener(AstraStreamer::changed);
        if (AstraConfig.streamerMode) {
            on = true;
            watch();
        }
    }

    private static void changed() {
        if (on == AstraConfig.streamerMode) {
            return;
        }
        on = AstraConfig.streamerMode;
        if (on) {
            watch();
        }
        if (LaunchActivity.instance != null) {
            LaunchActivity.instance.invalidateFlagSecure();
        }
        shown();
    }

    /** A window was shown or its flag was changed. Needed only where {@link #watch()} does not work or Telegram clears the flag itself. */
    public static void shown() {
        if (!AstraConfig.streamerMode && ours.isEmpty()) {
            return;
        }
        List<View> roots = AndroidUtilities.allGlobalViews();
        if (roots == null) {
            return;
        }
        WindowManager manager = (WindowManager) ApplicationLoader.applicationContext.getSystemService(Context.WINDOW_SERVICE);
        for (View root : roots) {
            try {
                if (apply(root)) {
                    manager.updateViewLayout(root, root.getLayoutParams());
                }
            } catch (Throwable e) {
                FileLog.e(e);
            }
        }
    }

    private static boolean apply(View root) {
        if (root == null || !(root.getLayoutParams() instanceof WindowManager.LayoutParams)) {
            return false;
        }
        WindowManager.LayoutParams params = (WindowManager.LayoutParams) root.getLayoutParams();
        boolean secure = (params.flags & SECURE) != 0;
        if (AstraConfig.streamerMode) {
            if (secure) {
                return false;
            }
            params.flags |= SECURE;
            ours.put(root, true);
            return true;
        }
        if (ours.remove(root) == null || !secure || FlagSecureReason.isSecuredNow(root)) {
            return false;
        }
        params.flags &= ~SECURE;
        return true;
    }

    /** The system's list of the app's windows. A window joins it before it is drawn, whoever opens it. */
    private static class Windows extends ArrayList<View> {
        Windows(Collection<View> views) {
            super(views);
        }

        @Override
        public boolean add(View view) {
            try {
                if (AstraConfig.streamerMode || !ours.isEmpty()) {
                    apply(view);
                }
            } catch (Throwable e) {
                FileLog.e(e);
            }
            return super.add(view);
        }
    }

    @SuppressLint({"PrivateApi", "DiscouragedPrivateApi", "SoonBlockedPrivateApi"})
    @SuppressWarnings("unchecked")
    private static void watch() {
        if (watching) {
            return;
        }
        watching = true;
        try {
            Class<?> type = Class.forName("android.view.WindowManagerGlobal");
            Object global = type.getMethod("getInstance").invoke(null);
            Field lock = type.getDeclaredField("mLock");
            Field views = type.getDeclaredField("mViews");
            lock.setAccessible(true);
            views.setAccessible(true);
            synchronized (lock.get(global)) {
                views.set(global, new Windows((ArrayList<View>) views.get(global)));
            }
        } catch (Throwable e) {
            FileLog.e(e);
        }
    }
}
