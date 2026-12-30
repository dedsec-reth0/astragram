package org.astragram;

import android.content.Context;
import android.graphics.drawable.GradientDrawable;
import android.text.InputType;
import android.util.TypedValue;
import android.view.Gravity;
import android.view.View;
import android.widget.FrameLayout;
import android.widget.LinearLayout;
import android.widget.TextView;

import org.json.JSONArray;
import org.json.JSONObject;
import org.telegram.messenger.AndroidUtilities;
import org.telegram.messenger.ChatObject;
import org.telegram.messenger.LocaleController;
import org.telegram.messenger.R;
import org.telegram.messenger.UserObject;
import org.telegram.tgnet.TLRPC;
import org.telegram.ui.ActionBar.BaseFragment;
import org.telegram.ui.ActionBar.Theme;
import org.telegram.ui.ChatActivity;
import org.telegram.ui.Components.LayoutHelper;
import org.telegram.ui.Components.UItem;
import org.telegram.ui.QrShare.QrShareActivity;
import org.telegram.ui.Stories.recorder.ButtonWithCounterView;

import java.util.ArrayList;

/** Money: the play Gram of AstraGram, its transfers, and the values people set for themselves. */
public class AstraMoney extends AstraPage {
    private boolean collectibles;
    private final Runnable changed = this::update;

    @Override
    public boolean onFragmentCreate() {
        AstraGifts.listeners.add(changed);
        if (AstraBot.isLinked(currentAccount)) {
            AstraGifts.request(currentAccount, new JSONObject(), new long[0], (object, status) -> {});
        }
        return super.onFragmentCreate();
    }

    @Override
    public void onFragmentDestroy() {
        AstraGifts.listeners.remove(changed);
        super.onFragmentDestroy();
    }

    @Override
    protected CharSequence getTitle() {
        return "Money";
    }

    private View card() {
        Context context = getContext();
        LinearLayout layout = new LinearLayout(context);
        layout.setOrientation(LinearLayout.VERTICAL);
        FrameLayout card = new FrameLayout(context);
        GradientDrawable background = new GradientDrawable(GradientDrawable.Orientation.TL_BR, new int[]{0xff2a7bf0, 0xff5b4bd8, 0xff8f3fd0});
        background.setCornerRadius(AndroidUtilities.dp(20));
        card.setBackground(background);
        TextView title = new TextView(context);
        title.setText("AstraGram Money");
        title.setTextColor(0xccffffff);
        title.setTextSize(TypedValue.COMPLEX_UNIT_DIP, 15);
        card.addView(title, LayoutHelper.createFrame(LayoutHelper.WRAP_CONTENT, LayoutHelper.WRAP_CONTENT, Gravity.LEFT | Gravity.TOP, 20, 18, 20, 0));
        TextView balance = new TextView(context);
        balance.setText(AstraOwn.grams(AstraOwn.number(currentAccount, "wallet")) + " Gram");
        balance.setTextColor(0xffffffff);
        balance.setTypeface(AndroidUtilities.bold());
        balance.setTextSize(TypedValue.COMPLEX_UNIT_DIP, 32);
        balance.setSingleLine(true);
        balance.setAutoSizeTextTypeUniformWithConfiguration(14, 32, 1, TypedValue.COMPLEX_UNIT_DIP);
        card.addView(balance, LayoutHelper.createFrame(LayoutHelper.MATCH_PARENT, 46, Gravity.CENTER_VERTICAL, 20, 0, 20, 0));
        TextView name = new TextView(context);
        name.setText(UserObject.getUserName(getUserConfig().getCurrentUser()));
        name.setTextColor(0xccffffff);
        name.setTextSize(TypedValue.COMPLEX_UNIT_DIP, 14);
        card.addView(name, LayoutHelper.createFrame(LayoutHelper.WRAP_CONTENT, LayoutHelper.WRAP_CONTENT, Gravity.LEFT | Gravity.BOTTOM, 20, 0, 20, 16));
        layout.addView(card, LayoutHelper.createLinear(LayoutHelper.MATCH_PARENT, 170, 16, 14, 16, 12));
        LinearLayout buttons = new LinearLayout(context);
        ButtonWithCounterView topUp = new ButtonWithCounterView(context, false, null);
        topUp.setText(AstraStrings.moneyTopUp(), false);
        topUp.setOnClickListener(v -> topUpGram(this));
        ButtonWithCounterView send = new ButtonWithCounterView(context, null);
        send.setText(AstraStrings.moneySend(), false);
        send.setOnClickListener(v -> AstraGiftShop.pickUser(this, user -> send(this, user)));
        buttons.addView(topUp, LayoutHelper.createLinear(0, 48, 1f, 16, 0, 6, 14));
        buttons.addView(send, LayoutHelper.createLinear(0, 48, 1f, 6, 0, 16, 14));
        layout.addView(buttons);
        return layout;
    }

