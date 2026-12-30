package org.astragram;

import android.content.ContentValues;
import android.database.Cursor;
import android.database.sqlite.SQLiteDatabase;
import android.database.sqlite.SQLiteOpenHelper;
import android.text.TextUtils;

import org.telegram.SQLite.SQLiteCursor;
import org.telegram.messenger.AndroidUtilities;
import org.telegram.messenger.ApplicationLoader;
import org.telegram.messenger.ChatObject;
import org.telegram.messenger.DialogObject;
import org.telegram.messenger.DispatchQueue;
import org.telegram.messenger.FileLog;
import org.telegram.messenger.MessageObject;
import org.telegram.messenger.MessagesController;
import org.telegram.messenger.MessagesStorage;
import org.telegram.messenger.NotificationCenter;
import org.telegram.messenger.UserConfig;
import org.telegram.tgnet.SerializedData;
import org.telegram.tgnet.TLRPC;

import java.io.File;
import java.util.ArrayList;
import java.util.Arrays;
import java.util.HashMap;
import java.util.HashSet;
import java.util.concurrent.CountDownLatch;
import java.util.concurrent.TimeUnit;

/**
 * Deleted messages and earlier versions of edited ones, in a database of AstraGram's own.
 *
 * Only deletions the server reports pass through here ({@link #intercept}); deleting a message yourself really deletes
 * it. A message that is kept stays in Telegram's own database too, and {@link #restoreInto} puts it back into the
 * history whenever the server's copy of a chat is shown, because the server no longer has it.
 */
public class AstraDeleted {
    public static class Entry {
        public long rowId;
        public long dialogId;
        public int mid;
        public int date;
        public int deletedAt;
        public boolean out;
        public long fromId;
        public String text;
        public byte[] data;

        public TLRPC.Message message(int account) {
            return read(data, UserConfig.getInstance(account).getClientUserId(), dialogId, mid, date);
        }
    }

    private static class Helper extends SQLiteOpenHelper {
        Helper() {
            super(ApplicationLoader.applicationContext, "astragram_messages.db", null, 1);
        }

        @Override
        public void onOpen(SQLiteDatabase db) {
            AstraReveal.createTable(db);
            AstraAskReader.createTable(db);
        }

        @Override
        public void onConfigure(SQLiteDatabase db) {
            db.enableWriteAheadLogging();
        }

        @Override
        public void onCreate(SQLiteDatabase db) {
            db.execSQL("CREATE TABLE deleted(user INTEGER, dialog INTEGER, mid INTEGER, topic INTEGER, date INTEGER, deleted_at INTEGER, is_out INTEGER, from_id INTEGER, text TEXT, data BLOB, kept INTEGER, logged INTEGER, PRIMARY KEY(user, dialog, mid))");
            db.execSQL("CREATE INDEX deleted_time ON deleted(user, logged, deleted_at)");
            db.execSQL("CREATE TABLE edits(id INTEGER PRIMARY KEY AUTOINCREMENT, user INTEGER, dialog INTEGER, mid INTEGER, date INTEGER, replaced_at INTEGER, text TEXT, data BLOB, UNIQUE(user, dialog, mid, replaced_at))");
        }

        @Override
        public void onUpgrade(SQLiteDatabase db, int oldVersion, int newVersion) {
        }
    }

    private static final DispatchQueue queue = new DispatchQueue("astraDeleted");
    private static Helper helper;
    /** user id -> dialog -> message id -> deleted at, of messages kept in their chats. */
    private static final HashMap<Long, HashMap<Long, HashMap<Integer, Integer>>> kept = new HashMap<>();
    /** user id -> "dialog_mid" -> the previous text, of messages with an earlier version. */
    private static final HashMap<Long, HashMap<String, String>> previous = new HashMap<>();
    private static boolean loaded;

    private static synchronized SQLiteDatabase db() {
        if (helper == null) {
            helper = new Helper();
        }
        return helper.getWritableDatabase();
    }

