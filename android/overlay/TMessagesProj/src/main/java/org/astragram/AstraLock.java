package org.astragram;

import android.app.Activity;
import android.app.Dialog;
import android.app.KeyguardManager;
import android.content.Context;
import android.graphics.Canvas;
import android.graphics.PorterDuff;
import android.graphics.PorterDuffColorFilter;
import android.graphics.drawable.Drawable;
import android.graphics.drawable.GradientDrawable;
import android.os.Build;
import android.os.Bundle;
import android.util.TypedValue;
import android.view.Gravity;
import android.view.View;
import android.view.ViewGroup;
import android.view.Window;
import android.view.WindowManager;
import android.widget.FrameLayout;
import android.widget.ImageView;
import android.widget.LinearLayout;
import android.widget.TextView;

import androidx.annotation.NonNull;
import androidx.biometric.BiometricManager;
import androidx.biometric.BiometricPrompt;
import androidx.core.content.ContextCompat;
import androidx.fragment.app.FragmentActivity;

import org.telegram.messenger.AndroidUtilities;
import org.telegram.messenger.ApplicationLoader;
import org.telegram.messenger.DialogObject;
import org.telegram.messenger.FileLog;
import org.telegram.messenger.MediaController;
import org.telegram.messenger.MessageObject;
import org.telegram.messenger.R;
import org.telegram.messenger.SharedConfig;
import org.telegram.messenger.UserConfig;
import org.telegram.ui.ActionBar.BaseFragment;
import org.telegram.ui.ActionBar.INavigationLayout;
import org.telegram.ui.ActionBar.Theme;
import org.telegram.ui.ArticleViewer;
import org.telegram.ui.ChatActivity;
import org.telegram.ui.Components.BackgroundGradientDrawable;
import org.telegram.ui.Components.LayoutHelper;
import org.telegram.ui.Components.MediaActivity;
import org.telegram.ui.Components.RLottieImageView;
import org.telegram.ui.DialogsActivity;
import org.telegram.ui.LaunchActivity;
import org.telegram.ui.MainTabsActivity;
import org.telegram.ui.PhotoViewer;
import org.telegram.ui.ProfileActivity;
import org.telegram.ui.RightSlidingDialogContainer;
import org.telegram.ui.SecretMediaViewer;
import org.telegram.ui.Stories.recorder.StoryRecorder;
import org.telegram.ui.TopicsFragment;
import org.telegram.utils.wallpaper.drawable.MotionBackgroundDrawable;

import java.util.ArrayList;
import java.util.HashSet;

/**
 * The chats and the settings that open only for the owner of the phone: with a fingerprint, a face or the phone's own
 * code. What was opened stays open until the app leaves the screen.
 */
public class AstraLock {
    public interface Done {
        void run(boolean ok);
    }

    private static final HashSet<String> unlocked = new HashSet<>();
    private static boolean settingsUnlocked;
    /** What was open when the app left the screen: the one check of the owner that uncovers the app gives it back. */
    private static final HashSet<String> before = new HashSet<>();
    private static boolean settingsBefore;
    private static boolean listBefore;
    /** Where the question to the owner is open. */
    private static Activity authenticating;
    private static boolean closing;
    /** A window of its own: a photo, a story, a sheet or a menu of the chat lies above the app's. */
    private static Dialog cover;
    private static Activity coverOwner;

    /** The answer never comes when the screen that asked is destroyed. */
    private static boolean isAuthenticating() {
        if (authenticating != null && authenticating.isDestroyed()) {
            authenticating = null;
        }
        return authenticating != null;
    }

    static boolean isAvailable() {
        KeyguardManager manager = (KeyguardManager) ApplicationLoader.applicationContext.getSystemService(Context.KEYGUARD_SERVICE);
        return manager != null && manager.isDeviceSecure();
    }

