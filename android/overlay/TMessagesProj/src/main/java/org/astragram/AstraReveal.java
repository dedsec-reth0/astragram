package org.astragram;

import android.content.ContentValues;
import android.database.Cursor;
import android.database.sqlite.SQLiteDatabase;
import android.graphics.Canvas;
import android.text.TextUtils;
import android.view.HapticFeedbackConstants;
import android.view.View;

import org.telegram.messenger.AndroidUtilities;
import org.telegram.messenger.DialogObject;
import org.telegram.messenger.FileLog;
import org.telegram.messenger.LocaleController;
import org.telegram.messenger.MessageObject;
import org.telegram.messenger.MessagesController;
import org.telegram.messenger.MessagesStorage;
import org.telegram.messenger.NotificationCenter;
import org.telegram.messenger.UserConfig;
import org.telegram.messenger.UserObject;
import org.telegram.SQLite.SQLiteCursor;
import org.telegram.tgnet.TLRPC;
import org.telegram.tlgen.*;
import org.telegram.ui.Cells.ChatActionCell;
import org.telegram.ui.Cells.ChatMessageCell;
import org.telegram.ui.ChatActivity;
import org.telegram.ui.Components.Reactions.ReactionsLayoutInBubble;

import java.util.ArrayList;
import java.util.Calendar;
import java.util.HashSet;
import java.util.concurrent.ConcurrentHashMap;

/**
 * The reverse side of a chat. Holding its title fades ordinary messages; deleted and edited ones stay, and reactions
 * taken back, former names and unsent messages appear at their times. A tap on the title brings the chat back.
 */
public class AstraReveal {
    private static final int REACTION = 0, PROFILE = 1, ACCOUNT_DELETED = 2, CHAT_DELETED = 3;

    // Saving. Only what Telegram itself sent to this device is read; nothing is requested.

    private static void save(int account, long dialog, int kind, int mid, long author, String name, String old, String now, String detail) {
        long user = UserConfig.getInstance(account).getClientUserId();
        int time = (int) (System.currentTimeMillis() / 1000);
        AstraDeleted.run(db -> {
            // One thing told twice is one event, and who keeps switching reactions on a message takes one row.
            db.execSQL("DELETE FROM hidden_events WHERE user = ? AND dialog = ? AND kind = ? AND author = ? AND mid = ? AND (kind = 0 OR (old_value = ? AND detail = ? AND time > ?))",
                new Object[]{user, dialog, kind, author, mid, old, detail, time - 60});
            ContentValues values = new ContentValues();
            values.put("user", user);
            values.put("dialog", dialog);
            values.put("kind", kind);
            values.put("mid", mid);
            values.put("author", author);
            values.put("name", name);
            values.put("old_value", old);
            values.put("new_value", now);
            values.put("detail", detail);
            values.put("time", time);
            db.insert("hidden_events", null, values);
            db.execSQL("DELETE FROM hidden_events WHERE user = " + user + " AND dialog = " + dialog + " AND id NOT IN (SELECT id FROM hidden_events WHERE user = " + user + " AND dialog = " + dialog + " ORDER BY id DESC LIMIT 200)");
            AndroidUtilities.runOnUIThread(() -> NotificationCenter.getInstance(account).postNotificationName(NotificationCenter.astraMessagesChanged, dialog, new ArrayList<Integer>()));
        });
    }

    static void createTable(SQLiteDatabase db) {
        db.execSQL("CREATE TABLE IF NOT EXISTS hidden_events(id INTEGER PRIMARY KEY AUTOINCREMENT, user INTEGER, dialog INTEGER, kind INTEGER, mid INTEGER, author INTEGER, name TEXT, old_value TEXT, new_value TEXT, detail TEXT, time INTEGER)");
        db.execSQL("CREATE INDEX IF NOT EXISTS hidden_events_dialog ON hidden_events(user, dialog, id)");
    }

