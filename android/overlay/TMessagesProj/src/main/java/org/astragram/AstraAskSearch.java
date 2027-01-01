package org.astragram;

import android.database.Cursor;

import org.telegram.SQLite.SQLiteCursor;
import org.telegram.messenger.AndroidUtilities;
import org.telegram.messenger.ChatObject;
import org.telegram.messenger.DialogObject;
import org.telegram.messenger.DispatchQueue;
import org.telegram.messenger.FileLog;
import org.telegram.messenger.MessageObject;
import org.telegram.messenger.MessagesController;
import org.telegram.messenger.MessagesStorage;
import org.telegram.messenger.UserConfig;
import org.telegram.tgnet.ConnectionsManager;
import org.telegram.tgnet.NativeByteBuffer;
import org.telegram.tgnet.TLMethod;
import org.telegram.tgnet.TLObject;
import org.telegram.tgnet.TLRPC;
import org.telegram.tlgen.*;

import java.util.ArrayList;
import java.util.HashMap;
import java.util.HashSet;

/**
 * Finds the messages that answer a question: among those on this device, through Telegram's own search, and in what was
 * read from voice messages and photos. Nothing goes anywhere but to Telegram, as with its usual search.
 */
class AstraAskSearch {
    static final int TEXT = 0, VOICE = 1, PHOTO = 2;

    static class Result {
        long dialog;
        int mid;
        int source;
        long author;
        boolean out;
        String text;
        int date;
        double score;
        String span;
        /** A wish on the day asked about: its own date is the answer. */
        boolean wish;
    }

    interface Callback {
        void run(ArrayList<Result> results, boolean last);
    }

    private static class Chat {
        final long id;
        final AstraAsk question;

        Chat(long id, AstraAsk question) {
            this.id = id;
            this.question = question;
        }
    }

    private static final DispatchQueue queue = new DispatchQueue("astraAsk");

    private final int account;
    private final long dialog;
    private final AstraAsk question;
    private final Callback callback;
    private final ArrayList<Chat> chats = new ArrayList<>();
    private boolean everywhere;
    private final ArrayList<Result> found = new ArrayList<>();
    private int waiting;
    private boolean cancelled;
    private boolean finished;

    /** {@code dialog} 0: every chat but the locked and hidden ones. The answers come as they are found. */
    AstraAskSearch(int account, long dialog, AstraAsk question, Callback callback) {
        this.account = account;
        this.dialog = dialog;
        this.question = question;
        this.callback = callback;
    }

    static boolean isExcluded(int account, long dialog) {
        return AstraHiddenChats.isHidden(account, dialog) || AstraConfig.lockedChats.contains(dialog);
    }

    private static boolean isBroadcast(int account, long dialog) {
        return dialog < 0 && ChatObject.isChannelAndNotMegaGroup(MessagesController.getInstance(account).getChat(-dialog));
    }

    void cancel() {
        cancelled = true;
    }

    void start() {
        pickChats();
        int limit = everywhere ? 250 : 4000;
        MessagesStorage storage = MessagesStorage.getInstance(account);
        long self = UserConfig.getInstance(account).getClientUserId();
        waiting = chats.size() + 1;
        // A chat at a time, so that the database is not held for long.
        for (Chat chat : chats) {
            storage.getStorageQueue().postRunnable(() -> {
                ArrayList<TLRPC.Message> messages = new ArrayList<>();
                if (!cancelled) {
                    try {
                        SQLiteCursor cursor = storage.getDatabase().queryFinalized("SELECT data, mid, date FROM messages_v2 WHERE uid = " + chat.id + " AND mid " + (DialogObject.isEncryptedDialog(chat.id) ? "<" : ">") + " 0 ORDER BY date DESC, mid DESC LIMIT " + limit);
                        while (cursor.next()) {
                            NativeByteBuffer data = cursor.byteBufferValue(0);
                            if (data != null) {
                                TLRPC.Message message = TLRPC.Message.TLdeserialize(data, data.readInt32(false), false);
                                data.reuse();
                                if (message != null) {
                                    message.id = cursor.intValue(1);
                                    message.date = cursor.intValue(2);
                                    message.dialog_id = chat.id;
                                    messages.add(message);
                                }
                            }
                        }
                        cursor.dispose();
                    } catch (Throwable e) {
                        FileLog.e(e);
                    }
                }
                queue.postRunnable(() -> answered(results(chat.question, messages, self)));
            });
        }
        read();
    }

