package org.astragram;

import android.app.Activity;

import org.json.JSONArray;
import org.json.JSONObject;
import org.telegram.messenger.AndroidUtilities;
import org.telegram.messenger.NotificationCenter;
import org.telegram.messenger.UserConfig;
import org.telegram.messenger.Utilities;
import org.telegram.tgnet.TLRPC;
import org.telegram.tgnet.tl.TL_stars;
import org.telegram.ui.Stars.StarsController;

import java.util.ArrayList;

/**
 * The account's AstraGram Stars, told the way Telegram's own screens of Stars ask for them. It never talks to the
 * server and never touches Telegram's Stars: a pack adds to the balance at once, nothing is paid.
 */
public class AstraStarsController extends StarsController {
    private static final AstraStarsController[] instances = new AstraStarsController[UserConfig.MAX_ACCOUNT_COUNT];

    /** One of the operations of AstraGram Stars, for the original list and receipt. */
    public static class Operation extends TL_stars.StarsTransaction {
        private String ref;
        private long owner;

        /** The name of the gift, which opens it while it is there; null without one. */
        public String giftName() {
            return stargift == null ? null : stargift.title;
        }

        public void openGift(org.telegram.ui.ActionBar.BaseFragment from) {
            if (from == null) {
                return;
            }
            String found = ref == null || AstraGifts.find(from.getCurrentAccount(), owner, ref) == null ? AstraGifts.newest(from.getCurrentAccount(), owner, stargift.id) : ref;
            if (found == null) {
                AstraUI.toast(from, AstraStrings.t("Этого подарка в профиле уже нет", "The gift is no longer on the profile"));
            } else {
                AstraGiftSheet.open(from, owner, found);
            }
        }
    }

    public static AstraStarsController of(int account) {
        AstraStarsController result = instances[account];
        if (result == null) {
            instances[account] = result = new AstraStarsController(account);
        }
        return result;
    }

    private long shownStars = -1;
    private long shownUser;
    private String shownHistory;
    private ArrayList<TL_stars.TL_starsTopupOption> packs;

    private AstraStarsController(int account) {
        super(account, false);
        AstraGifts.listeners.add(this::refresh);
        refresh();
    }

    private void refresh() {
        long user = AstraOwn.user(currentAccount);
        long stars = AstraOwn.stars(currentAccount);
        JSONArray history = AstraOwn.operations(currentAccount, "starsHistory");
        boolean first = shownHistory == null;
        boolean newBalance = stars != shownStars || user != shownUser;
        if (newBalance) {
            shownStars = stars;
            balance = TL_stars.StarsAmount.ofStars(stars);
        }
        boolean newHistory = !history.toString().equals(shownHistory) || user != shownUser;
        shownUser = user;
        if (newHistory) {
            shownHistory = history.toString();
            for (int i = 0; i < 3; i++) {
                transactions[i].clear();
            }
            for (int i = 0; i < history.length(); i++) {
                Operation operation = operation(history.optJSONObject(i));
                transactions[ALL_TRANSACTIONS].add(operation);
                transactions[operation.amount.amount > 0 ? INCOMING_TRANSACTIONS : OUTGOING_TRANSACTIONS].add(operation);
            }
        }
        if (first) {
            return;
        }
        NotificationCenter center = NotificationCenter.getInstance(currentAccount);
        if (newBalance) {
            center.postNotificationName(NotificationCenter.starBalanceUpdated);
        }
        if (newHistory) {
            center.postNotificationName(NotificationCenter.starTransactionsLoaded);
        }
    }

    static boolean isPlus(String kind) {
        return kind.equals("topUp") || kind.equals("returned") || kind.equals("converted");
    }

    private Operation operation(JSONObject from) {
        String kind = from.optString("kind");
        boolean plus = isPlus(kind);
        long user = from.optLong("user");
        Operation result = new Operation();
        result.amount = TL_stars.StarsAmount.ofStars(plus ? from.optLong("amount") : -from.optLong("amount"));
        result.date = from.optInt("date");
        result.id = from.has("id") ? from.optString("id") : null;
        result.ref = from.optString("ref").isEmpty() ? null : from.optString("ref");
        result.owner = kind.equals("given") && user != 0 ? user : shownUser;
        result.peer = new TL_stars.TL_starsTransactionPeer();
        result.peer.peer = new TLRPC.TL_peerUser();
        result.peer.peer.user_id = user == 0 ? shownUser : user;
        result.title = title(kind);
        String gift = from.optString("gift");
        if (kind.equals("number")) {
            result.description = gift.isEmpty() ? null : gift;
        } else if (!gift.isEmpty()) {
            ArrayList<TL_stars.StarGift> gifts = AstraGiftCatalog.gifts(currentAccount);
            for (int i = 0; gifts != null && i < gifts.size(); i++) {
                if (gift.equals(gifts.get(i).title)) {
                    result.stargift = gifts.get(i);
                }
            }
            result.refund = kind.equals("returned") && result.stargift != null;
            result.description = result.stargift == null ? gift : null;
        }
        return result;
    }

