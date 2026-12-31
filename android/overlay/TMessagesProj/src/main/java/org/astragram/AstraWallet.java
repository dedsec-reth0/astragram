package org.astragram;

import android.text.TextUtils;

import org.json.JSONArray;
import org.json.JSONObject;
import org.telegram.messenger.MessagesController;
import org.telegram.messenger.NotificationCenter;
import org.telegram.messenger.UserConfig;
import org.telegram.messenger.UserObject;
import org.telegram.messenger.Utilities;
import org.telegram.tgnet.TLRPC;
import org.telegram.tgnet.tl.TL_wallet;
import org.telegram.ui.ActionBar.BaseFragment;
import org.telegram.ui.Wallet.GramWallet;

import java.util.ArrayList;

/** The play Gram of AstraGram in the shape Telegram's own wallet screens read. Nothing here asks Telegram's servers. */
public class AstraWallet extends GramWallet {
    static final String PREFIX = "astra:";
    private static final AstraWallet[] instances = new AstraWallet[UserConfig.MAX_ACCOUNT_COUNT];

    private Transactions ownTransactions;
    private Collectibles ownCollectibles;
    private final Runnable changed = this::refresh;

    public static AstraWallet of(int account) {
        if (instances[account] == null) {
            instances[account] = new AstraWallet(account);
        }
        return instances[account];
    }

    private AstraWallet(int account) {
        super(account, true);
        AstraGifts.listeners.add(changed);
    }

    /** Whether the row came from here and not from the person's real wallet. */
    public static boolean isOwn(TL_wallet.walletTransaction transaction) {
        return transaction != null && transaction.id != null && transaction.id.startsWith(PREFIX);
    }

    private void refresh() {
        if (ownTransactions != null) {
            ownTransactions.fill();
        }
        if (ownCollectibles != null) {
            ownCollectibles.fill();
        }
        NotificationCenter.getInstance(currentAccount).postNotificationName(NotificationCenter.walletUpdate, this);
    }

    @Override
    public boolean isReady() {
        return true;
    }

    @Override
    public void whenReady(Runnable callback) {
        callback.run();
    }

    @Override
    public void whenReadyGasless(Runnable callback) {
        callback.run();
    }

    @Override
    public String getAddress() {
        return null;
    }

    @Override
    public byte[] getPublicKey() {
        return null;
    }

    @Override
    public long getBalance() {
        return AstraOwn.number(currentAccount, "wallet");
    }

    @Override
    public boolean isBackupEnabled() {
        return false;
    }

    @Override
    public boolean canSend() {
        return true;
    }

    @Override
    public boolean isGaslessAvailable() {
        return true;
    }

    @Override
    public boolean hasWaltBalance() {
        return false;
    }

    @Override
    public long getBalanceOfPreviousWallets() {
        return 0;
    }

    @Override
    public void invalidateState() {
    }

    @Override
    public Runnable listen() {
        AstraOwn.endLostGram(currentAccount);
        if (AstraBot.isLinked(currentAccount)) {
            AstraGifts.request(currentAccount, new JSONObject(), new long[0], (object, status) -> {});
        }
        return () -> {};
    }

    @Override
    public boolean needsPasscode() {
        return false;
    }

    @Override
    public boolean needsFingerprint() {
        return false;
    }

    @Override
    public CharSequence formatCurrency(long nanogramsAmount) {
        return "";
    }

    @Override
    public CharSequence formatCurrency(long nanogramsAmount, boolean manyZeros) {
        return "";
    }

    @Override
    public void resolveWallet(TLRPC.User user, boolean force, Utilities.Callback2<TL_wallet.walletUserAddress, String> whenDone) {
        whenDone.run(null, null);
    }

    @Override
    public void resolveWallet(String address, Utilities.Callback2<TL_wallet.walletUserAddress, String> whenDone) {
        whenDone.run(null, null);
    }

    @Override
    public void getTransaction(String id, Utilities.Callback<TL_wallet.walletTransaction> whenDone) {
        for (TL_wallet.walletTransaction transaction : getTransactions().allTransactions) {
            if (TextUtils.equals(transaction.id, id)) {
                whenDone.run(transaction);
                return;
            }
        }
        whenDone.run(null);
    }

    @Override
    public TransactionsList getTransactions() {
        if (ownTransactions == null) {
            ownTransactions = new Transactions();
            ownTransactions.fill();
        }
        return ownTransactions;
    }

