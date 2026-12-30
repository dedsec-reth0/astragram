package org.astragram;

import android.content.Context;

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
