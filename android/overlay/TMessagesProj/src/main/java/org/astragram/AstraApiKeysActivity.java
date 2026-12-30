package org.astragram;

import android.app.Activity;
import android.content.Context;
import android.content.Intent;
import android.content.res.Configuration;
import android.graphics.Color;
import android.graphics.Typeface;
import android.graphics.drawable.GradientDrawable;
import android.net.Uri;
import android.os.Build;
import android.os.Bundle;
import android.text.InputType;
import android.view.Gravity;
import android.view.View;
import android.view.ViewGroup;
import android.view.inputmethod.EditorInfo;
import android.widget.EditText;
import android.widget.ImageView;
import android.widget.LinearLayout;
import android.widget.ScrollView;
import android.widget.TextView;

import org.telegram.messenger.R;

import java.util.Locale;

/**
 * Asks for the API ID and hash: at the first launch, before the client starts, and from the settings. Plain Android
 * views, since neither Telegram's themes nor its languages are loaded at that point.
 */
public class AstraApiKeysActivity extends Activity {
    public static void open(Context context) {
        context.startActivity(new Intent(context, AstraApiKeysActivity.class));
    }

    private boolean dark;
    private EditText id;
    private EditText hash;
    private TextView error;

    private static String t(String ru, String en) {
        String language = Locale.getDefault().getLanguage();
        return "ru".equals(language) || "uk".equals(language) || "be".equals(language) ? ru : en;
    }

    private int dp(float value) {
        return Math.round(value * getResources().getDisplayMetrics().density);
    }

    @Override
    protected void onCreate(Bundle state) {
        super.onCreate(state);
        dark = (getResources().getConfiguration().uiMode & Configuration.UI_MODE_NIGHT_MASK) == Configuration.UI_MODE_NIGHT_YES;
        int background = dark ? 0xFF1C1C1E : 0xFFF2F2F7;
        ScrollView scroll = new ScrollView(this);
        scroll.setBackgroundColor(background);
        scroll.setFillViewport(true);
        getWindow().setStatusBarColor(background);
        if (!dark) {
            int light = View.SYSTEM_UI_FLAG_LIGHT_STATUS_BAR;
            if (Build.VERSION.SDK_INT >= 26) {
                light |= View.SYSTEM_UI_FLAG_LIGHT_NAVIGATION_BAR;
                getWindow().setNavigationBarColor(background);
            }
            scroll.setSystemUiVisibility(light);
        }
        LinearLayout layout = new LinearLayout(this);
        layout.setOrientation(LinearLayout.VERTICAL);
        layout.setGravity(Gravity.CENTER_HORIZONTAL);
        scroll.addView(layout, new ViewGroup.LayoutParams(ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.WRAP_CONTENT));
        scroll.setOnApplyWindowInsetsListener((v, insets) -> {
            layout.setPadding(dp(24) + insets.getSystemWindowInsetLeft(), dp(48) + insets.getSystemWindowInsetTop(), dp(24) + insets.getSystemWindowInsetRight(), dp(32) + insets.getSystemWindowInsetBottom());
            return insets;
        });
        layout.setPadding(dp(24), dp(72), dp(24), dp(32));

        ImageView icon = new ImageView(this);
        icon.setImageResource(R.mipmap.ic_launcher);
        layout.addView(icon, new LinearLayout.LayoutParams(dp(84), dp(84)));
        TextView title = text("AstraGram", 28, dark ? Color.WHITE : Color.BLACK);
        title.setTypeface(Typeface.DEFAULT_BOLD);
        add(layout, title, 12);
        add(layout, text(t(
            "Для работы нужны ваши собственные API ID и API Hash. Получите их на my.telegram.org → API development tools (войдите своим номером, создайте приложение с любым названием) и вставьте сюда. Они хранятся только на этом устройстве.",
            "AstraGram needs your own API ID and API hash. Get them at my.telegram.org → API development tools (log in with your number, create an app with any name) and paste them here. They are stored on this device only."), 15, 0xFF8E8E93), 10);
        TextView link = text(t("Открыть my.telegram.org", "Open my.telegram.org"), 16, 0xFF3390EC);
        link.setPadding(dp(12), dp(12), dp(12), dp(12));
        link.setOnClickListener(v -> {
            try {
                startActivity(new Intent(Intent.ACTION_VIEW, Uri.parse("https://my.telegram.org/apps")));
            } catch (Exception e) {
                showError("my.telegram.org/apps");
            }
        });
        add(layout, link, 4);

        id = field("API ID (1234567)", InputType.TYPE_CLASS_NUMBER, EditorInfo.IME_ACTION_NEXT);
        add(layout, id, 8);
        hash = field("API Hash (0123456789abcdef…)", InputType.TYPE_CLASS_TEXT | InputType.TYPE_TEXT_FLAG_NO_SUGGESTIONS | InputType.TYPE_TEXT_VARIATION_VISIBLE_PASSWORD, EditorInfo.IME_ACTION_DONE);
        hash.setOnEditorActionListener((v, action, event) -> {
            save();
            return true;
        });
        add(layout, hash, 12);
        error = text("", 14, 0xFFFF3B30);
        error.setVisibility(View.GONE);
        add(layout, error, 12);

        TextView button = text(t("Сохранить и продолжить", "Save and Continue"), 17, Color.WHITE);
        button.setTypeface(Typeface.DEFAULT_BOLD);
        button.setPadding(0, dp(14), 0, dp(14));
        button.setBackground(round(0xFF3390EC, 12));
        button.setOnClickListener(v -> save());
        add(layout, button, 16);
        if (AstraApiKeys.exist(this)) {
            TextView cancel = text(t("Отмена", "Cancel"), 16, 0xFF3390EC);
            cancel.setPadding(dp(12), dp(14), dp(12), dp(14));
            cancel.setOnClickListener(v -> finish());
            add(layout, cancel, 4);
        }
        setContentView(scroll);
    }