    private static String text(TLRPC.Reaction reaction) {
        return reaction instanceof TLRPC.TL_reactionEmoji ? ((TLRPC.TL_reactionEmoji) reaction).emoticon : reaction instanceof TLRPC.TL_reactionCustomEmoji ? "✨" : "⭐️";
    }

    private static boolean has(ArrayList<TLGen_MessagePeerReaction> list, long peer, TLRPC.Reaction reaction) {
        for (TLGen_MessagePeerReaction each : list) {
            if (DialogObject.getPeerDialogId(each.peer_id) == peer && ReactionsLayoutInBubble.equalsTLReaction(each.reaction, reaction)) {
                return true;
            }
        }
        return false;
    }

    /** A list that leaves somebody out proves nothing (large groups name only the last few), so only a complete one counts. */
    public static void onReactions(int account, long dialog, TLRPC.Message message, TLGen_MessageReactions before, TLGen_MessageReactions after) {
        if (!AstraConfig.chatReveal || message == null || message.id <= 0 || before == null || after == null || after.min || before.reactions_as_tags || AstraDeleted.isKept(account, dialog, message.id)) {
            return;
        }
        int count = 0;
        for (TLRPC.ReactionCount each : after.results) {
            count += each.count;
        }
        if (count != after.recent_reactions.size()) {
            return;
        }
        long self = UserConfig.getInstance(account).getClientUserId();
        for (TLGen_MessagePeerReaction each : before.recent_reactions) {
            long peer = DialogObject.getPeerDialogId(each.peer_id);
            if (peer == self || each.reaction instanceof TLRPC.TL_reactionPaid || has(after.recent_reactions, peer, each.reaction)) {
                continue;
            }
            String now = "";
            for (TLGen_MessagePeerReaction other : after.recent_reactions) {
                if (DialogObject.getPeerDialogId(other.peer_id) == peer && !has(before.recent_reactions, peer, other.reaction)) {
                    now = text(other.reaction);
                    break;
                }
            }
            String snippet = message.message == null ? "" : AstraDoubleBottom.visible(message.message);
            snippet = snippet.substring(0, snippet.offsetByCodePoints(0, Math.min(60, snippet.codePointCount(0, snippet.length())))).replace('\n', ' ');
            save(account, dialog, REACTION, message.id, peer, DialogObject.getName(account, peer), text(each.reaction), now, snippet);
        }
    }

    /** Only people there is a chat with: the names of strangers in groups are not collected. */
    public static void onUser(int account, TLGen_User before, TLGen_User after) {
        if (!AstraConfig.chatReveal || before == null || after == null || before == after || after.min || before.min || before.bot || before.deleted || before.id == UserConfig.getInstance(account).getClientUserId()
            || MessagesController.getInstance(account).dialogs_dict.get(before.id) == null) {
            return;
        }
        onName(account, before.id, after.deleted, before.contact || after.contact, UserObject.getUserName(before), UserObject.getPublicUsername(before), UserObject.getUserName(after), UserObject.getPublicUsername(after));
    }

    /** A contact's name is the one the user gave, so only others' names count. */
    private static void onName(int account, long user, boolean deleted, boolean contact, String oldName, String oldUsername, String name, String username) {
        oldName = oldName == null ? "" : oldName;
        oldUsername = oldUsername == null ? "" : oldUsername;
        String formerName = deleted || !contact && !oldName.equals(name) ? oldName : "";
        String formerUsername = deleted || !oldUsername.equalsIgnoreCase(username == null ? "" : username) ? oldUsername : "";
        if (deleted || !formerName.isEmpty() || !formerUsername.isEmpty()) {
            save(account, user, deleted ? ACCOUNT_DELETED : PROFILE, 0, user, formerName, formerName, "", formerUsername);
        }
    }