    @Override
    public CollectiblesList getCollectibles() {
        if (ownCollectibles == null) {
            ownCollectibles = new Collectibles();
            ownCollectibles.fill();
        }
        return ownCollectibles;
    }

    // What the screens need of AstraGram.

    /** The link the card's QR code leads to: the profile, never an address of a wallet. */
    public static String profileLink(int account) {
        TLRPC.User user = UserConfig.getInstance(account).getCurrentUser();
        String username = user == null ? null : UserObject.getPublicUsername(user);
        return TextUtils.isEmpty(username) ? null : "https://" + MessagesController.getInstance(account).linkPrefix + "/" + username;
    }

    /** The username a link, a QR code or a typed @name leads to; null for anything else. */
    public static String username(String text) {
        java.util.regex.Matcher found = java.util.regex.Pattern.compile("(?i)^\\s*(?:(?:https?://)?(?:www\\.)?(?:t\\.me|telegram\\.me|telegram\\.dog)/|@)([a-z][a-z0-9_]{3,31})/?(?:\\?.*)?\\s*$").matcher(text == null ? "" : text);
        return found.matches() ? found.group(1) : null;
    }

    public static void topUp(BaseFragment from) {
        AstraMoney.topUpGram(from);
    }

    public static boolean opensOwnValues(BaseFragment from) {
        return from.presentFragment(new AstraMoney.Own());
    }

    public static void openStars(BaseFragment from) {
        from.presentFragment(new AstraStars());
    }

    /** A tap on something of the collectibles: AstraGram's gift, or the own number with its price. */
    public static void openCollectible(BaseFragment from, TL_wallet.nftItem item) {
        int account = from.getCurrentAccount();
        if (item.gift != null) {
            AstraGiftSheet.open(from, UserConfig.getInstance(account).getClientUserId(), item.address);
        } else {
            AstraMoney.openPhone(from);
        }
    }

    /** One of the own collectibles. */
    private static class Item extends TL_wallet.nftItem {
        private long price;
    }

    /** The price a person set for their own gift, in nanograms; 0 for none and for Telegram's own collectibles. */
    public static long price(TL_wallet.nftItem item) {
        return item instanceof Item ? ((Item) item).price : 0;
    }

    /** What the gift's own menu has, under Telegram's rows for the card. */
    public static void addOptions(org.telegram.ui.Components.ItemOptions menu, BaseFragment from, TL_wallet.nftItem item) {
        int account = from.getCurrentAccount();
        long self = UserConfig.getInstance(account).getClientUserId();
        AstraGifts.Entry entry = AstraGifts.find(account, self, item.address);
        AstraGifts.Saved saved = entry == null ? null : AstraGifts.saved(account, self, entry);
        if (saved != null) {
            menu.addGap();
            AstraGiftSheet.addOptions(menu, from, saved, null, () -> {}, changed -> {});
        }
    }

    /** The name on the card of play Gram, which tells it from Telegram's. */
    public static String holder(int account, TLRPC.User user) {
        String name = "ASTRAGRAM · " + UserObject.getUserName(user).toUpperCase(java.util.Locale.ROOT);
        return user == null || UserObject.isUserSelf(user) ? name : name + AstraOwn.mark(account, user.id);
    }

    /** The profile's link where Telegram's card has an address; null without a username. */
    public static String cardLink(int account) {
        String link = profileLink(account);
        return link == null ? null : link.replace("https://", "");
    }

    /** Who sees the own card. */
    public static String cardNote(int account) {
        return AstraOwn.values(account).optBoolean("isWalletPrivate") ? AstraStrings.t("Ваш баланс Gram видите только вы", "Only you see your Gram balance")
            : AstraStrings.t("Ваш баланс Gram видят пользователи AstraGram", "AstraGram users see your Gram balance");
    }

    private class Transactions extends TransactionsList {
        void fill() {
            transactions.clear();
            JSONArray operations = AstraOwn.operations(currentAccount, "gram");
            for (int i = 0; i < operations.length(); i++) {
                JSONObject each = operations.optJSONObject(i);
                if (each != null) {
                    transactions.add(transaction(each, operations.length() - i));
                }
            }
            allTransactions.clear();
            allTransactions.addAll(transactions);
            notifyUpdate();
        }

