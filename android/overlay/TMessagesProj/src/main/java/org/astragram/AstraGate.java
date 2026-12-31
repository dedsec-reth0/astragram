package org.astragram;

import android.app.Activity;
import android.app.Dialog;
import android.content.Context;
import android.util.TypedValue;
import android.view.Gravity;
import android.view.View;
import android.view.Window;
import android.widget.FrameLayout;
import android.widget.ImageView;
import android.widget.LinearLayout;
import android.widget.TextView;

import org.json.JSONArray;
import org.json.JSONObject;
import org.telegram.messenger.AndroidUtilities;
import org.telegram.messenger.R;
import org.telegram.messenger.UserConfig;
import org.telegram.messenger.browser.Browser;
import org.telegram.ui.ActionBar.Theme;
import org.telegram.ui.Components.LayoutHelper;
import org.telegram.ui.LaunchActivity;

import java.nio.charset.StandardCharsets;
import java.security.MessageDigest;

/**
 * The closing of AstraGram, set by the owner on the admin's site; the iPhone's AstraGate.swift works the same way. While it
 * is on, a screen covers the app for everyone but the owner's accounts.
 *
 * Only a clear "blocked" closes: no network, an error or an answer that makes no sense leave things as they were. The server
 * names whom the app stays open for as SHA-256 of "astragram-gate:<id>", and the comparison is made here, so the request
 * says nothing about the person. With no account logged in the screen stays away, or the owner could not log in.
 */
public class AstraGate extends Dialog {
    // Fixed on purpose: not the bot's address from the settings. Only the made-up account of the emulator asks another one.
    static String address = "https://astragram-streak-bot.dedsec-reth0.workers.dev/api/status";
    private static final String TELEGRAM = "https://telegram.org/android";
    private static final String KEY = "gateClosing";

    private static AstraGate shown;
    private static Activity shownIn;
    private static String shownText;
    private static long lastRefresh;
    /** An app that stays open learns of the closing too. */
    private static final Runnable timer = () -> {
        if (!org.telegram.messenger.ApplicationLoader.mainInterfacePaused) {
            check();
        }
    };

    /** From LaunchActivity.onResume, and after an account logs in or is switched. Main thread. */
    public static void check() {
        AndroidUtilities.cancelRunOnUIThread(timer);
        AndroidUtilities.runOnUIThread(timer, 15 * 60 * 1000L);
        update();
        long now = System.currentTimeMillis();
        // A closed app asks every time, so it opens as soon as it may.
        if (closing() == null && Math.abs(now - lastRefresh) < 30 * 1000L) {
            return;
        }
        lastRefresh = now;
        AstraHttp.get(address, null, (code, body) -> {
            if (code != 200) {
                return;
            }
            try {
                JSONObject object = new JSONObject(body);
                if (!(object.opt("blocked") instanceof Boolean)) {
                    return;
                }
                if (object.getBoolean("blocked")) {
                    JSONArray allow = object.optJSONArray("allow");
                    // Without the list the owner would be shut out too: such an answer is not taken.
                    if (allow == null || allow.length() == 0) {
                        return;
                    }
                    AstraConfig.prefs().edit().putString(KEY, object.toString()).apply();
                } else {
                    AstraConfig.prefs().edit().remove(KEY).apply();
                }
            } catch (Throwable e) {
                return;
            }
            update();
        });
    }

    private static JSONObject closing() {
        String value = AstraConfig.prefs().getString(KEY, null);
        try {
            return value == null ? null : new JSONObject(value);
        } catch (Throwable e) {
            return null;
        }
    }

    /** Whether the app is closed for the accounts logged in here. */
    public static boolean isClosed() {
        JSONObject closing = closing();
        JSONArray allow = closing == null ? null : closing.optJSONArray("allow");
        if (allow == null) {
            return false;
        }
        boolean loggedIn = false;
        for (int account = 0; account < UserConfig.MAX_ACCOUNT_COUNT; account++) {
            UserConfig config = UserConfig.getInstance(account);
            if (!config.isClientActivated()) {
                continue;
            }
            loggedIn = true;
            String hash = sha256("astragram-gate:" + config.getClientUserId());
            for (int i = 0; i < allow.length(); i++) {
                if (hash.equals(allow.optString(i))) {
                    return false;
                }
            }
        }
        return loggedIn;
    }

    private static String sha256(String value) {
        try {
            StringBuilder result = new StringBuilder();
            for (byte b : MessageDigest.getInstance("SHA-256").digest(value.getBytes(StandardCharsets.UTF_8))) {
                result.append(String.format(java.util.Locale.US, "%02x", b & 0xff));
            }
            return result.toString();
        } catch (Exception e) {
            return "";
        }
    }

    private static void update() {
        Activity activity = LaunchActivity.instance;
        boolean closed = isClosed();
        String text = AstraConfig.prefs().getString(KEY, "");
        if (shown != null && (!closed || shownIn != activity || !shown.isShowing() || !text.equals(shownText))) {
            try {
                shown.dismiss();
            } catch (Throwable ignore) {
            }
            shown = null;
            shownIn = null;
        }
        if (!closed || shown != null || activity == null || activity.isFinishing() || activity.isDestroyed()) {
            return;
        }
        AndroidUtilities.hideKeyboard(activity.getCurrentFocus());
        shown = new AstraGate(activity, closing());
        shownIn = activity;
        shownText = text;
        shown.show();
    }

