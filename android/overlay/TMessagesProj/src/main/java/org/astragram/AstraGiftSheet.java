package org.astragram;

import android.content.Context;
import android.graphics.Canvas;
import android.graphics.Paint;
import android.graphics.RadialGradient;
import android.graphics.Shader;
import android.text.InputFilter;
import android.text.InputType;
import android.text.TextUtils;
import android.util.TypedValue;
import android.view.Gravity;
import android.view.View;
import android.widget.EditText;
import android.widget.FrameLayout;
import android.widget.ImageView;
import android.widget.LinearLayout;
import android.widget.ScrollView;
import android.widget.TextView;

import org.json.JSONObject;
import org.telegram.messenger.AndroidUtilities;
import org.telegram.messenger.ImageLocation;
import org.telegram.messenger.LocaleController;
import org.telegram.messenger.R;
import org.telegram.messenger.UserObject;
import org.telegram.tgnet.TLRPC;
import org.telegram.tgnet.tl.TL_stars;
import org.telegram.ui.ActionBar.BaseFragment;
import org.telegram.ui.ActionBar.BottomSheet;
import org.telegram.ui.ActionBar.Theme;
import org.telegram.ui.Cells.TextCheckCell;
import org.telegram.ui.Components.AnimatedEmojiDrawable;
import org.telegram.ui.Components.BackupImageView;
import org.telegram.ui.Components.LayoutHelper;
import org.telegram.ui.ProfileActivity;
import org.telegram.ui.Stars.StarGiftPatterns;
import org.telegram.ui.Stories.recorder.ButtonWithCounterView;

import java.util.ArrayList;

/** One AstraGram gift: what it is and what can be done with it; and the purchase of one. */
public class AstraGiftSheet {
    private final BaseFragment from;
    private final int account;
    private final Context context;
    private final LinearLayout layout;
    private final BottomSheet sheet;

    private AstraGiftSheet(BaseFragment from) {
        this.from = from;
        account = from.getCurrentAccount();
        context = from.getParentActivity();
        layout = new LinearLayout(context);
        layout.setOrientation(LinearLayout.VERTICAL);
        ScrollView scroll = new ScrollView(context);
        scroll.addView(layout);
        BottomSheet.Builder builder = new BottomSheet.Builder(context, true);
        builder.setApplyTopPadding(false);
        builder.setApplyBottomPadding(false);
        builder.setCustomView(scroll);
        sheet = builder.create();
    }

    private static int color(int key) {
        return Theme.getColor(key);
    }

    /** The animation, on the backdrop and the pattern of an upgraded gift. */
    private static class Top extends FrameLayout {
        private TL_stars.starGiftAttributeBackdrop backdrop;
        private AnimatedEmojiDrawable pattern;
        private final Paint paint = new Paint(Paint.ANTI_ALIAS_FLAG);

        Top(Context context, int account, TL_stars.StarGift gift) {
            super(context);
            setWillNotDraw(false);
            for (TL_stars.StarGiftAttribute each : gift.attributes) {
                if (each instanceof TL_stars.starGiftAttributeBackdrop) {
                    backdrop = (TL_stars.starGiftAttributeBackdrop) each;
                } else if (each instanceof TL_stars.starGiftAttributePattern) {
                    pattern = new AnimatedEmojiDrawable(AnimatedEmojiDrawable.CACHE_TYPE_ALERT_PREVIEW_STATIC, account, ((TL_stars.starGiftAttributePattern) each).document);
                    pattern.addView(this);
                }
            }
            if (pattern != null && backdrop != null) {
                pattern.setColorFilter(new android.graphics.PorterDuffColorFilter(backdrop.pattern_color | 0xff000000, android.graphics.PorterDuff.Mode.SRC_IN));
            }
            TLRPC.Document document = gift.getDocument();
            BackupImageView image = new BackupImageView(context);
            image.getImageReceiver().setAutoRepeat(1);
            image.setImage(ImageLocation.getForDocument(document), "160_160", null, null, gift);
            addView(image, LayoutHelper.createFrame(150, 150, Gravity.CENTER_HORIZONTAL | Gravity.TOP, 0, 26, 0, 14));
        }

        @Override
        protected void onSizeChanged(int w, int h, int oldw, int oldh) {
            if (backdrop != null) {
                paint.setShader(new RadialGradient(w / 2f, h / 2f, Math.max(w, h) * 0.7f, backdrop.center_color | 0xff000000, backdrop.edge_color | 0xff000000, Shader.TileMode.CLAMP));
            }
        }

