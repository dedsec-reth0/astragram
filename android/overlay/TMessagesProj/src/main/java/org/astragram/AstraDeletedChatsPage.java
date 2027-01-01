package org.astragram;

import android.view.View;

import org.telegram.messenger.LocaleController;
import org.telegram.tgnet.TLObject;
import org.telegram.ui.Components.UItem;

import java.util.ArrayList;

/** Whose deleted messages were saved: a row for all chats and one for each. */
class AstraDeletedChatsPage extends AstraPage {
    private ArrayList<AstraDeleted.Chat> chats;
    private AstraUI.Waiting waiting;

    @Override
    public View createView(android.content.Context context) {
        View view = super.createView(context);
        waiting = new AstraUI.Waiting(contentView);
        waiting.set(chats == null);
        return view;
    }

    @Override
    protected CharSequence getTitle() {
        return AstraStrings.deletedMessages();
    }

    @Override
    public void onResume() {
        super.onResume();
        AstraDeleted.loadChats(currentAccount, result -> {
            chats = result;
            if (waiting != null) {
                waiting.set(false);
            }
            update();
        });
    }

    @Override
    protected void rows() {
        if (chats == null) {
            return;
        }
        if (chats.isEmpty()) {
            items.add(UItem.asCenterShadow(AstraStrings.noDeletedMessages()));
            return;
        }
        int total = 0;
        for (AstraDeleted.Chat chat : chats) {
            total += chat.count;
        }
        button(AstraStrings.allChats(), "" + total, () -> presentFragment(new AstraDeletedActivity(0)));
        footer(null);
        for (AstraDeleted.Chat chat : chats) {
            // It may have been hidden or locked since the list was read.
            if (AstraScreens.isConcealed(currentAccount, chat.dialogId)) {
                continue;
            }
            String about = LocaleController.formatPluralString("messages", chat.count) + " · " + LocaleController.formatDateTime(chat.deletedAt, true);
            TLObject person = getMessagesController().getUserOrChat(chat.dialogId);
            if (person == null) {
                button("ID " + chat.dialogId + "\n" + about, () -> open(chat.dialogId));
                continue;
            }
            UItem item = UItem.asProfileCell(person);
            item.dialogId = chat.dialogId;
            item.subtext = about;
            items.add(item);
        }
        footer(null);
    }

    private void open(long dialogId) {
        presentFragment(new AstraDeletedActivity(dialogId));
    }

    @Override
    protected void onClick(UItem item, View view, int position, float x, float y) {
        if (item.dialogId != 0) {
            open(item.dialogId);
        } else {
            super.onClick(item, view, position, x, y);
        }
    }
}