    private AstraGate(Context context, JSONObject closing) {
        super(context, R.style.TransparentDialog);
        setCancelable(false);
        LinearLayout layout = new LinearLayout(context);
        layout.setOrientation(LinearLayout.VERTICAL);
        layout.setGravity(Gravity.CENTER_HORIZONTAL);
        layout.setBackgroundColor(Theme.getColor(Theme.key_windowBackgroundWhite));
        layout.setPadding(AndroidUtilities.dp(16), AndroidUtilities.statusBarHeight, AndroidUtilities.dp(16), AndroidUtilities.dp(16) + AndroidUtilities.navigationBarHeight);
        layout.addView(new View(context), LayoutHelper.createLinear(0, 0, 1f));
        ImageView icon = new ImageView(context);
        icon.setImageResource(R.drawable.astra_icon);
        icon.setOutlineProvider(new android.view.ViewOutlineProvider() {
            @Override
            public void getOutline(View view, android.graphics.Outline outline) {
                outline.setOval(0, 0, view.getWidth(), view.getHeight());
            }
        });
        icon.setClipToOutline(true);
        int size = context.getResources().getConfiguration().orientation == android.content.res.Configuration.ORIENTATION_LANDSCAPE ? 72 : 120;
        layout.addView(icon, LayoutHelper.createLinear(size, size));
        TextView title = text(context, 26, Theme.key_windowBackgroundWhiteBlackText, AstraStrings.t("AstraGram закрыт", "AstraGram Is Closed"));
        title.setTypeface(AndroidUtilities.bold());
        layout.addView(title, LayoutHelper.createLinear(LayoutHelper.MATCH_PARENT, LayoutHelper.WRAP_CONTENT, 16, 24, 16, 0));
        String message = closing.optString(AstraStrings.ru() ? "message" : "messageEn", "");
        if (message.isEmpty()) {
            message = AstraStrings.t("Ваш аккаунт и переписка на месте: войдите в обычный Telegram.", "Your account and chats are safe: sign in to the regular Telegram app.");
        }
        layout.addView(text(context, 16, Theme.key_windowBackgroundWhiteGrayText, message), LayoutHelper.createLinear(LayoutHelper.MATCH_PARENT, LayoutHelper.WRAP_CONTENT, 16, 12, 16, 0));
        layout.addView(new View(context), LayoutHelper.createLinear(0, 0, 1f));
        TextView button = text(context, 16, Theme.key_featuredStickers_buttonText, AstraStrings.t("Скачать Telegram", "Get Telegram"));
        button.setTypeface(AndroidUtilities.bold());
        button.setBackground(Theme.AdaptiveRipple.filledRect(Theme.getColor(Theme.key_featuredStickers_addButton), 12));
        button.setOnClickListener(v -> Browser.openUrlInSystemBrowser(context, TELEGRAM));
        layout.addView(button, LayoutHelper.createLinear(LayoutHelper.MATCH_PARENT, 50));
        String url = closing.optString("url", "");
        if (url.startsWith("https://")) {
            TextView news = text(context, 16, Theme.key_windowBackgroundWhiteBlueText, AstraStrings.t("Новости AstraGram", "AstraGram News"));
            news.setOnClickListener(v -> Browser.openUrlInSystemBrowser(context, url));
            layout.addView(news, LayoutHelper.createLinear(LayoutHelper.MATCH_PARENT, 44, 0, 6, 0, 0));
        }
        // A turned phone is too low for all of it.
        android.widget.ScrollView scroll = new android.widget.ScrollView(context);
        scroll.setFillViewport(true);
        scroll.setBackgroundColor(Theme.getColor(Theme.key_windowBackgroundWhite));
        scroll.addView(layout, new FrameLayout.LayoutParams(FrameLayout.LayoutParams.MATCH_PARENT, FrameLayout.LayoutParams.WRAP_CONTENT));
        setContentView(scroll, new FrameLayout.LayoutParams(FrameLayout.LayoutParams.MATCH_PARENT, FrameLayout.LayoutParams.MATCH_PARENT));
        Window window = getWindow();
        if (window != null) {
            AstraUI.fillScreen(window);
            window.setLayout(FrameLayout.LayoutParams.MATCH_PARENT, FrameLayout.LayoutParams.MATCH_PARENT);
            window.clearFlags(android.view.WindowManager.LayoutParams.FLAG_DIM_BEHIND);
            window.addFlags(android.view.WindowManager.LayoutParams.FLAG_DRAWS_SYSTEM_BAR_BACKGROUNDS | android.view.WindowManager.LayoutParams.FLAG_LAYOUT_IN_SCREEN | android.view.WindowManager.LayoutParams.FLAG_LAYOUT_INSET_DECOR);
            int color = Theme.getColor(Theme.key_windowBackgroundWhite);
            window.setStatusBarColor(color);
            window.setNavigationBarColor(color);
            boolean light = AndroidUtilities.computePerceivedBrightness(color) > .72f;
            AndroidUtilities.setLightStatusBar(this, light);
            AndroidUtilities.setLightNavigationBar(this, light);
            window.setBackgroundDrawable(new android.graphics.drawable.ColorDrawable(Theme.getColor(Theme.key_windowBackgroundWhite)));
        }
    }

    private static TextView text(Context context, int size, int color, CharSequence value) {
        TextView view = new TextView(context);
        view.setTextSize(TypedValue.COMPLEX_UNIT_DIP, size);
        view.setTextColor(Theme.getColor(color));
        view.setGravity(Gravity.CENTER);
        view.setLineSpacing(AndroidUtilities.dp(2), 1);
        view.setText(value);
        return view;
    }
}
