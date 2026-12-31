package org.astragram;

import android.text.InputType;
import android.util.TypedValue;
import android.widget.LinearLayout;
import android.widget.TextView;

import org.json.JSONObject;
import org.telegram.messenger.AndroidUtilities;
import org.telegram.messenger.LocaleController;
import org.telegram.messenger.R;
import org.telegram.messenger.UserObject;
import org.telegram.messenger.Utilities;
import org.telegram.tgnet.tl.TL_stars;
import org.telegram.ui.ActionBar.BaseFragment;
import org.telegram.ui.ActionBar.Theme;
import org.telegram.ui.Components.LayoutHelper;
import org.telegram.ui.Components.ItemOptions;
import org.telegram.ui.Gifts.GiftRecipientSheet;
import org.telegram.ui.Gifts.ProfileGiftsContainer;
import org.telegram.ui.Stars.StarGiftSheet;
import org.telegram.ui.Stars.StarsController;
import org.telegram.ui.Stars.StarsIntroActivity;

import java.util.ArrayList;

/** What Telegram's own screen of a gift shows and does for an AstraGram one. */
public class AstraGiftSheet {
    private static int color(int key) {
        return Theme.getColor(key);
    }

    static String title(int account, AstraGifts.Entry entry) {
        TL_stars.StarGift gift = AstraGiftCatalog.gift(account, entry.gift);
        String title = gift == null ? AstraStrings.t("Подарок", "Gift") : gift.title;
        return entry.look == null ? title : title + " #" + entry.look.optInt("n");
    }

    /** From a list of gifts, which the card then turns over. */
    public static void open(BaseFragment from, AstraGifts.Saved saved, StarsController.IGiftsList list) {
        if (from != null && from.getParentActivity() != null) {
            new StarGiftSheet(from.getParentActivity(), from.getCurrentAccount(), saved.owner, from.getResourceProvider()).set(saved, list).show();
        }
    }

    public static void open(BaseFragment from, long owner, String ref) {
        if (from == null || from.getParentActivity() == null) {
            return;
        }
        AstraGifts.Entry entry = AstraGifts.find(from.getCurrentAccount(), owner, ref);
        if (entry != null && entry.look != null && AstraGiftCatalog.known(from.getCurrentAccount(), entry.gift) == null) {
            AstraGiftCatalog.attributes(from.getCurrentAccount(), entry.gift, list -> show(from, owner, entry));
        } else if (entry != null) {
            show(from, owner, entry);
        }
    }

    /** Opens the upgraded gift with the id Telegram's screens know it by; false when it is not AstraGram's. */
    public static boolean openUnique(BaseFragment from, long owner, long id) {
        if (from == null || owner <= 0) {
            return false;
        }
        for (AstraGifts.Entry entry : AstraGifts.entries(from.getCurrentAccount(), owner)) {
            TL_stars.TL_starGiftUnique gift = entry.look == null ? null : AstraGifts.unique(from.getCurrentAccount(), entry.gift, entry.look, owner);
            if (gift != null ? gift.id == id : AstraGifts.savedId(entry) == id) {
                open(from, owner, entry.ref());
                return true;
            }
        }
        return false;
    }

    /** What a screen reader says of a gift around an avatar. */
    public static String spoken(int account, long owner, long id) {
        StarsController.GiftsList list = StarsController.getInstance(account).getProfileGiftsList(owner);
        for (int i = 0; list != null && i < list.gifts.size(); i++) {
            TL_stars.StarGift gift = list.gifts.get(i).gift;
            if (gift != null && (gift.id == id || list.gifts.get(i) instanceof AstraGifts.Saved && list.gifts.get(i).saved_id == id)) {
                return LocaleController.getString(R.string.Gift2Gift) + ", " + gift.title + (gift instanceof TL_stars.TL_starGiftUnique ? " #" + ((TL_stars.TL_starGiftUnique) gift).num : "");
            }
        }
        return LocaleController.getString(R.string.Gift2Gift);
    }

    /** What AstraGram draws beside the person's name, when it is a gift. */
    private static AstraGifts.Entry worn(int account, long user) {
        org.json.JSONObject worn = AstraOwn.others(account, "worn").optJSONObject("" + user);
        if (worn == null) {
            return null;
        }
        long gift = AstraBot.big(worn, "gift");
        org.json.JSONObject look = worn.optJSONObject("u");
        for (AstraGifts.Entry entry : AstraGifts.entries(account, user)) {
            if (entry.gift == gift && (look == null ? entry.look == null : entry.look != null && entry.look.optInt("n") == look.optInt("n"))) {
                return entry;
            }
        }
        return null;
    }

    public static boolean wears(int account, long user) {
        return worn(account, user) != null;
    }