    @Override
    protected void rows() {
        items.add(UItem.asCustom(card()));
        items.add(UItem.asShadow(AstraStrings.moneyFooter()));
        button(collectibles ? AstraStrings.moneyCollectibles() : AstraStrings.moneyOperations(), collectibles ? AstraStrings.t("Показать операции", "Show transactions") : AstraStrings.t("Показать коллекционное", "Show collectibles"), () -> {
            collectibles = !collectibles;
            update();
        });
        if (collectibles) {
            collectibles();
        } else {
            operations();
        }
        items.add(UItem.asShadow(null));
        button(R.drawable.msg_qrcode, AstraStrings.moneyQrCode(), "", () -> {
            android.os.Bundle args = new android.os.Bundle();
            args.putLong("user_id", getUserConfig().getClientUserId());
            presentFragment(new QrShareActivity(args));
        });
        button(R.drawable.msg_premium_liststar, AstraStrings.starsHistory(), "⭐️ " + AstraOwn.grouped(AstraOwn.stars(currentAccount)), () -> presentFragment(new StarsHistory()));
        button(R.drawable.msg_edit, AstraStrings.ownProfileTitle(), "", () -> presentFragment(new Own()));
        items.add(UItem.asShadow(AstraStrings.moneyQrCodeText()));
    }

    private void operations() {
        JSONArray operations = AstraOwn.operations(currentAccount, "gram");
        if (operations.length() == 0) {
            footer(AstraStrings.moneyNoOperations());
        }
        for (int i = 0; i < operations.length(); i++) {
            JSONObject each = operations.optJSONObject(i);
            boolean minus = "sent".equals(each.optString("kind"));
            long user = each.optLong("user");
            String title = each.optBoolean("dice") ? (minus ? AstraStrings.t("Ставка на кубик", "Dice Stake") : AstraStrings.t("Выигрыш в кубик", "Dice Winnings")) : user == 0 ? AstraStrings.moneyToppedUp() : AstraOwn.userName(currentAccount, user);
            button(title, (minus ? "−" : "+") + AstraOwn.grams(each.optLong("amount")), () -> AstraUI.message(getParentActivity(), title, (minus ? "−" : "+") + AstraOwn.grams(each.optLong("amount")) + " Gram\n"
                + LocaleController.formatDateAudio(each.optInt("date"), false) + "\n\n" + AstraStrings.cardPlayGram()));
        }
    }

    private void collectibles() {
        JSONObject values = AstraOwn.values(currentAccount);
        boolean any = false;
        if (!values.optString("phone").isEmpty()) {
            any = true;
            button(values.optString("phone"), values.optLong("phonePrice") > 0 ? AstraOwn.grams(values.optLong("phonePrice")) + " TON" : "", () -> askPrice(this, AstraStrings.ownProfilePhonePrice(), values.optLong("phonePrice"),
                price -> AstraOwn.set(currentAccount, "phonePrice", price)));
        }
        JSONObject prices = values.optJSONObject("giftPrices");
        for (AstraGifts.Entry entry : AstraGifts.entries(currentAccount, getUserConfig().getClientUserId())) {
            if (entry.look != null) {
                any = true;
                long price = prices == null ? 0 : prices.optLong(entry.ref());
                button(AstraGiftSheet.title(currentAccount, entry), price > 0 ? AstraOwn.grams(price) + " TON" : "", () -> AstraGiftSheet.open(this, getUserConfig().getClientUserId(), entry.ref()));
            }
        }
        if (!any) {
            footer(AstraStrings.moneyNoCollectibles());
        }
    }

