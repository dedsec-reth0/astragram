package org.astragram;

import android.app.Activity;
import android.app.Dialog;
import android.content.Context;
import android.text.SpannableStringBuilder;
import android.util.TypedValue;
import android.view.Gravity;
import android.view.View;
import android.view.Window;
import android.widget.FrameLayout;
import android.widget.ImageView;
import android.widget.LinearLayout;
import android.widget.TextView;

import org.telegram.messenger.AndroidUtilities;
import org.telegram.messenger.MessagesController;
import org.telegram.messenger.R;
import org.telegram.messenger.UserConfig;
import org.telegram.messenger.browser.Browser;
import org.telegram.tgnet.TLRPC;
import org.telegram.ui.ActionBar.Theme;
import org.telegram.ui.Components.LayoutHelper;
import org.telegram.ui.Components.RLottieImageView;
import org.telegram.ui.Components.RadialProgressView;
import org.telegram.ui.LaunchActivity;

/**
 * "Turn on the AstraGram bot": every account is asked once, at launch and on a return to the app until it answers.
 * Nothing is sent to AstraGram's server for an account before it said yes here.
 */
class AstraBotGate extends Dialog {
    private static AstraBotGate shown;
    /** In this run of the app: one question at a launch is enough. */
    static boolean wasShown;

    static boolean isDone(long userId) {
        return AstraBot.prefs().getBoolean("gate" + userId, false);
    }

    static boolean isOpen() {
        return shown != null && shown.isShowing();
    }

    static void done(long userId) {
        AstraBot.prefs().edit().putBoolean("gate" + userId, true).remove("declined" + userId).apply();
    }

    static boolean isDeclined(long userId) {
        return AstraBot.prefs().getBoolean("declined" + userId, false);
    }

    static void decline(long userId) {
        AstraBot.prefs().edit().putBoolean("gate" + userId, true).putBoolean("declined" + userId, true).apply();
    }

    static void askAgain(long userId) {
        AstraBot.prefs().edit().remove("gate" + userId).remove("declined" + userId).apply();
    }

    static void showIfNeeded(int account) {
        long user = AstraBot.userId(account);
        Activity activity = LaunchActivity.instance;
        if (user == 0 || !UserConfig.getInstance(account).isClientActivated() || !AstraBot.isAvailable() || AstraBot.isTest(account) || isDone(user)
            || activity == null || activity.isFinishing() || shown != null && shown.isShowing()) {
            return;
        }
        if (AstraBot.isLinked(account)) {
            done(user);
            return;
        }
        if (AstraPrompts.isLocked()) {
            AstraPrompts.add("bot", () -> showIfNeeded(UserConfig.selectedAccount));
            return;
        }
        shown = new AstraBotGate(activity, account);
        shown.show();
        wasShown = true;
    }

    private final int account;
    private final TextView button;
    private final TextView status;
    private final TextView later;
    private final RadialProgressView progress;
    private boolean working;