        private TL_wallet.walletTransaction transaction(JSONObject operation, int index) {
            TL_wallet.walletTransaction result = new TL_wallet.walletTransaction();
            boolean sent = "sent".equals(operation.optString("kind"));
            long user = operation.optLong("user");
            result.id = PREFIX + (operation.has("id") ? operation.optString("id") : operation.optInt("date") + ":" + index + ":" + operation.optLong("amount"));
            result.pending = "pending".equals(operation.optString("state"));
            result.failed = "failed".equals(operation.optString("state"));
            result.incoming = !sent;
            result.amount = sent ? -operation.optLong("amount") : operation.optLong("amount");
            result.date = operation.optInt("date");
            result.comment = operation.optString("comment");
            if (operation.optBoolean("dice")) {
                TL_wallet.walletTransactionPeerAddress peer = new TL_wallet.walletTransactionPeerAddress();
                peer.domain = sent ? AstraStrings.t("Ставка на кубик", "Dice Stake") : AstraStrings.t("Выигрыш в кубик", "Dice Winnings");
                result.peer = peer;
            } else if (operation.optBoolean("withdrawal")) {
                TL_wallet.walletTransactionPeerAddress peer = new TL_wallet.walletTransactionPeerAddress();
                peer.domain = AstraStrings.t("Вывод дохода", "Income Withdrawal");
                result.peer = peer;
            } else if (user == 0) {
                TL_wallet.walletTransactionPeerOnramp peer = new TL_wallet.walletTransactionPeerOnramp();
                peer.provider_name = "AstraGram";
                result.peer = peer;
            } else if (MessagesController.getInstance(currentAccount).getUser(user) != null) {
                TL_wallet.walletTransactionPeerUser peer = new TL_wallet.walletTransactionPeerUser();
                peer.user_id = user;
                result.peer = peer;
            } else {
                TL_wallet.walletTransactionPeerAddress peer = new TL_wallet.walletTransactionPeerAddress();
                peer.domain = AstraOwn.userName(currentAccount, user);
                result.peer = peer;
            }
            return result;
        }

        @Override
        public boolean isLoading() {
            return false;
        }

        @Override
        public boolean isEndReached() {
            return true;
        }

        @Override
        public boolean hasEndReached() {
            return true;
        }

        @Override
        public void load() {
        }

        @Override
        public void invalidate() {
        }

        @Override
        public void cancel() {
        }

        @Override
        public void clear() {
        }
    }

    private class Collectibles extends CollectiblesList {
        void fill() {
            collectibles.clear();
            long self = UserConfig.getInstance(currentAccount).getClientUserId();
            String phone = AstraOwn.values(currentAccount).optString("phone");
            if (!phone.isEmpty()) {
                Item item = item("phone", phone);
                long price = AstraOwn.number(currentAccount, "phonePrice");
                item.description = price > 0 ? AstraOwn.grams(price) + " TON" : AstraStrings.ownProfilePhone();
                collectibles.add(item);
            }
            JSONObject prices = AstraOwn.values(currentAccount).optJSONObject("giftPrices");
            for (AstraGifts.Entry entry : AstraGifts.entries(currentAccount, self)) {
                if (entry.look == null) {
                    continue;
                }
                Item item = item(entry.ref(), AstraGiftSheet.title(currentAccount, entry));
                item.price = prices == null ? 0 : prices.optLong(entry.ref());
                item.gift = AstraGifts.unique(currentAccount, entry.gift, entry.look, self);
                if (item.gift != null) {
                    collectibles.add(item);
                }
            }
            notifyUpdate();
        }

        private Item item(String address, String name) {
            Item item = new Item();
            item.address = address;
            item.owner_address = "";
            item.index = "";
            item.name = name;
            return item;
        }

        @Override
        public boolean isLoading() {
            return false;
        }

        @Override
        public boolean isLoaded() {
            return true;
        }

        @Override
        public boolean isEndReached() {
            return true;
        }

        @Override
        public String getError() {
            return null;
        }

        @Override
        public void load() {
        }

        @Override
        public void invalidate() {
        }

        @Override
        public boolean isSending(String address) {
            return false;
        }

        @Override
        public boolean has(String address) {
            for (TL_wallet.nftItem item : collectibles) {
                if (TextUtils.equals(item.address, address)) {
                    return true;
                }
            }
            return false;
        }

        @Override
        public void cancel() {
        }

        @Override
        public void clear() {
        }
    }
}
