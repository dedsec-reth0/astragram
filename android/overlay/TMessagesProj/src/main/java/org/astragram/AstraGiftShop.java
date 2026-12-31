package org.astragram;

import android.content.Context;
import android.os.Bundle;
import android.text.TextUtils;

import org.telegram.messenger.AndroidUtilities;
import org.telegram.messenger.MessagesController;
import org.telegram.messenger.UserConfig;
import org.telegram.messenger.UserObject;
import org.telegram.messenger.Utilities;
import org.telegram.tgnet.TLRPC;
import org.telegram.tgnet.tl.TL_stars;
import org.telegram.ui.ActionBar.BaseFragment;
import org.telegram.ui.ActionBar.Theme;
import org.telegram.ui.DialogsActivity;
import org.telegram.ui.Gifts.GiftSheet;
import org.telegram.ui.Stars.StarsIntroActivity;
import org.telegram.ui.Stories.recorder.ButtonWithCounterView;

import java.util.ArrayList;

/** The gift shop: Telegram's own screens of gifts, with AstraGram Stars, for the account's own profile or for somebody else. */
public class AstraGiftShop {
    interface UserCallback {
        void run(TLRPC.User user);
    }

    public static void open(BaseFragment from, long to) {
        if (from == null || from.getParentActivity() == null) {
            return;
        }
        long self = from.getUserConfig().getClientUserId();
        TLRPC.User user = to == 0 ? null : from.getMessagesController().getUser(to);
        GiftSheet.own(from.getParentActivity(), from.getCurrentAccount(), user == null ? self : user.id).show();
    }

    public static void pickAndOpen(BaseFragment from) {
        if (from != null) {
            pickUser(from, user -> open(from, user.id));
        }
    }

    /** Asks for a person: not a bot, not the account itself, not Telegram. */
    static void pickUser(BaseFragment from, UserCallback callback) {
        Bundle args = new Bundle();
        args.putBoolean("onlySelect", true);
        args.putBoolean("checkCanWrite", false);
        args.putInt("dialogsType", DialogsActivity.DIALOGS_TYPE_USERS_ONLY);
        DialogsActivity picker = new DialogsActivity(args);
        picker.setDelegate((fragment, dids, message, param, notify, scheduleDate, repeat, topics) -> {
            TLRPC.User user = dids.isEmpty() ? null : fragment.getMessagesController().getUser(dids.get(0).dialogId);
            if (user == null || user.bot || UserObject.isUserSelf(user) || user.id == 777000) {
                AstraUI.toast(fragment, AstraStrings.t("Выберите человека", "Pick a person"));
                return false;
            }
            fragment.finishFragment();
            AndroidUtilities.runOnUIThread(() -> callback.run(user), 300);
            return true;
        });
        from.presentFragment(picker);
    }

    // What Telegram's screens show and do here.

    /** Null while they load. */
    public static ArrayList<TL_stars.StarGift> gifts(int account) {
        ArrayList<TL_stars.StarGift> all = AstraGiftCatalog.gifts(account);
        if (all == null) {
            return null;
        }
        // The ordinary ones come first, those with unique versions after them.
        ArrayList<TL_stars.StarGift> result = new ArrayList<>(all.size()), rest = new ArrayList<>();
        for (TL_stars.StarGift gift : all) {
            (gift.availability_resale == 0 && AstraGiftCatalog.hasNoUniqueVersions(gift) ? result : rest).add(gift);
        }
        result.addAll(rest);
        return result;
    }

    /** How many of each gift are on the own profile. */
    public static java.util.HashMap<Long, Integer> owned(int account) {
        java.util.HashMap<Long, Integer> result = new java.util.HashMap<>();
        for (AstraGifts.Entry entry : AstraGifts.entries(account, AstraOwn.user(account))) {
            result.merge(entry.gift, 1, Integer::sum);
        }
        return result;
    }

    public static String have(int count) {
        return AstraStrings.t("у вас " + count, "you have " + count);
    }

    public static String info(String name) {
        return name == null
            ? AstraStrings.t("Подарки появятся в вашем профиле. Их видят пользователи AstraGram; в обычном Telegram их нет.", "The gifts show on your profile. AstraGram users see them; the regular Telegram app does not.")
            : AstraStrings.t("Получатель: " + name + ". Подарок увидят пользователи AstraGram.", "A gift for " + name + ". AstraGram users will see it.");
    }

    public static String giveToFriend() {
        return AstraStrings.t("Подарить другу >", "Give to a friend >");
    }

    public static String hideNameInfo(String name) {
        return AstraStrings.t("Если скрыть, ваше имя увидит только " + name + ", и сообщение в чат не уйдёт.", "If hidden, only " + name + " sees your name, and no message goes to the chat.");
    }

