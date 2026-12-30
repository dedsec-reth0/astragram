package org.astragram;

import android.content.Context;
import android.os.Bundle;
import android.view.View;

import org.telegram.messenger.UserObject;
import org.telegram.tgnet.TLRPC;
import org.telegram.tgnet.tl.TL_stars;
import org.telegram.ui.ActionBar.BaseFragment;
import org.telegram.ui.Components.UItem;
import org.telegram.ui.Components.UniversalAdapter;
import org.telegram.ui.Components.UniversalFragment;
import org.telegram.ui.DialogsActivity;
import org.telegram.ui.Gifts.GiftSheet;

import java.util.ArrayList;

/** The gift shop: Telegram's gifts for AstraGram Stars, for the account's own profile or for somebody else. */
public class AstraGiftShop extends UniversalFragment {
    private final TLRPC.User to;
    private final Runnable reload = () -> {
        if (listView != null && listView.adapter != null) {
            listView.adapter.update(true);
        }
    };

    interface UserCallback {
        void run(TLRPC.User user);
    }

    private AstraGiftShop(TLRPC.User to) {
        this.to = to;
    }

    public static void open(BaseFragment from, long to) {
        TLRPC.User user = to == 0 || to == from.getUserConfig().getClientUserId() ? null : from.getMessagesController().getUser(to);
        from.presentFragment(new AstraGiftShop(user));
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
            org.telegram.messenger.AndroidUtilities.runOnUIThread(() -> callback.run(user), 300);
            return true;
        });
        from.presentFragment(picker);
    }

    @Override
    public boolean onFragmentCreate() {
        AstraGifts.listeners.add(reload);
        if (AstraGiftCatalog.gifts(currentAccount) == null) {
            org.telegram.messenger.AndroidUtilities.runOnUIThread(new Runnable() {
                private int tries;

                @Override
                public void run() {
                    if (AstraGiftCatalog.gifts(currentAccount) != null) {
                        reload.run();
                    } else if (++tries < 60 && !isFinished) {
                        org.telegram.messenger.AndroidUtilities.runOnUIThread(this, 500);
                    }
                }
            }, 500);
        }
        return super.onFragmentCreate();
    }

    @Override
    public void onFragmentDestroy() {
        AstraGifts.listeners.remove(reload);
        super.onFragmentDestroy();
    }

    @Override
    public View createView(Context context) {
        View view = super.createView(context);
        listView.setSpanCount(3);
        listView.setSections();
        return view;
    }

    @Override
    protected CharSequence getTitle() {
        return to == null ? AstraStrings.t("Магазин подарков", "Gift Shop") : AstraStrings.t("Подарить", "Give a Gift");
    }

    @Override
    protected void fillItems(ArrayList<UItem> items, UniversalAdapter adapter) {
        items.add(UItem.asButton(1, AstraStrings.t("Звёзды AstraGram", "AstraGram Stars"), "⭐️ " + AstraOwn.grouped(AstraOwn.stars(currentAccount))));
        if (to == null) {
            items.add(UItem.asButton(2, AstraStrings.t("Подарить другу", "Give to a Friend"), ""));
            items.add(UItem.asButton(3, AstraStrings.starsHistory(), ""));
        }
        items.add(UItem.asShadow(to == null
            ? AstraStrings.t("Подарки появятся в вашем профиле. Их видят пользователи AstraGram; в обычном Telegram их нет.", "The gifts show on your profile. AstraGram users see them; the regular Telegram app does not.")
            : AstraStrings.t("Подарок для " + UserObject.getUserName(to) + ". Его увидят пользователи AstraGram.", "A gift for " + UserObject.getUserName(to) + ". AstraGram users will see it.")));
        ArrayList<TL_stars.StarGift> gifts = AstraGiftCatalog.gifts(currentAccount);
        if (gifts == null) {
            items.add(UItem.asShadow(AstraStrings.t("Загружаем подарки…", "Loading the gifts…")));
            return;
        }
        for (TL_stars.StarGift gift : gifts) {
            items.add(GiftSheet.GiftCell.Factory.asStarGift(0, gift, false, false, false, false, false));
        }
        items.add(UItem.asShadow(null));
    }

    @Override
    protected void onClick(UItem item, View view, int position, float x, float y) {
        if (item.id == 1) {
            AstraMoney.topUpStars(this, 0);
        } else if (item.id == 2) {
            pickUser(this, user -> open(this, user.id));
        } else if (item.id == 3) {
            presentFragment(new AstraMoney.StarsHistory());
        } else if (item.object instanceof TL_stars.StarGift) {
            AstraGiftSheet.buy(this, (TL_stars.StarGift) item.object, to);
        }
    }

    @Override
    protected boolean onLongClick(UItem item, View view, int position, float x, float y) {
        return false;
    }
}
