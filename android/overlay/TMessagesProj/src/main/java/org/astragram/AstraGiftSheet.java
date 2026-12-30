package org.astragram;

import android.text.InputType;
import android.util.TypedValue;
import android.widget.LinearLayout;
import android.widget.ScrollView;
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
import org.telegram.ui.Stars.StarGiftSheet;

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

    public static void open(BaseFragment from, AstraGifts.Saved saved) {
        open(from, saved.owner, saved.entry.ref());
    }

    static void open(BaseFragment from, long owner, String ref) {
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

    private static void show(BaseFragment from, long owner, AstraGifts.Entry entry) {
        if (from.getParentActivity() == null) {
            return;
        }
        AstraGifts.Saved saved = AstraGifts.saved(from.getCurrentAccount(), owner, entry);
        if (saved != null) {
            new StarGiftSheet(from.getParentActivity(), from.getCurrentAccount(), owner, from.getResourceProvider()).set(saved, null).show();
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

    public static boolean canUpgrade(int account, AstraGifts.Saved saved) {
        return isOwner(account, saved) && saved.entry.look == null;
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
    public static void addOptions(ItemOptions options, BaseFragment from, AstraGifts.Saved saved, Runnable dismiss, Utilities.Callback<Integer> changed) {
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
                    if (result == AstraGifts.Result.REFUSED) {
                        AstraUI.toast(from, AstraStrings.t("Закрепить можно не больше 6 подарков", "You can pin up to 6 gifts"));
                    } else {
                        said(from, result, null);
                    }
                    changed.run(0);
                })));
        }
        if (entry.look == null) {
            options.add(worn ? R.drawable.menu_takeoff : R.drawable.menu_wear, worn ? AstraStrings.t("Снять", "Take Off") : LocaleController.getString(R.string.Gift2Wear), () -> wear(from, saved, () -> changed.run(0)));
        }
        options.add(R.drawable.outline_craft, LocaleController.getString(R.string.GiftCraft), () -> {
            if (entry.look == null) {
                AstraUI.toast(from, AstraStrings.t("Сначала улучшите подарок: крафтить можно только улучшенные", "Upgrade the gift first: only upgraded gifts can be crafted"));
                return;
            }
            dismiss.run();
            connected(from, () -> craft(from, entry));
        });
        if (entry.look != null) {
            options.add(R.drawable.msg_edit, AstraStrings.t("Выбрать номер", "Pick a Number"), () -> {
                dismiss.run();
                connected(from, () -> number(from, entry));
            });
        }
        options.add(R.drawable.msg_share, LocaleController.getString(R.string.ShareFile), () -> share(from, saved));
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

    public static void share(BaseFragment from, AstraGifts.Saved saved) {
        String title = title(from.getCurrentAccount(), saved.entry);
        android.content.Intent intent = new android.content.Intent(android.content.Intent.ACTION_SEND);
        intent.setType("text/plain");
        intent.putExtra(android.content.Intent.EXTRA_TEXT, AstraStrings.t("🎁 Мой подарок в AstraGram: " + title + "\nЭто подарок приложения AstraGram, его видно там в моём профиле",
            "🎁 My gift in AstraGram: " + title + "\nIt is a gift of the AstraGram app, shown there on my profile"));
        from.getParentActivity().startActivity(android.content.Intent.createChooser(intent, null));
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
    public static void upgrade(BaseFragment from, AstraGifts.Saved saved, Utilities.Callback<AstraGifts.Saved> done) {
        int account = from.getCurrentAccount();
        AstraGifts.upgrade(account, saved.entry, (result, answer) -> {
            AstraGifts.Saved upgraded = result == AstraGifts.Result.DONE ? reload(account, saved) : null;
            if (result == AstraGifts.Result.REFUSED) {
                AstraUI.toast(from, AstraStrings.t("У этого подарка в Telegram нет уникальных версий", "Telegram has no unique versions of this gift"));
            } else if (upgraded == null) {
                AstraUI.toast(from, AstraStrings.t("Не получилось улучшить. Проверьте интернет и попробуйте ещё раз", "Couldn't upgrade. Check the connection and try again"));
            }
            done.run(upgraded);
        });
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

    private static void craft(BaseFragment from, AstraGifts.Entry first) {
        int account = from.getCurrentAccount();
        ArrayList<AstraGifts.Entry> others = new ArrayList<>();
        ArrayList<String> names = new ArrayList<>();
        for (AstraGifts.Entry each : AstraGifts.entries(account, from.getUserConfig().getClientUserId())) {
            if (each.look != null && !each.ref().equals(first.ref())) {
                others.add(each);
                names.add(title(account, each));
            }
        }
        if (others.size() < AstraGifts.MIN_CRAFT - 1) {
            AstraUI.toast(from, AstraStrings.t("Для крафта нужны хотя бы три улучшенных подарка", "Crafting takes at least three upgraded gifts"));
            return;
        }
        boolean[] checked = new boolean[others.size()];
        android.app.Dialog[] dialog = new android.app.Dialog[1];
        org.telegram.ui.ActionBar.AlertDialog.Builder builder = new org.telegram.ui.ActionBar.AlertDialog.Builder(from.getParentActivity());
        builder.setTitle(AstraStrings.t("Крафт: " + title(account, first), "Craft: " + title(account, first)));
        LinearLayout list = new LinearLayout(from.getParentActivity());
        list.setOrientation(LinearLayout.VERTICAL);
        TextView hint = new TextView(from.getParentActivity());
        hint.setTextColor(color(Theme.key_dialogTextGray3));
        hint.setTextSize(TypedValue.COMPLEX_UNIT_DIP, 14);
        Runnable update = () -> {
            int count = 0;
            for (boolean each : checked) {
                count += each ? 1 : 0;
            }
            hint.setText(AstraStrings.t("Выберите 2 или 3 подарка: они уйдут в крафт. Шанс получить новую модель: " + count * 25 + "%. Если не повезёт, исчезнут все, и первый тоже.",
                "Pick 2 or 3 gifts: the craft uses them up. The chance of a new model: " + count * 25 + "%. Without luck all of them are gone, the first one too."));
        };
        update.run();
        list.addView(hint, LayoutHelper.createLinear(LayoutHelper.MATCH_PARENT, LayoutHelper.WRAP_CONTENT, 24, 0, 24, 8));
        for (int i = 0; i < others.size(); i++) {
            int index = i;
            org.telegram.ui.Cells.CheckBoxCell cell = new org.telegram.ui.Cells.CheckBoxCell(from.getParentActivity(), 1, null);
            cell.setText(names.get(i), "", false, false);
            cell.setOnClickListener(v -> {
                int count = 0;
                for (boolean each : checked) {
                    count += each ? 1 : 0;
                }
                if (!checked[index] && count >= AstraGifts.MAX_CRAFT - 1) {
                    return;
                }
                checked[index] = !checked[index];
                cell.setChecked(checked[index], true);
                update.run();
            });
            list.addView(cell, LayoutHelper.createLinear(LayoutHelper.MATCH_PARENT, 48, 8, 0, 8, 0));
        }
        ScrollView scroll = new ScrollView(from.getParentActivity());
        scroll.addView(list);
        builder.setView(scroll);
        builder.setNegativeButton(LocaleController.getString(R.string.Cancel), null);
        builder.setPositiveButton(AstraStrings.t("Скрафтить", "Craft"), (d, which) -> {
            ArrayList<AstraGifts.Entry> gifts = new ArrayList<>();
            gifts.add(first);
            for (int i = 0; i < checked.length; i++) {
                if (checked[i]) {
                    gifts.add(others.get(i));
                }
            }
            if (gifts.size() < AstraGifts.MIN_CRAFT) {
                AstraUI.toast(from, AstraStrings.t("Добавьте ещё подарков: всего нужно три или четыре", "Add more gifts: it takes three or four"));
                return;
            }
            AstraGifts.craft(account, gifts, (result, answer) -> {
                if (result == AstraGifts.Result.REFUSED) {
                    AstraUI.toast(from, AstraStrings.t("У этого подарка нет других моделей", "This gift has no other models"));
                } else if (result != AstraGifts.Result.DONE) {
                    said(from, AstraGifts.Result.FAILED, null);
                } else if (answer.optJSONObject("crafted").optBoolean("success")) {
                    open(from, from.getUserConfig().getClientUserId(), first.ref());
                } else {
                    AstraUI.toast(from, AstraStrings.t("Не повезло: подарки израсходованы", "No luck: the gifts are used up"));
                }
            });
        });
        builder.show();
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

    private static void transfer(BaseFragment from, AstraGifts.Entry entry) {
        int account = from.getCurrentAccount();
        AstraGiftShop.pickUser(from, user -> {
            String name = UserObject.getUserName(user);
            AstraUI.input(from.getParentActivity(), AstraStrings.t("Передать подарок " + name + "?", "Transfer the gift to " + name + "?"),
                AstraStrings.t("Подарок уйдёт из вашего профиля в профиль " + name + ". В чат с " + name + " уйдёт сообщение о подарке.", "The gift leaves your profile for " + name + "'s. A message about it goes to your chat with " + name + "."),
                AstraStrings.t("Подпись (необязательно)", "Caption (optional)"), "", InputType.TYPE_CLASS_TEXT | InputType.TYPE_TEXT_FLAG_CAP_SENTENCES, 255,
                text -> AstraGifts.transfer(account, entry, user.id, text.trim(), false, (result, answer) -> said(from, result, AstraStrings.t("Подарок передан " + name, "The gift went to " + name))));
        });
    }

    static void takeBack(BaseFragment from, long owner, AstraGifts.Entry entry) {
        int account = from.getCurrentAccount();
        String name = AstraOwn.userName(account, owner);
        TL_stars.StarGift gift = AstraGiftCatalog.gift(account, entry.gift);
        AstraUI.confirm(from.getParentActivity(), AstraStrings.t("Забрать подарок?", "Take the gift back?"),
            AstraStrings.t("Подарок исчезнет из профиля " + name + ", а звёзды вернутся вам. Сообщение о подарке останется в чате.", "The gift leaves " + name + "'s profile, and its Stars come back to you. The message about it stays in the chat."),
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
