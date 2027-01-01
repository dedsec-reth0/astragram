package org.astragram;

import android.content.ContentValues;
import android.database.Cursor;
import android.database.sqlite.SQLiteDatabase;

import org.telegram.messenger.AndroidUtilities;
import org.telegram.messenger.DialogObject;
import org.telegram.messenger.MessageObject;
import org.telegram.messenger.MessagesController;
import org.telegram.messenger.UserConfig;
import org.telegram.tgnet.ConnectionsManager;
import org.telegram.tgnet.TLRPC;
import org.telegram.tlgen.*;

import java.util.ArrayList;
import java.util.HashSet;

/** Reads the latest voice messages and photos on this device, one after another, so that they can be asked about. */
class AstraAskReader {
    interface Ready {
        void run(String text);
    }

    private final int account;
    private final long dialog;
    private final Runnable changed;
    private final ArrayList<MessageObject> left = new ArrayList<>();
    private int run;
    private boolean missed;
    boolean running;
    int done, total = -1;
    int readBefore;

    AstraAskReader(int account, long dialog, Runnable changed) {
        this.account = account;
        this.dialog = dialog;
        this.changed = changed;
        count();
    }

    static void createTable(SQLiteDatabase db) {
        db.execSQL("CREATE TABLE IF NOT EXISTS ask_texts(user INTEGER, dialog INTEGER, mid INTEGER, source INTEGER, author INTEGER, is_out INTEGER, date INTEGER, text TEXT, PRIMARY KEY(user, dialog, mid))");
    }

    private void count() {
        long user = UserConfig.getInstance(account).getClientUserId();
        AstraDeleted.run(db -> {
            try (Cursor cursor = db.rawQuery("SELECT COUNT(*) FROM ask_texts WHERE user = " + user, null)) {
                int count = cursor.moveToFirst() ? cursor.getInt(0) : 0;
                AndroidUtilities.runOnUIThread(() -> {
                    readBefore = count;
                    changed.run();
                });
            }
        });
    }

    void toggle() {
        if (running) {
            stop();
        } else {
            start();
        }
    }

    void stop() {
        run++;
        if (running && total == 0) {
            total = -1; // nothing was counted yet
        }
        running = false;
        left.clear();
        changed.run();
    }

    void forget() {
        stop();
        done = 0;
        total = -1;
        long user = UserConfig.getInstance(account).getClientUserId();
        AstraDeleted.run(db -> db.execSQL("DELETE FROM ask_texts WHERE user = " + user));
        count();
    }

    private void start() {
        int current = ++run;
        running = true;
        missed = false;
        done = 0;
        total = 0;
        changed.run();
        ArrayList<Long> chats = new ArrayList<>();
        if (dialog != 0) {
            chats.add(dialog);
        } else {
            ArrayList<TLGen_Dialog> dialogs = new ArrayList<>(MessagesController.getInstance(account).getAllDialogs());
            java.util.Collections.sort(dialogs, (a, b) -> Integer.compare(b.last_message_date, a.last_message_date));
            for (TLGen_Dialog each : dialogs) {
                TLGen_User user = DialogObject.isUserDialog(each.id) ? MessagesController.getInstance(account).getUser(each.id) : null;
                if (user != null && !user.bot && !user.deleted && !AstraAskSearch.isExcluded(account, each.id) && chats.size() < 20) {
                    chats.add(each.id);
                }
            }
        }
        long self = UserConfig.getInstance(account).getClientUserId();
        AstraDeleted.run(db -> {
            HashSet<String> read = new HashSet<>();
            try (Cursor cursor = db.rawQuery("SELECT dialog, mid FROM ask_texts WHERE user = " + self, null)) {
                while (cursor.moveToNext()) {
                    read.add(cursor.getLong(0) + "_" + cursor.getInt(1));
                }
            }
            AndroidUtilities.runOnUIThread(() -> find(current, chats, 0, 0, dialog != 0 ? 300 : 40, 0, read));
        });
    }

