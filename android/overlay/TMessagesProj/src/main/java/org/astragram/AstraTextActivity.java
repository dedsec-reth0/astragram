package org.astragram;

import android.content.Context;
import android.text.method.LinkMovementMethod;
import android.util.TypedValue;
import android.view.View;
import android.widget.FrameLayout;
import android.widget.ScrollView;
import android.widget.TextView;

import org.telegram.messenger.AndroidUtilities;
import org.telegram.messenger.R;
import org.telegram.ui.ActionBar.ActionBar;
import org.telegram.ui.ActionBar.BackDrawable;
import org.telegram.ui.ActionBar.BaseFragment;
import org.telegram.ui.ActionBar.Theme;

/** Shows a text, for reading and copying. */
public class AstraTextActivity extends BaseFragment {
    private final CharSequence title;
    private CharSequence text;
    private TextView textView;

    public AstraTextActivity(CharSequence title, CharSequence text) {
        this.title = title;
        this.text = text;
    }

    public interface Loader {
        void load(AstraAI.Callback callback);
    }

    /** A screen whose text is still on its way. */
    public static void load(BaseFragment from, CharSequence title, Loader loader) {
        AstraTextActivity screen = new AstraTextActivity(title, AstraStrings.t("Загрузка…", "Loading…"));
        from.presentFragment(screen);
        loader.load((text, error) -> screen.setText(text != null ? text : error));
    }

    public void setText(CharSequence value) {
        text = value;
        if (textView != null) {
            textView.setText(value);
        }
    }

    @Override
    public View createView(Context context) {
        actionBar.setBackButtonDrawable(new BackDrawable(false));
        actionBar.setTitle(title);
        actionBar.setAllowOverlayTitle(true);
        actionBar.createMenu().addItem(1, R.drawable.msg_copy);
        actionBar.setActionBarMenuOnItemClick(new ActionBar.ActionBarMenuOnItemClick() {
            @Override
            public void onItemClick(int id) {
                if (id == -1) {
                    finishFragment();
                } else if (id == 1) {
                    AstraUI.copy(AstraTextActivity.this, text);
                }
            }
        });
        FrameLayout layout = new FrameLayout(context);
        layout.setBackgroundColor(Theme.getColor(Theme.key_windowBackgroundWhite));
        ScrollView scroll = new ScrollView(context);
        textView = new TextView(context);
        textView.setTextSize(TypedValue.COMPLEX_UNIT_DIP, 16);
        textView.setTextColor(Theme.getColor(Theme.key_windowBackgroundWhiteBlackText));
        textView.setLinkTextColor(Theme.getColor(Theme.key_windowBackgroundWhiteLinkText));
        textView.setTextIsSelectable(true);
        textView.setMovementMethod(LinkMovementMethod.getInstance());
        textView.setPadding(AndroidUtilities.dp(20), AndroidUtilities.dp(16), AndroidUtilities.dp(20), AndroidUtilities.dp(32) + AndroidUtilities.navigationBarHeight);
        textView.setText(text);
        scroll.addView(textView);
        layout.addView(scroll, AstraUI.match());
        return fragmentView = layout;
    }
}
