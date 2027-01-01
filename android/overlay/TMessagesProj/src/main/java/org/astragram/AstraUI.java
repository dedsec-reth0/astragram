package org.astragram;

import android.app.Activity;
import android.content.Context;
import android.text.InputType;
import android.util.TypedValue;
import android.view.Gravity;
import android.view.View;
import android.view.inputmethod.EditorInfo;
import android.widget.FrameLayout;
import android.widget.LinearLayout;
import android.widget.ScrollView;
import android.widget.TextView;

import org.telegram.messenger.AndroidUtilities;
import org.telegram.messenger.LocaleController;
import org.telegram.messenger.R;
import org.telegram.ui.ActionBar.AlertDialog;
import org.telegram.ui.ActionBar.BaseFragment;
import org.telegram.ui.ActionBar.Theme;
import org.telegram.ui.Cells.RadioColorCell;
import org.telegram.ui.Components.BulletinFactory;
import org.telegram.ui.Components.EditTextBoldCursor;
import org.telegram.ui.Components.LayoutHelper;
import org.telegram.ui.LaunchActivity;

import java.util.Locale;

/** Dialogs and notes the AstraGram screens share. */
public class AstraUI {
    public interface TextCallback {
        void run(String text);
    }

    public interface IndexCallback {
        void run(int index);
    }

    public static BaseFragment fragment() {
        return LaunchActivity.getSafeLastFragment();
    }

    public static Context context() {
        BaseFragment fragment = fragment();
        return fragment != null && fragment.getParentActivity() != null ? fragment.getParentActivity() : LaunchActivity.instance;
    }

    /** A light tap under the finger, if the setting is on. */
    public static void haptic(View view) {
        if (AstraConfig.hapticFeedback && view != null) {
            try {
                view.performHapticFeedback(android.view.HapticFeedbackConstants.KEYBOARD_TAP);
            } catch (Throwable ignore) {
            }
        }
    }

    /** A dialog keeps off the navigation bar by itself, and the screen under it is seen there: this one covers all of it. */
    static void fillScreen(android.view.Window window) {
        AndroidUtilities.enableEdgeToEdge(window);
        if (android.os.Build.VERSION.SDK_INT >= 30) {
            android.view.WindowManager.LayoutParams params = window.getAttributes();
            params.setFitInsetsTypes(0);
            params.setFitInsetsSides(0);
            window.setAttributes(params);
        }
    }

    public static void toast(CharSequence text) {
        toast(fragment(), text, R.raw.info);
    }

    public static void toast(BaseFragment fragment, CharSequence text) {
        toast(fragment, text, R.raw.info);
    }

    public static void toast(BaseFragment fragment, CharSequence text, int icon) {
        AndroidUtilities.runOnUIThread(() -> {
            if (fragment != null && fragment.getParentActivity() != null) {
                BulletinFactory.of(fragment).createSimpleBulletin(icon, text, 4).show();
            }
        });
    }

    public static void done(BaseFragment fragment, CharSequence text) {
        AndroidUtilities.runOnUIThread(() -> haptic(fragment == null ? null : fragment.getFragmentView()));
        toast(fragment, text, R.raw.contact_check);
    }

    public static void copy(BaseFragment fragment, CharSequence text) {
        AstraClipboard.copy(text);
        toast(fragment, AstraStrings.copied(), R.raw.copy);
    }

    public static void message(Context context, CharSequence title, CharSequence text) {
        if (context == null) {
            return;
        }
        new AlertDialog.Builder(context).setTitle(title).setMessage(text)
            .setPositiveButton(LocaleController.getString(R.string.OK), null).show();
    }

    public static void confirm(Context context, CharSequence title, CharSequence text, CharSequence action, boolean destructive, Runnable callback) {
        confirm(context, title, text, action, destructive, callback, null);
    }

    /** One of the two is called in any case. */
    public static void confirm(Context context, CharSequence title, CharSequence text, CharSequence action, boolean destructive, Runnable callback, Runnable refused) {
        if (context == null) {
            if (refused != null) {
                refused.run();
            }
            return;
        }
        boolean[] accepted = new boolean[1];
        AlertDialog dialog = new AlertDialog.Builder(context).setTitle(title).setMessage(text)
            .setPositiveButton(action, (d, which) -> {
                accepted[0] = true;
                callback.run();
            })
            .setNegativeButton(LocaleController.getString(R.string.Cancel), null).create();
        if (refused != null) {
            dialog.setOnDismissListener(d -> {
                if (!accepted[0]) {
                    refused.run();
                }
            });
        }
        dialog.show();
        if (destructive) {
            View button = dialog.getButton(AlertDialog.BUTTON_POSITIVE);
            if (button instanceof TextView) {
                ((TextView) button).setTextColor(Theme.getColor(Theme.key_text_RedBold));
            }
        }
    }

    public static void choose(Context context, CharSequence title, String[] options, int selected, IndexCallback callback) {
        choose(context, title, options, null, selected, callback);
    }

