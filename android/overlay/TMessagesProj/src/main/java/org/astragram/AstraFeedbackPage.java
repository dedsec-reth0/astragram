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

import org.json.JSONObject;
import org.telegram.messenger.AndroidUtilities;
import org.telegram.messenger.UserConfig;
import org.telegram.messenger.UserObject;
import org.telegram.messenger.browser.Browser;
import org.telegram.tgnet.TLRPC;
import org.telegram.ui.ActionBar.ActionBar;
import org.telegram.ui.ActionBar.BaseFragment;
import org.telegram.ui.Components.UItem;
import org.telegram.ui.ActionBar.Theme;

/** A bug report or an idea for the developer. The sender's account goes along only when they allow it. */
class AstraFeedbackPage extends AstraPage {
    private static final int SEND = 1;
    private boolean idea;
    private boolean sending;
    private boolean include;
    private EditText field;

    AstraFeedbackPage(boolean idea) {
        this.idea = idea;
    }

    @Override
    protected CharSequence getTitle() {
        return AstraStrings.t("Ошибки и идеи", "Bugs and Ideas");
    }

    @Override
    public View createView(Context context) {
        field = new EditText(context);
        field.setTextSize(TypedValue.COMPLEX_UNIT_DIP, 16);
        field.setTextColor(Theme.getColor(Theme.key_windowBackgroundWhiteBlackText));
        field.setHintTextColor(Theme.getColor(Theme.key_windowBackgroundWhiteHintText));
        field.setBackground(null);
        field.setGravity(Gravity.TOP | Gravity.LEFT);
        field.setInputType(InputType.TYPE_CLASS_TEXT | InputType.TYPE_TEXT_FLAG_MULTI_LINE | InputType.TYPE_TEXT_FLAG_CAP_SENTENCES);
        field.setFilters(new InputFilter[]{new InputFilter.LengthFilter(3000)});
        field.setPadding(AndroidUtilities.dp(20), AndroidUtilities.dp(14), AndroidUtilities.dp(20), AndroidUtilities.dp(14));
        field.setMinHeight(AndroidUtilities.dp(180));
        field.addTextChangedListener(new android.text.TextWatcher() {
            @Override
            public void beforeTextChanged(CharSequence s, int start, int count, int after) {
            }

            @Override
            public void onTextChanged(CharSequence s, int start, int before, int count) {
            }

            @Override
            public void afterTextChanged(android.text.Editable s) {
                updateSend();
            }
        });
        super.createView(context);
        simpleActionBar.createDoneButton(SEND, AstraStrings.t("Отправить", "Send"));
        updateSend();
        simpleActionBar.setActionBarMenuOnItemClick(new ActionBar.ActionBarMenuOnItemClick() {
            @Override
            public void onItemClick(int id) {
                if (id == -1) {
                    finishFragment();
                } else if (id == SEND) {
                    send();
                }
            }
        });
        return fragmentView;
    }

    private boolean canSend() {
        return !sending && field.getText().toString().trim().length() >= 3;
    }

    private void updateSend() {
        if (simpleActionBar != null && simpleActionBar.getDoneButton() != null) {
            simpleActionBar.getDoneButton().setActive(canSend(), true);
        }
    }

    @Override
    public void onTransitionAnimationEnd(boolean isOpen, boolean backward) {
        super.onTransitionAnimationEnd(isOpen, backward);
        if (isOpen && !backward && field != null) {
            field.requestFocus();
            AndroidUtilities.showKeyboard(field);
        }
    }

    private void kind(int id, String title, boolean value) {
        items.add(UItem.asRadio(id, title).setChecked(idea == value));
    }