        @Override
        protected void onDraw(Canvas canvas) {
            if (backdrop == null) {
                return;
            }
            float radius = AndroidUtilities.dp(14);
            canvas.drawRoundRect(0, 0, getWidth(), getHeight() + radius, radius, radius, paint);
            if (pattern != null) {
                canvas.save();
                canvas.translate(getWidth() / 2f, AndroidUtilities.dp(101));
                StarGiftPatterns.drawPattern(canvas, pattern, getWidth(), getHeight(), 0.7f, 1f);
                canvas.restore();
            }
        }
    }

    private TextView text(CharSequence text, int size, int colorKey, boolean bold) {
        TextView view = new TextView(context);
        view.setText(text);
        view.setTextSize(TypedValue.COMPLEX_UNIT_DIP, size);
        view.setTextColor(color(colorKey));
        view.setGravity(Gravity.CENTER);
        if (bold) {
            view.setTypeface(AndroidUtilities.bold());
        }
        return view;
    }

    private void row(String title, CharSequence value, View.OnClickListener tap) {
        LinearLayout row = new LinearLayout(context);
        TextView left = text(title, 15, Theme.key_dialogTextGray3, false);
        left.setGravity(Gravity.LEFT);
        TextView right = text(value, 15, tap == null ? Theme.key_dialogTextBlack : Theme.key_dialogTextBlue2, false);
        right.setGravity(Gravity.RIGHT);
        row.addView(left, LayoutHelper.createLinear(LayoutHelper.WRAP_CONTENT, LayoutHelper.WRAP_CONTENT));
        row.addView(right, LayoutHelper.createLinear(0, LayoutHelper.WRAP_CONTENT, 1f, 16, 0, 0, 0));
        row.setOnClickListener(tap);
        layout.addView(row, LayoutHelper.createLinear(LayoutHelper.MATCH_PARENT, LayoutHelper.WRAP_CONTENT, 22, 9, 22, 9));
    }

    private void action(int icon, String title, boolean red, Runnable run) {
        LinearLayout row = new LinearLayout(context);
        row.setGravity(Gravity.CENTER_VERTICAL);
        row.setBackground(Theme.createSelectorDrawable(color(Theme.key_dialogButtonSelector), 2));
        ImageView image = new ImageView(context);
        image.setImageResource(icon);
        int key = red ? Theme.key_text_RedBold : Theme.key_dialogTextBlack;
        image.setColorFilter(color(red ? Theme.key_text_RedBold : Theme.key_dialogIcon));
        row.addView(image, LayoutHelper.createLinear(24, 24, 22, 0, 18, 0));
        TextView view = text(title, 16, key, false);
        view.setGravity(Gravity.LEFT);
        row.addView(view, LayoutHelper.createLinear(LayoutHelper.MATCH_PARENT, LayoutHelper.WRAP_CONTENT));
        row.setOnClickListener(v -> {
            sheet.dismiss();
            run.run();
        });
        layout.addView(row, LayoutHelper.createLinear(LayoutHelper.MATCH_PARENT, 48));
    }

    private void top(TL_stars.StarGift gift, CharSequence title, CharSequence subtitle) {
        layout.addView(new Top(context, account, gift), LayoutHelper.createLinear(LayoutHelper.MATCH_PARENT, 190));
        layout.addView(text(title, 21, Theme.key_dialogTextBlack, true), LayoutHelper.createLinear(LayoutHelper.MATCH_PARENT, LayoutHelper.WRAP_CONTENT, 22, 12, 22, 2));
        layout.addView(text(subtitle, 14, Theme.key_dialogTextGray3, false), LayoutHelper.createLinear(LayoutHelper.MATCH_PARENT, LayoutHelper.WRAP_CONTENT, 22, 0, 22, 10));
    }

    static String rarity(TL_stars.StarGiftAttribute each) {
        int weight = AstraGifts.weight(each);
        if (each.rarity instanceof TL_stars.TL_starGiftAttributeRarityUncommon) {
            return AstraStrings.t("необычный", "uncommon");
        } else if (each.rarity instanceof TL_stars.TL_starGiftAttributeRarityRare) {
            return AstraStrings.t("редкий", "rare");
        } else if (each.rarity instanceof TL_stars.TL_starGiftAttributeRarityEpic) {
            return AstraStrings.t("эпический", "epic");
        } else if (each.rarity instanceof TL_stars.TL_starGiftAttributeRarityLegendary) {
            return AstraStrings.t("легендарный", "legendary");
        }
        return weight / 10 + (weight % 10 == 0 ? "" : "." + weight % 10) + "%";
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
        AstraGifts.Saved saved = entry == null ? null : AstraGifts.saved(from.getCurrentAccount(), owner, entry);
        if (saved != null) {
            new AstraGiftSheet(from).show(saved);
        }
    }