    /** Draws the shop again as its gifts load and change. */
    public static void whileShown(android.app.Dialog shop, int account, Runnable changed) {
        AstraGifts.listeners.add(changed);
        boolean[] closed = new boolean[1];
        AndroidUtilities.runOnUIThread(new Runnable() {
            private int tries;
            private boolean shown;
            private boolean loaded = AstraGiftCatalog.gifts(account) != null;

            @Override
            public void run() {
                shown |= shop.isShowing();
                closed[0] = shown && !shop.isShowing() || ++tries > 1200;
                if (closed[0]) {
                    AstraGifts.listeners.remove(changed);
                    return;
                }
                if (!loaded && AstraGiftCatalog.gifts(account) != null) {
                    loaded = true;
                    changed.run();
                }
                AndroidUtilities.runOnUIThread(this, 500);
            }
        }, 500);
    }

    // Beside Telegram's own ways to give a gift.

    /** People only: the server keeps no gifts of channels, and bots and Telegram itself get none. */
    public static boolean isFor(int account, long to) {
        if (to < 0 || to == 777000) {
            return false;
        }
        TLRPC.User user = to == 0 ? null : MessagesController.getInstance(account).getUser(to);
        return to == 0 || user != null && (user.self || !user.bot && !UserObject.isDeleted(user));
    }

    /** Tinted, not filled as Telegram's button above it, and it names whose Stars it takes. */
    public static ButtonWithCounterView button(Context context, int account, long to, Theme.ResourcesProvider resourcesProvider) {
        ButtonWithCounterView button = new ButtonWithCounterView(context, false, resourcesProvider);
        button.setRound();
        button.setText(buttonTitle(account, to), false);
        button.setBackground(Theme.createRoundRectDrawable(AndroidUtilities.dp(24), Theme.multAlpha(Theme.getColor(Theme.key_featuredStickers_addButton, resourcesProvider), 0.1f)));
        return button;
    }

    public static String buttonTitle(int account, long to) {
        return to == 0 || to == UserConfig.getInstance(account).getClientUserId()
            ? AstraStrings.t("Купить за звёзды AstraGram", "Buy with AstraGram Stars")
            : AstraStrings.t("Подарить звёздами AstraGram", "Give with AstraGram Stars");
    }

    /** Buys the gift for the own profile or gives it; {@code done} gets whether it is there. */
    public static void send(BaseFragment from, TL_stars.StarGift gift, long to, String caption, boolean anonymous, Utilities.Callback<Boolean> done) {
        if (from == null) {
            done.run(false);
            return;
        }
        int account = from.getCurrentAccount();
        long self = from.getUserConfig().getClientUserId();
        TLRPC.User user = to == self ? null : from.getMessagesController().getUser(to);
        String name = user == null ? "" : UserObject.getUserName(user);
        String text = caption == null ? "" : caption.trim();
        String note = text.codePointCount(0, text.length()) <= 255 ? text : text.substring(0, text.offsetByCodePoints(0, 255));
        Runnable proceed = () -> {
            if (!AstraOwn.takeStars(account, gift.stars)) {
                done.run(false);
                AstraStars.need(from, gift.stars, user == null ? StarsIntroActivity.StarsNeededSheet.TYPE_BIZ : StarsIntroActivity.StarsNeededSheet.TYPE_STAR_GIFT_BUY, user == null ? gift.title : UserObject.getForcedFirstName(user), () -> send(from, gift, to, note, anonymous, done));
                return;
            }
            AstraGifts.Done answered = (result, answer) -> {
                if (result == AstraGifts.Result.DONE) {
                    String ref = AstraGifts.newest(account, to, gift.id);
                    AstraOwn.noteStars(account, user == null ? "bought" : "given", gift.stars, user == null ? 0 : user.id, gift.title, ref);
                    done.run(true);
                    // As Telegram's: the bought gift opens, a given one leads to the chat.
                    AndroidUtilities.runOnUIThread(() -> {
                        if (user != null) {
                            AstraGiftSheet.toChat(from, user.id, () -> AstraStrings.t("Подарок теперь в профиле. Получатель: " + name, "The gift is on " + name + "'s profile now"));
                            return;
                        }
                        AstraUI.done(from, AstraStrings.t("Подарок теперь в вашем профиле", "The gift is on your profile now"));
                        if (ref != null) {
                            AstraGiftSheet.open(from, to, ref);
                        }
                    }, 350);
                    return;
                }
                AstraOwn.giveStarsBack(account, gift.stars);
                done.run(false);
                if (result == AstraGifts.Result.LIMIT && user == null) {
                    AstraUI.toast(from, AstraStrings.t("В профиле нет места: можно до 100 купленных и подаренных подарков", "No room on the profile: up to 100 bought and given gifts"));
                } else {
                    AstraGiftSheet.said(from, result, null);
                }
            };
            if (user == null) {
                AstraGifts.buy(account, gift.id, answered);
            } else {
                AstraGifts.give(account, user.id, gift.id, note, anonymous, answered);
            }
        };
        if (user == null && !AstraGifts.mine(account).contains(gift.id) || AstraBot.isLinked(account)) {
            proceed.run();
        } else {
            done.run(false);
            AstraGiftSheet.connected(from, proceed);
        }
    }
}
