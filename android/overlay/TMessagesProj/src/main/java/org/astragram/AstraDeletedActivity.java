package org.astragram;

import android.content.Context;
import android.os.Bundle;
import android.text.TextUtils;
import android.util.TypedValue;
import android.view.Gravity;
import android.view.View;
import android.view.ViewGroup;
import android.widget.FrameLayout;
import android.widget.LinearLayout;
import android.widget.TextView;

import androidx.recyclerview.widget.LinearLayoutManager;
import androidx.recyclerview.widget.RecyclerView;

import org.telegram.messenger.AndroidUtilities;
import org.telegram.messenger.DialogObject;
import org.telegram.messenger.LocaleController;
import org.telegram.messenger.MessageObject;
import org.telegram.messenger.R;
import org.telegram.tgnet.TLRPC;
import org.telegram.ui.ActionBar.ActionBar;
import org.telegram.ui.ActionBar.SimpleActionBarMenu;
import org.telegram.ui.ActionBar.ActionBarMenuItem;
import org.telegram.ui.ActionBar.AlertDialog;
import org.telegram.ui.ActionBar.BackDrawable;
import org.telegram.ui.ActionBar.BaseFragment;
import org.telegram.ui.ActionBar.Theme;
import org.telegram.ui.ChatActivity;
import org.telegram.ui.Components.LayoutHelper;
import org.telegram.ui.Components.RecyclerListView;

import java.util.ArrayList;

/** The deleted messages that were saved, of one chat or of all. */
public class AstraDeletedActivity extends BaseFragment {
    private static final int LIMIT = 500;
    private final long dialogId;
    private final ArrayList<AstraDeleted.Entry> entries = new ArrayList<>();
    private RecyclerListView listView;
    private TextView emptyView;
    private String query = "";
    private int request;

    public AstraDeletedActivity(long dialogId) {
        this.dialogId = dialogId;
    }

    private class Cell extends LinearLayout {
        final TextView title;
        final TextView text;
        final TextView date;

        Cell(Context context) {
            super(context);
            setOrientation(VERTICAL);
            setPadding(AndroidUtilities.dp(20), AndroidUtilities.dp(10), AndroidUtilities.dp(20), AndroidUtilities.dp(10));
            title = new TextView(context);
            title.setTextSize(TypedValue.COMPLEX_UNIT_DIP, 14);
            title.setTypeface(AndroidUtilities.bold());
            title.setTextColor(Theme.getColor(Theme.key_windowBackgroundWhiteBlueText4));
            title.setSingleLine();
            title.setEllipsize(TextUtils.TruncateAt.END);
            text = new TextView(context);
            text.setTextSize(TypedValue.COMPLEX_UNIT_DIP, 16);
            text.setTextColor(Theme.getColor(Theme.key_windowBackgroundWhiteBlackText));
            text.setMaxLines(8);
            text.setEllipsize(TextUtils.TruncateAt.END);
            date = new TextView(context);
            date.setTextSize(TypedValue.COMPLEX_UNIT_DIP, 13);
            date.setTextColor(Theme.getColor(Theme.key_windowBackgroundWhiteGrayText));
            addView(title);
            addView(text, LayoutHelper.createLinear(LayoutHelper.MATCH_PARENT, LayoutHelper.WRAP_CONTENT, 0, 2, 0, 2));
            addView(date);
        }

        void set(AstraDeleted.Entry entry) {
            String chat = DialogObject.getName(currentAccount, entry.dialogId);
            String author = entry.out ? AstraStrings.you() : entry.fromId == 0 ? "" : DialogObject.getName(currentAccount, entry.fromId);
            title.setText(dialogId != 0 || chat.equals(author) || author.isEmpty() ? author.isEmpty() ? chat : author : chat + " · " + author);
            text.setText(preview(entry));
            date.setText(AstraStrings.sentAt() + " " + LocaleController.formatDateTime(entry.date, true) + " · " + AstraStrings.deletedAt() + " " + LocaleController.formatDateTime(entry.deletedAt, true));
        }
    }

    private String preview(AstraDeleted.Entry entry) {
        TLRPC.Message message = entry.message(currentAccount);
        String text = entry.text == null ? "" : entry.text;
        if (message == null || message.media == null || message.media instanceof TLRPC.TL_messageMediaEmpty || message.media instanceof TLRPC.TL_messageMediaWebPage) {
            return text;
        }
        MessageObject object = new MessageObject(currentAccount, message, false, false);
        String kind = object.isVoice() ? AstraStrings.t("Голосовое", "Voice message") : object.isRoundVideo() ? AstraStrings.t("Видеосообщение", "Video message")
            : object.isAnyKindOfSticker() ? AstraStrings.t("Стикер", "Sticker") : object.isMusic() ? AstraStrings.t("Музыка", "Music") : object.isGif() ? "GIF"
            : object.isVideo() ? AstraStrings.t("Видео", "Video") : object.isPhoto() ? AstraStrings.t("Фото", "Photo") : object.getDocument() != null ? AstraStrings.t("Файл", "File") + ": " + object.getDocumentName() : AstraStrings.t("Вложение", "Attachment");
        return text.isEmpty() ? kind : kind + " · " + text;
    }

    private void reload() {
        int id = ++request;
        AstraDeleted.loadDeleted(currentAccount, dialogId, query, LIMIT, result -> {
            if (id != request || listView == null) {
                return;
            }
            entries.clear();
            for (AstraDeleted.Entry entry : result) {
                // Records of a hidden or locked chat stay behind its lock.
                if (dialogId != 0 || !AstraScreens.isConcealed(currentAccount, entry.dialogId)) {
                    entries.add(entry);
                }
            }
            listView.getAdapter().notifyDataSetChanged();
            emptyView.setVisibility(entries.isEmpty() ? View.VISIBLE : View.GONE);
        });
    }