    /** The marks are read once, at launch, so that drawing a message never waits for the database. */
    private static synchronized void ensureLoaded() {
        if (loaded) {
            return;
        }
        loaded = true;
        try (Cursor cursor = db().rawQuery("SELECT user, dialog, mid, deleted_at FROM deleted WHERE kept = 1", null)) {
            while (cursor.moveToNext()) {
                keptIn(cursor.getLong(0), cursor.getLong(1)).put(cursor.getInt(2), cursor.getInt(3));
            }
        } catch (Throwable e) {
            FileLog.e(e);
        }
        try (Cursor cursor = db().rawQuery("SELECT user, dialog, mid, text FROM edits ORDER BY replaced_at", null)) {
            while (cursor.moveToNext()) {
                previousOf(cursor.getLong(0)).put(cursor.getLong(1) + "_" + cursor.getInt(2), cursor.getString(3));
            }
        } catch (Throwable e) {
            FileLog.e(e);
        }
    }

    interface Work {
        void run(SQLiteDatabase db);
    }

    /** Work with the database, off the main thread. */
    static void run(Work work) {
        queue.postRunnable(() -> {
            try {
                work.run(db());
            } catch (Throwable e) {
                FileLog.e(e);
            }
        });
    }

    /** The messages a chat shows as deleted or can show with their earlier text. */
    static synchronized HashSet<Integer> hiddenIds(int account, long dialogId) {
        ensureLoaded();
        HashSet<Integer> result = new HashSet<>(keptIn(user(account), dialogId).keySet());
        String prefix = dialogId + "_";
        for (String each : previousOf(user(account)).keySet()) {
            if (each.startsWith(prefix)) {
                result.add(Integer.parseInt(each.substring(prefix.length())));
            }
        }
        return result;
    }

    public static void init() {
        queue.postRunnable(AstraDeleted::ensureLoaded);
    }

    private static HashMap<Integer, Integer> keptIn(long user, long dialog) {
        HashMap<Long, HashMap<Integer, Integer>> dialogs = kept.get(user);
        if (dialogs == null) {
            kept.put(user, dialogs = new HashMap<>());
        }
        HashMap<Integer, Integer> ids = dialogs.get(dialog);
        if (ids == null) {
            dialogs.put(dialog, ids = new HashMap<>());
        }
        return ids;
    }

    private static HashMap<String, String> previousOf(long user) {
        HashMap<String, String> map = previous.get(user);
        if (map == null) {
            previous.put(user, map = new HashMap<>());
        }
        return map;
    }

    private static long user(int account) {
        return UserConfig.getInstance(account).getClientUserId();
    }

    // Marks of a message.

    public static synchronized int deletedAt(int account, long dialogId, int mid) {
        ensureLoaded();
        HashMap<Long, HashMap<Integer, Integer>> dialogs = kept.get(user(account));
        HashMap<Integer, Integer> ids = dialogs == null ? null : dialogs.get(dialogId);
        Integer date = ids == null ? null : ids.get(mid);
        return date == null ? 0 : date;
    }

    public static boolean isKept(int account, long dialogId, int mid) {
        return deletedAt(account, dialogId, mid) != 0;
    }

    public static boolean isDeleted(MessageObject message) {
        return message != null && message.messageOwner != null && !message.scheduled && message.getId() > 0
            && isKept(message.currentAccount, message.getDialogId(), message.getId());
    }

    public static synchronized String previousText(int account, long dialogId, int mid) {
        ensureLoaded();
        HashMap<String, String> map = previous.get(user(account));
        return map == null ? null : map.get(dialogId + "_" + mid);
    }

    // Saving.

    static byte[] bytes(TLRPC.Message message) {
        SerializedData data = new SerializedData();
        message.serializeToStream(data);
        byte[] result = data.toByteArray();
        data.cleanup();
        return result;
    }

