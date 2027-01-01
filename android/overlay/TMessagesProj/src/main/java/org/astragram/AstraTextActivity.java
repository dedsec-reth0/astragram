package org.astragram;

import android.app.Activity;
import android.content.Context;
import android.content.Intent;
import android.text.TextUtils;
import android.text.method.LinkMovementMethod;
import android.util.TypedValue;
import android.view.Gravity;
import android.view.View;
import android.widget.FrameLayout;
import android.widget.TextView;

import org.telegram.messenger.AndroidUtilities;
import org.telegram.messenger.ApplicationLoader;
import org.telegram.messenger.FileLog;
import org.telegram.messenger.LocaleController;
import org.telegram.messenger.R;
import org.telegram.ui.ActionBar.ActionBar;
import org.telegram.ui.ActionBar.ActionBarMenuItem;
import org.telegram.ui.ActionBar.BaseFragment;
import org.telegram.ui.ActionBar.SimpleActionBarMenu;
import org.telegram.ui.Components.LayoutHelper;
import org.telegram.ui.Components.RadialProgressView;
import org.telegram.ui.Components.UItem;
import org.telegram.ui.ActionBar.Theme;

import java.io.File;
import java.io.FileOutputStream;
import java.nio.charset.StandardCharsets;

/** Shows a text, for reading, copying and sharing. */
public class AstraTextActivity extends AstraPage {
    private static final int COPY = 1;
    private static final int SHARE = 2;
    /** A longer text does not fit into an intent, so it is shared as a file. */
    private static final int LONGEST_SHARED = 50000;

    private final CharSequence title;
    private CharSequence text;
    private boolean loading;
    private boolean failed;
    private FrameLayout content;
    private TextView textView;
    private RadialProgressView progress;
    private ActionBarMenuItem copyItem;
    private ActionBarMenuItem shareItem;

    public AstraTextActivity(CharSequence title, CharSequence text) {
        this.title = title;
        this.text = text;
    }

    public interface Loader {
        void load(AstraAI.Callback callback);
    }

    /** A screen whose text is still on its way. */
    public static void load(BaseFragment from, CharSequence title, Loader loader) {
        AstraTextActivity screen = new AstraTextActivity(title, null);
        screen.loading = true;
        from.presentFragment(screen);
        loader.load((text, error) -> {
            screen.loading = false;
            screen.failed = text == null;
            screen.text = text != null ? text : error != null ? error : AstraStrings.t("Что-то пошло не так", "Something went wrong");
            screen.show();
        });
    }

    @Override
    protected CharSequence getTitle() {
        return title;
    }

    @Override
    public View createView(Context context) {
        textView = new TextView(context);
        textView.setTextSize(TypedValue.COMPLEX_UNIT_DIP, 16);
        textView.setLinkTextColor(Theme.getColor(Theme.key_windowBackgroundWhiteLinkText));
        textView.setTextIsSelectable(true);
        textView.setMovementMethod(LinkMovementMethod.getInstance());
        textView.setPadding(AndroidUtilities.dp(20), AndroidUtilities.dp(14), AndroidUtilities.dp(20), AndroidUtilities.dp(16));
        progress = new RadialProgressView(context);
        progress.setSize(AndroidUtilities.dp(32));
        content = new FrameLayout(context);
        content.addView(textView, LayoutHelper.createFrame(LayoutHelper.MATCH_PARENT, LayoutHelper.WRAP_CONTENT));
        content.addView(progress, LayoutHelper.createFrame(48, 48, Gravity.CENTER));
        super.createView(context);
        SimpleActionBarMenu menu = simpleActionBar.createMenu();
        copyItem = menu.addItem(COPY, R.drawable.msg_copy);
        copyItem.setContentDescription(LocaleController.getString(R.string.Copy));
        shareItem = menu.addItem(SHARE, R.drawable.msg_share);
        shareItem.setContentDescription(LocaleController.getString(R.string.ShareFile));
        simpleActionBar.setActionBarMenuOnItemClick(new ActionBar.ActionBarMenuOnItemClick() {
            @Override
            public void onItemClick(int id) {
                if (id == -1) {
                    finishFragment();
                } else if (id == COPY && isReady()) {
                    AstraUI.copy(AstraTextActivity.this, text);
                } else if (id == SHARE && isReady()) {
                    share();
                }
            }
        });
        show();
        return fragmentView;
    }

    private boolean isReady() {
        return !loading && !failed && !TextUtils.isEmpty(text);
    }

    private void show() {
        if (textView == null) {
            return;
        }
        content.setMinimumHeight(loading ? AndroidUtilities.dp(120) : 0);
        progress.setVisibility(loading ? View.VISIBLE : View.GONE);
        textView.setVisibility(loading ? View.GONE : View.VISIBLE);
        textView.setTextColor(Theme.getColor(failed ? Theme.key_text_RedRegular : isReady() ? Theme.key_windowBackgroundWhiteBlackText : Theme.key_windowBackgroundWhiteGrayText));
        textView.setText(isReady() || failed ? text : AstraStrings.t("Пусто", "Empty"));
        for (ActionBarMenuItem item : new ActionBarMenuItem[]{copyItem, shareItem}) {
            item.setEnabled(isReady());
            item.setAlpha(isReady() ? 1f : 0.4f);
        }
    }

    private void share() {
        Activity activity = getParentActivity();
        if (activity == null) {
            return;
        }
        try {
            Intent intent = new Intent(Intent.ACTION_SEND).setType("text/plain");
            if (text.length() > LONGEST_SHARED) {
                File directory = new File(ApplicationLoader.applicationContext.getCacheDir(), "sharing");
                directory.mkdirs();
                File file = new File(directory, "AstraGram.txt");
                try (FileOutputStream output = new FileOutputStream(file)) {
                    output.write(text.toString().getBytes(StandardCharsets.UTF_8));
                }
                intent.putExtra(Intent.EXTRA_STREAM, AstraMessageMenu.uri(file)).addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION);
            } else {
                intent.putExtra(Intent.EXTRA_TEXT, text.toString());
            }
            activity.startActivity(Intent.createChooser(intent, title));
        } catch (Throwable e) {
            FileLog.e(e);
            AstraUI.toast(this, AstraStrings.t("Не получилось поделиться", "Could not share"));
        }
    }

    @Override
    protected void rows() {
        items.add(UItem.asCustom(1, content));
        footer(null);
    }
}