    // Stars and Gram.

    static void topUpStars(BaseFragment from, long needed) {
        int account = from.getCurrentAccount();
        long current = AstraOwn.stars(account);
        AstraUI.inputNumber(from.getParentActivity(), AstraStrings.ownProfileStars(), AstraStrings.t("Сколько звёзд AstraGram будет на балансе. Это не звёзды Telegram: за них берут подарки AstraGram.",
            "How many AstraGram Stars the balance has. These are not Telegram Stars: they buy AstraGram gifts."), Math.max(current, needed), text -> {
                Long value = AstraOwn.parse(text, 0, AstraOwn.MAX_STARS);
                if (value == null) {
                    AstraUI.toast(from, AstraStrings.ownProfileBadValue());
                    return;
                }
                long before = AstraOwn.stars(account);
                AstraOwn.set(account, "stars", value == 0 ? null : value);
                AstraOwn.noteStars(account, value > before ? "topUp" : "reduced", Math.abs(value - before), 0, null);
            });
    }

    private static void askDecimal(BaseFragment from, String title, String hint, String value, AstraUI.TextCallback callback) {
        AstraUI.input(from.getParentActivity(), title, hint, "", value, InputType.TYPE_CLASS_NUMBER | InputType.TYPE_NUMBER_FLAG_DECIMAL, 20, callback);
    }

    static void topUpGram(BaseFragment from) {
        askDecimal(from, AstraStrings.moneyTopUp(), AstraStrings.moneyTopUpHint(), "", text -> {
            Long amount = AstraOwn.parseGrams(text);
            if (amount == null || amount == 0) {
                AstraUI.toast(from, AstraStrings.ownProfileBadValue());
                return;
            }
            AstraOwn.topUp(from.getCurrentAccount(), amount);
            AstraGifts.sendProfile(from.getCurrentAccount());
        });
    }

    interface PriceCallback {
        void run(Long price);
    }

    static void askPrice(BaseFragment from, String title, long value, PriceCallback callback) {
        askDecimal(from, title, AstraStrings.ownProfilePriceHint(), value > 0 ? plain(value) : "", text -> {
            Long price = text.trim().isEmpty() ? (Long) 0L : AstraOwn.parseGrams(text);
            if (price == null) {
                AstraUI.toast(from, AstraStrings.ownProfileBadValue());
            } else {
                callback.run(price == 0 ? null : price);
            }
        });
    }

    private static String plain(long nano) {
        return nano <= 0 ? "" : AstraOwn.grams(nano).replace("\u00a0", "").replace(',', '.');
    }

    static void askGiftPrice(BaseFragment from, String ref) {
        int account = from.getCurrentAccount();
        JSONObject prices = AstraOwn.values(account).optJSONObject("giftPrices");
        JSONObject copy = prices == null ? new JSONObject() : prices;
        askPrice(from, AstraStrings.ownProfileGiftPrice(), copy.optLong(ref), price -> {
            try {
                copy.put(ref, price == null ? JSONObject.NULL : price);
            } catch (Exception ignore) {
            }
            if (price == null) {
                copy.remove(ref);
            }
            AstraOwn.set(account, "giftPrices", copy);
        });
    }