    static TLRPC.Message read(byte[] bytes, long selfId, long dialogId, int mid, int date) {
        if (bytes == null) {
            return null;
        }
        SerializedData data = new SerializedData(bytes);
        try {
            TLRPC.Message message = TLRPC.Message.TLdeserialize(data, data.readInt32(false), false);
            if (message != null) {
                message.readAttachPath(data, selfId);
                message.id = mid;
                message.dialog_id = dialogId;
                if (date != 0) {
                    message.date = date;
                }
            }
            return message;
        } catch (Throwable e) {
            FileLog.e(e);
            return null;
        } finally {
            data.cleanup();
        }
    }

    private static class Stored {
        long dialogId;
        int mid;
        byte[] data;
        TLRPC.Message message;
    }

    /** The app's own copies of messages. {@code dialogId} 0 means private chats and basic groups, whose ids are shared. */
    private static ArrayList<Stored> stored(int account, long dialogId, ArrayList<Integer> ids, boolean onStorageQueue) {
        final ArrayList<Stored> result = new ArrayList<>();
        final MessagesStorage storage = MessagesStorage.getInstance(account);
        final CountDownLatch latch = new CountDownLatch(1);
        Runnable work = () -> {
            SQLiteCursor cursor = null;
            try {
                String where = dialogId != 0 ? "uid = " + dialogId : "is_channel = 0";
                cursor = storage.getDatabase().queryFinalized("SELECT data, mid, uid, date FROM messages_v2 WHERE mid IN (" + TextUtils.join(",", ids) + ") AND " + where);
                while (cursor.next()) {
                    Stored item = new Stored();
                    item.data = cursor.byteArrayValue(0);
                    item.mid = cursor.intValue(1);
                    item.dialogId = cursor.longValue(2);
                    item.message = read(item.data, user(account), item.dialogId, item.mid, cursor.intValue(3));
                    if (item.message != null) {
                        result.add(item);
                    }
                }
            } catch (Throwable e) {
                FileLog.e(e);
            } finally {
                if (cursor != null) {
                    cursor.dispose();
                }
                latch.countDown();
            }
        };
        if (onStorageQueue) {
            work.run();
        } else {
            storage.getStorageQueue().postRunnable(work);
            try {
                latch.await(10, TimeUnit.SECONDS);
            } catch (InterruptedException e) {
                FileLog.e(e);
            }
        }
        return result;
    }

    private static boolean shouldHandle(int account, long dialogId) {
        if (DialogObject.isEncryptedDialog(dialogId)) {
            return false;
        }
        if (dialogId < 0 && !AstraConfig.saveDeletedInChannels) {
            TLRPC.Chat chat = MessagesController.getInstance(account).getChat(-dialogId);
            return !ChatObject.isChannelAndNotMegaGroup(chat);
        }
        return true;
    }

