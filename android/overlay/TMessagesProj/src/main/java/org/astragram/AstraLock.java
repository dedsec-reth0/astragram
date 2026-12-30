package org.astragram;

import android.app.Activity;
import android.app.KeyguardManager;
import android.content.Context;
import android.graphics.PorterDuff;
import android.graphics.PorterDuffColorFilter;
import android.os.Build;
import android.os.Bundle;
import android.util.TypedValue;
import android.view.Gravity;
import android.view.View;
import android.view.ViewGroup;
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
import org.telegram.messenger.R;
import org.telegram.messenger.UserConfig;
import org.telegram.ui.ActionBar.BaseFragment;
import org.telegram.ui.ActionBar.INavigationLayout;
import org.telegram.ui.ActionBar.Theme;
import org.telegram.ui.ChatActivity;
import org.telegram.ui.Components.LayoutHelper;
import org.telegram.ui.LaunchActivity;
import org.telegram.ui.ProfileActivity;
import org.telegram.ui.TopicsFragment;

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
    private static boolean authenticating;
    private static FrameLayout cover;

    static boolean isAvailable() {
        KeyguardManager manager = (KeyguardManager) ApplicationLoader.applicationContext.getSystemService(Context.KEYGUARD_SERVICE);
        return manager != null && manager.isDeviceSecure();
    }

    /** Without a screen lock on the phone there is nothing to ask for: `required` tells whether that is a refusal. */
    static void authenticate(String reason, boolean required, Done done) {
        Activity activity = LaunchActivity.instance;
        if (!isAvailable() || !(activity instanceof FragmentActivity)) {
            done.run(!required);
            return;
        }
        if (authenticating) {
            done.run(false);
            return;
        }
        authenticating = true;
        try {
            BiometricPrompt prompt = new BiometricPrompt((FragmentActivity) activity, ContextCompat.getMainExecutor(activity), new BiometricPrompt.AuthenticationCallback() {
                @Override
                public void onAuthenticationError(int code, @NonNull CharSequence text) {
                    authenticating = false;
                    done.run(false);
                }

                @Override
                public void onAuthenticationSucceeded(@NonNull BiometricPrompt.AuthenticationResult result) {
                    authenticating = false;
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
            authenticating = false;
            done.run(!required);
        }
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
        return isLocked(account, dialogId) && !unlocked.contains(key(account, dialogId));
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
        return 0;
    }

    private static boolean needsOwner(BaseFragment fragment) {
        if (fragment instanceof AstraSettingsActivity || fragment instanceof AstraPage) {
            return AstraConfig.biometricForAstraGram && !settingsUnlocked && isAvailable();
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
        // A preview by a long press shows nothing, and the second passcode's chats just do not open.
        if (params.preview || dialogId != 0 && AstraHiddenChats.isConcealed(fragment.getCurrentAccount(), dialogId)) {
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

    private static void unlock(BaseFragment fragment) {
        long dialogId = dialogId(fragment);
        if (dialogId == 0) {
            settingsUnlocked = true;
        } else {
            unlocked.add(key(fragment.getCurrentAccount(), dialogId));
        }
    }

    /** The app left the screen. */
    public static void onStop() {
        if (authenticating) {
            return;
        }
        unlocked.clear();
        settingsUnlocked = false;
        AstraHiddenChatsActivity.unlocked = false;
        // What Android shows for a moment on return must have nothing of the chat.
        check(false);
    }

    public static void onResume(Activity activity) {
        if (!authenticating) {
            check(true);
        }
        applyRecents(activity);
    }

    /** Covers the app when the screen on top is one its owner has to open again. */
    private static void check(boolean ask) {
        LaunchActivity activity = LaunchActivity.instance;
        BaseFragment fragment = LaunchActivity.getLastFragment();
        if (activity == null || fragment == null) {
            return;
        }
        if (!needsOwner(fragment)) {
            removeCover();
            return;
        }
        if (AstraHiddenChats.isConcealed(fragment.getCurrentAccount(), dialogId(fragment))) {
            closeEverything();
            return;
        }
        if (cover == null) {
            AndroidUtilities.hideKeyboard(activity.getCurrentFocus());
            cover = makeCover(activity);
            ((ViewGroup) activity.getWindow().getDecorView()).addView(cover, new ViewGroup.LayoutParams(ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.MATCH_PARENT));
        }
        if (ask) {
            ask();
        }
    }

    private static void ask() {
        BaseFragment fragment = LaunchActivity.getLastFragment();
        if (fragment == null || !needsOwner(fragment)) {
            removeCover();
            return;
        }
        long dialogId = dialogId(fragment);
        boolean required = AstraHiddenChats.isHidden(fragment.getCurrentAccount(), dialogId);
        if (required && !isAvailable()) {
            // The phone's code was removed meanwhile: nothing can open the chat, so it closes.
            closeEverything();
            return;
        }
        authenticate(reason(dialogId), required, ok -> {
            if (ok) {
                unlock(fragment);
                removeCover();
            }
        });
    }

    private static void removeCover() {
        if (cover != null) {
            if (cover.getParent() instanceof ViewGroup) {
                ((ViewGroup) cover.getParent()).removeView(cover);
            }
            cover = null;
        }
    }

    /** Back to the chat list. */
    static void closeEverything() {
        AndroidUtilities.runOnUIThread(() -> {
            removeCover();
            BaseFragment last = LaunchActivity.getLastFragment();
            INavigationLayout layout = last == null ? null : last.getParentLayout();
            if (layout == null || UserConfig.getActivatedAccountsCount() == 0) {
                return;
            }
            last.dismissCurrentDialog();
            for (int i = layout.getFragmentStack().size() - 1; i > 0; i--) {
                layout.removeFragmentFromStack(i);
            }
        });
    }

    private static FrameLayout makeCover(Context context) {
        FrameLayout view = new FrameLayout(context);
        view.setBackgroundColor(Theme.getColor(Theme.key_windowBackgroundWhite) | 0xff000000);
        view.setClickable(true);
        LinearLayout column = new LinearLayout(context);
        column.setOrientation(LinearLayout.VERTICAL);
        column.setGravity(Gravity.CENTER_HORIZONTAL);
        ImageView icon = new ImageView(context);
        icon.setImageResource(R.drawable.msg_mini_lock3);
        icon.setColorFilter(new PorterDuffColorFilter(Theme.getColor(Theme.key_windowBackgroundWhiteGrayIcon), PorterDuff.Mode.SRC_IN));
        column.addView(icon, LayoutHelper.createLinear(56, 56, Gravity.CENTER_HORIZONTAL, 0, 0, 0, 16));
        TextView title = new TextView(context);
        title.setText(AstraStrings.t("AstraGram: экран закрыт", "AstraGram: Locked"));
        title.setTextColor(Theme.getColor(Theme.key_windowBackgroundWhiteBlackText));
        title.setTextSize(TypedValue.COMPLEX_UNIT_DIP, 19);
        title.setTypeface(AndroidUtilities.bold());
        column.addView(title, LayoutHelper.createLinear(LayoutHelper.WRAP_CONTENT, LayoutHelper.WRAP_CONTENT, Gravity.CENTER_HORIZONTAL, 0, 0, 0, 24));
        column.addView(coverButton(context, AstraStrings.t("Разблокировать", "Unlock"), v -> ask()), LayoutHelper.createLinear(240, 48, Gravity.CENTER_HORIZONTAL, 0, 0, 0, 8));
        column.addView(coverButton(context, AstraStrings.t("К списку чатов", "To the Chat List"), v -> closeEverything()), LayoutHelper.createLinear(240, 48, Gravity.CENTER_HORIZONTAL));
        view.addView(column, LayoutHelper.createFrame(LayoutHelper.WRAP_CONTENT, LayoutHelper.WRAP_CONTENT, Gravity.CENTER));
        return view;
    }

    private static TextView coverButton(Context context, String text, View.OnClickListener listener) {
        TextView button = new TextView(context);
        button.setText(text);
        button.setGravity(Gravity.CENTER);
        button.setTextSize(TypedValue.COMPLEX_UNIT_DIP, 16);
        button.setTypeface(AndroidUtilities.bold());
        button.setTextColor(Theme.getColor(Theme.key_windowBackgroundWhiteBlueText4));
        button.setBackground(Theme.createSelectorDrawable(Theme.getColor(Theme.key_listSelector), 2));
        button.setOnClickListener(listener);
        return button;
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
        return AstraConfig.hideInAppSwitcher || !unlocked.isEmpty() || AstraHiddenChatsActivity.unlocked;
    }

    public static boolean needsSecureFlag() {
        return Build.VERSION.SDK_INT < 33 && hidesInRecents();
    }
}