    /** Without a screen lock on the phone there is nothing to ask for: `required` tells whether that is a refusal. */
    static void authenticate(String reason, boolean required, Done done) {
        Activity activity = LaunchActivity.instance;
        if (!isAvailable()) {
            done.run(!required);
            return;
        }
        if (isAuthenticating() || !(activity instanceof FragmentActivity) || activity.isDestroyed()) {
            done.run(false);
            return;
        }
        if (((FragmentActivity) activity).getSupportFragmentManager().isStateSaved()) {
            done.run(false); // in the background the question is never shown and no answer comes
            return;
        }
        authenticating = activity;
        try {
            BiometricPrompt prompt = new BiometricPrompt((FragmentActivity) activity, ContextCompat.getMainExecutor(activity), new BiometricPrompt.AuthenticationCallback() {
                @Override
                public void onAuthenticationError(int code, @NonNull CharSequence text) {
                    authenticating = null;
                    done.run(false);
                    check(false);
                }

                @Override
                public void onAuthenticationSucceeded(@NonNull BiometricPrompt.AuthenticationResult result) {
                    authenticating = null;
                    unlocked.addAll(before);
                    settingsUnlocked |= settingsBefore;
                    AstraHiddenChatsActivity.unlocked |= listBefore;
                    forgetBefore();
                    done.run(true);
                }
            });
            prompt.authenticate(new BiometricPrompt.PromptInfo.Builder()
                .setTitle("AstraGram")
                .setSubtitle(reason)
                .setAllowedAuthenticators(BiometricManager.Authenticators.BIOMETRIC_WEAK | BiometricManager.Authenticators.DEVICE_CREDENTIAL)
                .build());
        } catch (Throwable e) {
            FileLog.e(e);
            authenticating = null;
            done.run(!required);
        }
    }

    private static void forgetBefore() {
        before.clear();
        settingsBefore = false;
        listBefore = false;
    }

    private static String key(int account, long dialogId) {
        return account + ":" + dialogId;
    }

    /** Whether the chat opens only for the owner: hidden, or locked by them. */
    public static boolean isLocked(int account, long dialogId) {
        return AstraConfig.lockedChats.contains(dialogId) || AstraHiddenChats.isHidden(account, dialogId);
    }

    /** Whether nothing of the chat may be shown now. */
    public static boolean covers(int account, long dialogId) {
        return isLocked(account, dialogId) && (!unlocked.contains(key(account, dialogId)) || AstraHiddenChats.isConcealed(account, dialogId));
    }

    private static long dialogId(BaseFragment fragment) {
        Bundle arguments = fragment.getArguments();
        if (fragment instanceof ChatActivity || fragment instanceof ProfileActivity || fragment instanceof TopicsFragment) {
            if (arguments == null) {
                return 0;
            }
            long user = arguments.getLong("user_id");
            long chat = arguments.getLong("chat_id");
            int encrypted = arguments.getInt("enc_id");
            return encrypted != 0 ? DialogObject.makeEncryptedDialogId(encrypted) : user != 0 ? user : -chat;
        }
        if (fragment instanceof MediaActivity) {
            return arguments == null || arguments.getInt("type", MediaActivity.TYPE_MEDIA) != MediaActivity.TYPE_MEDIA ? 0 : arguments.getLong("dialog_id");
        }
        if (fragment instanceof AstraDeletedActivity) {
            return ((AstraDeletedActivity) fragment).dialogId;
        }
        return 0;
    }

    private static boolean needsOwner(BaseFragment fragment) {
        if (fragment instanceof AstraSettingsActivity || fragment instanceof AstraPage || fragment instanceof AstraDeletedActivity) {
            if (AstraConfig.biometricForAstraGram && !settingsUnlocked && isAvailable()) {
                return true;
            }
        }
        long dialogId = dialogId(fragment);
        return dialogId != 0 && covers(fragment.getCurrentAccount(), dialogId);
    }

    /** Called before a screen opens. True when it does not open now: it does by itself once the owner is recognized. */
    public static boolean stops(INavigationLayout layout, INavigationLayout.NavigationParams params) {
        BaseFragment fragment = params.fragment;
        if (fragment == null || !needsOwner(fragment)) {
            return false;
        }
        long dialogId = dialogId(fragment);
        // A preview by a long press and a bubble show nothing, and the second passcode's chats just do not open.
        if (params.preview || layout.isInBubbleMode() || dialogId != 0 && AstraHiddenChats.isConcealed(fragment.getCurrentAccount(), dialogId)) {
            return true;
        }
        authenticate(reason(dialogId), AstraHiddenChats.isHidden(fragment.getCurrentAccount(), dialogId), ok -> {
            if (ok) {
                unlock(fragment);
                layout.presentFragment(params);
            }
        });
        return true;
    }

    private static String reason(long dialogId) {
        return dialogId == 0 ? AstraStrings.t("Открыть настройки AstraGram", "Open AstraGram settings") : AstraStrings.t("Открыть защищённый чат", "Open the locked chat");
    }