    /** A tap on the worn gift beside a name. */
    public static boolean openWorn(BaseFragment from, long user) {
        AstraGifts.Entry entry = from == null || user <= 0 ? null : worn(from.getCurrentAccount(), user);
        if (entry == null) {
            return false;
        }
        open(from, user, entry.ref());
        return true;
    }

    private static void show(BaseFragment from, long owner, AstraGifts.Entry entry) {
        AstraGifts.Saved saved = AstraGifts.saved(from.getCurrentAccount(), owner, entry);
        if (saved != null) {
            open(from, saved, null);
        }
    }

    // What Telegram's screen of a gift asks here about AstraGram's one.

    /** The gift as it is now, after a change; null when it is gone. */
    public static AstraGifts.Saved reload(int account, AstraGifts.Saved saved) {
        AstraGifts.Entry entry = AstraGifts.find(account, saved.owner, saved.entry.ref());
        return entry == null ? null : AstraGifts.saved(account, saved.owner, entry);
    }

    private static boolean isOwner(int account, AstraGifts.Saved saved) {
        return saved.owner == AstraOwn.user(account);
    }

    /** What the owner of an ordinary gift can exchange it for; 0 when it can't be. */
    public static long worth(int account, AstraGifts.Saved saved) {
        return isOwner(account, saved) && saved.entry.look == null ? AstraGifts.worth(account, saved.entry) : 0;
    }

    public static String convertText(int account, AstraGifts.Saved saved) {
        long worth = worth(account, saved);
        String stars = AstraStrings.t(AstraOwn.grouped(worth) + " " + AstraUI.plural(worth, "звезду", "звезды", "звёзд", "Star", "Stars"), AstraOwn.grouped(worth) + " " + (worth == 1 ? "Star" : "Stars"));
        return AstraStrings.t("Обменять подарок «" + title(account, saved.entry) + "» на **" + stars + "** AstraGram?\n\nОтменить это нельзя: подарок исчезнет из профиля навсегда.",
            "Do you want to convert \"" + title(account, saved.entry) + "\" to **" + stars + "** of AstraGram?\n\nThis action cannot be undone. This will permanently destroy the gift.");
    }

    public static void convert(BaseFragment from, AstraGifts.Saved saved) {
        if (from == null) {
            return;
        }
        int account = from.getCurrentAccount();
        long worth = worth(account, saved);
        Runnable action = () -> AstraGifts.convert(account, saved.entry, (result, answer) -> {
            if (result != AstraGifts.Result.DONE) {
                said(from, result, null);
                return;
            }
            AstraStars page = new AstraStars();
            AndroidUtilities.runOnUIThread(() -> org.telegram.ui.Components.BulletinFactory.of(page).createSimpleBulletin(R.raw.stars_topup, LocaleController.getString(R.string.Gift2ConvertedTitle),
                LocaleController.formatPluralStringComma("Gift2Converted", (int) worth)).show(), 500);
            from.presentFragment(page);
        });
        if (saved.entry.id == 0) {
            action.run();
        } else {
            connected(from, action);
        }
    }

    /** Takes who gave the gift off its card. */
    public static void dropOriginal(int account, AstraGifts.Saved saved) {
        AstraGifts.setKeepsOriginal(account, saved.entry.ref(), false);
    }

    /** The variants of the gift's kind, for the list behind its model, symbol and backdrop. */
    public static ArrayList<TL_stars.StarGiftAttribute> attributes(int account, AstraGifts.Saved saved) {
        ArrayList<TL_stars.StarGiftAttribute> result = AstraGiftCatalog.known(account, saved.entry.gift);
        return result == null ? new ArrayList<>() : result;
    }

    /** The gift's name and its owner's profile: AstraGram's gifts have no pages of their own. */
    public static String shareText(int account, AstraGifts.Saved saved) {
        org.telegram.tgnet.TLRPC.User owner = org.telegram.messenger.MessagesController.getInstance(account).getUser(saved.owner);
        String name = owner == null ? null : UserObject.getPublicUsername(owner);
        String text = "🎁 " + title(account, saved.entry) + AstraStrings.t(" в AstraGram", " in AstraGram");
        return name == null ? text : text + "\nhttps://" + org.telegram.messenger.MessagesController.getInstance(account).linkPrefix + "/" + name;
    }

    /** The gift as the theme of a chat names it. */
    public static TL_stars.TL_starGiftUnique themed(int account, AstraGifts.Saved saved) {
        org.telegram.ui.ActionBar.EmojiThemes theme = AstraChatTheme.bySlug(account, AstraChatTheme.slug(saved));
        return theme == null ? null : theme.getThemeGift();
    }

    // Crafting on Telegram's screen of it.

    public static boolean isOwnRef(TL_stars.StarGift gift) {
        return gift instanceof AstraGifts.Unique && ((AstraGifts.Unique) gift).ref != null;
    }