    /**
     * The server says these messages are gone. Saves them, and takes the ones that stay in their chat out of
     * {@code deleted} (dialog id, 0 for private chats and basic groups -> message ids).
     */
    public static void intercept(int account, androidx.collection.LongSparseArray<ArrayList<Integer>> deleted) {
        if (deleted == null || !AstraConfig.saveDeletedMessages && !AstraConfig.keepDeletedMessagesInChat) {
            return;
        }
        try {
            final int now = (int) (System.currentTimeMillis() / 1000);
            final long user = user(account);
            final ArrayList<Stored> saved = new ArrayList<>();
            final HashSet<Stored> stays = new HashSet<>();
            for (int a = deleted.size() - 1; a >= 0; a--) {
                long key = deleted.keyAt(a);
                ArrayList<Integer> ids = deleted.valueAt(a);
                if (ids == null || ids.isEmpty() || key != 0 && !shouldHandle(account, key)) {
                    continue;
                }
                HashSet<Integer> remove = new HashSet<>();
                for (Stored item : stored(account, key, ids, false)) {
                    if (!shouldHandle(account, item.dialogId)) {
                        continue;
                    }
                    if (isKept(account, item.dialogId, item.mid)) {
                        remove.add(item.mid);
                        continue;
                    }
                    boolean service = item.message instanceof TLRPC.TL_messageService || item.message.action != null && !(item.message.action instanceof TLRPC.TL_messageActionEmpty);
                    saved.add(item);
                    if (AstraConfig.keepDeletedMessagesInChat && !service) {
                        stays.add(item);
                        remove.add(item.mid);
                    }
                }
                ArrayList<Integer> remaining = new ArrayList<>();
                for (Integer id : ids) {
                    if (!remove.contains(id)) {
                        remaining.add(id);
                    }
                }
                if (remaining.isEmpty()) {
                    deleted.removeAt(a);
                } else {
                    deleted.setValueAt(a, remaining);
                }
            }
            if (saved.isEmpty()) {
                return;
            }
            final HashMap<Long, ArrayList<Integer>> changed = new HashMap<>();
            synchronized (AstraDeleted.class) {
                ensureLoaded();
                for (Stored item : stays) {
                    keptIn(user, item.dialogId).put(item.mid, now);
                    ArrayList<Integer> list = changed.get(item.dialogId);
                    if (list == null) {
                        changed.put(item.dialogId, list = new ArrayList<>());
                    }
                    list.add(item.mid);
                }
            }
            final boolean log = AstraConfig.saveDeletedMessages;
            queue.postRunnable(() -> {
                for (Stored item : saved) {
                    boolean stay = stays.contains(item);
                    if (!stay && !log) {
                        continue;
                    }
                    ContentValues values = new ContentValues();
                    values.put("user", user);
                    values.put("dialog", item.dialogId);
                    values.put("mid", item.mid);
                    values.put("topic", topic(item.message));
                    values.put("date", item.message.date);
                    values.put("deleted_at", now);
                    values.put("is_out", item.message.out ? 1 : 0);
                    values.put("from_id", item.message.from_id != null ? DialogObject.getPeerDialogId(item.message.from_id) : item.dialogId);
                    values.put("text", item.message.message);
                    values.put("data", item.data);
                    values.put("kept", stay ? 1 : 0);
                    values.put("logged", log ? 1 : 0);
                    db().insertWithOnConflict("deleted", null, values, SQLiteDatabase.CONFLICT_REPLACE);
                }
            });
            notifyChanged(account, changed);
            HashMap<Long, HashSet<Integer>> chats = new HashMap<>();
            for (Stored item : saved) {
                HashSet<Integer> ids = chats.get(item.dialogId);
                if (ids == null) {
                    chats.put(item.dialogId, ids = new HashSet<>());
                }
                ids.add(item.mid);
            }
            for (HashMap.Entry<Long, HashSet<Integer>> each : chats.entrySet()) {
                AstraReveal.onDeleted(account, each.getKey(), each.getValue());
            }
            for (Stored item : saved) {
                AstraKeptMedia.keep(account, item.message);
            }
        } catch (Throwable e) {
            FileLog.e(e);
        }
    }

    private static long topic(TLRPC.Message message) {
        if (message.reply_to == null || !message.reply_to.forum_topic) {
            return 0;
        }
        return message.reply_to.reply_to_top_id != 0 ? message.reply_to.reply_to_top_id : message.reply_to.reply_to_msg_id;
    }

    private static void notifyChanged(int account, HashMap<Long, ArrayList<Integer>> changed) {
        if (changed.isEmpty()) {
            return;
        }
        AndroidUtilities.runOnUIThread(() -> {
            for (HashMap.Entry<Long, ArrayList<Integer>> entry : changed.entrySet()) {
                NotificationCenter.getInstance(account).postNotificationName(NotificationCenter.astraMessagesChanged, entry.getKey(), entry.getValue());
            }
        });
    }

