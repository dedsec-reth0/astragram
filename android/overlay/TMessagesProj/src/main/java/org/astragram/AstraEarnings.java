package org.astragram;

import org.telegram.messenger.LocaleController;
import org.telegram.messenger.R;
import org.telegram.tgnet.tl.TL_stars;
import org.telegram.ui.ActionBar.BaseFragment;
import org.telegram.ui.Components.BulletinFactory;
import org.telegram.ui.Stars.StarsController;
import org.telegram.ui.Stars.StarsIntroActivity;
import org.telegram.ui.TON.TONIntroActivity;

/** Telegram's screen of the Gram income with the account's own play balance in it. Also the rows of the settings that lead to the own balances. */
public class AstraEarnings extends TONIntroActivity {
    private final Runnable changed = this::updateBalance;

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
    protected boolean isAstra() {
        return true;
    }

    /** Everything that ever came, or whose balance it is, and Telegram's own one when there is any. */
    @Override
    protected CharSequence astraCaption() {
        long balance = AstraOwn.number(currentAccount, "nanograms");
        long total = AstraOwn.add(balance, AstraOwn.number(currentAccount, "withdrawnNanograms"));
        long real = real(currentAccount);
        return (total > balance ? AstraStrings.t("за всё время " + AstraOwn.grams(total), AstraOwn.grams(total) + " in total") : LocaleController.getString(R.string.YourTonBalance))
            + (real > 0 ? AstraStrings.t(" · в Telegram ", " · on Telegram ") + AstraOwn.grams(real) : "");
    }

    @Override
    protected CharSequence astraAmount() {
        return android.text.TextUtils.concat(amount(AstraOwn.number(currentAccount, "nanograms"), 0.66f), AstraOwn.mark(currentAccount, AstraOwn.user(currentAccount)));
    }

    @Override
    protected void astraWithdraw() {
        long moved = AstraOwn.withdrawGrams(currentAccount);
        if (moved <= 0) {
            AstraUI.toast(this, AstraStrings.t("На этом балансе пусто", "This balance is empty"));
            return;
        }
        AstraGifts.sendProfile(currentAccount);
        AstraUI.done(this, AstraStrings.t(AstraOwn.grams(moved) + " Gram теперь в вашем кошельке", AstraOwn.grams(moved) + " Gram is now in your wallet"));
    }

    @Override
    protected void astraExplain() {
        explain(this, AstraOwn.grams(real(currentAccount)) + " Gram", new TONIntroActivity());
    }

    private static long real(int account) {
        return Math.max(0, StarsController.getTonInstance(account).getBalance().amount);
    }

    private static CharSequence amount(long nano, float size) {
        TL_stars.TL_starsTonAmount amount = new TL_stars.TL_starsTonAmount();
        amount.amount = nano;
        return StarsIntroActivity.formatStarsAmount(amount, size, ' ');
    }

    /** A tap on an own balance: that it is one, the real balance, and the way to Telegram's screen of it. */
    static void explain(BaseFragment from, String real, BaseFragment screen) {
        if (from.getParentActivity() != null) {
            BulletinFactory.of(from).createSimpleBulletin(R.raw.info, AstraStrings.t("С этого баланса покупаются подарки AstraGram. Покупки в Telegram идут с баланса Telegram: " + real + ".",
                "This balance buys AstraGram gifts. Purchases on Telegram use the Telegram balance: " + real + "."), LocaleController.getString(R.string.Open), () -> from.presentFragment(screen)).show();
        }
    }

    // The rows of the settings.

    public static boolean ownsStars(int account) {
        return AstraOwn.has(account, "stars");
    }

    public static boolean ownsGrams(int account) {
        return AstraOwn.has(account, "nanograms");
    }

    public static CharSequence starsRow(int account) {
        return AstraOwn.grouped(AstraOwn.stars(account)) + AstraOwn.mark(account, AstraOwn.user(account));
    }

    public static CharSequence gramsRow(int account) {
        return android.text.TextUtils.concat(amount(AstraOwn.number(account, "nanograms"), 0.85f), AstraOwn.mark(account, AstraOwn.user(account)));
    }
}
