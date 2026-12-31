package org.astragram;

import static org.telegram.messenger.AndroidUtilities.dp;

import android.content.Context;
import android.graphics.Canvas;
import android.view.Gravity;
import android.view.View;
import android.widget.FrameLayout;
import android.widget.LinearLayout;
import android.widget.ScrollView;
import android.widget.TextView;

import org.json.JSONObject;
import org.telegram.messenger.AndroidUtilities;
import org.telegram.messenger.UserObject;
import org.telegram.messenger.browser.Browser;
import org.telegram.tgnet.TLRPC;
import org.telegram.ui.ActionBar.BaseFragment;
import org.telegram.ui.ActionBar.BottomSheet;
import org.telegram.ui.ActionBar.Theme;
import org.telegram.ui.Cells.RadioColorCell;
import org.telegram.ui.Components.AvatarDrawable;
import org.telegram.ui.Components.BackupImageView;
import org.telegram.ui.Components.LayoutHelper;
import org.telegram.ui.Stories.recorder.ButtonWithCounterView;

/** AstraGram Plus for somebody else: what it costs, and Telegram's payment. The server says whether they can be given it. */
class AstraPlusGift {
    private final BaseFragment from;
    private final int account;
    private final TLRPC.User user;
    private final BottomSheet sheet;
    private final RadioColorCell[] options = new RadioColorCell[2];
    private final TextView footer;
    private final ButtonWithCounterView button;
    private boolean isYear = true, isPaying;
    private int month, year, given;

    static void pick(BaseFragment from) {
        AstraGiftShop.pickUser(from, user -> open(from, user));
    }

    static void open(BaseFragment from, TLRPC.User user) {
        if (from.getParentActivity() == null) {
            return;
        }
        if (user.bot || user.deleted || user.id == 777000 || UserObject.isUserSelf(user)) {
            AstraUI.toast(from, AstraStrings.plusGiftOnlyPeople());
            return;
        }
        if (!AstraBot.isLinked(from.getCurrentAccount())) {
            AstraPlus.connect(from, () -> open(from, user));
            return;
        }
        new AstraPlusGift(from, user);
    }

    private AstraPlusGift(BaseFragment from, TLRPC.User user) {
        this.from = from;
        this.user = user;
        account = from.getCurrentAccount();
        Context context = from.getParentActivity();
        LinearLayout layout = new LinearLayout(context);
        layout.setOrientation(LinearLayout.VERTICAL);
        layout.setPadding(0, dp(24), 0, dp(8));

        AstraPlusArt.Frame ring = new AstraPlusArt.Frame();
        FrameLayout top = new FrameLayout(context) {
            @Override
            protected void dispatchDraw(Canvas canvas) {
                super.dispatchDraw(canvas);
                ring.draw(canvas, "neon", getWidth() / 2f, getHeight() / 2f, dp(50), 1);
                postInvalidateOnAnimation();
            }
        };
        BackupImageView avatar = new BackupImageView(context);
        avatar.setRoundRadius(dp(50));
        avatar.setForUserOrChat(user, new AvatarDrawable(user));
        top.addView(avatar, LayoutHelper.createFrame(100, 100, Gravity.CENTER));
        layout.addView(top, LayoutHelper.createLinear(LayoutHelper.MATCH_PARENT, 116));

        String name = UserObject.getFirstName(user);
        layout.addView(label(context, AstraStrings.plusGiftTitle(), 22, Theme.key_windowBackgroundWhiteBlackText, true), LayoutHelper.createLinear(LayoutHelper.MATCH_PARENT, LayoutHelper.WRAP_CONTENT, 24, 12, 24, 0));
        layout.addView(label(context, AstraStrings.t("Кому: " + name + ". Значок, цвета имени, рамка, эффекты, фон профиля и личный номер.", "To: " + name + ". A badge, name colors, a frame, effects, a profile background and a personal number."), 15, Theme.key_windowBackgroundWhiteGrayText, false), LayoutHelper.createLinear(LayoutHelper.MATCH_PARENT, LayoutHelper.WRAP_CONTENT, 24, 6, 24, 12));
        for (int i = 0; i < 2; i++) {
            boolean isYear = i == 0;
            RadioColorCell cell = options[i] = new RadioColorCell(context);
            cell.setCheckColor(Theme.getColor(Theme.key_radioBackground), Theme.getColor(Theme.key_dialogRadioBackgroundChecked));
            cell.setBackground(Theme.createSelectorDrawable(Theme.getColor(Theme.key_listSelector), Theme.RIPPLE_MASK_ALL));
            cell.setOnClickListener(v -> {
                if (!isPaying) {
                    this.isYear = isYear;
                    update();
                }
            });
            layout.addView(cell);
        }
        footer = label(context, AstraStrings.plusLoading(), 13, Theme.key_windowBackgroundWhiteGrayText, false);
        layout.addView(footer, LayoutHelper.createLinear(LayoutHelper.MATCH_PARENT, LayoutHelper.WRAP_CONTENT, 24, 10, 24, 14));
        button = new ButtonWithCounterView(context, null);
        button.setText(AstraStrings.plusGift(), false);
        button.setEnabled(false);
        button.setOnClickListener(v -> pay());
        layout.addView(button, LayoutHelper.createLinear(LayoutHelper.MATCH_PARENT, 48, 16, 0, 16, 8));

        ScrollView scroll = new ScrollView(context);
        scroll.addView(layout);
        BottomSheet.Builder builder = new BottomSheet.Builder(context);
        builder.setCustomView(scroll);
        sheet = builder.create();
        from.showDialog(sheet);
        update();
        load();
    }