    @Override
    protected boolean useSimpleActionBar() {
        return true;
    }

    @Override
    protected RecyclerListView getListViewForSimpleGlass() {
        return listView;
    }

    @Override
    public boolean isSupportEdgeToEdge() {
        return true;
    }

    @Override
    public View createView(Context context) {
        setHasOwnBackground(true);
        simpleActionBar.setBackButtonDrawable(new BackDrawable(false));
        simpleActionBar.setTitle(AstraStrings.deletedMessages());
        if (dialogId != 0) {
            simpleActionBar.setSubtitle(DialogObject.getName(currentAccount, dialogId));
        }
        SimpleActionBarMenu menu = simpleActionBar.createMenu();
        ActionBarMenuItem search = menu.addItem(1, R.drawable.outline_header_search).setIsSearchField(true).setActionBarMenuItemSearchListener(new ActionBarMenuItem.ActionBarMenuItemSearchListener() {
            @Override
            public void onSearchCollapse() {
                query = "";
                reload();
            }

            @Override
            public void onTextChanged(android.widget.EditText editText) {
                query = editText.getText().toString();
                reload();
            }
        });
        search.setSearchFieldHint(LocaleController.getString(R.string.Search));
        menu.addItem(2, R.drawable.msg_delete);
        simpleActionBar.setActionBarMenuOnItemClick(new ActionBar.ActionBarMenuOnItemClick() {
            @Override
            public void onItemClick(int id) {
                if (id == -1) {
                    finishFragment();
                } else if (id == 2) {
                    AstraUI.confirm(getParentActivity(), AstraStrings.clearChatHistory(), AstraStrings.clearDeletedConfirm(), LocaleController.getString(R.string.Delete), true, () -> AstraDeleted.clearLog(currentAccount, dialogId, AstraDeletedActivity.this::reload));
                }
            }
        });
        FrameLayout layout = new FrameLayout(context);
        layout.setBackgroundColor(Theme.getColor(Theme.key_windowBackgroundGray));
        listView = new RecyclerListView(context);
        listView.setLayoutManager(new LinearLayoutManager(context));
        listView.setSections();
        listView.setSectionsDrawBackground(true);
        listView.setAdapter(new RecyclerListView.SelectionAdapter() {
            @Override
            public boolean isEnabled(RecyclerView.ViewHolder holder) {
                return true;
            }

            @Override
            public RecyclerView.ViewHolder onCreateViewHolder(ViewGroup parent, int viewType) {
                Cell cell = new Cell(context);
                cell.setLayoutParams(new RecyclerView.LayoutParams(RecyclerView.LayoutParams.MATCH_PARENT, RecyclerView.LayoutParams.WRAP_CONTENT));
                return new RecyclerListView.Holder(cell);
            }

            @Override
            public void onBindViewHolder(RecyclerView.ViewHolder holder, int position) {
                ((Cell) holder.itemView).set(entries.get(position));
            }

            @Override
            public int getItemCount() {
                return entries.size();
            }
        });
        listView.setOnItemClickListener((view, position) -> open(entries.get(position)));
        layout.addView(listView, LayoutHelper.createFrame(LayoutHelper.MATCH_PARENT, LayoutHelper.MATCH_PARENT));
        emptyView = new TextView(context);
        emptyView.setText(AstraStrings.noDeletedMessages());
        emptyView.setTextSize(TypedValue.COMPLEX_UNIT_DIP, 16);
        emptyView.setGravity(Gravity.CENTER);
        emptyView.setTextColor(Theme.getColor(Theme.key_windowBackgroundWhiteGrayText));
        emptyView.setVisibility(View.GONE);
        layout.addView(emptyView, LayoutHelper.createFrame(LayoutHelper.MATCH_PARENT, LayoutHelper.WRAP_CONTENT, Gravity.CENTER, 32, 0, 32, 0));
        reload();
        return fragmentView = layout;
    }

    private void open(AstraDeleted.Entry entry) {
        ArrayList<CharSequence> titles = new ArrayList<>();
        ArrayList<Runnable> actions = new ArrayList<>();
        if (!TextUtils.isEmpty(entry.text)) {
            titles.add(AstraStrings.copyText());
            actions.add(() -> AstraUI.copy(this, entry.text));
        }
        TLRPC.Message message = entry.message(currentAccount);
        MessageObject object = message == null ? null : new MessageObject(currentAccount, message, false, false);
        if (object != null && AstraMedia.has(object)) {
            AstraKeptMedia.restore(currentAccount, message);
            titles.add(AstraStrings.saveMedia());
            actions.add(() -> AstraMessageMenu.saveMedia(this, object));
        }
        titles.add(AstraStrings.openInChat());
        actions.add(() -> {
            Bundle args = new Bundle();
            if (DialogObject.isEncryptedDialog(entry.dialogId)) {
                args.putInt("enc_id", DialogObject.getEncryptedChatId(entry.dialogId));
            } else if (entry.dialogId > 0) {
                args.putLong("user_id", entry.dialogId);
            } else {
                args.putLong("chat_id", -entry.dialogId);
            }
            if (AstraDeleted.isKept(currentAccount, entry.dialogId, entry.mid)) {
                args.putInt("message_id", entry.mid);
            }
            presentFragment(new ChatActivity(args));
        });
        titles.add(AstraStrings.removeFromHistory());
        actions.add(() -> AstraDeleted.removeFromLog(currentAccount, entry.dialogId, entry.mid, this::reload));
        showDialog(new AlertDialog.Builder(getParentActivity()).setItems(titles.toArray(new CharSequence[0]), (dialog, which) -> actions.get(which).run()).create());
    }
}