    /** Three gifts give an even chance, four give three in four; fewer cannot be crafted. */
    public static int craftChance(int count) {
        return count < AstraGifts.MIN_CRAFT ? 0 : (count - 1) * AstraGifts.CRAFT_STEP;
    }

    public static boolean canCraft(BaseFragment from, int count) {
        if (count >= AstraGifts.MIN_CRAFT) {
            return true;
        }
        AstraUI.toast(from, craftNeeds());
        return false;
    }

    public static String craftNeeds() {
        return AstraStrings.t("Для крафта нужно три или четыре подарка", "Crafting takes three or four gifts");
    }

    public static String craftSelect() {
        return AstraStrings.t("Добавьте в крафт **три или четыре** улучшенных\nподарка AstraGram, можно разных видов.", "Add **three or four** upgraded AstraGram\ngifts to the craft, of any kinds.");
    }

    public static String craftText(String title) {
        return AstraStrings.t("Добавьте **3 или 4** подарка, чтобы создать новый\n**" + title + "**.\n\nЕсли не повезёт, все выбранные подарки\n**исчезнут**.", "Add **3 or 4** gifts to craft new\n**" + title + "**.\n\nIf crafting fails, all selected gifts\nwill be **lost**.");
    }

    public static String buyMore() {
        return AstraStrings.t("Купить подарок", "Buy a Gift");
    }

    public static String noneToCraft() {
        return AstraStrings.t("Других улучшенных подарков нет.\nКупите подарок и улучшите его.", "You don't have other upgraded gifts.\nBuy a gift and upgrade it.");
    }

    public static void looks(int account, long gift, AstraGiftCatalog.Attributes done) {
        AstraGiftCatalog.attributes(account, gift, done);
    }

    /** The account's upgraded gifts, to pick from for a craft. */
    public static ArrayList<TL_stars.SavedStarGift> craftable(int account) {
        ArrayList<TL_stars.SavedStarGift> result = new ArrayList<>();
        long self = AstraOwn.user(account);
        for (AstraGifts.Entry entry : AstraGifts.entries(account, self)) {
            AstraGifts.Saved saved = entry.look == null ? null : AstraGifts.saved(account, self, entry);
            if (saved != null && saved.gift instanceof AstraGifts.Unique) {
                result.add(saved);
            }
        }
        return result;
    }

    public static ArrayList<TL_stars.SavedStarGift> pinned(int account) {
        ArrayList<TL_stars.SavedStarGift> result = new ArrayList<>();
        long self = AstraOwn.user(account);
        for (AstraGifts.Entry entry : AstraGifts.entries(account, self)) {
            AstraGifts.Saved saved = entry.pinned > 0 ? AstraGifts.saved(account, self, entry) : null;
            if (saved != null) {
                result.add(saved);
            }
        }
        return result;
    }

    /** {@code done} gets the crafted gift or null without luck, {@code failed} runs when nothing was crafted. */
    public static void craft(BaseFragment from, ArrayList<TL_stars.StarGift> gifts, Utilities.Callback<AstraGifts.Saved> done, Runnable failed) {
        if (from == null) {
            failed.run();
            return;
        }
        int account = from.getCurrentAccount();
        long self = AstraOwn.user(account);
        ArrayList<AstraGifts.Entry> entries = new ArrayList<>();
        for (TL_stars.StarGift gift : gifts) {
            AstraGifts.Entry entry = isOwnRef(gift) ? AstraGifts.find(account, self, ((AstraGifts.Unique) gift).ref) : null;
            if (entry != null) {
                entries.add(entry);
            }
        }
        if (entries.size() < AstraGifts.MIN_CRAFT) {
            failed.run();
            return;
        }
        AstraGifts.craft(account, entries, (result, answer) -> {
            if (result == AstraGifts.Result.DONE) {
                AstraGifts.Entry first = answer.optJSONObject("crafted").optBoolean("success") ? AstraGifts.find(account, self, entries.get(0).ref()) : null;
                done.run(first == null ? null : AstraGifts.saved(account, self, first));
                return;
            }
            failed.run();
            if (result == AstraGifts.Result.REFUSED) {
                AstraUI.toast(from, AstraStrings.t("У этого подарка нет других моделей", "This gift has no other models"));
            } else {
                said(from, AstraGifts.Result.FAILED, null);
            }
        });
    }

    /** The line under the table of somebody else's gift. */
    public static String note() {
        return AstraStrings.t("Подарок AstraGram, его видят пользователи AstraGram", "An AstraGram gift, AstraGram users see it");
    }