    private static TextView label(Context context, CharSequence text, int size, int color, boolean bold) {
        TextView view = new TextView(context);
        view.setText(text);
        view.setTextSize(size);
        view.setTextColor(Theme.getColor(color));
        view.setGravity(Gravity.CENTER);
        if (bold) {
            view.setTypeface(AndroidUtilities.bold());
        }
        return view;
    }

    private void load() {
        AstraPlus.request(account, AstraBot.json("giftTo", user.id, "lang", AstraStrings.t("ru", "en")), (state, object, status) -> {
            JSONObject gift = object == null ? null : object.optJSONObject("gift"), prices = object == null ? null : object.optJSONObject("prices");
            if (gift == null || prices == null || prices.optInt("month") <= 0 || prices.optInt("year") <= 0) {
                unavailable(object == null ? "" : object.optString("message"));
                return;
            }
            String problem = AstraPlusArt.string(gift, "problem");
            if (problem != null) {
                unavailable(problem);
                return;
            }
            month = prices.optInt("month");
            year = prices.optInt("year");
            given = gift.optInt("given");
            update();
        });
    }

    private void unavailable(String message) {
        month = year = 0;
        update();
        footer.setText(message.isEmpty() ? AstraStrings.plusFailed() : message);
    }

    private void update() {
        boolean ready = month > 0;
        int discount = ready ? (month * 12 - year) * 100 / (month * 12) : 0;
        options[0].setTextAndValue(AstraStrings.plusGiftYear() + (ready ? " · " + year + " ⭐️" + (discount > 0 ? "  −" + discount + "%" : "") : ""), isYear);
        options[1].setTextAndValue(AstraStrings.plusGiftMonth() + (ready ? " · " + month + " ⭐️" : ""), !isYear);
        options[0].setVisibility(ready ? View.VISIBLE : View.GONE);
        options[1].setVisibility(ready ? View.VISIBLE : View.GONE);
        if (ready) {
            footer.setText(AstraStrings.plusGiftHint());
            String price = (isYear ? year : month) + " ⭐️";
            button.setText(AstraStrings.t("Подарить за " + price, "Give for " + price), true);
        }
        button.setEnabled(ready && !isPaying);
    }

    private void pay() {
        if (isPaying || month <= 0) {
            return;
        }
        isPaying = true;
        button.setLoading(true);
        AstraPlus.request(account, AstraBot.json("giftTo", user.id, "buy", isYear ? "year" : "month", "lang", AstraStrings.t("ru", "en")), (state, object, status) -> {
            isPaying = false;
            button.setLoading(false);
            String link = object == null ? "" : object.optString("link");
            if (!link.startsWith("https://t.me/")) {
                unavailable(object == null ? "" : object.optString("message"));
                return;
            }
            sheet.dismiss();
            Browser.openUrl(from.getParentActivity(), link);
            await(account, user, given, 0);
        });
    }

    /** Asks the server until it knows of one more gift to this person: it learns of the payment from Telegram. */
    private static void await(int account, TLRPC.User user, int given, int attempt) {
        // About three minutes; the bot tells of the gift in any case.
        if (attempt >= 60) {
            return;
        }
        AndroidUtilities.runOnUIThread(() -> AstraPlus.request(account, AstraBot.json("gifted", user.id), (state, object, status) -> {
            JSONObject gift = object == null ? null : object.optJSONObject("gift");
            if (gift != null && gift.optInt("given") > given) {
                String name = UserObject.getFirstName(user);
                AstraUI.done(AstraUI.fragment(), AstraStrings.t("Plus подарен! Получатель: " + name, "Plus is given to " + name + "!"));
            } else {
                await(account, user, given, attempt + 1);
            }
        }), 3000);
    }
}