    private void show(AstraGifts.Saved saved) {
        AstraGifts.Entry entry = saved.entry;
        long self = from.getUserConfig().getClientUserId();
        boolean own = saved.owner == self;
        top(saved.gift, title(account, entry), AstraStrings.t("Подарок AstraGram", "AstraGram gift"));
        if (!TextUtils.isEmpty(entry.text)) {
            layout.addView(text(entry.text, 16, Theme.key_dialogTextBlack, false), LayoutHelper.createLinear(LayoutHelper.MATCH_PARENT, LayoutHelper.WRAP_CONTENT, 22, 0, 22, 12));
        }
        if (entry.id != 0 && entry.from != saved.owner) {
            boolean hidden = entry.from == 0;
            TLRPC.User giver = from.getMessagesController().getUser(entry.from);
            row(AstraStrings.t("От кого", "From"), hidden ? AstraStrings.t("Имя скрыто", "Hidden name") : AstraOwn.userName(account, entry.from) + (entry.anonymous ? AstraStrings.t(" (видно только вам)", " (only you see it)") : ""),
                giver == null ? null : v -> {
                    sheet.dismiss();
                    from.presentFragment(ProfileActivity.of(giver.id));
                });
        }
        row(AstraStrings.t("Дата", "Date"), LocaleController.formatDateAudio(entry.date, false), null);
        for (TL_stars.StarGiftAttribute each : saved.gift.attributes) {
            String name = each instanceof TL_stars.starGiftAttributeModel ? AstraStrings.t("Модель", "Model") : each instanceof TL_stars.starGiftAttributePattern ? AstraStrings.t("Узор", "Pattern") : AstraStrings.t("Фон", "Backdrop");
            row(name, each.name + " · " + rarity(each), null);
        }
        JSONObject prices = AstraOwn.values(account).optJSONObject("giftPrices");
        if (own && prices != null && prices.optLong(entry.ref()) > 0) {
            row(AstraStrings.t("Цена (AstraGram)", "Price (AstraGram)"), AstraOwn.grams(prices.optLong(entry.ref())) + " TON", null);
        }
        if (own) {
            actions(entry);
        } else {
            action(R.drawable.msg_gift_premium, AstraStrings.t("Подарить", "Give a Gift"), false, () -> AstraGiftShop.open(from, saved.owner));
            if (entry.canTakeBack) {
                action(R.drawable.msg_delete, AstraStrings.t("Забрать подарок", "Take the Gift Back"), true, () -> takeBack(from, saved.owner, entry));
            }
        }
        layout.addView(new View(context), LayoutHelper.createLinear(1, 12));
        sheet.show();
    }