    /** The price the owner gave the gift; null without one. */
    public static String price(int account, AstraGifts.Saved saved) {
        JSONObject prices = isOwner(account, saved) ? AstraOwn.values(account).optJSONObject("giftPrices") : null;
        long price = prices == null ? 0 : prices.optLong(saved.entry.ref());
        return price > 0 ? AstraOwn.grams(price) + " TON" : null;
    }

    public static String priceTitle() {
        return AstraStrings.t("Цена", "Price");
    }

    public static boolean isWorn(int account, TL_stars.TL_starGiftUnique gift) {
        String ref = AstraGifts.wornRef(account);
        AstraGifts.Entry entry = ref == null ? null : AstraGifts.find(account, AstraOwn.user(account), ref);
        TL_stars.TL_starGiftUnique worn = entry == null || entry.look == null ? null : AstraGifts.unique(account, entry.gift, entry.look, AstraOwn.user(account));
        return worn != null && worn.id == gift.id;
    }

    public static boolean isOwn(TL_stars.StarGift gift) {
        return gift instanceof AstraGifts.Unique;
    }

    /** The menu of the three dots. */
    public static void addOptions(ItemOptions options, BaseFragment from, AstraGifts.Saved saved, StarGiftSheet sheet, Runnable dismiss, Utilities.Callback<Integer> changed) {
        if (from == null) {
            return;
        }
        int account = from.getCurrentAccount();
        AstraGifts.Entry entry = saved.entry;
        if (!isOwner(account, saved)) {
            options.add(R.drawable.menu_gift, AstraStrings.t("Подарить", "Give a Gift"), () -> {
                dismiss.run();
                AstraGiftShop.open(from, saved.owner);
            });
            addShare(options, from, saved, sheet);
            if (entry.canTakeBack) {
                options.add(R.drawable.msg_delete, AstraStrings.t("Забрать подарок", "Take the Gift Back"), true, () -> {
                    dismiss.run();
                    takeBack(from, saved.owner, entry);
                });
            }
            return;
        }
        boolean worn = entry.ref().equals(AstraGifts.wornRef(account));
        if (!entry.hidden) {
            options.add(entry.pinned > 0 ? R.drawable.msg_unpin : R.drawable.msg_pin, LocaleController.getString(entry.pinned > 0 ? R.string.Gift2Unpin : R.string.Gift2Pin), () -> connected(from, () ->
                AstraGifts.setMeta(account, entry, "pinned", entry.pinned == 0, (result, answer) -> {
                    if (result == AstraGifts.Result.REFUSED && entry.pinned == 0 && from.getParentActivity() != null) {
                        // As many as fit are pinned: Telegram's question which of them to replace.
                        new ProfileGiftsContainer.UnpinSheet(from.getParentActivity(), saved.owner, saved, from.getResourceProvider(), () -> org.telegram.ui.Components.BulletinFactory.of(from)).show();
                    } else if (result == AstraGifts.Result.DONE) {
                        org.telegram.ui.Components.BulletinFactory bulletins = org.telegram.ui.Components.BulletinFactory.of(from);
                        (entry.pinned == 0 ? bulletins.createSimpleBulletin(R.raw.ic_pin, LocaleController.getString(R.string.Gift2PinnedTitle), LocaleController.getString(R.string.Gift2PinnedSubtitle))
                            : bulletins.createSimpleBulletin(R.raw.ic_unpin, LocaleController.getString(R.string.Gift2Unpinned))).show();
                    } else {
                        said(from, result, null);
                    }
                    changed.run(0);
                })));
        }
        if (entry.look == null || sheet == null) {
            options.add(worn ? R.drawable.menu_takeoff : R.drawable.menu_wear, worn ? AstraStrings.t("Снять", "Take Off") : LocaleController.getString(R.string.Gift2Wear), () -> wear(from, saved, () -> changed.run(0)));
        }
        if (entry.look != null) {
            options.add(R.drawable.outline_craft, LocaleController.getString(R.string.GiftCraft), () -> connected(from, () -> {
                if (sheet != null) {
                    sheet.openOwnCrafting();
                } else if (from.getParentActivity() != null) {
                    StarGiftSheet card = new StarGiftSheet(from.getParentActivity(), account, saved.owner, from.getResourceProvider()).set(saved, null);
                    card.show();
                    AndroidUtilities.runOnUIThread(card::openOwnCrafting, 350);
                }
            }));
        }
        if (entry.look != null) {
            options.add(R.drawable.msg_colors, LocaleController.getString(R.string.GiftThemesSetIn), () -> {
                if (sheet != null) {
                    sheet.openSetAsTheme();
                } else if (from.getParentActivity() != null) {
                    new StarGiftSheet(from.getParentActivity(), account, saved.owner, from.getResourceProvider()).set(saved, null).openSetAsTheme();
                }
            });
            options.add(R.drawable.msg_edit, AstraStrings.t("Выбрать номер", "Pick a Number"), () -> {
                dismiss.run();
                connected(from, () -> number(from, entry));
            });
            if (sheet == null) {
                options.add(R.drawable.menu_edit_price, AstraStrings.ownProfileGiftPrice(), () -> askPrice(from, saved));
            }
        }
        addShare(options, from, saved, sheet);
        options.add(entry.hidden ? R.drawable.menu_show_on_profile : R.drawable.menu_hide_from_profile, LocaleController.getString(entry.hidden ? R.string.Gift2ShowOnProfile : R.string.Gift2HideFromProfile), () -> toggleShow(from, saved, () -> changed.run(0)));
        if (entry.look == null) {
            options.add(R.drawable.menu_transfer, LocaleController.getString(R.string.Gift2TransferOption), () -> {
                dismiss.run();
                giveAway(from, saved);
            });
        }
        String title = title(account, entry);
        options.add(R.drawable.msg_delete, AstraStrings.t("Убрать из профиля", "Remove from the Profile"), true, () -> AstraUI.confirm(from.getParentActivity(), AstraStrings.t("Убрать подарок?", "Remove the gift?"),
            AstraStrings.t("Подарок «" + title + "» исчезнет из вашего профиля.", "The gift \"" + title + "\" leaves your profile."), AstraStrings.t("Убрать", "Remove"), true, () -> {
                dismiss.run();
                AstraGifts.remove(account, entry, (result, answer) -> said(from, result, null));
            }));
    }