    /** The latest messages of the kind in a chat, by Telegram's search; a page at a time. */
    private void find(int current, ArrayList<Long> chats, int index, int offset, int limit, int had, HashSet<String> read) {
        if (run != current) {
            return;
        }
        if (index >= chats.size() * 2) {
            java.util.Collections.sort(left, (a, b) -> Integer.compare(b.messageOwner.date, a.messageOwner.date));
            if (missed && left.isEmpty()) {
                total = -1; // not "nothing to read": nothing was found out
                running = false;
                changed.run();
                AstraUI.toast(AstraStrings.t("Не удалось найти сообщения. Проверьте подключение к интернету.", "Could not look for messages. Check your connection."));
                return;
            }
            total = left.size();
            running = total > 0;
            changed.run();
            if (missed) {
                AstraUI.toast(AstraStrings.t("Не все сообщения удалось найти: связь прерывалась.", "Not all messages were found: the connection was interrupted."));
            }
            next(current);
            return;
        }
        long chat = chats.get(index / 2);
        TLMethod_messages_search request = new TLMethod_messages_search();
        request.peer = MessagesController.getInstance(account).getInputPeer(chat);
        request.q = "";
        request.filter = index % 2 == 0 ? new TLGen_MessagesFilter_inputMessagesFilterRoundVoice() : new TLGen_MessagesFilter_inputMessagesFilterPhotos();
        request.offset_id = offset;
        request.limit = Math.min(100, limit - had);
        ConnectionsManager.getInstance(account).sendRequest(request, (response, error) -> AndroidUtilities.runOnUIThread(() -> {
            if (run != current) {
                return;
            }
            int last = offset, count = 0;
            if (response instanceof TLGen_messages_Messages) {
                TLGen_messages_Messages page = (TLGen_messages_Messages) response;
                MessagesController.getInstance(account).putUsers(page.users, false);
                MessagesController.getInstance(account).putChats(page.chats, false);
                count = page.messages.size();
                for (TLRPC.Message each : page.messages) {
                    last = each.id;
                    MessageObject message = new MessageObject(account, each, false, false);
                    if (!message.needDrawBluredPreview() && !read.contains(message.getDialogId() + "_" + message.getId())) {
                        left.add(message);
                    }
                }
            } else {
                missed |= error == null || error.code <= 0 || error.code == 420 || error.code >= 500;
            }
            if (count >= request.limit && had + count < limit) {
                find(current, chats, index, last, limit, had + count, read);
            } else {
                find(current, chats, index + 1, 0, limit, 0, read);
            }
        }));
    }

    private void next(int current) {
        if (run != current) {
            return;
        }
        if (left.isEmpty()) {
            running = false;
            count();
            return;
        }
        MessageObject message = left.remove(0);
        boolean photo = message.isPhoto();
        boolean[] answered = {false};
        Ready ready = text -> {
            if (answered[0] || run != current) {
                return;
            }
            answered[0] = true;
            if (text != null) {
                save(message, photo ? AstraAskSearch.PHOTO : AstraAskSearch.VOICE, text);
                readBefore++;
            }
            done++;
            changed.run();
            AndroidUtilities.runOnUIThread(() -> next(current), 10);
        };
        AndroidUtilities.runOnUIThread(() -> ready.run(null), photo ? 30000 : 120000);
        if (photo) {
            // An empty text is kept too, so that the photo is not read again.
            AstraMedia.file(message, file -> {
                if (file == null) {
                    ready.run(null);
                } else {
                    AstraOCR.recognize(file, (text, error) -> ready.run(text));
                }
            });
        } else {
            AstraTranscribe.text(message, ready);
        }
    }

    private void save(MessageObject message, int source, String text) {
        ContentValues values = new ContentValues();
        values.put("user", UserConfig.getInstance(account).getClientUserId());
        values.put("dialog", message.getDialogId());
        values.put("mid", message.getId());
        values.put("source", source);
        values.put("author", message.getFromChatId());
        values.put("is_out", message.isOutOwner() ? 1 : 0);
        values.put("date", message.messageOwner.date);
        values.put("text", text);
        AstraDeleted.run(db -> db.insertWithOnConflict("ask_texts", null, values, SQLiteDatabase.CONFLICT_REPLACE));
    }
}