    /** The list of the hidden chats has asked the owner already. */
    static void openFromHidden(int account, long dialogId) {
        if (AstraHiddenChatsActivity.unlocked) {
            unlocked.add(key(account, dialogId));
        }
    }

    private static void unlock(BaseFragment fragment) {
        long dialogId = dialogId(fragment);
        if (dialogId == 0 || fragment instanceof AstraDeletedActivity) {
            settingsUnlocked = true;
        }
        if (dialogId != 0) {
            unlocked.add(key(fragment.getCurrentAccount(), dialogId));
        }
        applyRecents(LaunchActivity.instance);
    }

    /** The app left the screen. */
    public static void onStop() {
        before.addAll(unlocked);
        settingsBefore |= settingsUnlocked;
        listBefore |= AstraHiddenChatsActivity.unlocked;
        unlocked.clear();
        settingsUnlocked = false;
        AstraHiddenChatsActivity.unlocked = false;
        // The phone's code is a screen of the system on some phones: its answer decides then.
        if (!isAuthenticating()) {
            // What Android shows for a moment on return must have nothing of the chat.
            check(false);
        }
    }

    public static void onResume(Activity activity) {
        if (!isAuthenticating()) {
            check(!AndroidUtilities.needShowPasscode() && !SharedConfig.isWaitingForPasscodeEnter);
        }
        applyRecents(activity);
    }

    /** The app's passcode was entered: what lies under its screen may still need the owner. */
    public static void onPasscode() {
        if (!isAuthenticating()) {
            check(true);
        }
    }

    private static ArrayList<INavigationLayout> layouts(LaunchActivity activity) {
        ArrayList<INavigationLayout> layouts = new ArrayList<>(activity.sheetFragmentsStack);
        layouts.add(activity.getLayersActionBarLayout());
        layouts.add(activity.getRightActionBarLayout());
        layouts.add(activity.actionBarLayout);
        layouts.removeIf(layout -> layout == null || layout.getFragmentStack() == null);
        return layouts;
    }

    /** The open screens that their owner has to open again, also those under others: "back" leads there. */
    private static ArrayList<BaseFragment> closed(LaunchActivity activity) {
        ArrayList<BaseFragment> closed = new ArrayList<>();
        for (INavigationLayout layout : layouts(activity)) {
            for (BaseFragment fragment : layout.getFragmentStack()) {
                if (needsOwner(fragment)) {
                    closed.add(fragment);
                }
                RightSlidingDialogContainer panel = sidePanel(fragment);
                if (panel != null && panel.getFragment() != null && needsOwner(panel.getFragment())) {
                    closed.add(panel.getFragment());
                }
            }
        }
        return closed;
    }

    /** Where the chat list shows a group's topics. */
    private static RightSlidingDialogContainer sidePanel(BaseFragment fragment) {
        if (fragment instanceof MainTabsActivity) {
            fragment = ((MainTabsActivity) fragment).getDialogsActivity();
        }
        return fragment instanceof DialogsActivity ? ((DialogsActivity) fragment).rightSlidingDialogContainer : null;
    }

    /** Covers the app when one of its open screens needs its owner again. */
    private static void check(boolean ask) {
        LaunchActivity activity = LaunchActivity.instance;
        if (activity == null) {
            return;
        }
        ArrayList<BaseFragment> closed = closed(activity);
        if (closed.isEmpty()) {
            removeCover();
            if (ask) {
                forgetBefore();
            }
            return;
        }
        showCover(activity);
        if (closing) {
            return;
        }
        for (BaseFragment fragment : closed) {
            if (AstraHiddenChats.isConcealed(fragment.getCurrentAccount(), dialogId(fragment))) {
                closeEverything();
                return;
            }
        }
        if (ask) {
            ask();
        }
    }

    private static void ask() {
        LaunchActivity activity = LaunchActivity.instance;
        ArrayList<BaseFragment> closed = activity == null ? new ArrayList<>() : closed(activity);
        if (closed.isEmpty()) {
            removeCover();
            return;
        }
        boolean required = false;
        long chat = 0;
        for (BaseFragment fragment : closed) {
            long dialogId = dialogId(fragment);
            required |= AstraHiddenChats.isHidden(fragment.getCurrentAccount(), dialogId);
            chat = dialogId != 0 ? dialogId : chat;
        }
        if (required && !isAvailable()) {
            // The phone's code was removed meanwhile: nothing can open the chat, so it closes.
            closeEverything();
            return;
        }
        authenticate(reason(chat), required, ok -> {
            if (ok) {
                for (BaseFragment fragment : closed) {
                    unlock(fragment);
                }
                check(false);
            }
        });
    }