    /** `samples`: what the options look like, drawn at the end of their rows; null for one without. */
    static void choose(Context context, CharSequence title, String[] options, android.graphics.drawable.Drawable[] samples, int selected, IndexCallback callback) {
        choose(context, title, null, options, samples, selected, callback);
    }

    /** `hint`: a text over the options. */
    static void choose(Context context, CharSequence title, CharSequence hint, String[] options, android.graphics.drawable.Drawable[] samples, int selected, IndexCallback callback) {
        if (!(context instanceof Activity)) {
            return;
        }
        LinearLayout layout = new LinearLayout(context);
        layout.setOrientation(LinearLayout.VERTICAL);
        ScrollView scroll = new ScrollView(context);
        scroll.addView(layout);
        if (hint != null) {
            TextView text = new TextView(context);
            text.setText(hint);
            text.setTextColor(Theme.getColor(Theme.key_dialogTextBlack));
            text.setTextSize(TypedValue.COMPLEX_UNIT_DIP, 16);
            layout.addView(text, LayoutHelper.createLinear(LayoutHelper.MATCH_PARENT, LayoutHelper.WRAP_CONTENT, 24, 5, 24, 8));
        }
        AlertDialog.Builder builder = new AlertDialog.Builder(context).setTitle(title).setView(scroll)
            .setNegativeButton(LocaleController.getString(R.string.Cancel), null);
        final AlertDialog[] dialog = new AlertDialog[1];
        for (int i = 0; i < options.length; i++) {
            final int index = i;
            RadioColorCell cell = new RadioColorCell(context);
            cell.setPadding(AndroidUtilities.dp(4), 0, AndroidUtilities.dp(4), 0);
            cell.setCheckColor(Theme.getColor(Theme.key_radioBackground), Theme.getColor(Theme.key_dialogRadioBackgroundChecked));
            cell.setTextAndValue(options[i], i == selected);
            if (samples != null && i < samples.length && samples[i] != null) {
                android.widget.ImageView sample = new android.widget.ImageView(context);
                sample.setScaleType(android.widget.ImageView.ScaleType.CENTER);
                sample.setImageDrawable(samples[i]);
                cell.addView(sample, org.telegram.ui.Components.LayoutHelper.createFrame(32, 32, android.view.Gravity.CENTER_VERTICAL | (LocaleController.isRTL ? android.view.Gravity.LEFT : android.view.Gravity.RIGHT), 16, 0, 16, 0));
            }
            cell.setBackground(Theme.createSelectorDrawable(Theme.getColor(Theme.key_listSelector), Theme.RIPPLE_MASK_ALL));
            cell.setOnClickListener(v -> {
                haptic(v);
                dialog[0].dismiss();
                callback.run(index);
            });
            layout.addView(cell);
        }
        dialog[0] = builder.create();
        dialog[0].show();
    }

    public static void input(Context context, CharSequence title, CharSequence hint, String placeholder, String value, TextCallback callback) {
        input(context, title, hint, placeholder, value, InputType.TYPE_CLASS_TEXT | InputType.TYPE_TEXT_FLAG_CAP_SENTENCES, 0, callback);
    }

    public static void inputNumber(Context context, CharSequence title, CharSequence hint, long value, TextCallback callback) {
        input(context, title, hint, "", value == 0 ? "" : "" + value, InputType.TYPE_CLASS_NUMBER, 12, callback);
    }

    static EditTextBoldCursor field(Context context, String placeholder, String value, int inputType, int maxLength) {
        EditTextBoldCursor field = new EditTextBoldCursor(context);
        field.setTextSize(TypedValue.COMPLEX_UNIT_DIP, 18);
        field.setTextColor(Theme.getColor(Theme.key_dialogTextBlack));
        field.setHintTextColor(Theme.getColor(Theme.key_dialogTextHint));
        field.setHint(placeholder);
        field.setText(value);
        field.setCursorColor(Theme.getColor(Theme.key_windowBackgroundWhiteInputFieldActivated));
        field.setBackground(null);
        field.setLineColors(Theme.getColor(Theme.key_windowBackgroundWhiteInputField), Theme.getColor(Theme.key_windowBackgroundWhiteInputFieldActivated), Theme.getColor(Theme.key_text_RedRegular));
        field.setInputType(inputType);
        boolean multiline = (inputType & InputType.TYPE_TEXT_FLAG_MULTI_LINE) != 0;
        field.setSingleLine(!multiline);
        if (multiline) {
            field.setMaxLines(8);
        } else {
            field.setImeOptions(EditorInfo.IME_ACTION_DONE);
        }
        if (maxLength > 0) {
            field.setFilters(new android.text.InputFilter[]{new android.text.InputFilter.LengthFilter(maxLength)});
        }
        field.setGravity(Gravity.CENTER_VERTICAL | (LocaleController.isRTL ? Gravity.RIGHT : Gravity.LEFT));
        field.setPadding(0, AndroidUtilities.dp(8), 0, AndroidUtilities.dp(8));
        return field;
    }

