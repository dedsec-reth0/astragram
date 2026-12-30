package org.astragram;

import android.content.Context;
import android.view.View;

import org.telegram.ui.Components.RecyclerListView;
import org.telegram.ui.Components.UniversalFragment;

/** A list page that looks as Telegram's own settings do: the glass header and the rows in rounded sections. */
abstract class AstraFragment extends UniversalFragment {
    @Override
    protected boolean useSimpleActionBar() {
        return true;
    }

    @Override
    public View createView(Context context) {
        setHasOwnBackground(true);
        fragmentView = super.createView(context);
        listView.setSections();
        listView.setSectionsDrawBackground(true);
        return fragmentView;
    }

    @Override
    protected RecyclerListView getListViewForSimpleGlass() {
        return listView;
    }

    @Override
    public boolean isSupportEdgeToEdge() {
        return true;
    }

    /** A view that is not a row: no section is drawn under it. */
    static <T extends View> T bare(T view) {
        view.setTag(RecyclerListView.TAG_NOT_SECTION);
        return view;
    }
}