    private static void showCover(LaunchActivity activity) {
        if (cover != null && coverOwner == activity) {
            return;
        }
        removeCover();
        if (activity.isFinishing() || activity.isDestroyed()) {
            return;
        }
        try {
            AndroidUtilities.hideKeyboard(activity.getCurrentFocus());
            Dialog dialog = new Dialog(activity, R.style.TransparentDialog) {
                @Override
                public void onBackPressed() {
                    activity.moveTaskToBack(true);
                }
            };
            Window window = dialog.getWindow();
            AstraUI.fillScreen(window);
            window.setWindowAnimations(R.style.DialogNoAnimation);
            dialog.setContentView(makeCover(activity), new ViewGroup.LayoutParams(ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.MATCH_PARENT));
            window.setLayout(ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.MATCH_PARENT);
            window.setGravity(Gravity.FILL);
            window.addFlags(WindowManager.LayoutParams.FLAG_LAYOUT_IN_SCREEN | WindowManager.LayoutParams.FLAG_LAYOUT_INSET_DECOR | WindowManager.LayoutParams.FLAG_DRAWS_SYSTEM_BAR_BACKGROUNDS);
            window.clearFlags(WindowManager.LayoutParams.FLAG_DIM_BEHIND);
            AndroidUtilities.setLightStatusBar(dialog, false);
            AndroidUtilities.setLightNavigationBar(dialog, false);
            dialog.show();
            cover = dialog;
            coverOwner = activity;
        } catch (Throwable e) {
            FileLog.e(e);
        }
    }

    private static void removeCover() {
        if (cover != null) {
            try {
                cover.dismiss();
            } catch (Throwable e) {
                FileLog.e(e);
            }
            cover = null;
            coverOwner = null;
        }
    }

    /** Back to the chat list, without the players and the sheets. */
    static void closeEverything() {
        unlocked.clear();
        settingsUnlocked = false;
        AstraHiddenChatsActivity.unlocked = false;
        forgetBefore();
        closing = true;
        AndroidUtilities.runOnUIThread(() -> {
            closing = false;
            LaunchActivity activity = LaunchActivity.instance;
            if (activity == null || UserConfig.getActivatedAccountsCount() == 0) {
                removeCover();
                return;
            }
            try {
                closePlayers();
                for (INavigationLayout layout : layouts(activity)) {
                    ArrayList<BaseFragment> fragments = new ArrayList<>(layout.getFragmentStack());
                    if (fragments.isEmpty()) {
                        continue;
                    }
                    fragments.get(fragments.size() - 1).dismissCurrentDialog();
                    for (int i = fragments.size() - 1; i > 0; i--) {
                        layout.removeFragmentFromStack(fragments.get(i));
                    }
                    BaseFragment root = fragments.get(0);
                    if (activity.sheetFragmentsStack.contains(layout)) {
                        if (root.getFragmentView() != null) {
                            root.getFragmentView().setVisibility(View.INVISIBLE);
                        }
                        root.removeSelfFromStack();
                        continue;
                    }
                    if (layout != activity.actionBarLayout) {
                        layout.closeLastFragment(false, true);
                        continue;
                    }
                    root.clearSheets();
                    RightSlidingDialogContainer panel = sidePanel(root);
                    if (panel != null && panel.hasFragment()) {
                        if (panel.getFragment().getFragmentView() != null) {
                            panel.getFragment().getFragmentView().setVisibility(View.INVISIBLE);
                        }
                        panel.finishPreview();
                    }
                }
            } catch (Throwable e) {
                FileLog.e(e);
            }
            // The panel's screen lives until its animation ends, so only the root counts.
            BaseFragment root = activity.actionBarLayout.getFragmentStack().isEmpty() ? null : activity.actionBarLayout.getFragmentStack().get(0);
            if (root == null || !needsOwner(root)) {
                removeCover();
            }
            applyRecents(activity);
        });
    }