    /** Puts messages kept in this chat back into a page of its history. Runs on the stage queue. */
    public static void restoreInto(int account, TLRPC.messages_Messages page, long dialogId, long threadId, boolean isTopic, int mode, int maxId, int lastMessageId, int count) {
        if (mode != 0 || page == null || page.messages == null || DialogObject.isEncryptedDialog(dialogId) || threadId != 0 && !isTopic) {
            return;
        }
        try {
            HashSet<Integer> ids;
            synchronized (AstraDeleted.class) {
                ensureLoaded();
                HashMap<Long, HashMap<Integer, Integer>> dialogs = kept.get(user(account));
                HashMap<Integer, Integer> map = dialogs == null ? null : dialogs.get(dialogId);
                if (map == null || map.isEmpty()) {
                    return;
                }
                ids = new HashSet<>(map.keySet());
            }
            int min = Integer.MAX_VALUE;
            int max = 0;
            int real = 0;
            for (TLRPC.Message message : page.messages) {
                if (message.id > 0) {
                    min = Math.min(min, message.id);
                    max = Math.max(max, message.id);
                    real++;
                    ids.remove(message.id);
                }
            }
            if (real == 0) {
                if (maxId != 0) {
                    return;
                }
                min = 0;
                max = Integer.MAX_VALUE;
            } else {
                if (maxId == 0 || lastMessageId != 0 && max >= lastMessageId) {
                    max = Integer.MAX_VALUE;
                }
                if (real < count / 2) {
                    min = 0;
                }
            }
            ArrayList<Integer> missing = new ArrayList<>();
            for (Integer id : ids) {
                if (id > min && id < max) {
                    missing.add(id);
                }
            }
            if (missing.isEmpty()) {
                return;
            }
            java.util.Collections.sort(missing, java.util.Collections.reverseOrder());
            if (missing.size() > 500) {
                missing = new ArrayList<>(missing.subList(0, 500));
            }
            TLRPC.Chat chat = dialogId < 0 ? MessagesController.getInstance(account).getChat(-dialogId) : null;
            HashSet<Long> authors = new HashSet<>();
            try (Cursor cursor = db().rawQuery("SELECT mid, date, topic, data FROM deleted WHERE user = ? AND dialog = ? AND mid IN (" + TextUtils.join(",", missing) + ") ORDER BY mid DESC", new String[]{"" + user(account), "" + dialogId})) {
                while (cursor.moveToNext()) {
                    if (threadId != 0) {
                        long topic = cursor.getLong(2);
                        if (topic == 0 && ChatObject.isForum(chat)) {
                            topic = 1;
                        }
                        if (topic != threadId) {
                            continue;
                        }
                    }
                    TLRPC.Message message = read(cursor.getBlob(3), user(account), dialogId, cursor.getInt(0), cursor.getInt(1));
                    if (message == null) {
                        continue;
                    }
                    message.unread = false;
                    message.pinned = false;
                    int position = 0;
                    while (position < page.messages.size() && (page.messages.get(position).id <= 0 || page.messages.get(position).id > message.id)) {
                        position++;
                    }
                    page.messages.add(position, message);
                    if (message.from_id instanceof TLRPC.TL_peerUser) {
                        authors.add(message.from_id.user_id);
                    }
                    AstraKeptMedia.restore(account, message);
                }
            }
            for (TLRPC.User user : page.users) {
                authors.remove(user.id);
            }
            for (Long id : authors) {
                TLRPC.User user = MessagesController.getInstance(account).getUser(id);
                if (user == null) {
                    user = MessagesStorage.getInstance(account).getUserSync(id);
                }
                if (user != null) {
                    page.users.add(user);
                }
            }
        } catch (Throwable e) {
            FileLog.e(e);
        }
    }

    // Edits.

    private static boolean sameEntities(TLRPC.Message a, TLRPC.Message b) {
        if (a.entities.size() != b.entities.size()) {
            return false;
        }
        for (int i = 0; i < a.entities.size(); i++) {
            TLRPC.MessageEntity x = a.entities.get(i);
            TLRPC.MessageEntity y = b.entities.get(i);
            if (x.getClass() != y.getClass() || x.offset != y.offset || x.length != y.length || !TextUtils.equals(x.url, y.url)) {
                return false;
            }
        }
        return true;
    }

    private static long mediaId(TLRPC.Message message) {
        TLRPC.MessageMedia media = message.media;
        if (media == null) {
            return 0;
        }
        if (media.document != null) {
            return media.document.id;
        }
        if (media.photo != null) {
            return media.photo.id;
        }
        return 0;
    }