    private void read() {
        HashMap<Long, AstraAsk> questions = new HashMap<>();
        for (Chat chat : chats) {
            questions.put(chat.id, chat.question);
        }
        ArrayList<Result> texts = new ArrayList<>();
        long user = UserConfig.getInstance(account).getClientUserId();
        AstraDeleted.run(db -> {
            try (Cursor cursor = db.rawQuery("SELECT dialog, mid, source, author, is_out, date, text FROM ask_texts WHERE user = " + user + " AND text != ''", null)) {
                while (cursor.moveToNext()) {
                    Result each = new Result();
                    each.dialog = cursor.getLong(0);
                    each.mid = cursor.getInt(1);
                    each.source = cursor.getInt(2);
                    each.author = cursor.getLong(3);
                    each.out = cursor.getInt(4) != 0;
                    each.date = cursor.getInt(5);
                    each.text = cursor.getString(6);
                    texts.add(each);
                }
            }
        });
        AstraDeleted.run(db -> queue.postRunnable(() -> {
            ArrayList<Result> results = new ArrayList<>();
            for (Result each : texts) {
                AstraAsk ask = questions.containsKey(each.dialog) ? questions.get(each.dialog) : everywhere ? question : null;
                if (ask != null && !isExcluded(account, each.dialog) && rate(ask, each)) {
                    results.add(each);
                }
            }
            answered(results);
        }));
    }

    /** A chat named in the question ("у Вани") is the only one looked into; else all, the latest first. */
    private void pickChats() {
        if (dialog != 0) {
            if (!isExcluded(account, dialog)) {
                chats.add(new Chat(dialog, question.inside(DialogObject.getName(account, dialog))));
            }
            return;
        }
        ArrayList<Long> all = new ArrayList<>();
        ArrayList<TLGen_Dialog> dialogs = new ArrayList<>(MessagesController.getInstance(account).getAllDialogs());
        java.util.Collections.sort(dialogs, (a, b) -> Integer.compare(b.last_message_date, a.last_message_date));
        for (TLGen_Dialog each : dialogs) {
            if (!(each instanceof TLGen_Dialog_dialogFolder) && !isExcluded(account, each.id) && !isBroadcast(account, each.id)) {
                all.add(each.id);
            }
        }
        ArrayList<Long> named = new ArrayList<>();
        ArrayList<Long> people = new ArrayList<>();
        for (long each : all) {
            if (question.isNamed(DialogObject.getName(account, each))) {
                named.add(each);
                // People first: "у Вани" is the chat with them, not a group with the name in its title.
                if (each > 0 && !MessagesController.getInstance(account).getUser(each).bot) {
                    people.add(each);
                }
            }
        }
        ArrayList<Long> chosen = people.isEmpty() ? named : people;
        for (int i = 0; i < Math.min(4, chosen.size()); i++) {
            AstraAsk inside = question.inside(DialogObject.getName(account, chosen.get(i)));
            if (!inside.isEmpty()) {
                chats.add(new Chat(chosen.get(i), inside));
            }
        }
        if (chats.isEmpty()) {
            everywhere = true;
            for (int i = 0; i < Math.min(50, all.size()); i++) {
                chats.add(new Chat(all.get(i), question));
            }
        }
    }