    /** Sends play Gram: the amount, the connection, a warning when AstraGram is not seen at the recipient's. */
    public static void send(BaseFragment from, TLRPC.User user) {
        int account = from.getCurrentAccount();
        String name = UserObject.getUserName(user);
        long balance = AstraOwn.number(account, "wallet");
        if (balance <= 0) {
            AstraUI.toast(from, AstraStrings.moneyEmpty());
            return;
        }
        askDecimal(from, AstraStrings.t("Отправить Gram: " + name, "Send Gram to " + name), AstraStrings.t("Доступно " + AstraOwn.grams(balance) + " Gram. ", AstraOwn.grams(balance) + " Gram available. ") + AstraStrings.cardPlayGram() + ".", "", text -> {
            Long amount = AstraOwn.parseGrams(text);
            if (amount == null || amount == 0) {
                AstraUI.toast(from, AstraStrings.ownProfileBadValue());
                return;
            }
            if (amount > AstraOwn.number(account, "wallet")) {
                AstraUI.toast(from, AstraStrings.moneyNotEnough());
                return;
            }
            AstraGiftSheet.connected(from, () -> AstraGifts.change(account, AstraBot.json("gramTo", user.id), new long[0], (result, answer) -> {
                if (answer != null && answer.optBoolean("gramReaches")) {
                    send(from, user, amount);
                    return;
                }
                AstraUI.confirm(from.getParentActivity(), AstraStrings.moneyMayNotReachTitle(), AstraStrings.t(
                    "AstraGram не видит, что " + name + " им пользуется. В обычном Telegram придёт только текст, без карточки и без Gram на балансе. Они появятся, если открыть этот аккаунт в новой версии AstraGram с подключённым сервером.",
                    "AstraGram does not see " + name + " using it. Telegram's own app gets only a text, with no card and no Gram on a balance. They appear once this account is opened in a new version of AstraGram with the server connected."),
                    AstraStrings.moneySendAnyway(), false, () -> send(from, user, amount));
            }));
        });
    }

    private static void send(BaseFragment from, TLRPC.User user, long amount) {
        int account = from.getCurrentAccount();
        if (!AstraOwn.takeGram(account, amount)) {
            AstraUI.toast(from, AstraStrings.moneyNotEnough());
            return;
        }
        AstraGifts.change(account, AstraBot.json("gram", AstraBot.json("to", user.id, "amount", "" + amount)), new long[0], (result, answer) -> {
            long id = answer == null ? 0 : answer.optLong("gram");
            if (id == 0) {
                AstraOwn.set(account, "wallet", AstraOwn.add(AstraOwn.number(account, "wallet"), amount));
                AstraUI.toast(from, result == AstraGifts.Result.LIMIT ? AstraStrings.moneyLimit() : AstraStrings.moneyFailed());
                return;
            }
            AstraOwn.noteGram(account, "sent", amount, user.id, false);
            AstraGifts.sendProfile(account);
            AstraGiftMessages.sendGram(account, user.id, id, amount);
            if (!(from instanceof ChatActivity && ((ChatActivity) from).getDialogId() == user.id)) {
                from.presentFragment(ChatActivity.of(user.id));
            }
        });
    }

    /** The history of AstraGram Stars. */
    static class StarsHistory extends AstraPage {
        @Override
        protected CharSequence getTitle() {
            return AstraStrings.starsHistory();
        }

        private String kind(String kind) {
            switch (kind) {
                case "topUp": return AstraStrings.moneyToppedUp();
                case "reduced": return AstraStrings.t("Баланс уменьшен", "Balance Lowered");
                case "bought": return AstraStrings.t("Покупка подарка", "Gift Purchase");
                case "given": return AstraStrings.t("Подарок человеку", "Gift to a Person");
                case "returned": return AstraStrings.t("Возврат за подарок", "Gift Refund");
                default: return AstraStrings.giftNumber();
            }
        }

