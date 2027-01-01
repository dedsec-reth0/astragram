package org.astragram;

import org.telegram.messenger.FileLog;
import org.telegram.messenger.R;
import org.telegram.ui.ActionBar.BaseFragment;
import org.telegram.ui.Components.UItem;
import org.telegram.ui.ProfileActivity.SearchAdapter.SearchResult;

import java.util.ArrayList;
import java.util.Arrays;

/** AstraGram's settings in the search of Telegram's settings. The fingerprint of AstraGram's settings is asked as for any other way into them. */
public class AstraSearch {
    /** Telegram's own numbers are far below. */
    private static final int FIRST = 7_000_000;
    private static final int SECOND_PASSCODE = 217;

    public static SearchResult[] with(BaseFragment fragment, SearchResult[] telegram) {
        if (fragment instanceof org.telegram.ui.ProfileActivity && !((org.telegram.ui.ProfileActivity) fragment).isSettings()) {
            return telegram; // somebody's profile has no search of the settings
        }
        ArrayList<SearchResult> results = new ArrayList<>(Arrays.asList(telegram));
        try {
            results.add(new SearchResult(FIRST, "AstraGram", R.drawable.msg_stories_stealth, () -> AstraScreens.openSettings(fragment)));
            for (AstraSettingsActivity.Page page : AstraSettingsActivity.Page.values()) {
                AstraSettingsActivity settings = new AstraSettingsActivity(page);
                ArrayList<UItem> items = new ArrayList<>();
                settings.fillItems(items, null);
                String title = page == AstraSettingsActivity.Page.ROOT ? null : settings.getTitle().toString();
                for (UItem item : items) {
                    if (item.id <= 0 || item.text == null || item.text.length() == 0) {
                        continue; // headers and notes
                    }
                    final int id = item.id;
                    results.add(new SearchResult(FIRST + id, item.text.toString(), null, "AstraGram", title, R.drawable.msg_stories_stealth, () -> {
                        AstraSettingsActivity.Page opened = AstraSettingsActivity.page(id);
                        fragment.presentFragment(opened != null ? new AstraSettingsActivity(opened) : new AstraSettingsActivity(page, id));
                    }));
                }
            }
        } catch (Throwable e) {
            FileLog.e(e);
        }
        return results.toArray(new SearchResult[0]);
    }

    /** Somebody who came in with the second passcode is not told that there is one. */
    public static boolean isAvailable(int result) {
        return result != FIRST + SECOND_PASSCODE || !AstraHiddenChats.isSecondActive();
    }

    /** Not kept among the recent searches. */
    public static boolean isSecret(Object result) {
        return result instanceof SearchResult && ((SearchResult) result).guid == FIRST + SECOND_PASSCODE;
    }
}