    @Override
    protected void rows() {
        header(AstraStrings.t("О чём", "About"));
        kind(1, AstraStrings.t("Ошибка", "Bug"), false);
        kind(2, AstraStrings.t("Идея", "Idea"), true);
        footer(null);
        field.setHint(idea ? AstraStrings.t("Что добавить или улучшить в AstraGram?", "What should AstraGram add or improve?")
            : AstraStrings.t("Что случилось? Что вы делали перед этим и что ожидали увидеть?", "What happened? What did you do before, and what did you expect?"));
        items.add(UItem.asCustom(3, field));
        footer(null);
        check(AstraStrings.t("Указать мой аккаунт для ответа", "Include my account for a reply"), include, () -> {
            include = !include;
            update();
        });
        footer(AstraStrings.t("Вместе с текстом уйдут версия AstraGram, модель телефона и версия Android — так ошибку легче найти. Переписка и номер телефона не отправляются. С аккаунтом разработчик сможет ответить вам в боте @",
            "Along with the text go the AstraGram version, the phone model and the Android version, so the bug is easier to find. No chats and no phone number are sent. With your account the developer can reply to you in @") + AstraBot.username() + ".");
    }

    @Override
    protected void onClick(UItem item, View view, int position, float x, float y) {
        if (item.id == 1 || item.id == 2) {
            idea = item.id == 2;
            update();
        } else {
            super.onClick(item, view, position, x, y);
        }
    }

    private void send() {
        String text = field.getText().toString().trim();
        if (!canSend()) {
            return;
        }
        if (!AstraBot.isAvailable()) {
            AstraUI.toast(this, AstraStrings.t("Подключение к серверу AstraGram выключено", "The connection to the AstraGram server is off"));
            return;
        }
        sending = true;
        updateSend();
        JSONObject body = AstraBot.json("kind", idea ? "idea" : "bug", "text", text, "version", "AstraGram Android " + AstraVersion.NAME, "build", String.valueOf(AstraVersion.CODE),
            "os", "Android " + Build.VERSION.RELEASE, "device", Build.MANUFACTURER + " " + Build.MODEL);
        String token = "";
        TLRPC.User user = UserConfig.getInstance(currentAccount).getCurrentUser();
        if (include && user != null && !AstraBot.isTest(currentAccount)) {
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
            updateSend();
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
        AstraUI.choose(fragment.getParentActivity(), AstraStrings.t("Поддержать AstraGram звёздами", "Support AstraGram with Stars"), AstraStrings.t("AstraGram бесплатный и делается в свободное время. Поддержка звёздами Telegram помогает выпускать обновления. Спасибо!",
            "AstraGram is free and made in spare time. Support in Telegram Stars helps ship updates. Thank you!"), options, null, -1, index -> {
            if (index < sums.length) {
                donate(fragment, sums[index]);
                return;
            }
            AstraUI.inputNumber(fragment.getParentActivity(), AstraStrings.t("Сколько звёзд?", "How many stars?"), "1–10000", 0, value -> {
                int stars = value.length() > 5 ? 0 : org.telegram.messenger.Utilities.parseInt(value);
                if (stars >= 1 && stars <= 10000) {
                    donate(fragment, stars);
                } else {
                    AstraUI.toast(fragment, AstraStrings.t("От 1 до 10000 звёзд", "From 1 to 10,000 Stars"));
                }
            });
        });
    }

    private static void donate(BaseFragment fragment, int stars) {
        org.telegram.ui.ActionBar.AlertDialog spinner = AstraUI.spinner(fragment);
        AstraBot.call("/api/donate", "", AstraBot.json("stars", stars, "lang", AstraStrings.t("ru", "en")), false, (object, status) -> {
            AstraUI.hide(spinner);
            String link = object == null ? "" : object.optString("link");
            if (link.startsWith("https://t.me/") && fragment.getParentActivity() != null) {
                Browser.openUrl(fragment.getParentActivity(), link);
            } else {
                AstraUI.toast(fragment, AstraStrings.t("Не получилось открыть оплату. Попробуйте позже", "Couldn't open the payment. Try again later"));
            }
        });
    }
}