        @Override
        protected void rows() {
            JSONArray list = AstraOwn.operations(currentAccount, "starsHistory");
            if (list.length() == 0) {
                footer(AstraStrings.starsHistoryEmpty());
                return;
            }
            for (int i = 0; i < list.length(); i++) {
                JSONObject each = list.optJSONObject(i);
                String kind = each.optString("kind");
                boolean plus = kind.equals("topUp") || kind.equals("returned");
                String amount = (plus ? "+" : "−") + AstraOwn.grouped(each.optLong("amount")) + " ⭐️";
                String title = each.optLong("user") == 0 ? kind(kind) : AstraOwn.userName(currentAccount, each.optLong("user"));
                button(title, amount, () -> AstraUI.message(getParentActivity(), kind(kind), amount + (each.optString("gift").isEmpty() ? "" : "\n" + each.optString("gift")) + "\n" + LocaleController.formatDateAudio(each.optInt("date"), false)));
            }
        }
    }

    /** The values a person sets for themselves. */
    public static class Own extends AstraPage {
        private final Runnable changed = this::update;

        @Override
        public boolean onFragmentCreate() {
            AstraGifts.listeners.add(changed);
            return super.onFragmentCreate();
        }

        @Override
        public void onFragmentDestroy() {
            AstraGifts.listeners.remove(changed);
            super.onFragmentDestroy();
        }

        @Override
        protected CharSequence getTitle() {
            return AstraStrings.ownProfileTitle();
        }

        private void set(Object... pairs) {
            AstraOwn.set(currentAccount, pairs);
            AstraGifts.sendProfile(currentAccount);
        }

        private void ask(String title, String hint, String value, int type, int length, AstraUI.TextCallback callback) {
            AstraUI.input(getParentActivity(), title, hint, "", value, type, length, text -> callback.run(text.trim()));
        }

        private void bad() {
            AstraUI.toast(this, AstraStrings.ownProfileBadValue());
        }

        private static String text(JSONObject values, String key) {
            return values.has(key) ? AstraOwn.grouped(values.optLong(key)) : "";
        }

