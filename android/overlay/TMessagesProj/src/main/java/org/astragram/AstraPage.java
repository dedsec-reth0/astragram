package org.astragram;

import android.view.View;

import org.telegram.ui.Components.UItem;
import org.telegram.ui.Components.UniversalAdapter;

import java.util.ArrayList;
import java.util.HashMap;
import java.util.HashSet;

/** A settings-like page whose rows carry what a tap does. `rows` adds them, anew at every update. */
public abstract class AstraPage extends AstraFragment {
    private final HashMap<Integer, Runnable> taps = new HashMap<>();
    private final HashMap<Integer, Runnable> holds = new HashMap<>();
    private final HashSet<Integer> used = new HashSet<>();
    private final Runnable reload = this::update;
    protected ArrayList<UItem> items;

    protected abstract void rows();

    @Override
    public boolean onFragmentCreate() {
        AstraConfig.addListener(reload);
        AstraPlugins.listeners.add(reload);
        return super.onFragmentCreate();
    }

    @Override
    public void onFragmentDestroy() {
        AstraConfig.removeListener(reload);
        AstraPlugins.listeners.remove(reload);
        super.onFragmentDestroy();
    }

    @Override
    public void onResume() {
        super.onResume();
        update();
    }

    protected void update() {
        // A late answer must not build the rows of a page that is closed.
        if (listView != null && listView.adapter != null && getContext() != null) {
            listView.adapter.update(true);
        }
    }

    @Override
    protected void fillItems(ArrayList<UItem> items, UniversalAdapter adapter) {
        this.items = items;
        taps.clear();
        holds.clear();
        used.clear();
        rows();
    }

    /** The same row keeps its id from one update to the next, which is what the list animates by. */
    private int id(CharSequence title, Runnable tap) {
        int id = String.valueOf(title).hashCode() & 0x0fffffff;
        while (!used.add(id)) {
            id++;
        }
        if (tap != null) {
            taps.put(id, tap);
        }
        return id;
    }

    protected void header(CharSequence text) {
        items.add(UItem.asHeader(text));
    }

    protected void footer(CharSequence text) {
        items.add(UItem.asShadow(text));
    }

    protected UItem button(CharSequence title, Runnable tap) {
        return button(title, "", tap);
    }

    protected UItem button(CharSequence title, CharSequence value, Runnable tap) {
        UItem item = UItem.asButton(id(title, tap), title, value == null ? "" : value);
        items.add(item);
        return item;
    }

    protected UItem button(int icon, CharSequence title, CharSequence value, Runnable tap) {
        UItem item = UItem.asButton(id(title, tap), icon, title, value == null ? "" : value);
        items.add(item);
        return item;
    }

    protected UItem check(CharSequence title, boolean value, Runnable tap) {
        UItem item = UItem.asCheck(id(title, tap), title).setChecked(value);
        items.add(item);
        return item;
    }

    protected UItem radio(CharSequence title, CharSequence value, boolean chosen, Runnable tap) {
        UItem item = UItem.asRadio(id(title, tap), title, value).setChecked(chosen);
        items.add(item);
        return item;
    }

    protected void flag(CharSequence title, String setting) {
        check(title, AstraConfig.getBool(setting), () -> AstraConfig.toggle(setting));
    }

    protected void hold(UItem item, Runnable action) {
        holds.put(item.id, action);
    }

    @Override
    protected void onClick(UItem item, View view, int position, float x, float y) {
        Runnable tap = taps.get(item.id);
        if (tap != null && item.enabled) {
            if (view instanceof org.telegram.ui.Cells.TextCheckCell) {
                AstraUI.haptic(view);
            }
            tap.run();
        }
    }

    @Override
    protected boolean onLongClick(UItem item, View view, int position, float x, float y) {
        Runnable hold = holds.get(item.id);
        if (hold != null) {
            hold.run();
        }
        return hold != null;
    }
}