    private void save() {
        int value = AstraApiKeys.parseId(id.getText().toString());
        if (value <= 0) {
            showError(t("API ID — это число, например 1234567.", "The API ID is a number, like 1234567."));
            return;
        }
        if (!AstraApiKeys.save(this, value, hash.getText().toString().trim())) {
            showError(t("API Hash — это 32 символа: цифры и буквы a–f.", "The API hash is 32 characters: digits and letters a–f."));
            return;
        }
        // Whatever already started did so with the old keys.
        AstraGram.restart(this);
    }

    private void showError(String text) {
        error.setText(text);
        error.setVisibility(View.VISIBLE);
    }

    private static void add(LinearLayout layout, View view, int top) {
        LinearLayout.LayoutParams params = new LinearLayout.LayoutParams(ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.WRAP_CONTENT);
        params.topMargin = Math.round(top * layout.getResources().getDisplayMetrics().density);
        layout.addView(view, params);
    }

    private TextView text(String value, int size, int color) {
        TextView view = new TextView(this);
        view.setText(value);
        view.setTextSize(size);
        view.setTextColor(color);
        view.setGravity(Gravity.CENTER);
        return view;
    }

    private EditText field(String hint, int type, int action) {
        EditText view = new EditText(this);
        view.setHint(hint);
        view.setInputType(type);
        view.setImeOptions(action);
        view.setSingleLine(true);
        view.setTypeface(Typeface.MONOSPACE);
        view.setTextSize(16);
        view.setTextColor(dark ? Color.WHITE : Color.BLACK);
        view.setHintTextColor(0xFF8E8E93);
        view.setPadding(dp(14), dp(14), dp(14), dp(14));
        view.setBackground(round(dark ? 0xFF2C2C2E : Color.WHITE, 10));
        return view;
    }

    private GradientDrawable round(int color, int radius) {
        GradientDrawable drawable = new GradientDrawable();
        drawable.setColor(color);
        drawable.setCornerRadius(dp(radius));
        return drawable;
    }
}