    private static void addShare(ItemOptions options, BaseFragment from, AstraGifts.Saved saved, StarGiftSheet sheet) {
        options.add(R.drawable.msg_link2, LocaleController.getString(R.string.CopyLink), () -> AstraUI.copy(from, shareText(from.getCurrentAccount(), saved)));
        options.add(R.drawable.msg_share, LocaleController.getString(R.string.ShareFile), () -> {
            if (sheet != null) {
                sheet.onSharePressed(null);
            } else if (from.getParentActivity() != null) {
                new StarGiftSheet(from.getParentActivity(), from.getCurrentAccount(), saved.owner, from.getResourceProvider()) {
                    @Override
                    public org.telegram.ui.Components.BulletinFactory getBulletinFactory() {
                        return org.telegram.ui.Components.BulletinFactory.of(from);
                    }
                }.set(saved, null).onSharePressed(null);
            }
        });
    }

    /** Pins the gift instead of the pinned {@code old}. */
    public static void replacePinned(int account, AstraGifts.Saved old, AstraGifts.Saved pinned, Runnable done) {
        AstraGifts.setMeta(account, old.entry, "pinned", false, (result, answer) -> {
            if (result != AstraGifts.Result.DONE) {
                said(AstraUI.fragment(), result, null);
                return;
            }
            AstraGifts.setMeta(account, pinned.entry, "pinned", true, (pinResult, pinAnswer) -> {
                if (pinResult == AstraGifts.Result.DONE) {
                    done.run();
                } else {
                    said(AstraUI.fragment(), pinResult, null);
                }
            });
        });
    }

    public static void wear(BaseFragment from, AstraGifts.Saved saved, Runnable changed) {
        int account = from.getCurrentAccount();
        boolean worn = saved.entry.ref().equals(AstraGifts.wornRef(account));
        connected(from, () -> AstraGifts.wear(account, worn ? null : saved.entry, (result, answer) -> {
            said(from, result, worn ? AstraStrings.t("Подарок снят", "The gift is off")
                : AstraStrings.t("Подарок теперь рядом с вашим именем. В обычном Telegram остаётся ваш прежний статус", "The gift is now beside your name. The regular Telegram app keeps showing your own status"));
            changed.run();
        }));
    }

    public static void toggleShow(BaseFragment from, AstraGifts.Saved saved, Runnable changed) {
        connected(from, () -> AstraGifts.setMeta(from.getCurrentAccount(), saved.entry, "hidden", !saved.entry.hidden, (result, answer) -> {
            said(from, result, null);
            changed.run();
        }));
    }

    public static void giveAway(BaseFragment from, AstraGifts.Saved saved) {
        if (saved.entry.look != null) {
            AstraUI.done(from, AstraStrings.t("Улучшенный подарок передать нельзя: дарятся только обычные", "An upgraded gift can't be passed on: only ordinary gifts are given"));
            return;
        }
        connected(from, () -> transfer(from, saved.entry));
    }

    public static void askPrice(BaseFragment from, AstraGifts.Saved saved) {
        AstraMoney.askGiftPrice(from, saved.entry.ref());
    }

    public interface Looks {
        void run(ArrayList<TL_stars.StarGiftAttribute> looks);
    }

