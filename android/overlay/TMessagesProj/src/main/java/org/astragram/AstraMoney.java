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
import org.telegram.ui.Wallet.WalletSendEnterAmount;

import java.util.ArrayList;

/** The play Gram of AstraGram, its transfers, and the values people set for themselves. The screens are Telegram's. */
public class AstraMoney {
    // Stars and Gram.

    /** Telegram's sheet with the packs of Stars. */
    static void topUpStars(BaseFragment from) {
        if (from.getParentActivity() != null) {
            AstraStars.showOptions(from.getParentActivity(), from.getResourceProvider());
        }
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

    /** Telegram's screen of a transfer, with AstraGram's play Gram. */
    public static void send(BaseFragment from, TLRPC.User user) {
        from.presentFragment(new WalletSendEnterAmount(user, true).setAllowOpenChat());
    }

    /** The row of the last transfer, for Telegram's flight of the diamond to it. */
    public static org.telegram.tgnet.tl.TL_wallet.walletTransaction sent;

    public interface SendCallback {
        /** 0: nothing is on its way, 1: it is being sent, 2: sent. */
        void run(int state);
    }

    /** Sends play Gram: the connection, a warning when AstraGram is not seen at the recipient's, the transfer. */
    public static void send(BaseFragment from, TLRPC.User user, long amount, String comment, SendCallback callback) {
        int account = from.getCurrentAccount();
        String name = UserObject.getUserName(user);
        if (amount > AstraOwn.number(account, "wallet")) {
            AstraUI.toast(from, AstraStrings.moneyNotEnough());
            return;
        }
        AstraGiftSheet.connected(from, () -> {
            callback.run(1);
            AstraGifts.change(account, AstraBot.json("gramTo", user.id), new long[0], (result, answer) -> {
                if (answer == null || answer.optBoolean("gramReaches", true)) { // only a clear "no" is warned about
                    transfer(from, user, amount, comment, callback);
                    return;
                }
                callback.run(0);
                AstraUI.confirm(from.getParentActivity(), AstraStrings.moneyMayNotReachTitle(), AstraStrings.t(
                    "AstraGram не видит, что " + name + " им пользуется. В обычном Telegram придёт только текст, без карточки и без Gram на балансе. Они появятся, если открыть этот аккаунт в новой версии AstraGram с подключённым сервером.",
                    "AstraGram does not see " + name + " using it. Telegram's own app gets only a text, with no card and no Gram on a balance. They appear once this account is opened in a new version of AstraGram with the server connected."),
                    AstraStrings.moneySendAnyway(), false, () -> transfer(from, user, amount, comment, callback));
            });
        });
    }

    interface Requested {
        /** {@code result} is null when nothing is known yet: the transfer stays pending. */
        void run(AstraGifts.Result result, int message);
    }

    /** How many times in a row there was no answer, by transfer. */
    private static final java.util.HashMap<String, Integer> unanswered = new java.util.HashMap<>();

    /** Asks the server for a transfer that is in the history as pending. The chat gets its message when the server took it. */
    static void request(int account, JSONObject operation, Requested done) {
        String id = operation.optString("id");
        boolean isAsked = AstraBot.isLinked(account);
        long self = AstraOwn.user(account), to = operation.optLong("user"), amount = operation.optLong("amount");
        AstraGifts.change(account, AstraBot.json("gram", AstraBot.json("to", to, "amount", "" + amount, "key", operation.optString("key"))), new long[0], (result, answer) -> {
            if (AstraOwn.user(account) != self) {
                AstraOwn.landGram(id);
                return;
            }
            long number = answer == null ? 0 : answer.optLong("gram");
            int message = 0;
            if (number != 0) {
                unanswered.remove(id);
                AstraOwn.endGram(account, id, null);
                AstraGifts.sendProfile(account);
                message = org.telegram.messenger.UserConfig.getInstance(account).lastSendMessageId;
                AstraGiftMessages.sendGram(account, to, number, amount, operation.optString("comment"));
                result = AstraGifts.Result.DONE;
            } else if (answer != null && answer.optBoolean("isKeyUsed")) {
                // The server has a transfer with this key: it was paid, so it is neither given back nor repeated.
                unanswered.remove(id);
                AstraOwn.endGram(account, id, null);
                result = AstraGifts.Result.DONE;
            } else if (result == AstraGifts.Result.FAILED && (AstraGifts.api(account) >= 2 || !AstraGifts.isApiKnown(account)) && (isAsked || done == null)) {
                AstraOwn.landGram(id);
                int count = unanswered.containsKey(id) ? unanswered.get(id) : 0;
                unanswered.put(id, count + 1);
                AndroidUtilities.runOnUIThread(() -> {
                    if (AstraOwn.user(account) == self) {
                        AstraOwn.settleGram(account);
                    }
                }, Math.min(10000L << Math.min(count, 8), 30 * 60000L));
                result = null;
            } else {
                unanswered.remove(id);
                AstraOwn.endGram(account, id, "failed");
                result = result == AstraGifts.Result.DONE ? AstraGifts.Result.FAILED : result;
            }
            if (done != null) {
                done.run(result, message);
            }
        });
    }

    private static void transfer(BaseFragment from, TLRPC.User user, long amount, String comment, SendCallback callback) {
        int account = from.getCurrentAccount();
        String operation = AstraOwn.startGram(account, amount, user.id, AstraGiftMessages.comment(comment));
        if (operation == null) {
            callback.run(0);
            AstraUI.toast(from, AstraStrings.moneyNotEnough());
            return;
        }
        callback.run(1);
        request(account, AstraOwn.gramOperation(account, operation), (result, message) -> {
            if (result == null) {
                AstraUI.toast(from, AstraStrings.t("Сервер не ответил. AstraGram узнает, дошёл ли перевод, и повторит его, если нет", "The server did not answer. AstraGram finds out whether the transfer got through and repeats it if not"));
            } else if (result != AstraGifts.Result.DONE) {
                callback.run(0);
                AstraUI.toast(from, result == AstraGifts.Result.LIMIT ? AstraStrings.moneyLimit() : result == AstraGifts.Result.REFUSED ? AstraStrings.moneyFailed()
                    : AstraStrings.t("Сервер не ответил, Gram вернулись на баланс. Если перевод всё же дошёл, человек увидит его у себя", "The server did not answer and the Gram are back on your balance. If the transfer did get through, the person will see it"));
                return;
            }
            sent = null;
            for (org.telegram.tgnet.tl.TL_wallet.walletTransaction each : AstraWallet.of(account).getTransactions().allTransactions) {
                if (each.id.endsWith(operation)) {
                    sent = each;
                    sent.localMessageId = message;
                }
            }
            callback.run(2);
        });
    }

    /** Three taps on the own name open the own values; each tap still does what it did. */
    public static class TripleTap {
        private long last;
        private int count;

        public boolean onTap(BaseFragment from, View view) {
            long now = android.os.SystemClock.uptimeMillis();
            count = now - last <= android.view.ViewConfiguration.getDoubleTapTimeout() + 50 ? count + 1 : 1;
            last = now;
            if (count < 3) {
                return false;
            }
            count = 0;
            try {
                view.performHapticFeedback(android.view.HapticFeedbackConstants.KEYBOARD_TAP);
            } catch (Exception ignore) {
            }
            from.presentFragment(new Own());
            return true;
        }
    }

    // The own values a profile shows in Telegram's rows. Their editors open from there and from the page of own values.

    private static void store(BaseFragment from, Object... pairs) {
        AstraOwn.set(from.getCurrentAccount(), pairs);
        AstraGifts.sendProfile(from.getCurrentAccount());
    }

    private static void edit(BaseFragment from, String title, String hint, String value, int length, AstraUI.TextCallback callback) {
        AstraUI.input(from.getParentActivity(), title, hint, "", value, InputType.TYPE_CLASS_TEXT, length, text -> callback.run(text.trim()));
    }

    public static void editPhone(BaseFragment from) {
        edit(from, AstraStrings.ownProfilePhone(), AstraStrings.ownProfileLocalHint(), AstraOwn.values(from.getCurrentAccount()).optString("phone"), 32, text -> {
            if (text.isEmpty()) {
                store(from, "phone", null, "phonePrice", null);
            } else {
                store(from, "phone", text);
            }
        });
    }

    public static void editNames(BaseFragment from) {
        int account = from.getCurrentAccount();
        edit(from, AstraStrings.ownProfileUsernames(), AstraStrings.ownProfileUsernamesHint(), joinNames(AstraOwn.values(account)), 200, text -> {
            if (text.isEmpty()) {
                store(from, "usernames", null, "freeUsernames", null);
                return;
            }
            JSONArray list = AstraOwn.parseUsernames(text);
            if (list == null) {
                AstraUI.toast(from, AstraStrings.ownProfileBadValue());
                return;
            }
            AstraOwn.set(account, "usernames", list, "freeUsernames", null);
            AstraOwn.checkUsernames(account, list, () -> {
                JSONArray free = AstraOwn.values(account).optJSONArray("freeUsernames");
                ArrayList<String> taken = new ArrayList<>();
                for (int i = 0; i < list.length(); i++) {
                    if (free == null || !free.toString().contains("\"" + list.optString(i) + "\"")) {
                        taken.add("@" + list.optString(i));
                    }
                }
                if (!taken.isEmpty()) {
                    String joined = android.text.TextUtils.join(", ", taken);
                    AstraUI.toast(from, AstraStrings.t("Видно только вам, потому что имя занято или его не удалось проверить: " + joined, "Visible only to you, as the name is taken or could not be checked: " + joined));
                }
            });
        });
    }

    public static void editChannel(BaseFragment from) {
        edit(from, AstraStrings.ownProfileChannel(), AstraStrings.ownProfileChannelHint(), AstraOwn.values(from.getCurrentAccount()).optString("channelName"), 100, text -> {
            if (text.isEmpty()) {
                removeChannel(from);
                return;
            }
            String name = text.replaceAll("^(https?://)?t\\.me/", "").replace("@", "").replaceAll("[/?].*$", "");
            from.getMessagesController().getUserNameResolver().resolve(name, id -> AndroidUtilities.runOnUIThread(() -> {
                TLRPC.Chat chat = id == null || id >= 0 ? null : from.getMessagesController().getChat(-id);
                if (chat == null || !ChatObject.isChannelAndNotMegaGroup(chat)) {
                    AstraUI.toast(from, AstraStrings.ownProfileChannelNotFound());
                } else {
                    store(from, "channelId", chat.id, "channelName", "@" + name);
                }
            }));
        });
    }

    public static void removeChannel(BaseFragment from) {
        store(from, "channelId", null, "channelName", null);
    }

    private static String joinNames(JSONObject values) {
        JSONArray list = values.optJSONArray("usernames");
        StringBuilder result = new StringBuilder();
        for (int i = 0; list != null && i < list.length(); i++) {
            result.append(i == 0 ? "@" : " @").append(list.optString(i));
        }
        return result.toString();
    }

    public static boolean hasPhone(int account, TLRPC.User user) {
        return user != null && user.self && !AstraOwn.values(account).optString("phone").isEmpty();
    }

    /** The own number, null when the row has Telegram's. */
    public static String phone(int account, TLRPC.User user) {
        return user != null && user.self && AstraOwn.coversPhone(account) ? AstraOwn.phoneRow(account, user) + (hasPhone(account, user) ? AstraOwn.mark(account, user.id) : "") : null;
    }

    public static boolean isAnonymous(int account) {
        return AstraOwn.values(account).optString("phone").replaceAll("[^0-9]", "").startsWith("888");
    }

    /** What the menu of the number copies: nothing of a hidden one. */
    public static String copiedPhone(int account, String real) {
        String own = AstraOwn.values(account).optString("phone");
        return !own.isEmpty() ? own : AstraConfig.hideOwnPhone ? null : real;
    }

    public static void openPhone(BaseFragment from) {
        openCard(from, AstraOwn.user(from.getCurrentAccount()), true, AstraOwn.values(from.getCurrentAccount()).optString("phone"), true);
    }

    /** One of the own usernames among Telegram's. */
    public static class Name extends TLRPC.TL_username {
        public final String mark;

        Name(String name, String mark) {
            username = name;
            active = true;
            this.mark = mark;
        }
    }

    public static boolean hasNames(int account, TLRPC.User user) {
        return user != null && user.self && AstraOwn.has(account, "usernames");
    }

    public static String copiedName(int account) {
        JSONArray names = AstraOwn.values(account).optJSONArray("usernames");
        return names == null || names.length() == 0 ? null : "@" + names.optString(0);
    }

    public static void addNames(int account, TLRPC.User user, ArrayList<TLRPC.TL_username> to) {
        JSONArray names = hasNames(account, user) ? AstraOwn.values(account).optJSONArray("usernames") : null;
        for (int i = 0; names != null && i < names.length(); i++) {
            to.add(new Name(names.optString(i), AstraOwn.mark(account, user.id)));
        }
    }

    public static String nameMark(TLRPC.TL_username name) {
        return name instanceof Name ? ((Name) name).mark : "";
    }

    public static android.text.style.ClickableSpan nameSpan(BaseFragment from, String name) {
        return new android.text.style.ClickableSpan() {
            @Override
            public void onClick(View view) {
                openCard(from, AstraOwn.user(from.getCurrentAccount()), false, name, true);
            }

            @Override
            public void updateDrawState(android.text.TextPaint paint) {
                paint.setUnderlineText(false);
                paint.setColor(paint.linkColor);
            }
        };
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
            button(AstraStrings.ownProfileStars(), text(values, "stars"), () -> ask(AstraStrings.ownProfileStars(), AstraStrings.ownProfileLocalHint(), values.optString("stars"), number, 12, text -> {
                Long value = AstraOwn.parse(text, 0, AstraOwn.MAX_STARS);
                if (value == null && !text.isEmpty()) {
                    bad();
                    return;
                }
                long change = (value == null ? 0 : value) - values.optLong("stars");
                AstraOwn.noteStars(currentAccount, change > 0 ? "topUp" : "reduced", Math.abs(change), 0, null);
                set("stars", value);
            }));
            button(AstraStrings.ownProfileGrams(), values.has("nanograms") ? AstraOwn.grams(values.optLong("nanograms")) : "", () ->
                ask(AstraStrings.ownProfileGrams(), AstraStrings.ownProfileLocalHint(), plain(values.optLong("nanograms")), decimal, 20, text -> {
                    Long value = AstraOwn.parseGrams(text);
                    if (value == null && !text.isEmpty()) {
                        bad();
                    } else {
                        set("nanograms", value, "withdrawnNanograms", value == null ? null : values.opt("withdrawnNanograms"));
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
                set("isChecked", on ? true : null, "checkStyle", null);
                if (on) {
                    AstraUI.toast(this, AstraStrings.ownProfileCheckAdded());
                }
            });
            if (values.optBoolean("isChecked")) {
                int style = AstraOwn.style(values.optString("checkStyle"));
                button(AstraStrings.ownProfileCheckStyle(), AstraOwn.styleName(style), () -> {
                    pickStyle(this);
                });
            }
            button(AstraStrings.ownProfileRating(), text(values, "rating"), () -> ask(AstraStrings.ownProfileRating(), AstraStrings.ownProfileRatingHint(), values.optString("rating"), number, 3, text -> {
                Long value = AstraOwn.parse(text, 1, AstraOwn.MAX_RATING);
                if (value == null && !text.isEmpty()) {
                    bad();
                } else {
                    set(value == null ? new Object[]{"rating", null, "ratingPoints", null, "ratingNext", null} : new Object[]{"rating", value});
                }
            }));
            if (values.has("rating") || values.has("ratingPoints")) {
                button(AstraStrings.ownProfileProgress(), values.has("ratingPoints") ? values.optLong("ratingPoints") + "/" + values.optLong("ratingNext") : "", () ->
                ask(AstraStrings.ownProfileProgress(), AstraStrings.ownProfileProgressHint(), values.has("ratingPoints") ? values.optLong("ratingPoints") + "/" + values.optLong("ratingNext") : "", plain, 40, text -> {
                    String[] parts = text.replaceAll("\\s", "").split("/");
                    Long points = parts.length == 2 ? AstraOwn.parse(parts[0], 0, AstraOwn.MAX_STARS) : null;
                    Long next = parts.length == 2 ? AstraOwn.parse(parts[1], 1, AstraOwn.MAX_STARS) : null;
                    if (text.isEmpty()) {
                        set("ratingPoints", null, "ratingNext", null);
                    } else if (points == null || next == null || points >= next) {
                        bad();
                    } else {
                        set("ratingPoints", points, "ratingNext", next);
                    }
                }));
            }
            button(AstraStrings.ownProfilePhone(), values.optString("phone"), () -> editPhone(this));
            button(AstraStrings.ownProfileUsernames(), joinNames(values), () -> editNames(this));
            button(AstraStrings.ownProfileTag(), values.optString("tag"), () -> ask(AstraStrings.ownProfileTag(), AstraStrings.ownProfileTagHint(), values.optString("tag"), plain, 16, text -> set("tag", text.isEmpty() ? null : text)));
            button(AstraStrings.ownProfileChannel(), values.optString("channelName"), () -> editChannel(this));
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

    /** The rating a tap shows: the one a person set, or Telegram's. */
    public static org.telegram.tgnet.tl.TL_stars.Tl_starsRating shownRating(int account, long user, TLRPC.UserFull full) {
        int level = AstraOwn.rating(account, user);
        if (level <= 0) {
            return full == null ? null : full.stars_rating;
        }
        org.telegram.tgnet.tl.TL_stars.Tl_starsRating result = new org.telegram.tgnet.tl.TL_stars.Tl_starsRating();
        result.flags = 1;
        result.level = level;
        JSONObject values = user == AstraOwn.user(account) ? AstraOwn.values(account) : null;
        if (values != null && values.has("ratingPoints") && values.optLong("ratingPoints") >= 0 && values.optLong("ratingNext") > values.optLong("ratingPoints")) {
            result.stars = values.optLong("ratingPoints");
            result.next_level_stars = values.optLong("ratingNext");
            return result;
        }
        result.current_level_stars = 500L * level * (level - 1);
        result.next_level_stars = 500L * (level + 1) * level;
        result.stars = result.current_level_stars + (result.next_level_stars - result.current_level_stars) * 2 / 5;
        return result;
    }

    /** Whether the level beside the name carries the mark of a value people set themselves. */
    public static boolean marksRating(int account, long user) {
        return AstraOwn.rating(account, user) > 0 && AstraOwn.showsMark(account, user);
    }

    public static String ratingNote() {
        return AstraStrings.t("Уровень AstraGram: человек поставил его себе сам. Telegram его не считал.", "An AstraGram level the person set themselves. Telegram did not count it.");
    }

    /** What a row of a profile stands for, or null. */
    public static String kind(String[] row) {
        return row.length > 2 ? row[2] : null;
    }

    /** A tap on a row that opens something of its own; false for the other rows. */
    public static boolean tapPlusRow(org.telegram.ui.ActionBar.BaseFragment from, long userId, String[] row) {
        if (row.length < 3) {
            return false;
        }
        if (row[2].equals("check")) {
            openCheck(from, userId);
        } else if (row[2].equals("channel")) {
            editChannel(from);
        } else if (row[2].equals("names")) {
            boolean own = userId == AstraOwn.user(from.getCurrentAccount());
            JSONArray names = AstraOwn.profile(from.getCurrentAccount(), userId).optJSONArray("names");
            String[] titles = new String[names == null ? 0 : names.length()];
            for (int i = 0; i < titles.length; i++) {
                titles[i] = "@" + names.optString(i);
            }
            if (titles.length == 1) {
                openCard(from, userId, false, names.optString(0), own);
            } else if (titles.length > 1) {
                AstraUI.choose(from.getParentActivity(), AstraStrings.t("Юзернеймы AstraGram", "AstraGram usernames"), titles, -1, index -> openCard(from, userId, false, names.optString(index), own));
            }
        } else if (row[2].equals("number")) {
            org.telegram.messenger.AndroidUtilities.addToClipboard(row[0]);
            AstraUI.done(from, AstraStrings.plusNumberCopied());
        } else {
            AstraUI.toast(from, AstraStrings.plusFirstText());
        }
        return true;
    }

    private static void pickStyle(BaseFragment from) {
        int account = from.getCurrentAccount();
        String[] names = new String[AstraOwn.CHECK_STYLES.length];
        for (int i = 0; i < names.length; i++) {
            names[i] = AstraOwn.CHECK_SYMBOLS[i] + "  " + AstraOwn.styleName(i);
        }
        AstraUI.choose(from.getParentActivity(), AstraStrings.ownProfileCheckStyle(), names, AstraOwn.style(AstraOwn.values(account).optString("checkStyle")), index -> {
            AstraOwn.set(account, "checkStyle", index == 0 ? null : AstraOwn.CHECK_STYLES[index]);
            AstraGifts.sendProfile(account);
        });
    }

    /** What the sign beside a name is; the own one can be changed. */
    private static void openCheck(BaseFragment from, long userId) {
        int account = from.getCurrentAccount();
        int style = Math.max(0, AstraOwn.checkOf(account, userId));
        String name = AstraOwn.styleName(style);
        if (userId == AstraOwn.user(account)) {
            AstraUI.confirm(from.getParentActivity(), name, AstraStrings.cardOwnCheck(), AstraStrings.t("Изменить", "Change"), false, () -> pickStyle(from));
        } else {
            AstraUI.message(from.getParentActivity(), name, style == 0 ? AstraStrings.t("Галочка AstraGram: человек поставил её себе сам. Telegram аккаунт не подтверждал.", "An AstraGram check mark the person added themselves. Telegram has not verified the account.")
                : AstraStrings.t("Значок AstraGram «" + name + "»: человек поставил его себе сам. Telegram аккаунт не подтверждал.", "The AstraGram " + name + " badge was added by the person themselves. Telegram has not verified the account."));
        }
    }

    /** Telegram's card of a collectible username or number. */
    private static void openCard(BaseFragment from, long userId, boolean phone, String name, boolean own) {
        long price = phone ? AstraOwn.values(from.getCurrentAccount()).optLong("phonePrice") : 0;
        String about = phone ? (price > 0 ? AstraStrings.t("Цена: ", "Price: ") + AstraOwn.grams(price) + " TON. " : "") + AstraStrings.t("Этот номер видите только вы.", "Only you see this number.")
            : own ? AstraStrings.t("Этот юзернейм видят в вашем профиле пользователи AstraGram.", "AstraGram users see this username on your profile.") : AstraStrings.visualUsernameExplanation();
        org.telegram.ui.FragmentUsernameBottomSheet.openOwn(from.getParentActivity(), phone, name, from.getMessagesController().getUser(userId), about,
            own ? AstraStrings.t("Изменить", "Edit") : null, () -> {
                if (phone) {
                    int account = from.getCurrentAccount();
                    AstraUI.choose(from.getParentActivity(), AstraStrings.ownProfilePhone(), new String[]{AstraStrings.ownProfilePhonePrice(), AstraStrings.t("Изменить номер", "Change the Number")}, -1, index -> {
                        if (index == 0) {
                            askPrice(from, AstraStrings.ownProfilePhonePrice(), AstraOwn.number(account, "phonePrice"), value -> AstraOwn.set(account, "phonePrice", value));
                        } else {
                            editPhone(from);
                        }
                    });
                } else {
                    editNames(from);
                }
            }, from.getResourceProvider());
    }

    /** The play Gram of a profile in the shape of Telegram's card of a wallet. */
    public static class Card extends org.telegram.tgnet.tl.TL_wallet.card {
    }

    /** Null without play Gram, and with a card of Telegram's own. */
    public static Card walletCard(int account, long user) {
        TLRPC.UserFull full = org.telegram.messenger.MessagesController.getInstance(account).getUserFull(user);
        long wallet = full != null && full.wallet_card != null ? 0 : AstraBot.big(AstraOwn.profile(account, user), "wallet");
        if (wallet <= 0) {
            return null;
        }
        Card card = new Card();
        card.balance = wallet;
        AstraCard.fill(account, user, card);
        return card;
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
            result.add(new String[]{AstraOwn.CHECK_SYMBOLS[style] + " " + AstraOwn.styleName(style) + mark, AstraStrings.t("Человек поставил его себе сам. Telegram аккаунт не подтверждал", "Added by the person themselves. Telegram has not verified the account"), "check"});
        }
        if (own && profile.optBoolean("check") && !profile.optString("style").isEmpty()) {
            TLRPC.User self = org.telegram.messenger.MessagesController.getInstance(account).getUser(user);
            if (self == null || !self.verified) {
                result.add(new String[]{AstraOwn.CHECK_SYMBOLS[style] + " " + AstraOwn.styleName(style) + mark, AstraStrings.t("Значок AstraGram", "AstraGram badge"), "check"});
            }
        }
        long wallet = AstraBot.big(profile, "wallet");
        if (wallet > 0 && walletCard(account, user) == null) {
            result.add(new String[]{"💎 " + AstraOwn.grams(wallet) + " Gram" + mark, own ? AstraStrings.t("Баланс AstraGram", "AstraGram balance") : AstraStrings.visualWalletExplanation()});
        }
        JSONArray names = own ? null : profile.optJSONArray("names");
        if (names != null && names.length() > 0) {
            StringBuilder text = new StringBuilder();
            for (int i = 0; i < names.length(); i++) {
                text.append(i == 0 ? "@" : ", @").append(names.optString(i));
            }
            result.add(new String[]{text + mark, AstraStrings.t("Юзернеймы AstraGram", "AstraGram usernames"), "names"});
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
            if (values.has("channelId") && !AstraHiddenChats.isHidden(account, -values.optLong("channelId"))) {
                result.add(new String[]{values.optString("channelName") + mark, AstraStrings.ownProfileChannel(), "channel"});
            }
        }
        return result;
    }
}