    /** On the search's queue. */
    private void answered(ArrayList<Result> results) {
        found.addAll(results);
        if (--waiting > 0 || cancelled) {
            return;
        }
        ArrayList<TLMethod<?>> requests = new ArrayList<>();
        ArrayList<AstraAsk> questions = new ArrayList<>();
        if (everywhere) {
            for (String each : question.queries()) {
                TLMethod_messages_searchGlobal request = new TLMethod_messages_searchGlobal();
                request.q = each;
                request.filter = new TLGen_MessagesFilter_inputMessagesFilterEmpty();
                request.offset_peer = new TLGen_InputPeer_inputPeerEmpty();
                request.limit = 100;
                requests.add(request);
                questions.add(question);
            }
        } else {
            for (Chat chat : chats) {
                if (DialogObject.isEncryptedDialog(chat.id)) {
                    continue;
                }
                // Several chats of the same name share the requests.
                ArrayList<String> queries = chat.question.queries();
                for (String each : queries.subList(0, Math.min(chats.size() == 1 ? 6 : 3, queries.size()))) {
                    TLMethod_messages_search request = new TLMethod_messages_search();
                    request.peer = MessagesController.getInstance(account).getInputPeer(chat.id);
                    request.q = each;
                    request.filter = new TLGen_MessagesFilter_inputMessagesFilterEmpty();
                    request.limit = 100;
                    requests.add(request);
                    questions.add(chat.question);
                }
            }
        }
        deliver(requests.isEmpty());
        if (requests.isEmpty()) {
            return;
        }
        int[] left = {requests.size()};
        long self = UserConfig.getInstance(account).getClientUserId();
        for (int i = 0; i < requests.size(); i++) {
            AstraAsk ask = questions.get(i);
            ConnectionsManager.getInstance(account).sendRequest(requests.get(i), (response, error) -> queue.postRunnable(() -> {
                if (finished) {
                    return;
                }
                if (response instanceof TLGen_messages_Messages) {
                    TLGen_messages_Messages page = (TLGen_messages_Messages) response;
                    MessagesController.getInstance(account).putUsers(page.users, false);
                    MessagesController.getInstance(account).putChats(page.chats, false);
                    ArrayList<TLRPC.Message> messages = new ArrayList<>();
                    for (TLRPC.Message each : page.messages) {
                        each.dialog_id = MessageObject.getDialogId(each);
                        if (!isExcluded(account, each.dialog_id)) {
                            messages.add(each);
                        }
                    }
                    found.addAll(results(ask, messages, self));
                }
                if (--left[0] == 0) {
                    deliver(true);
                }
            }));
        }
        // Offline, what the device has is shown.
        queue.postRunnable(() -> deliver(true), 12000);
    }

    private void deliver(boolean last) {
        if (finished) {
            return;
        }
        finished = last;
        ArrayList<Result> best = best(found);
        AndroidUtilities.runOnUIThread(() -> {
            if (!cancelled) {
                callback.run(best, last);
            }
        });
    }

    private ArrayList<Result> results(AstraAsk question, ArrayList<TLRPC.Message> messages, long self) {
        ArrayList<Result> results = new ArrayList<>();
        for (TLRPC.Message message : messages) {
            if (message.media != null && message.media.ttl_seconds != 0) {
                continue;
            }
            Result each = new Result();
            each.dialog = message.dialog_id;
            each.mid = message.id;
            each.author = MessageObject.getFromChatId(message);
            each.out = message.out || each.author == self;
            each.date = message.date;
            each.text = message.message == null ? "" : AstraDoubleBottom.visible(message.message);
            if (each.text.isEmpty() && message.voiceTranscription != null) {
                each.source = VOICE;
                each.text = message.voiceTranscription;
            }
            if (rate(question, each)) {
                results.add(each);
            }
        }
        return results;
    }

    private boolean rate(AstraAsk question, Result result) {
        AstraAsk.Answer answer = question.answer(result.text);
        if (answer == null) {
            return false;
        }
        result.score = answer.score;
        result.span = answer.span;
        // A wish without a date in it: the day it was sent says it.
        if (answer.span == null && question.isWish(result.text)) {
            result.wish = true;
            result.score += 0.4;
        }
        // A channel's post is seldom what someone means by "my chats".
        if (dialog == 0 && isBroadcast(account, result.dialog)) {
            result.score *= 0.5;
        }
        return true;
    }

    /** One result per message, the best first, and of equal ones the latest. */
    private static ArrayList<Result> best(ArrayList<Result> results) {
        HashMap<String, Result> byId = new HashMap<>();
        for (Result each : results) {
            String key = each.dialog + "_" + each.mid;
            Result current = byId.get(key);
            if (current == null || current.score < each.score) {
                byId.put(key, each);
            }
        }
        ArrayList<Result> sorted = new ArrayList<>(byId.values());
        java.util.Collections.sort(sorted, (a, b) -> a.score != b.score ? Double.compare(b.score, a.score) : a.date != b.date ? Integer.compare(b.date, a.date) : Integer.compare(b.mid, a.mid));
        // Beside a good answer the chance ones only distract.
        while (!sorted.isEmpty() && (sorted.size() > 30 || sorted.get(sorted.size() - 1).score < sorted.get(0).score * 0.4)) {
            sorted.remove(sorted.size() - 1);
        }
        return sorted;
    }
}