    public static void onUsername(int account, TLGen_User user, TLGen_Update_updateUserName update) {
        if (!AstraConfig.chatReveal || user.bot || user.deleted || user.id == UserConfig.getInstance(account).getClientUserId() || MessagesController.getInstance(account).dialogs_dict.get(user.id) == null) {
            return;
        }
        String username = "";
        for (TLGen_Username each : update.usernames) {
            if (each.active) {
                username = each.username;
                break;
            }
        }
        onName(account, user.id, false, user.contact, UserObject.getUserName(user), UserObject.getPublicUsername(user), (update.first_name + " " + (update.last_name == null ? "" : update.last_name)).trim(), username);
    }

    /** At least three messages of a private chat went at once: was it the whole chat? Who did it is not known. */
    static void onDeleted(int account, long dialog, HashSet<Integer> ids) {
        if (!AstraConfig.chatReveal || dialog <= 0 || ids.size() < 3) {
            return;
        }
        MessagesStorage storage = MessagesStorage.getInstance(account);
        storage.getStorageQueue().postRunnable(() -> {
            try {
                SQLiteCursor cursor = storage.getDatabase().queryFinalized("SELECT mid FROM messages_v2 WHERE uid = " + dialog + " AND mid > 0 ORDER BY mid DESC LIMIT 300");
                boolean others = false;
                while (cursor.next()) {
                    int id = cursor.intValue(0);
                    if (!ids.contains(id) && !AstraDeleted.isKept(account, dialog, id)) {
                        others = true;
                    }
                }
                cursor.dispose();
                if (!others) {
                    save(account, dialog, CHAT_DELETED, 0, 0, "", "", "", "");
                }
            } catch (Throwable e) {
                FileLog.e(e);
            }
        });
    }

    // One open chat.

    private static class Event {
        int kind;
        int time;
        long rowId;
        String name = "", old = "", now = "", detail = "";
    }

    private final ChatActivity chat;
    private final int account;
    private final long dialog;
    private boolean shown;
    private static final ConcurrentHashMap<String, Boolean> revealed = new ConcurrentHashMap<>();
    private int newestTime;
    private HashSet<Integer> hidden = new HashSet<>();
    private ArrayList<Event> events = new ArrayList<>();
    private final ArrayList<MessageObject> rows = new ArrayList<>();

    public AstraReveal(ChatActivity chat, long dialog) {
        this.chat = chat;
        this.account = chat.getCurrentAccount();
        this.dialog = dialog;
    }

    /** Edited messages show their earlier text while the chat is turned over. */
    static boolean isRevealed(int account, long dialog) {
        return !revealed.isEmpty() && revealed.containsKey(account + "_" + dialog);
    }

    private void setShown(boolean value) {
        shown = value;
        if (value) {
            revealed.put(account + "_" + dialog, true);
        } else {
            revealed.remove(account + "_" + dialog);
        }
        if (!AstraConfig.showPreviousText) {
            chat.astraRelayout(dialog, hidden);
        }
    }

    public boolean isShown() {
        return shown;
    }

    private int count() {
        return hidden.size() + events.size() + (unsentTime != 0 ? 1 : 0);
    }

    public String subtitle() {
        return AstraStrings.t("Скрыто: ", "Hidden: ") + count();
    }

    /** False when this chat has no such side, and the title does what it does in Telegram. */
    public boolean toggle() {
        if (shown) {
            end();
            return true;
        }
        if (!AstraConfig.chatReveal || chat.getChatMode() != 0 || chat.isInPreviewMode() || DialogObject.isEncryptedDialog(dialog) || dialog == UserConfig.getInstance(account).getClientUserId()) {
            return false;
        }
        if (AstraConfig.hapticFeedback && chat.getFragmentView() != null) {
            chat.getFragmentView().performHapticFeedback(HapticFeedbackConstants.LONG_PRESS, HapticFeedbackConstants.FLAG_IGNORE_GLOBAL_SETTING);
        }
        load(() -> {
            if (count() == 0) {
                AstraUI.toast(chat, AstraStrings.t("Здесь пока ничего не скрыто. Удалённые и изменённые сообщения, убранные реакции и прошлые имена появятся здесь, когда случатся.",
                    "Nothing is hidden here yet. Deleted and edited messages, reactions taken back and former names will appear here as they happen."));
                return;
            }
            setShown(true);
            show();
            scroll();
        });
        return true;
    }

