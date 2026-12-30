package org.astragram;

import android.content.Context;
import android.os.Build;
import android.text.InputFilter;
import android.text.InputType;
import android.text.TextUtils;
import android.util.TypedValue;
import android.view.Gravity;
import android.view.View;
import android.widget.EditText;
import android.widget.LinearLayout;
import android.widget.TextView;

import org.json.JSONObject;
import org.telegram.messenger.AndroidUtilities;
import org.telegram.messenger.R;
import org.telegram.messenger.UserConfig;
import org.telegram.messenger.UserObject;
import org.telegram.messenger.browser.Browser;
import org.telegram.tgnet.TLRPC;
import org.telegram.ui.ActionBar.ActionBar;
import org.telegram.ui.ActionBar.BackDrawable;
import org.telegram.ui.ActionBar.BaseFragment;
import org.telegram.ui.ActionBar.Theme;
import org.telegram.ui.Cells.TextCheckCell;
import org.telegram.ui.Components.LayoutHelper;

/** A bug report or an idea for the developer. The sender's account goes along only when they allow it. */
class AstraFeedbackPage extends BaseFragment {
    private static final int SEND = 1;
    private boolean idea;
    private boolean sending;
    private EditText field;
    private TextCheckCell include;
    private TextView bugTab;
    private TextView ideaTab;

    AstraFeedbackPage(boolean idea) {
        this.idea = idea;
    }

    @Override
    public View createView(Context context) {
        actionBar.setBackButtonDrawable(new BackDrawable(false));
        actionBar.setTitle(AstraStrings.t("Ошибки и идеи", "Bugs and Ideas"));
        actionBar.createMenu().addItem(SEND, R.drawable.ic_ab_done).setContentDescription(AstraStrings.t("Отправить", "Send"));
        actionBar.setActionBarMenuOnItemClick(new ActionBar.ActionBarMenuOnItemClick() {
            @Override
            public void onItemClick(int id) {
                if (id == -1) {
                    finishFragment();
                } else if (id == SEND) {
                    send();
                }
            }
        });
        LinearLayout layout = new LinearLayout(context);
        layout.setOrientation(LinearLayout.VERTICAL);
        layout.setBackgroundColor(Theme.getColor(Theme.key_windowBackgroundGray));
        LinearLayout tabs = new LinearLayout(context);
        bugTab = tab(context, tabs, AstraStrings.t("Ошибка", "Bug"), false);
        ideaTab = tab(context, tabs, AstraStrings.t("Идея", "Idea"), true);
        layout.addView(tabs, LayoutHelper.createLinear(LayoutHelper.MATCH_PARENT, 40, 16, 12, 16, 12));
        field = new EditText(context);
        field.setTextSize(TypedValue.COMPLEX_UNIT_DIP, 16);
        field.setTextColor(Theme.getColor(Theme.key_windowBackgroundWhiteBlackText));
        field.setHintTextColor(Theme.getColor(Theme.key_windowBackgroundWhiteHintText));
        field.setBackgroundColor(Theme.getColor(Theme.key_windowBackgroundWhite));
        field.setGravity(Gravity.TOP | Gravity.LEFT);
        field.setInputType(InputType.TYPE_CLASS_TEXT | InputType.TYPE_TEXT_FLAG_MULTI_LINE | InputType.TYPE_TEXT_FLAG_CAP_SENTENCES);
        field.setFilters(new InputFilter[]{new InputFilter.LengthFilter(3000)});
        field.setPadding(AndroidUtilities.dp(20), AndroidUtilities.dp(14), AndroidUtilities.dp(20), AndroidUtilities.dp(14));
        layout.addView(field, LayoutHelper.createLinear(LayoutHelper.MATCH_PARENT, 200));
        include = new TextCheckCell(context);
        include.setBackground(Theme.createSelectorWithBackgroundDrawable(Theme.getColor(Theme.key_windowBackgroundWhite), Theme.getColor(Theme.key_listSelector)));
        include.setTextAndCheck(AstraStrings.t("Указать мой аккаунт для ответа", "Include my account for a reply"), false, false);
        include.setOnClickListener(v -> include.setChecked(!include.isChecked()));
        layout.addView(include, LayoutHelper.createLinear(LayoutHelper.MATCH_PARENT, LayoutHelper.WRAP_CONTENT, 0, 12, 0, 0));
        select(idea);
        return fragmentView = layout;
    }