    /** Copies from the server are about to replace the ones here: saves the versions an edit replaces. */
    public static void recordEdits(int account, ArrayList<TLRPC.Message> messages) {
        if (messages == null || !AstraConfig.saveEditHistory) {
            return;
        }
        final HashMap<Long, HashMap<Integer, TLRPC.Message>> edited = new HashMap<>();
        for (TLRPC.Message message : messages) {
            if (message.id > 0 && message.edit_date != 0 && !message.edit_hide) {
                long dialogId = MessageObject.getDialogId(message);
                if (DialogObject.isEncryptedDialog(dialogId)) {
                    continue;
                }
                HashMap<Integer, TLRPC.Message> map = edited.get(dialogId);
                if (map == null) {
                    edited.put(dialogId, map = new HashMap<>());
                }
                map.put(message.id, message);
            }
        }
        if (edited.isEmpty()) {
            return;
        }
        final long user = user(account);
        MessagesStorage.getInstance(account).getStorageQueue().postRunnable(() -> {
            final HashMap<Long, ArrayList<Integer>> changed = new HashMap<>();
            for (HashMap.Entry<Long, HashMap<Integer, TLRPC.Message>> entry : edited.entrySet()) {
                for (Stored old : stored(account, entry.getKey(), new ArrayList<>(entry.getValue().keySet()), true)) {
                    TLRPC.Message updated = entry.getValue().get(old.mid);
                    // Edit updates also carry view counters and reactions, and an older date is an older copy.
                    if (updated == null || updated.edit_date <= old.message.edit_date) {
                        continue;
                    }
                    if (TextUtils.equals(updated.message, old.message.message) && sameEntities(updated, old.message) && mediaId(updated) == mediaId(old.message)) {
                        continue;
                    }
                    final int replacedAt = updated.edit_date;
                    final boolean textChanged = !TextUtils.equals(updated.message, old.message.message);
                    if (textChanged && !TextUtils.isEmpty(old.message.message)) {
                        synchronized (AstraDeleted.class) {
                            ensureLoaded();
                            previousOf(user).put(old.dialogId + "_" + old.mid, old.message.message);
                        }
                    }
                    ArrayList<Integer> list = changed.get(old.dialogId);
                    if (list == null) {
                        changed.put(old.dialogId, list = new ArrayList<>());
                    }
                    list.add(old.mid);
                    queue.postRunnable(() -> {
                        ContentValues values = new ContentValues();
                        values.put("user", user);
                        values.put("dialog", old.dialogId);
                        values.put("mid", old.mid);
                        values.put("date", old.message.edit_date != 0 ? old.message.edit_date : old.message.date);
                        values.put("replaced_at", replacedAt);
                        values.put("text", old.message.message);
                        values.put("data", old.data);
                        db().insertWithOnConflict("edits", null, values, SQLiteDatabase.CONFLICT_IGNORE);
                    });
                    AstraKeptMedia.keep(account, old.message);
                }
            }
            notifyChanged(account, changed);
        });
    }

    /**
     * Once view-once media was opened, the server's copy of its message has none. The media kept here stays in the
     * message when that copy arrives. Runs on the stage queue.
     */
    public static void keepViewOnceMedia(int account, ArrayList<TLRPC.Message> messages) {
        if (messages == null || !AstraConfig.keepSelfDestructingMedia) {
            return;
        }
        for (TLRPC.Message message : messages) {
            if (message.id <= 0 || message.out || message.media == null || message.media.ttl_seconds == 0) {
                continue;
            }
            boolean photo = message.media instanceof TLRPC.TL_messageMediaPhoto && (message.media.photo == null || message.media.photo instanceof TLRPC.TL_photoEmpty);
            boolean document = message.media instanceof TLRPC.TL_messageMediaDocument && (message.media.document == null || message.media.document instanceof TLRPC.TL_documentEmpty);
            if (!photo && !document) {
                continue;
            }
            ArrayList<Stored> old = stored(account, MessageObject.getDialogId(message), new ArrayList<>(Arrays.asList(message.id)), false);
            if (!old.isEmpty() && old.get(0).message.media != null && mediaId(old.get(0).message) != 0) {
                message.media = old.get(0).message.media;
                message.flags |= TLRPC.MESSAGE_FLAG_HAS_MEDIA;
            }
        }
    }