    private static void closePlayers() {
        if (SecretMediaViewer.hasInstance() && SecretMediaViewer.getInstance().isVisible()) {
            SecretMediaViewer.getInstance().closePhoto(false, false);
        }
        if (PhotoViewer.hasInstance() && PhotoViewer.getInstance().isVisible()) {
            PhotoViewer.getInstance().closePhoto(false, true);
        }
        if (PhotoViewer.getPipInstance() != null) {
            PhotoViewer.getPipInstance().destroyPhotoViewer();
        }
        if (ArticleViewer.hasInstance() && ArticleViewer.getInstance().isVisible()) {
            ArticleViewer.getInstance().close(false, true);
        }
        StoryRecorder.destroyInstance();
        MessageObject playing = MediaController.getInstance().getPlayingMessageObject();
        if (playing != null && isLocked(playing.currentAccount, playing.getDialogId())) {
            MediaController.getInstance().cleanupPlayer(true, true);
        }
    }

    /** Looks like the passcode screen. A tap anywhere asks for the owner. */
    private static FrameLayout makeCover(Context context) {
        LinearLayout header = new LinearLayout(context);
        header.setOrientation(LinearLayout.VERTICAL);
        header.setGravity(Gravity.CENTER_HORIZONTAL);
        RLottieImageView icon = new RLottieImageView(context);
        icon.setAnimation(R.raw.passcode_lock, 58, 58);
        icon.setAutoRepeat(false);
        icon.getAnimatedDrawable().setCustomEndFrame(37);
        icon.playAnimation();
        header.addView(icon, LayoutHelper.createLinear(58, 58, Gravity.CENTER_HORIZONTAL));
        header.addView(coverText(context, AstraStrings.t("AstraGram: экран закрыт", "AstraGram: Locked"), 20), LayoutHelper.createLinear(LayoutHelper.WRAP_CONTENT, LayoutHelper.WRAP_CONTENT, Gravity.CENTER_HORIZONTAL, 32, 12, 32, 0));

        boolean biometric = BiometricManager.from(context).canAuthenticate(BiometricManager.Authenticators.BIOMETRIC_WEAK) == BiometricManager.BIOMETRIC_SUCCESS;
        String unlock = AstraStrings.t("Разблокировать", "Unlock");
        LinearLayout action = new LinearLayout(context);
        action.setOrientation(LinearLayout.VERTICAL);
        action.setGravity(Gravity.CENTER_HORIZONTAL);
        ImageView button = new ImageView(context);
        button.setScaleType(ImageView.ScaleType.CENTER);
        button.setImageResource(biometric ? R.drawable.fingerprint : R.drawable.menu_unlock);
        button.setColorFilter(new PorterDuffColorFilter(0xffffffff, PorterDuff.Mode.SRC_IN));
        button.setBackground(Theme.createSimpleSelectorCircleDrawable(AndroidUtilities.dp(75), 0x26ffffff, 0x33ffffff));
        button.setContentDescription(unlock);
        button.setOnClickListener(v -> ask());
        action.addView(button, LayoutHelper.createLinear(75, 75, Gravity.CENTER_HORIZONTAL));
        TextView label = coverText(context, unlock, 17);
        label.setImportantForAccessibility(View.IMPORTANT_FOR_ACCESSIBILITY_NO);
        action.addView(label, LayoutHelper.createLinear(LayoutHelper.WRAP_CONTENT, LayoutHelper.WRAP_CONTENT, Gravity.CENTER_HORIZONTAL, 0, 14, 0, 0));

        TextView back = coverText(context, AstraStrings.t("К списку чатов", "To the Chat List"), 16);
        back.setPadding(AndroidUtilities.dp(24), 0, AndroidUtilities.dp(24), 0);
        back.setBackground(Theme.createSelectorDrawable(0x33ffffff, Theme.RIPPLE_MASK_ALL));
        back.setOnClickListener(v -> closeEverything());

        FrameLayout view = new Cover(context, header, action);
        view.setOnClickListener(v -> ask());
        view.addView(header, LayoutHelper.createFrame(LayoutHelper.MATCH_PARENT, LayoutHelper.WRAP_CONTENT, Gravity.TOP));
        view.addView(action, LayoutHelper.createFrame(LayoutHelper.WRAP_CONTENT, LayoutHelper.WRAP_CONTENT, Gravity.TOP | Gravity.CENTER_HORIZONTAL));
        FrameLayout.LayoutParams params = LayoutHelper.createFrame(LayoutHelper.WRAP_CONTENT, 48, Gravity.BOTTOM | Gravity.CENTER_HORIZONTAL);
        params.bottomMargin = AndroidUtilities.navigationBarHeight + AndroidUtilities.dp(12);
        view.addView(back, params);
        return view;
    }