    private AstraBotGate(Context context, int account) {
        super(context, R.style.TransparentDialog);
        this.account = account;
        setCancelable(false);
        LinearLayout layout = new LinearLayout(context);
        layout.setOrientation(LinearLayout.VERTICAL);
        layout.setGravity(Gravity.CENTER_HORIZONTAL);
        layout.setBackgroundColor(Theme.getColor(Theme.key_windowBackgroundWhite));
        layout.setPadding(AndroidUtilities.dp(16), AndroidUtilities.statusBarHeight, AndroidUtilities.dp(16), AndroidUtilities.dp(16) + AndroidUtilities.navigationBarHeight);
        layout.addView(new View(context), LayoutHelper.createLinear(0, 0, 1f));
        RLottieImageView icon = new RLottieImageView(context);
        icon.setScaleType(ImageView.ScaleType.CENTER);
        icon.setAutoRepeat(true);
        icon.setAnimation(R.raw.astra_hand_wave, 120, 120);
        icon.playAnimation();
        layout.addView(icon, LayoutHelper.createLinear(120, 120));
        TextView title = text(context, 26, Theme.key_windowBackgroundWhiteBlackText, AstraStrings.t("Включите бота AstraGram", "Turn On the AstraGram Bot"));
        title.setTypeface(AndroidUtilities.bold());
        layout.addView(title, LayoutHelper.createLinear(LayoutHelper.MATCH_PARENT, LayoutHelper.WRAP_CONTENT, 16, 24, 16, 0));
        String bot = "@" + AstraBot.username();
        layout.addView(text(context, 16, Theme.key_windowBackgroundWhiteGrayText, AstraStrings.t(
            "Через " + bot + " приходят новости и обновления AstraGram, на нём работают огоньки и подарки. Нажмите «Включить» — бот запустится сам.",
            bot + " brings AstraGram news and updates, and streaks and gifts run on it. Tap Turn On and the bot starts by itself.")),
            LayoutHelper.createLinear(LayoutHelper.MATCH_PARENT, LayoutHelper.WRAP_CONTENT, 16, 12, 16, 0));
        layout.addView(new View(context), LayoutHelper.createLinear(0, 0, 1f));
        status = text(context, 14, Theme.key_text_RedRegular, "");
        status.setVisibility(View.GONE);
        layout.addView(status, LayoutHelper.createLinear(LayoutHelper.MATCH_PARENT, LayoutHelper.WRAP_CONTENT, 16, 0, 16, 12));
        SpannableStringBuilder policy = new SpannableStringBuilder(AstraStrings.t("Бот сохранит ваш Telegram ID, имя и username. Нажимая «Включить», вы принимаете ", "The bot will keep your Telegram ID, name and username. By tapping Turn On you accept the "));
        int start = policy.length();
        policy.append(AstraStrings.t("политику конфиденциальности", "privacy policy"));
        policy.setSpan(new android.text.style.ForegroundColorSpan(Theme.getColor(Theme.key_windowBackgroundWhiteLinkText)), start, policy.length(), 0);
        policy.append(".");
        TextView policyView = text(context, 13, Theme.key_windowBackgroundWhiteGrayText, policy);
        policyView.setOnClickListener(v -> Browser.openUrlInSystemBrowser(context, AstraPrivacyPage.URL));
        layout.addView(policyView, LayoutHelper.createLinear(LayoutHelper.MATCH_PARENT, LayoutHelper.WRAP_CONTENT, 16, 0, 16, 14));
        FrameLayout box = new FrameLayout(context);
        button = text(context, 16, Theme.key_featuredStickers_buttonText, AstraStrings.t("Включить", "Turn On"));
        button.setTypeface(AndroidUtilities.bold());
        button.setBackground(Theme.AdaptiveRipple.filledRect(Theme.getColor(Theme.key_featuredStickers_addButton), 12));
        button.setOnClickListener(v -> turnOn());
        box.addView(button, LayoutHelper.createFrame(LayoutHelper.MATCH_PARENT, LayoutHelper.MATCH_PARENT));
        progress = new RadialProgressView(context);
        progress.setSize(AndroidUtilities.dp(22));
        progress.setProgressColor(Theme.getColor(Theme.key_featuredStickers_buttonText));
        progress.setVisibility(View.GONE);
        box.addView(progress, LayoutHelper.createFrame(24, 24, Gravity.CENTER));
        layout.addView(box, LayoutHelper.createLinear(LayoutHelper.MATCH_PARENT, 50));
        later = link(context, layout, AstraStrings.t("Позже", "Later"), this::dismiss);
        later.setVisibility(View.GONE);
        link(context, layout, AstraStrings.t("Не подключать", "Don't Connect"), this::refuse);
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
            boolean light = AndroidUtilities.computePerceivedBrightness(Theme.getColor(Theme.key_windowBackgroundWhite)) > .72f;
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

    private static TextView link(Context context, LinearLayout layout, String title, Runnable action) {
        TextView view = text(context, 16, Theme.key_windowBackgroundWhiteBlueText, title);
        view.setOnClickListener(v -> action.run());
        layout.addView(view, LayoutHelper.createLinear(LayoutHelper.MATCH_PARENT, 44, 0, 6, 0, 0));
        return view;
    }

    private void refuse() {
        if (working) {
            return;
        }
        long user = AstraBot.userId(account);
        decline(user);
        // Another account of this device stays connected; with none the app keeps off the server altogether.
        if (AstraBot.anotherLinked(user)) {
            AstraBot.unlink(user);
        } else {
            AstraBot.unlinkAll();
            AstraConfig.set("serverConnection", false);
        }
        dismiss();
    }

    private void setWorking(boolean value) {
        working = value;
        progress.setVisibility(value ? View.VISIBLE : View.GONE);
        button.setTextColor(value ? 0 : Theme.getColor(Theme.key_featuredStickers_buttonText));
    }

    private void turnOn() {
        if (working) {
            return;
        }
        setWorking(true);
        status.setVisibility(View.GONE);
        AstraBot.findBot(account, bot -> {
            if (bot == null) {
                setWorking(false);
                button.setText(AstraStrings.t("Повторить", "Try Again"));
                status.setText(AstraStrings.t("Не получилось найти бота. Проверьте интернет и попробуйте ещё раз.", "Could not reach the bot. Check the connection and try again."));
                status.setVisibility(View.VISIBLE);
                later.setVisibility(View.VISIBLE);
                return;
            }
            start(bot);
            done(AstraBot.userId(account));
            AstraBot.register(account);
            setWorking(false);
            button.setText(AstraStrings.t("Готово ✓", "Done ✓"));
            button.setBackground(Theme.AdaptiveRipple.filledRect(Theme.getColor(Theme.key_color_green), 12));
            AndroidUtilities.runOnUIThread(this::dismiss, 800);
        });
    }

    private void start(TLRPC.User bot) {
        MessagesController controller = MessagesController.getInstance(account);
        // A bot the account once blocked could not get /start.
        controller.unblockPeer(bot.id, () -> controller.sendBotStart(bot, null));
    }

    @Override
    public void dismiss() {
        shown = null;
        try {
            super.dismiss();
        } catch (Exception ignore) {
        }
    }
}