    public static boolean keepsViewOnce(TLRPC.Message message, long dialogId) {
        return AstraConfig.keepSelfDestructingMedia && message != null && !message.out && !DialogObject.isEncryptedDialog(dialogId);
    }

    // Lists for the screens.

    public interface EntriesCallback {
        void run(ArrayList<Entry> entries);
    }

    /** {@code dialogId} 0: every chat. Newest deletion first. */
    public static void loadDeleted(int account, long dialogId, String query, int limit, EntriesCallback callback) {
        final long user = user(account);
        queue.postRunnable(() -> {
            StringBuilder sql = new StringBuilder("SELECT dialog, mid, date, deleted_at, is_out, from_id, text, data FROM deleted WHERE user = " + user + " AND logged = 1");
            ArrayList<String> arguments = new ArrayList<>();
            if (dialogId != 0) {
                sql.append(" AND dialog = ").append(dialogId);
            }
            sql.append(" ORDER BY deleted_at DESC, mid DESC");
            if (TextUtils.isEmpty(query)) {
                sql.append(" LIMIT ").append(limit);
            }
            ArrayList<Entry> result = new ArrayList<>();
            // SQLite compares only Latin letters without case, so the text is searched here.
            String needle = TextUtils.isEmpty(query) ? null : query.toLowerCase();
            try (Cursor cursor = db().rawQuery(sql.toString(), arguments.toArray(new String[0]))) {
                while (cursor.moveToNext() && result.size() < limit) {
                    String text = cursor.getString(6);
                    if (needle != null && (text == null || !text.toLowerCase().contains(needle))) {
                        continue;
                    }
                    Entry entry = new Entry();
                    entry.dialogId = cursor.getLong(0);
                    entry.mid = cursor.getInt(1);
                    entry.date = cursor.getInt(2);
                    entry.deletedAt = cursor.getInt(3);
                    entry.out = cursor.getInt(4) != 0;
                    entry.fromId = cursor.getLong(5);
                    entry.text = text;
                    entry.data = cursor.getBlob(7);
                    result.add(entry);
                }
            } catch (Throwable e) {
                FileLog.e(e);
            }
            AndroidUtilities.runOnUIThread(() -> callback.run(result));
        });
    }

    /** Earlier versions of a message, the oldest first. */
    public static void loadEdits(int account, long dialogId, int mid, EntriesCallback callback) {
        final long user = user(account);
        queue.postRunnable(() -> {
            ArrayList<Entry> result = new ArrayList<>();
            try (Cursor cursor = db().rawQuery("SELECT id, date, text, data FROM edits WHERE user = " + user + " AND dialog = " + dialogId + " AND mid = " + mid + " ORDER BY replaced_at", null)) {
                while (cursor.moveToNext()) {
                    Entry entry = new Entry();
                    entry.rowId = cursor.getLong(0);
                    entry.dialogId = dialogId;
                    entry.mid = mid;
                    entry.date = cursor.getInt(1);
                    entry.text = cursor.getString(2);
                    entry.data = cursor.getBlob(3);
                    result.add(entry);
                }
            } catch (Throwable e) {
                FileLog.e(e);
            }
            AndroidUtilities.runOnUIThread(() -> callback.run(result));
        });
    }

    public interface StatisticsCallback {
        void run(int deleted, int edits, long bytes);
    }