    public boolean end() {
        if (!shown) {
            return false;
        }
        remove();
        setShown(false);
        redraw();
        return true;
    }

    /** What the chat hides has changed. */
    public void changed() {
        if (shown) {
            load(() -> {
                if (!shown) {
                    return;
                }
                if (count() == 0) {
                    end();
                } else {
                    remove();
                    show();
                }
            });
        }
    }

    private void load(Runnable done) {
        long user = UserConfig.getInstance(account).getClientUserId();
        AstraDeleted.run(db -> {
            ArrayList<Event> result = new ArrayList<>();
            try (Cursor cursor = db.rawQuery("SELECT id, kind, name, old_value, new_value, detail, time FROM hidden_events WHERE user = " + user + " AND dialog = " + dialog + " ORDER BY time, id", null)) {
                while (cursor.moveToNext()) {
                    Event each = new Event();
                    each.rowId = cursor.getLong(0);
                    each.kind = cursor.getInt(1);
                    each.name = cursor.getString(2);
                    each.old = cursor.getString(3);
                    each.now = cursor.getString(4);
                    each.detail = cursor.getString(5);
                    each.time = cursor.getInt(6);
                    result.add(each);
                }
            }
            HashSet<Integer> ids = AstraDeleted.hiddenIds(account, dialog);
            String where = " WHERE user = " + user + " AND dialog = " + dialog + " AND mid = " + newest(ids);
            int time = 0;
            try (Cursor cursor = db.rawQuery("SELECT date FROM deleted" + where + " UNION ALL SELECT MIN(date) FROM edits" + where, null)) {
                while (time == 0 && cursor.moveToNext()) {
                    time = cursor.getInt(0);
                }
            }
            final int finalTime = time;
            AndroidUtilities.runOnUIThread(() -> {
                newestTime = finalTime;
                events = result;
                hidden = ids;
                done.run();
            });
        });
    }

    private static String quoted(String text) {
        return AstraStrings.t("«" + text + "»", "“" + text + "”");
    }

    private String text(Event event) {
        String former = TextUtils.isEmpty(event.old) ? "" : quoted(event.old);
        if (!TextUtils.isEmpty(event.detail)) {
            former += (former.isEmpty() ? "@" : ", @") + event.detail;
        }
        switch (event.kind) {
            case REACTION: {
                String value = TextUtils.isEmpty(event.now) ? AstraStrings.t("Реакция " + event.old + " убрана", "Reaction " + event.old + " taken back")
                    : AstraStrings.t("Реакция " + event.old + " сменилась на " + event.now, "Reaction " + event.old + " changed to " + event.now);
                return (dialog < 0 && !TextUtils.isEmpty(event.name) ? event.name + ": " : "") + value + (TextUtils.isEmpty(event.detail) ? "" : "\n" + quoted(event.detail));
            }
            case PROFILE:
                return TextUtils.isEmpty(event.old) ? AstraStrings.t("Раньше юзернейм был ", "The username used to be ") + former : AstraStrings.t("Раньше имя было ", "The name used to be ") + former;
            case ACCOUNT_DELETED:
                return former.isEmpty() ? AstraStrings.t("Аккаунт удалён", "The account was deleted") : AstraStrings.t("Аккаунт удалён. Раньше это был ", "The account was deleted. It used to be ") + former;
            default:
                return AstraStrings.t("Переписка удалена", "The chat was deleted");
        }
    }

    private static long day(int date) {
        Calendar calendar = Calendar.getInstance();
        calendar.setTimeInMillis(date * 1000L);
        return calendar.get(Calendar.YEAR) * 1000L + calendar.get(Calendar.DAY_OF_YEAR);
    }