    /** The looks the free upgrade picks from, for the page before it. */
    public static void looks(BaseFragment from, AstraGifts.Saved saved, Looks callback) {
        connected(from, () -> AstraGiftCatalog.attributes(from.getCurrentAccount(), saved.entry.gift, list -> {
            if (list.isEmpty()) {
                AstraUI.toast(from, AstraStrings.t("У этого подарка в Telegram нет уникальных версий", "Telegram has no unique versions of this gift"));
            } else {
                callback.run(list);
            }
        }));
    }

    /** The upgraded gift, or null when it could not be upgraded. */
    public static void upgrade(BaseFragment from, AstraGifts.Saved saved, boolean keepsOriginal, Utilities.Callback<AstraGifts.Saved> done) {
        int account = from.getCurrentAccount();
        AstraGifts.upgrade(account, saved.entry, (result, answer) -> {
            if (result == AstraGifts.Result.DONE && keepsOriginal) {
                AstraGifts.setKeepsOriginal(account, saved.entry.ref(), true);
            }
            AstraGifts.Saved upgraded = result == AstraGifts.Result.DONE ? reload(account, saved) : null;
            if (upgraded == null) {
                AstraUI.message(from.getParentActivity(), AstraStrings.t("Не получилось улучшить", "Couldn't Upgrade"), whyNotUpgraded(account, saved, result));
            }
            done.run(upgraded);
        });
    }

    private static String whyNotUpgraded(int account, AstraGifts.Saved saved, AstraGifts.Result result) {
        if (result == AstraGifts.Result.REFUSED) {
            return AstraStrings.t("У этого подарка в Telegram нет уникальных версий, выбрать вид не из чего.", "Telegram has no unique versions of this gift, so there is no look to pick.");
        } else if (result == AstraGifts.Result.LIMIT) {
            return AstraStrings.t("Слишком много действий подряд. Попробуйте через минуту.", "Too many actions in a row. Try again in a minute.");
        } else if (!org.telegram.messenger.ApplicationLoader.isNetworkOnline()) {
            return AstraStrings.t("Нет интернета. Подарок остался прежним, улучшить его можно, когда связь появится.", "No internet connection. The gift is as it was; upgrade it once you are online.");
        } else if (AstraGifts.find(account, saved.owner, saved.entry.ref()) == null) {
            return AstraStrings.t("Этого подарка больше нет в вашем профиле.", "This gift is no longer on your profile.");
        }
        return AstraStrings.t("Сервер AstraGram не ответил. Подарок остался прежним, попробуйте чуть позже.", "The AstraGram server did not answer. The gift is as it was, try again later.");
    }

    // What the actions do.

    static void said(BaseFragment from, AstraGifts.Result result, String text) {
        if (result == AstraGifts.Result.DONE) {
            if (text != null) {
                AstraUI.done(from, text);
            }
        } else if (result == AstraGifts.Result.LIMIT) {
            AstraUI.toast(from, AstraStrings.t("Сейчас подарить нельзя: можно до 20 подарков в день, до 10 одному человеку и до 100 в одном профиле",
                "Can't give now: up to 20 gifts a day, 10 to one person and 100 on one profile"));
        } else {
            AstraUI.toast(from, AstraStrings.t("Не получилось. Проверьте интернет и попробуйте ещё раз", "Couldn't do it. Check the connection and try again"));
        }
    }

    /** Runs the action once the account is connected to the server, asking first when it is not. */
    static void connected(BaseFragment from, Runnable action) {
        int account = from.getCurrentAccount();
        if (AstraBot.isLinked(account) || AstraStudio.isStudio(account)) {
            action.run();
            return;
        }
        if (!AstraBot.isAvailable()) {
            AstraUI.toast(from, AstraStrings.t("Подключение к серверу AstraGram выключено в настройках", "The connection to the AstraGram server is off in the settings"));
            return;
        }
        AstraUI.confirm(from.getParentActivity(), AstraStrings.moneyConnectTitle(), AstraStrings.t(
            "Подарки, которые видят другие, хранятся на сервере AstraGram. Подключение идёт через бота @" + AstraBot.username() + ", без сообщений в его чат. Сервер получит ваш Telegram ID, имя и юзернейм.",
            "Gifts others can see are kept on the AstraGram server. It is connected through the bot @" + AstraBot.username() + ", with no message in its chat. The server gets your Telegram ID, name and username."),
            AstraStrings.moneyConnect(), false, () -> AstraBot.link(account, ok -> {
                if (ok) {
                    AndroidUtilities.runOnUIThread(action, 1500);
                } else {
                    AstraUI.toast(from, AstraStrings.t("Не получилось подключиться. Попробуйте позже", "Couldn't connect. Try again later"));
                }
            }));
    }