    static String title(String kind) {
        switch (kind) {
            case "topUp": return AstraStrings.moneyToppedUp();
            case "reduced": return AstraStrings.t("Баланс уменьшен", "Balance Lowered");
            case "bought": return AstraStrings.t("Покупка подарка", "Gift Purchase");
            case "given": return AstraStrings.t("Подарок человеку", "Gift to a Person");
            case "reaction": return AstraStrings.t("Платная реакция", "Paid Reaction");
            case "converted": return AstraStrings.t("Обмен подарка", "Gift Exchange");
            case "returned": return AstraStrings.t("Возврат за подарок", "Gift Refund");
            default: return AstraStrings.giftNumber();
        }
    }

    // The balance.

    @Override
    public TL_stars.StarsAmount getBalance() {
        return balance;
    }

    @Override
    public long getBalance(boolean withMinus) {
        return balance.amount;
    }

    @Override
    public TL_stars.StarsAmount getBalance(Runnable loaded) {
        return getBalance(true, loaded, false);
    }

    @Override
    public TL_stars.StarsAmount getBalance(boolean withMinus, Runnable loaded, boolean force) {
        if (loaded != null) {
            AndroidUtilities.runOnUIThread(loaded);
        }
        return balance;
    }

    @Override
    public void invalidateBalance() {
    }

    @Override
    public void invalidateBalance(Runnable loaded) {
        getBalance(false, loaded, true);
    }

    @Override
    public void updateBalance(TL_stars.StarsAmount balance) {
    }

    @Override
    public boolean balanceAvailable() {
        return true;
    }

    // The packs: Telegram's, or its usual ones while the server has not told them.

    @Override
    public ArrayList<TL_stars.TL_starsTopupOption> getOptions() {
        ArrayList<TL_stars.TL_starsTopupOption> options = StarsController.getInstance(currentAccount).getOptions();
        if (options != null && !options.isEmpty()) {
            return options;
        }
        if (packs == null) {
            packs = new ArrayList<>();
            long[][] usual = {{100, 199}, {500, 999}, {1000, 1999}, {2500, 4999}, {10000, 19999}, {25000, 49999}, {50000, 99999}};
            for (long[] each : usual) {
                TL_stars.TL_starsTopupOption option = new TL_stars.TL_starsTopupOption();
                option.stars = each[0];
                option.currency = "USD";
                option.amount = each[1];
                packs.add(option);
            }
        }
        return packs;
    }

    @Override
    public ArrayList<TL_stars.TL_starsTopupOption> getOptionsCached() {
        return getOptions();
    }

    @Override
    public boolean canBuy(TLRPC.InputPeer purposePeer) {
        return true;
    }

    private boolean buying;

    /** Adds the pack to the balance after a short pause, as in the iPhone app; no store and no payment. */
    @Override
    public void buy(Activity activity, TL_stars.TL_starsTopupOption option, Utilities.Callback2<Boolean, String> whenDone, TLRPC.InputPeer purposePeer) {
        if (buying) {
            return;
        }
        buying = true;
        AndroidUtilities.runOnUIThread(() -> {
            buying = false;
            long before = AstraOwn.stars(currentAccount);
            long after = Math.min(AstraOwn.MAX_STARS, before + option.stars);
            if (whenDone != null) {
                whenDone.run(true, null);
            }
            AstraOwn.noteStars(currentAccount, "topUp", after - before, 0, null);
            AstraOwn.set(currentAccount, "stars", after);
        }, 500);
    }

    // The history, all of it at once.

    @Override
    public void invalidateTransactions(boolean load) {
        refresh();
    }

    @Override
    public void preloadTransactions() {
    }

    @Override
    public void loadTransactions(int type) {
    }

    @Override
    public boolean isLoadingTransactions(int type) {
        return false;
    }

    @Override
    public boolean didFullyLoadTransactions(int type) {
        return true;
    }

    @Override
    public boolean hasTransactions(int type) {
        return !transactions[type].isEmpty();
    }

    @Override
    public void invalidateSubscriptions(boolean load) {
    }

    @Override
    public void loadSubscriptions() {
    }

    @Override
    public boolean hasSubscriptions() {
        return false;
    }

    @Override
    public boolean didFullyLoadSubscriptions() {
        return true;
    }
}