    private void actions(AstraGifts.Entry entry) {
        boolean worn = entry.ref().equals(AstraGifts.wornRef(account));
        AstraGifts.Done done = (result, answer) -> said(from, result, null);
        if (!entry.hidden) {
            action(entry.pinned > 0 ? R.drawable.msg_unpin : R.drawable.msg_pin, LocaleController.getString(entry.pinned > 0 ? R.string.Gift2Unpin : R.string.Gift2Pin), false, () -> connected(from, () ->
                AstraGifts.setMeta(account, entry, "pinned", entry.pinned == 0, (result, answer) -> {
                    if (result == AstraGifts.Result.REFUSED) {
                        AstraUI.toast(from, AstraStrings.t("Закрепить можно не больше 6 подарков", "You can pin up to 6 gifts"));
                    } else {
                        said(from, result, null);
                    }
                })));
        }
        if (entry.look == null) {
            action(R.drawable.msg_reactions, AstraStrings.t("Улучшить", "Upgrade"), false, () -> connected(from, () -> upgrade(from, entry)));
        }
        action(worn ? R.drawable.menu_takeoff : R.drawable.menu_wear, worn ? AstraStrings.t("Снять", "Take Off") : LocaleController.getString(R.string.Gift2Wear), false, () -> connected(from, () ->
            AstraGifts.wear(account, worn ? null : entry, (result, answer) -> said(from, result, worn ? AstraStrings.t("Подарок снят", "The gift is off")
                : AstraStrings.t("Подарок теперь рядом с вашим именем. В обычном Telegram остаётся ваш прежний статус", "The gift is now beside your name. The regular Telegram app keeps showing your own status")))));
        action(entry.hidden ? R.drawable.msg_message : R.drawable.menu_hide_gift, LocaleController.getString(entry.hidden ? R.string.Gift2ShowGift : R.string.Gift2HideGift), false, () -> connected(from, () ->
            AstraGifts.setMeta(account, entry, "hidden", !entry.hidden, done)));
        action(R.drawable.msg_customize, AstraStrings.t("Крафт", "Craft"), false, () -> {
            if (entry.look == null) {
                AstraUI.toast(from, AstraStrings.t("Сначала улучшите подарок: крафтить можно только улучшенные", "Upgrade the gift first: only upgraded gifts can be crafted"));
            } else {
                connected(from, () -> craft(from, entry));
            }
        });
        if (entry.look == null) {
            action(R.drawable.menu_transfer, AstraStrings.t("Передать", "Transfer"), false, () -> connected(from, () -> transfer(from, entry)));
        } else {
            action(R.drawable.msg_edit, AstraStrings.t("Выбрать номер", "Pick a Number"), false, () -> connected(from, () -> number(from, entry)));
            action(R.drawable.menu_cashtag, AstraStrings.t("Цена в TON", "Price in TON"), false, () -> AstraMoney.askGiftPrice(from, entry.ref()));
        }
        String title = title(account, entry);
        action(R.drawable.msg_share, AstraStrings.t("Поделиться", "Share"), false, () -> {
            android.content.Intent intent = new android.content.Intent(android.content.Intent.ACTION_SEND);
            intent.setType("text/plain");
            intent.putExtra(android.content.Intent.EXTRA_TEXT, AstraStrings.t("🎁 Мой подарок в AstraGram: " + title + "\nЭто подарок приложения AstraGram, его видно там в моём профиле",
                "🎁 My gift in AstraGram: " + title + "\nIt is a gift of the AstraGram app, shown there on my profile"));
            from.getParentActivity().startActivity(android.content.Intent.createChooser(intent, null));
        });
        action(R.drawable.msg_delete, AstraStrings.t("Убрать из профиля", "Remove from the Profile"), true, () -> AstraUI.confirm(from.getParentActivity(), AstraStrings.t("Убрать подарок?", "Remove the gift?"),
            AstraStrings.t("Подарок «" + title + "» исчезнет из вашего профиля.", "The gift \"" + title + "\" leaves your profile."), AstraStrings.t("Убрать", "Remove"), true,
            () -> AstraGifts.remove(account, entry, done)));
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
        if (AstraBot.isLinked(account)) {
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

    private static void upgrade(BaseFragment from, AstraGifts.Entry entry) {
        int account = from.getCurrentAccount();
        long self = from.getUserConfig().getClientUserId();
        AstraUI.toast(from, AstraStrings.t("Улучшаем подарок…", "Upgrading the gift…"));
        AstraGifts.upgrade(account, entry, (result, answer) -> {
            if (result == AstraGifts.Result.REFUSED) {
                AstraUI.toast(from, AstraStrings.t("У этого подарка в Telegram нет уникальных версий", "Telegram has no unique versions of this gift"));
            } else if (result == AstraGifts.Result.DONE) {
                open(from, self, entry.ref());
            } else {
                AstraUI.toast(from, AstraStrings.t("Не получилось улучшить. Проверьте интернет и попробуйте ещё раз", "Couldn't upgrade. Check the connection and try again"));
            }
        });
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

    // Buying.

    static void buy(BaseFragment from, TL_stars.StarGift gift, TLRPC.User to) {
        if (from.getParentActivity() != null) {
            new AstraGiftSheet(from).showBuy(gift, to);
        }
    }

    private void showBuy(TL_stars.StarGift gift, TLRPC.User to) {
        String name = to == null ? "" : UserObject.getUserName(to);
        top(gift, gift.title, to == null ? AstraStrings.t("В ваш профиль", "For your profile") : AstraStrings.t("Подарок для " + name, "A gift for " + name));
        EditText caption = new EditText(context);
        TextCheckCell anonymous = new TextCheckCell(context);
        if (to != null) {
            caption.setHint(AstraStrings.t("Подпись (необязательно)", "Caption (optional)"));
            caption.setTextSize(TypedValue.COMPLEX_UNIT_DIP, 16);
            caption.setTextColor(color(Theme.key_dialogTextBlack));
            caption.setHintTextColor(color(Theme.key_dialogTextHint));
            caption.setInputType(InputType.TYPE_CLASS_TEXT | InputType.TYPE_TEXT_FLAG_CAP_SENTENCES);
            caption.setFilters(new InputFilter[]{new InputFilter.LengthFilter(255)});
            layout.addView(caption, LayoutHelper.createLinear(LayoutHelper.MATCH_PARENT, 48, 18, 0, 18, 0));
            anonymous.setTextAndCheck(AstraStrings.t("Скрыть моё имя", "Hide My Name"), false, false);
            anonymous.setOnClickListener(v -> anonymous.setChecked(!anonymous.isChecked()));
            layout.addView(anonymous, LayoutHelper.createLinear(LayoutHelper.MATCH_PARENT, LayoutHelper.WRAP_CONTENT));
            layout.addView(text(AstraStrings.t("Если скрыть, ваше имя увидит только " + name + ", и сообщение в чат не уйдёт.", "If hidden, only " + name + " sees your name, and no message goes to the chat."), 13, Theme.key_dialogTextGray3, false),
                LayoutHelper.createLinear(LayoutHelper.MATCH_PARENT, LayoutHelper.WRAP_CONTENT, 22, 4, 22, 0));
        }
        ButtonWithCounterView button = new ButtonWithCounterView(context, null);
        String price = " ⭐️ " + AstraOwn.grouped(gift.stars);
        button.setText(to == null ? AstraStrings.t("Купить за" + price, "Buy for" + price) : AstraStrings.t("Подарить за" + price, "Give for" + price), false);
        layout.addView(button, LayoutHelper.createLinear(LayoutHelper.MATCH_PARENT, 48, 16, 16, 16, 16));
        button.setOnClickListener(v -> {
            if (button.isLoading()) {
                return;
            }
            Runnable proceed = () -> {
                if (!AstraOwn.takeStars(account, gift.stars)) {
                    long balance = AstraOwn.stars(account);
                    sheet.dismiss();
                    AstraUI.confirm(from.getParentActivity(), AstraStrings.t("Не хватает звёзд: " + AstraOwn.grouped(gift.stars - balance), AstraOwn.grouped(gift.stars - balance) + " Stars Needed"),
                        AstraStrings.t("Подарок стоит " + AstraOwn.grouped(gift.stars) + " звёзд, на балансе " + AstraOwn.grouped(balance) + ".", "The gift costs " + AstraOwn.grouped(gift.stars) + " Stars, the balance has " + AstraOwn.grouped(balance) + "."),
                        AstraStrings.moneyTopUp(), false, () -> AstraMoney.topUpStars(from, gift.stars));
                    return;
                }
                button.setLoading(true);
                AstraGifts.Done done = (result, answer) -> {
                    button.setLoading(false);
                    if (result == AstraGifts.Result.DONE) {
                        AstraOwn.noteStars(account, to == null ? "bought" : "given", gift.stars, to == null ? 0 : to.id, gift.title);
                        sheet.dismiss();
                        AstraUI.done(from, to == null ? AstraStrings.t("Подарок теперь в вашем профиле", "The gift is on your profile now") : AstraStrings.t("Подарок теперь в профиле " + name, "The gift is on " + name + "'s profile now"));
                    } else {
                        AstraOwn.giveStarsBack(account, gift.stars);
                        sheet.dismiss();
                        if (result == AstraGifts.Result.LIMIT && to == null) {
                            AstraUI.toast(from, AstraStrings.t("В профиле нет места: можно до 100 купленных и подаренных подарков", "No room on the profile: up to 100 bought and given gifts"));
                        } else {
                            said(from, result, null);
                        }
                    }
                };
                if (to == null) {
                    AstraGifts.buy(account, gift.id, done);
                } else {
                    AstraGifts.give(account, to.id, gift.id, caption.getText().toString().trim(), anonymous.isChecked(), done);
                }
            };
            if (to != null || AstraGifts.mine(account).contains(gift.id)) {
                if (!AstraBot.isLinked(account)) {
                    sheet.dismiss();
                }
                connected(from, () -> {
                    if (sheet.isShowing()) {
                        proceed.run();
                    } else {
                        buy(from, gift, to);
                    }
                });
            } else {
                proceed.run();
            }
        });
        sheet.show();
    }
}