        @Override
        protected void rows() {
            JSONObject values = AstraOwn.values(currentAccount);
            int number = InputType.TYPE_CLASS_NUMBER;
            int decimal = number | InputType.TYPE_NUMBER_FLAG_DECIMAL;
            int plain = InputType.TYPE_CLASS_TEXT;
            header(AstraStrings.ownProfileBalancesHeader());
            button(AstraStrings.ownProfileStars(), text(values, "stars"), () -> topUpStars(this, 0));
            button(AstraStrings.ownProfileGrams(), values.has("nanograms") ? AstraOwn.grams(values.optLong("nanograms")) : "", () ->
                ask(AstraStrings.ownProfileGrams(), AstraStrings.ownProfileLocalHint(), plain(values.optLong("nanograms")), decimal, 20, text -> {
                    Long value = AstraOwn.parseGrams(text);
                    if (value == null && !text.isEmpty()) {
                        bad();
                    } else {
                        set("nanograms", value);
                    }
                }));
            button(AstraStrings.ownProfileWallet(), values.has("wallet") ? AstraOwn.grams(values.optLong("wallet")) + (values.optBoolean("isWalletPrivate") ? " 🔒" : "") : "", () ->
                ask(AstraStrings.ownProfileWallet(), AstraStrings.ownProfileWalletHint(), plain(values.optLong("wallet")), decimal, 20, text -> {
                    Long value = AstraOwn.parseGrams(text);
                    if (value == null && !text.isEmpty()) {
                        bad();
                    } else {
                        set("wallet", value == null || value == 0 ? null : value, "isWalletPrivate", null);
                    }
                }));
            footer(null);
            header(AstraStrings.ownProfileProfileHeader());
            check(AstraStrings.ownProfileCheck(), values.optBoolean("isChecked"), () -> {
                boolean on = !values.optBoolean("isChecked");
                set("isChecked", on ? true : null);
                if (on) {
                    AstraUI.toast(this, AstraStrings.ownProfileCheckAdded());
                }
            });
            if (values.optBoolean("isChecked")) {
                int style = AstraOwn.style(values.optString("checkStyle"));
                button(AstraStrings.ownProfileCheckStyle(), AstraOwn.styleName(style), () -> {
                    String[] names = new String[AstraOwn.CHECK_STYLES.length];
                    for (int i = 0; i < names.length; i++) {
                        names[i] = AstraOwn.CHECK_SYMBOLS[i] + "  " + AstraOwn.styleName(i);
                    }
                    AstraUI.choose(getParentActivity(), AstraStrings.ownProfileCheckStyle(), names, style, index -> set("checkStyle", index == 0 ? null : AstraOwn.CHECK_STYLES[index]));
                });
            }
            button(AstraStrings.ownProfileRating(), text(values, "rating"), () -> ask(AstraStrings.ownProfileRating(), AstraStrings.ownProfileRatingHint(), values.optString("rating"), number, 3, text -> {
                Long value = AstraOwn.parse(text, 1, AstraOwn.MAX_RATING);
                if (value == null && !text.isEmpty()) {
                    bad();
                } else {
                    set("rating", value);
                }
            }));
            button(AstraStrings.ownProfileProgress(), values.has("ratingPoints") ? values.optLong("ratingPoints") + "/" + values.optLong("ratingNext") : "", () ->
                ask(AstraStrings.ownProfileProgress(), AstraStrings.ownProfileProgressHint(), values.has("ratingPoints") ? values.optLong("ratingPoints") + "/" + values.optLong("ratingNext") : "", plain, 40, text -> {
                    String[] parts = text.replaceAll("\\s", "").split("/");
                    Long points = parts.length == 2 ? AstraOwn.parse(parts[0], 0, AstraOwn.MAX_STARS) : null;
                    Long next = parts.length == 2 ? AstraOwn.parse(parts[1], 1, AstraOwn.MAX_STARS) : null;
                    if (text.isEmpty()) {
                        set("ratingPoints", null, "ratingNext", null);
                    } else if (points == null || next == null || points > next) {
                        bad();
                    } else {
                        set("ratingPoints", points, "ratingNext", next);
                    }
                }));
            button(AstraStrings.ownProfilePhone(), values.optString("phone"), () -> ask(AstraStrings.ownProfilePhone(), AstraStrings.ownProfileLocalHint(), values.optString("phone"), plain, 32, text -> set("phone", text.isEmpty() ? null : text)));
            button(AstraStrings.ownProfileUsernames(), names(values), () -> ask(AstraStrings.ownProfileUsernames(), AstraStrings.ownProfileUsernamesHint(), names(values), plain, 200, text -> {
                if (text.isEmpty()) {
                    set("usernames", null, "freeUsernames", null);
                    return;
                }
                JSONArray list = AstraOwn.parseUsernames(text);
                if (list == null) {
                    bad();
                    return;
                }
                AstraOwn.set(currentAccount, "usernames", list, "freeUsernames", null);
                AstraOwn.checkUsernames(currentAccount, list, () -> {
                    JSONArray free = AstraOwn.values(currentAccount).optJSONArray("freeUsernames");
                    ArrayList<String> taken = new ArrayList<>();
                    for (int i = 0; i < list.length(); i++) {
                        if (free == null || !free.toString().contains("\"" + list.optString(i) + "\"")) {
                            taken.add("@" + list.optString(i));
                        }
                    }
                    if (!taken.isEmpty()) {
                        String joined = android.text.TextUtils.join(", ", taken);
                        AstraUI.toast(this, AstraStrings.t("Видно только вам, потому что имя занято или его не удалось проверить: " + joined, "Visible only to you, as the name is taken or could not be checked: " + joined));
                    }
                });
            }));
            button(AstraStrings.ownProfileTag(), values.optString("tag"), () -> ask(AstraStrings.ownProfileTag(), AstraStrings.ownProfileTagHint(), values.optString("tag"), plain, 16, text -> set("tag", text.isEmpty() ? null : text)));
            button(AstraStrings.ownProfileChannel(), values.optString("channelName"), () -> ask(AstraStrings.ownProfileChannel(), AstraStrings.ownProfileChannelHint(), values.optString("channelName"), plain, 100, this::channel));
            footer(AstraStrings.ownProfileMenuText());
            header(AstraStrings.ownProfileAwards());
            JSONObject awards = values.optJSONObject("awards");
            for (String award : AstraOwn.AWARDS) {
                boolean has = awards != null && awards.has(award);
                button(awardName(award), has ? awardValue(award, awards.optLong(award)) : "", () -> award(award, has ? awards.optString(award) : ""));
            }
            footer(AstraStrings.ownProfileAwardsText());
            UItem reset = button(AstraStrings.ownProfileReset(), () -> AstraUI.confirm(getParentActivity(), AstraStrings.ownProfileResetTitle(), AstraStrings.ownProfileResetText(), AstraStrings.ownProfileResetConfirm(), true, () -> AstraOwn.reset(currentAccount)));
            reset.red();
            footer(null);
        }