    private TextView tab(Context context, LinearLayout tabs, String title, boolean value) {
        TextView view = new TextView(context);
        view.setText(title);
        view.setTextSize(TypedValue.COMPLEX_UNIT_DIP, 15);
        view.setTypeface(AndroidUtilities.bold());
        view.setGravity(Gravity.CENTER);
        view.setOnClickListener(v -> select(value));
        tabs.addView(view, LayoutHelper.createLinear(0, LayoutHelper.MATCH_PARENT, 1f));
        return view;
    }

    private void select(boolean value) {
        idea = value;
        for (TextView view : new TextView[]{bugTab, ideaTab}) {
            boolean selected = (view == ideaTab) == idea;
            view.setTextColor(Theme.getColor(selected ? Theme.key_featuredStickers_buttonText : Theme.key_windowBackgroundWhiteGrayText));
            view.setBackground(selected ? Theme.createRoundRectDrawable(AndroidUtilities.dp(10), Theme.getColor(Theme.key_featuredStickers_addButton)) : null);
        }
        field.setHint(idea ? AstraStrings.t("Что добавить или улучшить в AstraGram?", "What should AstraGram add or improve?")
            : AstraStrings.t("Что случилось? Что вы делали перед этим и что ожидали увидеть?", "What happened? What did you do before, and what did you expect?"));
    }

    private void send() {
        String text = field.getText().toString().trim();
        if (sending || text.length() < 3) {
            return;
        }
        if (!AstraBot.isAvailable()) {
            AstraUI.toast(this, AstraStrings.t("Подключение к серверу AstraGram выключено", "The connection to the AstraGram server is off"));
            return;
        }
        sending = true;
        JSONObject body = AstraBot.json("kind", idea ? "idea" : "bug", "text", text, "version", "AstraGram Android " + AstraVersion.NAME, "build", String.valueOf(AstraVersion.CODE),
            "os", "Android " + Build.VERSION.RELEASE, "device", Build.MANUFACTURER + " " + Build.MODEL);
        String token = "";
        TLRPC.User user = UserConfig.getInstance(currentAccount).getCurrentUser();
        if (include.isChecked() && user != null && !AstraBot.isTest(currentAccount)) {
            try {
                body.put("userId", user.id).put("name", UserObject.getUserName(user));
                String username = UserObject.getPublicUsername(user);
                if (!TextUtils.isEmpty(username)) {
                    body.put("username", username);
                }
            } catch (Exception ignore) {
            }
            token = AstraBot.token(user.id);
        }
        AstraBot.call("/api/feedback", token, body, false, (object, status) -> {
            sending = false;
            if (object != null) {
                finishFragment();
                AstraUI.toast(AstraStrings.t("Спасибо! Сообщение отправлено разработчику", "Thank you! The message reached the developer"));
            } else {
                AstraUI.toast(this, status == 429 ? AstraStrings.t("Слишком много сообщений за час. Попробуйте позже", "Too many messages this hour. Try again later")
                    : AstraStrings.t("Не отправилось. Проверьте интернет и попробуйте ещё раз", "Not sent. Check the connection and try again"));
            }
        });
    }

    /** A donation in Telegram Stars: the server makes an invoice link, Telegram opens its own payment sheet for it. */
    static void donate(BaseFragment fragment) {
        int[] sums = {50, 100, 250, 500, 1000};
        String[] options = new String[sums.length + 1];
        for (int i = 0; i < sums.length; i++) {
            options[i] = sums[i] + " ⭐";
        }
        options[sums.length] = AstraStrings.t("Другая сумма", "Other Amount");
        AstraUI.choose(fragment.getParentActivity(), AstraStrings.t("Поддержать AstraGram звёздами", "Support AstraGram with Stars"), options, -1, index -> {
            if (index < sums.length) {
                donate(fragment, sums[index]);
                return;
            }
            AstraUI.inputNumber(fragment.getParentActivity(), AstraStrings.t("Сколько звёзд?", "How many stars?"), "1–10000", 0, value -> {
                try {
                    int stars = Integer.parseInt(value.trim());
                    if (stars >= 1 && stars <= 10000) {
                        donate(fragment, stars);
                    }
                } catch (NumberFormatException ignore) {
                }
            });
        });
    }

    private static void donate(BaseFragment fragment, int stars) {
        AstraBot.call("/api/donate", "", AstraBot.json("stars", stars, "lang", AstraStrings.t("ru", "en")), false, (object, status) -> {
            String link = object == null ? "" : object.optString("link");
            if (link.startsWith("https://t.me/") && fragment.getParentActivity() != null) {
                Browser.openUrl(fragment.getParentActivity(), link);
            } else {
                AstraUI.toast(fragment, AstraStrings.t("Не получилось открыть оплату. Попробуйте позже", "Couldn't open the payment. Try again later"));
            }
        });
    }
}