    /** The chat's list is newest first; an event waits until the messages around its time are loaded. */
    private void add(int stableId, int time, String text) {
        ArrayList<MessageObject> messages = chat.messages;
        int index = -1;
        for (int i = 0; i < messages.size(); i++) {
            MessageObject each = messages.get(i);
            if (!each.isDateObject && each.messageOwner.date <= time) {
                index = i;
                break;
            }
        }
        if (index == 0 && !chat.astraEndLoaded() || index < 0 && !chat.astraStartLoaded()) {
            return;
        }
        if (index < 0) {
            index = messages.size();
        }
        if (index > 0 && messages.get(index - 1).isDateObject && day(messages.get(index - 1).messageOwner.date) == day(time)) {
            index--;
        }
        TLRPC.TL_message message = new TLRPC.TL_message();
        message.message = text + " · " + LocaleController.getInstance().getFormatterDay().format(time * 1000L);
        message.id = 0;
        message.date = time;
        MessageObject row = new MessageObject(account, message, false, false);
        row.type = 10;
        row.contentType = org.telegram.ui.Cells.Messages.ChatItemType.ACTION;
        row.stableId = stableId;
        messages.add(index, row);
        rows.add(row);
    }

    private void show() {
        for (Event each : events) {
            add(-2000000 - (int) (each.rowId % 1000000), each.time, text(each));
        }
        if (unsentTime != 0) {
            add(-1999999, unsentTime, unsentKind == VOICE ? AstraStrings.t("Начали записывать голосовое и не отправили", "Started a voice message and did not send it")
                : unsentKind == ROUND ? AstraStrings.t("Начали записывать кружок и не отправили", "Started a video message and did not send it")
                : AstraStrings.t("Начали писать и не отправили", "Started typing and did not send"));
        }
        redraw();
    }

    private void remove() {
        chat.messages.removeAll(rows);
        rows.clear();
    }

    private void redraw() {
        chat.astraReload();
    }

    private static int newest(HashSet<Integer> ids) {
        int result = 0;
        for (int id : ids) {
            result = Math.max(result, id);
        }
        return result;
    }

    /** Goes to the newest hidden thing when nothing hidden is on screen. */
    private void scroll() {
        View list = chat.getChatListView();
        if (list == null) {
            return;
        }
        int min = Integer.MAX_VALUE, max = 0;
        for (int i = 0; i < chat.getChatListView().getChildCount(); i++) {
            View child = chat.getChatListView().getChildAt(i);
            MessageObject message = child instanceof ChatMessageCell ? ((ChatMessageCell) child).getMessageObject() : null;
            if (message == null || message.getId() == 0) {
                continue;
            }
            if (hidden.contains(message.getId())) {
                return;
            }
            min = Math.min(min, message.messageOwner.date);
            max = Math.max(max, message.messageOwner.date);
        }
        boolean atEnd = chat.astraEndLoaded() && !list.canScrollVertically(1);
        int newestEvent = 0;
        ArrayList<Integer> times = new ArrayList<>();
        for (Event each : events) {
            times.add(each.time);
        }
        if (unsentTime != 0) {
            times.add(unsentTime);
        }
        for (int time : times) {
            if (time >= min && (time <= max || atEnd)) {
                return;
            }
            newestEvent = Math.max(newestEvent, time);
        }
        int newest = newest(hidden);
        if (newest != 0 && newestTime >= newestEvent) {
            chat.scrollToMessageId(newest, 0, false, 0, true, 0);
        } else if (newestEvent != 0) {
            scrollToEvent(newestEvent);
        }
    }

    private void scrollToEvent(int time) {
        for (MessageObject row : rows) {
            int index = row.messageOwner.date == time ? chat.messages.indexOf(row) : -1;
            if (index < 0) {
                continue;
            }
            // Its row has no id to go to: the message beside it has.
            for (int step = 1; index - step >= 0 || index + step < chat.messages.size(); step++) {
                for (int near : new int[]{index + step, index - step}) {
                    if (near >= 0 && near < chat.messages.size() && !chat.messages.get(near).isDateObject && chat.messages.get(near).getId() != 0) {
                        chat.scrollToMessageId(chat.messages.get(near).getId(), 0, false, 0, true, 0);
                        return;
                    }
                }
            }
        }
        chat.jumpToDate(time);
    }