        private static String names(JSONObject values) {
            JSONArray list = values.optJSONArray("usernames");
            StringBuilder result = new StringBuilder();
            for (int i = 0; list != null && i < list.length(); i++) {
                result.append(i == 0 ? "@" : " @").append(list.optString(i));
            }
            return result.toString();
        }

        private void channel(String text) {
            if (text.isEmpty()) {
                set("channelId", null, "channelName", null);
                return;
            }
            String name = text.replaceAll("^(https?://)?t\\.me/", "").replace("@", "").replaceAll("[/?].*$", "");
            getMessagesController().getUserNameResolver().resolve(name, id -> AndroidUtilities.runOnUIThread(() -> {
                TLRPC.Chat chat = id == null || id >= 0 ? null : getMessagesController().getChat(-id);
                if (chat == null || !ChatObject.isChannelAndNotMegaGroup(chat)) {
                    AstraUI.toast(this, AstraStrings.ownProfileChannelNotFound());
                } else {
                    set("channelId", chat.id, "channelName", "@" + name);
                }
            }));
        }

        private void award(String award, String value) {
            long max = award.equals("premium") ? 120 : award.equals("boost") || award.equals("auction") ? 9999 : AstraOwn.MAX_STARS;
            boolean shared = award.equals("boost") || award.equals("auction");
            ask(awardName(award), AstraStrings.t("От 1 до " + AstraOwn.grouped(max) + ". " + (shared ? "Увидят и другие пользователи AstraGram, с пометкой." : "Видно только вам.") + " Пустое поле уберёт награду.",
                "From 1 to " + AstraOwn.grouped(max) + ". " + (shared ? "Other AstraGram users see it too, marked." : "Only you see it.") + " An empty field takes it off."), value, InputType.TYPE_CLASS_NUMBER, 15, text -> {
                    Long parsed = AstraOwn.parse(text, 1, max);
                    if (parsed == null && !text.isEmpty()) {
                        bad();
                        return;
                    }
                    JSONObject awards = AstraOwn.values(currentAccount).optJSONObject("awards");
                    awards = awards == null ? new JSONObject() : awards;
                    awards.remove(award);
                    try {
                        if (parsed != null) {
                            awards.put(award, parsed);
                        }
                    } catch (Exception ignore) {
                    }
                    set("awards", awards.length() == 0 ? null : awards);
                });
        }
    }

    static String awardName(String award) {
        switch (award) {
            case "boost": return AstraStrings.t("Уровень бустов канала", "Channel Boost Level");
            case "auction": return AstraStrings.t("Место в аукционе подарков", "Gift Auction Place");
            case "giveaway": return AstraStrings.t("Выигрыш в розыгрыше", "Giveaway Prize");
            case "premium": return AstraStrings.t("Подаренный Premium", "Gifted Premium");
            case "channel": return AstraStrings.t("Доход канала", "Channel Income");
            default: return AstraStrings.t("Партнёрская программа", "Affiliate Program");
        }
    }

