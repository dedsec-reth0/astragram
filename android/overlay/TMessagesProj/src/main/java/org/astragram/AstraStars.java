package org.astragram;

import android.content.Context;

import org.telegram.messenger.LocaleController;
import org.telegram.messenger.R;
import org.telegram.ui.ActionBar.BaseFragment;
import org.telegram.ui.ActionBar.Theme;
import org.telegram.ui.Stars.StarsController;
import org.telegram.ui.Stars.StarsIntroActivity;

/** Telegram's own screen of Stars with the account's AstraGram Stars in it. */
public class AstraStars extends StarsIntroActivity {
    @Override
    protected StarsController stars() {
        return AstraStarsController.of(currentAccount);
    }

    private static long real(int account) {
        return Math.max(0, StarsController.getInstance(account).getBalance().amount);
    }

    public static String mark(int account) {
        return AstraEarnings.ownsStars(account) ? AstraOwn.mark(account, AstraOwn.user(account)) : "";
    }

    /** Under the balance: Telegram's own one too, when there is any. */
    public static CharSequence caption(int account) {
        long real = real(account);
        return LocaleController.getString(R.string.YourStarsBalance) + (real > 0 ? AstraStrings.t(" · в Telegram ", " · on Telegram ") + AstraOwn.grouped(real) : "");
    }

    public static void explain(BaseFragment from) {
        AstraEarnings.explain(from, AstraOwn.grouped(real(from.getCurrentAccount())) + " ⭐️", new StarsIntroActivity());
    }

    /** Telegram's sheet with the packs. */
    static class Options extends StarsOptionsSheet {
        public Options(Context context, Theme.ResourcesProvider resourcesProvider) {
            super(context, resourcesProvider);
        }

        @Override
        protected StarsController stars() {
            return AstraStarsController.of(currentAccount);
        }
    }

    /** Telegram's sheet for when Stars are missing. */
    static class Needed extends StarsNeededSheet {
        public Needed(Context context, Theme.ResourcesProvider resourcesProvider, long stars, int type, String name, Runnable then) {
            super(context, resourcesProvider, stars, type, name, then, 0);
        }

        @Override
        protected StarsController stars() {
            return AstraStarsController.of(currentAccount);
        }
    }

    public static void showOptions(Context context, Theme.ResourcesProvider resourcesProvider) {
        new Options(context, resourcesProvider).show();
    }

    /** Asks to top up until there are {@code stars}, then goes on. */
    static void need(BaseFragment from, long stars, int type, String name, Runnable then) {
        if (from.getParentActivity() != null) {
            new Needed(from.getParentActivity(), from.getResourceProvider(), stars, type, name, then).show();
        }
    }
}