    public static void input(Context context, CharSequence title, CharSequence hint, String placeholder, String value, int inputType, int maxLength, TextCallback callback) {
        if (context == null) {
            return;
        }
        LinearLayout layout = new LinearLayout(context);
        layout.setOrientation(LinearLayout.VERTICAL);
        if (hint != null && hint.length() > 0) {
            TextView text = new TextView(context);
            text.setText(hint);
            text.setTextColor(Theme.getColor(Theme.key_dialogTextBlack));
            text.setTextSize(TypedValue.COMPLEX_UNIT_DIP, 16);
            layout.addView(text, LayoutHelper.createLinear(LayoutHelper.MATCH_PARENT, LayoutHelper.WRAP_CONTENT, 24, 5, 24, 8));
        }
        EditTextBoldCursor field = field(context, placeholder, value, inputType, maxLength);
        boolean multiline = (inputType & InputType.TYPE_TEXT_FLAG_MULTI_LINE) != 0;
        layout.addView(field, LayoutHelper.createLinear(LayoutHelper.MATCH_PARENT, LayoutHelper.WRAP_CONTENT, 24, 0, 24, 10));
        // On its side the phone has little room over the keyboard: a long hint scrolls away.
        ScrollView scroll = new ScrollView(context);
        scroll.addView(layout);
        AlertDialog dialog = new AlertDialog.Builder(context).setTitle(title).setView(scroll)
            .setPositiveButton(LocaleController.getString(R.string.OK), (d, which) -> callback.run(field.getText().toString().trim()))
            .setNegativeButton(LocaleController.getString(R.string.Cancel), null).create();
        dialog.setOnShowListener(d -> {
            field.requestFocus();
            field.setSelection(field.length());
            AndroidUtilities.showKeyboard(field);
        });
        dialog.setOnDismissListener(d -> AndroidUtilities.hideKeyboard(field));
        if (!multiline) {
            field.setOnEditorActionListener((v, action, event) -> {
                dialog.dismiss();
                callback.run(field.getText().toString().trim());
                return true;
            });
        }
        dialog.show();
    }

    public static String minutes(int minutes) {
        return String.format(Locale.US, "%02d:%02d", minutes / 60 % 24, minutes % 60);
    }

    public static String plural(long count, String ruOne, String ruFew, String ruMany, String enOne, String enMany) {
        if (!AstraStrings.ru()) {
            return count == 1 ? enOne : enMany;
        }
        long tens = Math.abs(count) % 100;
        long ones = tens % 10;
        if (ones == 1 && tens != 11) {
            return ruOne;
        }
        return ones >= 2 && ones <= 4 && (tens < 12 || tens > 14) ? ruFew : ruMany;
    }

    /** A long text on a screen of its own, which can be selected and copied. */
    public static void showText(BaseFragment from, CharSequence title, CharSequence text) {
        if (from != null) {
            from.presentFragment(new AstraTextActivity(title, text));
        }
    }

    /** At most `length` characters, none of them half of an emoji. */
    static String cut(String text, int length) {
        return text.length() <= length ? text : text.substring(0, Character.isHighSurrogate(text.charAt(length - 1)) ? length - 1 : length);
    }

    /** Telegram's own spinner over the screen while an answer is awaited; null without a screen. */
    static AlertDialog spinner(BaseFragment fragment) {
        if (fragment == null || fragment.getParentActivity() == null) {
            return null;
        }
        AlertDialog dialog = new AlertDialog(fragment.getParentActivity(), AlertDialog.ALERT_TYPE_SPINNER);
        dialog.showDelayed(300);
        return dialog;
    }

    static void hide(AlertDialog dialog) {
        try {
            if (dialog != null) {
                dialog.dismiss();
            }
        } catch (Exception e) {
            org.telegram.messenger.FileLog.e(e);
        }
    }

    /** A spinner in the middle of a page that is still empty; a quick answer comes before it. */
    static class Waiting {
        private final View view;
        private final Runnable show;

        Waiting(FrameLayout page) {
            view = new org.telegram.ui.Components.RadialProgressView(page.getContext());
            view.setVisibility(View.GONE);
            show = () -> view.setVisibility(View.VISIBLE);
            page.addView(view, LayoutHelper.createFrame(LayoutHelper.WRAP_CONTENT, LayoutHelper.WRAP_CONTENT, Gravity.CENTER));
        }

        void set(boolean waits) {
            AndroidUtilities.cancelRunOnUIThread(show);
            if (waits) {
                AndroidUtilities.runOnUIThread(show, 300);
            } else {
                view.setVisibility(View.GONE);
            }
        }
    }

    static FrameLayout.LayoutParams match() {
        return new FrameLayout.LayoutParams(FrameLayout.LayoutParams.MATCH_PARENT, FrameLayout.LayoutParams.MATCH_PARENT);
    }
}