    private static TextView coverText(Context context, String text, int size) {
        TextView view = new TextView(context);
        view.setText(text);
        view.setGravity(Gravity.CENTER);
        view.setTextSize(TypedValue.COMPLEX_UNIT_DIP, size);
        view.setTextColor(0xffffffff);
        return view;
    }

    /** The chat wallpaper, darkened as PasscodeView darkens it, over a colour of its own: nothing is seen through it. */
    private static class Cover extends FrameLayout {
        private final View header;
        private final View action;
        private final Drawable wallpaper;
        private final int shade;

        Cover(Context context, View header, View action) {
            super(context);
            this.header = header;
            this.action = action;
            setWillNotDraw(false);
            Drawable current = Theme.getCachedWallpaper();
            if (current instanceof MotionBackgroundDrawable) {
                MotionBackgroundDrawable motion = (MotionBackgroundDrawable) current;
                int[] colors = motion.getColors().clone();
                for (int i = 0; i < colors.length && !Theme.isCurrentThemeDark(); i++) {
                    colors[i] = Theme.adaptHSV(colors[i], .14f, 0f);
                }
                wallpaper = new MotionBackgroundDrawable(colors[0], colors[1], colors[2], colors[3], false);
                shade = motion.hasPattern() && motion.getIntensity() < 0 ? 0x7f000000 : 0x22000000;
            } else {
                wallpaper = Theme.DEFAULT_BACKGROUND_SLUG.equals(Theme.getSelectedBackgroundSlug()) || Theme.isPatternWallpaper() ? null : current;
                shade = wallpaper == null ? 0 : wallpaper instanceof BackgroundGradientDrawable ? 0x22000000 : 0xbf000000;
            }
        }

        @Override
        protected void onLayout(boolean changed, int left, int top, int right, int bottom) {
            super.onLayout(changed, left, top, right, bottom);
            int height = bottom - top;
            boolean wide = right - left > height;
            header.setTranslationY(height * (wide ? 0.22f : 0.3f) - header.getMeasuredHeight() / 2f);
            action.setTranslationY(height * (wide ? 0.56f : 0.68f) - AndroidUtilities.dp(75) / 2f);
        }

        @Override
        protected void onDraw(Canvas canvas) {
            canvas.drawColor(0xff517c9e);
            if (wallpaper == null) {
                return;
            }
            int width = getWidth();
            int height = getHeight();
            if (wallpaper.getIntrinsicWidth() > 0 && wallpaper.getIntrinsicHeight() > 0 && !(wallpaper instanceof MotionBackgroundDrawable || wallpaper instanceof GradientDrawable)) {
                float scale = Math.max((float) width / wallpaper.getIntrinsicWidth(), (float) height / wallpaper.getIntrinsicHeight());
                int w = (int) Math.ceil(wallpaper.getIntrinsicWidth() * scale);
                int h = (int) Math.ceil(wallpaper.getIntrinsicHeight() * scale);
                wallpaper.setBounds((width - w) / 2, (height - h) / 2, (width + w) / 2, (height + h) / 2);
            } else {
                wallpaper.setBounds(0, 0, width, height);
            }
            wallpaper.draw(canvas);
            canvas.drawColor(shade);
        }
    }

    /** "Hide in Recent Apps". Before Android 13 the only way also blocks screenshots, so there LaunchActivity's flag does it. */
    static void applyRecents(Activity activity) {
        if (activity == null) {
            return;
        }
        if (Build.VERSION.SDK_INT >= 33) {
            activity.setRecentsScreenshotEnabled(!hidesInRecents());
        } else if (activity instanceof LaunchActivity) {
            ((LaunchActivity) activity).invalidateFlagSecure();
        }
    }

    private static boolean hidesInRecents() {
        return AstraConfig.hideInAppSwitcher || !unlocked.isEmpty() || settingsUnlocked || AstraHiddenChatsActivity.unlocked;
    }

    public static boolean needsSecureFlag() {
        return Build.VERSION.SDK_INT < 33 && hidesInRecents();
    }
}