    static String awardValue(String award, long value) {
        switch (award) {
            case "boost": return AstraStrings.t("⚡️ Уровень " + value, "⚡️ Level " + value);
            case "auction": return AstraStrings.t("🏆 " + value + "-е место", "🏆 Place " + value);
            case "giveaway": return "🎉 ⭐️ " + AstraOwn.grouped(value);
            case "premium": return AstraStrings.t("🎁 " + value + " мес.", "🎁 " + value + " mo.");
            default: return "⭐️ " + AstraOwn.grouped(value);
        }
    }

    /** A tap on a row of Plus; false for the other rows. */
    public static boolean tapPlusRow(org.telegram.ui.ActionBar.BaseFragment from, String[] row) {
        if (row.length < 3) {
            return false;
        }
        if (row[2].equals("number")) {
            org.telegram.messenger.AndroidUtilities.addToClipboard(row[0]);
            AstraUI.done(from, AstraStrings.plusNumberCopied());
        } else {
            AstraUI.toast(from, AstraStrings.plusFirstText());
        }
        return true;
    }

    /** What a profile shows of these values, one line each, with the mark: the title, then the value. */
    public static ArrayList<String[]> profileRows(int account, long user) {
        ArrayList<String[]> result = new ArrayList<>();
        JSONObject profile = AstraOwn.profile(account, user);
        String mark = AstraOwn.mark(account, user);
        boolean own = user == AstraOwn.user(account);
        int style = AstraOwn.style(profile.optString("style"));
        // A third word tells the profile that the row belongs to Plus.
        JSONObject look = AstraPlus.look(account, user);
        if (look != null && look.optLong("number") > 0) {
            result.add(new String[]{"№" + look.optLong("number"), AstraStrings.plusNumber(), "number"});
        }
        if (AstraPlus.isFirst(account, user)) {
            result.add(new String[]{AstraStrings.plusFirst(), "AstraGram", "first"});
        }
        if (profile.optBoolean("check") && !own) {
            result.add(new String[]{AstraOwn.CHECK_SYMBOLS[style] + " " + AstraOwn.styleName(style) + mark, AstraStrings.t("Человек поставил его себе сам. Telegram аккаунт не подтверждал", "Added by the person themselves. Telegram has not verified the account")});
        }
        int rating = AstraOwn.rating(account, user);
        if (rating > 0) {
            result.add(new String[]{AstraStrings.t("Уровень ", "Level ") + rating + mark, AstraStrings.t("Рейтинг AstraGram", "AstraGram rating")});
        }
        long wallet = profile.optLong("wallet");
        if (wallet > 0) {
            result.add(new String[]{"💎 " + AstraOwn.grams(wallet) + " Gram" + mark, own ? AstraStrings.t("Баланс AstraGram", "AstraGram balance") : AstraStrings.visualWalletExplanation()});
        }
        JSONArray names = profile.optJSONArray("names");
        if (names != null && names.length() > 0) {
            StringBuilder text = new StringBuilder();
            for (int i = 0; i < names.length(); i++) {
                text.append(i == 0 ? "@" : ", @").append(names.optString(i));
            }
            result.add(new String[]{text + mark, AstraStrings.t("Юзернеймы AstraGram", "AstraGram usernames")});
        }
        for (String award : AstraOwn.AWARDS) {
            if (profile.has(award)) {
                result.add(new String[]{awardValue(award, profile.optLong(award)) + mark, awardName(award) + " (AstraGram)"});
            }
        }
        if (!profile.optString("tag").isEmpty()) {
            result.add(new String[]{profile.optString("tag") + mark, AstraStrings.ownProfileTag() + " (AstraGram)"});
        }
        if (own) {
            JSONObject values = AstraOwn.values(account);
            if (!values.optString("phone").isEmpty()) {
                result.add(new String[]{values.optString("phone") + mark, AstraStrings.t("Номер AstraGram", "AstraGram number") + (values.optLong("phonePrice") > 0 ? " · " + AstraOwn.grams(values.optLong("phonePrice")) + " TON" : "")});
            }
            if (values.has("channelId")) {
                result.add(new String[]{values.optString("channelName") + mark, AstraStrings.ownProfileChannel()});
            }
        }
        return result;
    }
}