    public static void statistics(int account, StatisticsCallback callback) {
        final long user = user(account);
        queue.postRunnable(() -> {
            int deleted = 0;
            int edits = 0;
            try (Cursor cursor = db().rawQuery("SELECT (SELECT COUNT(*) FROM deleted WHERE logged = 1 AND user = " + user + "), (SELECT COUNT(*) FROM edits WHERE user = " + user + ")", null)) {
                if (cursor.moveToFirst()) {
                    deleted = cursor.getInt(0);
                    edits = cursor.getInt(1);
                }
            } catch (Throwable e) {
                FileLog.e(e);
            }
            long size = AstraKeptMedia.size();
            File file = ApplicationLoader.applicationContext.getDatabasePath("astragram_messages.db");
            size += file.length() + new File(file.getPath() + "-wal").length();
            final int finalDeleted = deleted;
            final int finalEdits = edits;
            final long finalSize = size;
            AndroidUtilities.runOnUIThread(() -> callback.run(finalDeleted, finalEdits, finalSize));
        });
    }

    // Forgetting.

    /** The user deletes messages (or, with {@code ids} null, a whole chat) on this device: they go for good. */
    public static void forget(int account, long dialogId, ArrayList<Integer> ids) {
        final long user = user(account);
        final String mids = ids == null ? null : TextUtils.join(",", ids);
        synchronized (AstraDeleted.class) {
            ensureLoaded();
            HashMap<Long, HashMap<Integer, Integer>> dialogs = kept.get(user);
            HashMap<Integer, Integer> map = dialogs == null ? null : dialogs.get(dialogId);
            if (map == null) {
                return;
            }
            if (ids == null) {
                dialogs.remove(dialogId);
            } else {
                map.keySet().removeAll(ids);
            }
        }
        queue.postRunnable(() -> {
            try {
                db().execSQL("UPDATE deleted SET kept = 0 WHERE user = " + user + " AND dialog = " + dialogId + (mids == null ? "" : " AND mid IN (" + mids + ")"));
                db().execSQL("DELETE FROM deleted WHERE kept = 0 AND logged = 0");
            } catch (Throwable e) {
                FileLog.e(e);
            }
        });
    }

    static void clearLog(int account, long dialogId, Runnable done) {
        clear(account, dialogId, 0, done);
    }

    static void removeFromLog(int account, long dialogId, int mid, Runnable done) {
        clear(account, dialogId, mid, done);
    }

    /** Removes entries from the log; {@code dialogId} 0 clears it all together with the edits and the kept files. */
    public static void clear(int account, long dialogId, int mid, Runnable done) {
        final long user = user(account);
        final HashMap<Long, ArrayList<Integer>> gone = new HashMap<>();
        synchronized (AstraDeleted.class) {
            ensureLoaded();
            HashMap<Long, HashMap<Integer, Integer>> dialogs = kept.get(user);
            if (dialogs != null) {
                for (HashMap.Entry<Long, HashMap<Integer, Integer>> entry : dialogs.entrySet()) {
                    if (dialogId != 0 && entry.getKey() != dialogId) {
                        continue;
                    }
                    ArrayList<Integer> ids = new ArrayList<>();
                    for (Integer id : entry.getValue().keySet()) {
                        if (mid == 0 || id == mid) {
                            ids.add(id);
                        }
                    }
                    if (!ids.isEmpty()) {
                        gone.put(entry.getKey(), ids);
                    }
                    entry.getValue().keySet().removeAll(ids);
                }
            }
            if (dialogId == 0) {
                previous.remove(user);
            }
        }
        // They exist nowhere but here, so they leave their chats too.
        for (HashMap.Entry<Long, ArrayList<Integer>> entry : gone.entrySet()) {
            MessagesController.getInstance(account).deleteMessages(entry.getValue(), null, null, entry.getKey(), 0, false, 0, true);
        }
        queue.postRunnable(() -> {
            try {
                String where = "user = " + user + (dialogId == 0 ? "" : " AND dialog = " + dialogId) + (mid == 0 ? "" : " AND mid = " + mid);
                db().execSQL("DELETE FROM deleted WHERE " + where);
                if (dialogId == 0) {
                    db().execSQL("DELETE FROM edits WHERE user = " + user);
                    AstraKeptMedia.clear();
                    db().execSQL("VACUUM");
                }
            } catch (Throwable e) {
                FileLog.e(e);
            }
            if (done != null) {
                AndroidUtilities.runOnUIThread(done);
            }
        });
    }
}