    private static void number(BaseFragment from, AstraGifts.Entry entry) {
        int account = from.getCurrentAccount();
        String balance = AstraOwn.grouped(AstraOwn.stars(account));
        AstraUI.inputNumber(from.getParentActivity(), AstraStrings.giftNumber(), AstraStrings.t("От 1 до 1 000 000. Цена в звёздах: одна цифра 10 000, две 5 000, три 2 500, длиннее 500. У вас " + balance + ".",
            "From 1 to 1,000,000. In Stars: one digit 10,000, two 5,000, three 2,500, longer 500. You have " + balance + "."), entry.look.optInt("n"), text -> {
                Long number = AstraOwn.parse(text, 1, 1_000_000);
                if (number == null) {
                    AstraUI.toast(from, AstraStrings.ownProfileBadValue());
                    return;
                }
                if (number == entry.look.optInt("n")) {
                    return;
                }
                long price = number < 10 ? 10000 : number < 100 ? 5000 : number < 1000 ? 2500 : 500;
                if (!AstraOwn.takeStars(account, price)) {
                    AstraUI.toast(from, AstraStrings.t("Этот номер стоит " + AstraOwn.grouped(price) + " звёзд, у вас " + balance, "This number costs " + AstraOwn.grouped(price) + " Stars, you have " + balance));
                    return;
                }
                AstraGifts.setNumber(account, entry, number, (result, answer) -> {
                    if (result == AstraGifts.Result.DONE) {
                        AstraOwn.noteStars(account, "number", price, 0, title(account, entry));
                        AstraUI.done(from, AstraStrings.t("Теперь у подарка номер #" + number, "The gift now has number #" + number));
                    } else {
                        AstraOwn.giveStarsBack(account, price);
                        AstraUI.toast(from, result == AstraGifts.Result.REFUSED ? AstraStrings.giftNumberTaken() : AstraStrings.giftNumberFailed());
                    }
                });
            });
    }

    /** Telegram's list of people, then its card of what goes to whom. */
    private static void transfer(BaseFragment from, AstraGifts.Entry entry) {
        int account = from.getCurrentAccount();
        TL_stars.StarGift gift = AstraGiftCatalog.gift(account, entry.gift);
        android.content.Context context = from.getParentActivity();
        if (context == null || gift == null) {
            return;
        }
        GiftRecipientSheet[] sheet = new GiftRecipientSheet[1];
        GiftRecipientSheet.Transfer transfer = new GiftRecipientSheet.Transfer();
        transfer.title = LocaleController.getString(R.string.Gift2TransferShort);
        transfer.onSelected = dialog -> {
            org.telegram.tgnet.TLRPC.User user = dialog > 0 ? from.getMessagesController().getUser(dialog) : null;
            if (user == null || user.bot || UserObject.isUserSelf(user) || user.id == 777000) {
                org.telegram.ui.Components.BulletinFactory.of(sheet[0].container, from.getResourceProvider()).createSimpleBulletin(R.raw.error, AstraStrings.t("Подарок AstraGram можно передать только человеку", "An AstraGram gift can only go to a person")).show();
                return;
            }
            askTransfer(from, context, gift, user, (text, anonymous) -> {
                sheet[0].dismiss();
                AstraGifts.transfer(account, entry, user.id, text, anonymous, (result, answer) -> {
                    if (result != AstraGifts.Result.DONE) {
                        said(from, result, null);
                        return;
                    }
                    if (anonymous) {
                        // No message goes to the chat.
                        AstraUI.done(from, AstraStrings.t("Подарок передан анонимно. Получатель: " + UserObject.getUserName(user), "The gift went to " + UserObject.getUserName(user) + " anonymously"));
                        return;
                    }
                    toChat(from, user.id, () -> AstraStrings.t("Подарок передан. Получатель: " + UserObject.getUserName(user), "The gift went to " + UserObject.getUserName(user)));
                });
            });
        };
        sheet[0] = GiftRecipientSheet.createTransfer(context, account, org.telegram.messenger.BirthdayController.getInstance(account).getState(), transfer, from.getResourceProvider());
        sheet[0].show();
    }

