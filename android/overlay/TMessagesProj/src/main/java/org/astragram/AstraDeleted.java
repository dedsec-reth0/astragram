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
import org.telegram.tlgen.*;

import java.io.File;
import java.util.ArrayList;
import java.util.Arrays;
import java.util.HashMap;
import java.util.HashSet;
import java.util.concurrent.ConcurrentHashMap;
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
            db.execSQL("CREATE TABLE IF NOT EXISTS wiped(user INTEGER, dialog INTEGER, mid INTEGER, date INTEGER, data BLOB, PRIMARY KEY(user, dialog, mid))");
            db.execSQL("CREATE INDEX IF NOT EXISTS deleted_kept ON deleted(user, dialog, mid, deleted_at) WHERE kept = 1");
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
    /** "user_dialog_mid" -> the formatting of its previous text, read when the text is first shown. */
    private static final ConcurrentHashMap<String, ArrayList<TLRPC.MessageEntity>> previousEntities = new ConcurrentHashMap<>();
    /** user id -> dialog -> ids of messages Telegram dropped without the server saying that they are gone ({@link #beforeWipe}). */
    private static final HashMap<Long, HashMap<Long, HashSet<Integer>>> wiped = new HashMap<>();
    /** "user_dialog_mid" -> a message as it was before the edit that this device is sending. Used on the storage queue. */
    private static final HashMap<String, Stored> beforeOwnEdit = new HashMap<>();
    private static volatile boolean loaded;
    private static final Object loading = new Object();
    private static final int KEPT_VERSIONS = 49;
    private static final int WIPED_IN_CHAT = 1000, WIPED = 5000, WIPED_DAYS = 30;

    private static SQLiteDatabase db() {
        synchronized (Helper.class) {
            if (helper == null) {
                helper = new Helper();
            }
            return helper.getWritableDatabase();
        }
    }

    /**
     * The marks are read once, at launch, so that drawing a message never waits for the database. Never call it (or
     * {@link #db}) with this class locked: the thread that loads takes that lock last.
     */
    private static void ensureLoaded() {
        if (loaded) {
            return;
        }
        synchronized (loading) {
            if (loaded) {
                return;
            }
            try (Cursor cursor = db().rawQuery("SELECT user, dialog, mid, deleted_at FROM deleted WHERE kept = 1", null)) {
                while (cursor.moveToNext()) {
                    synchronized (AstraDeleted.class) {
                        keptIn(cursor.getLong(0), cursor.getLong(1)).put(cursor.getInt(2), cursor.getInt(3));
                    }
                }
            } catch (Throwable e) {
                FileLog.e(e);
            }
            // SQLite gives the text of the row that holds the maximum.
            try (Cursor cursor = db().rawQuery("SELECT user, dialog, mid, text, MAX(replaced_at) FROM edits GROUP BY user, dialog, mid", null)) {
                while (cursor.moveToNext()) {
                    synchronized (AstraDeleted.class) {
                        previousOf(cursor.getLong(0)).put(cursor.getLong(1) + "_" + cursor.getInt(2), cursor.getString(3));
                    }
                }
            } catch (Throwable e) {
                FileLog.e(e);
            }
            try (Cursor cursor = db().rawQuery("SELECT user, dialog, mid FROM wiped", null)) {
                while (cursor.moveToNext()) {
                    synchronized (AstraDeleted.class) {
                        wipedIn(cursor.getLong(0), cursor.getLong(1)).add(cursor.getInt(2));
                    }
                }
            } catch (Throwable e) {
                FileLog.e(e);
            }
            loaded = true;
        }
    }

    private static HashSet<Integer> wipedIn(long user, long dialog) {
        HashMap<Long, HashSet<Integer>> dialogs = wiped.get(user);
        if (dialogs == null) {
            wiped.put(user, dialogs = new HashMap<>());
        }
        HashSet<Integer> ids = dialogs.get(dialog);
        if (ids == null) {
            dialogs.put(dialog, ids = new HashSet<>());
        }
        return ids;
    }

    /** The original and the newest versions of a message stay. Runs on this database's queue. */
    private static void trimVersions(long user, long dialog, int mid) {
        String of = "user = " + user + " AND dialog = " + dialog + " AND mid = " + mid;
        db().execSQL("DELETE FROM edits WHERE " + of
            + " AND id NOT IN (SELECT id FROM edits WHERE " + of + " ORDER BY replaced_at DESC, id DESC LIMIT " + KEPT_VERSIONS + ")"
            + " AND id NOT IN (SELECT id FROM edits WHERE " + of + " ORDER BY replaced_at, id LIMIT 1)");
    }

    private static void trimAllVersions() {
        ArrayList<long[]> many = new ArrayList<>();
        try (Cursor cursor = db().rawQuery("SELECT user, dialog, mid FROM edits GROUP BY user, dialog, mid HAVING COUNT(*) > " + (KEPT_VERSIONS + 1), null)) {
            while (cursor.moveToNext()) {
                many.add(new long[]{cursor.getLong(0), cursor.getLong(1), cursor.getLong(2)});
            }
        } catch (Throwable e) {
            FileLog.e(e);
        }
        for (long[] each : many) {
            try {
                trimVersions(each[0], each[1], (int) each[2]);
            } catch (Throwable e) {
                FileLog.e(e);
            }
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
    static HashSet<Integer> hiddenIds(int account, long dialogId) {
        HashSet<Integer> result = keptIds(account, dialogId);
        String prefix = dialogId + "_";
        synchronized (AstraDeleted.class) {
            for (String each : previousOf(user(account)).keySet()) {
                if (each.startsWith(prefix)) {
                    result.add(Integer.parseInt(each.substring(prefix.length())));
                }
            }
        }
        return result;
    }

    static HashSet<Integer> keptIds(int account, long dialogId) {
        ensureLoaded();
        synchronized (AstraDeleted.class) {
            return new HashSet<>(keptIn(user(account), dialogId).keySet());
        }
    }

    public static void init() {
        queue.postRunnable(AstraDeleted::ensureLoaded);
        queue.postRunnable(() -> run(AstraKeptMedia::migrate), 10000);
        queue.postRunnable(AstraDeleted::trimAllVersions, 30000);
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

    public static int deletedAt(int account, long dialogId, int mid) {
        ensureLoaded();
        synchronized (AstraDeleted.class) {
            HashMap<Long, HashMap<Integer, Integer>> dialogs = kept.get(user(account));
            HashMap<Integer, Integer> ids = dialogs == null ? null : dialogs.get(dialogId);
            Integer date = ids == null ? null : ids.get(mid);
            return date == null ? 0 : date;
        }
    }

    public static boolean isKept(int account, long dialogId, int mid) {
        return deletedAt(account, dialogId, mid) != 0;
    }

    public static boolean isDeleted(MessageObject message) {
        return message != null && message.messageOwner != null && !message.scheduled && message.getId() > 0
            && isKept(message.currentAccount, message.getDialogId(), message.getId());
    }

    public static String previousText(int account, long dialogId, int mid) {
        ensureLoaded();
        synchronized (AstraDeleted.class) {
            HashMap<String, String> map = previous.get(user(account));
            return map == null ? null : map.get(dialogId + "_" + mid);
        }
    }

    /** The formatting of the previous text; not on this device yet, it is read and the message is drawn again with it. */
    static ArrayList<TLRPC.MessageEntity> previousEntities(int account, long dialogId, int mid, String text) {
        final long user = user(account);
        final String key = user + "_" + dialogId + "_" + mid;
        ArrayList<TLRPC.MessageEntity> known = previousEntities.get(key);
        if (known != null) {
            return known;
        }
        ArrayList<TLRPC.MessageEntity> none = new ArrayList<>();
        previousEntities.put(key, none);
        run(db -> {
            try (Cursor cursor = db.rawQuery("SELECT text, data FROM edits WHERE user = " + user + " AND dialog = " + dialogId + " AND mid = " + mid + " ORDER BY replaced_at DESC", null)) {
                while (cursor.moveToNext()) {
                    if (!text.equals(cursor.getString(0))) {
                        continue;
                    }
                    TLRPC.Message message = read(cursor.getBlob(1), user, dialogId, mid, 0);
                    ArrayList<TLRPC.MessageEntity> found = message == null ? none : inQuote(message.entities);
                    if (!found.isEmpty() && previousEntities.replace(key, none, found)) {
                        HashMap<Long, ArrayList<Integer>> changed = new HashMap<>();
                        changed.put(dialogId, new ArrayList<>(Arrays.asList(mid)));
                        notifyChanged(account, changed);
                    }
                    break;
                }
            }
        });
        return none;
    }

    /** The previous text is a quote itself: a quote or a code block cannot be in it. */
    private static ArrayList<TLRPC.MessageEntity> inQuote(ArrayList<TLRPC.MessageEntity> entities) {
        ArrayList<TLRPC.MessageEntity> result = new ArrayList<>();
        for (TLRPC.MessageEntity entity : entities) {
            if (!(entity instanceof TLRPC.TL_messageEntityBlockquote) && !(entity instanceof TLRPC.TL_messageEntityPre)) {
                result.add(entity);
            }
        }
        return result;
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

    /**
     * The app's own copies of messages. {@code dialogId} 0 means private chats and basic groups, whose ids are shared.
     * Runs on the storage queue.
     */
    private static ArrayList<Stored> stored(int account, long dialogId, ArrayList<Integer> ids) {
        final ArrayList<Stored> result = new ArrayList<>();
        SQLiteCursor cursor = null;
        try {
            String where = dialogId != 0 ? "uid = " + dialogId : "is_channel = 0";
            cursor = MessagesStorage.getInstance(account).getDatabase().queryFinalized("SELECT data, mid, uid, date FROM messages_v2 WHERE mid IN (" + TextUtils.join(",", ids) + ") AND " + where);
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
        }
        return result;
    }

    private static boolean shouldHandle(int account, long dialogId) {
        if (DialogObject.isEncryptedDialog(dialogId)) {
            return false;
        }
        if (dialogId < 0 && !AstraConfig.saveDeletedInChannels) {
            TLGen_Chat chat = MessagesController.getInstance(account).getChat(-dialogId);
            return !ChatObject.isChannelAndNotMegaGroup(chat);
        }
        return true;
    }

    /**
     * The server says these messages are gone (dialog id, 0 for private chats and basic groups -> message ids). The
     * storage queue saves them and takes the ones that stay in their chat out of the lists, before the interface and
     * the deletion itself, which pass through the same queue later, read those lists. Updates don't wait for it.
     */
    public static void intercept(int account, androidx.collection.LongSparseArray<ArrayList<Integer>> deleted) {
        if (deleted == null || !AstraConfig.saveDeletedMessages && !AstraConfig.keepDeletedMessagesInChat) {
            return;
        }
        MessagesStorage.getInstance(account).getStorageQueue().postRunnable(() -> {
            for (int a = 0; a < deleted.size(); a++) {
                take(account, deleted.keyAt(a), deleted.valueAt(a));
            }
        });
    }

    /** The same for one list. Runs on the storage queue. */
    public static void take(int account, long key, ArrayList<Integer> ids) {
        if (ids == null || ids.isEmpty() || !AstraConfig.saveDeletedMessages && !AstraConfig.keepDeletedMessagesInChat || key != 0 && !shouldHandle(account, key)) {
            return;
        }
        try {
            final int now = (int) (System.currentTimeMillis() / 1000);
            final long user = user(account);
            final ArrayList<Stored> saved = new ArrayList<>();
            final HashSet<Stored> stays = new HashSet<>();
            final HashSet<Integer> remove = new HashSet<>();
            for (Stored item : stored(account, key, ids)) {
                if (!shouldHandle(account, item.dialogId)) {
                    continue;
                }
                if (isKept(account, item.dialogId, item.mid)) {
                    remove.add(item.mid);
                    continue;
                }
                saved.add(item);
                if (AstraConfig.keepDeletedMessagesInChat && !isService(item.message)) {
                    stays.add(item);
                    remove.add(item.mid);
                }
            }
            final HashMap<Long, ArrayList<Integer>> changed = new HashMap<>();
            ensureLoaded();
            synchronized (AstraDeleted.class) {
                for (Stored item : stays) {
                    keptIn(user, item.dialogId).put(item.mid, now);
                    ArrayList<Integer> list = changed.get(item.dialogId);
                    if (list == null) {
                        changed.put(item.dialogId, list = new ArrayList<>());
                    }
                    list.add(item.mid);
                }
            }
            ids.removeAll(remove);
            if (saved.isEmpty()) {
                return;
            }
            final boolean log = AstraConfig.saveDeletedMessages;
            queue.postRunnable(() -> insert(user, saved, stays, log, now));
            notifyChanged(account, changed);
            HashMap<Long, HashSet<Integer>> chats = new HashMap<>();
            for (Stored item : saved) {
                HashSet<Integer> list = chats.get(item.dialogId);
                if (list == null) {
                    chats.put(item.dialogId, list = new HashSet<>());
                }
                list.add(item.mid);
            }
            for (HashMap.Entry<Long, HashSet<Integer>> each : chats.entrySet()) {
                AstraReveal.onDeleted(account, each.getKey(), each.getValue());
            }
            long[] budget = {32 * 1024 * 1024};
            for (Stored item : saved) {
                if (stays.contains(item) || !AstraKeptMedia.keepNow(account, item.message, budget)) {
                    AstraKeptMedia.keep(account, item.message);
                }
            }
        } catch (Throwable e) {
            FileLog.e(e);
        }
    }

    private static void insert(long user, ArrayList<Stored> saved, HashSet<Stored> stays, boolean log, int now) {
        for (Stored item : saved) {
            boolean stay = stays.contains(item);
            if (!stay && !log) {
                continue;
            }
            try {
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
            } catch (Throwable e) {
                FileLog.e(e);
            }
        }
    }

    private static boolean isService(TLRPC.Message message) {
        return message instanceof TLRPC.TL_messageService || message.action != null && !(message.action instanceof TLGen_MessageAction_messageActionEmpty);
    }

    private static Stored item(int account, long dialogId, int mid, int date, byte[] data) {
        Stored item = new Stored();
        item.dialogId = dialogId;
        item.mid = mid;
        item.data = data;
        item.message = read(data, user(account), dialogId, mid, date);
        return item.message == null ? null : item;
    }

    /**
     * An admin or the other side cleared the history up to a message (dialog id -> that message's id): the newest
     * thousand go to the list of deleted messages before Telegram drops them. They don't stay in the chat.
     */
    public static void saveCleared(int account, org.telegram.messenger.support.LongSparseIntArray cleared) {
        if (cleared == null || !AstraConfig.saveDeletedMessages) {
            return;
        }
        final org.telegram.messenger.support.LongSparseIntArray upTo = cleared.clone();
        MessagesStorage.getInstance(account).getStorageQueue().postRunnable(() -> {
            for (int a = 0; a < upTo.size(); a++) {
                try {
                    saveCleared(account, upTo.keyAt(a), upTo.valueAt(a));
                } catch (Throwable e) {
                    FileLog.e(e);
                }
            }
        });
    }

    private static void saveCleared(int account, long dialogId, int upTo) throws Exception {
        if (!shouldHandle(account, dialogId)) {
            return;
        }
        final long user = user(account);
        final int now = (int) (System.currentTimeMillis() / 1000);
        final ArrayList<Stored> saved = new ArrayList<>();
        SQLiteCursor cursor = MessagesStorage.getInstance(account).getDatabase().queryFinalized("SELECT mid, date, data FROM messages_v2 WHERE uid = " + dialogId + " AND mid > 0 AND mid <= " + upTo + " ORDER BY mid DESC LIMIT 1000");
        try {
            while (cursor.next()) {
                int mid = cursor.intValue(0);
                Stored item = isKept(account, dialogId, mid) ? null : item(account, dialogId, mid, cursor.intValue(1), cursor.byteArrayValue(2));
                if (item != null) {
                    saved.add(item);
                }
            }
        } finally {
            cursor.dispose();
        }
        queue.postRunnable(() -> insert(user, saved, new HashSet<>(), true, now));
        long[] budget = {64 * 1024 * 1024};
        for (Stored item : saved) {
            AstraKeptMedia.keepNow(account, item.message, budget);
        }
    }

    // Deleted while this device was away for long.

    /**
     * After a long absence the server no longer lists what happened: Telegram drops its copies of these chats and loads
     * them anew. The newest copies are put aside, and {@link #findLost} compares them with what the server returns.
     * Runs on the storage queue.
     */
    public static void beforeWipe(int account, ArrayList<Long> dialogs) {
        if (dialogs == null || !AstraConfig.saveDeletedMessages && !AstraConfig.keepDeletedMessagesInChat) {
            return;
        }
        try {
            final long user = user(account);
            final int since = (int) (System.currentTimeMillis() / 1000) - WIPED_DAYS * 24 * 3600;
            ArrayList<Long> handled = new ArrayList<>();
            for (Long dialogId : dialogs) {
                if (shouldHandle(account, dialogId)) {
                    handled.add(dialogId);
                }
            }
            if (handled.isEmpty()) {
                return;
            }
            final ArrayList<ContentValues> rows = new ArrayList<>();
            HashMap<Long, Integer> counts = new HashMap<>();
            SQLiteCursor cursor = MessagesStorage.getInstance(account).getDatabase().queryFinalized("SELECT uid, mid, date, data FROM messages_v2 WHERE uid IN (" + TextUtils.join(",", handled) + ") AND date > " + since + " AND mid > 0 ORDER BY date DESC LIMIT " + WIPED);
            try {
                while (cursor.next()) {
                    long dialogId = cursor.longValue(0);
                    int mid = cursor.intValue(1);
                    Integer count = counts.get(dialogId);
                    if (count != null && count >= WIPED_IN_CHAT || isKept(account, dialogId, mid)) {
                        continue;
                    }
                    counts.put(dialogId, count == null ? 1 : count + 1);
                    ContentValues values = new ContentValues();
                    values.put("user", user);
                    values.put("dialog", dialogId);
                    values.put("mid", mid);
                    values.put("date", cursor.intValue(2));
                    values.put("data", cursor.byteArrayValue(3));
                    rows.add(values);
                }
            } finally {
                cursor.dispose();
            }
            run(db -> {
                ensureLoaded();
                db.beginTransaction();
                try {
                    db.execSQL("DELETE FROM wiped WHERE date < " + since);
                    for (ContentValues values : rows) {
                        db.insertWithOnConflict("wiped", null, values, SQLiteDatabase.CONFLICT_REPLACE);
                    }
                    db.execSQL("DELETE FROM wiped WHERE user = " + user + " AND rowid NOT IN (SELECT rowid FROM wiped WHERE user = " + user + " ORDER BY date DESC LIMIT " + WIPED + ")");
                    db.setTransactionSuccessful();
                } finally {
                    db.endTransaction();
                }
                synchronized (AstraDeleted.class) {
                    for (ContentValues values : rows) {
                        wipedIn(user, values.getAsLong("dialog")).add(values.getAsInteger("mid"));
                    }
                }
            });
        } catch (Throwable e) {
            FileLog.e(e);
        }
    }

    private static HashSet<Integer> wipedIds(long user, long dialogId) {
        ensureLoaded();
        synchronized (AstraDeleted.class) {
            HashMap<Long, HashSet<Integer>> dialogs = wiped.get(user);
            HashSet<Integer> ids = dialogs == null ? null : dialogs.get(dialogId);
            return ids == null || ids.isEmpty() ? null : new HashSet<>(ids);
        }
    }

    private static void dropWiped(long user, long dialogId, java.util.Collection<Integer> ids) {
        synchronized (AstraDeleted.class) {
            HashMap<Long, HashSet<Integer>> dialogs = wiped.get(user);
            HashSet<Integer> known = dialogs == null ? null : dialogs.get(dialogId);
            if (known == null) {
                return;
            }
            if (ids == null) {
                dialogs.remove(dialogId);
            } else {
                known.removeAll(ids);
            }
        }
        String mids = ids == null ? null : TextUtils.join(",", ids);
        run(db -> db.execSQL("DELETE FROM wiped WHERE user = " + user + " AND dialog = " + dialogId + (mids == null ? "" : " AND mid IN (" + mids + ")")));
    }

    private static ArrayList<Stored> wiped(int account, long dialogId, java.util.Collection<Integer> ids) {
        ArrayList<Stored> result = new ArrayList<>();
        try (Cursor cursor = db().rawQuery("SELECT mid, date, data FROM wiped WHERE user = " + user(account) + " AND dialog = " + dialogId + " AND mid IN (" + TextUtils.join(",", ids) + ")", null)) {
            while (cursor.moveToNext()) {
                Stored item = item(account, dialogId, cursor.getInt(0), cursor.getInt(1), cursor.getBlob(2));
                if (item != null) {
                    result.add(item);
                }
            }
        } catch (Throwable e) {
            FileLog.e(e);
        }
        return result;
    }

    /**
     * A page of a chat's history came from the server. A message put aside whose place is inside that page, but which is
     * not there, was deleted. Runs on the stage queue, before {@link #restoreInto}.
     */
    public static void findLost(int account, TLGen_messages_Messages page, long dialogId, long threadId, int loadType, int maxId, int offsetDate) {
        if (page == null || page.messages == null || page.messages.isEmpty() || threadId != 0 || DialogObject.isEncryptedDialog(dialogId)) {
            return;
        }
        final long user = user(account);
        HashSet<Integer> ids = wipedIds(user, dialogId);
        if (ids == null) {
            return;
        }
        try {
            int min = Integer.MAX_VALUE, max = 0;
            HashMap<Integer, TLRPC.Message> present = new HashMap<>();
            for (TLRPC.Message message : page.messages) {
                if (message.id > 0) {
                    min = Math.min(min, message.id);
                    max = Math.max(max, message.id);
                    present.put(message.id, message);
                }
            }
            if (present.isEmpty()) {
                return;
            }
            if (loadType == 0 && maxId == 0 && offsetDate == 0) {
                max = Integer.MAX_VALUE;
            }
            ArrayList<Integer> covered = new ArrayList<>();
            for (Integer id : ids) {
                if (id >= min && id <= max) {
                    covered.add(id);
                }
            }
            if (covered.isEmpty()) {
                return;
            }
            final boolean log = AstraConfig.saveDeletedMessages;
            final int now = (int) (System.currentTimeMillis() / 1000);
            final ArrayList<Stored> saved = new ArrayList<>();
            final HashSet<Stored> stays = new HashSet<>();
            for (Stored item : wiped(account, dialogId, covered)) {
                TLRPC.Message updated = present.get(item.mid);
                if (updated != null) {
                    if (AstraConfig.saveEditHistory && updated.edit_date != 0 && !updated.edit_hide) {
                        version(account, user, item, updated);
                    }
                    continue;
                }
                boolean expired = item.message.ttl_period != 0 && item.message.date + item.message.ttl_period <= now;
                if (expired || !log && !AstraConfig.keepDeletedMessagesInChat || !shouldHandle(account, dialogId) || isKept(account, dialogId, item.mid)) {
                    continue;
                }
                saved.add(item);
                if (AstraConfig.keepDeletedMessagesInChat && !isService(item.message)) {
                    stays.add(item);
                }
            }
            insert(user, saved, stays, log, now);
            synchronized (AstraDeleted.class) {
                for (Stored item : stays) {
                    keptIn(user, dialogId).put(item.mid, now);
                }
            }
            for (Stored item : saved) {
                AstraKeptMedia.keep(account, item.message);
            }
            dropWiped(user, dialogId, covered);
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

    /** The newest and the oldest id among what the server returned, without the messages kept here; null: it returned none. */
    public static int[] serverEdges(int account, long dialogId, ArrayList<TLRPC.Message> messages) {
        int first = 0, last = messages.size() - 1;
        while (first <= last && isKept(account, dialogId, messages.get(first).id)) {
            first++;
        }
        while (last > first && isKept(account, dialogId, messages.get(last).id)) {
            last--;
        }
        return first > last ? null : new int[]{messages.get(first).id, messages.get(last).id};
    }

    /** How many messages of a page the server returned: it does not know of the kept ones. */
    public static int serverCount(ArrayList<MessageObject> page) {
        int count = 0;
        for (int i = 0; i < page.size(); i++) {
            if (!isDeleted(page.get(i))) {
                count++;
            }
        }
        return count;
    }

    /**
     * Puts messages kept in this chat back into a page of its history. Only those whose place is certainly inside the
     * page: an older one would stand for the end of the page and hide everything between. Runs on the stage queue.
     */
    public static void restoreInto(int account, TLGen_messages_Messages page, long dialogId, long threadId, boolean isTopic, int mode, int maxId, int lastMessageId, int count, int loadType, boolean isCache) {
        if (mode != 0 || page == null || page.messages == null || DialogObject.isEncryptedDialog(dialogId) || threadId != 0 && !isTopic) {
            return;
        }
        try {
            HashSet<Integer> ids;
            ensureLoaded();
            synchronized (AstraDeleted.class) {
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
                    if (ids.remove(message.id)) {
                        message.ttl_period = 0;
                    }
                }
            }
            final boolean backward = loadType == 0, forward = loadType == 1, isNewest = maxId == 0 && (backward || loadType == 2);
            if (real == 0) {
                if (isCache || !backward && !isNewest && (!forward || maxId == 0)) {
                    return;
                }
                min = forward ? maxId : 0;
                max = backward && maxId != 0 ? maxId : Integer.MAX_VALUE;
            } else {
                boolean isLast = !isCache && real < count;
                // A page around the first unread message ends before the newest one, which lastMessageId then names.
                if (isNewest && (backward || lastMessageId == 0) || lastMessageId != 0 && max >= lastMessageId || forward && isLast) {
                    max = Integer.MAX_VALUE;
                } else if (backward) {
                    max = Math.max(max, maxId);
                }
                if (backward && isLast) {
                    min = 0;
                } else if (forward && maxId != 0) {
                    min = Math.min(min, maxId);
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
            if (missing.size() > 1000) {
                missing = new ArrayList<>(missing.subList(0, 1000));
            }
            TLGen_Chat chat = dialogId < 0 ? MessagesController.getInstance(account).getChat(-dialogId) : null;
            HashSet<Long> authors = new HashSet<>();
            long[] budget = {8 * 1024 * 1024};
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
                    message.ttl_period = 0;
                    int position = 0;
                    while (position < page.messages.size() && (page.messages.get(position).id <= 0 || page.messages.get(position).id > message.id)) {
                        position++;
                    }
                    page.messages.add(position, message);
                    if (message.from_id instanceof TLGen_Peer_peerUser) {
                        authors.add(message.from_id.user_id);
                    }
                    AstraKeptMedia.restore(account, message, budget);
                }
            }
            for (TLGen_User user : page.users) {
                authors.remove(user.id);
            }
            for (Long id : authors) {
                TLGen_User user = MessagesController.getInstance(account).getUser(id);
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

    interface MessagesCallback {
        void run(ArrayList<TLRPC.Message> messages);
    }

    /** The newest messages kept in a chat or in one of its threads. The answer comes on this database's queue. */
    static void kept(int account, long dialogId, long threadId, int limit, MessagesCallback callback) {
        final long user = user(account);
        final boolean forum = dialogId < 0 && ChatObject.isForum(MessagesController.getInstance(account).getChat(-dialogId));
        final boolean direct = dialogId < 0 && ChatObject.isMonoForum(MessagesController.getInstance(account).getChat(-dialogId));
        queue.postRunnable(() -> {
            ArrayList<TLRPC.Message> result = new ArrayList<>();
            try (Cursor cursor = db().rawQuery("SELECT mid, date, topic, data FROM deleted WHERE user = " + user + " AND dialog = " + dialogId + " AND kept = 1 ORDER BY mid DESC", null)) {
                while (cursor.moveToNext() && result.size() < limit) {
                    long topic = cursor.getLong(2);
                    if (forum && threadId != 0 && (topic == 0 ? 1 : topic) != threadId) {
                        continue;
                    }
                    TLRPC.Message message = read(cursor.getBlob(3), user, dialogId, cursor.getInt(0), cursor.getInt(1));
                    if (message == null) {
                        continue;
                    }
                    if (threadId != 0 && !forum) {
                        long thread = dialogId == user ? MessageObject.getSavedDialogId(user, message) : direct ? MessageObject.getMonoForumTopicId(message)
                            : message.reply_to == null ? 0 : message.reply_to.reply_to_top_id != 0 ? message.reply_to.reply_to_top_id : message.reply_to.reply_to_msg_id;
                        if (thread != threadId) {
                            continue;
                        }
                    }
                    result.add(message);
                }
            } catch (Throwable e) {
                FileLog.e(e);
            }
            callback.run(result);
        });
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

    static long mediaId(TLRPC.Message message) {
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
                for (Stored old : stored(account, entry.getKey(), new ArrayList<>(entry.getValue().keySet()))) {
                    TLRPC.Message updated = entry.getValue().get(old.mid);
                    if (updated == null) {
                        continue;
                    }
                    String key = user + "_" + old.dialogId + "_" + old.mid;
                    Stored own = beforeOwnEdit.get(key);
                    if (own != null && updated.edit_date > own.message.edit_date) {
                        beforeOwnEdit.remove(key);
                    }
                    if (!version(account, user, own != null ? own : old, updated)) {
                        continue;
                    }
                    ArrayList<Integer> list = changed.get(old.dialogId);
                    if (list == null) {
                        changed.put(old.dialogId, list = new ArrayList<>());
                    }
                    list.add(old.mid);
                }
            }
            notifyChanged(account, changed);
        });
    }

    /** Saves {@code old} as an earlier version of the message, if the new copy is an edit of it. */
    private static boolean version(int account, long user, Stored old, TLRPC.Message updated) {
        // Edit updates also carry view counters and reactions, and an older date is an older copy.
        if (updated.edit_date <= old.message.edit_date) {
            return false;
        }
        if (TextUtils.equals(updated.message, old.message.message) && sameEntities(updated, old.message) && mediaId(updated) == mediaId(old.message)) {
            return false;
        }
        final int replacedAt = updated.edit_date;
        if (!TextUtils.equals(updated.message, old.message.message) && !TextUtils.isEmpty(old.message.message)) {
            ensureLoaded();
            synchronized (AstraDeleted.class) {
                previousOf(user).put(old.dialogId + "_" + old.mid, old.message.message);
                previousEntities.put(user + "_" + old.dialogId + "_" + old.mid, inQuote(old.message.entities));
            }
        }
        run(db -> {
            ContentValues values = new ContentValues();
            values.put("user", user);
            values.put("dialog", old.dialogId);
            values.put("mid", old.mid);
            values.put("date", old.message.edit_date != 0 ? old.message.edit_date : old.message.date);
            values.put("replaced_at", replacedAt);
            values.put("text", old.message.message);
            values.put("data", old.data);
            db.insertWithOnConflict("edits", null, values, SQLiteDatabase.CONFLICT_IGNORE);
            trimVersions(user, old.dialogId, old.mid);
        });
        if (mediaId(updated) != mediaId(old.message)) {
            AstraKeptMedia.keep(account, old.message);
        }
        return true;
    }

    /**
     * The user edits a message: its new text is stored before the server answers, so the copy that it replaces is
     * remembered for {@link #recordEdits}. With {@code failed} the edit did not happen.
     */
    public static void noteOwnEdit(int account, MessageObject message, boolean failed) {
        if (!AstraConfig.saveEditHistory || message == null || message.messageOwner == null || message.scheduled || message.isQuickReply() || message.getId() <= 0) {
            return;
        }
        final long dialogId = message.getDialogId();
        final int mid = message.getId();
        final String key = user(account) + "_" + dialogId + "_" + mid;
        MessagesStorage.getInstance(account).getStorageQueue().postRunnable(() -> {
            if (failed) {
                beforeOwnEdit.remove(key);
            } else if (!beforeOwnEdit.containsKey(key)) {
                for (Stored old : stored(account, dialogId, new ArrayList<>(Arrays.asList(mid)))) {
                    beforeOwnEdit.put(key, old);
                }
            }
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
        final ArrayList<TLRPC.Message> empty = new ArrayList<>();
        for (TLRPC.Message message : messages) {
            if (message.id <= 0 || message.out || message.media == null || message.media.ttl_seconds == 0) {
                continue;
            }
            boolean photo = message.media instanceof TLRPC.TL_messageMediaPhoto && (message.media.photo == null || message.media.photo instanceof TLRPC.TL_photoEmpty);
            boolean document = message.media instanceof TLRPC.TL_messageMediaDocument && (message.media.document == null || message.media.document instanceof TLRPC.TL_documentEmpty);
            if (!photo && !document) {
                continue;
            }
            empty.add(message);
        }
        if (empty.isEmpty()) {
            return;
        }
        final CountDownLatch latch = new CountDownLatch(1);
        MessagesStorage.getInstance(account).getStorageQueue().postRunnable(() -> {
            try {
                for (TLRPC.Message message : empty) {
                    long dialogId = MessageObject.getDialogId(message);
                    ArrayList<Integer> id = new ArrayList<>(Arrays.asList(message.id));
                    ArrayList<Stored> old = stored(account, dialogId, id);
                    HashSet<Integer> aside = old.isEmpty() ? wipedIds(user(account), dialogId) : null;
                    if (aside != null && aside.contains(message.id)) {
                        old = wiped(account, dialogId, id);
                    }
                    if (!old.isEmpty() && old.get(0).message.media != null && mediaId(old.get(0).message) != 0) {
                        message.media = old.get(0).message.media;
                        message.flags |= TLRPC.MESSAGE_FLAG_HAS_MEDIA;
                    }
                }
            } catch (Throwable e) {
                FileLog.e(e);
            } finally {
                latch.countDown();
            }
        });
        try {
            // Even when it comes later, the media is there before these messages are written: the same queue does it.
            if (!latch.await(3, TimeUnit.SECONDS)) {
                FileLog.e("astra: view-once media was not read in time");
            }
        } catch (InterruptedException e) {
            FileLog.e(e);
        }
    }

    public static boolean keepsViewOnce(TLRPC.Message message, long dialogId) {
        return AstraConfig.keepSelfDestructingMedia && message != null && !message.out && !DialogObject.isEncryptedDialog(dialogId);
    }

    // Lists for the screens.

    public interface EntriesCallback {
        void run(ArrayList<Entry> entries);
    }

    /** A chat that has saved deleted messages. */
    static class Chat {
        long dialogId;
        int count;
        int deletedAt;
    }

    interface ChatsCallback {
        void run(ArrayList<Chat> chats);
    }

    /** The chats with saved deleted messages but the hidden and locked ones, the newest deletion first. */
    private static ArrayList<Chat> chats(int account, long user) {
        ArrayList<Chat> result = new ArrayList<>();
        try (Cursor cursor = db().rawQuery("SELECT dialog, COUNT(*), MAX(deleted_at) FROM deleted WHERE user = " + user + " AND logged = 1 GROUP BY dialog ORDER BY MAX(deleted_at) DESC", null)) {
            while (cursor.moveToNext()) {
                Chat chat = new Chat();
                chat.dialogId = cursor.getLong(0);
                chat.count = cursor.getInt(1);
                chat.deletedAt = cursor.getInt(2);
                if (!AstraScreens.isConcealed(account, chat.dialogId)) {
                    result.add(chat);
                }
            }
        } catch (Throwable e) {
            FileLog.e(e);
        }
        return result;
    }

    static void loadChats(int account, ChatsCallback callback) {
        final long user = user(account);
        queue.postRunnable(() -> {
            ArrayList<Chat> result = chats(account, user);
            HashSet<Long> ids = new HashSet<>();
            for (Chat chat : result) {
                ids.add(chat.dialogId);
            }
            withNames(account, ids, () -> callback.run(result));
        });
    }

    /** Runs {@code done} on the main thread once the app has in memory what its database knows of these people and chats. */
    private static void withNames(int account, HashSet<Long> ids, Runnable done) {
        MessagesController controller = MessagesController.getInstance(account);
        ids.removeIf(id -> id == 0 || DialogObject.isEncryptedDialog(id) || controller.getUserOrChat(id) != null);
        if (ids.isEmpty()) {
            AndroidUtilities.runOnUIThread(done);
            return;
        }
        MessagesStorage storage = MessagesStorage.getInstance(account);
        storage.getStorageQueue().postRunnable(() -> {
            ArrayList<TLGen_User> users = new ArrayList<>();
            ArrayList<TLGen_Chat> chats = new ArrayList<>();
            for (long id : ids) {
                TLGen_User person = id > 0 ? storage.getUser(id) : null;
                TLGen_Chat chat = id < 0 ? storage.getChat(-id) : null;
                if (person != null) {
                    users.add(person);
                } else if (chat != null) {
                    chats.add(chat);
                }
            }
            AndroidUtilities.runOnUIThread(() -> {
                controller.putUsers(users, true);
                controller.putChats(chats, true);
                done.run();
            });
        });
    }

    /**
     * A page of what was deleted in a chat or, with {@code dialogId} 0, in all but the hidden and locked ones. Newest
     * deletion first; {@code after} is the last entry of the page before, null for the first page.
     */
    public static void loadDeleted(int account, long dialogId, String query, Entry after, int limit, EntriesCallback callback) {
        final long user = user(account);
        queue.postRunnable(() -> {
            StringBuilder sql = new StringBuilder("SELECT dialog, mid, date, deleted_at, is_out, from_id, text, data FROM deleted WHERE user = " + user + " AND logged = 1");
            if (dialogId != 0) {
                sql.append(" AND dialog = ").append(dialogId);
            } else {
                ArrayList<Long> open = new ArrayList<>();
                for (Chat chat : chats(account, user)) {
                    open.add(chat.dialogId);
                }
                sql.append(" AND dialog IN (").append(TextUtils.join(",", open)).append(")");
            }
            if (after != null) {
                sql.append(" AND (deleted_at < ").append(after.deletedAt).append(" OR deleted_at = ").append(after.deletedAt)
                    .append(" AND (mid < ").append(after.mid).append(" OR mid = ").append(after.mid).append(" AND dialog < ").append(after.dialogId).append("))");
            }
            sql.append(" ORDER BY deleted_at DESC, mid DESC, dialog DESC");
            if (TextUtils.isEmpty(query)) {
                sql.append(" LIMIT ").append(limit);
            }
            ArrayList<Entry> result = new ArrayList<>();
            // SQLite compares only Latin letters without case, so the text is searched here.
            String needle = TextUtils.isEmpty(query) ? null : query.toLowerCase();
            try (Cursor cursor = db().rawQuery(sql.toString(), null)) {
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
            HashSet<Long> ids = new HashSet<>();
            for (Entry entry : result) {
                ids.add(entry.dialogId);
                ids.add(entry.fromId);
            }
            withNames(account, ids, () -> callback.run(result));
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
            long size = 0;
            try {
                String open = " WHERE user = " + user + " AND dialog NOT IN (" + concealed(account, user) + ")";
                try (Cursor cursor = db().rawQuery("SELECT (SELECT COUNT(*) FROM deleted" + open + " AND logged = 1), (SELECT COUNT(*) FROM edits" + open + ")", null)) {
                    if (cursor.moveToFirst()) {
                        deleted = cursor.getInt(0);
                        edits = cursor.getInt(1);
                    }
                }
                size = AstraKeptMedia.size(user, isOnlyUser(user));
            } catch (Throwable e) {
                FileLog.e(e);
            }
            File file = ApplicationLoader.applicationContext.getDatabasePath("astragram_messages.db");
            size += file.length() + new File(file.getPath() + "-wal").length();
            final int finalDeleted = deleted;
            final int finalEdits = edits;
            final long finalSize = size;
            AndroidUtilities.runOnUIThread(() -> callback.run(finalDeleted, finalEdits, finalSize));
        });
    }

    /** The hidden and locked chats with anything saved, as a list for SQL. Runs on this database's queue. */
    private static String concealed(int account, long user) {
        ArrayList<Long> result = new ArrayList<>();
        StringBuilder sql = new StringBuilder();
        for (String table : TABLES) {
            sql.append(sql.length() == 0 ? "" : " UNION ").append("SELECT dialog FROM ").append(table).append(" WHERE user = ").append(user);
        }
        try (Cursor cursor = db().rawQuery(sql.toString(), null)) {
            while (cursor.moveToNext()) {
                if (AstraScreens.isConcealed(account, cursor.getLong(0))) {
                    result.add(cursor.getLong(0));
                }
            }
        }
        return TextUtils.join(",", result);
    }

    /** No other account on this device has, or had, anything saved here. */
    private static boolean isOnlyUser(long user) {
        for (int account = 0; account < UserConfig.MAX_ACCOUNT_COUNT; account++) {
            if (UserConfig.getInstance(account).isClientActivated() && user(account) != user) {
                return false;
            }
        }
        try (Cursor cursor = db().rawQuery("SELECT 1 FROM deleted WHERE user <> " + user + " LIMIT 1", null)) {
            return !cursor.moveToFirst();
        }
    }

    // Forgetting.

    private static final String[] TABLES = {"deleted", "edits", "hidden_events", "ask_texts"};

    /** Deletes records of deleted messages or of edits together with their files. Runs on this database's queue. */
    private static void deleteRecords(SQLiteDatabase db, long user, String table, String where) {
        ArrayList<TLRPC.Message> gone = new ArrayList<>();
        ArrayList<TLRPC.Message> stays = new ArrayList<>();
        HashSet<Long> dialogs = new HashSet<>();
        try (Cursor cursor = db.rawQuery("SELECT dialog, mid, data FROM " + table + " WHERE user = " + user + " AND " + where, null)) {
            while (cursor.moveToNext()) {
                TLRPC.Message message = read(cursor.getBlob(2), user, cursor.getLong(0), cursor.getInt(1), 0);
                if (message != null && mediaId(message) != 0) {
                    message.message = null;
                    gone.add(message);
                    dialogs.add(cursor.getLong(0));
                }
            }
        }
        db.execSQL("DELETE FROM " + table + " WHERE user = " + user + " AND " + where);
        if (gone.isEmpty()) {
            return;
        }
        String left = " WHERE user = " + user + " AND dialog IN (" + TextUtils.join(",", dialogs) + ")";
        try (Cursor cursor = db.rawQuery("SELECT dialog, mid, data FROM deleted" + left + " UNION ALL SELECT dialog, mid, data FROM edits" + left, null)) {
            while (cursor.moveToNext()) {
                TLRPC.Message message = read(cursor.getBlob(2), user, cursor.getLong(0), cursor.getInt(1), 0);
                if (message != null && mediaId(message) != 0) {
                    message.message = null;
                    stays.add(message);
                }
            }
        }
        AstraKeptMedia.remove(user, gone, stays);
    }

    /** The account is logged out: what was saved goes with it, as Telegram's own copies of its chats do. */
    static void onLogout(int account) {
        final long user = user(account);
        if (user == 0) {
            return;
        }
        synchronized (AstraDeleted.class) {
            kept.remove(user);
            previous.remove(user);
            wiped.remove(user);
        }
        previousEntities.clear();
        run(db -> {
            AstraKeptMedia.migrate(db);
            for (String table : TABLES) {
                db.execSQL("DELETE FROM " + table + " WHERE user = " + user);
            }
            db.execSQL("DELETE FROM wiped WHERE user = " + user);
            // The marks may have been read after the lines above.
            synchronized (AstraDeleted.class) {
                kept.remove(user);
                previous.remove(user);
                wiped.remove(user);
            }
            AstraKeptMedia.removeAll(user);
            if (isOnlyUser(user)) {
                AstraKeptMedia.removeOld();
            }
        });
    }

    /** The user deletes messages (or, with {@code ids} null, a whole chat) on this device: they go for good. */
    public static void forget(int account, long dialogId, ArrayList<Integer> ids) {
        final long user = user(account);
        if (ids != null && ids.isEmpty()) {
            return;
        }
        final String mids = ids == null ? null : TextUtils.join(",", ids);
        ensureLoaded();
        dropWiped(user, dialogId, ids);
        synchronized (AstraDeleted.class) {
            HashMap<Long, HashMap<Integer, Integer>> dialogs = kept.get(user);
            HashMap<Integer, Integer> map = dialogs == null ? null : dialogs.get(dialogId);
            if (map != null) {
                if (ids == null) {
                    dialogs.remove(dialogId);
                } else {
                    map.keySet().removeAll(ids);
                }
            }
            HashMap<String, String> texts = previous.get(user);
            if (texts != null && ids == null) {
                texts.keySet().removeIf(key -> key.startsWith(dialogId + "_"));
            } else if (texts != null) {
                for (int mid : ids) {
                    texts.remove(dialogId + "_" + mid);
                }
            }
        }
        queue.postRunnable(() -> {
            try {
                db().execSQL("UPDATE deleted SET kept = 0 WHERE user = " + user + " AND dialog = " + dialogId + (mids == null ? "" : " AND mid IN (" + mids + ")"));
                deleteRecords(db(), user, "deleted", "kept = 0 AND logged = 0");
                // The earlier versions of a message that is in neither the chat nor the log.
                deleteRecords(db(), user, "edits", "dialog = " + dialogId + (mids == null ? "" : " AND mid IN (" + mids + ")")
                    + " AND mid NOT IN (SELECT mid FROM deleted WHERE user = " + user + " AND dialog = " + dialogId + ")");
            } catch (Throwable e) {
                FileLog.e(e);
            }
        });
    }

    static void clearLog(int account, long dialogId, Runnable done) {
        clear(account, dialogId, 0, false, done);
    }

    static void removeFromLog(int account, long dialogId, int mid, Runnable done) {
        clear(account, dialogId, mid, false, done);
    }

    /** Removes everything saved for the account. */
    static void clearAll(int account, Runnable done) {
        clear(account, 0, 0, true, done);
    }

    /**
     * Removes records of deleted messages, with {@code dialogId} 0 those of all chats but the hidden and locked ones.
     * A message kept in its chat stays there. {@code everything} takes the edits and the rest too.
     */
    private static void clear(int account, long dialogId, int mid, boolean everything, Runnable done) {
        final long user = user(account);
        ensureLoaded();
        queue.postRunnable(() -> {
            try {
                final SQLiteDatabase db = db();
                if (everything) {
                    AstraKeptMedia.migrate(db);
                }
                final String except = dialogId == 0 ? concealed(account, user) : "";
                final String where = (dialogId == 0 ? "dialog NOT IN (" + except + ")" : "dialog = " + dialogId) + (mid == 0 ? "" : " AND mid = " + mid);
                db.execSQL("UPDATE deleted SET logged = 0 WHERE user = " + user + " AND " + where);
                deleteRecords(db, user, "deleted", "kept = 0 AND logged = 0");
                if (everything) {
                    for (String table : TABLES) {
                        if (table.equals("edits")) {
                            deleteRecords(db, user, table, where);
                        } else if (!table.equals("deleted")) {
                            db.execSQL("DELETE FROM " + table + " WHERE user = " + user + " AND " + where);
                        }
                    }
                    HashSet<String> stay = new HashSet<>(Arrays.asList(except.split(",")));
                    synchronized (AstraDeleted.class) {
                        previousOf(user).keySet().removeIf(key -> !stay.contains(key.substring(0, key.indexOf('_'))));
                    }
                    previousEntities.clear();
                    try (Cursor cursor = db.rawQuery("SELECT 1 FROM deleted LIMIT 1", null)) {
                        if (!cursor.moveToFirst()) {
                            AstraKeptMedia.removeOld();
                        }
                    }
                    db.execSQL("VACUUM");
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