    /** Telegram's own work with the list must not meet the rows added to it. */
    public boolean suspend(int notification) {
        if (!shown || notification != NotificationCenter.messagesDidLoad && notification != NotificationCenter.didReceiveNewMessages && notification != NotificationCenter.messagesDeleted) {
            return false;
        }
        remove();
        return true;
    }

    public void resume() {
        if (shown) {
            show();
        }
    }

    /** Draws a faded row; false: the row is drawn as usual. */
    public int fade(Canvas canvas, View child) {
        if (!shown || child instanceof ChatActionCell && ((ChatActionCell) child).getMessageObject() != null && (rows.contains(((ChatActionCell) child).getMessageObject()) || ((ChatActionCell) child).getMessageObject().isDateObject)) {
            return -1;
        }
        MessageObject message = child instanceof ChatMessageCell ? ((ChatMessageCell) child).getMessageObject() : null;
        if (message != null && hidden.contains(message.getId())) {
            return -1;
        }
        return canvas.saveLayerAlpha(0, child.getY() - AndroidUtilities.dp(20), canvas.getWidth(), child.getY() + child.getHeight() + AndroidUtilities.dp(20), 56);
    }

    // The other person started writing and sent nothing.

    private static final int TEXT = 1, VOICE = 2, ROUND = 3;
    private long unsentStart, unsentEnd;
    private int unsentKind, unsentTime;
    private int nextKind;
    private final Runnable finish = this::finish;

    public void typing() {
        if (!AstraConfig.chatReveal || dialog <= 0) {
            return;
        }
        int current = 0;
        ConcurrentHashMap<Integer, ArrayList<MessagesController.PrintingUser>> threads = MessagesController.getInstance(account).printingUsers.get(dialog);
        if (threads != null) {
            for (ArrayList<MessagesController.PrintingUser> users : threads.values()) {
                for (MessagesController.PrintingUser each : users) {
                    if (each.userId != dialog) {
                        continue;
                    }
                    String name = each.action == null ? "" : each.action.getClass().getSimpleName();
                    if (name.contains("Upload")) {
                        reset();
                        return;
                    }
                    current = name.contains("RecordRound") ? ROUND : name.contains("RecordAudio") ? VOICE : name.contains("Typing") ? Math.max(current, TEXT) : current;
                }
            }
        }
        if (current != 0) {
            AndroidUtilities.cancelRunOnUIThread(finish);
            unsentEnd = 0;
            if (unsentStart == 0) {
                unsentStart = System.currentTimeMillis();
                nextKind = current;
            } else if (current != TEXT) {
                nextKind = current;
            }
        } else if (unsentStart != 0 && unsentEnd == 0) {
            unsentEnd = System.currentTimeMillis();
            AndroidUtilities.runOnUIThread(finish, 75000);
        }
    }

    /** What they were writing has arrived. */
    public void received(ArrayList<MessageObject> messages) {
        for (MessageObject each : messages) {
            if (!each.isOut()) {
                reset();
            }
        }
    }

    private void finish() {
        long duration = unsentEnd - unsentStart;
        int end = (int) (unsentEnd / 1000);
        int kind = nextKind;
        reset();
        // A status older than five minutes ran on while the app slept and says nothing.
        if (duration <= 300000 && duration >= (kind == TEXT ? 16000 : 10000)) {
            unsentKind = kind;
            unsentTime = end;
            changed();
        }
    }

    private void reset() {
        AndroidUtilities.cancelRunOnUIThread(finish);
        unsentStart = unsentEnd = 0;
    }

    public void destroy() {
        reset();
        shown = false;
        revealed.remove(account + "_" + dialog);
    }
}