    private static void askTransfer(BaseFragment from, android.content.Context context, TL_stars.StarGift gift, org.telegram.tgnet.TLRPC.User user, Utilities.Callback2<String, Boolean> done) {
        Theme.ResourcesProvider colors = from.getResourceProvider();
        LinearLayout layout = new LinearLayout(context);
        layout.setOrientation(LinearLayout.VERTICAL);
        layout.addView(new StarGiftSheet.GiftTransferTopView(context, gift, user), LayoutHelper.createLinear(LayoutHelper.MATCH_PARENT, LayoutHelper.WRAP_CONTENT, 0, -4, 0, 0));
        TextView text = new TextView(context);
        text.setTextColor(Theme.getColor(Theme.key_dialogTextBlack, colors));
        text.setTextSize(TypedValue.COMPLEX_UNIT_DIP, 16);
        text.setText(AndroidUtilities.replaceTags(LocaleController.formatString(R.string.Gift2TransferText, gift.title, UserObject.getForcedFirstName(user))));
        layout.addView(text, LayoutHelper.createLinear(LayoutHelper.MATCH_PARENT, LayoutHelper.WRAP_CONTENT, 24, 4, 24, 4));
        org.telegram.ui.Components.TableView table = new org.telegram.ui.Components.TableView(context, colors);
        table.addRow(LocaleController.getString(R.string.Gift2Value), StarsIntroActivity.replaceStarsWithPlain("⭐️ " + LocaleController.formatNumber(gift.stars, ','), .8f));
        if (gift.limited) {
            StarsIntroActivity.addAvailabilityRow(table, from.getCurrentAccount(), gift, colors);
        }
        layout.addView(table, LayoutHelper.createLinear(LayoutHelper.MATCH_PARENT, LayoutHelper.WRAP_CONTENT, 23, 16, 23, 4));
        android.widget.EditText field = AstraUI.field(context, AstraStrings.t("Подпись (необязательно)", "Caption (optional)"), "", InputType.TYPE_CLASS_TEXT | InputType.TYPE_TEXT_FLAG_CAP_SENTENCES, 255);
        layout.addView(field, LayoutHelper.createLinear(LayoutHelper.MATCH_PARENT, LayoutHelper.WRAP_CONTENT, 24, 8, 24, 4));
        new org.telegram.ui.ActionBar.AlertDialog.Builder(context, colors)
            .setView(layout)
            .setPositiveButton(LocaleController.getString(R.string.Gift2TransferDo), (dialog, which) -> {
                AndroidUtilities.hideKeyboard(field);
                done.run(field.getText().toString().trim(), false);
            })
            .setNeutralButton(AstraStrings.t("Анонимно", "Anonymously"), (dialog, which) -> {
                AndroidUtilities.hideKeyboard(field);
                done.run(field.getText().toString().trim(), true);
            })
            .setNegativeButton(LocaleController.getString(R.string.Cancel), null)
            .show();
    }

    interface Text {
        String get();
    }

    /** The chat the gift went to, where its message is, as Telegram does. */
    static void toChat(BaseFragment from, long user, Text text) {
        BaseFragment last = org.telegram.ui.LaunchActivity.getSafeLastFragment();
        BaseFragment on = last == null ? from : last;
        if (on instanceof org.telegram.ui.ChatActivity && ((org.telegram.ui.ChatActivity) on).getDialogId() == user) {
            AstraUI.done(on, text.get());
            return;
        }
        org.telegram.ui.ChatActivity chat = org.telegram.ui.ChatActivity.of(user);
        on.presentFragment(chat);
        AndroidUtilities.runOnUIThread(() -> {
            AstraUI.done(chat, text.get());
            if (org.telegram.ui.LaunchActivity.instance != null) {
                org.telegram.ui.LaunchActivity.instance.getFireworksOverlay().start(true);
            }
        }, 500);
    }

    static void takeBack(BaseFragment from, long owner, AstraGifts.Entry entry) {
        int account = from.getCurrentAccount();
        String name = AstraOwn.userName(account, owner);
        TL_stars.StarGift gift = AstraGiftCatalog.gift(account, entry.gift);
        AstraUI.confirm(from.getParentActivity(), AstraStrings.t("Забрать подарок?", "Take the gift back?"),
            AstraStrings.t("Подарок исчезнет из профиля получателя, а звёзды вернутся вам. Сообщение о подарке останется в чате. Получатель: " + name + ".", "The gift leaves " + name + "'s profile, and its Stars come back to you. The message about it stays in the chat."),
            AstraStrings.t("Забрать", "Take Back"), true, () -> AstraGifts.takeBack(account, owner, entry, (result, answer) -> {
                if (result == AstraGifts.Result.DONE) {
                    long price = gift == null ? 0 : gift.stars;
                    AstraOwn.giveStarsBack(account, price);
                    AstraOwn.noteStars(account, "returned", price, owner, gift == null ? "" : gift.title);
                    AstraUI.done(from, AstraStrings.t("Подарок забран, звёзды вернулись", "The gift is taken back, and its Stars are yours again"));
                } else if (result == AstraGifts.Result.REFUSED) {
                    AstraUI.toast(from, AstraStrings.t("Подарок уже улучшили или убрали из профиля: забрать его нельзя", "The gift was upgraded or taken off the profile: it can't be taken back"));
                } else {
                    AstraUI.toast(from, AstraStrings.t("Не получилось забрать. Проверьте интернет и попробуйте ещё раз", "Couldn't take it back. Check the connection and try again"));
                }
            }));
    }
}
